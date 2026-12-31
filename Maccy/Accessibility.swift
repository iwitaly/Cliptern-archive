import AppKit
@preconcurrency import ApplicationServices

struct Accessibility {
  static var allowed: Bool { CGPreflightPostEventAccess() }

  @discardableResult
  static func check() -> Bool { allowed || CGRequestPostEventAccess() }

  // Older SDKs do not declare the per-app option. Read the public constant
  // from the running system instead of guessing the dictionary key.
  @available(macOS 27.3, *)
  private static var targetOption: String? {
    #if compiler(>=6.4.4)
    return kAXTrustedCheckOptionTargetBundleIdentifier as String
    #else
    guard let service = CFBundleGetBundleWithIdentifier("com.apple.ApplicationServices" as CFString),
          let symbol = CFBundleGetDataPointerForName(
            service, "kAXTrustedCheckOptionTargetBundleIdentifier" as CFString
          ) else { return nil }
    return symbol.load(as: Unmanaged<CFString>.self).takeUnretainedValue() as String
    #endif
  }

  // macOS 27.3 distinguishes access to a particular app from permission to
  // post global events. The shelf only posts to its original destination PID.
  static func allowsPaste(into target: NSRunningApplication?) -> Bool {
    if allowed { return true }
    guard #available(macOS 27.3, *), let bundle = target?.bundleIdentifier, let targetOption else { return false }
    let options = [targetOption: bundle]
    return AXIsProcessTrustedWithOptions(options as CFDictionary)
  }

  static func showPasteSettings(for target: NSRunningApplication?) {
    if #available(macOS 27.3, *) {
      if let bundle = target?.bundleIdentifier, let targetOption {
        let options: [String: Any] = [
          targetOption: bundle,
          kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ]
        if AXIsProcessTrustedWithOptions(options as CFDictionary) && allowsPaste(into: target) { return }
      }
    } else if check() {
      return
    }
    let path = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
    if let url = URL(string: path) { NSWorkspace.shared.open(url) }
  }
}
