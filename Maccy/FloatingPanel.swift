import Defaults
import SwiftUI

/// A nonactivating panel keeps the document that receives the paste frontmost.
final class FloatingPanel<Content: View>: NSPanel {
  private(set) var isPresented = false
  private let makeContent: @MainActor () -> Content
  private var inspector: ShelfPreviewPanel?
  private var pendingClose: UUID?
  var isShelfPreviewVisible: Bool { inspector?.isVisible == true }

  init(view: @escaping @MainActor () -> Content) {
    makeContent = view
    super.init(
      contentRect: Self.shelfFrame(on: NSScreen.main?.frame ?? .zero, height: Defaults[.shelfHeight]),
      styleMask: [.nonactivatingPanel, .closable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    if let bundleID = Bundle.main.bundleIdentifier { identifier = NSUserInterfaceItemIdentifier(bundleID) }
    animationBehavior = .none
    isReleasedWhenClosed = false
    isFloatingPanel = true
    level = .statusBar
    collectionBehavior = [.auxiliary, .stationary, .moveToActiveSpace, .fullScreenAuxiliary]
    isMovable = false
    isMovableByWindowBackground = false
    hidesOnDeactivate = false
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    standardWindowButton(.closeButton)?.isHidden = true
    standardWindowButton(.miniaturizeButton)?.isHidden = true
    standardWindowButton(.zoomButton)?.isHidden = true

    contentView = nil
  }

  // Keep the panel itself reusable, but don't subscribe to clipboard changes
  // or run SwiftUI's relative date updates while it is hidden.
  private func mountShelf() {
    let host = NSHostingView(rootView: makeContent().ignoresSafeArea())
    host.sizingOptions = []
    contentView = host
    for view in [contentView, contentView?.superview].compactMap({ $0 }) {
      view.wantsLayer = true
      view.layer?.cornerRadius = 24
      view.layer?.cornerCurve = .continuous
      view.layer?.masksToBounds = true
    }
  }

  override var canBecomeKey: Bool { true }

  func toggle(fromMenuBar: Bool = false) {
    if isPresented { close() } else { open(fromMenuBar: fromMenuBar) }
  }

  func open(fromMenuBar: Bool = false) {
    guard !isPresented, let display = Self.display(fromMenuBar: fromMenuBar) else { return }
    // Keep the presentation layer intact when reopening during the slide out.
    pendingClose = nil
    ignoresMouseEvents = false
    AppState.shared.popup.prepareShelf()
    setFrame(Self.shelfFrame(on: display.frame, height: Defaults[.shelfHeight]), display: false)
    isPresented = true
    if contentView == nil { mountShelf() }
    contentView?.layoutSubtreeIfNeeded()
    animateShelf(entering: true)
    orderFrontRegardless()
    makeKey()
  }

  // A menu bar click belongs to the pointer display. A shortcut follows the
  // active document, falling back to the pointer if its frame is unavailable.
  private static func display(fromMenuBar: Bool) -> NSScreen? {
    let displays = NSScreen.screens
    if !fromMenuBar, let window = NSWorkspace.shared.frontmostApplication?.windowFrame,
       let active = displays.first(where: { $0.frame.contains(CGPoint(x: window.midX, y: window.midY)) }) {
      return active
    }
    return displays.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
  }

  // Use the physical frame including the Dock area, also on offset displays.
  static func shelfFrame(on display: NSRect, height: CGFloat) -> NSRect {
    NSRect(origin: display.origin, size: NSSize(
      width: display.width, height: min(max(220, height.rounded()), 400, display.height)
    ))
  }

  override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }

  func resizeShelf(to height: CGFloat) {
    guard isPresented, let screen else { return }
    setFrame(Self.shelfFrame(on: screen.frame, height: height), display: true)
    positionInspector()
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, AppState.shared.popup.handleShelfKey(event) == nil { return }
    super.sendEvent(event)
  }

  func focusShelfSearch() {
    AppState.shared.popup.shelfSearching = true
    NotificationCenter.default.post(name: .focusShelfSearch, object: self)
  }

  override func resignKey() {
    super.resignKey()
    guard isPresented, NSApp.alertWindow == nil, !AppState.shared.suppressPopupAutoClose else { return }
    close()
  }

  override func close() {
    guard isPresented else { return }
    guard isVisible else { dismissForPaste(); return }
    // An outside click has already resigned key status. Let further clicks
    // reach the active application while the panel is sliding away.
    isPresented = false
    closeShelfPreview()
    ignoresMouseEvents = true
    animateShelf(entering: false)
  }

  // Never delay delivery of the paste shortcut for an exit animation.
  func dismissForPaste() {
    isPresented = false
    pendingClose = nil
    closeShelfPreview()
    super.close()
    contentView?.layer?.removeAnimation(forKey: "shelfSlide")
    // Only tear down after the exit animation completes, or immediately on paste.
    // Reversing an in-flight close keeps both the hosts and their thumbnails.
    contentView = nil
    ShelfRenderer.endSession()
    AppState.shared.popup.resetShelf()
    AppState.shared.isEditingItem = false
  }
}

// MARK: - Preview window

extension FloatingPanel {
  func toggleShelfPreview() {
    if isShelfPreviewVisible { closeShelfPreview(); return }
    guard AppState.shared.navigator.leadHistoryItem != nil else { return }
    let preview = ShelfPreviewPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )
    preview.isReleasedWhenClosed = false
    preview.backgroundColor = .clear
    preview.isOpaque = false
    preview.isMovable = false
    preview.hidesOnDeactivate = false
    preview.hasShadow = true
    preview.level = level
    preview.animationBehavior = .none
    let host = NSHostingView(rootView: ShelfInspector())
    host.sizingOptions = []
    preview.contentView = host
    inspector = preview
    positionInspector()
    guard inspector != nil else { return }
    addChildWindow(preview, ordered: .above)
    preview.orderFrontRegardless()
  }

  private func positionInspector() {
    guard let inspector, let screen else { return }
    let width = min(800, frame.width - 48)
    let height = min(600, screen.visibleFrame.maxY - frame.maxY - 40)
    guard height > 110 else { closeShelfPreview(); return }
    inspector.setFrame(NSRect(
      x: frame.midX - width / 2, y: frame.maxY + 18, width: width, height: height
    ), display: true)
  }

  func closeShelfPreview() {
    guard let inspector else { return }
    if inspector.parent === self { removeChildWindow(inspector) }
    inspector.orderOut(nil)
    inspector.contentView = nil
    self.inspector = nil
  }
}

// MARK: - Reversible shelf transition

private extension FloatingPanel {
  // Reversing a partially completed transition should continue from the
  // pixels on screen. The model layer stays at rest for fast reopening.
  func animateShelf(entering: Bool) {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
          let layer = contentView?.layer else {
      contentView?.layer?.removeAnimation(forKey: "shelfSlide")
      if !entering { dismissForPaste() }
      return
    }
    let duration: TimeInterval = entering ? 0.245 : 0.23
    let direction: CGFloat = layer.superlayer?.isGeometryFlipped == true ? 1 : -1
    let current = layer.animation(forKey: "shelfSlide") == nil ? nil : layer.presentation()
    let slide = CABasicAnimation(keyPath: "transform.translation.y")
    slide.fromValue = current?.transform.m42 ?? (entering ? direction * frame.height : 0)
    slide.toValue = entering ? 0 : direction * frame.height * 0.78
    slide.duration = duration
    slide.timingFunction = entering
      ? CAMediaTimingFunction(controlPoints: 0.18, 0.84, 0.22, 1)
      : CAMediaTimingFunction(controlPoints: 0.32, 0.02, 0.55, 1)
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = current?.opacity ?? (entering ? 0.35 : 1)
    fade.toValue = entering ? 1 : 0
    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    fade.duration = entering ? duration * 0.65 : duration
    let transition = CAAnimationGroup()
    transition.animations = [slide, fade]
    transition.duration = duration
    transition.isRemovedOnCompletion = entering
    transition.fillMode = .forwards
    CATransaction.begin()
    if !entering {
      let token = UUID()
      pendingClose = token
      CATransaction.setCompletionBlock { [weak self] in
        Task { @MainActor in
          guard let self, self.pendingClose == token, !self.isPresented else { return }
          self.dismissForPaste()
        }
      }
    }
    layer.add(transition, forKey: "shelfSlide")
    CATransaction.commit()
  }
}

extension Notification.Name {
  static let focusShelfSearch = NSNotification.Name("MaccyExtended.focusShelfSearch")
}

private final class ShelfPreviewPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

private struct ShelfInspector: View {
  var body: some View {
    if let item = AppState.shared.navigator.leadHistoryItem {
      ShelfDetail(item: item)
    }
  }
}
