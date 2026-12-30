import SwiftUI
import Defaults

struct IgnoreSettingsPane: View {
  @Default(.ignoreEvents) private var paused
  @Default(.clearSystemClipboard) private var clearClipboard
  @State private var confirmClear = false
  @State private var includePins = false

  private var pauseRecording: Binding<Bool> {
    Binding(get: { paused }, set: { value in
      // A manual pause always persists until the user resumes recording.
      Defaults[.ignoreOnlyNextEvent] = false
      paused = value
    })
  }

  private var clearMessage: String {
    let warning = includePins
      ? String(localized: "All clips, including pins and pinboards, will be permanently deleted.", table: "IgnoreSettings")
      : String(localized: "Unpinned clips will be permanently deleted. Pins and pinboards will stay.", table: "IgnoreSettings")
    guard clearClipboard else { return warning }
    return warning + " " + String(localized: "The system clipboard will also be cleared.", table: "IgnoreSettings")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 8) {
        Toggle(isOn: pauseRecording) {
          Text("Pause clipboard history", tableName: "IgnoreSettings")
        }
        .help(Text("TurnOffViaMenuIconDescription", tableName: "AdvancedSettings"))

        Defaults.Toggle(key: .ignorePasswords) {
          Text("IgnorePasswords", tableName: "IgnoreSettings")
        }
        .accessibilityIdentifier("ignore-passwords")
        Text("IgnorePasswordsHelp", tableName: "IgnoreSettings")
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .toggleStyle(.switch)

      TabView {
        IgnoreApplicationsSettingsView()
          .tabItem { Text("ApplicationsTab", tableName: "IgnoreSettings") }
        IgnorePasteboardTypesSettingsView()
          .tabItem { Text("PasteboardTypesTab", tableName: "IgnoreSettings") }
        IgnoreRegexpsSettingsView()
          .tabItem { Text("RegexpTab", tableName: "IgnoreSettings") }
      }
      .frame(height: 250)

      VStack(alignment: .leading, spacing: 8) {
        Defaults.Toggle(key: .clearOnQuit) {
          Text("ClearHistoryOnQuit", tableName: "AdvancedSettings")
        }
        .help(Text("ClearHistoryOnQuitTooltip", tableName: "AdvancedSettings"))
        Toggle(isOn: $clearClipboard) {
          Text("ClearSystemClipboard", tableName: "AdvancedSettings")
        }
        .help(Text("ClearSystemClipboardTooltip", tableName: "AdvancedSettings"))
      }

      HStack {
        Button {
          includePins = false
          confirmClear = true
        } label: {
          Text("Clear History…", tableName: "IgnoreSettings")
        }
        Button {
          includePins = true
          confirmClear = true
        } label: {
          Text("Clear Everything…", tableName: "IgnoreSettings")
        }
      }
      .alert(
        includePins ? Text("Clear everything?", tableName: "IgnoreSettings")
          : Text("Clear unpinned history?", tableName: "IgnoreSettings"),
        isPresented: $confirmClear
      ) {
        Button(role: .cancel) {} label: { Text("Cancel", tableName: "IgnoreSettings") }
        Button(role: .destructive) {
          if includePins {
            AppState.shared.history.clearAll()
          } else {
            AppState.shared.history.clear()
          }
        } label: {
          Text("Clear", tableName: "IgnoreSettings")
        }
      } message: {
        Text(clearMessage)
      }
    }
    .frame(width: 500)
    .padding(.horizontal, 30)
    .padding(.vertical, 20)
  }
}

#Preview {
  IgnoreSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
