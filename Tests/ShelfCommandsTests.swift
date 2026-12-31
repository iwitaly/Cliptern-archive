// Run from the repository root, without starting the app, reading the clipboard,
// requesting permissions, or posting any keyboard events:
// swiftc Maccy/ShelfCommands.swift Tests/ShelfCommandsTests.swift -o /tmp/test-shelf && /tmp/test-shelf
import AppKit
import Carbon.HIToolbox

@main
struct ShelfCommandsTests {
  private struct Clip: Identifiable, Equatable, ShelfTextSource {
    let id: Int
    let text: String?
    var rtf: NSAttributedString?
    var html: NSAttributedString?
  }

  @MainActor
  static func main() {
    func command(
      _ key: Int,
      _ flags: NSEvent.ModifierFlags = [],
      searchEmpty: Bool = true,
      preview: Bool = false,
      pastePlainByDefault: Bool = false
    ) -> ShelfCommand? {
      ShelfCommand.resolve(
        keyCode: key, modifiers: flags, searchEmpty: searchEmpty, previewVisible: preview,
        pastePlainByDefault: pastePlainByDefault
      )
    }

    for key in [kVK_Return, kVK_ANSI_KeypadEnter] {
      precondition(command(key) == .accept(.paste))
      precondition(command(key, [.shift, .numericPad, .capsLock]) == .accept(.pastePlain))
      precondition(command(key, [.option, .function]) == .accept(.copy))
      precondition(command(key, pastePlainByDefault: true) == .accept(.pastePlain))
      precondition(command(key, [.shift, .numericPad], pastePlainByDefault: true) == .accept(.paste))
      precondition(command(key, [.option, .shift], pastePlainByDefault: true) == .accept(.copy))
    }
    precondition(command(kVK_ANSI_C, .command) == .accept(.copy))
    precondition(command(kVK_ANSI_C, [.command, .shift]) == .stack)
    precondition(command(kVK_ANSI_N, [.command, .shift]) == .newBoard)
    precondition(command(kVK_ANSI_N, .command) == .newText)
    precondition(command(kVK_ANSI_R, .command) == .rename)
    precondition(command(kVK_ANSI_E, .command) == .edit)
    precondition(command(kVK_ANSI_C, .command, pastePlainByDefault: true) == .accept(.copy))
    precondition(command(kVK_ANSI_V, .command) == nil)
    precondition(command(kVK_ANSI_F, .command) == .search)
    precondition(command(kVK_ANSI_F) == nil)
    precondition(command(kVK_Escape, preview: true) == .dismiss)
    precondition(command(kVK_Delete) == .deleteSelection)
    precondition(command(kVK_Delete, .capsLock, preview: true) == .deleteSelection)
    precondition(command(kVK_Delete, searchEmpty: false) == nil)
    for modifier: NSEvent.ModifierFlags in [.shift, .command, .option, .control] {
      precondition(command(kVK_Delete, modifier) == nil)
    }
    precondition(command(kVK_ANSI_Z, .command) == .undoDeletion)
    precondition(command(kVK_ANSI_Z, [.command, .capsLock], preview: true) == .undoDeletion)
    precondition(command(kVK_ANSI_Z, .command, searchEmpty: false) == nil)
    for flags: NSEvent.ModifierFlags in [[], .control, [.command, .shift], [.command, .option], [.command, .control]] {
      precondition(command(kVK_ANSI_Z, flags) == nil)
    }
    precondition(command(kVK_Space) == .preview)
    precondition(command(kVK_Space, searchEmpty: false) == nil)
    precondition(command(kVK_Space, searchEmpty: false, preview: true) == .preview)

    let keys = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    for (index, key) in keys.enumerated() {
      precondition(command(key) == nil)
      precondition(command(key, [.command, .capsLock]) == .accept(.paste, index: index))
      precondition(command(key, [.command, .shift]) == .accept(.pastePlain, index: index))
      precondition(command(key, .command, pastePlainByDefault: true) == .accept(.pastePlain, index: index))
      precondition(command(key, [.command, .shift], pastePlainByDefault: true) == .accept(.paste, index: index))
    }

    precondition(command(kVK_LeftArrow, [.function, .numericPad]) == .navigate(.previous))
    for key in [kVK_LeftArrow, kVK_UpArrow] {
      precondition(command(key, [.function, .numericPad, .shift]) == .extend(.previous))
    }
    for key in [kVK_RightArrow, kVK_DownArrow] {
      precondition(command(key, [.shift, .capsLock], searchEmpty: false) == .extend(.next))
    }
    precondition(command(kVK_UpArrow, searchEmpty: false) == .navigate(.previous))
    precondition(command(kVK_DownArrow) == .navigate(.next))
    precondition(command(kVK_RightArrow, preview: true) == .navigate(.next))
    precondition(command(kVK_UpArrow, .command) == .navigate(.first))
    precondition(command(kVK_DownArrow, [.command, .function]) == .navigate(.last))
    typealias Move = ShelfCommand.Navigation
    precondition(Move.next.index(from: nil, count: 0) == nil)
    precondition(Move.next.index(from: nil, count: 30) == 0)
    precondition(Move.previous.index(from: 0, count: 30) == 0)
    precondition(Move.previous.index(from: 20, count: 30) == 19)
    precondition(Move.next.index(from: 20, count: 30) == 21)
    precondition(Move.next.index(from: 29, count: 30) == 29)
    precondition(Move.first.index(from: 15, count: 30) == 0)
    precondition(Move.last.index(from: 15, count: 30) == 29)

    let styled = NSAttributedString(string: "Текст\n🎯", attributes: [.underlineStyle: 1])
    let html = NSAttributedString(string: "HTML")
    precondition(ShelfAction.plainText("plain", rtf: styled, html: html) == "plain")
    precondition(ShelfAction.plainText(nil, rtf: styled, html: html) == "Текст\n🎯")
    precondition(ShelfAction.plainText("", rtf: nil, html: html) == "HTML")
    precondition(ShelfAction.plainText(nil, rtf: nil, html: nil) == nil)
    for separator in [ShelfSeparator.newLine, .space, .comma] {
      let text = NSMutableAttributedString()
      separator.append(NSAttributedString(string: "First\r\n"), to: text)
      separator.append(styled, to: text)
      separator.append(NSAttributedString(string: "Third"), to: text)
      let firstBreak = separator == .newLine ? "\r\n" : separator.rawValue
      precondition(text.string == "First" + firstBreak + styled.string + separator.rawValue + "Third")
      let start = (text.string as NSString).range(of: "Текст").location
      precondition(text.attribute(.underlineStyle, at: start, effectiveRange: nil) as? Int == 1)
    }
    let list = NSMutableAttributedString(string: "🍑")
    ShelfSeparator.comma.append(NSAttributedString(string: "\n🍒"), to: list)
    precondition(list.string == "🍑, 🍒")

    testSelectionAndPasteOrder()
    testPasteRepresentations()
    print("Passed shelf shortcuts, navigation, range selection, search, paste order, formats and separators.")
  }

  @MainActor
  private static func testSelectionAndPasteOrder() {
    let cards = (0...4).map { Clip(id: $0, text: String($0)) }
    var selected = [cards[2]]

    func extend(_ key: Int, expected: [Int]) {
      let command = ShelfCommand.resolve(
        keyCode: key, modifiers: [.shift, .function, .numericPad],
        searchEmpty: false, previewVisible: false, pastePlainByDefault: false
      )
      guard case .extend(let move) = command,
            let anchor = selected.first, let lead = selected.last,
            let index = move.index(from: cards.firstIndex(of: lead), count: cards.count),
            let range = ShelfSelection.range(from: anchor, to: cards[index], in: cards) else {
        preconditionFailure("Shift-arrow must resolve to a valid selection")
      }
      selected = range
      precondition(selected.map(\.id) == expected)
    }

    extend(kVK_RightArrow, expected: [2, 3])
    extend(kVK_DownArrow, expected: [2, 3, 4])
    extend(kVK_RightArrow, expected: [2, 3, 4])
    extend(kVK_LeftArrow, expected: [2, 3])
    extend(kVK_UpArrow, expected: [2])
    extend(kVK_UpArrow, expected: [2, 1])
    extend(kVK_LeftArrow, expected: [2, 1, 0])
    extend(kVK_LeftArrow, expected: [2, 1, 0])
    precondition(ShelfSelection.range(from: cards[2], to: cards[0], in: cards[1...]) == nil)

    func clips(_ index: Int, visible: [Clip]? = nil, useSelection: Bool = true) -> [Clip]? {
      ShelfSelection.clips(
        for: cards[index], selection: selected, visible: visible ?? cards, useSelection: useSelection
      )
    }
    precondition(clips(0) == selected)
    precondition(clips(2, useSelection: false) == [cards[2]])
    precondition(clips(3) == [cards[3]])
    precondition(clips(0, visible: []) == nil)
    precondition(clips(0, visible: [cards[0], cards[1]]) == nil)
    precondition(clips(2, visible: [cards[0]], useSelection: false) == nil)
    for action in [ShelfAction.paste, .pastePlain, .copy] {
      for separator in [ShelfSeparator.newLine, .comma, .space] {
        let object = action.joinedText(selected, separator: separator)
        let expected = ["2", "1", "0"].joined(separator: separator.rawValue)
        precondition(object?.string(forType: .string) == expected)
        precondition(object?.data(forType: .rtf) == nil)
      }
    }
    // Noncontiguous Command-click selections retain the order of clicks.
    selected = [cards[3], cards[0], cards[2]]
    precondition(clips(0) == selected)
  }

  @MainActor
  private static func testPasteRepresentations() {
    let styled = NSAttributedString(string: "Bold", attributes: [.underlineStyle: 1])
    let clips = [Clip(id: 1, text: "Plain", rtf: styled), Clip(id: 2, text: "End")]
    for action in [ShelfAction.paste, .copy] {
      guard let object = action.joinedText(clips, separator: .comma),
            let data = object.data(forType: .rtf),
            let rich = NSAttributedString(rtf: data, documentAttributes: nil) else {
        preconditionFailure("Original format must include RTF")
      }
      precondition(object.string(forType: .string) == "Bold, End")
      precondition(rich.string == "Bold, End")
      precondition(rich.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == 1)
    }
    let plain = ShelfAction.pastePlain.joinedText(clips, separator: .space)
    precondition(plain?.string(forType: .string) == "Plain End")
    precondition(plain?.types == [.string])
    let fallback = [Clip(id: 1, text: nil, rtf: styled), Clip(id: 2, text: nil, html: styled)]
    let converted = ShelfAction.pastePlain.joinedText(fallback, separator: .newLine)
    precondition(converted?.string(forType: .string) == "Bold\nBold")
    precondition(converted?.types == [.string])
    precondition(ShelfAction.paste.joinedText([Clip](), separator: .space) == nil)
    precondition(ShelfAction.paste.joinedText(clips + [Clip(id: 3, text: nil)], separator: .space) == nil)
  }
}
