import SwiftUI
import Defaults
import Settings

struct StorageSettingsPane: View {
  @Default(.enabledPasteboardTypes) private var enabledTypes
  @Default(.size) private var size
  @Default(.sortBy) private var sortBy
  @Default(.pinTo) private var pinTo
  @Default(.historyRetentionDays) private var retentionDays
  @State private var storageSize = Storage.shared.size
  @State private var proposedDays = 0
  @State private var confirmExpiration = false

  private func saves(_ type: StorageType) -> Binding<Bool> {
    Binding(get: { enabledTypes.isSuperset(of: type.types) }, set: { enabled in
      enabledTypes = enabled ? enabledTypes.union(type.types) : enabledTypes.subtracting(type.types)
    })
  }

  private var retentionChoice: Binding<Int> {
    Binding(get: { retentionDays }, set: { days in
      if days > 0 && (![7, 30, 90].contains(retentionDays) || days < retentionDays) {
        proposedDays = days
        confirmExpiration = true
      } else {
        retentionDays = days
      }
    })
  }

  private let sizeFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.minimum = 1
    formatter.maximum = 999
    return formatter
  }()

  var body: some View {
    Settings.Container(contentWidth: 500) {
      Settings.Section(bottomDivider: true, label: { Text("Save", tableName: "StorageSettings") }) {
        HStack(spacing: 15) {
          Toggle(isOn: saves(.text)) { Text("Text", tableName: "StorageSettings") }
          Toggle(isOn: saves(.images)) { Text("Images", tableName: "StorageSettings") }
          Toggle(isOn: saves(.files)) { Text("Files", tableName: "StorageSettings") }
        }
      }

      Settings.Section(label: { Text("Size", tableName: "StorageSettings") }) {
        HStack {
          TextField("", value: $size, formatter: sizeFormatter)
            .frame(width: 80)
            .accessibilityLabel(Text("Size", tableName: "StorageSettings"))
          Stepper("", value: $size, in: 1...999)
            .labelsHidden()
            .accessibilityLabel(Text("Size", tableName: "StorageSettings"))
          Text(storageSize)
            .foregroundStyle(.secondary)
            .controlSize(.small)
            .help(Text("CurrentSizeTooltip", tableName: "StorageSettings"))
            .onAppear { storageSize = Storage.shared.size }
        }
      }

      Settings.Section(bottomDivider: true, label: { Text("Keep history", tableName: "StorageSettings") }) {
        Picker("", selection: retentionChoice) {
          Text("7 days", tableName: "StorageSettings").tag(7)
          Text("30 days", tableName: "StorageSettings").tag(30)
          Text("90 days", tableName: "StorageSettings").tag(90)
          Text("No time limit", tableName: "StorageSettings").tag(0)
        }
        .labelsHidden()
        .accessibilityLabel(Text("Keep history", tableName: "StorageSettings"))
        .frame(width: 200, alignment: .leading)
        .alert(Text("Shorten clipboard history?", tableName: "StorageSettings"), isPresented: $confirmExpiration) {
          Button(role: .cancel) {} label: { Text("Cancel", tableName: "StorageSettings") }
          Button(role: .destructive) { retentionDays = proposedDays } label: {
            Text("Apply", tableName: "StorageSettings")
          }
        } message: {
          Text("Permanently delete unpinned clips last copied \(proposedDays) or more days ago?", tableName: "StorageSettings")
        }
        Text("Pinned clips are exempt from both limits.", tableName: "StorageSettings")
          .controlSize(.small)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: 312, alignment: .leading)
      }

      Settings.Section(label: { Text("SortBy", tableName: "StorageSettings") }) {
        Picker("", selection: $sortBy) {
          ForEach(Sorter.By.allCases) { mode in
            Text(mode.description)
          }
        }
        .labelsHidden()
        .frame(width: 200, alignment: .leading)
        .accessibilityLabel(Text("SortBy", tableName: "StorageSettings"))
      }

      Settings.Section(label: { Text("Pinned clips", tableName: "StorageSettings") }) {
        Picker("", selection: $pinTo) {
          Text("First", tableName: "StorageSettings").tag(PinsPosition.top)
          Text("Last", tableName: "StorageSettings").tag(PinsPosition.bottom)
        }
        .labelsHidden()
        .accessibilityLabel(Text("Pinned clips", tableName: "StorageSettings"))
        .pickerStyle(.segmented)
        .frame(width: 200)
      }
    }
  }
}

#Preview {
  StorageSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
