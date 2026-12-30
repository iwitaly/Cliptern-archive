import SwiftUI
import Defaults

struct IgnoreSettingsPane: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Defaults.Toggle(key: .ignorePasswords) {
          Text("IgnorePasswords", tableName: "IgnoreSettings")
        }
        .toggleStyle(.switch)
        .accessibilityIdentifier("ignore-passwords")
        Text("IgnorePasswordsHelp", tableName: "IgnoreSettings")
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, 8)
      TabView {
        IgnoreApplicationsSettingsView()
          .tabItem {
            Text("ApplicationsTab", tableName: "IgnoreSettings")
          }
        IgnorePasteboardTypesSettingsView()
          .tabItem {
            Text("PasteboardTypesTab", tableName: "IgnoreSettings")
          }
        IgnoreRegexpsSettingsView()
          .tabItem {
            Text("RegexpTab", tableName: "IgnoreSettings")
          }
      }
    }
    .frame(width: 500).frame(minHeight: 455)
    .padding()
  }
}

#Preview {
  IgnoreSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
