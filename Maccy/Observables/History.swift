import AppKit.NSEvent
import Defaults
import Foundation
import Logging
import Observation
import Sauce
import SwiftData

@Observable
final class History { // swiftlint:disable:this type_body_length
  static let shared = History()
  let logger = Logger(label: "org.p0deje.Maccy")

  var shelfPinnedOnly = false

  var shelfFilter = ShelfFilter()
  var shelfBoards = Defaults[.shelfBoards] {
    didSet { Defaults[.shelfBoards] = shelfBoards }
  }

  var shelfSources: [ClipSource] {
    Set(ConcatenatedCollection(allPinnedItems, allUnpinnedItems).map { ShelfFilter.bundle($0) })
      .map { ClipSource($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  var items: ConcatenatedCollection<HistoryItemDecorator> {
    let cards: ConcatenatedCollection<HistoryItemDecorator>
    if shelfPinnedOnly || shelfFilter.boardID != nil {
      cards = ConcatenatedCollection(pinnedItems, [])
    } else if Defaults[.pinTo] == .top {
      cards = ConcatenatedCollection(pinnedItems, unpinnedItems)
    } else {
      cards = ConcatenatedCollection(unpinnedItems, pinnedItems)
    }
    guard shelfFilter.isFiltered || shelfFilter.boardID != nil else { return cards }
    let board = currentBoard
    let days = shelfFilter.days
    let cutoff = days > 0 ? Date.now.addingTimeInterval(-Double(days) * 86_400) : nil
    return ConcatenatedCollection(cards.filter { card in
      if let board, !board.members.contains(card.boardKey) { return false }
      return shelfFilter.matches(card, since: cutoff)
    }, [])
  }

  var pinnedItems: [HistoryItemDecorator] {
    searchQuery.isEmpty ? allPinnedItems : filteredPinnedItems
  }
  var unpinnedItems: [HistoryItemDecorator] {
    searchQuery.isEmpty ? allUnpinnedItems : filteredUnpinnedItems
  }
  var availablePins: [String] { pinManager.availablePins }

  var firstPinnedItem: HistoryItemDecorator? { pinnedItems.first }
  var firstUnpinnedItem: HistoryItemDecorator? { unpinnedItems.first }

  var searchQuery: String = "" {
    didSet(previousSearchQuery) {
      guard searchQuery != previousSearchQuery else { return }
      updateSearchResults()
      AppState.shared.navigator.select(item: items.first)
    }
  }

  // Numeric shortcuts follow the visible card positions. Only letter pins
  // need to be resolved separately, and only within the current filter.
  func shortcutItem(for event: NSEvent) -> HistoryItemDecorator? {
    guard event.type == .keyDown else { return nil }
    let modifiers = event.modifierFlags
      .intersection(.deviceIndependentFlagsMask)
      .subtracting([.capsLock, .numericPad, .function])
    guard modifiers == .command || modifiers == [.command, .shift],
          let key = Sauce.shared.key(for: Int(event.keyCode)) else { return nil }
    return items.first { $0.pinShortcut == key }
  }

  private let search = Search()
  private let sorter = Sorter()
  private let pinManager = PinManager()
  private var allPinnedItems: [HistoryItemDecorator] { pinManager.pinnedItems }
  private var allUnpinnedItems: [HistoryItemDecorator] = []
  private var filteredPinnedItems: [HistoryItemDecorator] = []
  private var filteredUnpinnedItems: [HistoryItemDecorator] = []

  @ObservationIgnored
  private var sessionLog: [Int: HistoryItem] = [:]

  @ObservationIgnored
  private var deletionUndo: [[DeletedClip]] = []

  @ObservationIgnored
  private var expirationTimer: Timer?

#if DEBUG
  static let isRunningUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
#endif

  init() {
    #if DEBUG
    guard !Self.isRunningUnitTests else { return }
    #endif

    Task {
      for await _ in Defaults.updates(.sortBy, initial: false) {
        try? await load()
      }
    }

    Task {
      for await _ in Defaults.updates(.historyRetentionDays, initial: false) {
        expireHistory()
      }
    }

    Task {
      for await _ in Defaults.updates(.pinTo, initial: false) {
        try? await load()
      }
    }

    Task {
      for await _ in Defaults.updates(.showSpecialSymbols, initial: false) {
        updateTitlesForSpecialSymbols()
      }
    }
  }

  @MainActor
  func load() async throws {
    discardDeletionUndo()
    ShelfQueue.shared.cancel()
    let descriptor = FetchDescriptor<HistoryItem>()
    let results = try Storage.shared.context.fetch(descriptor)
    let decorators = sorter.sort(results).map { HistoryItemDecorator($0) }
    pinManager.load(from: decorators)
    allUnpinnedItems = decorators.filter(\.isUnpinned)
    filteredPinnedItems = allPinnedItems
    filteredUnpinnedItems = allUnpinnedItems

    // Expire before applying the count limit, even when sorted by usage.
    expireHistory()
    limitHistorySize(to: Defaults[.size])

    if !searchQuery.isEmpty { updateSearchResults() }
  }

  // An unknown preference must never turn on deletion.
  private var retentionInterval: TimeInterval? {
    let days = Defaults[.historyRetentionDays]
    guard [7, 30, 90].contains(days) else { return nil }
    return TimeInterval(days) * 86_400
  }

  // One wake-up per due date. A recopy, deletion or pin can leave an early
  // timer behind. Rechecking the current dates makes that wake-up harmless.
  private func scheduleExpiration(at date: Date) {
    #if DEBUG
    guard !Self.isRunningUnitTests else { return }
    #endif
    if let timer = expirationTimer, timer.fireDate <= date { return }
    expirationTimer?.invalidate()
    let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.expireHistory() }
    }
    RunLoop.main.add(timer, forMode: .common)
    expirationTimer = timer
  }

  @MainActor
  func expireHistory(now: Date = .now) {
    expirationTimer?.invalidate()
    expirationTimer = nil
    guard let interval = retentionInterval else { return }
    let app = AppState.shared
    if app.suppressPopupAutoClose {
      // The editor may still be using these model objects.
      scheduleExpiration(at: now.addingTimeInterval(30))
      return
    }

    let cutoff = now.addingTimeInterval(-interval)
    let expired = allUnpinnedItems.filter { $0.isUnpinned && $0.item.lastCopiedAt <= cutoff }
    if !expired.isEmpty {
      if expired.contains(where: { ShelfQueue.shared.contains($0.id) }) { ShelfQueue.shared.cancel() }
      let ids = Set(expired.map(\.id))
      let models = Set(expired.map { ObjectIdentifier($0.item) })
      let context = Storage.shared.context
      do {
        // Preserve unrelated pending edits before starting the delete transaction.
        if context.hasChanges { try context.save() }
        try context.transaction {
          for clip in expired { deleteFromStorage(clip.item) }
        }
      } catch {
        logger.error("Could not expire clipboard history: \(error.localizedDescription)")
        scheduleExpiration(at: now.addingTimeInterval(300))
        return
      }

      allUnpinnedItems.removeAll { ids.contains($0.id) }
      filteredUnpinnedItems.removeAll { ids.contains($0.id) }
      sessionLog.removeValues { models.contains(ObjectIdentifier($0)) }
      if app.navigator.selection.items.contains(where: { ids.contains($0.id) }) {
        app.navigator.select(item: items.first)
      }
    }
    if let oldest = allUnpinnedItems.lazy.filter(\.isUnpinned).map(\.item.lastCopiedAt).min() {
      scheduleExpiration(at: oldest.addingTimeInterval(interval))
    }
  }

  @MainActor
  private func limitHistorySize(to maxSize: Int) {
    let maxSize = max(0, maxSize)
    if allUnpinnedItems.count > maxSize {
      allUnpinnedItems[maxSize...].forEach(delete)
    }
  }

  @MainActor
  func insertIntoStorage(_ item: HistoryItem) throws {
    logger.info("Inserting history item")
    Storage.shared.context.insert(item)
    Storage.shared.context.processPendingChanges()
    try? Storage.shared.context.save()
  }

  @discardableResult
  @MainActor
  func add(_ item: HistoryItem, copiedFrom source: String? = nil) -> HistoryItemDecorator {
    // A new copy can reuse a deleted clip or fill its place in the history limit.
    discardDeletionUndo()
    if #available(macOS 15.0, *) {
      try? History.shared.insertIntoStorage(item)
    } else {
      // On macOS 14 the history item needs to be inserted into storage directly after creating it.
      // It was already inserted after creation in Clipboard.swift
    }

    var replacedPinnedItem: HistoryItemDecorator?
    let modified = item.modified.flatMap { sessionLog[$0] }
    let duplicate = firstStoredItem { $0.item != item && $0.item.supersedes(item) }
    if let existingDecorator = duplicate ?? modified.flatMap({ model in firstStoredItem { $0.item === model } }) {
      let existingHistoryItem = existingDecorator.item
      if modified == nil {
        transferContents(from: existingHistoryItem, to: item)
      }
      item.firstCopiedAt = existingHistoryItem.firstCopiedAt
      item.numberOfCopies += existingHistoryItem.numberOfCopies
      item.pin = existingHistoryItem.pin
      item.title = existingHistoryItem.title
      if duplicate != nil, let request = existingHistoryItem.pendingRecognition {
        item.followRecognition(request)
      } else if duplicate == nil, item.title.isEmpty {
        // A modified image has different pixels from the original.
        item.title = item.generateTitle()
      }
      // A new external copy updates the source. Replaying a clip should never
      // attribute it to its destination. transferContents may replace the marker.
      item.application = source ?? existingHistoryItem.application ?? item.application
      logger.info("Removing duplicate history item")
      allUnpinnedItems.removeAll { $0 == existingDecorator }
      filteredPinnedItems.removeAll { $0 == existingDecorator }
      filteredUnpinnedItems.removeAll { $0 == existingDecorator }
      if existingDecorator.isPinned {
        replacedPinnedItem = existingDecorator
      }
      // Only the latest change count can identify the live replacement.
      sessionLog.removeValues { $0 === existingHistoryItem }
      deleteFromStorage(existingHistoryItem)
    } else {
      if item.title.isEmpty { item.title = item.generateTitle() }
      Task { [title = item.title] in
        Notifier.notify(body: title, sound: .write)
      }
    }

    // Reserve space only after merging any duplicate. Pins are exempt.
    limitHistorySize(to: item.pin == nil ? Defaults[.size] - 1 : Defaults[.size])

    sessionLog[Clipboard.shared.changeCount] = item

    let itemDecorator = HistoryItemDecorator(item)
    if item.pin != nil {
      if let replacedPinnedItem {
        pinManager.replace(replacedPinnedItem, with: itemDecorator)
      } else {
        pinManager.add(itemDecorator)
      }
    } else {
      insertUnpinned(itemDecorator)
    }

    if !searchQuery.isEmpty { updateSearchResults() }
    return itemDecorator
  }

  @MainActor
  private func withLogging(_ msg: String, _ block: () throws -> Void) rethrows {
    func dataCounts() -> String {
      let historyItemCount = try? Storage.shared.context.fetchCount(FetchDescriptor<HistoryItem>())
      let historyContentCount = try? Storage.shared.context.fetchCount(FetchDescriptor<HistoryItemContent>())
      return "HistoryItem=\(historyItemCount ?? 0) HistoryItemContent=\(historyContentCount ?? 0)"
    }

    logger.info("\(msg) Before: \(dataCounts())")
    try? block()
    logger.info("\(msg) After: \(dataCounts())")
  }

  @MainActor
  func clear() {
    discardDeletionUndo()
    ShelfQueue.shared.cancel()
    withLogging("Clearing history") {
      allUnpinnedItems.removeAll()
      filteredUnpinnedItems.removeAll()
      sessionLog.removeValues { $0.pin == nil }

      try? Storage.shared.context.transaction {
        try? Storage.shared.context.delete(
          model: HistoryItem.self,
          where: #Predicate { $0.pin == nil }
        )
        try? Storage.shared.context.delete(
          model: HistoryItemContent.self,
          where: #Predicate { $0.item?.pin == nil }
        )
      }
      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()
    }

    Clipboard.shared.clear()
    AppState.shared.popup.close()
  }

  @MainActor
  func clearAll() {
    discardDeletionUndo()
    ShelfQueue.shared.cancel()
    shelfPinnedOnly = false
    shelfFilter = .init()
    shelfBoards.removeAll()
    withLogging("Clearing all history") {
      allUnpinnedItems.removeAll()
      filteredPinnedItems.removeAll()
      filteredUnpinnedItems.removeAll()
      pinManager.removeAll()
      sessionLog.removeAll()

      do {
        let context = Storage.shared.context
        try context.transaction {
          // Bulk deletion cannot remove children with live inverse relationships.
          try context.delete(
            model: HistoryItemContent.self,
            where: #Predicate { $0.item == nil }
          )
          try context.delete(model: HistoryItem.self)
          try context.delete(model: HistoryItemContent.self)
        }
      } catch {
        logger.error("Failed to clear storage: \(String(reflecting: error))")
      }
      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()
    }

    Clipboard.shared.clear()
    AppState.shared.popup.close()
  }

  @MainActor
  func delete(_ item: HistoryItemDecorator?) {
    guard let item else { return }
    // Automatic pruning and Shortcuts actions must never populate the shelf's undo stack.
    discardDeletionUndo()
    _ = removeFromHistory([item])
  }

  @MainActor
  private func transferContents(from existingItem: HistoryItem, to newItem: HistoryItem) {
    deleteContents(of: newItem)
    newItem.contents = existingItem.contents
    existingItem.contents = []
  }

  @MainActor
  private func deleteFromStorage(_ item: HistoryItem) {
    deleteContents(of: item)
    Storage.shared.context.delete(item)
  }

  @MainActor
  private func deleteContents(of item: HistoryItem) {
    item.contents.forEach(Storage.shared.context.delete)
  }

  @MainActor
  func togglePin(_ item: HistoryItemDecorator?) {
    guard let item else { return }

    let wasPinned = item.isPinned
    if wasPinned { forgetBoardItem(item) }
    pinManager.toggle(item)
    guard item.isPinned != wasPinned else { return }

    if wasPinned {
      insertUnpinned(item)
    } else {
      allUnpinnedItems.removeAll { $0 == item }
    }

    searchQuery = ""
  }

  @MainActor
  func movePin(from source: IndexSet, to destination: Int) {
    guard searchQuery.isEmpty else { return }
    pinManager.move(from: source, to: destination)
  }

  @MainActor
  func updatePin(_ item: HistoryItem, to pin: String) {
    guard let itemDecorator = firstStoredItem(where: { $0.item.id == item.id }) else { return }

    let wasPinned = itemDecorator.isPinned
    pinManager.updatePin(of: itemDecorator, to: pin)
    if !wasPinned && itemDecorator.isPinned {
      allUnpinnedItems.removeAll { $0 == itemDecorator }
    }
  }

  private func updateSearchResults() {
    filteredPinnedItems = search.search(string: searchQuery, within: allPinnedItems).map(\.object)
    filteredUnpinnedItems = search.search(string: searchQuery, within: allUnpinnedItems).map(\.object)
  }

  private func firstStoredItem(
    where predicate: (HistoryItemDecorator) -> Bool
  ) -> HistoryItemDecorator? {
    allPinnedItems.first(where: predicate) ?? allUnpinnedItems.first(where: predicate)
  }

  private func insertUnpinned(_ item: HistoryItemDecorator) {
    let sortedItems = sorter.sort(allUnpinnedItems.map(\.item) + [item.item])
    guard let index = sortedItems.firstIndex(of: item.item) else { return }
    allUnpinnedItems.insert(item, at: index)
    if let interval = retentionInterval {
      scheduleExpiration(at: item.item.lastCopiedAt.addingTimeInterval(interval))
    }
  }

  @MainActor
  private func updateTitlesForSpecialSymbols() {
    for item in items where item.item.imageData == nil {
      updateTitle(item: item, title: item.item.generateTitle())
    }
  }

  @MainActor
  private func updateTitle(item: HistoryItemDecorator, title: String) {
    item.title = title
    item.item.title = title
  }
}

// MARK: - Undo shelf deletions

extension History {
  // Deleted SwiftData objects cannot safely be reused after a save. Retain only
  // their values, including every pasteboard representation of the same card.
  private struct DeletedClip {
    let index: Int
    let contents: [(type: String, value: Data?)]
    let title: String
    let pendingRecognition: Task<String?, Never>?
    let application: String?
    let firstCopiedAt: Date
    let lastCopiedAt: Date
    let numberOfCopies: Int
    let pin: String?
    let boards: [UUID]

    init(_ card: HistoryItemDecorator, index: Int, boards: [ShelfBoard]) {
      let item = card.item
      self.index = index
      contents = item.contents.map { ($0.type, $0.value) }
      title = item.title
      pendingRecognition = item.pendingRecognition
      application = item.application
      firstCopiedAt = item.firstCopiedAt
      lastCopiedAt = item.lastCopiedAt
      numberOfCopies = item.numberOfCopies
      pin = item.pin
      self.boards = card.isPinned ? boards.filter { $0.members.contains(card.boardKey) }.map(\.id) : []
    }

    func restore(in context: ModelContext, takenPins: inout Set<String>) -> HistoryItem {
      let item = HistoryItem()
      context.insert(item)
      item.contents = contents.map { HistoryItemContent(type: $0.type, value: $0.value) }
      item.title = title
      if let pendingRecognition { item.followRecognition(pendingRecognition) }
      item.application = application
      item.firstCopiedAt = firstCopiedAt
      item.lastCopiedAt = lastCopiedAt
      item.numberOfCopies = numberOfCopies
      if let pin {
        // An empty pin keeps the item pinned without taking a shortcut from another card.
        item.pin = takenPins.insert(pin).inserted ? pin : ""
      }
      return item
    }
  }

  func discardDeletionUndo() {
    deletionUndo.removeAll()
  }

  func deleteFromShelf(_ cards: [HistoryItemDecorator]) -> Bool {
    guard !cards.isEmpty, Set(cards).count == cards.count else { return false }
    var positions: [UUID: Int] = [:]
    for (index, card) in allPinnedItems.enumerated() { positions[card.id] = index }
    for (index, card) in allUnpinnedItems.enumerated() { positions[card.id] = index }
    let batch = cards.compactMap { card in
      positions[card.id].map { DeletedClip(card, index: $0, boards: shelfBoards) }
    }
    guard batch.count == cards.count, removeFromHistory(cards) else { return false }

    // Always keep the last action, even for a large image. Evict older actions first.
    deletionUndo.append(batch)
    var bytes = 0
    for i in deletionUndo.indices.reversed() {
      for clip in deletionUndo[i] {
        for content in clip.contents { bytes += content.value?.count ?? 0 }
      }
      if deletionUndo.count - i > 20 || bytes > 32 * 1024 * 1024 {
        deletionUndo.removeFirst(min(i + 1, deletionUndo.count - 1))
        break
      }
    }
    return true
  }

  private func removeFromHistory(_ cards: [HistoryItemDecorator]) -> Bool {
    let ids = Set(cards.map(\.id))
    let models = Set(cards.map { ObjectIdentifier($0.item) })
    let pinnedKeys = Set(cards.filter(\.isPinned).map(\.boardKey))
    let context = Storage.shared.context
    do {
      if context.hasChanges { try context.save() }
      try context.transaction {
        for card in cards { deleteFromStorage(card.item) }
      }
    } catch {
      logger.error("Could not delete clipboard entries: \(error.localizedDescription)")
      return false
    }

    if ids.contains(where: { ShelfQueue.shared.contains($0) }) { ShelfQueue.shared.cancel() }
    if !pinnedKeys.isEmpty {
      pinManager.remove(ids)
      for i in shelfBoards.indices where !shelfBoards[i].members.isDisjoint(with: pinnedKeys) {
        shelfBoards[i].members.subtract(pinnedKeys)
      }
    }
    allUnpinnedItems.removeAll { ids.contains($0.id) }
    filteredPinnedItems.removeAll { ids.contains($0.id) }
    filteredUnpinnedItems.removeAll { ids.contains($0.id) }
    sessionLog.removeValues { models.contains(ObjectIdentifier($0)) }
    return true
  }

  func undoDeletion() -> [HistoryItemDecorator] {
    guard let batch = deletionUndo.last else { return [] }
    let cutoff = retentionInterval.map { Date.now.addingTimeInterval(-$0) }
    let snapshots = batch.filter { clip in
      guard let cutoff, clip.pin == nil else { return true }
      return clip.lastCopiedAt > cutoff
    }
    let unpinnedCount = snapshots.filter { $0.pin == nil }.count
    guard allUnpinnedItems.count + unpinnedCount <= Defaults[.size] || unpinnedCount == 0 else {
      return []
    }

    var takenPins = Set(allPinnedItems.compactMap(\.item.pin))
    var models: [HistoryItem] = []
    let context = Storage.shared.context
    do {
      if context.hasChanges { try context.save() }
      try context.transaction {
        models = snapshots.map { $0.restore(in: context, takenPins: &takenPins) }
      }
    } catch {
      logger.error("Could not restore clipboard entries: \(error.localizedDescription)")
      return []
    }
    deletionUndo.removeLast()

    // Selection order can be the reverse of shelf order, including when sorted by usage.
    let restored = models.map { HistoryItemDecorator($0) }
    var pinned = allPinnedItems
    var unpinned = allUnpinnedItems
    for (clip, card) in zip(snapshots, restored).sorted(by: { $0.0.index < $1.0.index }) {
      if card.isPinned {
        pinned.insert(card, at: min(clip.index, pinned.count))
        for i in shelfBoards.indices where clip.boards.contains(shelfBoards[i].id) {
          shelfBoards[i].members.insert(card.boardKey)
        }
      } else {
        unpinned.insert(card, at: min(clip.index, unpinned.count))
        if let interval = retentionInterval {
          scheduleExpiration(at: clip.lastCopiedAt.addingTimeInterval(interval))
        }
      }
    }
    if pinned.count != allPinnedItems.count {
      Defaults[.pinOrder] = PinOrder(pins: pinned.compactMap(\.item.pin))
      pinManager.load(from: pinned)
    }
    allUnpinnedItems = unpinned
    if !searchQuery.isEmpty { updateSearchResults() }
    return restored
  }
}
