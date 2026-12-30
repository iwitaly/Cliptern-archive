import AppKit
import Carbon.HIToolbox
import Defaults
import SwiftUI

/// A short-lived queue. Each ⌘V belongs to the destination application.
/// We only prepare the next pasteboard once the destination has had time to read this one.
@MainActor
final class ShelfQueue {
  static let shared = ShelfQueue()

  private var clips: [QueuedClip] = []
  private var index = 0
  private var expectedChange = 0
  private var monitor: Any?
  private var watchdog: Timer?
  private var advance: Task<Void, Never>?
  private var deadline = Date.distantPast
  private var panel: QueuePanel?
  private var expanded = false

  private init() {}

  var isActive: Bool { !clips.isEmpty }

  func contains(_ id: UUID) -> Bool {
    clips.contains { $0.id == id }
  }

  @discardableResult
  func start(_ selection: [HistoryItemDecorator]) -> Bool {
    #if DEBUG
    guard !History.isRunningUnitTests else { return false }
    #endif
    cancel()
    guard selection.count > 1 else {
      return notice("Select at least two clips with Shift and the arrow keys.")
    }
    guard CGPreflightListenEventAccess() else {
      return notice("Paste Queue needs Input Monitoring to detect ⌘V. You can still use Return to paste the whole group.")
    }
    let original = NSPasteboard.general.changeCount
    let plain = Defaults[.shelfPastePlain]
    let prepared = selection.compactMap { QueuedClip($0, plain: plain) }
    guard prepared.count == selection.count else {
      return notice("A selected clip is unavailable. Your clipboard was left unchanged.")
    }
    guard let listener = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
      guard event.keyCode == kVK_ANSI_V, !event.isARepeat,
            event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command
      else { return }
      self?.didPaste()
    }) else {
      return notice("macOS couldn’t monitor ⌘V. Use Return to paste the whole group.")
    }
    monitor = listener
    clips = prepared
    expectedChange = original
    guard publish() else { return notice("The clipboard changed or is unavailable. Queue stopped.") }
    watchdog = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if Date.now >= self.deadline || NSPasteboard.general.changeCount != self.expectedChange {
          self.cancel()
        }
      }
    }
    return true
  }

  func cancel() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    advance?.cancel()
    advance = nil
    watchdog?.invalidate()
    watchdog = nil
    clips.removeAll()
    index = 0
    expanded = false
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
  }

  private func didPaste() {
    guard isActive, advance == nil else { return }
    guard index + 1 < clips.count, NSPasteboard.general.changeCount == expectedChange else {
      cancel()
      return
    }
    advance = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
      guard let self, !Task.isCancelled else { return }
      self.advance = nil
      self.index += 1
      if !self.publish() { self.cancel() }
    }
  }

  private func publish() -> Bool {
    let board = NSPasteboard.general
    guard board.changeCount == expectedChange, clips.indices.contains(index) else { return false }
    let version = board.prepareForNewContents(with: .currentHostOnly)
    guard board.changeCount == version, board.writeObjects(clips[index].objects) else { return false }
    expectedChange = board.changeCount
    Clipboard.shared.changeCount = expectedChange
    deadline = Date.now.addingTimeInterval(300)
    display()
    return true
  }

  private func notice(_ message: String) -> Bool {
    cancel()
    display(message)
    watchdog = Timer.scheduledTimer(withTimeInterval: 7, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.cancel() }
    }
    return false
  }

  private func display(_ message: String? = nil) {
    let window = panel ?? QueuePanel()
    let screen = window.isVisible ? window.screen : NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
    guard let frame = (screen ?? NSScreen.main)?.visibleFrame else { return }
    let titles = clips.dropFirst(index).prefix(expanded ? 6 : 1).map(\.title)
    let view = QueueView(
      titles: titles, index: index, count: clips.count, expanded: expanded, message: message,
      toggle: { [weak self] in
        self?.expanded.toggle()
        self?.display()
      },
      cancel: { [weak self] in self?.cancel() }
    )
    let host = NSHostingView(rootView: view)
    let size = host.fittingSize
    host.sizingOptions = []
    window.contentView = host
    let x = window.isVisible ? window.frame.minX : frame.maxX - size.width - 18
    let top = window.isVisible ? window.frame.maxY : frame.maxY - 18
    let rect = NSRect(x: x, y: max(frame.minY, top - size.height), width: size.width, height: size.height)
    window.setFrame(rect, display: true)
    window.orderFrontRegardless()
    panel = window
  }
}

/// Copy values out of SwiftData up front. No history object survives in the queue.
private struct QueuedClip {
  let id: UUID
  let title: String
  let objects: [NSPasteboardItem]

  init?(_ clip: HistoryItemDecorator, plain: Bool) {
    let item = clip.item
    id = clip.id
    let files = item.fileURLs
    let label = String(clip.title.prefix(160)).removingScalarsUnsafeForTitleLayout()
    title = label.isEmpty ? (files.first?.lastPathComponent ?? "Image") : label
    if !files.isEmpty {
      var fileObjects = [NSPasteboardItem]()
      for url in files {
        let object = NSPasteboardItem()
        guard object.setString(url.absoluteString, forType: .fileURL) else { return nil }
        fileObjects.append(object)
      }
      objects = fileObjects
    } else {
      let object = NSPasteboardItem()
      if plain, item.imageData == nil,
         let text = ShelfAction.plainText(item.text, rtf: item.rtf, html: item.html) {
        guard object.setString(text, forType: .string) else { return nil }
      } else {
        for content in item.contents {
          let type = NSPasteboard.PasteboardType(content.type)
          guard StorageType.all.types.contains(type), let value = content.value else { continue }
          guard object.setData(value, forType: type) else { return nil }
        }
      }
      guard !object.types.isEmpty else { return nil }
      objects = [object]
    }
    for object in objects {
      guard object.setString("", forType: .transient), object.setString("", forType: .fromMaccy) else { return nil }
    }
  }
}

private final class QueuePanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    isMovableByWindowBackground = true
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    isRestorable = false
  }
}

private struct QueueView: View {
  let titles: [String]
  let index: Int
  let count: Int
  let expanded: Bool
  let message: String?
  let toggle: () -> Void
  let cancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        Image(systemName: "square.stack").foregroundStyle(.tint)
        Text("Paste Queue").fontWeight(.semibold)
        if count > 0 {
          Text(verbatim: "\(index + 1) / \(count)").monospacedDigit().foregroundStyle(.secondary)
        }
        Spacer()
        if count > 0 {
          Button(action: toggle) { Image(systemName: expanded ? "chevron.up" : "chevron.down") }
            .accessibilityLabel(expanded ? "Collapse queue" : "Expand queue")
        }
        Button(action: cancel) { Image(systemName: "xmark") }
          .accessibilityLabel("Close queue")
      }
      if let message {
        Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
      } else {
        ForEach(titles.indices, id: \.self) { offset in
          HStack {
            Text(verbatim: offset == 0 ? "⌘V" : "\(index + offset + 1)")
              .monospacedDigit().foregroundStyle(.secondary).frame(width: 28)
            Text(verbatim: titles[offset]).lineLimit(1)
          }
        }
      }
    }
    .buttonStyle(.plain)
    .padding(12)
    .frame(width: 310)
    .fixedSize(horizontal: false, vertical: true)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
  }
}
