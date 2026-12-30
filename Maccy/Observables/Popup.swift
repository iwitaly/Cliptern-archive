import AppKit
import Defaults
import KeyboardShortcuts
import Observation

enum PopupState {
  // Default; shortcut will toggle the popup
  case toggle
  // In this mode, every additional press of the main key
  // will cycle to the next item in the paste history list.
  // Releasing the modifier keys will accept selection and close the popup
  case cycle
  // Transition state when the shortcut is first pressed and
  // we don't know whether we are in "toggle" or "cycle" mode.
  case opening
}

@Observable
class Popup {
  static let verticalSeparatorPadding = 6.0
  static let horizontalSeparatorPadding = 6.0
  static let verticalPadding: CGFloat = 5
  static let horizontalPadding: CGFloat = 5
  static let minimumPreviewHeight: CGFloat = 150

  // Radius used for items inset by the padding. Ensures they visually have the same curvature
  // as the menu.
  static let cornerRadius: CGFloat = if #available(macOS 26.0, *) {
    7
  } else {
    4
  }

  static let itemHeight: CGFloat = if #available(macOS 26.0, *) {
    24
  } else {
    22
  }

  var needsResize = false
  var height: CGFloat = 0
  var headerHeight: CGFloat = 0
  var extraTopHeight: CGFloat = 0
  var extraBottomHeight: CGFloat = 0
  var footerHeight: CGFloat = 0

  var minimumHeight: CGFloat {
    // Reserve space for 3 items
    return suitableHeight(for: 3 * Popup.itemHeight)
  }

  private var eventsMonitor: Any?
  @ObservationIgnored private(set) var shelfTarget: NSRunningApplication?

  private var state: PopupState = .toggle

  init() {
    KeyboardShortcuts.onKeyDown(for: .popup, action: handleFirstKeyDown)
    initEventsMonitor()
  }

  isolated deinit {
      deinitEventsMonitor()
  }

  func initEventsMonitor() {
    guard eventsMonitor == nil else { return }

    self.eventsMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.flagsChanged, .keyDown],
      handler: handleEvent
    )
  }

  func deinitEventsMonitor() {
    guard let eventsMonitor else { return }

    NSEvent.removeMonitor(eventsMonitor)
    self.eventsMonitor = nil
  }

  func open(height: CGFloat, at popupPosition: PopupPosition = Defaults[.popupPosition]) {
    AppState.shared.appDelegate?.panel.open(height: height, at: popupPosition)
  }

  func reset() {
    state = .toggle
    KeyboardShortcuts.enable(.popup)
  }

  func close() {
    AppState.shared.appDelegate?.panel.close()  // close() calls reset
  }

  func isClosed() -> Bool {
    AppState.shared.appDelegate?.panel.isPresented != true
  }

  func preferredHeight(for newHeight: CGFloat) -> CGFloat {
    var height = newHeight

    var minHeight = self.minimumHeight
    // If the preview is non-empty make sure the window accommodates for it to be visible.
    if AppState.shared.preview.state.isOpen && AppState.shared.navigator.leadSelection != nil {
      minHeight = max(minHeight, Self.minimumPreviewHeight)
    }
    minHeight = max(headerHeight + Self.verticalPadding, minHeight)

    height = max(height, minHeight)
    height = min(height, Defaults[.windowSize].height)
    return height
  }

  private func suitableHeight(for historyListHeight: CGFloat) -> CGFloat {
    return historyListHeight + headerHeight + extraTopHeight + extraBottomHeight + footerHeight
  }

  func resize(height: CGFloat) {
    self.height = suitableHeight(for: height)
    if !Defaults[.shelfMode] {
      AppState.shared.appDelegate?.panel.verticallyResize(to: preferredHeight(for: self.height))
    }
    needsResize = false
  }

  private func handleFirstKeyDown() {
    guard !AppState.shared.isEditingItem else { return }

    if Defaults[.shelfMode] {
      if let event = NSApp.currentEvent, event.type == .keyDown,
         isHotKeyCode(Int(event.keyCode)), event.isARepeat { return }
      if isClosed() { open(height: height) } else { close() }
      return
    }

    if isClosed() {
      open(height: height)
      state = .opening
      KeyboardShortcuts.disable(.popup)  // Handle events via eventsMonitor. Re-enable on popup close
      return
    }

    // Maccy was not opened via shortcut. We assume toggle mode and close it
    close()
  }

  private func handleEvent(_ event: NSEvent) -> NSEvent? {
    guard !AppState.shared.isEditingItem else { return event }
    if Defaults[.shelfMode] {
      return handleShelfKey(event)
    }

    switch event.type {
    case .keyDown:
      return handleKeyDown(event)
    case .flagsChanged:
      return handleFlagsChanged(event)
    default:
      return event
    }
  }

  var shelfSearching = false

  func prepareShelf() {
    shelfSearching = false
    AppState.shared.history.shelfFilter = .init()
    AppState.shared.history.shelfPinnedOnly = false
    let target = NSWorkspace.shared.frontmostApplication
    shelfTarget = target == NSRunningApplication.current ? nil : target
    #if DEBUG
    if History.isRunningUnitTests { shelfTarget = nil }
    #endif
    // A copy immediately followed by the shortcut can precede the next poll.
    Clipboard.shared.checkForChangesInPasteboard()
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
    guard let panel = app.appDelegate?.panel, app.history.items.contains(item) else { return }
    let target = shelfTarget
    let selection = app.navigator.selection.items
    if useSelection && item.isSelected && selection.count > 1 {
      let visible = Set(app.history.items.map(\.id))
      guard selection.allSatisfy({ visible.contains($0.id) }),
            Clipboard.shared.copyShelfGroup(selection, removeFormatting: action == .pastePlain) else {
        NSSound.beep()
        return
      }
      panel.dismissForPaste()
    } else {
      panel.dismissForPaste()
      Clipboard.shared.copy(item.item, removeFormatting: action == .pastePlain)
    }
    if action != .copy, let target {
      Clipboard.shared.pasteAfterClosingShelf(to: target)
    }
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
    let items = app.history.items
    switch command {
    case .navigate(let navigation), .extend(let navigation):
      let current = app.navigator.leadHistoryItem.flatMap { items.firstIndex(of: $0) }
      if let index = navigation.index(from: current, count: items.count) {
        app.navigator.isKeyboardNavigating = true
        if case .extend = command {
          app.navigator.extendShelfSelection(to: items[index])
        } else {
          app.navigator.select(item: items[index])
        }
      }
    case .accept(let action, let index):
      guard !event.isARepeat else { return nil }
      let current = index ?? app.navigator.leadHistoryItem.flatMap { items.firstIndex(of: $0) } ?? 0
      if items.indices.contains(current) {
        acceptShelfItem(items[current], action: action, useSelection: index == nil)
      }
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
      if !event.isARepeat { app.deleteSelection() }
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

  private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
    if isHotKeyCode(Int(event.keyCode)) {
      if let item = History.shared.pressedShortcutItem {
        AppState.shared.navigator.select(item: item)
        let modifierFlags = NSEvent.ModifierFlags.currentModifierFlags
        Task { @MainActor in
          AppState.shared.history.select(item, flags: modifierFlags)
        }
        return nil
      }

      if state == .opening {
        state = .cycle
        // Next 'if' will highlight next item and then return nil
      }

      if state == .cycle {
        AppState.shared.navigator.highlightNext(allowCycle: true)
        return nil
      }

      if state == .toggle && isHotKeyModifiers(event.modifierFlags) {
        close()
        return nil
      }
    }

    return event
  }

  private func handleFlagsChanged(_ event: NSEvent) -> NSEvent? {
    // If we are in cycle mode, releasing modifiers triggers a selection
    if state == .cycle && allModifiersReleased(event) {
      let modifierFlags = NSEvent.ModifierFlags.currentModifierFlags
      DispatchQueue.main.async {
        AppState.shared.select(flags: modifierFlags)
      }
      return nil
    }

    // Otherwise if in opening mode, enter toggle mode
    if state == .opening && allModifiersReleased(event) {
      state = .toggle
      return event
    }

    return event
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

  private func allModifiersReleased(_ event: NSEvent) -> Bool {
    return event.modifierFlags.isDisjoint(with: .deviceIndependentFlagsMask)
  }
}
