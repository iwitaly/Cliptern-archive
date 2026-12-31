import AppKit
import Testing
import Defaults
import SwiftData
@testable import Maccy

extension SharedStateTests {
  @MainActor
  final class HistoryTests { // swiftlint:disable:this type_body_length
    let savedSize = Defaults[.size]
    let savedSortBy = Defaults[.sortBy]
    let savedPinOrder = Defaults[.pinOrder]
    let savedPinTo = Defaults[.pinTo]
    let history = History.shared

    init() {
      History.shared.clearAll()
      Defaults[.size] = 10
      Defaults[.sortBy] = .firstCopiedAt
      Defaults[.pinOrder] = PinOrder()
      Defaults[.pinTo] = .bottom
    }

    deinit {
      Defaults[.size] = savedSize
      Defaults[.sortBy] = savedSortBy
      Defaults[.pinOrder] = savedPinOrder
      Defaults[.pinTo] = savedPinTo
    }

    @Test("Default is empty")
    func defaultIsEmpty() {
      #expect(history.items.toArray() == [])
    }

    @Test("Adding")
    func adding() {
      let first = history.add(historyItem("foo"))
      let second = history.add(historyItem("bar"))
      #expect(history.items.toArray() == [second, first])
    }

    @Test("Adding persisted duplicate")
    func addingPersistedDuplicate() throws {
      let first = historyItem("foo")
      first.title = "xyz"
      first.application = "iTerm.app"
      history.add(first)
      first.pin = "f"

      let third = historyItem("foo")
      third.application = "Xcode.app"
      let transferredContents = first.contents
      let merged = history.add(third)

      #expect(history.items.toArray() == [merged])
      #expect(Set(merged.item.contents) == Set(transferredContents))
      #expect(merged.item.lastCopiedAt > merged.item.firstCopiedAt)
      #expect(merged.item.numberOfCopies == 2)
      #expect(merged.item.pin == "f")
      #expect(merged.item.title == "xyz")
      #expect(merged.item.application == "iTerm.app")
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Adding unsaved duplicate")
    @available(macOS 15.0, *)
    func addingUnsavedDuplicate() throws {
      let first = historyItem("foo")
      first.title = "xyz"
      first.application = "iTerm.app"
      history.add(first)
      first.pin = "f"

      let second = historyItem("foo", persisted: false)
      second.application = "Xcode.app"
      let transferredContents = first.contents
      let merged = history.add(second)

      #expect(history.items.toArray() == [merged])
      #expect(Set(merged.item.contents) == Set(transferredContents))
      #expect(merged.item.lastCopiedAt > merged.item.firstCopiedAt)
      #expect(merged.item.numberOfCopies == 2)
      #expect(merged.item.pin == "f")
      #expect(merged.item.title == "xyz")
      #expect(merged.item.application == "iTerm.app")
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Adding item that is superseded by existing")
    func addingItemThatIsSupersededByExisting() throws {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.rtf.rawValue,
          value: "two".data(using: .utf8)!
        )
      ]
      let firstItem = HistoryItem()
      Storage.shared.context.insert(firstItem)
      firstItem.application = "Maccy.app"
      firstItem.contents = firstContents
      firstItem.title = firstItem.generateTitle()
      history.add(firstItem)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        )
      ]
      let secondItem = HistoryItem()
      Storage.shared.context.insert(secondItem)
      secondItem.application = "Maccy.app"
      secondItem.contents = secondContents
      secondItem.title = secondItem.generateTitle()
      let second = history.add(secondItem)

      #expect(history.items.toArray() == [second])
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
      try assertStorageCounts(items: 1, contents: firstContents.count)
    }

    @Test("Adding item with different modified type")
    func addingItemWithDifferentModifiedType() {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.modified.rawValue,
          value: "1".data(using: .utf8)!
        )
      ]
      let firstItem = HistoryItem()
      Storage.shared.context.insert(firstItem)
      firstItem.contents = firstContents
      history.add(firstItem)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.modified.rawValue,
          value: "2".data(using: .utf8)!
        )
      ]
      let secondItem = HistoryItem()
      Storage.shared.context.insert(secondItem)
      secondItem.contents = secondContents
      let second = history.add(secondItem)

      #expect(history.items.toArray() == [second])
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
    }

    @Test("Adding item from Maccy")
    func addingItemFromMaccy() {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)
        )
      ]
      let first = HistoryItem()
      Storage.shared.context.insert(first)
      first.application = "Xcode.app"
      first.contents = firstContents
      history.add(first)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.fromMaccy.rawValue,
          value: "".data(using: .utf8)
        )
      ]
      let second = HistoryItem()
      Storage.shared.context.insert(second)
      second.application = "Maccy.app"
      second.contents = secondContents
      let secondDecorator = history.add(second)

      #expect(history.items.toArray() == [secondDecorator])
      #expect(history.items[0].item.application == "Xcode.app")
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
    }

    @Test("Only the latest copy of a duplicate accepts a modification marker")
    func duplicateSessionVersions() throws {
      let clipboard = Clipboard.shared
      let initial = clipboard.changeCount
      defer { clipboard.changeCount = initial }
      func edit(_ value: String, version: Int) -> HistoryItem {
        let item = historyItem(value)
        item.contents.append(HistoryItemContent(
          type: NSPasteboard.PasteboardType.modified.rawValue,
          value: Data(String(version).utf8)
        ))
        return item
      }

      let original = history.add(historyItem("same"))
      original.item.title = "Custom title"
      for _ in 1...5 {
        clipboard.changeCount += 1
        history.add(historyItem("same"))
      }
      let latest = clipboard.changeCount
      clipboard.changeCount += 1
      let unrelated = history.add(edit("stale edit", version: initial))
      #expect(unrelated.item.numberOfCopies == 1)
      #expect(unrelated.title == "stale edit")
      clipboard.changeCount += 1
      let updated = history.add(edit("current edit", version: latest))
      #expect(updated.item.numberOfCopies == 7)
      #expect(updated.title == "Custom title")
      #expect(updated.item.text == "current edit")
      #expect(history.items.count == 2)
      try assertStorageCounts(items: 2, contents: 4)
    }

    @Test("An image recopy and undo share the same in-flight recognition result")
    func duplicateImageRecognition() async throws {
      let image = imageItem()
      // MainActor stays synchronous through the recopy and deletion. No
      // timing assumptions about Vision or access to the real pasteboard.
      let request = Task<String?, Never> { "Screenshot text" }
      image.followRecognition(request)
      history.add(image)
      let replay = imageItem()
      replay.contents.append(HistoryItemContent(type: NSPasteboard.PasteboardType.fromMaccy.rawValue, value: Data()))
      let replacement = history.add(replay)
      #expect(replacement.item.pendingRecognition == request)
      #expect(replacement.item.numberOfCopies == 2)
      try #require(history.deleteFromShelf([replacement]))
      _ = await request.value
      let restored = try #require(history.undoDeletion().first)
      #expect(restored.item.pendingRecognition == request)
      let deadline = ContinuousClock.now + .seconds(2)
      while restored.item.pendingRecognition != nil && ContinuousClock.now < deadline {
        await Task.yield()
      }
      #expect(restored.item.title == "Screenshot text")
      let copiedAgain = history.add(imageItem())
      #expect(copiedAgain.item.pendingRecognition == nil)
      #expect(copiedAgain.title == "Screenshot text")
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Late recognition preserves a renamed image and completed empty results are reused")
    func duplicateImageTitles() async {
      let image = imageItem()
      image.followRecognition(Task { "Recognized text" })
      history.add(image)
      let replacement = history.add(imageItem())
      replacement.item.title = "My screenshot"
      let deadline = ContinuousClock.now + .seconds(2)
      while replacement.item.pendingRecognition != nil && ContinuousClock.now < deadline {
        await Task.yield()
      }
      #expect(replacement.item.pendingRecognition == nil)
      #expect(replacement.item.title == "My screenshot")
      replacement.item.title = ""
      let blank = history.add(imageItem())
      #expect(blank.item.pendingRecognition == nil)
      #expect(blank.title.isEmpty)
    }

    @Test("Modified after copying")
    func modifiedAfterCopying() {
      history.add(historyItem("foo"))

      let modifiedItem = historyItem("bar")
      modifiedItem.contents.append(HistoryItemContent(
        type: NSPasteboard.PasteboardType.modified.rawValue,
        value: String(Clipboard.shared.changeCount).data(using: .utf8)
      ))
      let modifiedItemDecorator = history.add(modifiedItem)

      #expect(history.items.toArray() == [modifiedItemDecorator])
      #expect(history.items[0].text == "bar")
    }

    @Test("Clearing unpinned")
    func clearingUnpinned() throws {
      let pinned = history.add(historyItem("foo"))
      history.togglePin(pinned)
      history.add(historyItem("bar"))
      let orphan = HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      )
      Storage.shared.context.insert(orphan)
      try Storage.shared.context.save()

      history.clear()

      #expect(history.items.toArray() == [pinned])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Clearing all")
    func clearingAll() throws {
      history.add(historyItem("foo"))
      let pinned = history.add(historyItem("bar"))
      history.togglePin(pinned)
      Storage.shared.context.insert(HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      ))
      try Storage.shared.context.save()

      history.clearAll()

      #expect(history.items.toArray() == [])
      try assertStorageCounts(items: 0, contents: 0)
    }

    @Test("Max size")
    func maxSize() throws {
      var items: [HistoryItemDecorator] = []
      for index in 0...10 {
        items.append(history.add(historyItem(String(index))))
      }

      #expect(history.items.count == 10)
      #expect(history.items.contains(items[10]))
      #expect(!history.items.contains(items[0]))
      try assertStorageCounts(items: 10, contents: 10)
    }

    @Test("Max size ignores pinned")
    func maxSizeIgnoresPinned() {
      var items: [HistoryItemDecorator] = []

      let item = history.add(historyItem("0"))
      items.append(item)
      history.togglePin(item)

      for index in 1...11 {
        items.append(history.add(historyItem(String(index))))
      }

      #expect(history.items.count == 11)
      #expect(history.items.contains(items[10]))
      #expect(history.items.contains(items[0]))
      #expect(!history.items.contains(items[1]))
    }

    @Test("Pinning updates pin order")
    func pinningUpdatesPinOrder() {
      let item = history.add(historyItem("foo"))
      history.togglePin(item)

      #expect(history.pinnedItems == [item])
      #expect(Defaults[.pinOrder].pins == [item.item.pin].compactMap { $0 })
    }

    @Test("Pins without a free key get no shortcuts")
    func noShortcutsForPinWithoutKey() {
      // This only tests the decorator. A pending insert can survive the next test's bulk delete.
      let clip = HistoryItem()
      let card = HistoryItemDecorator(clip)
      clip.pin = ""
      #expect(card.pinShortcut == nil)
      clip.pin = "b"
      #expect(card.pinShortcut != nil)
    }

    @Test("Pinning after all shortcuts are assigned")
    func pinningAfterAllShortcutsAreAssigned() async throws {
      let supportedPins = HistoryItem.supportedPins
      for index in 0..<supportedPins.count {
        let item = history.add(historyItem("keyed \(index)"))
        history.togglePin(item)
      }

      #expect(history.availablePins.isEmpty)
      #expect(Set(history.pinnedItems.compactMap(\.item.pin)) == supportedPins)

      let first = history.add(historyItem("first without shortcut"))
      history.togglePin(first)
      let second = history.add(historyItem("second without shortcut"))
      history.togglePin(second)

      #expect(first.item.pin == "")
      #expect(second.item.pin == "")
      #expect(history.pinnedItems.suffix(2) == [first, second])
      #expect(history.unpinnedItems.isEmpty)

      let limit = Defaults[.size]
      for index in 0...limit {
        history.add(historyItem("unpinned \(index)"))
      }

      let expectedPins = supportedPins.count + 2
      let expectedTotal = expectedPins + limit
      #expect(history.pinnedItems.count == expectedPins)
      #expect(history.unpinnedItems.count == limit)
      #expect(!history.unpinnedItems.contains { $0.title == "unpinned 0" })
      try assertStorageCounts(items: expectedTotal, contents: expectedTotal)

      try await history.load()
      #expect(history.pinnedItems.count == expectedPins)
      #expect(history.unpinnedItems.count == limit)
      try assertStorageCounts(items: expectedTotal, contents: expectedTotal)
      #expect(
        Set(history.pinnedItems.filter { $0.item.pin == "" }.map(\.title)) ==
        ["first without shortcut", "second without shortcut"]
      )
    }

    @Test("Unpinning updates pin order")
    func unpinningUpdatesPinOrder() {
      let item = history.add(historyItem("foo"))
      history.togglePin(item)
      history.togglePin(item)

      #expect(history.pinnedItems == [])
      #expect(Defaults[.pinOrder].pins == [])
    }

    @Test("Moving pins updates pin order")
    func movingPinsUpdatesPinOrder() {
      let first = history.add(historyItem("foo"))
      let second = history.add(historyItem("bar"))
      history.togglePin(first)
      history.togglePin(second)

      history.movePin(from: IndexSet(integer: 0), to: 2)

      #expect(history.pinnedItems == [second, first])
      #expect(Defaults[.pinOrder].pins == [second.item.pin, first.item.pin].compactMap { $0 })
    }

    @Test("Max size is changed")
    func maxSizeIsChanged() {
      var items: [HistoryItemDecorator] = []
      for index in 0...10 {
        items.append(history.add(historyItem(String(index))))
      }
      Defaults[.size] = 5
      history.add(historyItem("11"))

      #expect(history.items.count == 5)
      #expect(history.items.contains(items[10]))
      #expect(!history.items.contains(items[5]))
    }

    @Test("Re-adding bottom-most pinned item at full capacity")
    func readdingBottomMostPinnedItemAtFullCapacity() {
      // Regression test for a crash when re-copying (invoking) the bottom-most
      // pinned item while history is at full capacity and pins are sorted to the
      // bottom. The stale insert index used to trap with an out-of-bounds insert.
      // Issue link: https://github.com/p0deje/Maccy/issues/1466
      // `pinTo` is restored to its default value(.top) in `deinit`.
      Defaults[.pinTo] = .bottom

      // Pin an item; `history.togglePin` re-sorts `all`, so with `.bottom` the
      // pinned item ends up as the last element.
      let pinned = history.add(historyItem("pinned"))
      history.togglePin(pinned)

      // Fill unpinned history to full capacity.
      for index in 0..<Defaults[.size] {
        history.add(historyItem(String(index)))
      }

      #expect(history.items.last == pinned)

      // Re-copy the pinned item. It is detected as a duplicate, removed and
      // re-inserted while `limitHistorySize` trims an exceeding unpinned item.
      // Before the fix this inserted at a stale, out-of-bounds index and crashed.
      let readded = history.add(historyItem("pinned"))

      #expect(history.items.contains(readded))
      #expect(history.items.filter(\.isPinned).count == 1)
    }

    @Test("Retention uses the last copy date, preserves pins and removes expired contents",
          arguments: [7, 30, 90])
    func retention(days: Int) throws {
      let previous = Defaults[.historyRetentionDays]
      Defaults[.historyRetentionDays] = days
      let now = Date(timeIntervalSince1970: 1_800_000_000)
      let cutoff = now.addingTimeInterval(-TimeInterval(days) * 86_400)
      let expired = history.add(historyItem("expired"))
      expired.item.lastCopiedAt = cutoff
      let kept = history.add(historyItem("recent"))
      kept.item.firstCopiedAt = cutoff.addingTimeInterval(-86_400)
      kept.item.lastCopiedAt = cutoff.addingTimeInterval(1)
      let pin = history.add(historyItem("pinned"))
      pin.item.lastCopiedAt = cutoff.addingTimeInterval(-1)
      history.togglePin(pin)
      let app = AppState.shared
      defer {
        Defaults[.historyRetentionDays] = previous
        app.navigator.select(item: nil)
        app.isEditingItem = false
      }

      app.navigator.select(item: expired)
      app.isEditingItem = true
      history.expireHistory(now: now)
      #expect(history.items.count == 3)
      app.isEditingItem = false
      history.expireHistory(now: now)
      #expect(history.unpinnedItems == [kept])
      #expect(history.pinnedItems == [pin])
      #expect(!app.navigator.selection.items.contains(expired))
      try assertStorageCounts(items: 2, contents: 2)

      history.togglePin(pin)
      history.expireHistory(now: now)
      #expect(history.unpinnedItems == [kept])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Unlimited and invalid retention values never delete history", arguments: [0, -1, 1, 365])
    func unlimitedRetention(days: Int) throws {
      let previous = Defaults[.historyRetentionDays]
      defer { Defaults[.historyRetentionDays] = previous }
      Defaults[.historyRetentionDays] = days
      let old = history.add(historyItem("old"))
      old.item.lastCopiedAt = Date(timeIntervalSince1970: 0)
      history.expireHistory()
      #expect(history.unpinnedItems == [old])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Removing")
    func removing() throws {
      let foo = history.add(historyItem("foo"))
      let bar = history.add(historyItem("bar"))
      history.delete(foo)
      #expect(history.items.toArray() == [bar])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Undo restores rich content and the original selection even with equal usage counts")
    func undoShelfBatch() throws {
      let app = AppState.shared
      defer { app.navigator.select(item: nil) }
      Defaults[.sortBy] = .numberOfCopies
      let a = history.add(historyItem("alpha"))
      let middle = history.add(historyItem("middle"))
      let b = history.add(historyItem("omega"))
      let html = Data("<b>alpha</b>".utf8)
      a.item.contents.append(HistoryItemContent(type: NSPasteboard.PasteboardType.html.rawValue, value: html))
      a.item.contents.append(HistoryItemContent(type: "test.empty"))
      a.item.title = "Edited title"
      a.item.application = "com.example.notes"
      let first = a.item.firstCopiedAt
      let last = a.item.lastCopiedAt
      let order = history.items.map(\.item.text)
      app.navigator.select(items: [b, a])
      app.deleteSelection()
      #expect(history.items.toArray() == [middle])
      try assertStorageCounts(items: 1, contents: 1)
      app.undoDeletion()
      #expect(history.items.map(\.item.text) == order)
      #expect(app.navigator.selection.items.map(\.item.text) == ["omega", "alpha"])
      let restored = try #require(app.navigator.leadHistoryItem?.item)
      #expect(restored.title == "Edited title")
      #expect(restored.application == "com.example.notes")
      #expect(restored.firstCopiedAt == first)
      #expect(restored.lastCopiedAt == last)
      #expect(restored.numberOfCopies == 1)
      #expect(restored.htmlData == html)
      #expect(restored.contents.contains { $0.type == "test.empty" && $0.value == nil })
      try assertStorageCounts(items: 3, contents: 5)
      app.undoDeletion()
      try assertStorageCounts(items: 3, contents: 5)
    }

    @Test("Each undo restores one deletion, and closing the shelf forgets the remaining actions")
    func undoShelfSteps() throws {
      let app = AppState.shared
      defer { app.navigator.select(item: nil) }
      let first = history.add(historyItem("one"))
      let second = history.add(historyItem("two"))
      let third = history.add(historyItem("three"))
      app.deleteFromShelf([first], lead: first)
      app.deleteFromShelf([third, second], lead: second)
      #expect(history.items.isEmpty)
      app.undoDeletion()
      #expect(history.items.map(\.item.text) == ["three", "two"])
      #expect(app.navigator.selection.items.map(\.item.text) == ["three", "two"])
      app.undoDeletion()
      #expect(history.items.map(\.item.text) == ["three", "two", "one"])
      #expect(app.navigator.leadHistoryItem?.item.text == "one")
      app.deleteSelection()
      app.popup.resetShelf()
      app.undoDeletion()
      #expect(history.items.map(\.item.text) == ["three", "two"])
      try assertStorageCounts(items: 2, contents: 2)
    }

    @Test("Undo of a context menu deletion preserves pin order and only restores surviving boards")
    func undoShelfPin() throws {
      let app = AppState.shared
      defer {
        history.showBoard(nil)
        app.navigator.select(item: nil)
      }
      let a = history.add(historyItem("one"))
      let b = history.add(historyItem("two"))
      let c = history.add(historyItem("three"))
      history.updatePin(a.item, to: "b")
      history.updatePin(b.item, to: "h")
      history.updatePin(c.item, to: "m")
      let key = b.boardKey
      let keep = ShelfBoard(name: "Keep", members: [key])
      history.shelfBoards = [keep, ShelfBoard(name: "Remove", members: [key])]
      history.showBoard(keep.id)
      app.deleteFromShelf([b], lead: b)
      #expect(history.items.isEmpty)
      #expect(history.shelfBoards.allSatisfy { $0.members.isEmpty })
      history.shelfBoards.removeLast()
      app.undoDeletion()
      #expect(history.shelfBoards == [keep])
      #expect(history.items.map(\.item.text) == ["two"])
      #expect(app.navigator.leadHistoryItem?.boardKey == key)
      #expect(history.pinnedItems.map(\.item.pin) == ["b", "h", "m"])
      #expect(Defaults[.pinOrder].pins == ["b", "h", "m"])
      try assertStorageCounts(items: 3, contents: 3)
    }

    @Test("Undo never takes another clip's shortcut or revives cleared history")
    func undoShelfPrivacy() throws {
      let a = history.add(historyItem("original"))
      let b = history.add(historyItem("other"))
      history.updatePin(a.item, to: "h")
      try #require(history.deleteFromShelf([a]))
      history.updatePin(b.item, to: "h")
      let restored = try #require(history.undoDeletion().first)
      #expect(restored.item.pin == "")
      #expect(b.item.pin == "h")
      try #require(history.deleteFromShelf([restored]))
      history.clearAll()
      #expect(history.undoDeletion().isEmpty)
      try assertStorageCounts(items: 0, contents: 0)
      let new = history.add(historyItem("to clear"))
      try #require(history.deleteFromShelf([new]))
      history.clear()
      #expect(history.undoDeletion().isEmpty)
      try assertStorageCounts(items: 0, contents: 0)
    }

    @Test("Undo is limited to explicit shelf actions and cannot restore expired or recopied clips")
    func undoShelfRetention() throws {
      let previous = Defaults[.historyRetentionDays]
      defer { Defaults[.historyRetentionDays] = previous }
      Defaults[.historyRetentionDays] = 7
      let old = history.add(historyItem("expired"))
      old.item.lastCopiedAt = Date(timeIntervalSince1970: 0)
      try #require(history.deleteFromShelf([old]))
      #expect(history.undoDeletion().isEmpty)
      let a = history.add(historyItem("again"))
      try #require(history.deleteFromShelf([a]))
      let b = history.add(historyItem("again"))
      #expect(history.undoDeletion().isEmpty)
      #expect(history.items.toArray() == [b])
      history.delete(b)
      #expect(history.undoDeletion().isEmpty)
      try assertStorageCounts(items: 0, contents: 0)
    }

    @Test("Cleaning up orphaned contents")
    func cleaningUpOrphanedContents() throws {
      let live = history.add(historyItem("live"))
      let liveContent = live.item.contents[0]
      for value in ["orphan-1", "orphan-2"] {
        Storage.shared.context.insert(HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: value.data(using: .utf8)
        ))
      }
      try Storage.shared.context.save()

      #expect(try Storage.shared.cleanupOrphanedContents() == 2)
      #expect(try Storage.shared.cleanupOrphanedContents() == 0)
      #expect(live.item.contents == [liveContent])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Removing unpersistable contents")
    func removingUnpersistableContents() throws {
      let live = history.add(historyItem("live"))
      live.item.contents.append(HistoryItemContent(
        type: NSPasteboard.PasteboardType.safariWebArchve.rawValue,
        value: Data(repeating: 0x61, count: 1024)
      ))
      try Storage.shared.context.save()

      #expect(try Storage.shared.removeUnpersistableContents() == 1)
      #expect(try Storage.shared.removeUnpersistableContents() == 0)
      #expect(live.item.contents.map(\.type) == [NSPasteboard.PasteboardType.string.rawValue])
      try assertStorageCounts(items: 1, contents: 1)
    }

    private func assertStorageCounts(
      items: Int,
      contents: Int,
      orphaned: Int = 0,
      fileID: String = #fileID,
      filePath: String = #filePath,
      line: Int = #line,
      column: Int = #column
    ) throws {
      let sourceLocation = SourceLocation(fileID: fileID, filePath: filePath, line: line, column: column)
      let context = Storage.shared.context
      context.processPendingChanges()
      try context.save()
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItem>()) == items,
        sourceLocation: sourceLocation
      )
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItemContent>()) == contents,
        sourceLocation: sourceLocation
      )
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItemContent>(
          predicate: #Predicate { $0.item == nil }
        )) == orphaned,
        sourceLocation: sourceLocation
      )
    }

    private func imageItem() -> HistoryItem {
      let item = HistoryItem()
      Storage.shared.context.insert(item)
      item.contents = [
        HistoryItemContent(type: NSPasteboard.PasteboardType.png.rawValue, value: Data([1, 2, 3]))
      ]
      return item
    }

    private func historyItem(_ value: String, persisted: Bool = true) -> HistoryItem {
      let contents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: value.data(using: .utf8)
        )
      ]
      let item = HistoryItem()
      if persisted {
        Storage.shared.context.insert(item)
      }
      item.contents = contents
      item.numberOfCopies = 1
      item.title = item.generateTitle()

      return item
    }
  }
}
