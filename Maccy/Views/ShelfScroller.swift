import AppKit
import SwiftUI

/// AppKit supplies precise trackpad deltas, momentum and immediate keyboard
/// scrolling. Only visible cards and a single column on either side are hosted.
struct ShelfScroller: NSViewRepresentable {
  let items: [HistoryItemDecorator]
  let selected: UUID?
  let cardWidth: CGFloat

  func makeNSView(context: Context) -> ShelfScrollView {
    ShelfScrollView(frame: .zero)
  }

  func updateNSView(_ scroll: ShelfScrollView, context: Context) {
    scroll.update(items: items, selected: selected, cardWidth: cardWidth)
  }

  static func dismantleNSView(_ scroll: ShelfScrollView, coordinator: ()) {
    scroll.discardContent()
  }
}

final class ShelfScrollView: NSScrollView {
  private let spacing: CGFloat = 22
  private let inset: CGFloat = 30
  private var cardWidth: CGFloat = 260
  private var strideWidth: CGFloat { cardWidth + spacing }
  private var items: [HistoryItemDecorator] = []
  private var selectedIndex: Int?
  private var cells = [Int: ShelfCell]()
  private var updating = false
  private var lastSize = NSSize.zero

  override init(frame: NSRect) {
    super.init(frame: frame)
    drawsBackground = false
    hasHorizontalScroller = false
    hasVerticalScroller = false
    horizontalScrollElasticity = .none
    verticalScrollElasticity = .none
    automaticallyAdjustsContentInsets = false
    documentView = NSView(frame: .zero)
    setAccessibilityIdentifier("shelf-history")
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(items: [HistoryItemDecorator], selected: UUID?, cardWidth: CGFloat) {
    let index = items.firstIndex { $0.id == selected }
    let reveal = index != selectedIndex || items.first?.id != self.items.first?.id || self.cardWidth != cardWidth
    self.items = items
    self.cardWidth = cardWidth
    selectedIndex = index
    refreshLayout(reveal: reveal)
  }

  override func layout() {
    super.layout()
    guard lastSize != contentSize else { return }
    refreshLayout(reveal: true)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
    if let window {
      NotificationCenter.default.addObserver(
        self, selector: #selector(revealSelection), name: NSWindow.didBecomeKeyNotification, object: window
      )
    }
  }

  fileprivate func discardContent() {
    // AppKit can retain a scroll view past the lifetime of its SwiftUI host.
    items.removeAll()
    selectedIndex = nil
    removeCells()
  }

  private func removeCells() {
    cells.values.forEach { $0.removeFromSuperview() }
    cells.removeAll(keepingCapacity: true)
  }

  @objc private func revealSelection() {
    // Recreate hosts laid out in an offscreen panel. AppKit can otherwise
    // retain an empty, clipped first layer until it scrolls out and back in.
    removeCells()
    refreshLayout(reveal: true)
    DispatchQueue.main.async { [weak self] in
      guard let self, window?.isVisible == true else { return }
      refreshLayout(reveal: true)
      documentView?.needsDisplay = true
      for host in cells.values {
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
        host.needsDisplay = true
      }
    }
  }

  private func refreshLayout(reveal: Bool) {
    guard let documentView, contentSize.width > 0, contentSize.height > 0, !updating else { return }
    updating = true
    defer { updating = false }
    lastSize = contentSize
    let width = max(contentSize.width, 2 * inset + CGFloat(items.count) * strideWidth - spacing)
    let size = NSSize(width: width, height: contentSize.height)
    if documentView.frame.size != size { documentView.setFrameSize(size) }
    var offset = contentView.bounds.minX
    if reveal, let index = selectedIndex {
      let left = CGFloat(index) * strideWidth
      let right = left + 2 * inset + cardWidth
      if left < offset { offset = left }
      if right > offset + contentSize.width { offset = right - contentSize.width }
    }
    scrollTo(offset)
    updateVisibleCells()
  }

  private func scrollTo(_ offset: CGFloat) {
    let upperBound = max(0, (documentView?.frame.width ?? 0) - contentSize.width)
    let position = min(max(0, offset), upperBound)
    if position != contentView.bounds.minX {
      contentView.scroll(to: NSPoint(x: position, y: 0))
      reflectScrolledClipView(contentView)
    }
  }

  override func scrollWheel(with event: NSEvent) {
    let dx = event.scrollingDeltaX
    let dy = event.scrollingDeltaY
    let delta = abs(dx) >= abs(dy) ? dx : dy
    guard delta != 0 else { return }
    scrollTo(contentView.bounds.minX - delta * (event.hasPreciseScrollingDeltas ? 1 : 52))
    guard !AppState.shared.navigator.isMultiSelectInProgress else { return }
    // Keep Return meaningful even after the previously selected card is off screen.
    guard let index = selectedIndex, items.indices.contains(index) else { return }
    let viewport = contentView.bounds
    let center = inset + CGFloat(index) * strideWidth + cardWidth / 2
    guard !viewport.contains(NSPoint(x: center, y: viewport.midY)) else { return }
    let edge = center < viewport.minX ? viewport.minX + cardWidth / 2 : viewport.maxX - cardWidth / 2
    let next = Int(((edge - inset - cardWidth / 2) / strideWidth).rounded())
    let clamped = min(max(0, next), items.count - 1)
    selectedIndex = clamped
    AppState.shared.navigator.select(item: items[clamped])
    updateVisibleCells()
  }

  override func reflectScrolledClipView(_ clipView: NSClipView) {
    super.reflectScrolledClipView(clipView)
    if !updating { updateVisibleCells() }
  }

  private func updateVisibleCells() {
    guard let documentView, contentSize.height > 0 else { return }
    let visible = contentView.bounds
    let start = max(0, Int(floor((visible.minX - inset) / strideWidth)) - 1)
    let end = max(start, min(items.count, Int(ceil((visible.maxX - inset) / strideWidth)) + 1))
    let range = start..<end
    for index in cells.keys where !range.contains(index) {
      cells.removeValue(forKey: index)?.removeFromSuperview()
    }
    for index in range {
      let item = items[index]
      let rect = NSRect(x: inset + CGFloat(index) * strideWidth, y: 26,
                        width: cardWidth, height: max(1, contentSize.height - 36))
      if let cell = cells[index] {
        if cell.rootView.item !== item {
          cell.rootView = ShelfCellView(item: item, index: index)
        }
        if cell.frame != rect { cell.frame = rect }
      } else {
        let cell = ShelfCell(rootView: ShelfCellView(item: item, index: index))
        cell.sizingOptions = []
        cell.frame = rect
        cells[index] = cell
        documentView.addSubview(cell)
      }
    }
  }
}

private final class ShelfCell: NSHostingView<ShelfCellView> {
  // Forward secondary clicks to SwiftUI for the context menu, but don't let
  // subviews compete with single vs double clicks or take the keyboard focus.
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let hit = super.hitTest(point) else { return nil }
    if let event = NSApp.currentEvent, event.type == .leftMouseDown,
       !event.modifierFlags.contains(.control) { return self }
    return hit
  }

  override func mouseDown(with event: NSEvent) {
    let navigator = AppState.shared.navigator
    if event.clickCount == 2 {
      // The first Shift-click may have extended a range. Activate only the double-clicked card.
      AppState.shared.popup.acceptShelfItem(rootView.item, flags: event.modifierFlags, useSelection: false)
    } else if event.modifierFlags.contains(.shift) {
      navigator.extendShelfSelection(to: rootView.item)
    } else if event.modifierFlags.contains(.command) {
      if !rootView.item.isSelected || navigator.selection.count > 1 {
        navigator.addToSelection(item: rootView.item)
      }
    } else {
      navigator.select(item: rootView.item)
    }
  }
}

private struct ShelfCellView: View {
  let item: HistoryItemDecorator
  let index: Int
  private var app: AppState { .shared }

  var body: some View {
    ShelfCard(item: item, selected: item.isSelected, index: index)
      .id(item.id)
      .contextMenu {
        Button("Paste") { app.popup.acceptShelfItem(item, action: .paste) }
        Button("Paste as Plain Text") { app.popup.acceptShelfItem(item, action: .pastePlain) }
        Button("Copy") { app.popup.acceptShelfItem(item, action: .copy) }
        Divider()
        Button("Create Stack") { app.startShelfQueue(app.clipsForAction(item)) }
        Menu("Pinboard") {
          ForEach(app.history.shelfBoards) { board in
            let clips = app.clipsForAction(item)
            Button {
              app.history.toggleBoard(board.id, clips: clips)
            } label: {
              Label(board.name, systemImage: clips.allSatisfy { board.members.contains($0.boardKey) }
                    ? "checkmark" : "circle.fill")
            }
          }
          Button("New Pinboard…") { app.editBoard(adding: app.clipsForAction(item)) }
        }
        Divider()
        if item.item.imageData == nil && !item.hasFileURLs {
          Button("Edit…") { app.editShelfItem(item) }
        }
        Button("Rename…") { app.editShelfItem(item, rename: true) }
        Button("Preview") {
          app.navigator.select(item: item)
          if let panel = app.appDelegate?.panel, !panel.isShelfPreviewVisible { panel.toggleShelfPreview() }
        }
        Button(item.isPinned ? "Unpin" : "Pin") { app.history.togglePin(item) }
        Button("Delete", role: .destructive) { app.deleteFromShelf([item], lead: item) }
      }
      .accessibilityAction { app.popup.acceptShelfItem(item) }
  }
}
