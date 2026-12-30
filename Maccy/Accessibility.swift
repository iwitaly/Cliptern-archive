import AppKit
@preconcurrency import ApplicationServices

struct Accessibility {
  static var allowed: Bool { CGPreflightPostEventAccess() }

  @discardableResult
  static func check() -> Bool { allowed || CGRequestPostEventAccess() }

  // macOS 27.3 distinguishes access to a particular app from permission to
  // post global events. The shelf only posts to its original destination PID.
  static func allowsPaste(into target: NSRunningApplication?) -> Bool {
    if allowed { return true }
    guard #available(macOS 27.3, *), let bundle = target?.bundleIdentifier else { return false }
    let options = [kAXTrustedCheckOptionTargetBundleIdentifier as String: bundle]
    return AXIsProcessTrustedWithOptions(options as CFDictionary)
  }

  static func showPasteSettings(for target: NSRunningApplication?) {
    if #available(macOS 27.3, *), let bundle = target?.bundleIdentifier {
      let options: [String: Any] = [
        kAXTrustedCheckOptionTargetBundleIdentifier as String: bundle,
        kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
      ]
      if AXIsProcessTrustedWithOptions(options as CFDictionary) && allowed { return }
    } else if check() {
      return
    }
    let path = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
    if let url = URL(string: path) { NSWorkspace.shared.open(url) }
  }
}
