import Foundation
import SwiftUI

@Observable
final class NavigationManager {
  private let history: History

  init(history: History) {
    self.history = history
  }

  private(set) var selection: Selection<HistoryItemDecorator> = Selection() {
    willSet {
      selection.forEach { _, item in item.selectionIndex = -1 }
      newValue.forEach { index, item in item.selectionIndex = index }
    }
  }

  var isMultiSelectInProgress: Bool { selection.count > 1 }

  private(set) var leadHistoryItem: HistoryItemDecorator? {
    didSet {
      guard oldValue?.id != leadHistoryItem?.id else { return }

      // Announce the visual selection change, keeping repeated navigation updates concise.
      if let item = leadHistoryItem {
        announceForAccessibility {
          var parts = [item.hasImage ?
                       NSLocalizedString("history_item_image_accessibility_generic", comment: "") :
                       item.title]
          if let application = item.application {
            parts.append(application)
          }
          if item.isPinned {
            parts.append(NSLocalizedString("history_item_pinned_accessibility_value", comment: ""))
          }
          return parts.joined(separator: ", ")
        }
      }
    }
  }

  func select(item: HistoryItemDecorator?) {
    setSelection(item.map { [$0] } ?? [], lead: item)
  }

  func select(items: [HistoryItemDecorator]) {
    setSelection(items, lead: items.last)
  }

  private func setSelection(_ items: [HistoryItemDecorator], lead: HistoryItemDecorator?) {
    withTransaction(Transaction()) {
      selection = Selection(items: items)
      leadHistoryItem = lead
    }
  }

  func addToSelection(item: HistoryItemDecorator) {
    var updated = selection
    if item.isSelected {
      guard updated.count > 1 else { return }
      updated.remove(item)
      setSelection(updated.items, lead: item == leadHistoryItem ? updated.items.last : leadHistoryItem)
    } else {
      updated.add(item)
      setSelection(updated.items, lead: item)
    }
  }

  // Keep the anchor first, including when a range reverses direction.
  func extendShelfSelection(to item: HistoryItemDecorator) {
    let anchor = selection.first ?? leadHistoryItem ?? item
    guard let range = ShelfSelection.range(from: anchor, to: item, in: history.items) else { return }
    setSelection(range, lead: item)
  }
}
