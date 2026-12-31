import SwiftUI
import Defaults
import Settings

struct AppearanceSettingsPane: View {
  @Default(.shelfTheme) private var theme
  @Default(.shelfCardWidth) private var cardWidth
  @Default(.shelfHeight) private var panelHeight
  @Default(.menuIcon) private var menuIcon
  @Default(.showInStatusBar) private var showInStatusBar

  var body: some View {
    Settings.Container(contentWidth: 500) {
      Settings.Section(bottomDivider: true, label: { Text("Theme", tableName: "AppearanceSettings") }) {
        Picker("", selection: $theme) {
          Text("System", tableName: "AppearanceSettings").tag("system")
          Text("Light", tableName: "AppearanceSettings").tag("light")
          Text("Dark", tableName: "AppearanceSettings").tag("dark")
        }
        .labelsHidden()
        .accessibilityLabel(Text("Theme", tableName: "AppearanceSettings"))
        .pickerStyle(.segmented)
        .frame(width: 300)
      }

      Settings.Section(label: { Text("Card width", tableName: "AppearanceSettings") }) {
        dimension($cardWidth, in: 160...320, label: "Card width")
      }

      Settings.Section(bottomDivider: true, label: { Text("Panel height", tableName: "AppearanceSettings") }) {
        dimension($panelHeight, in: 220...400, label: "Panel height")
      }

      Settings.Section(label: { Text("Menu bar", tableName: "AppearanceSettings") }) {
        HStack {
          Toggle(isOn: $showInStatusBar) {
            Text("ShowMenuIcon", tableName: "AppearanceSettings")
          }
          Picker("", selection: $menuIcon) {
            ForEach(MenuIcon.allCases) { icon in
              Image(nsImage: icon.image)
                .accessibilityLabel(Text(verbatim: icon == .maccy ? "Cliptern" : icon.rawValue.capitalized))
            }
          }
          .labelsHidden()
          .frame(width: 60)
          .disabled(!showInStatusBar)
          .controlSize(.small)
          .accessibilityLabel(Text("ShowMenuIcon", tableName: "AppearanceSettings"))
        }
        Defaults.Toggle(key: .showRecentCopyInMenuBar) {
          Text("ShowRecentCopyInMenuBar", tableName: "AppearanceSettings")
        }
        .disabled(!showInStatusBar)
      }
    }
  }

  private func dimension(
    _ value: Binding<Double>, in range: ClosedRange<Double>, label: LocalizedStringKey
  ) -> some View {
    HStack(spacing: 12) {
      Slider(value: value, in: range, step: 10)
        .accessibilityLabel(Text(label, tableName: "AppearanceSettings"))
      Text("\(Int(value.wrappedValue)) pt")
        .monospacedDigit()
        .frame(width: 58, alignment: .trailing)
    }
    .frame(width: 300)
  }
}

#Preview {
  AppearanceSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
