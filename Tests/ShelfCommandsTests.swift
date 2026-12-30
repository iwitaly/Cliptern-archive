// Run from the repository root, without starting the app, reading the clipboard,
// requesting permissions, or posting any keyboard events:
// swiftc Maccy/ShelfCommands.swift Tests/ShelfCommandsTests.swift -o .build/test-shelf && .build/test-shelf
import AppKit
import Carbon.HIToolbox

@main
struct ShelfCommandsTests {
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
    print("Passed shelf shortcut, navigation, search, paste formatting and separator tests.")
  }
}
