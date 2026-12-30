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
    .task {
      try? await AppState.shared.history.load()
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
  @Default(.shelfCardWidth) private var cardWidth
  @Default(.pasteByDefault) private var pasteByDefault
  @FocusState private var searchFocused: Bool

  private var items: [HistoryItemDecorator] { app.history.items.toArray() }
  private var chosen: HistoryItemDecorator? { app.navigator.leadHistoryItem }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 12) {
        Image(systemName: "clipboard")
          .font(.system(size: 20, weight: .medium))
          .foregroundStyle(Color.accentColor)
        Text("Clipboard").font(.system(size: 18, weight: .semibold))
        Text("\(items.count)")
          .font(.system(size: 12, weight: .medium, design: .monospaced))
          .foregroundStyle(.secondary)
        Spacer(minLength: 12)
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass")
            .foregroundStyle(.secondary)
          TextField("Search clipboard", text: $app.history.searchQuery)
            .textFieldStyle(.plain)
            .focused($searchFocused)
          if !app.history.searchQuery.isEmpty {
            Button {
              app.history.searchQuery = ""
              searchFocused = true
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear search")
          }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        .frame(maxWidth: 450)

        Menu {
          Button("Settings…") {
            app.popup.close()
            app.openPreferences()
          }
          Button("Compact list") {
            app.popup.close()
            Defaults[.shelfMode] = false
          }
          Button("Allow automatic paste…") {
            app.popup.close()
            Accessibility.check()
          }
          Divider()
          Button("Quit Maccy Extended") { app.quit() }
        } label: {
          Image(systemName: "ellipsis.circle").font(.system(size: 19))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Clipboard options")
      }

      if items.isEmpty {
        VStack(spacing: 8) {
          Image(systemName: app.history.searchQuery.isEmpty ? "clipboard" : "magnifyingglass")
            .font(.system(size: 26, weight: .light))
            .foregroundStyle(.secondary)
          Text(app.history.searchQuery.isEmpty ? "Copy something to get started" : "No matching clips")
            .font(.system(size: 15, weight: .medium))
          if app.history.searchQuery.isEmpty {
            Text("Text, images and files will appear here.").foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollViewReader { proxy in
          ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
              ForEach(items) { item in
                ShelfCard(item: item, selected: chosen?.id == item.id)
                  .frame(width: cardWidth)
                  .id(item.id)
                  .onTapGesture {
                    app.navigator.select(item: item)
                    app.history.select(item, flags: [])
                  }
                  .contextMenu {
                    Button(pasteByDefault ? "Paste" : "Copy") {
                      app.history.select(item, flags: [])
                    }
                    Button(item.isPinned ? "Unpin" : "Pin") { app.history.togglePin(item) }
                    Button("Delete", role: .destructive) { app.history.delete(item) }
                  }
              }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 3)
          }
          .scrollIndicators(.automatic)
          .onChange(of: app.navigator.scrollTarget) { _, target in
            guard let target else { return }
            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(target, anchor: .center) }
          }
          .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if note.object as? NSWindow === app.appDelegate?.panel, let id = chosen?.id {
              proxy.scrollTo(id, anchor: .leading)
            }
          }
        }
      }

      HStack(spacing: 16) {
        Label("Navigate", systemImage: "arrow.left.and.right")
        Label(pasteByDefault ? "Paste" : "Copy", systemImage: "return")
        Text("Esc  Close")
        Spacer()
        if !Accessibility.allowed && pasteByDefault {
          Button("Enable auto-paste") {
            app.popup.close()
            Accessibility.check()
          }
          .buttonStyle(.borderless)
          .foregroundStyle(Color.accentColor)
          .help("Allows Maccy Extended to send the paste shortcut. Review the system permission prompt.")
        }
      }
      .font(.system(size: 11, weight: .medium))
      .foregroundStyle(.secondary)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.regularMaterial)
    .onAppear { searchFocused = true }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
      if note.object as? NSWindow === app.appDelegate?.panel {
        searchFocused = true
        if chosen == nil { app.navigator.select(item: items.first) }
      }
    }
    .onChange(of: items.map(\.id)) { _, ids in
      if chosen.map({ !ids.contains($0.id) }) ?? true {
        app.navigator.select(item: items.first)
      }
    }
  }
}

private struct ShelfCard: View {
  let item: HistoryItemDecorator
  let selected: Bool

  @State private var image: NSImage?

  private var link: URL? {
    let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
          ["http", "https"].contains(scheme), url.host != nil,
          !text.contains(where: { $0.isWhitespace }) else { return nil }
    return url
  }

  private var kind: (String, String) {
    if item.hasFileURLs { return ("Files", "doc.on.doc") }
    if item.hasImage { return ("Image", "photo") }
    if link != nil { return ("Link", "link") }
    return ("Text", "text.alignleft")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 6) {
        Image(systemName: kind.1)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(Color.accentColor)
        Text(kind.0).font(.system(size: 12, weight: .semibold))
        Spacer(minLength: 0)
        if item.isPinned {
          Image(systemName: "pin.fill").font(.system(size: 10))
            .foregroundStyle(Color.accentColor)
        }
        Text(item.item.lastCopiedAt, style: .relative)
          .lineLimit(1)
          .font(.system(size: 10))
          .foregroundStyle(.secondary)
      }
      Group {
        if item.hasImage, !item.hasFileURLs {
          if let image {
            Image(nsImage: image)
              .resizable().scaledToFit()
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          } else {
            Image(systemName: "photo").font(.largeTitle)
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        } else if let link {
          VStack(alignment: .leading, spacing: 6) {
            Text(link.host ?? "Link")
              .font(.system(size: 15, weight: .semibold))
              .lineLimit(2)
            Text(link.absoluteString)
              .font(.system(size: 12))
              .foregroundStyle(.secondary)
              .lineLimit(4)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
          Text((item.text.isEmpty ? item.title : item.text).removingScalarsUnsafeForTitleLayout().shortened(to: 1400))
            .font(.system(size: 13))
            .lineLimit(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipped()
      Divider().opacity(0.6)
      HStack {
        Text(item.application ?? "Clipboard")
          .lineLimit(1)
          .foregroundStyle(.secondary)
        Spacer()
        if selected {
          Image(systemName: "return").foregroundStyle(Color.accentColor)
        }
      }
      .font(.system(size: 11, weight: .medium))
    }
    .padding(12)
    .frame(maxHeight: .infinity)
    .background(
      RoundedRectangle(cornerRadius: 13)
        .fill(selected ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.055))
    )
    .overlay {
      RoundedRectangle(cornerRadius: 13)
        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.11), lineWidth: selected ? 2 : 1)
    }
    .contentShape(RoundedRectangle(cornerRadius: 13))
    .accessibilityElement(children: .combine)
    .accessibilityLabel(item.accessibilityLabel)
    .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    .task(id: item.id) {
      if item.hasImage { image = item.item.image?.resized(to: NSSize(width: 500, height: 320)) }
    }
  }
}
