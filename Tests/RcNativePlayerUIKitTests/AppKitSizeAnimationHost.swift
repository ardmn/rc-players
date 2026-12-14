#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A live AppKit document view over a session the test owns, shown in a borderless
  /// `sizeAnimationDocumentSize` window, with the writes, frames and bounds the size-animation
  /// tests drive and read. Call `close()` when the test ends.
  @MainActor final class AppKitSizeAnimationHost {
    typealias Documents = NativeSizeAnimationTestDocuments

    /// The box width the tests write: any other than `Documents.initialMeasuredBoxWidth`.
    static let writtenBoxWidth: Float = 40

    let session: NativeSwiftDocumentSession
    let view: any NativeMacDocumentFrames
    /// The conditions the view reads, whose notification centres the test posts to.
    let hostConditions: NativeMacHostConditions
    private let window: NSWindow?

    /// Opens `document` in a window (unless `inWindow` is false) and, when `laysOut`, lays it out
    /// as AppKit does before the first frame; `animatesLayout` is the view's own animation switch.
    /// The view runs under `executionLimits`, hands the events it delivers to `onEvent` and
    /// reports its errors to `onError`.
    init(
      document: Data, hostConditions: NativeMacHostConditions = .activeAppWithMotion,
      inWindow: Bool = true, laysOut: Bool = true, animatesLayout: Bool = true,
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      onEvent: @escaping (NativeSwiftEvent) -> Void = { _ in },
      onError: @escaping (String) -> Void = { _ in }
    ) throws {
      session = try NativeSwiftDocumentSession.open(data: document)
      self.hostConditions = hostConditions
      view = try NativeAppKitWindowController.makeView(
        session: session, wallClock: .capture, hostConditions: hostConditions,
        animatesLayout: animatesLayout, executionLimits: executionLimits, onEvent: onEvent,
        onError: onError)
      window = inWindow ? Self.window(showing: view) : nil
      view.frame = NSRect(origin: .zero, size: sizeAnimationDocumentSize)
      if laysOut { layOut() }
    }

    /// Lays out what changed since the last layout pass.
    func layOut() {
      view.layoutSubtreeIfNeeded()
    }

    /// Takes the view out of its window and closes the window.
    func close() {
      guard let window else { return }
      window.contentView = nil
      window.close()
    }

    /// Takes the view out of its window, keeping the window to return to.
    func leaveTheWindow() {
      window?.contentView = nil
    }

    /// Puts the view back into the window `leaveTheWindow()` took it out of, and lays it out.
    func returnToTheWindow() {
      window?.contentView = view
      view.frame = NSRect(origin: .zero, size: sizeAnimationDocumentSize)
      layOut()
    }

    /// Resizes the window's content, and with it the view, to `size`, and lays it out.
    func resizeWindow(to size: CGSize) {
      window?.setContentSize(size)
      layOut()
    }

    /// Tells the view the app resigned active, as AppKit does, on its own notification centre.
    func postAppResignedActive() {
      hostConditions.appNotifications.post(
        name: NSApplication.didResignActiveNotification, object: nil)
    }

    /// Tells the view the accessibility display options (Reduce Motion) changed.
    func postAccessibilityDisplayOptionsChanged() {
      hostConditions.workspaceNotifications.post(
        name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    /// Writes `width` to the float named `Documents.measuredBoxWidthName`.
    func writeBoxWidth(_ width: Float) {
      #expect(session.setFloat(width, for: Documents.measuredBoxWidthName))
    }

    /// Writes `visibility` to the integer named `NativeTestDocuments.shownName`.
    func writeBoxVisibility(_ visibility: Int) {
      #expect(session.setInteger(visibility, for: NativeTestDocuments.shownName))
    }

    /// Resolves and lays out 60 Hz frame `frame`.
    func showFrame(_ frame: Int) throws {
      try showFrame(atSeconds: SizeAnimationFrameClock.seconds(ofFrame: frame))
    }

    /// Resolves and lays out the frame at document time `seconds`.
    func showFrame(atSeconds seconds: TimeInterval) throws {
      try view.refresh(timeSeconds: seconds, wallClock: .capture)
    }

    /// Writes `width` as the box's width and shows frame `frame`.
    func showBoxWidth(_ width: Float, atFrame frame: Int) throws {
      writeBoxWidth(width)
      try showFrame(frame)
    }

    /// Writes `visibility` as the box's visibility and shows frame `frame`.
    func showBoxVisibility(_ visibility: Int, atFrame frame: Int) throws {
      writeBoxVisibility(visibility)
      try showFrame(frame)
    }

    /// Writes `writtenBoxWidth` on frame 1 and shows frame 2, inside the default 300 ms motion;
    /// returns the box's width there.
    func boxWidthMidAnimation() throws -> CGFloat {
      try showBoxWidth(Self.writtenBoxWidth, atFrame: 1)
      try showFrame(2)
      return try boxBounds().width
    }

    /// The bounds the conformance tree probe reports for `componentID`.
    func bounds(of componentID: Int) throws -> CGRect {
      try NativeSizeAnimationTree(view.layoutTree()).bounds(of: componentID)
    }

    /// `NativeTestDocuments.boxID`'s bounds.
    func boxBounds() throws -> CGRect {
      try bounds(of: NativeTestDocuments.boxID)
    }

    /// The width of the first rect the document's first canvas paints.
    func drawnRectWidth() throws -> CGFloat {
      var pending: [NSView] = [view]
      var canvas: NativeMacCanvasView?
      while canvas == nil, let next = pending.popLast() {
        canvas = next as? NativeMacCanvasView
        pending.append(contentsOf: next.subviews)
      }
      let rect = try #require(canvas?.commands.first { $0.kind == NativeSwiftDrawKind.rect })
      return CGFloat(rect.geometryValues[2])
    }

    /// Whether the size animations asked for another frame.
    var requestsFrames: Bool { view.requestsLayoutAnimationFrames }

    /// Shows every frame of `oracle` at its document clock, calling `beforeFrame` with each
    /// 1-based frame number first, and returns what `readFrame` reads after each.
    func showFrames<Reading>(
      of oracle: NativeSizeAnimationOracle, beforeFrame: (Int) throws -> Void,
      readFrame: () throws -> Reading
    ) throws -> [Reading] {
      try oracle.documentClockSeconds.enumerated().map { index, clockSeconds in
        try beforeFrame(index + 1)
        try showFrame(atSeconds: clockSeconds)
        return try readFrame()
      }
    }

    /// Writes `oracle`'s host value for `frame`, if it has one, to the float named `name`.
    func writeHostValue(
      of oracle: NativeSizeAnimationOracle, onFrame frame: Int,
      to name: String = sizeAnimationHostValueName
    ) {
      if let written = oracle.hostValueWrites[frame] {
        #expect(session.setFloat(written, for: name))
      }
    }

    /// Lays out every view under the document view again, as a pass that relayouts the whole tree.
    func layOutEveryViewAgain() {
      var pending: [NSView] = [view]
      while let next = pending.popLast() {
        next.needsLayout = true
        pending.append(contentsOf: next.subviews)
      }
      view.layoutSubtreeIfNeeded()
    }

    private static func window(showing view: NSView) -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: sizeAnimationDocumentSize),
        styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = view
      return window
    }
  }

  @MainActor extension NativeMacHostConditions {
    /// An app that is active and does not reduce motion, whatever this machine's state (a test
    /// runner is never the active app), on a system clock that never moves.
    static var activeAppWithMotion: NativeMacHostConditions { switchable() }

    /// Host conditions read from switches a test flips mid-test, on a system clock that never
    /// moves unless `systemClock` is given.
    static func switchable(
      reducesMotion: NativeTestSwitch = NativeTestSwitch(),
      appIsInactive: NativeTestSwitch = NativeTestSwitch(),
      systemClock: NativeTestSystemClock? = nil
    ) -> NativeMacHostConditions {
      // Private notification centres: a post reaches this host's view, not other tests' views.
      NativeMacHostConditions(
        reducesMotion: { reducesMotion.isOn }, isAppActive: { !appIsInactive.isOn },
        systemSeconds: { systemClock?.seconds ?? stillSystemClock() },
        appNotifications: NotificationCenter(), workspaceNotifications: NotificationCenter())
    }

    /// A system clock that never moves, so motions run on the document time the test sets alone.
    static let stillSystemClock: @MainActor () -> TimeInterval = { 0 }
  }

  /// A host setting a test turns on mid-test, read on the main actor.
  @MainActor final class NativeTestSwitch {
    var isOn: Bool

    init(isOn: Bool = false) { self.isOn = isOn }
  }

  /// A system clock that moves only when a test moves it.
  @MainActor final class NativeTestSystemClock {
    var seconds: TimeInterval = 0
  }

  extension NativeMacInputStep {
    /// A conformance click step at (`coordinate`, `coordinate`) with the host at `viewport`, in
    /// the corpus's JSON form, which is the only way the lane builds a step.
    static func click(at coordinate: CGFloat, viewport: CGSize) throws -> NativeMacInputStep {
      let step: [String: Any] = [
        "kind": "click", "x": coordinate, "y": coordinate, "width": viewport.width,
        "height": viewport.height,
      ]
      return try JSONDecoder().decode(
        NativeMacInputStep.self, from: JSONSerialization.data(withJSONObject: step))
    }
  }

  /// The conformance `tree` probe's nodes, by component id.
  struct NativeSizeAnimationTree {
    let nodes: [[String: Any]]

    init(_ nodes: [[String: Any]]) { self.nodes = nodes }

    /// The bounds the probe reports for `componentID`.
    func bounds(of componentID: Int) throws -> CGRect {
      let node = try #require(nodes.first { $0["id"] as? Int == componentID })
      return CGRect(
        x: try #require(node["x"] as? Double), y: try #require(node["y"] as? Double),
        width: try #require(node["width"] as? Double),
        height: try #require(node["height"] as? Double))
    }
  }
#endif
