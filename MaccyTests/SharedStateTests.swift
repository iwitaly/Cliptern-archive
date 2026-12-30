import AppKit
import Carbon.HIToolbox
import Defaults
import Testing
@testable import Maccy

@Suite(.serialized)
enum SharedStateTests {}

extension SharedStateTests {
  @MainActor
  struct ShelfWindowTests {
    @Test("Shelf geometry preserves the complete lower edge on offset displays")
    func shelfGeometry() {
      let display = NSRect(x: -3440, y: 170, width: 3440, height: 1440)
      for (request, expected) in [(180, 220), (307, 307), (600, 400)] {
        let frame = FloatingPanel<ContentView>.shelfFrame(on: display, height: CGFloat(request))
        #expect(frame == NSRect(x: -3440, y: 170, width: 3440, height: CGFloat(expected)))
      }
    }

    @Test("Shelf spans the display, receives key events and prepares the selected paste format",
          arguments: [false, true])
    func navigateAndAccept(plain: Bool) throws {
      // Require the in-memory store and a private pasteboard before touching history.
      try #require(AppDelegate.isTesting && History.isRunningUnitTests)
      let board = Clipboard.shared.pasteboard
      try #require(board.name != .general)
      let app = AppState.shared
      let panel = try #require(app.appDelegate?.panel)
      let oldMode = Defaults[.shelfMode]
      let oldSize = Defaults[.size]
      Defaults[.shelfMode] = true
      Defaults[.size] = 32
      app.history.clearAll()
      board.clearContents()
      Clipboard.shared.changeCount = board.changeCount
      defer {
        app.history.searchQuery = ""
        app.navigator.select(item: nil)
        app.history.clearAll()
        board.clearContents()
        Clipboard.shared.changeCount = board.changeCount
        Defaults[.size] = oldSize
        Defaults[.shelfMode] = oldMode
      }

      let text = "Привет, shelf"
      let rich = NSAttributedString(string: text, attributes: [.foregroundColor: NSColor.red])
      let data = try #require(rich.rtf(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]))
      for index in 0..<20 {
        let value = index == 0 ? text : "Entry \(index)"
        let item = HistoryItem()
        try app.history.insertIntoStorage(item)
        item.contents = [HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(value.utf8))]
        if index == 0 {
          item.contents.append(HistoryItemContent(type: NSPasteboard.PasteboardType.rtf.rawValue, value: data))
        }
        item.title = value
        item.application = "com.apple.TextEdit"
        app.history.add(item)
      }

      // Dispatch inside the test host only. Never post events to the system.
      func press(_ code: Int, _ characters: String, flags: NSEvent.ModifierFlags = []) throws {
        let event = try #require(NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: panel.windowNumber, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code)
        ))
        panel.sendEvent(event)
      }

      app.popup.open(height: 0)
      try #require(panel.isPresented)
      let display = try #require(panel.screen)
      #expect(panel.frame.minX == display.frame.minX)
      #expect(panel.frame.minY == display.frame.minY)
      #expect(panel.frame.width == display.frame.width)
      let items = app.history.items.toArray()
      try #require(items.count == 20)
      #expect(app.navigator.leadHistoryItem == items.first)
      try press(kVK_RightArrow, "\u{F703}", flags: [.function, .numericPad])
      #expect(app.navigator.leadHistoryItem == items[1])
      try press(kVK_RightArrow, "\u{F703}", flags: [.function, .numericPad, .shift])
      try press(kVK_RightArrow, "\u{F703}", flags: .shift)
      #expect(app.navigator.selection.items == [items[1], items[2], items[3]])
      #expect(items[3].multiSelectionIndex == 2)
      try press(kVK_LeftArrow, "\u{F702}", flags: .shift)
      #expect(app.navigator.selection.items == [items[1], items[2]])
      #expect(!items[3].isSelected)
      try press(kVK_LeftArrow, "\u{F702}", flags: .shift)
      try press(kVK_LeftArrow, "\u{F702}", flags: .shift)
      try press(kVK_LeftArrow, "\u{F702}", flags: .shift)
      #expect(app.navigator.selection.items == [items[1], items[0]])
      #expect(items[0].multiSelectionIndex == 1)
      try press(kVK_RightArrow, "\u{F703}")
      #expect(app.navigator.selection.items == [items[1]])
      try press(kVK_LeftArrow, "\u{F702}")
      #expect(app.navigator.leadHistoryItem == items.first)
      try press(kVK_DownArrow, "\u{F701}", flags: .command)
      #expect(app.navigator.leadHistoryItem == items.last)
      #expect(app.navigator.scrollTarget == items.last?.id)

      // Exercise the actual scrolling implementation in a deterministic viewport.
      let scroller = ShelfScrollView(frame: NSRect(x: 0, y: 0, width: 900, height: 220))
      scroller.update(items: items, selected: app.navigator.leadSelection, cardWidth: 240)
      let document = try #require(scroller.documentView)
      #expect(scroller.contentView.bounds.minX > 0)
      #expect(scroller.contentView.bounds.maxX == document.frame.maxX)
      #expect(document.subviews.count < items.count)
      scroller.update(items: items, selected: items.first?.id, cardWidth: 240)
      #expect(scroller.contentView.bounds.minX == 0)
      try press(kVK_Space, " ")
      #expect(panel.isShelfPreviewVisible)
      try press(kVK_Escape, "\u{1B}")
      #expect(!panel.isShelfPreviewVisible)
      #expect(panel.isPresented)
      app.history.searchQuery = "shelf"
      #expect(app.history.items.count == 1)
      #expect(app.navigator.leadHistoryItem?.title == text)
      try press(kVK_Return, "\r", flags: plain ? .shift : [])
      #expect(!panel.isPresented)
      #expect(board.string(forType: .string) == text)
      #expect(board.string(forType: .source) == "com.apple.TextEdit")
      #expect(board.data(forType: .rtf) == (plain ? nil : data))

      app.history.searchQuery = ""
      app.popup.open(height: 0)
      let cards = app.history.items.toArray()
      let textIndex = try #require(cards.firstIndex(where: { $0.title == text }))
      let direction = textIndex > 0 ? -1 : 1
      app.navigator.select(item: cards[textIndex])
      try press(direction < 0 ? kVK_LeftArrow : kVK_RightArrow,
                direction < 0 ? "\u{F702}" : "\u{F703}", flags: .shift)
      let second = cards[textIndex + direction]
      #expect(app.navigator.selection.items == [cards[textIndex], second])
      try press(kVK_Return, "\r", flags: plain ? .shift : [])
      #expect(!panel.isPresented)
      #expect(board.string(forType: .string) == text + "\n" + second.title)
      #expect((board.data(forType: .rtf) == nil) == plain)
      #expect(Clipboard.shared.changeCount == board.changeCount)
    }
  }
}
