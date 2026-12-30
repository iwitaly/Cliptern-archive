import AppKit

struct Accessibility {
  static var allowed: Bool { CGPreflightPostEventAccess() }

  /// Ask for permission to post the paste keystroke, rather than assuming
  /// the older Accessibility preference pane exists on this macOS version.
  @discardableResult
  static func check() -> Bool {
    allowed || CGRequestPostEventAccess()
  }
}
