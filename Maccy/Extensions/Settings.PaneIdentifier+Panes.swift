import Settings
import SwiftUI

@MainActor
enum MaccySettings {
  static func makeWindowController() -> SettingsWindowController {
    // Preserve the stored tab identifiers when updating from older builds.
    SettingsWindowController(panes: [
      pane("general", table: "GeneralSettings", symbol: "gearshape", content: GeneralSettingsPane()),
      pane("appearance", table: "AppearanceSettings", symbol: "paintpalette", content: AppearanceSettingsPane()),
      pane("storage", table: "StorageSettings", symbol: "clock.arrow.circlepath", content: StorageSettingsPane()),
      pane("ignore", table: "IgnoreSettings", symbol: "hand.raised", content: IgnoreSettingsPane())
    ])
  }

  private static func pane(
    _ identifier: String, table: String, symbol: String, content: some View
  ) -> SettingsPane {
    let title = NSLocalizedString("Title", tableName: table, comment: "")
    return Settings.Pane(
      identifier: Settings.PaneIdentifier(identifier),
      title: title,
      toolbarIcon: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage()
    ) {
      content.frame(minWidth: 560)
    }.asSettingsPane()
  }
}
