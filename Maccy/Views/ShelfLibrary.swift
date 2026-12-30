import AppKit
import Defaults
import SwiftUI

// A pin survives recopying, which replaces its SwiftData row and decorator
// but explicitly carries its first copy date forward. Keep no clip data here.
nonisolated struct ShelfBoard: Identifiable, Codable, Equatable, Defaults.Serializable {
  var id = UUID()
  var name = ""
  var colorIndex = 0
  var members: Set<String> = []
}

extension ShelfBoard {
  static var colors: [Color] { [.blue, .teal, .green, .orange, .pink, .purple] }
  var tint: Color { Self.colors.indices.contains(colorIndex) ? Self.colors[colorIndex] : .blue }
}

extension HistoryItemDecorator {
  var boardKey: String { String(item.firstCopiedAt.timeIntervalSinceReferenceDate.bitPattern, radix: 16) }
}

struct ShelfFilter: Equatable {
  enum Kind: String, CaseIterable, Identifiable {
    case all = "All types", text = "Text", links = "Links", images = "Images", files = "Files", colors = "Colors"
    var id: Self { self }
  }
  var kind: Kind = .all
  var source: String?
  var days = 0
  var boardID: UUID?
  var isFiltered: Bool { kind != .all || source != nil || days != 0 }

  func matches(_ item: HistoryItemDecorator, since cutoff: Date?) -> Bool {
    if let source, source != Self.bundle(item) { return false }
    if let cutoff, item.item.lastCopiedAt < cutoff { return false }
    return kind == .all || item.shelfContentKind == kind
  }

  static func bundle(_ item: HistoryItemDecorator) -> String {
    item.item.universalClipboard ? "iCloud" : (item.item.application ?? "")
  }
}

extension History {
  var currentBoard: ShelfBoard? {
    guard let id = shelfFilter.boardID else { return nil }
    return shelfBoards.first { $0.id == id }
  }

  func applyShelfFilter(_ filter: ShelfFilter) {
    shelfFilter = filter
    AppState.shared.navigator.select(item: items.first)
  }

  func showBoard(_ id: UUID?) {
    shelfPinnedOnly = id != nil
    searchQuery = ""
    applyShelfFilter(ShelfFilter(boardID: id))
  }

  func forgetBoardItem(_ item: HistoryItemDecorator) {
    guard item.isPinned else { return }
    let key = item.boardKey
    for i in shelfBoards.indices where shelfBoards[i].members.contains(key) {
      shelfBoards[i].members.remove(key)
    }
  }

  func toggleBoard(_ id: UUID, clips: [HistoryItemDecorator]) {
    guard let index = shelfBoards.firstIndex(where: { $0.id == id }), !clips.isEmpty else { return }
    let keys = Set(clips.map(\.boardKey))
    if keys.isSubset(of: shelfBoards[index].members) {
      shelfBoards[index].members.subtract(keys)
    } else {
      for clip in clips where !clip.isPinned { togglePin(clip) }
      shelfBoards[index].members.formUnion(keys)
    }
  }
}

struct BoardRequest: Identifiable {
  let id = UUID()
  var board: ShelfBoard
  var items: [HistoryItemDecorator]
}

extension AppState {
  func editBoard(_ board: ShelfBoard = ShelfBoard(), adding clips: [HistoryItemDecorator] = []) {
    guard !isEditingItem else { return }
    isEditingItem = true
    appDelegate?.panel.closeShelfPreview()
    boardRequest = BoardRequest(board: board, items: clips)
  }

  func clipsForAction(_ item: HistoryItemDecorator) -> [HistoryItemDecorator] {
    item.isSelected ? navigator.selection.items : [item]
  }

  func startShelfQueue(_ clips: [HistoryItemDecorator]) {
    guard !clips.isEmpty, clips.allSatisfy({ history.items.contains($0) }) else { return }
    if ShelfQueue.shared.start(clips) { appDelegate?.panel.dismissForPaste() }
  }
}

struct BoardEditor: View {
  @Environment(\.dismiss) private var dismiss
  @State private var draft: ShelfBoard
  @State private var app = AppState.shared
  @FocusState private var focused: Bool
  let request: BoardRequest

  init(_ request: BoardRequest) {
    self.request = request
    _draft = State(initialValue: request.board)
  }

  private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var isNew: Bool { !app.history.shelfBoards.contains { $0.id == draft.id } }
  private var duplicate: Bool {
    app.history.shelfBoards.contains { $0.id != draft.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Text(isNew ? "New Pinboard" : "Edit Pinboard").font(.headline)
      TextField("Pinboard name", text: $draft.name).focused($focused)
      if duplicate { Text("This name is already in use.").foregroundStyle(.secondary) }
      HStack(spacing: 12) {
        ForEach(ShelfBoard.colors.indices, id: \.self) { index in
          Button { draft.colorIndex = index } label: {
            Circle().fill(ShelfBoard.colors[index]).frame(width: 23, height: 23)
              .overlay {
                if draft.colorIndex == index {
                  Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(.white)
                }
              }
          }
          .buttonStyle(.plain)
          .accessibilityLabel(["Blue", "Teal", "Green", "Orange", "Pink", "Purple"][index])
        }
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(isNew ? "Create" : "Save") {
          let history = app.history
          if let i = history.shelfBoards.firstIndex(where: { $0.id == draft.id }) {
            history.shelfBoards[i].name = name
            history.shelfBoards[i].colorIndex = draft.colorIndex
          } else {
            draft.name = name
            history.shelfBoards.append(draft)
            let available = history.items
            history.toggleBoard(draft.id, clips: request.items.filter { available.contains($0) })
          }
          history.showBoard(draft.id)
          dismiss()
        }
        .keyboardShortcut(.defaultAction)
        .disabled(name.isEmpty || duplicate || name.count > 48)
      }
    }
    .padding(22).frame(width: 350)
    .onAppear { focused = true }
  }
}

struct ShelfLibraryControls: View {
  @State private var app = AppState.shared
  private var history: History { app.history }
  private var filter: ShelfFilter { history.shelfFilter }

  var body: some View {
    HStack(spacing: 8) {
      Menu {
        Picker("Content type", selection: binding(\.kind)) {
          ForEach(ShelfFilter.Kind.allCases) { kind in Text(kind.rawValue).tag(kind) }
        }.pickerStyle(.menu)
        Menu("Source app") {
          Button("All apps") { set(\.source, nil) }
          Divider()
          ForEach(history.shelfSources, id: \.id) { source in
            Button { set(\.source, source.id) } label: {
              if filter.source == source.id { Label(source.name, systemImage: "checkmark") }
              else { Text(source.name) }
            }
          }
        }
        Picker("Copied", selection: binding(\.days)) {
          Text("Any time").tag(0)
          Text("Last 24 hours").tag(1)
          Text("Last 7 days").tag(7)
          Text("Last 30 days").tag(30)
        }.pickerStyle(.menu)
        Divider()
        Button("Clear Filters") { clearFilters() }.disabled(!filter.isFiltered)
      } label: {
        Image(systemName: filter.isFiltered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
          .font(.system(size: 18, weight: .medium))
          .foregroundStyle(filter.isFiltered ? Color.accentColor : Color.primary)
          .frame(width: 26, height: 31)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel("Filter clipboard")
      if filter.isFiltered {
        Button { clearFilters() } label: {
          HStack(spacing: 5) {
            Text(filterLabel).lineLimit(1).frame(maxWidth: 125)
            Image(systemName: "xmark.circle.fill")
          }.padding(.horizontal, 9).frame(height: 27).background(Color.accentColor.opacity(0.16), in: Capsule())
        }.buttonStyle(.plain).help("Clear filters")
      }
      if !history.shelfBoards.isEmpty {
        Menu {
          ForEach(history.shelfBoards) { board in
            Button { history.showBoard(board.id) } label: {
              Label(board.name, systemImage: board.id == filter.boardID ? "checkmark" : "circle.fill")
                .foregroundStyle(board.tint)
            }
          }
          if let current = history.currentBoard {
            Divider()
            Button("Edit Pinboard…") { app.editBoard(current) }
            Button("Remove Pinboard, Keep Pins") {
              history.showBoard(nil)
              history.shelfBoards.removeAll { $0.id == current.id }
            }
          }
        } label: {
          HStack(spacing: 5) {
            Image(systemName: "square.stack.fill").foregroundStyle(history.currentBoard?.tint ?? Color.secondary)
            if let board = history.currentBoard { Text(board.name).lineLimit(1).frame(maxWidth: 104) }
          }.padding(.horizontal, 5).frame(height: 31)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Pinboards")
      }
      Button { app.editBoard() } label: {
        Image(systemName: "plus").font(.system(size: 16, weight: .medium)).frame(width: 25, height: 31)
      }.buttonStyle(.plain).help("New Pinboard (⇧⌘N)").accessibilityLabel("New Pinboard")
    }
  }

  private var filterLabel: String {
    var parts: [String] = []
    if filter.kind != .all { parts.append(filter.kind.rawValue) }
    if let source = filter.source { parts.append(ClipSource(source).name) }
    if filter.days != 0 { parts.append("\(filter.days)d") }
    return parts.joined(separator: " · ")
  }

  private func clearFilters() { history.applyShelfFilter(.init(boardID: filter.boardID)) }
  private func set<T>(_ key: WritableKeyPath<ShelfFilter, T>, _ value: T) {
    var next = filter
    next[keyPath: key] = value
    history.applyShelfFilter(next)
  }

  private func binding<T>(_ key: WritableKeyPath<ShelfFilter, T>) -> Binding<T> {
    Binding(get: { filter[keyPath: key] }, set: { set(key, $0) })
  }
}

struct ClipSource: Identifiable {
  let id: String
  let name: String
  private static var names: [String: String] = ["": "Clipboard", "iCloud": "iCloud"]

  init(_ bundle: String) {
    id = bundle
    if let cached = Self.names[bundle] { name = cached; return }
    name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?
      .deletingPathExtension().lastPathComponent ?? bundle
    Self.names[bundle] = name
  }
}
