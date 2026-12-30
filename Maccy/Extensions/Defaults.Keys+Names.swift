import AppKit
import Defaults

nonisolated struct StorageType: Sendable {
  static let files = StorageType(types: [.fileURL])
  static let images = StorageType(types: [.png, .tiff, .jpeg, .heic])
  static let text = StorageType(types: [.html, .rtf, .string])
  static let all = StorageType(types: files.types + images.types + text.types)

  var types: [NSPasteboard.PasteboardType]
}

nonisolated extension Defaults.Keys {
#if DEBUG
  // UI Tests bundle preferences
  static let testingSuiteName = "\(Bundle.main.bundleIdentifier ?? "org.p0deje.Maccy").uitests"

  // When UI tests run with the `enable-testing` argument, window and pin
  // preferences are stored in a separate xcuitest bundle
  nonisolated(unsafe) private static let preferencesSuite: UserDefaults = AppDelegate.isTesting
    ? (UserDefaults(suiteName: testingSuiteName) ?? .standard)
    : .standard
#else
  nonisolated(unsafe) private static let preferencesSuite: UserDefaults = .standard
#endif

  static let clearOnQuit = Key<Bool>("clearOnQuit", default: false, suite: preferencesSuite)
  static let clearSystemClipboard = Key<Bool>("clearSystemClipboard", default: false, suite: preferencesSuite)
  static let clipboardCheckInterval = Key<Double>("clipboardCheckInterval", default: 0.5, suite: preferencesSuite)
  static let enabledPasteboardTypes = Key<Set<NSPasteboard.PasteboardType>>(
    "enabledPasteboardTypes", default: Set(StorageType.all.types), suite: preferencesSuite
  )
  static let ignoreAllAppsExceptListed = Key<Bool>("ignoreAllAppsExceptListed", default: false, suite: preferencesSuite)
  static let ignorePasswords = Key<Bool>("ignorePasswords", default: true, suite: preferencesSuite)
  static let historyRetentionDays = Key<Int>("historyRetentionDays", default: 0, suite: preferencesSuite)
  static let shelfPastePlain = Key<Bool>("shelfPastePlain", default: false, suite: preferencesSuite)
  static let shelfSeparator = Key<String>("shelfSeparator", default: "\n", suite: preferencesSuite)
  static let shelfBoards = Key<[ShelfBoard]>("shelfBoards", default: [], suite: preferencesSuite)
  static let ignoreEvents = Key<Bool>("ignoreEvents", default: false, suite: preferencesSuite)
  static let ignoreOnlyNextEvent = Key<Bool>("ignoreOnlyNextEvent", default: false, suite: preferencesSuite)
  static let ignoreRegexp = Key<[String]>("ignoreRegexp", default: [], suite: preferencesSuite)
  static let ignoredApps = Key<[String]>("ignoredApps", default: [], suite: preferencesSuite)
  static let ignoredPasteboardTypes = Key<Set<String>>(
    "ignoredPasteboardTypes",
    default: Set([
      "Pasteboard generator type",
      "com.typeit4me.clipping",
      "de.petermaurer.TransientPasteboardType"
    ]),
    suite: preferencesSuite
  )
  static let menuIcon = Key<MenuIcon>("menuIcon", default: .maccy, suite: preferencesSuite)
  static let migrations = Key<[String: Bool]>("migrations", default: [:], suite: preferencesSuite)
  static let pasteByDefault = Key<Bool>("pasteByDefault", default: true, suite: preferencesSuite)
  static let pinOrder = Key<PinOrder>("pinOrder", default: PinOrder(), suite: preferencesSuite)
  static let pinTo = Key<PinsPosition>("pinTo", default: .top, suite: preferencesSuite)
  static let shelfTheme = Key<String>("shelfTheme", default: "system", suite: preferencesSuite)
  static let shelfCardWidth = Key<Double>("shelfCardWidth", default: 240, suite: preferencesSuite)
  static let shelfHeight = Key<Double>("shelfHeight", default: 330, suite: preferencesSuite)
  static let searchMode = Key<Search.Mode>("searchMode", default: .exact, suite: preferencesSuite)
  static let showInStatusBar = Key<Bool>("showInStatusBar", default: true, suite: preferencesSuite)
  static let showRecentCopyInMenuBar = Key<Bool>("showRecentCopyInMenuBar", default: false, suite: preferencesSuite)
  static let showSpecialSymbols = Key<Bool>("showSpecialSymbols", default: true, suite: preferencesSuite)
  static let size = Key<Int>("historySize", default: 999, suite: preferencesSuite)
  static let sortBy = Key<Sorter.By>("sortBy", default: .lastCopiedAt, suite: preferencesSuite)
  static let suppressClearAlert = Key<Bool>("suppressClearAlert", default: false, suite: preferencesSuite)
}
