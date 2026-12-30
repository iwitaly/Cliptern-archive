import Defaults
import SwiftUI

// An NSPanel subclass that implements floating panel traits.
// https://stackoverflow.com/questions/46023769/how-to-show-a-window-without-stealing-focus-on-macos
class FloatingPanel<Content: View>: NSPanel, NSWindowDelegate {
  var isPresented: Bool = false
  var statusBarButton: NSStatusBarButton?
  let onClose: () -> Void
  private var inspector: NSPanel?
  private var pendingClose: UUID?
  var isShelfPreviewVisible: Bool { inspector?.isVisible == true }

  override var isMovable: Bool {
    get { !Defaults[.shelfMode] && Defaults[.popupPosition] != .statusItem }
    set {}
  }

  init(
    contentRect: NSRect,
    identifier: String = "",
    statusBarButton: NSStatusBarButton? = nil,
    onClose: @escaping () -> Void,
    view: () -> Content
  ) {
    self.onClose = onClose

    super.init(
        contentRect: contentRect,
        styleMask: [.nonactivatingPanel, .resizable, .closable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )

    self.statusBarButton = statusBarButton
    self.identifier = NSUserInterfaceItemIdentifier(identifier)

    Defaults[.windowSize] = contentRect.size
    delegate = self

    animationBehavior = .none
    isReleasedWhenClosed = false
    isFloatingPanel = true
    // TODO: Automatically detect Chrome autofill that uses window layer 999 and set to screenSaver (1000). See #1403.
    level = .statusBar
    collectionBehavior = [.auxiliary, .stationary, .moveToActiveSpace, .fullScreenAuxiliary]
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    isMovableByWindowBackground = true
    hidesOnDeactivate = false
    backgroundColor = .clear
    isOpaque = false
    titlebarSeparatorStyle = .none

    // Hide all traffic light buttons
    standardWindowButton(.closeButton)?.isHidden = true
    standardWindowButton(.miniaturizeButton)?.isHidden = true
    standardWindowButton(.zoomButton)?.isHidden = true

    let host = NSHostingView(
      rootView: FloatingPanelRootView(
        content: view(),
        onWindowDragEnded: { [weak self] in
          self?.saveWindowPosition()
        }
      )
    )
    host.sizingOptions = []
    contentView = host
    applyRoundedCorners()
  }

  private func applyRoundedCorners() {
    let radius = Defaults[.shelfMode] ? 24 : Popup.cornerRadius + Popup.horizontalPadding

    for view in [contentView, contentView?.superview].compactMap({ $0 }) {
      view.wantsLayer = true
      view.layer?.cornerRadius = radius
      view.layer?.cornerCurve = .continuous
      view.layer?.masksToBounds = true
    }
  }

  func toggle(height: CGFloat, at popupPosition: PopupPosition = Defaults[.popupPosition]) {
    if isPresented {
      close()
    } else {
      open(height: height, at: popupPosition)
    }
  }

  func open(height: CGFloat, at popupPosition: PopupPosition = Defaults[.popupPosition]) {
    let reversingExit = pendingClose != nil
    pendingClose = nil
    ignoresMouseEvents = false
    hasShadow = !Defaults[.shelfMode]
    if !reversingExit || !Defaults[.shelfMode] {
      contentView?.layer?.removeAnimation(forKey: "shelfSlide")
    }
    isMovableByWindowBackground = !Defaults[.shelfMode]
    if Defaults[.shelfMode] {
      let app = AppState.shared
      app.popup.prepareShelf()
      let displays = NSScreen.screens
      let activeWindow = NSWorkspace.shared.frontmostApplication?.windowFrame
      let activeScreen = activeWindow.flatMap { window in
        displays.first { $0.frame.contains(CGPoint(x: window.midX, y: window.midY)) }
      }
      let pointerScreen = displays.first { $0.frame.contains(NSEvent.mouseLocation) }
      guard let display = (popupPosition == .statusItem ? pointerScreen : activeScreen)
        ?? pointerScreen ?? NSScreen.main else { return }
      styleMask.remove(.resizable)
      applyRoundedCorners()
      setFrame(Self.shelfFrame(on: display.frame, height: Defaults[.shelfHeight]), display: false)
      app.history.searchQuery = ""
      app.navigator.select(item: app.history.items.first)
      isPresented = true
      contentView?.layoutSubtreeIfNeeded()
      animateShelf(entering: true)
      orderFrontRegardless()
      makeKey()
      return
    }
    applyRoundedCorners()
    styleMask.insert(.resizable)
    let size = Defaults[.windowSize]
    let miniumHeight: CGFloat = AppState.shared.popup.minimumHeight
    let finalWidth = size.width
    let finalHeight = max(min(height, size.height), miniumHeight)
    setContentSize(NSSize(width: finalWidth, height: finalHeight))
    setFrameOrigin(popupPosition.origin(size: frame.size, statusBarButton: statusBarButton))
    orderFrontRegardless()
    makeKey()
    isPresented = true

    if popupPosition == .statusItem {
      DispatchQueue.main.async {
        self.statusBarButton?.isHighlighted = true
      }
    }
  }

  // Use the physical frame including the Dock area, also on offset displays.
  static func shelfFrame(on display: NSRect, height: CGFloat) -> NSRect {
    NSRect(origin: display.origin, size: NSSize(
      width: display.width, height: min(max(220, height.rounded()), 400, display.height)
    ))
  }

  override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect {
    if Defaults[.shelfMode] { return rect }
    return super.constrainFrameRect(rect, to: screen)
  }

  func resizeShelf(to height: CGFloat) {
    guard isPresented, Defaults[.shelfMode], let screen else { return }
    setFrame(Self.shelfFrame(on: screen.frame, height: height), display: true)
    positionInspector()
  }

  override func sendEvent(_ event: NSEvent) {
    if Defaults[.shelfMode], event.type == .keyDown,
       AppState.shared.popup.handleShelfKey(event) == nil { return }
    super.sendEvent(event)
  }

  func focusShelfSearch() {
    AppState.shared.popup.shelfSearching = true
    NotificationCenter.default.post(name: .focusShelfSearch, object: self)
  }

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
    guard height > 110 else { self.inspector = nil; return }
    inspector.setFrame(NSRect(
      x: frame.midX - width / 2, y: frame.maxY + 18, width: width, height: height
    ), display: true)
  }

  func closeShelfPreview() {
    guard let inspector else { return }
    removeChildWindow(inspector)
    inspector.orderOut(nil)
    self.inspector = nil
  }

  // Reversing a partially completed transition should continue from the
  // pixels on screen. The model layer stays at rest for fast reopening.
  private func animateShelf(entering: Bool) {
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

  func verticallyResize(to newHeight: CGFloat) {
    var newSize = frame.size
    newSize.height = newHeight
    var newOrigin = frame.origin
    newOrigin.y += (frame.height - newSize.height)

    NSAnimationContext.runAnimationGroup { (context) in
      context.duration = 0.2
      animator().setFrame(NSRect(origin: newOrigin, size: newSize), display: true)
    }
  }

  func determinePreviewPlacement() {
    let preview = AppState.shared.preview
    guard !preview.state.isOpen else { return }
    let newSize = preview.computeSizeWithPreview(frame.size, state: .open)
    preview.placement = preview.computePlacement(window: self, for: newSize)
  }

  func saveWindowPosition() {
    guard !Defaults[.shelfMode] else { return }
    if let screenFrame = screen?.visibleFrame {
      // Only store the size of the window without the preview
      let width = AppState.shared.preview.contentWidth

      let anchorX = frame.minX + width / 2 - screenFrame.minX
      let anchorY = frame.maxY - screenFrame.minY
      Defaults[.windowPosition] = NSPoint(x: anchorX / screenFrame.width, y: anchorY / screenFrame.height)
    }
  }

  func saveWindowFrame(frame: NSRect) {
    Defaults[.windowSize] = frame.size
    saveWindowPosition()
  }

  func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
    guard !Defaults[.shelfMode] else { return frameSize }
    let preview = AppState.shared.preview

    if inLiveResize && preview.resizingMode == .none {
      let screenPoint = NSEvent.mouseLocation
      let windowPoint = convertPoint(fromScreen: screenPoint)
      let location: SlideoutPlacement = windowPoint.x <= frame.width / 2 ? .left : .right
      if (location == preview.placement) && preview.state == .open {
        preview.startResize(mode: .slideout)
      } else {
        preview.startResize(mode: .content)
      }
    }

    var finalFrameSize = frameSize
    var minContent = preview.minimumContentWidth
    var minPreview = 0.0

    if inLiveResize && preview.resizingMode != .none {
      if preview.resizingMode == .content && preview.state == .open {
        minPreview = preview.slideoutWidth
      }
      if preview.resizingMode == .slideout {
        minPreview = preview.minimumSlideoutWidth
        minContent = preview.contentWidth
      }
    }
    finalFrameSize.width = max(finalFrameSize.width, minContent + minPreview)

    if !AppState.shared.preview.state.isAnimating {
      var size = frame.size
      // Only store the size of the window without the preview
      size.width = AppState.shared.preview.contentWidth
      saveWindowFrame(frame: NSRect(origin: frame.origin, size: size))
    }

    let minimumHeight = AppState.shared.popup.minimumHeight
    finalFrameSize.height = max(finalFrameSize.height, minimumHeight)

    return finalFrameSize
  }

  func windowWillMove(_ notification: Notification) {
    if !Defaults[.shelfMode] { determinePreviewPlacement() }
  }

  func windowDidMove(_ notification: Notification) {
    if !Defaults[.shelfMode] { determinePreviewPlacement() }
  }

  func windowWillStartLiveResize(_ notification: Notification) {
    AppState.shared.preview.cancelAutoOpen()
  }

  func windowDidEndLiveResize(_ notification: Notification) {
    AppState.shared.preview.startAutoOpen()
    AppState.shared.preview.endResize()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    guard !Defaults[.shelfMode] else { return }
    AppState.shared.preview.enableAutoOpen()

    if AppState.shared.navigator.leadHistoryItem != nil {
      AppState.shared.preview.startAutoOpen()
    }
  }

  func windowDidResignKey(_ notification: Notification) {
    AppState.shared.preview.disableAutoOpen()
  }

  // Close automatically when out of focus, e.g. outside click.
  override func resignKey() {
    super.resignKey()
    // Don't hide while a modal interaction from this panel is active.
    if isPresented && NSApp.alertWindow == nil && !AppState.shared.suppressPopupAutoClose {
      close()
    }
  }

  override func close() {
    guard isPresented else { return }
    // An outside click has already resigned key status, but the panel is
    // still visible. Make it click-through for the entire closing animation.
    if Defaults[.shelfMode], isVisible {
      isPresented = false
      closeShelfPreview()
      ignoresMouseEvents = true
      animateShelf(entering: false)
    } else {
      dismissForPaste()
    }
  }

  // Never delay delivery of the paste shortcut for an exit animation.
  func dismissForPaste() {
    isPresented = false
    pendingClose = nil
    closeShelfPreview()
    super.close()
    contentView?.layer?.removeAnimation(forKey: "shelfSlide")
    let appState = AppState.shared
    appState.history.shelfFilter = .init()
    appState.history.shelfPinnedOnly = false
    appState.popup.shelfSearching = false
    appState.preview.state = .closed
    appState.isEditingItem = false
    appState.navigator.isDragAndDropInProgress = false
    appState.navigator.isManualMultiSelect = false
    isPresented = false
    statusBarButton?.isHighlighted = false
    onClose()
  }

  // Allow text inputs inside the panel can receive focus
  override var canBecomeKey: Bool {
    return true
  }
}

private struct FloatingPanelRootView<Content: View>: View {
  @Default(.shelfMode) private var shelfMode

  let content: Content
  let onWindowDragEnded: () -> Void

  var body: some View {
    if shelfMode {
      content.ignoresSafeArea()
    } else {
      content
        // The safe area is ignored because the title bar still interferes with the geometry
        .ignoresSafeArea()
        .gesture(DragGesture().onEnded { _ in onWindowDragEnded() })
    }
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
