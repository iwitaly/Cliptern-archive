import SwiftUI
import Defaults
import KeyboardShortcuts
import LaunchAtLogin
import Settings

struct GeneralSettingsPane: View {
  private let notificationsURL = URL(
    string: "x-apple.systempreferences:com.apple.preference.notifications?id=\(Bundle.main.bundleIdentifier ?? "")"
  )

  @Default(.shelfMode) private var shelfMode
  @Default(.shelfPastePlain) private var shelfPastePlain
  @Default(.shelfSeparator) private var shelfSeparator
  @Default(.searchMode) private var searchMode

  @State private var copyModifier = HistoryItemAction.copy.modifierFlags.description
  @State private var pasteModifier = HistoryItemAction.paste.modifierFlags.description
  @State private var pasteWithoutFormatting = HistoryItemAction.pasteWithoutFormatting.modifierFlags.description


  var body: some View {
    Settings.Container(contentWidth: 450) {
      Settings.Section(title: "", bottomDivider: true) {
        LaunchAtLogin.Toggle {
          Text("LaunchAtLogin", tableName: "GeneralSettings")
        }
        Text("Local build • automatic updates disabled")
          .foregroundStyle(.secondary)
      }

      Settings.Section(label: { Text("Open", tableName: "GeneralSettings") }) {
        KeyboardShortcuts.Recorder(for: .popup, onChange: { newShortcut in
          if newShortcut == nil {
            // No shortcut is recorded. Remove keys monitor
            AppState.shared.popup.deinitEventsMonitor()
          } else {
            // User is using shortcut. Ensure keys monitor is initialized
            AppState.shared.popup.initEventsMonitor()
          }
        })
          .help(shelfMode ? Text("Open or close the shelf (default ⇧⌘V)") : Text("OpenTooltip", tableName: "GeneralSettings"))
          .accessibilityLabel(Text("Open", tableName: "GeneralSettings"))
      }

      Settings.Section(label: { Text("Pin", tableName: "GeneralSettings") }) {
        KeyboardShortcuts.Recorder(for: .pin)
          .help(Text("PinTooltip", tableName: "GeneralSettings"))
          .accessibilityLabel(Text("Pin", tableName: "GeneralSettings"))
      }
      Settings.Section(label: { Text("Delete", tableName: "GeneralSettings") }
      ) {
        KeyboardShortcuts.Recorder(for: .delete)
          .help(Text("DeleteTooltip", tableName: "GeneralSettings"))
          .accessibilityLabel(Text("Delete", tableName: "GeneralSettings"))
      }
      Settings.Section(
        bottomDivider: true,
        label: { Text("ShowPreview", tableName: "GeneralSettings") }
      ) {
        KeyboardShortcuts.Recorder(for: .togglePreview)
          .help(Text("ShowPreviewTooltip", tableName: "GeneralSettings"))
          .accessibilityLabel(Text("ShowPreview", tableName: "GeneralSettings"))
      }

      Settings.Section(
        bottomDivider: true,
        label: { Text("Search", tableName: "GeneralSettings") }
      ) {
        Picker("", selection: $searchMode) {
          ForEach(Search.Mode.allCases) { mode in
            Text(mode.description)
          }
        }
        .labelsHidden()
        .accessibilityLabel(Text("Search", tableName: "GeneralSettings"))
        .frame(width: 180, alignment: .leading)
      }

      Settings.Section(
        bottomDivider: !shelfMode,
        label: { shelfMode ? Text("Paste format") : Text("Behavior", tableName: "GeneralSettings") }
      ) {
        if shelfMode {
          Picker("Paste format", selection: $shelfPastePlain) {
            Text("Original").tag(false)
            Text("Plain text").tag(true)
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .frame(width: 250)

          Text("Return or double-click uses this format. Hold Shift to switch formats. ⌘C copies the original.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          Defaults.Toggle(key: .pasteByDefault) {
            Text("PasteAutomatically", tableName: "GeneralSettings")
          }
          .onChange(refreshModifiers)
          .fixedSize()

          Defaults.Toggle(key: .removeFormattingByDefault) {
            Text("PasteWithoutFormatting", tableName: "GeneralSettings")
          }
          .onChange(refreshModifiers)
          .fixedSize()

          Text(String(
            format: NSLocalizedString("Modifiers", tableName: "GeneralSettings", comment: ""),
            copyModifier, pasteModifier, pasteWithoutFormatting
          ))
          .fixedSize(horizontal: false, vertical: true)
          .foregroundStyle(.gray)
          .controlSize(.small)
        }
      }

      Settings.Section(title: shelfMode ? "Join text clips" : "", bottomDivider: shelfMode) {
        if shelfMode {
          Picker("Join text clips", selection: $shelfSeparator) {
            Text("New line").tag(ShelfSeparator.newLine.rawValue)
            Text("Space").tag(ShelfSeparator.space.rawValue)
            Text("Comma").tag(ShelfSeparator.comma.rawValue)
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .frame(width: 250)
          .help("Separate selected text clips with a new line, a space, or a comma and a space.")
        }
      }

      Settings.Section(title: "") {
        if let notificationsURL = notificationsURL {
          Link(destination: notificationsURL, label: {
            Text("NotificationsAndSounds", tableName: "GeneralSettings")
          })
        }
      }
    }
  }

  private func refreshModifiers(_ sender: Sendable) {
    copyModifier = HistoryItemAction.copy.modifierFlags.description
    pasteModifier = HistoryItemAction.paste.modifierFlags.description
    pasteWithoutFormatting = HistoryItemAction.pasteWithoutFormatting.modifierFlags.description
  }
}

#Preview {
  GeneralSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
