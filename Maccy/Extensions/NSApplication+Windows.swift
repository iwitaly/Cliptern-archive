import AppKit

extension NSApplication {
  var alertWindow: NSWindow? { windows.first { $0.className == "_NSAlertPanel" } }
}
