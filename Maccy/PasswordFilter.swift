/// Only look at application and pasteboard identifiers. Never inspect the secret.
nonisolated enum PasswordFilter {
  private static let identifiers: Set<String> = [
    "com.apple.passwords", "com.apple.keychainaccess",
    "com.1password.1password", "com.agilebits.onepassword", "com.agilebits.onepassword7",
    "com.agilebits.onepassword-osx", "com.agilebits.onepassword7-osx",
    "com.bitwarden.desktop", "com.bitwarden.desktop.mas", "com.dashlane.dashlanephonefinal",
    "org.keepassxc.keepassxc", "net.antelle.keeweb", "me.proton.pass", "com.lastpass.lastpass"
  ]

  static func isManager(_ identifier: String) -> Bool {
    guard !identifier.isEmpty, identifier.utf8.count <= 255 else { return false }
    let value = identifier.lowercased()
    if identifiers.contains(value) { return true }
    return value.hasPrefix("com.1password.") || value.hasPrefix("com.agilebits.onepassword")
  }
}
