import AppKit
import Carbon.HIToolbox

/// Explicit menu actions are literal. Shortcuts and double-clicks use the shelf preference.
enum ShelfAction: Equatable {
  case paste
  case pastePlain
  case copy

  init(flags: NSEvent.ModifierFlags, pastePlainByDefault: Bool) {
    if flags.contains(.option) {
      self = .copy
    } else {
      self = flags.contains(.shift) != pastePlainByDefault ? .pastePlain : .paste
    }
  }

  // Many apps provide a plain representation along with rich text. Only decode
  // rich formats if necessary, and leave images and files without text intact.
  static func plainText(
    _ string: String?,
    rtf: @autoclosure () -> NSAttributedString?,
    html: @autoclosure () -> NSAttributedString?
  ) -> String? {
    if let string, !string.isEmpty { return string }
    if let text = rtf()?.string, !text.isEmpty { return text }
    if let text = html()?.string, !text.isEmpty { return text }
    return nil
  }
}

enum ShelfSeparator: String {
  case newLine = "\n"
  case space = " "
  case comma = ", "

  func append(_ part: NSAttributedString, to text: NSMutableAttributedString) {
    guard text.length > 0 else {
      text.append(part)
      return
    }
    // Editors often include a line break with a copied paragraph. Replace
    // only that boundary for inline separators, preserving styles and CRLF.
    func lineBreakLength(_ character: Character?) -> Int {
      guard let character, character.isNewline else { return 0 }
      return character.utf16.count
    }
    let left = lineBreakLength(text.string.last)
    let right = lineBreakLength(part.string.first)
    let boundary = NSRange(location: text.length - left, length: left + right)
    text.append(part)
    if self != .newLine || boundary.length == 0 {
      text.replaceCharacters(in: boundary, with: NSAttributedString(string: rawValue))
    }
  }
}

enum ShelfCommand: Equatable {
  enum Navigation {
    case previous, next, first, last

    func index(from selection: Int?, count: Int) -> Int? {
      guard count > 0 else { return nil }
      switch self {
      case .first: return 0
      case .last: return count - 1
      case .previous: return max(0, (selection ?? 0) - 1)
      case .next: return min(count - 1, (selection ?? -1) + 1)
      }
    }
  }

  case navigate(Navigation)
  case extend(Navigation)
  case accept(ShelfAction, index: Int? = nil)
  case dismiss
  case preview
  case search
  case edit, rename, newText, newBoard, stack

  // Physical key codes keep shortcuts stable on Latin and Cyrillic layouts.
  // The key codes for 5 and 6 are not in numeric order.
  private static let digits = [
    kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
    kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9
  ]

  static func resolve(
    keyCode: Int,
    modifiers: NSEvent.ModifierFlags,
    searchEmpty: Bool,
    previewVisible: Bool,
    pastePlainByDefault: Bool
  ) -> ShelfCommand? {
    let flags = modifiers.intersection(.deviceIndependentFlagsMask)
      .subtracting([.capsLock, .numericPad, .function])
    switch (keyCode, flags) {
    case (kVK_LeftArrow, []), (kVK_UpArrow, []): return .navigate(.previous)
    case (kVK_RightArrow, []), (kVK_DownArrow, []): return .navigate(.next)
    case (kVK_LeftArrow, .shift), (kVK_UpArrow, .shift): return .extend(.previous)
    case (kVK_RightArrow, .shift), (kVK_DownArrow, .shift): return .extend(.next)
    case (kVK_UpArrow, .command): return .navigate(.first)
    case (kVK_DownArrow, .command): return .navigate(.last)
    case (kVK_Return, _), (kVK_ANSI_KeypadEnter, _):
      return .accept(ShelfAction(flags: flags, pastePlainByDefault: pastePlainByDefault))
    case (kVK_Escape, _): return .dismiss
    case (kVK_Space, []) where searchEmpty || previewVisible: return .preview
    case (kVK_ANSI_F, .command): return .search
    case (kVK_ANSI_E, .command): return .edit
    case (kVK_ANSI_R, .command): return .rename
    case (kVK_ANSI_N, .command): return .newText
    case (kVK_ANSI_N, [.command, .shift]): return .newBoard
    case (kVK_ANSI_C, [.command, .shift]): return .stack
    case (kVK_ANSI_C, .command): return .accept(.copy)
    default:
      guard flags == .command || flags == [.command, .shift],
            let index = digits.firstIndex(of: keyCode) else { return nil }
      return .accept(ShelfAction(flags: flags, pastePlainByDefault: pastePlainByDefault), index: index)
    }
  }
}
