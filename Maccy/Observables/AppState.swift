import AppKit
import Defaults
import Foundation
import Settings
import SwiftUI

@Observable
class AppState: Sendable {
  static let shared = AppState(history: History.shared)

  weak var appDelegate: AppDelegate?
  let popup = Popup()
  let history: History
  let navigator: NavigationManager

  var isEditingItem: Bool = false
  var boardRequest: BoardRequest?
  var shelfEditorRequest: ShelfEditor.Request?
  var suppressPopupAutoClose: Bool { isEditingItem }

  var menuIconText: String {
    var title = history.firstUnpinnedItem?.text.shortened(to: 100)
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    title.unicodeScalars.removeAll(where: CharacterSet.newlines.contains)
    return title.shortened(to: 20)
  }

  private var settingsWindowController: SettingsWindowController?

  init(history: History) {
    self.history = history
    navigator = NavigationManager(history: history)
  }

  @MainActor
  func togglePin() {
    withTransaction(Transaction()) {
      navigator.selection.forEach { _, item in
        history.togglePin(item)
      }
    }
  }

  @MainActor
  func deleteSelection() {
    guard let leadItem = navigator.leadHistoryItem else { return }
    // Filters can change before the view has reconciled its selection.
    let visible = history.items
    let selected = navigator.selection.items
    let visibleIDs = Set(visible.map(\.id))
    guard selected.allSatisfy({ visibleIDs.contains($0.id) }) else { return }
    let nextUnselectedItem = visible.nearest(to: leadItem) { !$0.isSelected }

    withTransaction(Transaction()) {
      for item in selected { history.delete(item) }
      navigator.select(item: nextUnselectedItem)
    }
  }

  @MainActor
  func openPreferences() {
    if settingsWindowController == nil {
      settingsWindowController = MaccySettings.makeWindowController()
    }
    settingsWindowController?.show()
    settingsWindowController?.window?.orderFrontRegardless()
  }

  func quit() {
    NSApp.terminate(self)
  }
}
