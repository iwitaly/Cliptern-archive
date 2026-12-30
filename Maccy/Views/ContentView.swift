import Defaults
import SwiftData
import SwiftUI

struct ContentView: View {
  @Default(.shelfMode) private var shelfMode

  var body: some View {
    Group {
      if shelfMode {
        ShelfView()
      } else {
        CompactHistoryView()
      }
    }
  }
}

struct CompactHistoryView: View {
  @State private var appState = AppState.shared
  @State private var modifierFlags = ModifierFlags()
  @State private var scenePhase: ScenePhase = .background

  @FocusState private var searchFocused: Bool

  var body: some View {
    ZStack {
      if #available(macOS 26.0, *) {
        GlassEffectView()
      } else {
        VisualEffectView()
      }

      KeyHandlingView(searchQuery: $appState.history.searchQuery, searchFocused: $searchFocused) {
        VStack(spacing: 0) {
          SlideoutView(controller: appState.preview) {
            HeaderView(
              controller: appState.preview,
              searchFocused: $searchFocused
            )

            VStack(alignment: .leading, spacing: 0) {
              HistoryListView(
                searchQuery: $appState.history.searchQuery,
                searchFocused: $searchFocused
              )

              FooterView(footer: appState.footer)
            }
            .animation(.default.speed(3), value: appState.history.items)
            .animation(
              .default.speed(3),
              value: appState.history.pasteStack?.id
            )
            .padding(.horizontal, Popup.horizontalPadding)
            .onAppear {
              searchFocused = true
            }
            .onMouseMove {
              appState.navigator.isKeyboardNavigating = false
            }
          } slideout: {
            SlideoutContentView()
          }
          .frame(minHeight: 0)
          .layoutPriority(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .animation(.easeInOut(duration: 0.2), value: appState.searchVisible)
    .environment(appState)
    .environment(modifierFlags)
    .environment(\.scenePhase, scenePhase)
    .onChange(of: appState.isEditingItem) { _, isEditingItem in
      // A sheet's text controls otherwise remain the logical focus target after
      // dismissal, preventing the popup's key handler from receiving shortcuts.
      searchFocused = !isEditingItem
    }
    // FloatingPanel is not a scene, so let's implement custom scenePhase..
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
      guard !appState.isEditingItem else { return }

      if let window = $0.object as? NSWindow,
         let bundleIdentifier = Bundle.main.bundleIdentifier,
         window.identifier == NSUserInterfaceItemIdentifier(bundleIdentifier) {
        scenePhase = .active
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
      guard !appState.isEditingItem else { return }

      if let window = $0.object as? NSWindow,
         let bundleIdentifier = Bundle.main.bundleIdentifier,
         window.identifier == NSUserInterfaceItemIdentifier(bundleIdentifier) {
        scenePhase = .background
      }
    }
  }
}

#Preview {
  ContentView()
    .environment(\.locale, .init(identifier: "en"))
    .modelContainer(Storage.shared.container)
}

// MARK: - Bottom shelf

private struct ShelfView: View {
  @State private var app = AppState.shared
  @Default(.shelfPastePlain) private var pastePlain
  @Default(.shelfCardWidth) private var cardWidth
  @State private var canPaste = Accessibility.allowed
  @State private var initialDragHeight: CGFloat?

  private var items: [HistoryItemDecorator] { app.history.items.toArray() }
  private var selected: UUID? { app.navigator.leadHistoryItem?.id }
  private var panel: FloatingPanel<ContentView>? { app.appDelegate?.panel }

  var body: some View {
    let clips = items
    VStack(spacing: 0) {
      resizeHandle
      toolbar
        .padding(.horizontal, 26)
        .frame(height: 47)
      if clips.isEmpty {
        VStack(spacing: 7) {
          Image(systemName: app.history.searchQuery.isEmpty ? "clipboard" : "magnifyingglass")
            .font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
          Text(!app.history.searchQuery.isEmpty || app.history.shelfFilter.isFiltered ? "No matching clips" :
               app.history.shelfPinnedOnly ? "Right-click a clip and choose Pin" : "Copy something to get started")
            .font(.system(size: 15, weight: .medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ShelfScroller(items: clips, selected: selected, cardWidth: cardWidth)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .modifier(ShelfEditor())
    .sheet(item: $app.boardRequest, onDismiss: {
      app.isEditingItem = false
      if panel?.isPresented == true { panel?.makeKey() }
    }) { request in BoardEditor(request) }
    .background {
      VisualEffectView(material: .hudWindow)
        .overlay(.primary.opacity(0.03))
    }
    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.2)).frame(height: 1) }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
      guard note.object as? NSWindow === panel else { return }
      canPaste = Accessibility.allowsPaste(into: app.popup.shelfTarget)
    }
    .onChange(of: clips.map(\.id), initial: true) { _, ids in
      if ids.isEmpty { panel?.closeShelfPreview() }
      let available = Set(ids)
      if selected.map({ !available.contains($0) }) ?? true {
        app.navigator.select(item: clips.first)
      } else if app.navigator.selection.items.contains(where: { !available.contains($0.id) }) {
        app.navigator.select(item: app.navigator.leadHistoryItem)
      }
    }
  }

  private var toolbar: some View {
    ZStack {
      HStack(spacing: 16) {
        if !canPaste {
          Button("Enable auto-paste…") {
            panel?.dismissForPaste()
            Accessibility.showPasteSettings(for: app.popup.shelfTarget)
          }
          .buttonStyle(.borderedProminent)
          .help("Allow Maccy Extended to send ⌘V. You can also press ⌘V yourself after choosing a clip.")
        } else {
          Button {
            panel?.toggleShelfPreview()
          } label: {
            Image(systemName: "eye").font(.system(size: 17, weight: .medium))
          }
          .buttonStyle(.plain)
          .help("Preview (Space)")
          .accessibilityLabel("Preview")
          .disabled(selected == nil)
        }
        Spacer()
        if app.navigator.selection.count > 1 {
          Text("\(app.navigator.selection.count) selected")
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Color.blue.opacity(0.16), in: Capsule())
        }
        options
      }

      HStack(spacing: 8) {
        if app.popup.shelfSearching {
          searchField
        } else {
          Button {
            panel?.focusShelfSearch()
          } label: {
            Image(systemName: "magnifyingglass")
              .font(.system(size: 17, weight: .medium))
              .frame(width: 31, height: 31)
          }
          .buttonStyle(.plain)
          .help("Type to search (⌘F)")
          .accessibilityLabel("Search clipboard")
        }
        tab("Clipboard", icon: "clock.arrow.circlepath", pinned: false)
        tab("Pinned", icon: "pin.fill", pinned: true)
        ShelfLibraryControls()
      }
      .fixedSize(horizontal: true, vertical: false)
    }
    .padding(.bottom, 10)
  }

  private func tab(_ title: LocalizedStringKey, icon: String, pinned: Bool) -> some View {
    let active = app.history.shelfPinnedOnly == pinned && app.history.shelfFilter.boardID == nil
    return Button {
      app.history.shelfFilter.boardID = nil
      app.history.shelfPinnedOnly = pinned
      app.navigator.select(item: app.history.items.first)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: icon).foregroundStyle(pinned ? Color.orange : .primary)
        Text(title)
      }
      .font(.system(size: 14, weight: .medium))
      .padding(.horizontal, 13)
      .frame(height: 31)
      .background(.primary.opacity(active ? 0.11 : 0), in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(active ? .isSelected : [])
  }

  private var resizeHandle: some View {
    Capsule().fill(.secondary.opacity(0.45))
      .frame(width: 43, height: 4)
      .frame(maxWidth: .infinity).frame(height: 15)
      .contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
        .onChanged { _ in
          guard let panel else { return }
          let y = NSEvent.mouseLocation.y
          if initialDragHeight == nil { initialDragHeight = panel.frame.maxY - y }
          panel.resizeShelf(to: y - panel.frame.minY + (initialDragHeight ?? 0))
        }
        .onEnded { _ in
          if let panel { Defaults[.shelfHeight] = panel.frame.height }
          initialDragHeight = nil
        })
      .help("Drag to resize the clipboard")
  }

  private var searchField: some View {
    HStack(spacing: 7) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      ShelfSearchField(query: $app.history.searchQuery)
        .frame(height: 21)
      if app.history.searchQuery.isEmpty {
        Text("⌘F").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
      } else {
        Button {
          app.history.searchQuery = ""
          panel?.focusShelfSearch()
        } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
          .buttonStyle(.plain)
          .accessibilityLabel("Clear search")
      }
    }
    .padding(.horizontal, 11)
    .frame(width: 246, height: 31)
    .background(.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
  }

  private var options: some View {
    Menu {
      Button(pastePlain ? "Paste     ⇧↩" : "Paste     ↩") {
        if let item = app.navigator.leadHistoryItem { app.popup.acceptShelfItem(item, action: .paste) }
      }.disabled(selected == nil)
      Button(pastePlain ? "Paste as Plain Text     ↩" : "Paste as Plain Text     ⇧↩") {
        if let item = app.navigator.leadHistoryItem { app.popup.acceptShelfItem(item, action: .pastePlain) }
      }.disabled(selected == nil)
      Divider()
      Button("Create Stack     ⇧⌘C") { app.startShelfQueue(app.navigator.selection.items) }
        .disabled(selected == nil)
      Button("New Text Item…     ⌘N") { app.newShelfItem() }
      Button("New Pinboard…     ⇧⌘N") { app.editBoard() }
      Divider()
      Button("Settings…") {
        panel?.dismissForPaste()
        app.openPreferences()
      }
      Button("Compact list") {
        panel?.dismissForPaste()
        Defaults[.shelfMode] = false
      }
      Button("Allow automatic paste…") {
        panel?.dismissForPaste()
        Accessibility.showPasteSettings(for: app.popup.shelfTarget)
      }
      Divider()
      Button("Quit Maccy Extended") { app.quit() }
    } label: {
      Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(height: 31)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityLabel("Clipboard options")
  }
}

/// A native field editor keeps the insertion point after the first character
/// typed while the search UI was still collapsed.
private struct ShelfSearchField: NSViewRepresentable {
  @Binding var query: String

  func makeNSView(context: Context) -> Field {
    let field = Field()
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 14)
    field.placeholderString = "Search clipboard"
    field.cell?.usesSingleLineMode = true
    field.setAccessibilityIdentifier("shelf-search")
    field.delegate = context.coordinator
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
  }

  func makeCoordinator() -> Coordinator { Coordinator(query: $query) }

  func updateNSView(_ field: Field, context: Context) {
    if field.stringValue != query { field.stringValue = query }
  }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    let query: Binding<String>

    init(query: Binding<String>) { self.query = query }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      query.wrappedValue = field.stringValue
    }
  }

  final class Field: NSTextField {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self, name: .focusShelfSearch, object: nil)
      guard let window else { return }
      NotificationCenter.default.addObserver(
        self, selector: #selector(focus), name: .focusShelfSearch, object: window
      )
      DispatchQueue.main.async { [weak self] in self?.focus() }
    }

    @objc func focus() {
      guard let window, window.isKeyWindow, window.makeFirstResponder(self) else { return }
      currentEditor()?.selectedRange = NSRange(location: stringValue.utf16.count, length: 0)
    }
  }
}
