import AppKit
import SwiftUI

/// Keep the editor attached to the shelf, even if the source card scrolls
/// out of the virtualized list or a new item arrives on the clipboard.
struct ShelfEditor: ViewModifier {
  struct Request: Identifiable {
    let id = UUID()
    let item: HistoryItemDecorator?
    let rename: Bool
  }

  @State private var app = AppState.shared

  func body(content: Content) -> some View {
    content.sheet(item: $app.shelfEditorRequest, onDismiss: {
      app.isEditingItem = false
      if let panel = app.appDelegate?.panel, panel.isPresented {
        panel.makeKey()
      }
    }) { request in
      ItemEditorView(for: request.item, shelf: true, rename: request.rename)
        .environment(app)
    }
  }
}

extension AppState {
  func editShelfItem(_ item: HistoryItemDecorator, rename: Bool = false) {
    guard history.items.contains(item) else { return }
    let text = !item.hasFileURLs && item.item.imageData == nil &&
      (item.hasPlainText || item.item.rtfData != nil || item.item.htmlData != nil)
    presentShelfEditor(.init(item: item, rename: rename || !text))
  }

  func newShelfItem() {
    presentShelfEditor(.init(item: nil, rename: false))
  }

  private func presentShelfEditor(_ request: ShelfEditor.Request) {
    guard !isEditingItem, let panel = appDelegate?.panel, panel.isPresented else { return }
    isEditingItem = true
    panel.closeShelfPreview()
    shelfEditorRequest = request
  }

  func saveNewShelfText(_ text: String, title: String) throws {
    // Do not construct or insert a SwiftData object until the user saves.
    let item = HistoryItem()
    if #unavailable(macOS 15.0) { try history.insertIntoStorage(item) }
    item.contents = [
      HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(text.utf8))
    ]
    item.application = Bundle.main.bundleIdentifier
    item.title = title.isEmpty ? item.generateTitle() : title
    let card = history.add(item)
    try Storage.shared.context.save()
    revealSavedShelfItem(card)
  }

  func revealSavedShelfItem(_ item: HistoryItemDecorator) {
    history.shelfFilter = .init()
    history.shelfPinnedOnly = false
    history.searchQuery = ""
    popup.shelfSearching = false
    navigator.select(item: item)
  }
}
