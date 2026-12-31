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
    deleteFromShelf(navigator.selection.items, lead: leadItem)
  }

  func deleteFromShelf(_ selected: [HistoryItemDecorator], lead: HistoryItemDecorator) {
    // Filters can change before the view has reconciled its selection.
    let visible = history.items
    let targets = Set(selected)
    guard targets.contains(lead), targets.isSubset(of: visible) else { return }
    let next = visible.nearest(to: lead) { !targets.contains($0) }

    withTransaction(Transaction()) {
      guard history.deleteFromShelf(selected) else { return }
      navigator.select(item: next)
    }
  }

  func undoDeletion() {
    withTransaction(Transaction()) {
      let restored = history.undoDeletion()
      guard !restored.isEmpty else { return }
      let visible = Set(history.items)
      let selection = restored.filter { visible.contains($0) }
      if !selection.isEmpty { navigator.select(items: selection) }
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
