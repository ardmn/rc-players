#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// What a user can see or do with a player.
  struct PlayerObservation: Equatable {
    let picture: Data
    let frames: [Int: CGRect]
    let presses: [String]
    let voiceOver: [String]
  }

  /// A click that has happened at `windowPoint`: a window never shown recognizes none itself.
  private final class EndedClick: NSClickGestureRecognizer {
    var windowPoint = NSPoint.zero

    override var state: NSGestureRecognizer.State {
      get { .ended }
      set {}
    }

    override func location(in view: NSView?) -> NSPoint {
      view?.convert(windowPoint, from: nil) ?? windowPoint
    }
  }

  /// A long press that has just been recognized at `windowPoint`.
  private final class BegunLongPress: NSPressGestureRecognizer {
    var windowPoint = NSPoint.zero

    override var state: NSGestureRecognizer.State {
      get { .began }
      set {}
    }

    override func location(in view: NSView?) -> NSPoint {
      view?.convert(windowPoint, from: nil) ?? windowPoint
    }
  }

  extension PressKind {
    /// The replay step of this press.
    fileprivate var replayStep: String {
      switch self {
      case .tap: "click"
      case .longPress: "longPress"
      case .doubleTap: "doubleClick"
      }
    }

    @MainActor fileprivate func isRecognized(by recognizer: NSGestureRecognizer) -> Bool {
      switch self {
      case .tap: (recognizer as? NSClickGestureRecognizer)?.numberOfClicksRequired == 1
      case .longPress: recognizer is NSPressGestureRecognizer
      case .doubleTap: (recognizer as? NSClickGestureRecognizer)?.numberOfClicksRequired == 2
      }
    }
  }

  /// The places of the colors in a player's picture.
  struct WrapperPicture {
    private static let bytesPerPixel = 4
    /// How far a channel of a drawn color may be from the document's, for color matching.
    private static let channelTolerance = 26  // lint-ok: R13 a tenth of an 8-bit channel
    private let bytes: [UInt8]
    private let width: Int
    private let height: Int
    private let pixelsPerPoint: CGFloat

    init(_ image: CGImage, pointsWide: CGFloat) throws {
      width = image.width
      height = image.height
      pixelsPerPoint = CGFloat(image.width) / pointsWide
      let bitsPerChannel = 8
      let bytesPerRow = image.width * Self.bytesPerPixel
      var drawn = [UInt8](repeating: 0, count: bytesPerRow * image.height)
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      try drawn.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: bitsPerChannel, bytesPerRow: bytesPerRow, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      bytes = drawn
    }

    /// The smallest rectangle around every pixel of `color`, in points, or nil without one.
    func bounds(of color: WrapperColor) -> CGRect? {
      let channels = color.channels.map { Int($0 * Float(UInt8.max)) }
      var (minX, minY, maxX, maxY) = (width, height, -1, -1)
      for y in 0..<height {
        for x in 0..<width {
          let pixel = (y * width + x) * Self.bytesPerPixel
          let isColor = channels.indices.allSatisfy {
            abs(Int(bytes[pixel + $0]) - channels[$0]) <= Self.channelTolerance
          }
          guard isColor else { continue }

          (minX, maxX) = (min(minX, x), max(maxX, x))
          (minY, maxY) = (min(minY, y), max(maxY, y))
        }
      }
      guard maxX >= 0 else { return nil }

      return CGRect(
        x: CGFloat(minX) / pixelsPerPoint, y: CGFloat(minY) / pixelsPerPoint,
        width: CGFloat(maxX - minX + 1) / pixelsPerPoint,
        height: CGFloat(maxY - minY + 1) / pixelsPerPoint)
    }
  }

  /// Where the replayed frame's tree puts a component, and whether it is gone there.
  struct DrawnComponent: Equatable {
    let frame: CGRect
    let isGone: Bool
  }

  /// One frame of the replay, which plays the input steps and then captures the document.
  struct WrapperReplay {
    let picture: WrapperPicture
    /// The components of the drawn tree by id.
    let components: [Int: DrawnComponent]
    private let values: [String: Any]

    /// Presses `kind` at `point`, or nothing, then captures `document`.
    @MainActor static func pressing(
      _ kind: PressKind, at point: CGPoint, in document: WrapperDocument
    ) throws -> WrapperReplay {
      try WrapperReplay(document, steps: [pressStep(kind, at: point, seconds: 0)], timeSeconds: 1)
    }

    static func pressStep(
      _ kind: PressKind = .tap, at point: CGPoint, seconds: TimeInterval
    ) -> [String: Any] {
      ["kind": kind.replayStep, "x": point.x, "y": point.y, "at": seconds]
    }

    @MainActor init(
      _ document: WrapperDocument, steps: [[String: Any]] = [], timeSeconds: TimeInterval,
      firstPaintTime: TimeInterval? = nil
    ) throws {
      // Each capture opens a window, which WindowServer keeps until the flush.
      defer { CATransaction.flush() }
      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.wireData, timeSeconds: timeSeconds, executionLimits: .init(),
        values: NativeMacValueRequest(
          floats: [String(WrapperVariables.scrollPosition)],
          integers: document.integers.keys.map(String.init)),
        steps: try JSONDecoder().decode(
          [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: steps)),
        firstPaintTime: firstPaintTime)
      let bitmap = try #require(NSBitmapImageRep(data: frame.png))
      picture = try WrapperPicture(
        try #require(bitmap.cgImage), pointsWide: CGFloat(WrapperDocument.side))
      values = try #require(frame.values)
      let drawn = try frame.tree.map { entry in
        let number = { (key: String) in try #require(entry[key] as? Double) }
        let componentFrame = try CGRect(
          x: number("x"), y: number("y"), width: number("width"), height: number("height"))
        let component = DrawnComponent(
          frame: componentFrame, isGone: try #require(entry["isGone"] as? Bool))
        return (try #require(entry["id"] as? Int), component)
      }
      components = Dictionary(drawn, uniquingKeysWith: { first, _ in first })
    }

    var scrollPosition: Double? {
      let floats = values["floats"] as? [String: Any]
      return (floats?[String(WrapperVariables.scrollPosition)] as? NSNumber)?.doubleValue
    }

    /// Whether the click of `componentID` has run and written its variable.
    func hasPressed(_ componentID: Int) -> Bool {
      integer(WrapperVariables.pressed(componentID)) == 1
    }

    /// What the document's integer `variable` holds once the steps have run.
    func integer(_ variable: Int) -> Int? {
      (values["integers"] as? [String: Int])?[String(variable)]
    }
  }

  /// The one window of these suites: deferred and never shown, so WindowServer holds none.
  @MainActor private enum WrapperWindow {
    static let window: NSWindow = {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: WrapperDocument.side, height: WrapperDocument.side),
        styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      return window
    }()
  }

  /// The containers the running case has put into the window, one for each of its players.
  @MainActor private final class WrapperContainers {
    @TaskLocal static var ofRunningCase: WrapperContainers?

    private var containers: [NSView] = []

    func addContainer() -> NSView {
      let side = WrapperDocument.side
      let container = FlippedContainer(frame: NSRect(x: 0, y: 0, width: side, height: side))
      WrapperWindow.window.contentView?.addSubview(container)
      containers.append(container)
      return container
    }

    func removeAll() {
      for container in containers { container.removeFromSuperview() }
      containers = []
    }
  }

  /// Removes each case's players from the window when the case ends; `WrapperPlayer` needs it.
  struct RemovesWrapperPlayers: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
      testCase == nil ? nil : self
    }

    func provideScope(
      for test: Test, testCase: Test.Case?,
      performing function: @Sendable () async throws -> Void
    ) async throws {
      let containers = await WrapperContainers()
      try await WrapperContainers.$ofRunningCase.withValue(containers) {
        try await perform(function, thenCleanUp: containers.removeAll)
      }
    }
  }

  private final class FlippedContainer: NSView {
    override var isFlipped: Bool { true }
  }

  /// One player in the shared window.
  @MainActor final class WrapperPlayer {
    private final class Log { var events: [String] = [] }

    /// Points between presses: half the side of the smallest button.
    static let fineGridStep = 10

    let view: NSView
    var window: NSWindow { WrapperWindow.window }
    let document: WrapperDocument
    private let log = Log()
    private let gridStep: Int

    var events: [String] { log.events }

    init(_ document: WrapperDocument, gridStep: Int = WrapperPlayer.fineGridStep) throws {
      self.document = document
      self.gridStep = gridStep
      let log = log
      view = try NativeAppKitWindowController.makeView(
        data: document.wireData, onEvent: { log.events.append(String(describing: $0)) })
      try #require(WrapperContainers.ofRunningCase).addContainer().addSubview(view)
      resize(WrapperDocument.side)
    }

    func resize(_ side: Int) {
      view.frame = NSRect(x: 0, y: 0, width: side, height: side)
      layout()
    }

    func layout() {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
    }

    /// How many views in the player stand for the component `componentID`.
    func viewCount(of componentID: Int) -> Int {
      let identifier = nativeComponentAccessibilityIdentifier(componentID: componentID)
      func count(in parent: NSView) -> Int {
        parent.subviews.reduce(parent.accessibilityIdentifier() == identifier ? 1 : 0) {
          $0 + count(in: $1)
        }
      }
      return count(in: view)
    }

    /// The newest tree, above the one a `StateLayout` fades out.
    private var newestTree: NSView { view.subviews.last ?? view }

    var isFading: Bool { view.subviews.count > 1 }

    /// Returns once the tree that fades out is gone.
    func settle() async throws {
      try await waitUntil("the old tree is removed") {
        layout()
        return !isFading
      }
    }

    /// The frame of the component's view in the player's coordinates, rounded to half points.
    func frame(of componentID: Int) -> CGRect? {
      guard let component = newestTree.componentView(withID: componentID),
        !component.isHiddenOrHasHiddenAncestor
      else { return nil }

      let frame = component.convert(component.bounds, to: view)
      let halves = { (coordinate: CGFloat) in (coordinate * 2).rounded() / 2 }
      return CGRect(
        x: halves(frame.minX), y: halves(frame.minY), width: halves(frame.width),
        height: halves(frame.height))
    }

    func bitmap() throws -> NSBitmapImageRep {
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      return bitmap
    }

    func picture() throws -> WrapperPicture {
      try WrapperPicture(try #require(try bitmap().cgImage), pointsWide: view.bounds.width)
    }

    /// The recognizers of `kind` that a press at `point` reaches, innermost first, as AppKit asks
    /// them; nothing is sent.
    private func recognizers(
      reachedAt point: CGPoint, _ kind: PressKind
    ) throws -> [(view: NSView, recognizer: NSGestureRecognizer)] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      guard let hit = view.hitTest(view.convert(point, to: view.superview)) else { return [] }

      let reachedViews = sequence(first: hit) { $0 === self.view ? nil : $0.superview }
      return reachedViews.compactMap { reached in
        reached.gestureRecognizers.first {
          kind.isRecognized(by: $0)
            && ($0.delegate?.gestureRecognizer?($0, shouldAttemptToRecognizeWith: event) ?? true)
        }.map { (reached, $0) }
      }
    }

    /// Presses at `point` and returns the events of the click that answers.
    @discardableResult
    func press(at point: CGPoint, _ kind: PressKind = .tap) throws -> [String] {
      let before = log.events.count
      if let answering = try recognizers(reachedAt: point, kind).first {
        try send(
          answering.recognizer, on: answering.view, at: view.convert(point, to: nil), kind)
      }
      return Array(log.events.dropFirst(before))
    }

    /// Runs the click of the component `componentID`.
    func press(component componentID: Int) throws {
      let component = try #require(newestTree.componentView(withID: componentID))
      let click = try #require(
        component.gestureRecognizers.first { PressKind.tap.isRecognized(by: $0) })
      let middle = NSPoint(x: component.bounds.midX, y: component.bounds.midY)
      try send(click, on: component, at: component.convert(middle, to: nil), .tap)
      layout()
    }

    private func send(
      _ recognizer: NSGestureRecognizer, on component: NSView, at windowPoint: NSPoint,
      _ kind: PressKind
    ) throws {
      let recognized: NSGestureRecognizer
      switch kind {
      case .tap, .doubleTap:
        let click = EndedClick(target: recognizer.target, action: recognizer.action)
        click.windowPoint = windowPoint
        recognized = click
      case .longPress:
        let longPress = BegunLongPress(target: recognizer.target, action: recognizer.action)
        longPress.windowPoint = windowPoint
        recognized = longPress
      }
      component.addGestureRecognizer(recognized)
      defer { component.removeGestureRecognizer(recognized) }
      NSApplication.shared.sendAction(
        try #require(recognizer.action), to: recognized.target, from: recognized)
    }

    func elements() -> [any NSAccessibilityProtocol] {
      func reachable(from parent: any NSAccessibilityProtocol) -> [any NSAccessibilityProtocol] {
        (parent.accessibilityChildren() ?? [])
          .compactMap { $0 as? any NSAccessibilityProtocol }
          .filter { ($0 as? NSView)?.isHiddenOrHasHiddenAncestor != true }
          .flatMap { [$0] + reachable(from: $0) }
      }
      return reachable(from: view)
    }

    /// What a press at each point of a grid would reach; nothing is sent.
    private func gridPresses() throws -> [String] {
      let points = stride(from: gridStep / 2, to: Int(view.bounds.width), by: gridStep)
      return try points.flatMap { y in
        try points.map { x in try receivers(at: CGPoint(x: x, y: y)) }
      }
    }

    /// The identifiers of the views whose click a press at `point` would reach, innermost first.
    private func receivers(at point: CGPoint) throws -> String {
      try recognizers(reachedAt: point, .tap).map { $0.view.accessibilityIdentifier() }
        .joined(separator: ",")
    }

    func observe() throws -> PlayerObservation {
      let picture = try #require(try bitmap().representation(using: .png, properties: [:]))
      let frames = document.componentIDs.compactMap { componentID in
        frame(of: componentID).map { (componentID, $0) }
      }
      let voiceOver = elements().map { element in
        "\(element.accessibilityLabel() ?? "") \(element.accessibilityRole()?.rawValue ?? "") "
          + "\(element.accessibilityFrame().offsetBy(dx: -window.frame.minX, dy: -window.frame.minY))"
      }
      return PlayerObservation(
        picture: picture, frames: Dictionary(frames, uniquingKeysWith: { first, _ in first }),
        presses: try gridPresses(), voiceOver: voiceOver)
    }
  }

  /// Compares a document with the one whose every wrapper keeps its view. AndroidX plays both alike
  /// (see `WrapperItem`); a test that uses twins also checks what they show against AndroidX.
  @MainActor struct WrapperTwins {
    let player: WrapperPlayer
    let twin: WrapperPlayer

    init(_ document: WrapperDocument, gridStep: Int = WrapperPlayer.fineGridStep) throws {
      player = try WrapperPlayer(document, gridStep: gridStep)
      twin = try WrapperPlayer(document.withEveryWrapperKept, gridStep: gridStep)
    }

    func expectSame(_ moment: Comment, sourceLocation: SourceLocation = #_sourceLocation) throws {
      let seen = try player.observe()
      let expected = try twin.observe()
      #expect(seen.picture == expected.picture, moment, sourceLocation: sourceLocation)
      #expect(seen.frames == expected.frames, moment, sourceLocation: sourceLocation)
      #expect(seen.presses == expected.presses, moment, sourceLocation: sourceLocation)
      #expect(seen.voiceOver == expected.voiceOver, moment, sourceLocation: sourceLocation)
    }

    func settle() async throws {
      try await player.settle()
      try await twin.settle()
    }

    /// Runs the same step on both players.
    func both(_ step: (WrapperPlayer) throws -> Void) rethrows {
      try step(player)
      try step(twin)
    }
  }
#endif
