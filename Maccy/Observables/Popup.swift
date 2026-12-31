import AppKit
import Defaults
import KeyboardShortcuts
import Observation

/// Owns the current shelf session. The target is captured before the panel
/// becomes key so that paste is delivered to the original application.
@Observable
final class Popup {
  var shelfSearching = false
  @ObservationIgnored private(set) var shelfTarget: NSRunningApplication?
  @ObservationIgnored private var eventsMonitor: Any?

  init() {
    KeyboardShortcuts.onKeyDown(for: .popup) { [weak self] in self?.toggleFromShortcut() }
    // Search and navigation still work when the user clears the global shortcut.
    eventsMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self else { return event }
      return self.handleShelfKey(event)
    }
  }

  isolated deinit {
    if let eventsMonitor { NSEvent.removeMonitor(eventsMonitor) }
  }

  func open() {
    AppState.shared.appDelegate?.panel.open()
  }

  func close() {
    AppState.shared.appDelegate?.panel.close()
  }

  func isClosed() -> Bool {
    AppState.shared.appDelegate?.panel.isPresented != true
  }

  func prepareShelf() {
    resetShelf()
    let target = NSWorkspace.shared.frontmostApplication
    shelfTarget = target == NSRunningApplication.current ? nil : target
    #if DEBUG
    if AppDelegate.isTesting || History.isRunningUnitTests { shelfTarget = nil }
    #endif
    // A copy immediately followed by the shortcut can precede the next poll.
    Clipboard.shared.checkForChangesInPasteboard()
    let app = AppState.shared
    app.history.searchQuery = ""
    app.navigator.select(item: app.history.items.first)
  }

  func resetShelf() {
    shelfTarget = nil
    shelfSearching = false
    let history = AppState.shared.history
    history.discardDeletionUndo()
    history.shelfFilter = .init()
    history.shelfPinnedOnly = false
  }

  func acceptShelfItem(
    _ item: HistoryItemDecorator,
    flags: NSEvent.ModifierFlags = [],
    useSelection: Bool = true
  ) {
    let action = ShelfAction(flags: flags, pastePlainByDefault: Defaults[.shelfPastePlain])
    acceptShelfItem(item, action: action, useSelection: useSelection)
  }

  func acceptShelfItem(_ item: HistoryItemDecorator, action: ShelfAction, useSelection: Bool = true) {
    let app = AppState.shared
    guard let panel = app.appDelegate?.panel, panel.isPresented else { return }
    let target = shelfTarget
    guard Clipboard.shared.copyShelfSelection(
      item, selection: app.navigator.selection.items, visible: app.history.items,
      action: action, useSelection: useSelection
    ) else {
      NSSound.beep()
      return
    }
    panel.dismissForPaste()
    if action != .copy, let target {
      Clipboard.shared.pasteAfterClosingShelf(to: target)
    }
  }
}

// MARK: - Keyboard handling

extension Popup {
  private func toggleFromShortcut() {
    guard !AppState.shared.isEditingItem else { return }
    if let event = NSApp.currentEvent, event.type == .keyDown,
       isHotKeyCode(Int(event.keyCode)), event.isARepeat { return }
    if isClosed() { open() } else { close() }
  }

  // The local monitor sees key equivalents before AppKit. The panel also calls
  // this for key events delivered directly to its first responder.
  func handleShelfKey(_ event: NSEvent) -> NSEvent? {
    let app = AppState.shared
    guard event.type == .keyDown, !app.isEditingItem,
          let panel = app.appDelegate?.panel, panel.isPresented,
          event.window === panel || (event.window == nil && panel.isKeyWindow) else { return event }
    if let client = panel.firstResponder as? NSTextInputClient, client.hasMarkedText() {
      return event
    }
    let shortcutFlags = event.modifierFlags.subtracting([.capsLock, .numericPad])
    if isHotKeyCode(Int(event.keyCode)) && isHotKeyModifiers(shortcutFlags) {
      if !event.isARepeat { close() }
      return nil
    }

    let command = ShelfCommand.resolve(
      keyCode: Int(event.keyCode),
      modifiers: event.modifierFlags,
      searchEmpty: app.history.searchQuery.isEmpty,
      previewVisible: panel.isShelfPreviewVisible,
      pastePlainByDefault: Defaults[.shelfPastePlain]
    )
    switch command {
    case .navigate(let navigation), .extend(let navigation):
      let items = app.history.items
      let current = app.navigator.leadHistoryItem.flatMap { items.firstIndex(of: $0) }
      if let index = navigation.index(from: current, count: items.count) {
        if case .extend = command {
          app.navigator.extendShelfSelection(to: items[index])
        } else {
          app.navigator.select(item: items[index])
        }
      }
    case .accept(let action, let index):
      guard !event.isARepeat else { return nil }
      let items = app.history.items
      let current = index ?? app.navigator.leadHistoryItem.flatMap { items.firstIndex(of: $0) } ?? 0
      if items.indices.contains(current) {
        acceptShelfItem(items[current], action: action, useSelection: index == nil)
      }
    case .deleteSelection:
      return handleShelfDeletion(event, in: panel) { app.deleteSelection() }
    case .undoDeletion:
      return handleShelfDeletion(event, in: panel) { app.undoDeletion() }
    case .dismiss:
      guard !event.isARepeat else { return nil }
      if panel.isShelfPreviewVisible {
        panel.closeShelfPreview()
      } else if !app.history.searchQuery.isEmpty {
        app.history.searchQuery = ""
      } else if app.history.shelfFilter.isFiltered {
        app.history.applyShelfFilter(.init(boardID: app.history.shelfFilter.boardID))
      } else if shelfSearching {
        shelfSearching = false
      } else {
        close()
      }
    case .preview:
      if !event.isARepeat { panel.toggleShelfPreview() }
    case .edit, .rename:
      if !event.isARepeat, let item = app.navigator.leadHistoryItem {
        app.editShelfItem(item, rename: command == .rename)
      }
    case .newText:
      if !event.isARepeat { app.newShelfItem() }
    case .newBoard:
      if !event.isARepeat { app.editBoard() }
    case .stack:
      if !event.isARepeat { app.startShelfQueue(app.navigator.selection.items) }
    case .search:
      panel.closeShelfPreview()
      panel.focusShelfSearch()
    case nil:
      return handleShelfEditing(event)
    }
    return nil
  }

  private func handleShelfEditing(_ event: NSEvent) -> NSEvent? {
    let app = AppState.shared
    guard let panel = app.appDelegate?.panel else { return event }
    let modified = !event.modifierFlags.isDisjoint(with: [.command, .control, .option])
    switch KeyChord(event) {
    case .openPreferences:
      close()
      app.openPreferences()
    case .pinOrUnpin:
      if !event.isARepeat { app.togglePin() }
    case .togglePreview where event.characters != " " || modified:
      if !event.isARepeat { panel.toggleShelfPreview() }
    case .deleteCurrentItem:
      return handleShelfDeletion(event, in: panel) { app.deleteSelection() }
    default:
      // Let the field editor handle text input, composing characters and editing.
      if !event.modifierFlags.isDisjoint(with: [.command, .control]) {
        if let item = app.history.shortcutItem(for: event) {
          if !event.isARepeat { acceptShelfItem(item, flags: event.modifierFlags) }
          return nil
        }
        return event
      }
      if let input = event.characters, !input.isEmpty,
         input.rangeOfCharacter(from: .controlCharacters) == nil,
         input.rangeOfCharacter(from: .nonBaseCharacters) == nil,
         !event.modifierFlags.contains(.function) {
        if panel.isShelfPreviewVisible { panel.closeShelfPreview() }
        if !(panel.firstResponder is NSTextView) {
          panel.focusShelfSearch()
          if !(panel.firstResponder is NSTextView) {
            app.history.searchQuery.append(input)
            return nil
          }
        }
      }
      return event
    }
    return nil
  }

  private func handleShelfDeletion(_ event: NSEvent, in panel: NSPanel, perform: () -> Void) -> NSEvent? {
    // Opening search and installing its field editor can happen in different run loop turns.
    guard !shelfSearching, AppState.shared.history.searchQuery.isEmpty, !(panel.firstResponder is NSText) else {
      return event
    }
    if !event.isARepeat { perform() }
    return nil
  }

  private func isHotKeyCode(_ keyCode: Int) -> Bool {
    guard let shortcut = KeyboardShortcuts.Name.popup.shortcut else {
      return false
    }

    return shortcut.key?.rawValue == keyCode
  }

  private func isHotKeyModifiers(_ modifiers: NSEvent.ModifierFlags) -> Bool {
    guard let shortcut = KeyboardShortcuts.Name.popup.shortcut else {
      return false
    }

    return modifiers.intersection(.deviceIndependentFlagsMask) ==
      shortcut.modifiers.intersection(.deviceIndependentFlagsMask)
  }
}
