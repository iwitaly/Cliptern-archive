import AppIntents
import AppKit
import Defaults

struct Select: AppIntent, CustomIntentMigratedAppIntent {
  static let intentClassName = "SelectIntent"

  static let title: LocalizedStringResource = "Select Item in Clipboard History"
  static let description = IntentDescription("""
  Selects an item in Cliptern clipboard history.
  Depending on your Cliptern settings, this may also paste the selected item.
  """)

  static var parameterSummary: some ParameterSummary {
    Summary("Select \(\.$number) Item in Clipboard History")
  }

  @Parameter(title: "Number", default: 1, requestValueDialog: "What is the number of the item?")
  var number: Int

  func perform() async throws -> some IntentResult & ReturnsValue<String> {
    let value = try await MainActor.run { () -> String in
      let items = AppState.shared.history.items
      guard number > 0, number <= items.count else {
        throw AppIntentError.notFound
      }

      let card = items[number - 1]
      let title = card.title
      if let action = ShelfAction(shortcutModifiers: .currentModifierFlags) {
        AppState.shared.popup.close()
        Clipboard.shared.copy(card.item, removeFormatting: action == .pastePlain)
        if action != .copy { Clipboard.shared.paste() }
        AppState.shared.history.searchQuery = ""
      }
      return title
    }

    return .result(value: value)
  }
}
