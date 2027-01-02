#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import CoreText
import Darwin
import QuartzCore
#if canImport(RcNativePlayerCore)
  @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore
#endif
#if canImport(RcPlayerAppleFonts)
  import RcPlayerAppleFonts
#endif

func nativeEventSummary(_ event: NativeSwiftEvent) -> String {
  switch event {
  case .namedAction(let name, let value): return "Named \(name): \(value.summary)"
  case .action(let id): return "Action \(id)"
  case .actionWithMetadata(let id, let metadata): return "Action \(id): \(metadata)"
  case .haptic(let type): return "Haptic \(type)"
  case .playSound(let id, _): return "Sound \(id)"
  }
}

private func nativePlayerEvent(_ event: NativeSwiftEvent) -> RemoteComposeNativePlayerEvent {
  switch event {
  case .namedAction(let name, let value):
    return .namedAction(name: name, value: nativePlayerActionValue(value))
  case .action(let id): return .action(id: id)
  case .actionWithMetadata(let id, let metadata):
    return .actionWithMetadata(id: id, metadata: metadata)
  case .haptic(let type): return .haptic(type: type)
  case .playSound(let id, let data): return .playSound(id: id, data: data)
  }
}

func nativeEventSummary(_ event: RemoteComposeNativePlayerEvent) -> String {
  switch event {
  case .action(let id): "Action \(id)"
  case .actionWithMetadata(let id, let metadata): "Action \(id): \(metadata)"
  case .namedAction(let name, let value): "Named \(name): \(value.summary)"
  case .haptic(let type): "Haptic \(type)"
  case .playSound(let id, _): "Sound \(id)"
  case .debug(let message, let value, let flags): "Debug \(message): \(value) [\(flags)]"
  }
}

private extension NativeSwiftActionValue {
  var summary: String {
    switch self {
    case .none: "none"
    case .float(let value): String(value)
    case .integer(let value): String(value)
    case .text(let value): value
    }
  }
}

private extension RemoteComposeNativePlayerActionValue {
  var summary: String {
    switch self {
    case .none: "none"
    case .float(let value): String(value)
    case .integer(let value): String(value)
    case .text(let value): value
    case .floatList(let value): value.description
    }
  }
}

private func nativePlayerActionValue(_ value: NativeSwiftActionValue) -> RemoteComposeNativePlayerActionValue {
  switch value {
  case .none: .none
  case .float(let value): .float(value)
  case .integer(let value): .integer(value)
  case .text(let value): .text(value)
  }
}

extension NativeSwiftWallClock {
  /// The instant a capture renders against, so a corpus run is reproducible.
  ///
  /// A document that reads a calendar or time-of-day variable would otherwise render differently
  /// depending on when the lane ran, and two frames of one gold could straddle a second boundary.
  /// 2026-01-01T00:00:00Z, chosen because it is a round instant rather than because anything
  /// depends on the date.
  public static let capture = NativeSwiftWallClock(epochMillis: 1_767_225_600_000)
}

enum NativeMacFrameDriverMode: Equatable {
  case idle
  case displayLink
  case wake(after: TimeInterval)

  static func resolve(
    needsContinuousFrames: Bool,
    requestsNextFrame: Bool,
    wakeAfter: TimeInterval?,
    isActive: Bool,
    isVisible: Bool,
    reduceMotion: Bool
  ) -> NativeMacFrameDriverMode {
    guard isActive, isVisible else { return .idle }
    if requestsNextFrame || (needsContinuousFrames && !reduceMotion) { return .displayLink }
    if let wakeAfter { return wakeAfter <= 0 ? .displayLink : .wake(after: wakeAfter) }
    return .idle
  }
}

/// One input step the conformance lane drove before a capture.
///
/// The corpus's timeline is a sequence of gestures and clock moves, and a check bound to a step
/// asserts the document *after* everything up to it. The player opens a document fresh per frame, so
/// the lane sends the whole sequence with each frame and the player replays it.
struct NativeMacInputStep: Decodable {
  enum Kind: String, Decodable {
    case click, longPress, doubleClick
    case touchDown = "touch_down"
    case touchDrag = "touch_drag"
    case touchUp = "touch_up"
  }

  let kind: Kind
  let point: CGPoint
  let velocity: CGVector
  /// The clock the step happens at, in seconds.
  let at: TimeInterval
  /// The clock after the step's requested delay, when its repaint is observed.
  let captureAt: TimeInterval
  /// The viewport in force when this input was dispatched.
  let viewport: CGSize?

  private enum CodingKeys: String, CodingKey {
    case kind, x, y, dx, dy, at, width, height
    case captureAt = "capture_at"
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    kind = try values.decode(Kind.self, forKey: .kind)
    point = CGPoint(
      x: try values.decodeIfPresent(Double.self, forKey: .x) ?? 0,
      y: try values.decodeIfPresent(Double.self, forKey: .y) ?? 0)
    velocity = CGVector(
      dx: try values.decodeIfPresent(Double.self, forKey: .dx) ?? 0,
      dy: try values.decodeIfPresent(Double.self, forKey: .dy) ?? 0)
    at = try values.decodeIfPresent(TimeInterval.self, forKey: .at) ?? 0
    captureAt = try values.decodeIfPresent(TimeInterval.self, forKey: .captureAt) ?? at
    if let width = try values.decodeIfPresent(CGFloat.self, forKey: .width),
      let height = try values.decodeIfPresent(CGFloat.self, forKey: .height)
    {
      viewport = CGSize(width: width, height: height)
    } else {
      viewport = nil
    }
  }
}

/// The scroll a touch sequence picked up. Its starting offset and point stay fixed for the whole
/// sequence, so two move samples at -40 and -80 produce offsets 40 and 80 rather than 40 and 120.
private struct NativeMacScrollDrag {
  let componentID: Int
  let positionID: Int
  let direction: NativeSwiftScrollDirection
  let startPoint: CGPoint
  let startOffset: Float
  var currentOffset: Float
  let maximum: Float
}

private struct NativeMacScrollFling {
  let positionID: Int
  let startOffset: Float
  let velocity: Float
  let maximum: Float
  let startedAt: TimeInterval
}

private struct NativeMacStateTransition {
  let stateLayoutID: Int
  let duration: TimeInterval
  let timingFunction: CAMediaTimingFunction
  let startedAt: TimeInterval

  /// The AndroidX `GeneralEasing` values native Core Animation timing functions support.
  static func timingFunction(for easingType: Int?) -> CAMediaTimingFunction {
    switch easingType {
    case Int(NativeSwiftFloatEasingType.cubicStandard.rawValue):
      return CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
    case Int(NativeSwiftFloatEasingType.cubicAccelerate.rawValue):
      return CAMediaTimingFunction(controlPoints: 0.4, 0.05, 0.8, 0.7)
    case Int(NativeSwiftFloatEasingType.cubicDecelerate.rawValue):
      return CAMediaTimingFunction(controlPoints: 0, 0, 0.2, 0.95)
    case Int(NativeSwiftFloatEasingType.cubicLinear.rawValue):
      return CAMediaTimingFunction(name: .linear)
    case Int(NativeSwiftFloatEasingType.cubicAnticipate.rawValue):
      return CAMediaTimingFunction(controlPoints: 0.36, 0, 0.66, -0.56)
    case Int(NativeSwiftFloatEasingType.cubicOvershoot.rawValue):
      return CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1)
    default: return CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
    }
  }
}

private struct NativeMacScrollTarget {
  let componentID: Int
  let positionID: Int
  let direction: NativeSwiftScrollDirection
  let offset: Float
  let maximum: Float
}

private enum NativeMacScrollMotion {
  case idle
  case dragging(NativeMacScrollDrag)
  case flinging(NativeMacScrollFling)
}

/// Stateful replay of one frame's input history.
///
/// Keeping the drag and fling here makes illegal combinations unrepresentable to the renderer: the
/// window controller asks this value to consume an input; it does not coordinate two optional
/// `inout` parameters and a string switch itself.
///
/// Main-actor isolated because it hit-tests the document view, as the window controller that drives
/// it is.
@MainActor
private struct NativeMacInputReplay {
  private var scroll: NativeMacScrollMotion = .idle

  /// `onEvent` receives the host events the gesture raises (a click's host action, for one), as the
  /// live view's own gesture path hands them to the host.
  mutating func consume(
    _ step: NativeMacInputStep, session: NativeSwiftDocumentSession, view: NativeMacDocumentView,
    wallClock: NativeSwiftWallClock, onEvent: (NativeSwiftEvent) -> Void
  ) throws -> Bool {
    func publishPointer() {
      _ = session.setFloat(Float(step.point.x), forID: NativeSwiftSystemVariables.touchX)
      _ = session.setFloat(Float(step.point.y), forID: NativeSwiftSystemVariables.touchY)
    }
    var handledByScroll = false
    let gesture: NativeSwiftGestureKind
    switch step.kind {
    case .click:
      publishPointer()
      gesture = .tap
    case .longPress:
      publishPointer()
      gesture = .longPress
    case .doubleClick:
      publishPointer()
      gesture = .doubleTap
    case .touchDown:
      publishPointer()
      if let target = view.scrollTarget(at: step.point) {
        handledByScroll = true
        // A settling scroll is caught where the settle has it now, not at the last frame drawn.
        let offset =
          session.catchScroll(componentID: target.componentID, timeSeconds: step.at)
          ?? target.offset
        scroll = .dragging(
          NativeMacScrollDrag(
            componentID: target.componentID, positionID: target.positionID,
            direction: target.direction, startPoint: step.point, startOffset: offset,
            currentOffset: offset, maximum: target.maximum))
      } else {
        scroll = .idle
      }
      gesture = .touchDown
    case .touchDrag:
      publishPointer()
      guard case .dragging(var activeDrag) = scroll else { return false }
      let delta = Float(
        activeDrag.direction == .horizontal
          ? step.point.x - activeDrag.startPoint.x : step.point.y - activeDrag.startPoint.y)
      activeDrag.currentOffset = NativeSwiftScrollGesture.offset(
        afterDragging: activeDrag.startOffset, delta: delta, maximum: activeDrag.maximum)
      scroll = .dragging(activeDrag)
      session.setFloat(activeDrag.currentOffset, forID: activeDrag.positionID)
      return true
    case .touchUp:
      publishPointer()
      if case .dragging(let activeDrag) = scroll {
        handledByScroll = true
        let fingerVelocity = Float(
          activeDrag.direction == .horizontal ? step.velocity.dx : step.velocity.dy)
        let settlesInTheSession = try session.releaseScroll(
          componentID: activeDrag.componentID,
          sample: NativeSwiftPointerSample(
            x: Float(step.point.x), y: Float(step.point.y), velocityX: Float(step.velocity.dx),
            velocityY: Float(step.velocity.dy)),
          // The layout as it stands at the release: a resize during the drag moved the notches.
          measurement: view.scrollMeasurement(ofComponent: activeDrag.componentID),
          timeSeconds: step.at, wallClock: wallClock)
        if !settlesInTheSession, fingerVelocity != 0 {
          scroll = .flinging(
            NativeMacScrollFling(
              positionID: activeDrag.positionID, startOffset: activeDrag.currentOffset,
              // The reference establishes a fling on the first post-release repaint; later
              // `advance_time` steps decay from that observed frame.
              velocity: -fingerVelocity, maximum: activeDrag.maximum, startedAt: step.captureAt))
        } else {
          scroll = .idle
        }
      } else {
        scroll = .idle
      }
      gesture = .touchUp
    }

    guard let componentID = view.gestureTarget(at: step.point, for: gesture) else {
      return handledByScroll
    }
    let events = try session.gesture(
      gesture, componentID: componentID,
      sample: NativeSwiftPointerSample(
        x: Float(step.point.x), y: Float(step.point.y),
        velocityX: Float(step.velocity.dx), velocityY: Float(step.velocity.dy)),
      timeSeconds: step.at)
    events?.forEach(onEvent)
    return events != nil || handledByScroll
  }

  func finish(at time: TimeInterval, session: NativeSwiftDocumentSession) {
    guard case .flinging(let fling) = scroll else { return }
    let elapsed = Float(max(time - fling.startedAt, 0))
    // The reference's decay loses the supplied velocity linearly over one second: a 1200 pt/s
    // release travels 114 points in 100 ms, 306 in 300 ms and 600 in one second.
    let duration = min(elapsed, 1)
    let displacement = fling.velocity * (duration - duration * duration / 2)
    session.setFloat(
      min(max(fling.startOffset + displacement, 0), fling.maximum), forID: fling.positionID)
  }
}

/// A request for the document's own values, for the conformance corpus's value probes.
///
/// The corpus's `float`, `int`, `text` and `color` probes read a document's state rather than its
/// rendering, so the runner asks for the slots it asserts rather than for a whole dump: a gold
/// asserts a handful, and a document can hold hundreds.
struct NativeMacValueRequest: Decodable {
  let floats: [String]
  let integers: [String]
  let texts: [String]
  let colors: [String]
  let matrices: [String]
  let dynamicFloatArrays: [String]
  let dataFloatArrays: [String]

  init(
    floats: [String] = [], integers: [String] = [], texts: [String] = [], colors: [String] = [],
    matrices: [String] = [],
    dynamicFloatArrays: [String] = [], dataFloatArrays: [String] = []
  ) {
    self.floats = floats
    self.integers = integers
    self.texts = texts
    self.colors = colors
    self.matrices = matrices
    self.dynamicFloatArrays = dynamicFloatArrays
    self.dataFloatArrays = dataFloatArrays
  }

  private enum CodingKeys: String, CodingKey {
    case floats, integers, texts, colors, matrices
    case dynamicFloatArrays = "float_arrays_dynamic"
    case dataFloatArrays = "float_arrays_data"
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      floats: try values.decodeIfPresent([String].self, forKey: .floats) ?? [],
      integers: try values.decodeIfPresent([String].self, forKey: .integers) ?? [],
      texts: try values.decodeIfPresent([String].self, forKey: .texts) ?? [],
      colors: try values.decodeIfPresent([String].self, forKey: .colors) ?? [],
      matrices: try values.decodeIfPresent([String].self, forKey: .matrices) ?? [],
      dynamicFloatArrays: try values.decodeIfPresent([String].self, forKey: .dynamicFloatArrays)
        ?? [],
      dataFloatArrays: try values.decodeIfPresent([String].self, forKey: .dataFloatArrays) ?? [])
  }

  var isEmpty: Bool {
    floats.isEmpty && integers.isEmpty && texts.isEmpty && colors.isEmpty
      && matrices.isEmpty && dynamicFloatArrays.isEmpty && dataFloatArrays.isEmpty
  }
}

struct NativeMacRenderedFrame {
  let png: Data
  let tree: [[String: Any]]
  let values: [String: Any]?
  /// Decoded-document observations that do not depend on a transient presentation layer.
  let records: [String: Any]
  /// Whether the final replayed input was delivered to a document component.
  let inputHandled: Bool?
}

/// The window of a drawing into a bitmap, which paints by `draw(_:)` and never shows a layer.
final class NativeMacDrawingWindow: NSWindow {}

@MainActor
public final class NativeAppKitWindowController: NSObject, NSWindowDelegate {
  public static let shared = NativeAppKitWindowController()
  private var windows: [NSWindow] = []

  /// A window for a render that never reaches the screen. A deferred window that is never shown takes
  /// no WindowServer window; others outlive `close()` until the run loop turns, and a worker has none.
  static func offscreenWindow(contentRect: NSRect) -> NSWindow {
    let window = NativeMacDrawingWindow(
      contentRect: contentRect, styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    return window
  }

  /// - Parameter viewport: the size to lay the document out in, when that differs from the size the
  ///   document declares. The conformance corpus needs it: `resize` is its most common step kind,
  ///   more common than `paint`, and a capture that always uses the document's own size answers a
  ///   different question from the one the gold asked.
  public static func renderPNG(
    data: Data,
    timeSeconds: TimeInterval = 0,
    wallClock: NativeSwiftWallClock = .capture,
    downloadedFonts: [String: RemoteComposeDownloadedFont] = [:],
    viewport: CGSize? = nil
  ) throws -> Data {
    try renderPNG(
      data: data, timeSeconds: timeSeconds, wallClock: wallClock, downloadedFonts: downloadedFonts,
      viewport: viewport, executionLimits: .init())
  }

  @_disfavoredOverload
  public static func renderPNG(
    data: Data,
    timeSeconds: TimeInterval = 0,
    wallClock: NativeSwiftWallClock = .capture,
    downloadedFonts: [String: RemoteComposeDownloadedFont] = [:],
    viewport: CGSize? = nil,
    executionLimits: RemoteComposeNativeExecutionLimits = .init()
  ) throws -> Data {
    try renderFrame(
      data: data, timeSeconds: timeSeconds, wallClock: wallClock,
      downloadedFonts: downloadedFonts, viewport: viewport, executionLimits: executionLimits
    ).png
  }

  /// Renders one frame into an exact pixel box, for hosts that rasterize on someone else's terms —
  /// `rc-swift-render`, which the preview server drives with the same request every other `.rc`
  /// lane gets.
  ///
  /// The document lays out in `pixelWidth / density` by `pixelHeight / density` points, because
  /// AppKit points are this player's dp, and is then drawn into a `pixelWidth` × `pixelHeight`
  /// bitmap. The bitmap's size is stated rather than inherited from a screen, so the output does
  /// not depend on the backing scale of whichever display the process happens to see — a headless
  /// runner and a Retina laptop produce the same pixels.
  ///
  /// - Parameter namedValues: host-set values, applied before the first snapshot. A name the
  ///   document does not declare, or declares with another type, is ignored: a seed the document
  ///   cannot take degrades to the authored default rather than to no picture.
  public static func renderPNG(
    data: Data,
    pixelWidth: Int,
    pixelHeight: Int,
    density: CGFloat,
    theme: Int = NativeSwiftTheme.unspecified,
    fontScale: Float = 1,
    namedValues: [String: RemoteComposeNativeNamedValue] = [:],
    timeSeconds: TimeInterval = 0,
    wallClock: NativeSwiftWallClock = .capture,
    downloadedFonts: [String: RemoteComposeDownloadedFont] = [:]
  ) throws -> Data {
    try renderPNG(
      data: data, pixelWidth: pixelWidth, pixelHeight: pixelHeight, density: density, theme: theme,
      fontScale: fontScale, namedValues: namedValues, timeSeconds: timeSeconds, wallClock: wallClock,
      downloadedFonts: downloadedFonts, executionLimits: .init())
  }

  @_disfavoredOverload
  public static func renderPNG(
    data: Data,
    pixelWidth: Int,
    pixelHeight: Int,
    density: CGFloat,
    theme: Int = NativeSwiftTheme.unspecified,
    fontScale: Float = 1,
    namedValues: [String: RemoteComposeNativeNamedValue] = [:],
    timeSeconds: TimeInterval = 0,
    wallClock: NativeSwiftWallClock = .capture,
    downloadedFonts: [String: RemoteComposeDownloadedFont] = [:],
    defaultMeasureVersion: Int = NativeSwiftMeasureVersion.compositional,
    executionLimits: RemoteComposeNativeExecutionLimits = .init()
  ) throws -> Data {
    guard pixelWidth > 0, pixelHeight > 0 else {
      throw NativeSwiftCoreError.malformed(
        offset: 0, reason: "Capture size must be positive (got \(pixelWidth)x\(pixelHeight))")
    }
    let scale = density.isFinite && density > 0 ? density : 1
    try NativeMacPolicy.validateDocument(data, executionLimits: executionLimits)
    let session = try NativeSwiftDocumentSession.open(data: data)
    session.setDefaultMeasureVersion(defaultMeasureVersion)
    session.setRequestedTheme(theme)
    // Density stays at the player's own 1.0 (points are dp); only the text multiplier moves.
    session.setHostDensity(1, fontScale: fontScale)
    // A Dictionary's order changes per process; when two names reach one variable (`count` and
    // `USER:count`), name order keeps the winner fixed. O(n log n) in host values, per capture.
    for (name, namedValue) in namedValues.sorted(by: { $0.key < $1.key }) {  // lint-ok: cost
      _ = session.setNamedValue(namedValue.coreValue, for: name)
    }
    let snapshot = try session.snapshot(timeSeconds: timeSeconds, wallClock: wallClock)
    let report = try NativeMacPolicy.evaluate(
      snapshot, compatibility: .compatible, executionLimits: executionLimits)
    let fonts = try NativeMacFontRegistry.register(
      snapshot: snapshot, downloadedFonts: downloadedFonts)
    let player = try NativeMacDocumentView(
      snapshot: snapshot, resolvedAt: timeSeconds, wallClock: wallClock, session: session,
      compatibility: .compatible, executionLimits: executionLimits, report: report,
      fonts: fonts,
      onEvent: { _ in }, onDiagnostics: { _ in }, onError: { _ in })
    let points = NSSize(
      width: CGFloat(pixelWidth) / scale, height: CGFloat(pixelHeight) / scale)
    let frame = NSRect(origin: .zero, size: points)
    let window = offscreenWindow(contentRect: frame)
    defer {
      window.contentView = nil
      window.close()
    }
    window.contentView = player
    player.frame = frame
    player.layoutSubtreeIfNeeded()
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixelWidth, pixelsHigh: pixelHeight,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "Could not allocate AppKit capture")
    }
    // The rep's point size against its pixel size is what scales the drawing.
    bitmap.size = points
    player.cacheDisplay(in: player.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "Could not encode AppKit capture")
    }
    return png
  }

  /// Builds an embeddable AppKit view from the same validation and snapshot path as a window.
  public static func makeView(
    data: Data,
    compatibility: NativeMacCompatibility = .compatible,
    soundPlayer: any RemoteComposeNativeSoundPlaying = RemoteComposeNativeAVSoundPlayer(),
    hapticHandler: ((Int) -> Void)? = nil,
    inputs: NativeSwiftInputConfiguration? = nil,
    onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void = { _ in },
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void = { _ in },
    onError: @escaping (String) -> Void = { _ in }
  ) throws -> NSView {
    try makeView(
      data: data, compatibility: compatibility, executionLimits: .init(),
      soundPlayer: soundPlayer, hapticHandler: hapticHandler, inputs: inputs,
      onEvent: onEvent, onDiagnostics: onDiagnostics, onError: onError)
  }

  /// Builds an embeddable AppKit view using the host's execution limits.
  @_disfavoredOverload
  public static func makeView(
    data: Data,
    compatibility: NativeMacCompatibility = .compatible,
    executionLimits: RemoteComposeNativeExecutionLimits = .init(),
    defaultMeasureVersion: Int = NativeSwiftMeasureVersion.compositional,
    soundPlayer: any RemoteComposeNativeSoundPlaying = RemoteComposeNativeAVSoundPlayer(),
    hapticHandler: ((Int) -> Void)? = nil,
    inputs: NativeSwiftInputConfiguration? = nil,
    onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void = { _ in },
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void = { _ in },
    onError: @escaping (String) -> Void = { _ in }
  ) throws -> NSView {
    try makeView(
      data: data, resolvedImages: [:], compatibility: compatibility,
      executionLimits: executionLimits, defaultMeasureVersion: defaultMeasureVersion,
      soundPlayer: soundPlayer, hapticHandler: hapticHandler, inputs: inputs, onEvent: onEvent,
      onDiagnostics: onDiagnostics, onError: onError)
  }

  /// The tree of a view `makeView` made, so that a test reads the player it has changed.
  static func layoutTree(of view: NSView) -> [[String: Any]] {
    (view as? NativeMacDocumentView)?.layoutTree() ?? []
  }

  /// The same view with the bytes of the document's referenced images, by bitmap id, which this
  /// synchronous call cannot load.
  static func makeView(
    data: Data,
    resolvedImages: [Int: Data],
    compatibility: NativeMacCompatibility = .compatible,
    executionLimits: RemoteComposeNativeExecutionLimits = .init(),
    defaultMeasureVersion: Int = NativeSwiftMeasureVersion.compositional,
    soundPlayer: any RemoteComposeNativeSoundPlaying = RemoteComposeNativeAVSoundPlayer(),
    hapticHandler: ((Int) -> Void)? = nil,
    inputs: NativeSwiftInputConfiguration? = nil,
    onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void = { _ in },
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void = { _ in },
    onError: @escaping (String) -> Void = { _ in }
  ) throws -> NSView {
    try NativeMacPolicy.validateDocument(data, executionLimits: executionLimits)
    let session = try NativeSwiftDocumentSession.open(data: data)
    session.setDefaultMeasureVersion(defaultMeasureVersion)
    let wallClock = nativeSystemWallClock()
    let snapshot = try session.snapshot(timeSeconds: 0, wallClock: wallClock)
    let report = try NativeMacPolicy.evaluate(
      snapshot, compatibility: compatibility, executionLimits: executionLimits)
    let fonts = try NativeMacFontRegistry.register(snapshot: snapshot, downloadedFonts: [:])
    return try NativeMacDocumentView(
      snapshot: snapshot, resolvedAt: 0, wallClock: wallClock, session: session,
      compatibility: compatibility, executionLimits: executionLimits, report: report,
      fonts: fonts, resolvedImages: resolvedImages, inputs: inputs, soundPlayer: soundPlayer,
      hapticHandler: hapticHandler,
      onEvent: { event in
        onEvent(nativePlayerEvent(event))
      }, onDiagnostics: onDiagnostics, onError: onError)
  }

  /// One captured frame and the tree it was laid out as.
  ///
  /// The tree is what the conformance corpus's `tree` probe reads: the laid-out geometry of every
  /// component, in the vocabulary the golds use. It comes from the same view the pixels do, so the
  /// two channels cannot disagree about what was rendered.
  static func renderFrame(
    data: Data,
    timeSeconds: TimeInterval = 0,
    wallClock: NativeSwiftWallClock = .capture,
    theme: Int = NativeSwiftTheme.unspecified,
    downloadedFonts: [String: RemoteComposeDownloadedFont] = [:],
    viewport: CGSize? = nil,
    executionLimits: RemoteComposeNativeExecutionLimits,
    values: NativeMacValueRequest = NativeMacValueRequest(),
    steps: [NativeMacInputStep] = [],
    conformanceFontName: String? = nil,
    particleSession: NativeSwiftDocumentSession? = nil,
    firstPaintTime: TimeInterval? = nil,
    density: CGFloat = 1,
    paints: Int = 1
  ) throws -> NativeMacRenderedFrame {
    try NativeMacPolicy.validateDocument(data, executionLimits: executionLimits)
    // A conformance capture has to answer the probes of documents with no RootLayout, data-only or
    // with top-level layouts, so the batch tolerates them; the window path below does not.
    let session = try NativeSwiftDocumentSession.open(
      data: data, toleratingRootlessData: true)
    session.setRequestedTheme(theme)
    // A capture at an Android density: the document's `ID_DENSITY` reads it, and a
    // `DENSITY_BEHAVIOR_DP` document's dp-typed geometry is laid out with it (`layoutDensity`).
    let layoutDensity = density.isFinite && density > 0 ? density : 1
    session.setHostDensity(Float(layoutDensity))
    // Each frame opens a fresh session, which would take this frame as the first paint and hold a
    // marquee still; the batch names the instant its warm-up paints ran at instead.
    if let firstPaintTime { session.setFirstPaintTime(firstPaintTime) }
    // A gesture needs a laid-out view to hit-test against, and the document as it stood when the
    // first gesture arrived — not as it stands at the capture. The frame's own instant is the start
    // only when nothing was driven.
    let start = steps.first?.at ?? timeSeconds
    let snapshot = try session.snapshot(timeSeconds: start, wallClock: wallClock)
    let report = try NativeMacPolicy.evaluate(
      snapshot, compatibility: .compatible, executionLimits: executionLimits)
    let fonts = try NativeMacFontRegistry.register(
      snapshot: snapshot, downloadedFonts: downloadedFonts)
    var hostActionSummaries: [String] = []
    let player = try NativeMacDocumentView(
      snapshot: snapshot, resolvedAt: start, wallClock: wallClock, session: session,
      compatibility: .compatible, executionLimits: executionLimits, report: report,
      fonts: fonts,
      conformanceFontName: conformanceFontName,
      onEvent: { hostActionSummaries.append(nativeEventSummary($0)) }, onDiagnostics: { _ in }, onError: { _ in })
    player.layoutDensity = layoutDensity
    let captureSize = viewport ?? CGSize(width: snapshot.width, height: snapshot.height)
    let initialSize = steps.first?.viewport ?? captureSize
    let frame = NSRect(origin: .zero, size: initialSize)
    let window = offscreenWindow(contentRect: frame)
    window.contentView = player
    player.frame = frame
    player.layoutSubtreeIfNeeded()
    var replay = NativeMacInputReplay()
    var inputHandled: Bool?
    for step in steps {
      if let viewport = step.viewport, player.frame.size != viewport {
        window.setContentSize(viewport)
        player.frame = NSRect(origin: .zero, size: viewport)
        player.layoutSubtreeIfNeeded()
      }
      // A replayed gesture's events reach the host-action record the live view's would.
      inputHandled = try replay.consume(
        step, session: session, view: player, wallClock: wallClock,
        onEvent: { hostActionSummaries.append(nativeEventSummary($0)) })
      // A later input must hit-test the state left by the one before it. This matters when a click
      // switches a StateLayout before the next gesture, and also keeps the scroll tree current while
      // a multi-sample drag is replayed.
      try player.refresh(timeSeconds: step.captureAt, wallClock: wallClock)
      player.layoutSubtreeIfNeeded()
    }
    replay.finish(at: timeSeconds, session: session)
    if player.frame.size != captureSize {
      window.setContentSize(captureSize)
      player.frame = NSRect(origin: .zero, size: captureSize)
    }
    if !steps.isEmpty {
      // Re-resolve after the gestures and lay out again: a gesture changes the document's state, and
      // the frame a check is bound to has to show the result rather than the state it started in.
      try player.refresh(timeSeconds: timeSeconds, wallClock: wallClock)
      player.layoutSubtreeIfNeeded()
    }
    // The reference harness paints a `paint` step's frames at one instant, and AndroidX's
    // `RunActionOperation` runs its actions on each of those paints. The view has painted the
    // instant once by here: at the first snapshot when nothing was driven, else at the refresh
    // after the gestures. Each further paint runs them again.
    if paints > 1 {
      for _ in 1..<paints { try session.repaint(timeSeconds: timeSeconds) }
      try player.refresh(timeSeconds: timeSeconds, wallClock: wallClock)
      player.layoutSubtreeIfNeeded()
    }
    guard let bitmap = player.bitmapImageRepForCachingDisplay(in: player.bounds) else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "Could not allocate AppKit capture")
    }
    player.cacheDisplay(in: player.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "Could not encode AppKit capture")
    }
    // Before the records' snapshot below, which may resolve the instant again.
    let reported =
      values.isEmpty
      ? nil : try reportedValues(session: session, timeSeconds: timeSeconds, request: values)
    var records = operationRecords(
      try session.snapshot(timeSeconds: timeSeconds, wallClock: wallClock),
      operationCount: session.linkedOperationCount, operationNames: try operationNames(in: data))
    // The particle probe observes one system's particle rows. A document with no system reports an
    // empty matrix; multiple systems are deliberately not flattened, as that would lose the wire
    // declaration boundary needed by a future targeted probe.
    records["particles"] = try (particleSession ?? session).particleSnapshots(timeSeconds: timeSeconds)
      .first?.particles
      .map { $0.map(Double.init) } ?? []
    records["draw_log_commands"] = try drawLog(in: data)
    records["host_actions"] = hostActionSummaries.compactMap { summary -> [String: Any]? in
      guard summary.hasPrefix("Named "), let separator = summary.range(of: ": ") else { return nil }
      return [
        "name": String(summary.dropFirst("Named ".count).prefix(upTo: separator.lowerBound)),
        "value": String(summary[separator.upperBound...]),
      ]
    }
    return NativeMacRenderedFrame(
      png: png, tree: player.layoutTree(),
      values: reported,
      records: records,
      inputHandled: inputHandled)
  }

  /// The conformance draw log is the decoded canvas stream in wire order. Its checks are ordered
  /// subsequences, so reporting supported canvas commands here is faithful without pretending to
  /// record host-only work that an AppKit view might perform while painting.
  private static func drawLog(in data: Data) throws -> [String] {
    let names: [Int: String] = [
      NativeSwiftWireOpcode.drawText: "DrawText",
      NativeSwiftWireOpcode.drawTextAnchored: "DrawTextAnchored",
      NativeSwiftWireOpcode.drawTextOnPath: "DrawTextOnPath",
      NativeSwiftWireOpcode.drawTextOnCircle: "DrawTextOnCircleStub",
      NativeSwiftWireOpcode.conditionalOperations: "ConditionalOperations",
      NativeSwiftWireOpcode.clipPath: "clipPath",
      NativeSwiftWireOpcode.clipRect: "clipRect",
      NativeSwiftWireOpcode.paintValues: "paint",
      NativeSwiftWireOpcode.drawRect: "drawRect",
      NativeSwiftWireOpcode.drawBitmap: "drawBitmap",
      NativeSwiftWireOpcode.drawCircle: "drawCircle",
      NativeSwiftWireOpcode.drawLine: "drawLine",
      NativeSwiftWireOpcode.drawRoundRect: "drawRoundRect",
      NativeSwiftWireOpcode.drawSector: "drawSector",
      NativeSwiftWireOpcode.drawOval: "drawOval",
      NativeSwiftWireOpcode.drawPath: "drawPath",
      NativeSwiftWireOpcode.drawTweenPath: "drawTweenPath",
      NativeSwiftWireOpcode.matrixScale: "scale",
      NativeSwiftWireOpcode.matrixTranslate: "translate",
      NativeSwiftWireOpcode.matrixSkew: "skew",
      NativeSwiftWireOpcode.matrixRotate: "rotate",
      NativeSwiftWireOpcode.matrixSave: "save",
      NativeSwiftWireOpcode.matrixRestore: "restore",
      NativeSwiftWireOpcode.drawBitmapScaled: "drawBitmapScaled",
      NativeSwiftWireOpcode.drawArc: "drawArc",
      NativeSwiftWireOpcode.matrixFromPath: "matrixFromPath",
    ]
    return try NativeSwiftDocumentSession.operationSpans(
      in: data, toleratingRootlessData: true
    ).compactMap { names[$0.opcode] }
  }

  /// The operation census the corpus's `ops` probes read: every operation on the wire, by name,
  /// once each — as the reference counts `document.operations`, so a branch that does not run
  /// still counts and a macro called twice does not count its body twice.
  ///
  /// The header is an operation on the wire like any other, and every document that decodes has
  /// one, so it leads the list; the decoder consumes it before the operation loop starts.
  private static func operationNames(in data: Data) throws -> [String] {
    let census = try NativeSwiftDocumentSession.open(
      data: data, toleratingRootlessData: true
    ).operationCensus
    return ([NativeSwiftWireOpcode.header] + census).flatMap { censusNames[$0] ?? [] }
  }

  /// `ops:counts` over the whole vocabulary. An operation the document does not contain is counted
  /// as zero rather than left out: the corpus asserts absences as `0`, and a missing key reads as
  /// an unobservable count rather than an observed one.
  private static func operationCounts(_ names: [String]) -> [String: Int] {
    var counts = Dictionary(
      censusNames.values.flatMap { $0 }.map { ($0, 0) }, uniquingKeysWith: { first, _ in first })
    for name in names { counts[name, default: 0] += 1 }
    return counts
  }

  /// The names an operation answers to in the census, for every opcode in the AndroidX manifest.
  ///
  /// The corpus never says which vocabulary `ops:*` uses, and its golds mix three (see
  /// `docs/design/RC_CONFORMANCE_PUSHBACK.md` §2). Each operation reports AndroidX's concrete class
  /// name and the name derived from its constant, as the CMP lane does: `CoreSemantics` and
  /// `AccessibilitySemantics`, `DrawText` and `DrawTextRun`. Names only the TypeScript player uses
  /// (`TouchDownModifier`, `CanvasOperationsOp`, `…Stub`) are neither, and are left to fail.
  /// Generated from `rc-player/protocol/src/main/rc-operations.manifest`.
  private static let censusNames: [Int: [String]] = [
    NativeSwiftWireOpcode.header: ["Header"],
    NativeSwiftWireOpcode.componentStart: ["ComponentStart"],
    NativeSwiftWireOpcode.loadBitmap: ["LoadBitmap"],
    NativeSwiftWireOpcode.animationSpec: ["AnimationSpec"],
    NativeSwiftWireOpcode.modifierWidth: ["WidthModifierOperation", "ModifierWidth"],
    NativeSwiftWireOpcode.clipPath: ["ClipPath"],
    NativeSwiftWireOpcode.clipRect: ["ClipRect"],
    NativeSwiftWireOpcode.paintValues: ["PaintData", "PaintValues"],
    NativeSwiftWireOpcode.drawRect: ["DrawRect"],
    NativeSwiftWireOpcode.drawText: ["DrawText", "DrawTextRun"],
    NativeSwiftWireOpcode.drawBitmap: ["DrawBitmap"],
    NativeSwiftWireOpcode.dataShader: ["ShaderData", "DataShader"],
    NativeSwiftWireOpcode.drawCircle: ["DrawCircle"],
    NativeSwiftWireOpcode.drawLine: ["DrawLine"],
    NativeSwiftWireOpcode.drawBitmapFontTextRun: ["DrawBitmapFontText", "DrawBitmapFontTextRun"],
    NativeSwiftWireOpcode.drawBitmapFontTextRunOnPath: ["DrawBitmapFontTextOnPath", "DrawBitmapFontTextRunOnPath"],
    NativeSwiftWireOpcode.drawRoundRect: ["DrawRoundRect"],
    NativeSwiftWireOpcode.drawSector: ["DrawSector"],
    NativeSwiftWireOpcode.drawTextOnPath: ["DrawTextOnPath"],
    NativeSwiftWireOpcode.modifierRoundedClipRect: ["RoundedClipRectModifierOperation", "ModifierRoundedClipRect"],
    NativeSwiftWireOpcode.modifierBackground: ["BackgroundModifierOperation", "ModifierBackground"],
    NativeSwiftWireOpcode.drawOval: ["DrawOval"],
    NativeSwiftWireOpcode.drawTextOnCircle: ["DrawTextOnCircle"],
    NativeSwiftWireOpcode.modifierPadding: ["PaddingModifierOperation", "ModifierPadding"],
    NativeSwiftWireOpcode.modifierClick: ["ClickModifierOperation", "ModifierClick"],
    NativeSwiftWireOpcode.theme: ["Theme"],
    NativeSwiftWireOpcode.clickArea: ["ClickArea"],
    NativeSwiftWireOpcode.rootContentBehavior: ["RootContentBehavior"],
    NativeSwiftWireOpcode.drawBitmapInt: ["DrawBitmapInt"],
    NativeSwiftWireOpcode.modifierHeight: ["HeightModifierOperation", "ModifierHeight"],
    NativeSwiftWireOpcode.dataFloat: ["FloatConstant", "DataFloat"],
    NativeSwiftWireOpcode.animatedFloat: ["FloatExpression", "AnimatedFloat"],
    NativeSwiftWireOpcode.modifierMultiClick: ["MultiClickModifier", "ModifierMultiClick"],
    NativeSwiftWireOpcode.layoutCustom: ["Custom", "LayoutCustom"],
    NativeSwiftWireOpcode.modifierPropertyBundle: [
      "PropertyBundleModifierOperation", "ModifierPropertyBundle",
    ],
    NativeSwiftWireOpcode.propertyBundleLookup: [
      "PropertyBundleLookupOperation", "PropertyBundleLookup",
    ],
    NativeSwiftWireOpcode.dataBitmap: ["BitmapData", "DataBitmap"],
    NativeSwiftWireOpcode.dataText: ["TextData", "DataText"],
    NativeSwiftWireOpcode.rootContentDescription: ["RootContentDescription"],
    NativeSwiftWireOpcode.modifierBorder: ["BorderModifierOperation", "ModifierBorder"],
    NativeSwiftWireOpcode.modifierClipRect: ["ClipRectModifierOperation", "ModifierClipRect"],
    NativeSwiftWireOpcode.eventAction: ["EventActionOperation", "EventAction"],
    NativeSwiftWireOpcode.dataPath: ["PathData", "DataPath"],
    NativeSwiftWireOpcode.drawPath: ["DrawPath"],
    NativeSwiftWireOpcode.drawTweenPath: ["DrawTweenPath"],
    NativeSwiftWireOpcode.matrixScale: ["MatrixScale"],
    NativeSwiftWireOpcode.matrixTranslate: ["MatrixTranslate"],
    NativeSwiftWireOpcode.matrixSkew: ["MatrixSkew"],
    NativeSwiftWireOpcode.matrixRotate: ["MatrixRotate"],
    NativeSwiftWireOpcode.matrixSave: ["MatrixSave"],
    NativeSwiftWireOpcode.matrixRestore: ["MatrixRestore"],
    NativeSwiftWireOpcode.matrixSet: ["MatrixSet"],
    NativeSwiftWireOpcode.drawTextAnchored: ["DrawTextAnchored", "DrawTextAnchor"],
    NativeSwiftWireOpcode.colorExpressions: ["ColorExpression", "ColorExpressions"],
    NativeSwiftWireOpcode.textFromFloat: ["TextFromFloat"],
    NativeSwiftWireOpcode.textMerge: ["TextMerge"],
    NativeSwiftWireOpcode.namedVariable: ["NamedVariable"],
    NativeSwiftWireOpcode.colorConstant: ["ColorConstant"],
    NativeSwiftWireOpcode.drawContent: ["DrawContent"],
    NativeSwiftWireOpcode.dataInt: ["IntegerConstant", "DataInt"],
    NativeSwiftWireOpcode.playSound: ["PlaySound"],
    NativeSwiftWireOpcode.referencedOperations: ["ReferencedOperations"],
    NativeSwiftWireOpcode.dataBoolean: ["BooleanConstant", "DataBoolean"],
    NativeSwiftWireOpcode.integerExpression: ["IntegerExpression"],
    NativeSwiftWireOpcode.idMap: ["DataMapIds", "IdMap"],
    NativeSwiftWireOpcode.idList: ["DataListIds", "IdList"],
    NativeSwiftWireOpcode.floatList: ["DataListFloat", "FloatList"],
    NativeSwiftWireOpcode.dataLong: ["LongConstant", "DataLong"],
    NativeSwiftWireOpcode.drawBitmapScaled: ["DrawBitmapScaled"],
    NativeSwiftWireOpcode.componentValue: ["ComponentValue"],
    NativeSwiftWireOpcode.textLookup: ["TextLookup"],
    NativeSwiftWireOpcode.drawArc: ["DrawArc"],
    NativeSwiftWireOpcode.textLookupInt: ["TextLookupInt"],
    NativeSwiftWireOpcode.dataMapLookup: ["DataMapLookup"],
    NativeSwiftWireOpcode.textMeasure: ["TextMeasure"],
    NativeSwiftWireOpcode.textLength: ["TextLength"],
    NativeSwiftWireOpcode.touchExpression: ["TouchExpression"],
    NativeSwiftWireOpcode.pathTween: ["PathTween"],
    NativeSwiftWireOpcode.pathCreate: ["PathCreate"],
    NativeSwiftWireOpcode.pathAdd: ["PathAppend", "PathAdd"],
    NativeSwiftWireOpcode.particleDefine: ["ParticlesCreate", "ParticleDefine"],
    NativeSwiftWireOpcode.particleProcess: ["ParticleProcess"],
    NativeSwiftWireOpcode.particleLoop: ["ParticlesLoop", "ParticleLoop"],
    NativeSwiftWireOpcode.impulseStart: ["ImpulseOperation", "ImpulseStart"],
    NativeSwiftWireOpcode.impulseProcess: ["ImpulseProcess"],
    NativeSwiftWireOpcode.functionCall: ["FloatFunctionCall", "FunctionCall"],
    NativeSwiftWireOpcode.dataBitmapFont: ["BitmapFontData", "DataBitmapFont"],
    NativeSwiftWireOpcode.functionDefine: ["FloatFunctionDefine", "FunctionDefine"],
    NativeSwiftWireOpcode.dataSound: ["SoundData", "DataSound"],
    NativeSwiftWireOpcode.attributeText: ["TextAttribute", "AttributeText"],
    NativeSwiftWireOpcode.attributeImage: ["ImageAttribute", "AttributeImage"],
    NativeSwiftWireOpcode.attributeTime: ["TimeAttribute", "AttributeTime"],
    NativeSwiftWireOpcode.canvasOperations: ["CanvasOperations"],
    NativeSwiftWireOpcode.modifierDrawContent: ["DrawContentOperation", "ModifierDrawContent"],
    NativeSwiftWireOpcode.pathCombine: ["PathCombine"],
    NativeSwiftWireOpcode.layoutFitBox: ["FitBoxLayout", "LayoutFitBox"],
    NativeSwiftWireOpcode.hapticFeedback: ["HapticFeedback"],
    NativeSwiftWireOpcode.conditionalOperations: ["ConditionalOperations"],
    NativeSwiftWireOpcode.debugMessage: ["DebugMessage"],
    NativeSwiftWireOpcode.attributeColor: ["ColorAttribute", "AttributeColor"],
    NativeSwiftWireOpcode.matrixFromPath: ["MatrixFromPath"],
    NativeSwiftWireOpcode.textSubtext: ["TextSubtext"],
    NativeSwiftWireOpcode.bitmapTextMeasure: ["BitmapTextMeasure"],
    NativeSwiftWireOpcode.drawBitmapTextAnchored: ["DrawBitmapTextAnchored"],
    NativeSwiftWireOpcode.rem: ["Rem"],
    NativeSwiftWireOpcode.matrixConstant: ["MatrixConstant"],
    NativeSwiftWireOpcode.matrixExpression: ["MatrixExpression"],
    NativeSwiftWireOpcode.matrixVectorMath: ["MatrixVectorMath"],
    NativeSwiftWireOpcode.dataFont: ["FontData", "DataFont"],
    NativeSwiftWireOpcode.drawToBitmap: ["DrawToBitmap"],
    NativeSwiftWireOpcode.wakeIn: ["WakeIn"],
    NativeSwiftWireOpcode.idLookup: ["IdLookup"],
    NativeSwiftWireOpcode.pathExpression: ["PathExpression"],
    NativeSwiftWireOpcode.particleCompare: ["ParticlesCompare", "ParticleCompare"],
    NativeSwiftWireOpcode.update: ["Update"],
    NativeSwiftWireOpcode.colorTheme: ["ColorTheme"],
    NativeSwiftWireOpcode.dynamicFloatList: ["DataDynamicListFloat", "DynamicFloatList"],
    NativeSwiftWireOpcode.updateDynamicFloatList: ["UpdateDynamicFloatList"],
    NativeSwiftWireOpcode.textTransform: ["TextTransform"],
    NativeSwiftWireOpcode.layoutRoot: [NativeSwiftComponentKind.root, "LayoutRoot"],
    NativeSwiftWireOpcode.layoutContent: ["LayoutComponentContent", "LayoutContent"],
    NativeSwiftWireOpcode.layoutBox: [NativeSwiftComponentKind.box, "LayoutBox"],
    NativeSwiftWireOpcode.layoutRow: [NativeSwiftComponentKind.row, "LayoutRow"],
    NativeSwiftWireOpcode.layoutColumn: [NativeSwiftComponentKind.column, "LayoutColumn"],
    NativeSwiftWireOpcode.layoutCanvas: ["CanvasLayout", "LayoutCanvas"],
    NativeSwiftWireOpcode.soundExpression: ["SoundExpression"],
    NativeSwiftWireOpcode.layoutCanvasContent: ["CanvasContent", "LayoutCanvasContent"],
    NativeSwiftWireOpcode.layoutText: ["TextLayout", "LayoutText"],
    NativeSwiftWireOpcode.hostAction: ["HostActionOperation", "HostAction"],
    NativeSwiftWireOpcode.hostNamedAction: ["HostNamedActionOperation", "HostNamedAction"],
    NativeSwiftWireOpcode.modifierVisibility: ["ComponentVisibilityOperation", "ModifierVisibility"],
    NativeSwiftWireOpcode.valueIntegerChangeAction: ["ValueIntegerChangeActionOperation", "ValueIntegerChangeAction"],
    NativeSwiftWireOpcode.valueStringChangeAction: ["ValueStringChangeActionOperation", "ValueStringChangeAction"],
    NativeSwiftWireOpcode.containerEnd: ["ContainerEnd"],
    NativeSwiftWireOpcode.loopStart: ["LoopOperation", "LoopStart"],
    NativeSwiftWireOpcode.hostMetadataAction: ["HostActionMetadataOperation", "HostMetadataAction"],
    NativeSwiftWireOpcode.layoutState: ["StateLayout", "LayoutState"],
    NativeSwiftWireOpcode.valueIntegerExpressionChangeAction: ["ValueIntegerExpressionChangeActionOperation", "ValueIntegerExpressionChangeAction"],
    NativeSwiftWireOpcode.modifierTouchDown: ["TouchDownModifierOperation", "ModifierTouchDown"],
    NativeSwiftWireOpcode.modifierTouchUp: ["TouchUpModifierOperation", "ModifierTouchUp"],
    NativeSwiftWireOpcode.modifierOffset: ["OffsetModifierOperation", "ModifierOffset"],
    NativeSwiftWireOpcode.valueFloatChangeAction: ["ValueFloatChangeActionOperation", "ValueFloatChangeAction"],
    NativeSwiftWireOpcode.modifierZindex: ["ZIndexModifierOperation", "ModifierZindex"],
    NativeSwiftWireOpcode.modifierGraphicsLayer: ["GraphicsLayerModifierOperation", "ModifierGraphicsLayer"],
    NativeSwiftWireOpcode.modifierTouchCancel: ["TouchCancelModifierOperation", "ModifierTouchCancel"],
    NativeSwiftWireOpcode.modifierScroll: ["ScrollModifierOperation", "ModifierScroll"],
    NativeSwiftWireOpcode.valueFloatExpressionChangeAction: ["ValueFloatExpressionChangeActionOperation", "ValueFloatExpressionChangeAction"],
    NativeSwiftWireOpcode.modifierMarquee: ["MarqueeModifierOperation", "ModifierMarquee"],
    NativeSwiftWireOpcode.modifierRipple: ["RippleModifierOperation", "ModifierRipple"],
    NativeSwiftWireOpcode.layoutCollapsibleRow: ["CollapsibleRowLayout", "LayoutCollapsibleRow"],
    NativeSwiftWireOpcode.modifierWidthIn: ["WidthInModifierOperation", "ModifierWidthIn"],
    NativeSwiftWireOpcode.modifierHeightIn: ["HeightInModifierOperation", "ModifierHeightIn"],
    NativeSwiftWireOpcode.layoutCollapsibleColumn: ["CollapsibleColumnLayout", "LayoutCollapsibleColumn"],
    NativeSwiftWireOpcode.layoutImage: ["ImageLayout", "LayoutImage"],
    NativeSwiftWireOpcode.modifierCollapsiblePriority: ["CollapsiblePriorityModifierOperation", "ModifierCollapsiblePriority"],
    NativeSwiftWireOpcode.runAction: ["RunActionOperation", "RunAction"],
    NativeSwiftWireOpcode.modifierAlignBy: ["AlignByModifierOperation", "ModifierAlignBy"],
    NativeSwiftWireOpcode.layoutCompute: ["LayoutComputeOperation", "LayoutCompute"],
    NativeSwiftWireOpcode.coreText: ["CoreText"],
    NativeSwiftWireOpcode.layoutTextInput: [NativeSwiftComponentKind.textInput, "LayoutTextInput"],
    NativeSwiftWireOpcode.layoutFlow: ["FlowLayout", "LayoutFlow"],
    NativeSwiftWireOpcode.skip: ["Skip"],
    NativeSwiftWireOpcode.textStyle: ["TextStyle"],
    NativeSwiftWireOpcode.modifierDimensionConstraints: ["DimensionConstraintsModifierOperation", "ModifierDimensionConstraints"],
    NativeSwiftWireOpcode.macroForEach: ["PatternForEach", "MacroForEach"],
    NativeSwiftWireOpcode.includeReferencedOperations: ["IncludeReferencedOperations"],
    NativeSwiftWireOpcode.macroDefine: ["PatternDefine", "MacroDefine"],
    NativeSwiftWireOpcode.macroCall: ["PatternInflation", "MacroCall"],
    NativeSwiftWireOpcode.macroArgument: ["PatternArgument", "MacroArgument"],
    NativeSwiftWireOpcode.macroBlock: ["PatternBlock", "MacroBlock"],
    NativeSwiftWireOpcode.accessibilitySemantics: ["CoreSemantics", "AccessibilitySemantics"],
    NativeSwiftWireOpcode.extensionRangeReserved4: ["ExtensionRangeReserved4"],
    NativeSwiftWireOpcode.extensionRangeReserved3: ["ExtensionRangeReserved3"],
    NativeSwiftWireOpcode.extensionRangeReserved2: ["ExtensionRangeReserved2"],
    NativeSwiftWireOpcode.extensionRangeReserved1: ["ExtensionRangeReserved1"],
    NativeSwiftWireOpcode.extendedOpcode: ["ExtendedOpcode"],
  ]

  /// Exposes decoded operation fields exactly as the corpus's `records` probes define them. These
  /// are document facts, not reconstructed AppKit animation state.
  private static func operationRecords(
    _ snapshot: NativeSwiftDocumentSnapshot, operationCount: Int, operationNames: [String]
  ) -> [String: Any] {
    func specRecord(_ id: Int, _ spec: NativeSwiftAnimationSpec) -> [String: Any] {
      [
        "animationId": id, "animationEnabled": id != 0,
        "enterAnimation": spec.enterAnimation, "exitAnimation": spec.exitAnimation,
        "motionDuration": spec.motionDuration, "motionEasingType": spec.motionEasingType,
        "visibilityDuration": spec.visibilityDuration,
        "visibilityEasingType": spec.visibilityEasingType,
      ]
    }
    let defaultSpec = NativeSwiftAnimationSpec(
      motionDuration: 300, motionEasingType: Int(NativeSwiftFloatEasingType.cubicStandard.rawValue),
      visibilityDuration: 300,
      visibilityEasingType: Int(NativeSwiftFloatEasingType.cubicStandard.rawValue),
      enterAnimation: NativeSwiftLayoutAnimation.fadeIn,
      exitAnimation: NativeSwiftLayoutAnimation.fadeOut)
    var components: [NativeSwiftNodeSnapshot] = []
    func collect(_ node: NativeSwiftNodeSnapshot) {
      if node.componentKind != "", node.kind != .root { components.append(node) }
      node.children.forEach(collect)
    }
    collect(snapshot.root)
    let componentIDs = components.map(\.componentID)
    // Bindings list only the leaf components, as the reference harness does: the corpus names the
    // boxes in a column and not the column that holds them.
    var leaves: [NativeSwiftNodeSnapshot] = []
    @discardableResult func collectLeaves(_ node: NativeSwiftNodeSnapshot) -> Bool {
      var below = false
      for child in node.children where collectLeaves(child) { below = true }
      let isComponent = node.componentKind != "" && node.kind != .root
      if isComponent, !below { leaves.append(node) }
      return isComponent || below
    }
    collectLeaves(snapshot.root)
    let bindings: [[String: Any]] = leaves.enumerated().map { index, node in
      let id = node.animationSpecID ?? -1
      let usesDefaultSpec = node.animationSpec == nil
      let spec = node.animationSpec ?? defaultSpec
      var record = specRecord(id, spec)
      record["componentAnimationId"] = id
      record["componentIndex"] = index
      record["componentType"] = node.componentKind
      record["usesDefaultSpec"] = usesDefaultSpec
      return record
    }
    let semantics: [[String: Any]] = snapshot.accessibilityRecords.map { accessibility in
      return [
        "contentDescriptionId": accessibility.contentDescriptionID,
        "role": accessibility.role, "textId": accessibility.textID,
        "stateDescriptionId": accessibility.stateDescriptionID, "mode": accessibility.mode,
        "enabled": accessibility.isEnabled, "clickable": accessibility.isClickable,
      ]
    }
    let conditionalTypes: [Int: String] = [
      NativeSwiftConditionalType.equal: "eq",
      NativeSwiftConditionalType.notEqual: "neq",
      NativeSwiftConditionalType.lessThan: "lt",
      NativeSwiftConditionalType.lessThanOrEqual: "lte",
      NativeSwiftConditionalType.greaterThan: "gt",
      NativeSwiftConditionalType.greaterThanOrEqual: "gte",
      NativeSwiftConditionalType.changed: "changed",
    ]
    let branches: [[String: Any]] = snapshot.conditionalTraces.map { trace in
      [
        "a": trace.left, "b": trace.right, "executed": trace.executed,
        "executedChildOps": trace.executedChildOps, "path": trace.path,
        "type": conditionalTypes[trace.type] ?? "unknown",
      ]
    }
    var anchoredRuns: [[String: Any]] = []
    func collectTextRuns(_ node: NativeSwiftNodeSnapshot) {
      for command in node.commands where command.kind == NativeSwiftDrawKind.text {
        let width = Float(command.text?.count ?? 0) * command.textSize * 0.5
        // A NaN panY leaves the baseline where the document put it, as the reference does.
        let panY = command.values[safe: 3] ?? -1
        anchoredRuns.append([
          "x": (command.values[safe: 0] ?? 0)
            - width * ((command.values[safe: 2] ?? -1) + 1) / 2,
          "y": (command.values[safe: 1] ?? 0)
            + (panY.isNaN ? 0 : command.textSize * (panY + 1) / 2),
        ])
      }
      node.children.forEach(collectTextRuns)
    }
    collectTextRuns(snapshot.root)
    var glyphRuns: [[String: Any]] = []
    var totalGlyphs = 0
    func collectGlyphRuns(_ node: NativeSwiftNodeSnapshot) {
      for command in node.commands
      where command.kind == NativeSwiftDrawKind.textOnPath
        || command.kind == NativeSwiftDrawKind.textOnCircle
      {
        let count = command.text?.count ?? 0
        totalGlyphs += count
        guard command.kind == NativeSwiftDrawKind.textOnPath, command.path.count >= 2 else {
          continue
        }
        let start = command.path[0].values
        let end = command.path[1].values
        guard start.count >= 2, end.count >= 2 else { continue }
        let dx = end[0] - start[0]
        let dy = end[1] - start[1]
        let length = hypotf(dx, dy)
        guard length > 0 else { continue }
        let h = command.values[safe: 0] ?? 0
        let v = command.values[safe: 1] ?? 0
        let unitX = dx / length
        let unitY = dy / length
        let firstX = start[0] + unitX * h - unitY * v
        let firstY = start[1] + unitY * h + unitX * v
        let horizontal = abs(dx) >= abs(dy)
        // No `label`: the corpus writes it as prose for the reader, and compares it only when a
        // player reports one.
        var run: [String: Any] = [
          "text": command.text ?? "", "glyphCount": count,
          "allRotationsDeg": horizontal ? 0 : 90,
        ]
        if horizontal {
          run["firstDeviceX"] = firstX
          run["allDeviceY"] = firstY
          run["deviceXOrder"] = "increasing"
        } else {
          run["allDeviceX"] = firstX
          run["firstDeviceY"] = firstY
          run["deviceYOrder"] = "increasing"
        }
        glyphRuns.append(run)
      }
      node.children.forEach(collectGlyphRuns)
    }
    collectGlyphRuns(snapshot.root)
    // Keyed by the core's `ParsedDrawCommand` kind, named as the reference names the opcode that
    // produced it (`RcOperationInventory` stable names, which the CMP lane records). Kinds 0-8 are
    // save/restore, translate, scale, rotate, skew, clipRect, clipPath and the path matrix: matrix
    // and clip state, not draws, so they are not recorded. Kind 17 is left out because the core
    // emits it for both DrawTextRun and DrawTextAnchor and the snapshot cannot tell the two apart.
    let drawNames: [Int: String] = [
      NativeSwiftDrawKind.rect: "DrawRect",
      NativeSwiftDrawKind.oval: "DrawOval",
      NativeSwiftDrawKind.circle: "DrawCircle",
      NativeSwiftDrawKind.line: "DrawLine",
      NativeSwiftDrawKind.roundRect: "DrawRoundRect",
      NativeSwiftDrawKind.arc: "DrawArc",
      NativeSwiftDrawKind.sector: "DrawSector",
      NativeSwiftDrawKind.path: "DrawPath",
      NativeSwiftDrawKind.bitmap: "DrawBitmap",
      NativeSwiftDrawKind.textOnPath: "DrawTextOnPath",
      NativeSwiftDrawKind.textOnCircle: "DrawTextOnCircle",
      NativeSwiftDrawKind.drawToBitmap: "DrawToBitmap",
      NativeSwiftDrawKind.tweenPath: "DrawTweenPath",
    ]
    var drawComponents: [String] = []
    func collectDrawComponents(_ node: NativeSwiftNodeSnapshot) {
      drawComponents.append(contentsOf: node.commands.compactMap { drawNames[$0.kind] })
      node.children.forEach(collectDrawComponents)
    }
    collectDrawComponents(snapshot.root)
    return [
      "ops_count": operationCount,
      "ops_present": Array(Set(operationNames)).sorted(),
      "ops_counts": operationCounts(operationNames),
      "component_count": components.count,
      "distinct_ids": Set(componentIDs).count == componentIDs.count,
      "animation_specs": snapshot.animationSpecOrder.compactMap { id in
        snapshot.animationSpecs[id].map { specRecord(id, $0) }
      },
      "component_bindings": bindings,
      "components": drawComponents,
      "semantics": semantics,
      "paths": Dictionary(
        uniqueKeysWithValues: snapshot.pathIDs.sorted().map { (String($0), ["present": true]) }),
      "tweens": Dictionary(
        uniqueKeysWithValues: snapshot.pathTweenIDs.sorted().map {
          (String($0), ["present": true])
        }),
      "uniforms": Dictionary(uniqueKeysWithValues: snapshot.shaderUniformNames.map { id, names in
        (String(id), Dictionary(uniqueKeysWithValues: names.map { ($0, true) }))
      }),
      "branches": branches,
      "impulses": snapshot.impulses.map {
        ["duration": Double($0.duration), "startAt": Double($0.startAt)]
      },
      "anchor_runs": anchoredRuns,
      "glyph_runs": glyphRuns,
      "total_glyphs": totalGlyphs,
    ]
  }

  /// The values a probe asked for, as the frame's own resolution left them: resolving again would
  /// move a value that reads its own previous one past the frame the PNG shows.
  ///
  /// A named target addresses a variable the document declared; a numeric one addresses a slot
  /// directly. A slot the document left empty reports null rather than being omitted — that is an
  /// observation, and the runner distinguishes it from a probe this player cannot answer.
  private static func reportedValues(
    session: NativeSwiftDocumentSession, timeSeconds: TimeInterval, request: NativeMacValueRequest
  ) throws -> [String: Any] {
    let resolved = session.currentValues()
    func report(_ targets: [String], _ read: (Int) throws -> Any?) throws -> [String: Any] {
      var result: [String: Any] = [:]
      for target in targets {
        // A name the document never declared is left out, and that absence is what tells the runner
        // the probe is unobservable; a slot that exists and holds nothing reports null instead,
        // which is an observation.
        guard let slot = Int(target) ?? session.namedVariableID(target) else { continue }
        result[target] = try read(slot) ?? NSNull()
      }
      return result
    }
    // A *numeric* slot the document never wrote reads 0, which is what the reference's own state
    // arrays do — `expr_color_blending` and `expr_integer_bitwise_ops` assert exactly that for the
    // ids their (value-only, nothing-to-draw) documents never reach. Text is the exception: it has
    // no such zero, and a slot the document never wrote stays unobservable rather than reporting an
    // empty string the corpus never asserted.
    return [
      "floats": try report(request.floats) { id in
        resolved.floats[id].map { Double($0) } ?? 0
      },
      "integers": try report(request.integers) { resolved.integers[$0] ?? 0 },
      "texts": try report(request.texts) { resolved.texts[$0] },
      "colors": try report(request.colors) { id in
        resolved.colors[id].map { NSNumber(value: $0) } ?? NSNumber(value: UInt32(0))
      },
      "matrices": try report(request.matrices) { id in
        try session.probeMatrix(id: id, timeSeconds: timeSeconds)?.map(Double.init)
      },
      "float_arrays_dynamic": try report(request.dynamicFloatArrays) { id in
        try session.probeFloatList(id: id, dynamic: true, timeSeconds: timeSeconds)?
          .map(Double.init)
      },
      "float_arrays_data": try report(request.dataFloatArrays) { id in
        try session.probeFloatList(id: id, dynamic: false, timeSeconds: timeSeconds)?
          .map(Double.init)
      },
    ]
  }

  /// Machine-readable AppKit performance evidence for one document.
  ///
  /// The iOS lane measures the UIKit tree and `scripts/measure-native-swift-core.sh` measures the
  /// shared core; this covers what only AppKit can answer — building and drawing the native macOS
  /// view tree, and whether repeatedly replacing the document releases what it retained.
  static func measureEvidence(
    data: Data, fixture: String, iterations: Int = 5, frames: Int = 60,
    executionLimits: RemoteComposeNativeExecutionLimits
  ) throws -> NativeAppKitEvidenceReport {
    var decodeSamples: [Double] = []
    var buildSamples: [Double] = []
    var captureSamples: [Double] = []
    var viewCount = 0
    var labelCount = 0
    var controlCount = 0
    let residentBefore = nativeAppKitResidentBytes()

    for _ in 0..<iterations {
      var started = ProcessInfo.processInfo.systemUptime
      try NativeMacPolicy.validateDocument(data, executionLimits: executionLimits)
      let session = try NativeSwiftDocumentSession.open(data: data)
      let snapshot = try session.snapshot(timeSeconds: 0, wallClock: .capture)
      decodeSamples.append(nativeAppKitMilliseconds(since: started))

      started = ProcessInfo.processInfo.systemUptime
      let report = try NativeMacPolicy.evaluate(
        snapshot, compatibility: .compatible, executionLimits: executionLimits)
      let fonts = try NativeMacFontRegistry.register(snapshot: snapshot, downloadedFonts: [:])
      let player = try NativeMacDocumentView(
        snapshot: snapshot, resolvedAt: 0, wallClock: .capture, session: session,
        compatibility: .compatible, executionLimits: executionLimits, report: report,
        fonts: fonts, onEvent: { _ in }, onDiagnostics: { _ in }, onError: { _ in })
      let bounds = NSRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height)
      let window = offscreenWindow(contentRect: bounds)
      window.contentView = player
      player.frame = bounds
      player.layoutSubtreeIfNeeded()
      buildSamples.append(nativeAppKitMilliseconds(since: started))

      started = ProcessInfo.processInfo.systemUptime
      guard let bitmap = player.bitmapImageRepForCachingDisplay(in: player.bounds) else {
        throw NativeSwiftCoreError.malformed(offset: 0, reason: "Could not allocate AppKit capture")
      }
      player.cacheDisplay(in: player.bounds, to: bitmap)
      captureSamples.append(nativeAppKitMilliseconds(since: started))

      var views = 0
      var labels = 0
      var controls = 0
      nativeAppKitCount(player, views: &views, labels: &labels, controls: &controls)
      // Activatable semantic nodes are accessibility elements rather than NSControls now; count
      // them as the controls they replace.
      controls += (player.accessibilityChildren() ?? []).filter {
        ($0 as? NativeMacSemanticElement)?.activates == true
      }.count
      viewCount = max(viewCount, views)
      labelCount = max(labelCount, labels)
      controlCount = max(controlCount, controls)
      window.contentView = nil
    }

    // Steady state: the frame a display link drives, end to end, on one retained view — resolve,
    // reconcile the native tree, lay out, draw.
    let session = try NativeSwiftDocumentSession.open(data: data)
    let snapshot = try session.snapshot(timeSeconds: 0, wallClock: .capture)
    let steadyPlayer = try NativeMacDocumentView(
      snapshot: snapshot, resolvedAt: 0, wallClock: .capture, session: session,
      compatibility: .compatible, executionLimits: executionLimits,
      report: try NativeMacPolicy.evaluate(
        snapshot, compatibility: .compatible, executionLimits: executionLimits),
      fonts: try NativeMacFontRegistry.register(snapshot: snapshot, downloadedFonts: [:]),
      onEvent: { _ in }, onDiagnostics: { _ in }, onError: { _ in })
    let steadyBounds = NSRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height)
    let steadyWindow = offscreenWindow(contentRect: steadyBounds)
    steadyWindow.contentView = steadyPlayer
    steadyPlayer.frame = steadyBounds
    steadyPlayer.layoutSubtreeIfNeeded()
    guard let steadyBitmap = steadyPlayer.bitmapImageRepForCachingDisplay(in: steadyPlayer.bounds)
    else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "Could not allocate AppKit capture")
    }
    var steadySamples: [Double] = []
    for frame in 0..<frames {
      let started = ProcessInfo.processInfo.systemUptime
      try steadyPlayer.renderEvidenceFrame(
        at: TimeInterval(frame) / 60, into: steadyBitmap)
      steadySamples.append(nativeAppKitMilliseconds(since: started))
    }
    steadyWindow.contentView = nil

    // Feed arrival: building, laying out, and capturing a batch of cards sharing one template.
    let feedCardCount = 12
    var feedSamples: [Double] = []
    for _ in 0..<min(iterations, 3) {
      let started = ProcessInfo.processInfo.systemUptime
      let cardHeight = max(CGFloat(snapshot.height), 1)
      let cardWidth = max(CGFloat(snapshot.width), 1)
      let feedBounds = NSRect(x: 0, y: 0, width: cardWidth, height: cardHeight * CGFloat(feedCardCount))
      let container = NSView(frame: feedBounds)
      let feedWindow = offscreenWindow(
        contentRect: NSRect(x: 0, y: 0, width: cardWidth, height: cardHeight))
      feedWindow.contentView = container
      for index in 0..<feedCardCount {
        let cardSession = try NativeSwiftDocumentSession.open(data: data)
        let cardSnapshot = try cardSession.snapshot(timeSeconds: 0, wallClock: .capture)
        let cardReport = try NativeMacPolicy.evaluate(
          cardSnapshot, compatibility: .compatible, executionLimits: executionLimits)
        let cardFonts = try NativeMacFontRegistry.register(
          snapshot: cardSnapshot, downloadedFonts: [:])
        let cardView = try NativeMacDocumentView(
          snapshot: cardSnapshot, resolvedAt: 0, wallClock: .capture, session: cardSession,
          compatibility: .compatible, executionLimits: executionLimits,
          report: cardReport, fonts: cardFonts,
          onEvent: { _ in }, onDiagnostics: { _ in }, onError: { _ in })
        cardView.frame = NSRect(
          x: 0, y: CGFloat(index) * cardHeight, width: cardWidth, height: cardHeight)
        container.addSubview(cardView)
      }
      container.layoutSubtreeIfNeeded()
      feedSamples.append(nativeAppKitMilliseconds(since: started))
      feedWindow.contentView = nil
    }
    let residentAfter = nativeAppKitResidentBytes()

    return NativeAppKitEvidenceReport(
      fixture: fixture,
      iterations: iterations,
      frames: frames,
      minimumLabelCount: nativeAppKitContainsText(snapshot.root) ? 1 : 0,
      metrics: NativeAppKitEvidenceReport.Metrics(
        medianDecodeMilliseconds: nativeAppKitMedian(decodeSamples),
        medianBuildMilliseconds: nativeAppKitMedian(buildSamples),
        medianCaptureMilliseconds: nativeAppKitMedian(captureSamples),
        medianSteadyFrameMilliseconds: nativeAppKitMedian(steadySamples),
        medianFeedArrivalMilliseconds: nativeAppKitMedian(feedSamples),
        feedCardCount: feedCardCount,
        viewCount: viewCount,
        labelCount: labelCount,
        controlCount: controlCount,
        residentByteGrowth: Int64(residentAfter) - Int64(residentBefore)))
  }

  static func downloadableFontFamilies(
    data: Data, executionLimits: RemoteComposeNativeExecutionLimits
  ) throws -> [String] {
    try NativeMacPolicy.validateDocument(data, executionLimits: executionLimits)
    let session = try NativeSwiftDocumentSession.open(data: data)
    return NativeMacFontRegistry.requests(
      in: try session.snapshot(timeSeconds: 0, wallClock: nativeSystemWallClock()).root
    ).map(\.family)
  }

  public func open(
    data: Data,
    title: String,
    compatibility: NativeMacCompatibility,
    downloadableFontResolver: (any RemoteComposeDownloadableFontResolving)? = nil,
    resourceResolver: (any RemoteComposeNativeResourceResolving)? = RemoteComposeNativeURLSessionResourceResolver.shared,
    onFontFallback: @escaping (String) -> Void = { _ in },
    onEvent: @escaping (String) -> Void,
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void,
    onError: @escaping (String) -> Void
  ) async throws {
    try await open(
      data: data, title: title, compatibility: compatibility, executionLimits: .init(),
      downloadableFontResolver: downloadableFontResolver, resourceResolver: resourceResolver,
      onFontFallback: onFontFallback, onEvent: onEvent, onDiagnostics: onDiagnostics, onError: onError)
  }

  @_disfavoredOverload
  public func open(
    data: Data,
    title: String,
    compatibility: NativeMacCompatibility,
    executionLimits: RemoteComposeNativeExecutionLimits = .init(),
    defaultMeasureVersion: Int = NativeSwiftMeasureVersion.compositional,
    downloadableFontResolver: (any RemoteComposeDownloadableFontResolving)? = nil,
    resourceResolver: (any RemoteComposeNativeResourceResolving)? = RemoteComposeNativeURLSessionResourceResolver.shared,
    onFontFallback: @escaping (String) -> Void = { _ in },
    onEvent: @escaping (String) -> Void,
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void,
    onError: @escaping (String) -> Void
  ) async throws {
    try await openNative(
      data: data, title: title, compatibility: compatibility,
      executionLimits: executionLimits,
      defaultMeasureVersion: defaultMeasureVersion,
      downloadableFontResolver: downloadableFontResolver,
      resourceResolver: resourceResolver,
      onFontFallback: onFontFallback,
      onEvent: { onEvent(nativeEventSummary($0)) },
      onDiagnostics: onDiagnostics, onError: onError)
  }

  /// Opens a native AppKit player and forwards the wire-level host event without reducing it to
  /// a diagnostic string. SwiftUI clients use this path so named-action values remain typed.
  public func openNative(
    data: Data,
    title: String,
    compatibility: NativeMacCompatibility,
    width: CGFloat? = nil,
    height: CGFloat? = nil,
    opaque: Bool = true,
    downloadableFontResolver: (any RemoteComposeDownloadableFontResolving)? = nil,
    resourceResolver: (any RemoteComposeNativeResourceResolving)? = RemoteComposeNativeURLSessionResourceResolver.shared,
    soundPlayer: any RemoteComposeNativeSoundPlaying = RemoteComposeNativeAVSoundPlayer(),
    hapticHandler: ((Int) -> Void)? = nil,
    inputs: NativeSwiftInputConfiguration? = nil,
    onFontFallback: @escaping (String) -> Void = { _ in },
    onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void,
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void,
    onError: @escaping (String) -> Void
  ) async throws {
    try await openNative(
      data: data, title: title, compatibility: compatibility, executionLimits: .init(),
      width: width, height: height, opaque: opaque, downloadableFontResolver: downloadableFontResolver,
      resourceResolver: resourceResolver, soundPlayer: soundPlayer, hapticHandler: hapticHandler,
      inputs: inputs, onFontFallback: onFontFallback, onEvent: onEvent, onDiagnostics: onDiagnostics,
      onError: onError)
  }

  @_disfavoredOverload
  public func openNative(
    data: Data,
    title: String,
    compatibility: NativeMacCompatibility,
    executionLimits: RemoteComposeNativeExecutionLimits = .init(),
    defaultMeasureVersion: Int = NativeSwiftMeasureVersion.compositional,
    width: CGFloat? = nil,
    height: CGFloat? = nil,
    opaque: Bool = true,
    downloadableFontResolver: (any RemoteComposeDownloadableFontResolving)? = nil,
    resourceResolver: (any RemoteComposeNativeResourceResolving)? = RemoteComposeNativeURLSessionResourceResolver.shared,
    soundPlayer: any RemoteComposeNativeSoundPlaying = RemoteComposeNativeAVSoundPlayer(),
    hapticHandler: ((Int) -> Void)? = nil,
    inputs: NativeSwiftInputConfiguration? = nil,
    onFontFallback: @escaping (String) -> Void = { _ in },
    onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void,
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void,
    onError: @escaping (String) -> Void
  ) async throws {
    try NativeMacPolicy.validateDocument(data, executionLimits: executionLimits)
    let session = try NativeSwiftDocumentSession.open(data: data)
    session.setDefaultMeasureVersion(defaultMeasureVersion)
    let wallClock = nativeSystemWallClock()
    let snapshot = try session.snapshot(timeSeconds: 0, wallClock: wallClock)
    let report = try NativeMacPolicy.evaluate(
      snapshot, compatibility: compatibility, executionLimits: executionLimits)
    let fonts: NativeMacFontRegistry
    do {
      fonts = try await NativeMacFontRegistry.resolve(
        snapshot: snapshot, resolver: downloadableFontResolver)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      onFontFallback("Google Fonts unavailable; using the system font: \(error.localizedDescription)")
      fonts = NativeMacFontRegistry()
    }
    var resolvedImages: [Int: Data] = [:]
    var resourceBytes = 0
    // A blank bitmap (`ENCODING_EMPTY`) has nothing to resolve: the canvas creates it when a
    // `DrawToBitmap` first draws into it.
    for image in snapshot.images where image.encoding != NativeSwiftBitmapEncoding.empty {
      try Task.checkCancellation()
      let bytes: Data
      if image.encoding == NativeSwiftBitmapEncoding.inline {
        bytes = image.data
      } else {
        guard let resourceResolver else {
          throw RemoteComposeNativeResourceError.unresolvedReference(id: image.id)
        }
        bytes = try await resourceResolver.resolve(RemoteComposeNativeResourceRequest(
          id: image.id, reference: try NativeResourcePolicy.reference(from: image.data, id: image.id),
          declaredWidth: image.width, declaredHeight: image.height,
          type: image.type, encoding: image.encoding))
      }
      try NativeResourcePolicy.validate(
        id: image.id, byteCount: bytes.count, width: image.width, height: image.height,
        runningTotal: &resourceBytes, limits: .default)
      resolvedImages[image.id] = bytes
    }
    try Task.checkCancellation()
    let player = try NativeMacDocumentView(
      snapshot: snapshot, resolvedAt: 0, wallClock: wallClock, session: session,
      compatibility: compatibility, executionLimits: executionLimits, report: report,
      fonts: fonts,
      resolvedImages: resolvedImages, inputs: inputs, soundPlayer: soundPlayer,
      hapticHandler: hapticHandler,
      onEvent: { event in
        onEvent(nativePlayerEvent(event))
      }, onDiagnostics: onDiagnostics, onError: onError)
    let scroll = NSScrollView()
    scroll.drawsBackground = opaque
    scroll.backgroundColor = opaque ? .windowBackgroundColor : .clear
    scroll.hasHorizontalScroller = true
    scroll.hasVerticalScroller = true
    player.frame = NSRect(
      x: 0, y: 0, width: CGFloat(snapshot.width), height: CGFloat(snapshot.height))
    scroll.documentView = player

    let size = NSSize(
      width: max(width ?? max(CGFloat(snapshot.width), 640), 1),
      height: max(height ?? max(CGFloat(snapshot.height), 480), 1))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false)
    window.title = "\(title) — Native AppKit POC (\(compatibility.title))"
    window.isOpaque = opaque
    window.backgroundColor = opaque ? .windowBackgroundColor : .clear
    window.contentView = scroll
    window.delegate = self
    window.center()
    window.makeKeyAndOrderFront(nil)
    windows.append(window)
  }

  public func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    windows.removeAll { $0 === window }
  }
}

@MainActor
private final class NativeMacFontRegistry {
  private struct Registration {
    let data: Data
    let font: CGFont
    var owners: Int
  }

  private static var registrations: [String: Registration] = [:]
  private(set) var namesByID: [Int: String] = [:]
  private var ownedNames = Set<String>()

  static func resolve(
    snapshot: NativeSwiftDocumentSnapshot,
    resolver: (any RemoteComposeDownloadableFontResolving)?
  ) async throws -> NativeMacFontRegistry {
    let registry = NativeMacFontRegistry()
    guard let resolver else { return registry }
    for request in requests(in: snapshot.root) {
      let font = try await resolver.resolve(
        RemoteComposeDownloadableFontRequest(family: request.family))
      guard font.family.caseInsensitiveCompare(request.family) == .orderedSame else {
        throw RemoteComposeDownloadableFontError.familyMismatch(
          expected: request.family, actual: font.family)
      }
      try Task.checkCancellation()
      registry.namesByID[request.id] = try registry.register(data: font.data, id: request.id)
    }
    return registry
  }

  static func register(
    snapshot: NativeSwiftDocumentSnapshot,
    downloadedFonts: [String: RemoteComposeDownloadedFont]
  ) throws -> NativeMacFontRegistry {
    let registry = NativeMacFontRegistry()
    for request in requests(in: snapshot.root) {
      guard let font = downloadedFonts[request.family.lowercased()] else { continue }
      guard font.family.caseInsensitiveCompare(request.family) == .orderedSame else {
        throw RemoteComposeDownloadableFontError.familyMismatch(
          expected: request.family, actual: font.family)
      }
      registry.namesByID[request.id] = try registry.register(data: font.data, id: request.id)
    }
    return registry
  }

  static func requests(in root: NativeSwiftNodeSnapshot) -> [(id: Int, family: String)] {
    var byID: [Int: String] = [:]
    var pending = [root]
    while let node = pending.popLast() {
      if let value = node.text?.familyName?.trimmingCharacters(in: .whitespacesAndNewlines),
        value.lowercased().hasPrefix("google:")
      {
        let family = String(value.dropFirst("google:".count)).trimmingCharacters(
          in: .whitespacesAndNewlines)
        if !family.isEmpty { byID[node.text!.familyID] = family }
      }
      pending.append(contentsOf: node.children)
    }
    return byID.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
  }

  private func register(data: Data, id: Int) throws -> String {
    guard
      let provider = CGDataProvider(data: data as CFData),
      let font = CGFont(provider),
      let name = font.postScriptName as String?
    else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "Downloaded font \(id) is invalid")
    }
    if ownedNames.contains(name) {
      guard Self.registrations[name]?.data == data else {
        throw NativeSwiftCoreError.malformed(
          offset: 0, reason: "Downloaded font \(id) conflicts with \(name)")
      }
      return name
    }
    if var existing = Self.registrations[name] {
      guard existing.data == data else {
        throw NativeSwiftCoreError.malformed(
          offset: 0, reason: "Downloaded font \(id) conflicts with \(name)")
      }
      existing.owners += 1
      Self.registrations[name] = existing
      ownedNames.insert(name)
      return name
    }
    var error: Unmanaged<CFError>?
    guard CTFontManagerRegisterGraphicsFont(font, &error) else {
      throw NativeSwiftCoreError.malformed(
        offset: 0, reason: "Downloaded font \(id) could not be registered")
    }
    Self.registrations[name] = Registration(data: data, font: font, owners: 1)
    ownedNames.insert(name)
    return name
  }

  deinit {
    let names = ownedNames
    // Release synchronously when the last owner drops on the main thread, so a replacement
    // registry created right after can register the same PostScript name.
    if Thread.isMainThread {
      MainActor.assumeIsolated { Self.release(names) }
    } else {
      Task { @MainActor in Self.release(names) }
    }
  }

  private static func release(_ names: Set<String>) {
    for name in names {
      guard var registration = registrations[name] else { continue }
      registration.owners -= 1
      if registration.owners == 0 {
        var error: Unmanaged<CFError>?
        CTFontManagerUnregisterGraphicsFont(registration.font, &error)
        registrations.removeValue(forKey: name)
      } else {
        registrations[name] = registration
      }
    }
  }
}

private struct MacInsets: Equatable {
  let top: CGFloat
  let left: CGFloat
  let bottom: CGFloat
  let right: CGFloat
  static let zero = MacInsets(top: 0, left: 0, bottom: 0, right: 0)
}

private final class NativeMacDocumentView: NSView, NativeMacInputOwner {
  private(set) var inputConfiguration: NativeSwiftInputConfiguration
  func returnInput(_ value: String, componentID: Int) -> Bool {
    guard inputConfiguration.editable,
      session.returnCustomText(value, componentID: componentID, propertyID: NativeSwiftInput.valueReturn) else { return false }
    do { try resolveAndInstall(timeSeconds: sampleTime(), wallClock: nativeSystemWallClock()) }
    catch { onError("Native input failed: \(error.localizedDescription)") }
    return true
  }

  private let session: NativeSwiftDocumentSession
  private let compatibility: NativeMacCompatibility
  private let executionLimits: RemoteComposeNativeExecutionLimits
  private let onEvent: (NativeSwiftEvent) -> Void
  private let soundPlayer: any RemoteComposeNativeSoundPlaying
  private let hapticHandler: ((Int) -> Void)?
  private let onDiagnostics: (RemoteComposeNativePlayerDiagnostics) -> Void
  private let onError: (String) -> Void
  private var snapshot: NativeSwiftDocumentSnapshot
  /// How long the document has been on screen, which a marquee's component reads during layout.
  var marqueeElapsedSeconds: TimeInterval { snapshot.marqueeElapsedSeconds }

  /// A marquee started or stopped overflowing. Re-decided after the layout pass that noticed, so the
  /// frame driver is not rebuilt from inside it.
  func marqueeDemandChanged() {
    DispatchQueue.main.async { [weak self] in self?.updateFrameDriver() }
  }
  private var images: [Int: NSImage] = [:]
  private let fonts: NativeMacFontRegistry
  private let conformanceFontName: String?
  private var reportedDiagnostics: RemoteComposeNativePlayerDiagnostics?
  /// The document's `DrawToBitmap` targets, shared by every canvas in the component tree (and a
  /// StateLayout's outgoing branch) so a bitmap id is one target for the whole document, as the
  /// core's resource budget counts it.
  private let offscreenTargets = NativeOffscreenTargets()
  private var component: NativeMacComponentView!
  /// The Android density dp-typed geometry lays out at; 1 (points are dp) unless a host replaying
  /// Android-authored content, such as the conformance capture, says otherwise.
  var layoutDensity: CGFloat = 1 {
    didSet {
      guard layoutDensity != oldValue else { return }
      component?.layoutContext = layoutContext
    }
  }

  /// `NativeDensityPolicy`'s scales (a UIKit-only type) at `layoutDensity`: a `DENSITY_BEHAVIOR_DP`
  /// document's dimensions, padding, spacing and offsets multiply by the density, a `widthIn` bound
  /// does unless the document is PIXELS, and at the default density every document lays out as
  /// before.
  private var layoutContext: NativeLayoutContext {
    let behavior = snapshot.densityBehavior
    return NativeLayoutContext(
      layoutDensityScale: layoutDensity,
      layoutUnitScale: behavior == NativeSwiftDensityBehavior.dp ? layoutDensity : 1,
      dimensionConstraintScale: behavior == NativeSwiftDensityBehavior.pixels ? 1 : layoutDensity,
      honoursMeasureVersion: true)
  }
  /// The outgoing StateLayout branch during a native transition. AppKit owns the interpolation here
  /// — this is intentionally a view transition, not a second implementation of Android's layout
  /// animator.
  private var outgoingStateComponent: NativeMacComponentView?
  private var stateTransition: NativeMacStateTransition?
  private var refinement = NativeSwiftGeometryRefinement()
  private var isRefiningBoundGeometry = false
  /// The instant and wall clock the installed snapshot was resolved at. A refinement re-resolves
  /// the session against real geometry at this same instant, as the UIKit host does: resolving at
  /// the live clock instead would replace a conformance capture's frame, and a `.capture` wall
  /// clock, with whatever the process clock says.
  private var snapshotTimeSeconds: TimeInterval
  private var snapshotWallClock: NativeSwiftWallClock?
  /// The exits a compositional container's layout starts on a child it hides, which the `tree`
  /// probe reports as the reference does; see `NativeSwiftLayoutExitTracker`.
  private var layoutExits = NativeSwiftLayoutExitTracker()

  /// Records how a compositional container's layout left component `componentID` — displayed, or
  /// hidden by the container (`isOverriddenGone`) or by its own visibility — at the instant the
  /// installed snapshot was resolved.
  func recordLayoutVisibility(
    componentID: Int, isDisplayed: Bool, isOverriddenGone: Bool,
    spec: NativeSwiftAnimationSpec?, specID: Int?
  ) {
    layoutExits.observe(
      id: componentID, isDisplayed: isDisplayed, isOverriddenGone: isOverriddenGone, spec: spec,
      specID: specID, timeSeconds: snapshotTimeSeconds)
  }

  /// The active document component tree, for the conformance corpus's `tree` probe.
  ///
  /// One entry per component the corpus names — a structural content wrapper has no class in the
  /// vocabulary and is skipped, though its children are not — with the geometry its parent's layout
  /// assigned it. `depth` counts those named ancestors, so it matches the golds' numbering rather
  /// than this view hierarchy's. An outgoing StateLayout branch is a transient AppKit presentation
  /// view and deliberately stays out of this logical-state observation.
  ///
  /// §2.7: a node's x/y is only what the layout manager assigned. Padding and offset are modifier
  /// translation, applied at paint time, and are *not* in them — a padded child reports x: 0 and
  /// the padding shows up as the parent being larger. This renderer places children inside the
  /// parent's padded content rect and adds the child's own offset when it frames them, so both are
  /// taken back out here; the parent's reported size already carries the padding.
  func layoutTree() -> [[String: Any]] {
    var nodes: [[String: Any]] = []
    func walk(
      _ view: NativeMacComponentView, depth: Int, origin: CGPoint, parentPadding: MacInsets,
      ancestorIsGone: Bool, ancestorIsInvisible: Bool
    ) {
      let kind = view.node.componentKind
      let named = !kind.isEmpty
      var childDepth = depth
      // The effective visibility, not the document's: a container that collapsed this child away
      // — or a state layout that is showing another branch — has hidden it, and the corpus reads
      // that as GONE. Taking the document's own field reported a dropped child as VISIBLE while
      // its pixels were absent, which is exactly the disagreement the tree channel exists to
      // catch. An ancestor's counts too, as `Component.isGone` / `isInvisible` combine
      // `mAncestorVisibility`: a box inside an invisible one is INVISIBLE, inside a gone one GONE.
      // The visibility is the one the reference reports (`mVisibility`), which an exit keeps
      // VISIBLE until it is over, rather than the one this view lays out and draws with.
      // A child its container's layout has just hidden — a FitBox alternative given up — is
      // still playing its exit in the reference, VISIBLE at the frame it was last laid out at,
      // which a hidden view keeps.
      let isPlayingLayoutExit =
        view.isHidden
        && layoutExits.isExiting(id: view.node.componentID, atSeconds: snapshotTimeSeconds)
      let gone =
        ancestorIsGone || (view.isHidden && !isPlayingLayoutExit)
        || (view.node.presentedVisibility == NativeSwiftVisibility.gone
          && !view.ignoresOwnVisibility)
      let invisible =
        !gone
        && (ancestorIsInvisible
          || (view.node.presentedVisibility == NativeSwiftVisibility.invisible
            && !view.ignoresOwnVisibility))
      if named {
        let frame = view.placedFrame
        var entry: [String: Any] = [
          "id": view.node.componentID,
          "kind": kind,
          "x": Double(origin.x),
          "y": Double(origin.y),
          "width": Double(frame.size.width),
          "height": Double(frame.size.height),
          "depth": depth,
          "isGone": gone,
          "visibility": gone ? "GONE" : (invisible ? "INVISIBLE" : "VISIBLE"),
        ]
        // §4.3 reports the paint translation on the scrolled component, while its children keep
        // their layout positions. Zero is omitted rather than serialized as a meaningless field.
        if abs(view.node.scrollOffset) > Float.ulpOfOne {
          if view.node.scrollDirection == .horizontal {
            entry["scroll_x"] = Double(-view.node.scrollOffset)
          } else if view.node.scrollDirection == .vertical {
            entry["scroll_y"] = Double(-view.node.scrollOffset)
          }
        }
        // A marquee is a scroll the clock drives, and the corpus reads its offset the same way.
        if view.node.marquee != nil, abs(view.marqueeOffset) > CGFloat(Float.ulpOfOne) {
          entry["scroll_x"] = Double(view.marqueeOffset)
        }
        nodes.append(entry)
        childDepth = depth + 1
      }
      // A structural wrapper is transparent to layout: it sits at its parent's origin and carries no
      // padding of its own, so the inset its children were placed against is the nearest named
      // ancestor's.
      let padding = named ? view.insets : parentPadding
      // A container marquee slides its children's frames, but the reference translates them at
      // paint time, so their layout positions are reported without the slide; it is the
      // container's `scroll_x`. A structural child's own children sit in its coordinates, which
      // already carry the slide, so only the direct children take it back out.
      let shift = view.node.marquee != nil && view.node.kind != .text ? view.marqueeOffset : 0
      for child in view.componentChildren {
        walk(
          child, depth: childDepth,
          origin: view.publishedOrigin(of: child, behind: padding, slide: shift),
          parentPadding: padding, ancestorIsGone: gone, ancestorIsInvisible: invisible)
      }
    }
    walk(
      component, depth: 0, origin: component.placedFrame.origin, parentPadding: MacInsets.zero,
      ancestorIsGone: false, ancestorIsInvisible: false)
    // §4.3: nodes are sorted by component id ascending, which puts a node after all its descendants.
    return nodes.sorted { ($0["id"] as? Int ?? 0) < ($1["id"] as? Int ?? 0) }
  }
  private var displayLinkDriver: AnyObject?
  private var fallbackFrameTimer: Timer?
  private var delayedWakeTimer: Timer?
  private var remainingWake: TimeInterval?
  private var wakeStartedAt: TimeInterval?
  /// Active animation time, shared with the UIKit host so both clocks accumulate identically.
  private var timeline = NativeAnimationTimeline()

  nonisolated override var isFlipped: Bool { true }

  init(
    snapshot: NativeSwiftDocumentSnapshot,
    resolvedAt timeSeconds: TimeInterval,
    wallClock: NativeSwiftWallClock?,
    session: NativeSwiftDocumentSession,
    compatibility: NativeMacCompatibility,
    executionLimits: RemoteComposeNativeExecutionLimits,
    report: NativeMacPolicyReport,
    fonts: NativeMacFontRegistry,
    conformanceFontName: String? = nil,
    resolvedImages: [Int: Data] = [:],
    inputs: NativeSwiftInputConfiguration? = nil,
    soundPlayer: any RemoteComposeNativeSoundPlaying = RemoteComposeNativeAVSoundPlayer(),
    hapticHandler: ((Int) -> Void)? = nil,
    onEvent: @escaping (NativeSwiftEvent) -> Void,
    onDiagnostics: @escaping (RemoteComposeNativePlayerDiagnostics) -> Void,
    onError: @escaping (String) -> Void
  ) throws {
    self.inputConfiguration = inputs ?? .init()
    self.snapshot = snapshot
    snapshotTimeSeconds = timeSeconds
    snapshotWallClock = wallClock
    self.fonts = fonts
    self.conformanceFontName = conformanceFontName
    self.session = session
    self.compatibility = compatibility
    self.executionLimits = executionLimits
    self.soundPlayer = soundPlayer
    self.hapticHandler = hapticHandler
    self.onEvent = onEvent
    self.onDiagnostics = onDiagnostics
    self.onError = onError
    super.init(
      frame: NSRect(
        x: 0, y: 0, width: CGFloat(snapshot.width),
        height: CGFloat(snapshot.height)))
    // After `super.init`: a throw before it deallocates a view AppKit never initialised, which
    // AppKit answers with an exception rather than an error the host can handle.
    images = try Self.decodedImages(snapshot.images, resolved: resolvedImages)
    timeline.resume(at: Self.now)
    install(snapshot, report: report)
    for event in session.takeFrameEffects() { deliver(event) }
    let click = NSClickGestureRecognizer(target: self, action: #selector(handleClickArea(_:)))
    addGestureRecognizer(click)
    // The document is the one accessibility container, as on UIKit: it lists every element its
    // components publish, and each semantic element names it as its parent.
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityIdentifier("rc-native-document")
    NotificationCenter.default.addObserver(
      self, selector: #selector(applicationDidBecomeActive),
      name: NSApplication.didBecomeActiveNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(applicationDidResignActive),
      name: NSApplication.didResignActiveNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(accessibilityDisplayOptionsDidChange),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }

  private static func decodedImages(
    _ images: [NativeSwiftImageResourceSnapshot], resolved: [Int: Data]
  ) throws -> [Int: NSImage] {
    try Dictionary(
      uniqueKeysWithValues: images.filter {
        $0.encoding != NativeSwiftBitmapEncoding.empty
      }.map { resource in
        let bytes = resolved[resource.id]
          ?? (resource.encoding == NativeSwiftBitmapEncoding.inline ? resource.data : nil)
        guard let bytes, let image = NSImage(data: bytes)
        else {
          throw NativeSwiftCoreError.malformed(
            offset: 0, reason: "Could not decode embedded image \(resource.id)")
        }
        guard let representation = image.representations.first else { return (resource.id, image) }
        let pixels = (width: representation.pixelsWide, height: representation.pixelsHigh)
        if NativeSwiftBitmapEncoding.isLoadedByHost(resource.encoding) {
          // The declared size may be a placeholder, so the image is drawn at its own, and the limits
          // apply to that size.
          var total = 0
          try NativeResourcePolicy.validate(
            id: resource.id, byteCount: bytes.count, width: pixels.width, height: pixels.height,
            runningTotal: &total, limits: .default)
        } else if pixels != (resource.width, resource.height) {
          throw NativeSwiftCoreError.malformed(
            offset: 0, reason: "Embedded image \(resource.id) dimensions do not match its data")
        }
        // The size of the file is in points of its resolution; a document counts pixels.
        image.size = NSSize(width: pixels.width, height: pixels.height)
        return (resource.id, image)
      })
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  deinit {
    // `deinit` is nonisolated, and the frame driver and timers are main-actor state. AppKit
    // releases its views on the main thread, and there they are stopped synchronously, as they
    // always were. A view released anywhere else leaves them to lapse on their own: the display
    // link invalidates itself on its next tick once its owner is gone, and a pending one-shot timer
    // finds a nil `self`. (`MainActor.assumeIsolated` is emitted into the client and back-deploys
    // to macOS 10.15, so this does not raise the floor.)
    if Thread.isMainThread {
      MainActor.assumeIsolated {
        stopDisplayFrames()
        delayedWakeTimer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
      }
    }
    NotificationCenter.default.removeObserver(self)
  }

  /// Re-resolves the document at a later instant and lays it out again.
  ///
  /// The conformance lane drives gestures between the frame it hit-tested against and the frame it
  /// captures, and this is the step between them: the document's own state has changed, so the view
  /// has to be re-resolved from a fresh snapshot and reconciled onto the native tree, not redrawn.
  func refresh(timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock) throws {
    try resolveAndInstall(timeSeconds: timeSeconds, wallClock: wallClock)
    layoutSubtreeIfNeeded()
  }

  @objc private func handleClickArea(_ recognizer: NSClickGestureRecognizer) {
    guard recognizer.state == .ended, !snapshot.clickAreas.isEmpty else { return }
    let point = recognizer.location(in: self)
    let x = Float(point.x)
    let y = Float(point.y)
    guard snapshot.clickAreas.contains(where: { $0.contains(x: x, y: y) }) else { return }
    do {
      guard let events = try session.clickAreas(x: x, y: y, timeSeconds: sampleTime()) else {
        return
      }
      try resolveAndInstall(timeSeconds: sampleTime(), wallClock: nativeSystemWallClock(), events: events)
      for event in events { deliver(event) }
    } catch {
      onError("Native click area failed: \(error.localizedDescription)")
    }
  }

  private func activateClickArea(_ area: NativeSwiftClickAreaSnapshot) {
    let x = (area.left + area.right) / 2
    let y = (area.top + area.bottom) / 2
    do {
      guard let events = try session.clickAreas(x: x, y: y, timeSeconds: sampleTime()) else {
        return
      }
      try resolveAndInstall(timeSeconds: sampleTime(), wallClock: nativeSystemWallClock(), events: events)
      for event in events { deliver(event) }
    } catch {
      onError("Native click area failed: \(error.localizedDescription)")
    }
  }

  private func deliver(_ event: NativeSwiftEvent) {
    switch event {
    case .haptic(let type):
      if let hapticHandler { hapticHandler(type) } else { performNativeDocumentHaptic(type) }
    case .playSound(let id, let data): soundPlayer.playSound(id: id, data: data)
    default: break
    }
    onEvent(event)
  }

  /// Resolves the document at `timeSeconds` with the component sizes the last layout measured, and
  /// installs it. Supplying the measurements up front is what keeps a document with bound geometry
  /// to one resolution per frame: `refineBoundGeometry()` re-resolves only when a layout pass
  /// actually changes a bound component's size, instead of first installing an unmeasured frame
  /// and then correcting it on every tick and every click.
  private func resolveAndInstall(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?, events: [NativeSwiftEvent] = []
  ) throws {
    let next = try session.snapshot(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: refinement.applied)
    let effects = session.takeFrameEffects()
    let report = try validateFrame(next, events: events + effects)
    snapshotTimeSeconds = timeSeconds
    snapshotWallClock = wallClock
    install(next, report: report)
    for event in effects { deliver(event) }
  }

  /// What the last layout measured of the scroll with `componentID`, or nil.
  func scrollMeasurement(ofComponent componentID: Int) -> NativeSwiftScrollMeasurement? {
    component.component(withID: componentID)?.scrollMeasurement
  }

  /// The component a point lands on, for the conformance lane's input steps.
  ///
  /// The topmost component whose handler for this gesture answers at the point, children before
  /// their parent: one that merely contains the point, or answers another gesture there, is not the
  /// one the reference would have delivered to.
  func gestureTarget(at point: CGPoint, for kind: NativeSwiftGestureKind) -> Int? {
    // The root component's superview is this view, so the point is already in its terms.
    component?.pressTarget(at: point, for: kind)
  }

  /// The innermost scrolled component under a document-space point. Scroll handling belongs to the
  /// modifier itself, so this geometric lookup must not require the component to declare a document
  /// gesture action.
  func scrollTarget(at point: CGPoint) -> NativeMacScrollTarget? {
    component.scrollTarget(at: point)
  }

  /// The policy report of a frame the player may install, or the error that refuses it.
  private func validateFrame(
    _ next: NativeSwiftDocumentSnapshot, events: [NativeSwiftEvent]
  ) throws -> NativeMacPolicyReport {
    let report = try NativeMacPolicy.evaluate(
      next, compatibility: compatibility, executionLimits: executionLimits)
    try NativeMacPolicy.validate(
      events: events, against: report, executionLimits: executionLimits)
    return report
  }

  private func install(
    _ next: NativeSwiftDocumentSnapshot, report: NativeMacPolicyReport
  ) {
    let outgoing = component
    let changedStateLayoutIDs = changedStateLayouts(
      from: snapshot.root, to: next.root)
    snapshot = next
    if reportedDiagnostics != report.diagnostics {
      reportedDiagnostics = report.diagnostics
      onDiagnostics(report.diagnostics)
    }
    let refreshingTransition = changedStateLayoutIDs.isEmpty ? stateTransition : nil
    if changedStateLayoutIDs.isEmpty, let current = outgoing,
      current.canUpdate(with: snapshot.root, images: images)
    {
      // The common frame: the same components with new values. Reconcile in place, so gesture
      // recognizers, backing stores and an in-flight StateLayout cross-fade (its outgoing branch
      // and the incoming fade) all survive the frame; only children whose identity changed are
      // rebuilt, by their parent.
      current.update(
        node: snapshot.root, images: images, fontNames: fonts.namesByID,
        conformanceFontName: conformanceFontName)
      finishInstall()
      return
    }
    let presentationAlpha = refreshingTransition.flatMap { transition in
      outgoing?.component(withID: transition.stateLayoutID)?.layer?.presentation()?.opacity
    }
    component = NativeMacComponentView(
      replacing: outgoing, node: snapshot.root, containerPlacesBoxes: false, images: images,
      fontNames: fonts.namesByID, conformanceFontName: conformanceFontName,
      offscreenTargets: offscreenTargets
    ) {
      [weak self] componentID, gesture, sample in
      self?.gesture(gesture, componentID: componentID, sample: sample)
    }
    component.addSubviewsFromTheTopDown()
    component.layoutContext = layoutContext
    // A StateLayout switching branch rebuilds the whole tree and cross-fades the old one out: the
    // outgoing view is kept frozen on the old branch, so it cannot also be updated in place.
    if let changedStateLayoutID = changedStateLayoutIDs.first, let outgoing {
      let transition = stateTransition(for: changedStateLayoutID, in: snapshot)
      outgoingStateComponent?.removeFromSuperview()
      outgoingStateComponent = outgoing
      outgoing.frame = bounds
      component.frame = bounds
      addSubview(component)
      component.layoutSubtreeIfNeeded()
      // Keep the view logically interactive while Core Animation fades its layer in.
      component.layer?.opacity = 0
      addSubview(outgoing, positioned: .below, relativeTo: component)
      stateTransition = transition
      animateStateLayoutTransition(from: outgoing, to: component, transition: transition)
    } else {
      outgoingStateComponent?.removeFromSuperview()
      outgoingStateComponent = nil
      outgoing?.removeFromSuperview()
      if let transition = refreshingTransition,
        let incomingState = component.component(withID: transition.stateLayoutID)
      {
        incomingState.alphaValue = CGFloat(presentationAlpha ?? 1)
        addSubview(component)
        animateIncomingState(incomingState, transition: transition)
      } else {
        stateTransition = nil
        addSubview(component)
      }
    }
    finishInstall()
  }

  /// Lays out what an installed frame or a new size has left to do. `layoutSubtreeIfNeeded` alone
  /// visits the whole tree even when nothing is pending.
  func finishPendingLayout() {
    if needsLayout { layoutSubtreeIfNeeded() }
  }

  private func finishInstall() {
    // A document that reads a discrete wall-clock field has to be re-resolved at least once a
    // second, or its clock freezes on the first frame; one with a WAKE_IN or an impulse asks for
    // its own time. The driver re-arms this after each wake.
    remainingWake = snapshot.hostWakeAfter
    wakeStartedAt = nil
    needsLayout = true
    updateFrameDriver()
  }

  /// One complete AppKit animation frame for the evidence run: resolve the snapshot, reconcile the
  /// native tree, lay it out and draw it — the same work `frameTimerDidFire` does, minus the
  /// window and activation guards a headless run cannot satisfy. Timing only the core's
  /// `snapshot(timeSeconds:)` here would report a number the AppKit renderer never pays.
  fileprivate func renderEvidenceFrame(
    at timeSeconds: TimeInterval, into bitmap: NSBitmapImageRep
  ) throws {
    try resolveAndInstall(timeSeconds: timeSeconds, wallClock: .capture)
    layoutSubtreeIfNeeded()
    cacheDisplay(in: bounds, to: bitmap)
  }

  private func gesture(
    _ gesture: NativeSwiftGestureKind, componentID: Int, sample: NativeSwiftPointerSample?
  ) {
    do {
      guard
        let events = try session.gesture(
          gesture, componentID: componentID, sample: sample, timeSeconds: sampleTime())
      else { return }
      try resolveAndInstall(
        timeSeconds: sampleTime(), wallClock: nativeSystemWallClock(), events: events)
      for event in events { deliver(event) }
    } catch {
      onError("Native input failed: \(error.localizedDescription)")
    }
  }

  /// False while the host hides the player, so that no element answers for what nobody sees.
  var isShownByTheHost: Bool { !isHiddenOrHasHiddenAncestor }

  /// The active component tree's elements in document order. An outgoing StateLayout branch is a
  /// transient presentation and is not listed, as it is not in the tree dump.
  override func accessibilityChildren() -> [Any]? {
    guard isShownByTheHost else { return [] }
    finishPendingLayout()
    var children: [Any] = []
    component?.appendAccessibilityOrder(to: &children, of: self)
    for area in snapshot.clickAreas where area.right > area.left && area.bottom > area.top {
      let element = NativeMacClickAreaElement(
        area: area, shownOwner: { [weak self] in self?.isShownByTheHost == true ? self : nil },
        activate: { [weak self] in self?.activateClickArea(area) })
      element.setAccessibilityParent(self)
      children.append(element)
    }
    return children
  }

  /// The innermost listed element under a screen point. Semantic elements are not views, so
  /// AppKit's default view-based hit test cannot find them.
  ///
  /// The SDK declares this override nonisolated while the children and their frames are main-actor
  /// state. AppKit asks on the main thread, so the search runs there, and the non-Sendable result
  /// is handed out through a local rather than returned across the isolation boundary.
  override func accessibilityHitTest(_ point: NSPoint) -> Any? {
    nonisolated(unsafe) var hit: Any?
    MainActor.assumeIsolated { hit = semanticElement(at: point) }
    // What AppKit answers for a miss, without asking every listed element for its frame again.
    return hit ?? NSAccessibility.unignoredAncestor(of: self)
  }

  private func semanticElement(at point: NSPoint) -> Any? {
    for child in (accessibilityChildren() ?? []).reversed() {
      if let element = child as? NativeMacSemanticElement {
        // Listed, so displayed: its frame needs no second look at its ancestors.
        if element.listedFrame.contains(point) { return element }
      } else if let element = child as? NSAccessibilityElement,
        element.accessibilityFrame().contains(point)
      {
        return element
      }
      if let view = child as? NSView, view.accessibilityFrame().contains(point) {
        return view
      }
    }
    return nil
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window == nil {
      pauseTimeline()
      soundPlayer.stopAll()
    } else if NSApplication.shared.isActive {
      resumeTimeline()
    }
    updateFrameDriver()
  }

  override func layout() {
    super.layout()
    component.frame = bounds
    // A bound component's size and position, and a scroll's extents, exist only once the tree is
    // arranged in this pass; measured before it, a first frame publishes every position as 0.
    if !snapshot.boundComponents.isEmpty { component.layoutSubtreeIfNeeded() }
    refineBoundGeometry()
  }

  /// Re-resolves bindings that reference a component's measured size, and loads measured scroll
  /// extents, after AppKit has assigned real frames: the UIKit host's two-pass layout, without a
  /// second session. A pass the policy refuses is not installed: the last good frame stays.
  private func refineBoundGeometry() {
    guard !isRefiningBoundGeometry, !snapshot.boundComponents.isEmpty else { return }
    let size = NativeSwiftMeasuredSize(width: Float(bounds.width), height: Float(bounds.height))
    var measured: [Int: NativeSwiftMeasuredSize] = [:]
    component.collectMeasuredSizes(of: snapshot.boundComponents, into: &measured)
    guard refinement.needsPass(measured: measured, at: size) else { return }

    isRefiningBoundGeometry = true
    defer { isRefiningBoundGeometry = false }
    do {
      let refined = try session.snapshot(
        timeSeconds: snapshotTimeSeconds, wallClock: snapshotWallClock,
        measuredComponents: measured)
      let report = try validateFrame(refined, events: [])
      refinement.passInstalled(measured: measured)
      install(refined, report: report)
    } catch {
      refinement.passRefused(measured: measured, at: size)
      onError("Native geometry refinement failed: \(error.localizedDescription)")
    }
  }

  /// StateLayout branch changes are native AppKit cross-fades. The timing curve is provided by Core
  /// Animation; no Android interpolation or frame sampler is duplicated in this player.
  private func animateStateLayoutTransition(
    from outgoing: NativeMacComponentView, to incoming: NativeMacComponentView,
    transition: NativeMacStateTransition
  ) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = transition.duration
      context.timingFunction = transition.timingFunction
      outgoing.animator().alphaValue = 0
      incoming.layer?.opacity = 1
    } completionHandler: { [weak self, weak outgoing] in
      // The SDK does not promise this block runs on the main actor, so it only captures the two
      // views — main-actor isolated, hence Sendable — and hops to the main queue to tear down.
      guard let self, let outgoing else { return }
      DispatchQueue.main.async { self.finishStateTransition(from: outgoing) }
    }
  }

  private func finishStateTransition(from outgoing: NativeMacComponentView) {
    guard outgoingStateComponent === outgoing else { return }
    outgoing.removeFromSuperview()
    outgoingStateComponent = nil
    stateTransition = nil
  }

  private func animateIncomingState(
    _ incoming: NativeMacComponentView, transition: NativeMacStateTransition
  ) {
    let elapsed = ProcessInfo.processInfo.systemUptime - transition.startedAt
    let remaining = max(transition.duration - elapsed, 0)
    guard remaining > 0 else {
      incoming.alphaValue = 1
      return
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = remaining
      context.timingFunction = transition.timingFunction
      incoming.animator().alphaValue = 1
    }
  }

  private func stateTransition(
    for stateLayoutID: Int, in snapshot: NativeSwiftDocumentSnapshot
  ) -> NativeMacStateTransition {
    // The spec the state layout adopts among its own operations, as the reference binds it; the
    // id it names is the fallback.
    let spec = snapshot.root.component(withID: stateLayoutID).flatMap { node in
      node.animationSpec ?? node.animationID.flatMap { snapshot.animationSpecs[$0] }
    }
    let duration = TimeInterval(spec?.motionDuration ?? 300) / 1_000
    return NativeMacStateTransition(
      stateLayoutID: stateLayoutID, duration: duration,
      timingFunction: NativeMacStateTransition.timingFunction(for: spec?.motionEasingType),
      startedAt: ProcessInfo.processInfo.systemUptime)
  }

  private func snapshotStateLayoutIndices(_ node: NativeSwiftNodeSnapshot) -> [Int: Int] {
    var indices: [Int: Int] = [:]
    func collect(_ current: NativeSwiftNodeSnapshot) {
      if let index = current.stateIndex { indices[current.componentID] = index }
      current.children.forEach(collect)
    }
    collect(node)
    return indices
  }

  private func changedStateLayouts(
    from oldRoot: NativeSwiftNodeSnapshot, to newRoot: NativeSwiftNodeSnapshot
  ) -> [Int] {
    let oldIndices = snapshotStateLayoutIndices(oldRoot)
    let newIndices = snapshotStateLayoutIndices(newRoot)
    return newIndices.keys.sorted().filter { oldIndices[$0] != newIndices[$0] }
  }

  private func updateFrameDriver() {
    pauseWakeCountdown()
    delayedWakeTimer?.invalidate()
    delayedWakeTimer = nil
    let mode = NativeMacFrameDriverMode.resolve(
      needsContinuousFrames: snapshot.needsContinuousFrames
        || component?.hasMovingMarquee == true,
      requestsNextFrame: false,
      wakeAfter: remainingWake,
      isActive: NSApplication.shared.isActive,
      isVisible: window != nil,
      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    switch mode {
    case .displayLink:
      if #available(macOS 14.0, *) {
        fallbackFrameTimer?.invalidate()
        fallbackFrameTimer = nil
        if displayLinkDriver == nil {
          displayLinkDriver = NativeMacDisplayLinkDriver(view: self, owner: self)
        }
      } else {
        displayLinkDriver = nil
        fallbackFrameTimer?.invalidate()
        fallbackFrameTimer = schedule(after: 1.0 / 60.0, repeats: false)
      }
    case .wake(let delay):
      stopDisplayFrames()
      wakeStartedAt = Self.now
      delayedWakeTimer = schedule(after: max(delay, 0), repeats: false)
    case .idle:
      stopDisplayFrames()
    }
  }

  private func schedule(after delay: TimeInterval, repeats: Bool) -> Timer {
    // The block is a nonisolated `@Sendable` closure, so it hops to the main queue — whose closures
    // run on the main actor — rather than touching the view itself, re-capturing it weakly.
    let timer = Timer(timeInterval: delay, repeats: repeats) { [weak self] _ in
      DispatchQueue.main.async { [weak self] in self?.frameTimerDidFire() }
    }
    RunLoop.main.add(timer, forMode: .common)
    return timer
  }

  private func frameTimerDidFire() {
    guard window != nil, NSApplication.shared.isActive else {
      updateFrameDriver()
      return
    }
    remainingWake = nil
    wakeStartedAt = nil
    fallbackFrameTimer = nil
    delayedWakeTimer = nil
    do {
      try resolveAndInstall(timeSeconds: sampleTime(), wallClock: nativeSystemWallClock())
    } catch {
      stopDisplayFrames()
      onError("Native scheduled frame failed: \(error.localizedDescription)")
    }
  }

  fileprivate func displayLinkDidFire(targetTimestamp: TimeInterval) {
    guard window != nil, NSApplication.shared.isActive else {
      updateFrameDriver()
      return
    }
    do {
      let targetTime = sampleTime(at: targetTimestamp)
      try resolveAndInstall(timeSeconds: targetTime, wallClock: nativeSystemWallClock())
    } catch {
      stopDisplayFrames()
      onError("Native display frame failed: \(error.localizedDescription)")
    }
  }

  private func stopDisplayFrames() {
    if #available(macOS 14.0, *) {
      (displayLinkDriver as? NativeMacDisplayLinkDriver)?.invalidate()
    }
    displayLinkDriver = nil
    fallbackFrameTimer?.invalidate()
    fallbackFrameTimer = nil
  }

  private func sampleTime() -> TimeInterval {
    sampleTime(at: Self.now)
  }

  /// A display-link frame samples at its future `targetTimestamp`; a later sample at an earlier
  /// `now` must neither move time backwards nor rewind the anchor, or the gap is counted twice.
  /// `NativeAnimationTimeline.sample` keeps `max(now, lastActiveTime)` as the anchor. While paused,
  /// time does not advance — and sampling must not quietly resume it.
  private func sampleTime(at now: TimeInterval) -> TimeInterval {
    timeline.isRunning ? timeline.sample(at: now) : timeline.elapsed
  }

  private func pauseTimeline() {
    timeline.pause(at: Self.now)
  }

  private func resumeTimeline() {
    timeline.resume(at: Self.now)
  }

  private func pauseWakeCountdown() {
    guard let wakeStartedAt, let remainingWake else { return }
    self.remainingWake = max(remainingWake - max(Self.now - wakeStartedAt, 0), 0)
    self.wakeStartedAt = nil
  }

  @objc private func applicationDidBecomeActive() {
    resumeTimeline()
    updateFrameDriver()
  }

  @objc private func applicationDidResignActive() {
    pauseTimeline()
    updateFrameDriver()
  }

  @objc private func accessibilityDisplayOptionsDidChange() {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      pauseTimeline()
    } else if NSApplication.shared.isActive, window != nil {
      resumeTimeline()
    }
    updateFrameDriver()
  }

  private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

}

/// The display link's target. Main-actor isolated: it is created by the document view and its link
/// is scheduled on the main run loop, so every callback lands where the view's state lives.
@available(macOS 14.0, *)
@MainActor
private final class NativeMacDisplayLinkDriver: NSObject {
  private weak var owner: NativeMacDocumentView?
  private var link: CADisplayLink!

  init(view: NSView, owner: NativeMacDocumentView) {
    self.owner = owner
    super.init()
    link = view.displayLink(target: self, selector: #selector(fire(_:)))
    link.add(to: .main, forMode: .common)
  }

  func invalidate() {
    link?.invalidate()
    link = nil
  }

  @objc private func fire(_ link: CADisplayLink) {
    // The link retains this target, not the view. A view released without stopping it (off the
    // main thread, where its `deinit` cannot) is noticed here, and the link stops itself.
    guard let owner else {
      invalidate()
      return
    }
    owner.displayLinkDidFire(targetTimestamp: link.targetTimestamp)
  }
}

private typealias NativeMacNode = NativeSwiftNodeSnapshot

/// The accessibility policy reads each component as it is displayed rather than as the document
/// wrote it: a FitBox shows an alternative whose own visibility modifier is GONE, and a merging
/// ancestor has to take that alternative's label and action. Everything else is the node's.
extension NativeMacComponentView: @preconcurrency NativeAccessibilityNode {
  var semanticComponentID: Int { node.semanticComponentID }
  var semanticDescriptor: NativeAccessibilityDescriptor? { semanticNode?.descriptor }
  var semanticLocalLabels: [String] {
    semanticNode?.localLabels(of: node) ?? node.semanticLocalLabels
  }
  var semanticClickActionTypes: [NativeSwiftGestureKind] {
    semanticNode?.clickActionTypes ?? []
  }
  var isSemanticallyVisible: Bool {
    !isHidden && (node.isSemanticallyVisible || ignoresOwnVisibility)
  }
  var semanticChildren: [NativeMacComponentView] { componentChildren }
  var semanticZIndex: Float { node.semanticZIndex }
}

private extension NativeSwiftNodeSnapshot {
  func component(withID id: Int) -> NativeSwiftNodeSnapshot? {
    if componentID == id { return self }
    for child in children {
      if let match = child.component(withID: id) { return match }
    }
    return nil
  }
}

private extension NativeSwiftNodeSnapshot {
  var componentId: Int { componentID }
  var paddingTop: Float { padding.top }
  var paddingLeft: Float { padding.left }
  var paddingBottom: Float { padding.bottom }
  var paddingRight: Float { padding.right }
  var hasBackground: Bool { backgroundARGB != nil }
  /// Whether all this component holds is a wrapper that adds nothing.
  var holdsBareWrapper: Bool { children.count == 1 && children[0].onlyHoldsChildren }
  var backgroundColor: Int32 { Int32(bitPattern: backgroundARGB ?? 0) }
}

/// A component's VoiceOver identity: role, label, value and activation, without a view.
/// Not a control over the component, as the document draws and takes every gesture itself.
private final class NativeMacSemanticElement: NSAccessibilityElement {
  /// The view of the component this element stands for, which changes when that view is rebuilt.
  weak var owner: NativeMacComponentView?
  /// The document that listed this element.
  weak var document: NativeMacDocumentView?

  /// What `value` reads of the owner now; nil once the owner is gone or not displayed, or the host
  /// hides the document. No answer is stored, so a layout between two reads needs no refresh.
  private func read<Value: Sendable>(
    _ value: @MainActor (NativeMacComponentView) -> Value?
  ) -> Value? {
    // AppKit asks on the main thread. Capture the views, not `self`, which is not Sendable.
    let document = self.document
    MainActor.assumeIsolated { document?.finishPendingLayout() }
    // Read after the layout, which may have replaced the owner's view.
    let owner = self.owner
    return MainActor.assumeIsolated {
      guard let owner, owner.isDisplayed, document?.isShownByTheHost != false else {
        return nil
      }
      return value(owner)
    }
  }

  /// Whether pressing the element now runs an action.
  var activates: Bool { read { $0.semanticBehavior?.activatesTap } == true }

  override func isAccessibilityElement() -> Bool {
    read { $0.publishesSemanticElement } == true
  }

  override func accessibilityLabel() -> String? { read { $0.resolvedSemanticLabel } }

  override func accessibilityRole() -> NSAccessibility.Role? {
    read { NativeAppKitAccessibility.role(of: $0) }
  }

  override func accessibilitySubrole() -> NSAccessibility.Subrole? {
    read { NativeAppKitAccessibility.subrole(of: $0) }
  }

  override func accessibilityValue() -> Any? {
    let stateDescription: String? = read { NativeAppKitAccessibility.value(of: $0) }
    return stateDescription
  }

  override func isAccessibilityEnabled() -> Bool {
    read { NativeAppKitAccessibility.isEnabled($0) } == true
  }

  override func accessibilityIdentifier() -> String {
    read { NativeAppKitAccessibility.identifier(of: $0) } ?? ""
  }

  /// The frame of an element the document has just listed.
  @MainActor var listedFrame: NSRect { owner?.semanticScreenFrame ?? .zero }

  /// In screen coordinates, so a scrolled ancestor or a moved window is never stale.
  override func accessibilityFrame() -> NSRect { read { $0.semanticScreenFrame } ?? .zero }

  override func accessibilityPerformPress() -> Bool { read { $0.activateSemanticElement() } == true }
}

/// What the accessibility policy reads of one component, without the rest of its snapshot: a merging
/// element reads this of every descendant for each answer.
private final class NativeMacSemanticNode {
  let descriptor: NativeAccessibilityDescriptor
  let clickActionTypes: [NativeSwiftGestureKind]
  /// Nil until something reads them: a drawing of many commands is updated without VoiceOver too.
  private var localLabels: [String]?

  private init(descriptor: NativeAccessibilityDescriptor, clickActionTypes: [NativeSwiftGestureKind])
  {
    self.descriptor = descriptor
    self.clickActionTypes = clickActionTypes
  }

  /// Nil for a component without semantics, as most are. Not an initializer: it would copy `node`.
  static func reading(_ node: NativeMacNode) -> NativeMacSemanticNode? {
    node.semanticDescriptor.map {
      NativeMacSemanticNode(descriptor: $0, clickActionTypes: node.semanticClickActionTypes)
    }
  }

  /// `node` is the snapshot this was made from.
  func localLabels(of node: NativeMacNode) -> [String] {
    if let localLabels { return localLabels }
    let labels = node.semanticLocalLabels
    localLabels = labels
    return labels
  }
}

extension NSView {
  /// Adds each child, the lowest first, and only then what belongs into it: AppKit works through
  /// a whole subtree each time it is added to a view.
  /// - Parameter fill: Adds a child's own views and returns the children to add above them.
  func addFromTheTopDown<View: NSView>(_ children: [View], fill: (View) -> [View]) {
    for child in children {
      addSubview(child)
      child.addFromTheTopDown(fill(child), fill: fill)
    }
  }
}

/// The place of a box left out of the window, which only such a box has: its view has no frame.
private final class NativeMacLeftOutPlace {
  var frame = CGRect.zero
  /// What it last arranged its children from; nil before that, and once it is out of date.
  var arrangedFrom: NativeCompositionalMeasurement?
  /// What the layout last did with the one child. A hidden child keeps it.
  enum Child {
    /// The child covers the box, and the layout looks through it.
    case wrapper
    /// In the content of the box, at zero until it is measured.
    case measured(at: CGPoint)
  }
  var child = Child.measured(at: .zero)
}

/// The box of a component whose view stands at its inset clip.
private final class InsetClipPlace {
  /// The box the parent gave the component, in the parent's coordinates.
  var box = CGRect.zero
}

/// `NativeLayoutItem` is nonisolated so the shared engine runs in tests without views. This view
/// only hands itself to the engine from its own main-actor methods, which the `@preconcurrency`
/// conformance checks at run time — as the UIKit renderer's component view does.
private final class NativeMacComponentView: NSView, NSGestureRecognizerDelegate,
  @preconcurrency NativeLayoutItem
{
  /// The resolved component this view draws. Read by the document view's tree dump, which the
  /// conformance corpus's `tree` probe reads.
  ///
  /// Replaced in place when the document view reconciles a newer snapshot onto this view (see
  /// `canUpdate(with:images:)`), so gesture handlers always dispatch against the current node.
  private(set) var node: NativeMacNode
  /// What the shared layout engine reads of `node`, kept in step with it.
  private(set) var layoutNode: NativeLayoutNode
  /// What the accessibility policy reads of `node`, kept in step with it.
  private var semanticNode: NativeMacSemanticNode?

  /// Set by a `FitBox` on its alternatives. The reference ignores an alternative's own visibility
  /// modifier — a document switches alternatives with it — so the tree reports the box's choice
  /// rather than the modifier's, and the fit test sees the alternative's real size.
  var ignoresOwnVisibility = false
  /// Whether the marquee can sweep and its content overflows, so it moves and needs frames.
  private var marqueeMoves = false
  /// Whether a child is left out, so that this component places its children itself.
  private let holdsLeftOut: Bool
  /// Set for a box that only aligns. It stays out of the window, without a layer, and its children
  /// stand in the view around it.
  private let leftOut: NativeMacLeftOutPlace?
  /// The horizontal offset a marquee draws its text at, placed by `layout()`. The tree reports it as
  /// `scroll_x`.
  private(set) var marqueeOffset: CGFloat = 0
  /// What this view's text was measured at; nil until a text is measured.
  private var textSizes: NativeMacTextSizes?
  private(set) var componentChildren: [NativeMacComponentView]
  /// Set for an inset clip: the view stands at the clip, and its bounds keep the box's coordinates.
  private let clipPlace: InsetClipPlace?
  /// The scales this component lays out with, handed down the tree by the document view: document
  /// units, left to right, at the document view's `layoutDensity`.
  var layoutContext = NativeLayoutContext(honoursMeasureVersion: true) {
    didSet {
      guard layoutContext != oldValue else { return }
      componentChildren.forEach { $0.layoutContext = layoutContext }
      forgetLayout()
      textSizes?.autosizedTexts.removeAll(keepingCapacity: true)
      // A dp-typed literal font size scales with the density as padding does; the labels were
      // configured before this view knew its context.
      for (label, text) in zip(labels, Self.labelTexts(for: node)) where text.autosize == nil {
        let size = Self.fontSize(of: text, densityScale: layoutContext.layoutUnitScale)
        if let font = label.font, font.pointSize != size {
          label.font = Self.resized(font, to: size)
        }
      }
      needsLayout = true
    }
  }

  /// The offset modifier as the parent's arrangement applied it to this view's frame: at the
  /// density under version 5 (`OffsetModifierOperation` multiplies by it in a DP document), in
  /// document units before that. Published positions take it back out.
  var placedOffset: CGPoint {
    let scale =
      NativeLayoutEngine(context: layoutContext).usesCompositionalMeasure(layoutNode)
      ? layoutContext.layoutUnitScale : layoutContext.documentScale
    return CGPoint(x: CGFloat(node.offsetX) * scale, y: CGFloat(node.offsetY) * scale)
  }
  private var inputView: NativeMacInputView?
  private let canvas: NativeMacCanvasView?
  private let labels: [NSTextField]
  private let imageViews: [NativeMacImageView]
  /// This component's VoiceOver identity, when the node has semantics of its own. It is not a
  /// view: the document view publishes it, and it reads everything it answers from this view.
  private var semanticElement: NativeMacSemanticElement?
  private let onGesture: (Int, NativeSwiftGestureKind, NativeSwiftPointerSample?) -> Void
  /// The document view's `DrawToBitmap` targets, handed to this view's canvas and to every child,
  /// including children built when an update replaces one.
  private let offscreenTargets: NativeOffscreenTargets
  private weak var tapRecognizer: NSClickGestureRecognizer?
  private weak var doubleClickRecognizer: NSClickGestureRecognizer?
  /// Rows, columns, flows and collapsible containers ask a child for its size several times per
  /// layout pass with the same constraint, and each ask recurses through the child's subtree. A
  /// measurement depends only on this subtree's nodes and the constraint, so it is kept until the
  /// next update replaces a node. Keyed on identical constraints only; a weighted child's final
  /// allocation is a separate entry.
  let layoutCache = NativeLayoutSizeCache()

  nonisolated override var isFlipped: Bool { true }

  /// Takes over the semantic elements of the view it replaces, if there is one, so an element
  /// VoiceOver kept answers for what is displayed.
  init(
    replacing replaced: NativeMacComponentView?,
    node: NativeMacNode,
    containerPlacesBoxes: Bool,
    images: [Int: NSImage],
    fontNames: [Int: String],
    conformanceFontName: String?,
    offscreenTargets: NativeOffscreenTargets,
    onGesture: @escaping (Int, NativeSwiftGestureKind, NativeSwiftPointerSample?) -> Void
  ) {
    self.node = node
    layoutNode = NativeLayoutNode(snapshot: node)
    clipPlace = node.roundedClip.insetPosition == nil ? nil : InsetClipPlace()
    semanticNode = .reading(node)
    self.onGesture = onGesture
    self.offscreenTargets = offscreenTargets
    let viewed = Self.viewedChildren(of: node, laidOutAs: layoutNode)
    // Moving a box's one view is cheaper than moving several children.
    leftOut =
      node.mayOnlyAlign && containerPlacesBoxes && viewed.count <= 1
      ? NativeMacLeftOutPlace() : nil
    let placesBoxes = Self.placesBoxes(node)
    componentChildren = viewed.enumerated().map { place, child in
      // A new frame has the same children in the same places: only their visibility changes.
      NativeMacComponentView(
        replacing: replaced?.componentChildren.dropFirst(place).first, node: child,
        containerPlacesBoxes: placesBoxes, images: images, fontNames: fontNames,
        conformanceFontName: conformanceFontName,
        offscreenTargets: offscreenTargets, onGesture: onGesture)
    }
    holdsLeftOut = componentChildren.contains { $0.leftOut != nil }
    let drawCommands = Self.canvasCommands(for: node)
    canvas =
      drawCommands.isEmpty
      ? nil
      : NativeMacCanvasView(
        commands: drawCommands, images: images, conformanceFontName: conformanceFontName,
        offscreenTargets: offscreenTargets)
    labels = Self.labelTexts(for: node).map {
      Self.makeLabel($0, fontNames: fontNames, conformanceFontName: conformanceFontName)
    }
    imageViews = Self.imageItems(for: node, images: images).map {
      NativeMacImageView(image: $0.image, draw: $0.draw, alpha: $0.alpha)
    }
    super.init(frame: .zero)
    if leftOut != nil { return }
    if semanticNode != nil {
      semanticElement = replaced?.semanticElement ?? NativeMacSemanticElement()
      semanticElement?.owner = self
      replaced?.semanticElement = nil
    }
    wantsLayer = true
    applyVisibility()
    setAccessibilityIdentifier(
      nativeComponentAccessibilityIdentifier(componentID: node.componentId))
    if let custom = node.custom, NativeSwiftInput.configs.contains(custom.config) {
      let input = NativeMacInputView(componentID: Int(node.componentId), snapshot: custom)
      inputView = input
    }
    applyLayerStyle()
    installGestureRecognizers()
  }

  /// Puts the views of a new tree into each other. The creator of the tree calls it once, on the
  /// top component.
  func addSubviewsFromTheTopDown() {
    addFromTheTopDown(addOwnViews()) { $0.addOwnViews() }
  }

  /// Adds what this component shows itself, and returns the components that stand above it.
  private func addOwnViews() -> [NativeMacComponentView] {
    if let inputView { addSubview(inputView) }
    if let canvas { addSubview(canvas) }
    labels.forEach(addSubview)
    imageViews.forEach(addSubview)
    guard holdsLeftOut else { return componentChildren }
    return componentChildren.flatMap { $0.leftOut == nil ? [$0] : $0.addOwnViews() }
  }

  /// Whether `next` can be applied to this view in place rather than by building a new one.
  ///
  /// Only this view's own identity is compared: the same component ID, the same kind and class,
  /// the same gestures (so the installed recognizers stay right), and the same helper subviews —
  /// canvas, promoted text label, promoted images, semantic element. Children are reconciled
  /// one by one in `update(node:…)`, so a child whose identity changed is rebuilt on its own
  /// without discarding this view or its siblings.
  func canUpdate(with next: NativeMacNode, images: [Int: NSImage]) -> Bool {
    guard
      node.componentID == next.componentID,
      node.kind == next.kind,
      node.componentKind == next.componentKind,
      node.custom?.config == next.custom?.config,
      node.supportedGestures == next.supportedGestures,
      (semanticElement != nil) == (next.semanticDescriptor != nil),
      (clipPlace != nil) == (next.roundedClip.insetPosition != nil),
      (canvas != nil) == !Self.canvasCommands(for: next).isEmpty,
      labels.count == Self.labelTexts(for: next).count
    else { return false }
    return imageViews.count == Self.imageItems(for: next, images: images).count
  }

  /// Applies a newer snapshot of the same component to this view and reconciles its children.
  ///
  /// Everything the initializer derives from the node is re-derived here; frames are left to the
  /// next layout pass, which every updated view is marked for. The caller has checked
  /// `canUpdate(with:images:)`.
  func update(
    node next: NativeMacNode,
    images: [Int: NSImage],
    fontNames: [Int: String],
    conformanceFontName: String?
  ) {
    node = next
    layoutNode = NativeLayoutNode(snapshot: next)
    // `canUpdate` lets no component gain or lose its semantics.
    if semanticNode != nil { semanticNode = .reading(next) }
    // A FitBox parent sets this again during its layout, exactly as it does on a fresh view.
    ignoresOwnVisibility = false
    forgetLayout()
    textSizes?.autosizedTexts.removeAll(keepingCapacity: true)
    inputView?.update(next.custom)
    canvas?.update(commands: Self.canvasCommands(for: next))
    for (label, text) in zip(labels, Self.labelTexts(for: next)) {
      Self.configure(
        label, text: text, fontNames: fontNames, conformanceFontName: conformanceFontName,
        densityScale: layoutContext.layoutUnitScale)
    }
    for (view, item) in zip(imageViews, Self.imageItems(for: next, images: images)) {
      view.update(image: item.image, draw: item.draw, alpha: item.alpha)
    }
    reconcileChildren(
      Self.viewedChildren(of: next, laidOutAs: layoutNode), images: images, fontNames: fontNames,
      conformanceFontName: conformanceFontName)
    applyLayerStyle()
    applyVisibility()
    needsLayout = true
  }

  /// Whether `node`'s only child is a wrapper that gets no view, because it only holds children.
  /// It keeps its view under a container marquee, which slides it, and in a FitBox measured before
  /// version 5, which reads the visibility of its direct content only.
  private static func dropsWrapper(
    of node: NativeMacNode, laidOutAs layoutNode: NativeLayoutNode
  ) -> Bool {
    // The wrapper first: most components have none, and this runs for each of them at each frame.
    guard node.holdsBareWrapper else { return false }
    let slidesItsContent = node.marquee != nil && node.kind != .text
    let readsDirectContent =
      NativeLayoutEngine.isFitBox(layoutNode)
      && node.measureVersion < NativeSwiftMeasureVersion.compositional
    return !slidesItsContent && !readsDirectContent
  }

  /// The nodes that get a view inside `node`'s.
  private static func viewedChildren(
    of node: NativeMacNode, laidOutAs layoutNode: NativeLayoutNode
  ) -> [NativeMacNode] {
    guard dropsWrapper(of: node, laidOutAs: layoutNode) else { return node.children }
    var children = node.children[0].children
    while children.count == 1, children[0].onlyHoldsChildren { children = children[0].children }
    return children
  }

  /// Whether a box in `node` may go without a view: a chosen or slid child is hidden or slides by
  /// its view.
  private static func placesBoxes(_ node: NativeMacNode) -> Bool {
    let placing = [
      NativeSwiftComponentKind.root, NativeSwiftComponentKind.box, NativeSwiftComponentKind.row,
      NativeSwiftComponentKind.column,
    ]
    return node.marquee == nil && placing.contains(node.componentKind)
  }

  /// Where the layout manager put `child`, as the tree publishes it: without the padding it stands
  /// behind and its own offset.
  /// - Parameter slide: How far a container marquee has slid the child, which is painted only.
  func publishedOrigin(
    of child: NativeMacComponentView, behind padding: MacInsets, slide: CGFloat
  ) -> CGPoint {
    // Its place less the box's own would keep the rounding of both, where the tree has 0.
    if let leftOut {
      guard case .measured(let origin) = leftOut.child else { return .zero }
      return origin
    }
    let (place, offset) = (child.placedFrame.origin, child.placedOffset)
    return CGPoint(
      x: place.x - area.minX - padding.left - offset.x - slide,
      y: place.y - area.minY - padding.top - offset.y)
  }

  /// The component's box in its own coordinates: its bounds, unless it stands at an inset clip. A
  /// left out box has the coordinates of the view around it.
  var area: CGRect {
    leftOut?.frame ?? clipPlace.map { CGRect(origin: .zero, size: $0.box.size) } ?? bounds
  }

  /// The component's box in the view it stands in, which is its frame unless it is a left out box or
  /// stands at an inset clip. A left out box, which has no clip, is moved by `place(at:in:)` alone.
  var placedFrame: CGRect {
    get { leftOut?.frame ?? clipPlace?.box ?? frame }
    set {
      guard let clipPlace, let position = node.roundedClip.insetPosition else {
        frame = newValue
        return
      }
      // The frame is the clip, so AppKit can't see the box change its size.
      if clipPlace.box.size != newValue.size { needsLayout = true }
      clipPlace.box = newValue
      standAtClip(after: position, in: newValue)
    }
  }

  /// Stands an inset view at its clip, which follows `position` layout modifiers. Only the paddings
  /// among them lie between the box and the clip.
  private func standAtClip(after position: Int, in box: CGRect) {
    let engine = NativeLayoutEngine(context: layoutContext)
    var clip = CGRect(origin: .zero, size: box.size)
    for modifier in node.layoutModifiers.prefix(position) {
      guard case .padding(let left, let top, let right, let bottom) = modifier else { continue }
      let padding = engine.scaledPaddingValues(left, top, right, bottom)
      clip = CGRect(
        x: clip.minX + padding.left, y: clip.minY + padding.top,
        width: max(clip.width - padding.left - padding.right, 0),
        height: max(clip.height - padding.top - padding.bottom, 0))
    }
    // Otherwise a parent that is cut too wide would show more of this component than before.
    if !isCorner(of: clip, insideThatOf: box.size) { clip = CGRect(origin: .zero, size: box.size) }
    let placed = clip.offsetBy(dx: box.minX, dy: box.minY)
    if frame != placed { frame = placed }
    if bounds.origin != clip.origin { setBoundsOrigin(clip.origin) }
  }

  /// Whether the corners of `clip` cut all that those of the whole box would. A small clip near one
  /// corner of a large box is less round than the box, and can reach out of its corner.
  private func isCorner(of clip: CGRect, insideThatOf box: CGSize) -> Bool {
    let difference = radius(cutting: box) - radius(cutting: clip.size)
    guard difference > 0, !clip.isEmpty else { return true }
    let across = max(difference - min(clip.minX, box.width - clip.maxX), 0)
    let down = max(difference - min(clip.minY, box.height - clip.maxY), 0)
    return hypot(across, down) <= difference
  }

  /// Whether a press at `local` can reach the children: a dropped wrapper stops a press outside
  /// this view's bounds, as its own view would.
  private func childrenArePressed(at local: CGPoint) -> Bool {
    area.contains(local) || !Self.dropsWrapper(of: node, laidOutAs: layoutNode)
  }

  /// After a change of what its sizes and its children's places were worked out from.
  private func forgetLayout() {
    layoutCache.removeAll()
    leftOut?.arrangedFrom = nil
  }

  /// Updates each child in its place: a session keeps the components of its document and their
  /// order. A child that can't take its new node gives its place to a new view.
  private func reconcileChildren(
    _ nextNodes: [NativeMacNode],
    images: [Int: NSImage],
    fontNames: [Int: String],
    conformanceFontName: String?
  ) {
    let previous = componentChildren
    componentChildren = zip(previous, nextNodes).map { current, childNode in
      if current.canUpdate(with: childNode, images: images) {
        current.update(
          node: childNode, images: images, fontNames: fontNames,
          conformanceFontName: conformanceFontName)
        return current
      }
      let child = NativeMacComponentView(
        replacing: current, node: childNode, containerPlacesBoxes: Self.placesBoxes(node),
        images: images, fontNames: fontNames, conformanceFontName: conformanceFontName,
        offscreenTargets: offscreenTargets,
        onGesture: onGesture)
      child.addSubviewsFromTheTopDown()
      child.layoutContext = layoutContext
      return child
    }
    // Last: a text field that leaves the window ends its editing, which can update this view again.
    for (current, child) in zip(previous, componentChildren) where current !== child {
      current.superview?.replaceSubview(current, with: child)
    }
  }

  /// The document view this component is installed in, for the document-wide clock.
  private var documentView: NativeMacDocumentView? {
    var ancestor = superview
    while let view = ancestor {
      if let document = view as? NativeMacDocumentView { return document }
      ancestor = view.superview
    }
    return nil
  }

  /// The text's own one-line advance, rounded up to a whole point as the reference's measured
  /// placeable is. Read from the attributed string rather than the field, whose cell adds padding
  /// the overflow distance must not count.
  private static func unboundedWidth(of label: NSTextField) -> CGFloat {
    label.attributedStringValue.size().width.rounded(.up)
  }

  /// The horizontal padding an `NSTextField` label's cell draws its text inside, on each side. A
  /// label asked to fit `core_text_simple`'s 228-point line answered 232.
  private static let labelInset: CGFloat = 2

  /// The height of one line of the label's font, as TextKit sets it.
  private static func lineHeight(of label: NSTextField) -> CGFloat {
    guard let font = label.font else { return label.intrinsicContentSize.height }
    return NSLayoutManager().defaultLineHeight(for: font).rounded(.up)
  }

  /// The size a `CoreText` component's text takes within `maxWidth`, laid out by TextKit as the
  /// UIKit renderer measures it: no line-fragment padding, the policy's line count, and a
  /// truncating last line under an ellipsis. The field's own fitting size is not used — it adds
  /// its cell padding (`core_text_simple`'s 228-point line answered 232) — and a truncating
  /// line-break mode there makes it one line, where TextKit truncates only the last it keeps.
  /// Line breaking is TextKit's own: where it wraps differently from Android, that is an accepted
  /// difference, not something this host imitates.
  private static func measuredText(
    _ label: NSTextField, text: NativeSwiftTextSnapshot, maxWidth: CGFloat, asksWholeLine: Bool
  ) -> NativeMacTextSizes.Measurement {
    guard let font = label.font else { return .init(size: .zero, fitsOnOneLine: false) }
    let measured = textLayoutSize(
      text, font: font, maxWidth: maxWidth,
      maximumLines: NativeTextPolicy.numberOfLines(
        overflow: text.overflow, maximum: text.maximumLines),
      asksWholeLine: asksWholeLine)
    let size = CGSize(
      width: measured.size.width.rounded(.up), height: measured.size.height.rounded(.up))
    return .init(size: size, fitsOnOneLine: measured.fitsOnOneLine)
  }

  /// The block TextKit lays `text` out in at `font`, within `maxWidth` and at most `maximumLines`
  /// lines (0 for no cap).
  private static func textLayoutSize(
    _ text: NativeSwiftTextSnapshot, font: NSFont, maxWidth: CGFloat, maximumLines: Int,
    asksWholeLine: Bool
  ) -> NativeMacTextSizes.Measurement {
    guard maxWidth > 0 else { return .init(size: .zero, fitsOnOneLine: false) }
    let storage = NSTextStorage(string: text.value, attributes: [.font: font])
    let manager = NSLayoutManager()
    let container = NSTextContainer(
      size: CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.maximumNumberOfLines = maximumLines
    container.lineBreakMode = lineBreakMode(overflow: text.overflow, maximumLines: 1)
    if maximumLines != 1, NativeTextPolicy.lineBreak(overflow: text.overflow) == .clip {
      container.lineBreakMode = .byWordWrapping
    }
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    let used = manager.usedRect(for: container)
    // A clipped line reports its room's width, to the last digits of a fraction, and TextKit does
    // not report head or middle dots.
    var isWhole =
      asksWholeLine && used.width.rounded(.up) < maxWidth
      // Two lines are at least this tall, and asking TextKit is not free.
      && used.height < 2 * font.pointSize
      && container.lineBreakMode != .byTruncatingHead
      && container.lineBreakMode != .byTruncatingMiddle
    if isWhole {
      var firstLine = NSRange()
      manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: &firstLine)
      // Asked in characters: counting glyphs would make those of the whole text.
      isWhole =
        NSMaxRange(manager.characterRange(forGlyphRange: firstLine, actualGlyphRange: nil))
        == storage.length
        && manager.truncatedGlyphRange(inLineFragmentForGlyphAt: 0).location == NSNotFound
    }
    return .init(
      size: CGSize(width: min(used.width, maxWidth), height: used.height), fitsOnOneLine: isWhole)
  }

  /// `font` at another point size, the rest of its description kept.
  private static func resized(_ font: NSFont, to size: CGFloat) -> NSFont {
    NSFont(descriptor: font.fontDescriptor, size: size) ?? font
  }

  /// The block an autosize candidate takes: TextKit breaks the lines, and the block is measured
  /// from them the way the reference's text layout reports one.
  ///
  /// Each line is as wide as its glyphs without the whitespace it ends at, as a wrapped Android
  /// line's width leaves out the space it broke after; TextKit's used rect keeps that space and,
  /// once a line is that wide, reports the whole container (`core_text_autosize_multiline`'s four
  /// lines are 198 wide in a 200 box, not 200). The height is the font's own line height per line,
  /// unrounded: TextKit rounds each line fragment up to a whole point, which turned down every
  /// half-point candidate (`core_text_autosize_min_clamped`'s two 14.5-point lines are 29, which
  /// fits 30, where TextKit's 15-point fragments made 30, which does not).
  private static func autosizeBlockSize(
    _ text: NativeSwiftTextSnapshot, font: NSFont, maxWidth: CGFloat, maximumLines: Int
  ) -> CGSize {
    guard maxWidth > 0 else { return .zero }
    let storage = NSTextStorage(string: text.value, attributes: [.font: font])
    let manager = NSLayoutManager()
    let container = NSTextContainer(
      size: CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.maximumNumberOfLines = maximumLines
    container.lineBreakMode = lineBreakMode(overflow: text.overflow, maximumLines: 1)
    if maximumLines != 1, NativeTextPolicy.lineBreak(overflow: text.overflow) == .clip {
      container.lineBreakMode = .byWordWrapping
    }
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    let characters = storage.string as NSString
    var lines = 0
    var width: CGFloat = 0
    manager.enumerateLineFragments(
      forGlyphRange: manager.glyphRange(for: container)
    ) { _, _, _, glyphRange, _ in
      lines += 1
      var characterRange = manager.characterRange(
        forGlyphRange: glyphRange, actualGlyphRange: nil)
      while characterRange.length > 0,
        let scalar = UnicodeScalar(
          characters.character(at: characterRange.location + characterRange.length - 1)),
        CharacterSet.whitespacesAndNewlines.contains(scalar)
      {
        characterRange.length -= 1
      }
      guard characterRange.length > 0 else { return }
      let visibleGlyphs = manager.glyphRange(
        forCharacterRange: characterRange, actualCharacterRange: nil)
      width = max(width, manager.boundingRect(forGlyphRange: visibleGlyphs, in: container).width)
    }
    let lineHeight = font.ascender - font.descender + font.leading
    return CGSize(width: min(width, maxWidth), height: CGFloat(lines) * lineHeight)
  }

  /// `CoreText` autosize within `available`: the font size `NativeSwiftTextAutosize.fontSize`
  /// chooses, testing each candidate with TextKit's own line breaking, and the block it takes.
  ///
  /// The candidate block is the declared `maxLines` of text, whatever the overflow, as the
  /// reference measures it; it fits when it is strictly shorter than the space. The size is not
  /// rounded: a half-point font lays out a half-point block, as `core_text_autosize_height_driven`
  /// records (23.5 in a 24-point box).
  private static func autosizedText(
    _ label: NSTextField, text: NativeSwiftTextSnapshot, autosize: NativeSwiftTextAutosize,
    available: CGSize
  ) -> MacAutosizedText? {
    guard let font = label.font else { return nil }
    let lineCap = text.maximumLines == Int.max ? 0 : text.maximumLines
    func block(_ size: Float) -> CGSize {
      autosizeBlockSize(
        text, font: resized(font, to: CGFloat(size)), maxWidth: available.width,
        maximumLines: lineCap)
    }
    let fontSize = autosize.fontSize { block($0).height < available.height }
    return MacAutosizedText(fontSize: CGFloat(fontSize), size: block(fontSize))
  }

  /// A layer paints its background no farther than its edge, so a background alone needs no mask,
  /// which makes drawing dearer.
  private var showsMoreThanItsBackground: Bool {
    !componentChildren.isEmpty || canvas != nil || !labels.isEmpty || !imageViews.isEmpty
      || inputView != nil
  }

  private func applyLayerStyle() {
    // A scrolled container's children are laid out against their content, which is larger than the
    // viewport by design, so the viewport has to clip them or the overflow paints outside it. A
    // marquee's text is wider than its box for the same reason. A clip in its place cuts at any
    // radius.
    layer?.masksToBounds =
      node.cornerRadius > 0 || (isCutInPlace && showsMoreThanItsBackground)
      || node.scrollDirection != nil || node.marquee != nil
    applyCornerRadius()
    layer?.backgroundColor =
      node.hasBackground ? NSColor(remoteComposeARGB: node.backgroundColor).cgColor : nil
    if let border = node.borderARGB, node.borderWidth > 0 {
      layer?.borderColor = NSColor(remoteComposeARGB: Int32(bitPattern: border)).cgColor
      layer?.borderWidth = CGFloat(node.borderWidth)
    } else {
      layer?.borderColor = nil
      layer?.borderWidth = 0
    }
  }

  private var isCutInPlace: Bool {
    node.roundedClip != .none && node.roundedClip != .misplaced
  }

  private func applyCornerRadius() {
    guard let layer else { return }
    // The bounds can change independently of the document snapshot.
    let radius = radius(cutting: bounds.size)
    if layer.cornerRadius != radius { layer.cornerRadius = radius }
  }

  /// The radius that cuts the corners of an area of `size`, as the UIKit player has it. A layer with
  /// a radius below 0 cuts at its edge: what does not cut in its place keeps that.
  private func radius(cutting size: CGSize) -> CGFloat {
    let requested = CGFloat(node.cornerRadius)
    guard requested > 0 else { return isCutInPlace ? 0 : requested }

    // A whole box keeps its radius in a document in dp, so that it is cut as before.
    let isInset = clipPlace.map { $0.box.size != size } ?? false
    let scaled = isInset ? requested * layoutContext.layoutUnitScale : requested
    return min(scaled, max(min(size.width, size.height) / 2, 0))
  }

  /// Whether the component keeps its place without being drawn. Not `alphaValue`, which a fade
  /// moves too.
  private var isInvisible: Bool {
    !ignoresOwnVisibility && node.visibility == NativeSwiftVisibility.invisible
  }

  /// Whether this component and every component around it are shown, in a tree that is installed.
  /// Found when VoiceOver asks: kept up to date, it would make every hiding dearer.
  var isDisplayed: Bool {
    var component = self
    while !component.isHidden, !component.isInvisible {
      guard let container = component.superview else { return false }
      // The view around the top component is the document.
      guard let parent = container as? NativeMacComponentView else { return true }
      component = parent
    }
    return false
  }

  /// The document's own visibility; containers (collapsible, flow, FitBox) override it during their
  /// layout. Written only when it changes, so an in-flight fade on this view is not reset.
  private func applyVisibility() {
    let hidden = node.visibility == NativeSwiftVisibility.gone
    if isHidden != hidden { isHidden = hidden }
    let alpha: CGFloat = node.visibility == NativeSwiftVisibility.invisible ? 0 : 1
    if alphaValue != alpha { alphaValue = alpha }
  }

  private static func canvasCommands(for node: NativeMacNode) -> [NativeMacDrawCommand] {
    let promotesImage = node.kind == .image
    return node.commands.filter { !(promotesImage && $0.kind == NativeSwiftDrawKind.bitmap) }
  }

  private static func labelTexts(for node: NativeMacNode) -> [NativeSwiftTextSnapshot] {
    guard node.kind == .text, let text = node.text else { return [] }
    return [text]
  }

  private static func imageItems(
    for node: NativeMacNode, images: [Int: NSImage]
  ) -> [(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float)] {
    guard node.kind == .image else { return [] }
    return node.commands.compactMap {
      command -> (image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float)? in
      guard command.kind == NativeSwiftDrawKind.bitmap, let draw = command.image,
        let image = images[draw.imageID]
      else { return nil }
      return (image, draw, command.alpha)
    }
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  /// Finds a document component without depending on the AppKit subview order, which also contains
  /// text, image and canvas helper views.
  func component(withID id: Int) -> NativeMacComponentView? {
    if node.componentId == id { return self }
    for child in componentChildren {
      if let match = child.component(withID: id) { return match }
    }
    return nil
  }

  /// - Parameters:
  ///   - parentPadding: the inset the parent placed this component against, which its reported
  ///     position takes back out, as `layoutTree` does: `POS_X`/`POS_Y` publish what the layout
  ///     manager assigned, and padding and offset are modifier translation.
  ///   - root: the view whose coordinates `POS_ROOT_X`/`POS_ROOT_Y` are in; the top component.
  ///   - parentShift: a moving container marquee's slide, which it adds to its children's frames
  ///     but the reference applies at paint time, so `POS_X` takes it back out as `layoutTree` does.
  func collectMeasuredSizes(
    of wanted: Set<Int>, into result: inout [Int: NativeSwiftMeasuredSize],
    inherited: CGSize? = nil, parentPadding: MacInsets = .zero, root: NSView? = nil,
    parentShift: CGFloat = 0
  ) {
    let root = root ?? self
    let measurable = area.size == .zero ? inherited : area.size
    if wanted.contains(node.componentID), let measurable {
      let rootOrigin = convert(CGPoint.zero, to: root)
      result[node.componentID] = NativeSwiftMeasuredSize(
        width: Float(measurable.width), height: Float(measurable.height),
        scroll: scrollMeasurement,
        position: NativeSwiftPoint(
          x: Float(placedFrame.origin.x - parentPadding.left - placedOffset.x - parentShift),
          y: Float(placedFrame.origin.y - parentPadding.top - placedOffset.y)),
        rootPosition: NativeSwiftPoint(x: Float(rootOrigin.x), y: Float(rootOrigin.y)))
    }
    // A structural wrapper carries no padding of its own; its children sit against the nearest
    // named ancestor's, as the tree dump reads them.
    let padding = node.componentKind.isEmpty ? parentPadding : insets
    let shift = node.marquee != nil && node.kind != .text ? marqueeOffset : 0
    for child in componentChildren {
      child.collectMeasuredSizes(
        of: wanted, into: &result, inherited: measurable, parentPadding: padding, root: root,
        parentShift: shift)
    }
  }

  /// The elements VoiceOver reaches in this subtree, in document order: promoted text and
  /// described images, and each semantic element. A node that merges, clears or derives its label
  /// from its descendants hides them behind its own element.
  func appendAccessibilityOrder(to elements: inout [Any], of document: NativeMacDocumentView) {
    // The *effective* state, not the document's field: a FitBox displays an alternative whose own
    // visibility modifier is GONE, and a displayed button has to be reachable by VoiceOver rather
    // than filtered out by the modifier the box deliberately ignored.
    guard !isHidden, !isInvisible, alphaValue > 0.01 else { return }
    if let semanticElement, publishesSemanticElement {
      if semanticElement.document !== document {
        semanticElement.setAccessibilityParent(document)
        semanticElement.document = document
      }
      elements.append(semanticElement)
    }
    if semanticDescriptor?.hidesDescendants == true { return }
    for label in labels where label.isAccessibilityElement() { elements.append(label) }
    for image in imageViews where image.isAccessibilityElement() { elements.append(image) }
    for child in componentChildren { child.appendAccessibilityOrder(to: &elements, of: document) }
  }

  /// The area this component's semantic element announces, in screen coordinates: its bounds, or
  /// for a flattened structural component, the union of what it lays out, clipped to its bounds.
  /// Resolved on every read so a scrolled ancestor or a moved window is always current.
  var semanticScreenFrame: NSRect {
    guard let window else { return .zero }
    let local = isStructural ? structuralSemanticBounds : area
    guard !local.isEmpty else { return .zero }
    return window.convertToScreen(convert(local, to: nil))
  }

  private var structuralSemanticBounds: NSRect {
    let rendered =
      flattenedLayoutItems
      .filter { !$0.isHidden && $0.alphaValue > 0.01 }
      .map { convert($0.area, from: $0) }
      .filter { !$0.isEmpty && !$0.isNull }
      .reduce(NSRect.null) { $0.union($1) }
    let clipped = rendered.intersection(area)
    return clipped.isNull ? .zero : clipped
  }

  /// Whether the document lists this component's semantic element.
  var publishesSemanticElement: Bool {
    guard let own = semanticDescriptor else { return false }
    // Merging only adds to what the component announces itself, so the subtree is read last.
    return NativeAppKitAccessibility.publishes(own.state) || hasSemanticLabel
      || NativeAppKitAccessibility.publishes(of: self)
  }

  /// Dispatches the same tap the pointer path does: this component's own, or, for a merging node
  /// whose action belongs to a descendant, that descendant's. False when there is none.
  func activateSemanticElement() -> Bool {
    guard let behavior = semanticBehavior, behavior.activatesTap else { return false }
    onGesture(behavior.componentID, .tap, nil)
    return true
  }

  private func installGestureRecognizers() {
    if node.supportedGestures.contains(.doubleTap) {
      let recognizer = NSClickGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
      recognizer.numberOfClicksRequired = 2
      recognizer.delegate = self
      addGestureRecognizer(recognizer)
      self.doubleClickRecognizer = recognizer
    }
    if node.supportedGestures.contains(.tap) {
      let recognizer = NSClickGestureRecognizer(target: self, action: #selector(handleTap(_:)))
      recognizer.delegate = self
      addGestureRecognizer(recognizer)
      tapRecognizer = recognizer
    }
    if node.supportedGestures.contains(.longPress) {
      let recognizer = NSPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
      recognizer.minimumPressDuration = 0.5
      recognizer.delegate = self
      addGestureRecognizer(recognizer)
    }
    let pointerGestures: Set<NativeSwiftGestureKind> = [.touchDown, .touchUp, .touchCancel]
    if node.supportedGestures.contains(where: pointerGestures.contains) {
      let recognizer = NSPressGestureRecognizer(
        target: self, action: #selector(handlePointerLifecycle(_:)))
      recognizer.minimumPressDuration = 0
      recognizer.allowableMovement = .greatestFiniteMagnitude
      recognizer.delegate = self
      addGestureRecognizer(recognizer)
    }
  }

  @objc private func handleTap(_ recognizer: NSClickGestureRecognizer) {
    guard recognizer.state == .ended else { return }
    onGesture(Int(node.componentId), .tap, pointerSample(recognizer))
  }

  func gestureRecognizer(
    _ gestureRecognizer: NSGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer
  ) -> Bool {
    !isClickPair(gestureRecognizer, otherGestureRecognizer)
  }

  func gestureRecognizer(
    _ gestureRecognizer: NSGestureRecognizer,
    shouldRequireFailureOf otherGestureRecognizer: NSGestureRecognizer
  ) -> Bool {
    gestureRecognizer === tapRecognizer && otherGestureRecognizer === doubleClickRecognizer
  }

  /// Declines a click a component inside this one takes: the innermost handler consumes it, as in
  /// the reference players. Recognizers on a view and its ancestors otherwise all see the event.
  /// A disabled component takes no click (`NativeSwiftDocumentSession.gesture`), so it leaves this
  /// one's alone. Raw touch handlers still see every press.
  func gestureRecognizer(
    _ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent
  ) -> Bool {
    guard let kind = clickKind(of: gestureRecognizer) else { return true }
    guard let superview else { return true }
    // The event reaches the view it hits and that view's ancestors, so only those can take it.
    var view = hitTest(superview.convert(event.locationInWindow, from: nil))
    while let current = view, current !== self {
      if let component = current as? NativeMacComponentView,
        component.semanticClickActionTypes.contains(kind),
        component.answersPress(kind, at: component.convert(event.locationInWindow, from: nil))
      {
        return false
      }
      view = current.superview
    }
    return true
  }

  /// The click gesture `recognizer` reports, or nil for the raw touch one.
  private func clickKind(of recognizer: NSGestureRecognizer) -> NativeSwiftGestureKind? {
    if recognizer === tapRecognizer { return .tap }
    if recognizer === doubleClickRecognizer { return .doubleTap }
    if let press = recognizer as? NSPressGestureRecognizer, press.minimumPressDuration > 0 {
      return .longPress
    }
    return nil
  }

  private func isClickPair(
    _ first: NSGestureRecognizer, _ second: NSGestureRecognizer
  ) -> Bool {
    (first === tapRecognizer && second === doubleClickRecognizer)
      || (first === doubleClickRecognizer && second === tapRecognizer)
  }

  @objc private func handleLongPress(_ recognizer: NSPressGestureRecognizer) {
    guard recognizer.state == .began else { return }
    onGesture(Int(node.componentId), .longPress, pointerSample(recognizer))
  }

  @objc private func handleDoubleTap(_ recognizer: NSClickGestureRecognizer) {
    guard recognizer.state == .ended else { return }
    onGesture(Int(node.componentId), .doubleTap, pointerSample(recognizer))
  }

  @objc private func handlePointerLifecycle(_ recognizer: NSPressGestureRecognizer) {
    let sample = pointerSample(recognizer)
    switch recognizer.state {
    case .began:
      if node.supportedGestures.contains(.touchDown) {
        onGesture(Int(node.componentId), .touchDown, sample)
      }
    case .ended:
      if node.supportedGestures.contains(.touchUp) {
        onGesture(Int(node.componentId), .touchUp, sample)
      }
    case .cancelled, .failed:
      if node.supportedGestures.contains(.touchCancel) {
        onGesture(Int(node.componentId), .touchCancel, sample)
      }
    default: break
    }
  }

  private func pointerSample(
    _ recognizer: NSGestureRecognizer, velocity: NSPoint = .zero
  ) -> NativeSwiftPointerSample {
    let point = recognizer.location(in: self)
    return NativeSwiftPointerSample(
      x: Float(point.x), y: Float(point.y), velocityX: Float(velocity.x),
      velocityY: Float(velocity.y))
  }

  /// `point`, in the superview's coordinates, in this view's own.
  private func pointInside(_ point: CGPoint) -> CGPoint {
    // AppKit's conversion is dearer through the bounds of a view that stands at its clip.
    if let box = clipPlace?.box, superview?.isFlipped == true {
      return CGPoint(x: point.x - box.minX, y: point.y - box.minY)
    }
    return superview.map { convert(point, from: $0) } ?? point
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    // `hitTest` is handed a point in the **superview's** coordinates, and the superview is not
    // always this view's own origin — the document view is flipped while the window's content view
    // is not, so an unconverted point lands mirrored, and a child at a non-zero frame origin lands
    // offset. Convert once, here, and hand the children a point in *this* view's coordinates, which
    // is what their own hit test expects.
    let local = pointInside(point)
    guard area.contains(local) || answersPress(nil, at: local), !isHidden, alphaValue > 0.01
    else { return nil }
    if childrenArePressed(at: local) {
      for child in childrenInPressOrder(by: { $0.node.zIndex }).reversed() {
        if let hit = child.hitTest(local) { return hit }
      }
    }
    return answersPress(nil, at: local) ? self : nil
  }

  /// The component whose `kind` handler a press at `point`, in the superview's coordinates, goes
  /// to: the topmost child that takes it, else this component when one of its own `kind` handlers
  /// answers there (`NativeSwiftPressRegion`). A component is entered where its box or any of its
  /// handlers' regions is, since an offset before a handler can carry it outside the box.
  func pressTarget(at point: CGPoint, for kind: NativeSwiftGestureKind) -> Int? {
    let local = pointInside(point)
    guard area.contains(local) || answersPress(nil, at: local), !isHidden, alphaValue > 0.01
    else { return nil }
    if childrenArePressed(at: local) {
      for child in childrenInPressOrder(by: { $0.node.zIndex }).reversed() {
        if let target = child.pressTarget(at: local, for: kind) { return target }
      }
    }
    return answersPress(kind, at: local) ? node.componentID : nil
  }

  /// Whether a handler of `kind` this component has, or any of its handlers when `kind` is nil,
  /// answers at `local`, a point in this view's coordinates. The regions are relative to the layout
  /// box, which this view's frame has moved by the placed offset.
  private func answersPress(_ kind: NativeSwiftGestureKind?, at local: CGPoint) -> Bool {
    let supported = node.supportedGestures
    guard !supported.isEmpty else { return false }
    let offset = placedOffset
    let scale =
      NativeLayoutEngine(context: layoutContext).usesCompositionalMeasure(layoutNode)
      ? layoutContext.layoutUnitScale : layoutContext.documentScale
    let x = Float(local.x + offset.x)
    let y = Float(local.y + offset.y)
    return node.pressRegions.contains { region in
      (kind.map { region.gesture == $0 } ?? true) && supported.contains(region.gesture)
        && region.contains(
          x: x, y: y, width: Float(area.width), height: Float(area.height),
          scale: Float(scale), chain: layoutChainFrames)
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    !node.supportedGestures.isEmpty
  }

  override func mouseDown(with event: NSEvent) {
    guard !node.supportedGestures.isEmpty else {
      super.mouseDown(with: event)
      return
    }
    // Gesture recognizers have already received the event; do not bubble it into an enclosing
    // NSHostingView where a drag or tap recognizer can steal the document interaction.
  }

  override func mouseUp(with event: NSEvent) {
    guard !node.supportedGestures.isEmpty else {
      super.mouseUp(with: event)
      return
    }
    // See mouseDown(with:).
  }

  /// Finds a scroll modifier geometrically. `point` is in the superview's coordinates, matching
  /// AppKit's hit-test convention; children receive this view's local point because this view is
  /// their superview.
  func scrollTarget(at point: CGPoint) -> NativeMacScrollTarget? {
    let local = pointInside(point)
    guard area.contains(local), !isHidden, alphaValue > 0.01 else { return nil }
    for child in componentChildren.reversed() {
      if let target = child.scrollTarget(at: local) { return target }
    }
    guard let positionID = node.scrollPositionID, let direction = node.scrollDirection else {
      return nil
    }
    // This layout's own measurement lets a drag move before the maximum is published, or when
    // nothing reads it; a larger value the document holds still wins.
    return NativeMacScrollTarget(
      componentID: node.componentID, positionID: positionID, direction: direction,
      offset: node.scrollOffset,
      maximum: max(node.scrollMaximum, scrollMeasurement?.maximumOffset ?? 0))
  }

  override func layout() {
    super.layout()
    if node.cornerRadius > 0 { applyCornerRadius() }
    // Rows, columns, flows, boxes, FitBoxes and the root: the shared engine decides, in document
    // units and left to right, and this view only writes the result onto its children. Arranged
    // first, because under measure version 5 it also says where this component's content box is.
    let arrangement =
      isStructural
      ? nil
      : NativeLayoutEngine(context: layoutContext).arrange(self, in: area)
    layoutContentFrame = arrangement?.contentFrame
    layoutChainFrames = arrangement?.chainFrames
    inputView?.frame = contentRect
    inputView?.refresh()
    canvas?.frame = area
    if !imageViews.isEmpty {
      let box = contentRect
      imageViews.forEach { $0.place(in: box) }
    }
    prepareStructuralChildren()
    if isStructural { return }
    if node.kind == .text {
      // `preferredSize` measures the label in the content box and adds the padding back, so the
      // label is placed in that same box rather than at the bounds' origin.
      let content = contentRect
      if node.text?.autosize != nil, let label = labels.first, let font = label.font {
        // The size chosen for the space whose block fills this content box; searching afresh with
        // the box itself only when none was measured.
        let chosen =
          textSizes?.autosizedTexts.values.min {
            abs($0.size.width - content.width) + abs($0.size.height - content.height)
              < abs($1.size.width - content.width) + abs($1.size.height - content.height)
          }
          ?? node.text.flatMap { text in
            text.autosize.flatMap {
              Self.autosizedText(label, text: text, autosize: $0, available: content.size)
            }
          }
        if let chosen, font.pointSize != chosen.fontSize {
          label.font = Self.resized(font, to: chosen.fontSize)
        }
      }
      for label in labels {
        // The field draws its text inset by its cell's padding, so it is widened by that much
        // either side and the glyphs start where the measured box does.
        let inset = Self.labelInset
        let measured =
          node.text.map { text in
            // A marquee or an empty text is laid out once a layout, so it keeps nothing.
            node.marquee != nil || text.value.isEmpty
              ? Self.measuredText(
                label, text: text, maxWidth: content.width, asksWholeLine: false
              ).size.height
              : keptTextSizes().height(of: label, text: text, within: content.width) {
                Self.measuredText(label, text: text, maxWidth: $0, asksWholeLine: true)
              }
          }
          ?? label.intrinsicContentSize.height
        // An autosized block is sized with unrounded line heights (`autosizeBlockSize`) and TextKit
        // rounds each line up, so clamping a block of several lines to the box would drop its last
        // line. One line is never dropped, and growing its field would move it down.
        // TextKit's rounded single line can stand a few points taller than the font's own line,
        // so a block counts as several lines only past one and a half of them.
        let lineHeight = label.font.map { $0.ascender - $0.descender + $0.leading } ?? 0
        let keepsEveryLine =
          node.text?.autosize != nil && lineHeight > 0 && measured > lineHeight * 1.5
        // The field grows only by TextKit's rounding of the lines that fit the box, never to lines
        // past them: a block clipped to `maxLines` would otherwise paint its overflow below the box.
        let fittingLines = keepsEveryLine ? max(floor(content.height / lineHeight + 0.001), 1) : 0
        let height =
          keepsEveryLine
          ? min(measured, max(content.height, fittingLines * ceil(lineHeight)))
          : min(measured, content.height)
        if let marquee = node.marquee {
          // A marquee measures its content unbounded along x and slides it under the component's
          // clip, by the distance the content and its spacing overrun the box
          // (`applyAndroidXMarquee`). AppKit points are the document's dp, so density is 1.
          let natural = Self.unboundedWidth(of: label)
          let overflow = Float(natural + CGFloat(marquee.spacing) - content.width)
          setMarquee(
            offset: CGFloat(
              marquee.offset(
                overflowDistance: max(overflow, 0), density: 1,
                elapsedSeconds: documentView?.marqueeElapsedSeconds ?? 0)),
            moves: marquee.moves(overflowDistance: overflow, density: 1))
          label.frame = NSRect(
            x: content.minX + marqueeOffset - inset, y: content.minY,
            width: max(content.width, natural) + inset * 2, height: height)
        } else {
          setMarquee(offset: 0, moves: false)
          label.frame = NSRect(
            x: content.minX - inset, y: content.minY, width: content.width + inset * 2,
            height: height)
        }
      }
    }
    if let arrangement { apply(arrangement, in: documentView) }
    applyContainerMarquee()
  }

  /// A marquee on anything but text: the children are measured unbounded along x, the way
  /// `applyAndroidXMarquee` measures its content, and every child slides by the overflow under the
  /// component's clip. A canvas or image has no content wider than its box, so it stays still.
  private func applyContainerMarquee() {
    guard node.kind != .text else { return }
    guard let marquee = node.marquee, !componentChildren.isEmpty else {
      setMarquee(offset: 0, moves: false)
      return
    }
    // The engine laid the children out unbounded along x (`NativeLayoutNode.contentAxis`), so
    // their frames already reach as far as the content does; this is how far that, plus the
    // spacing, runs past the box.
    let content = contentRect
    let shown = componentChildren.filter { !$0.isHidden }
    let reach = shown.map(\.placedFrame.maxX).max() ?? content.minX
    let natural = reach - content.minX
    let overflow = Float(natural + CGFloat(marquee.spacing) - content.width)
    let offset = CGFloat(
      marquee.offset(
        overflowDistance: max(overflow, 0), density: 1,
        elapsedSeconds: documentView?.marqueeElapsedSeconds ?? 0))
    setMarquee(offset: offset, moves: marquee.moves(overflowDistance: overflow, density: 1))
    guard offset != 0 else { return }
    for child in componentChildren { child.placedFrame.origin.x += offset }
  }

  /// Records where the marquee is and whether it can move, telling the document view when the
  /// latter changes: frames are requested only while some marquee overflows and can sweep.
  private func setMarquee(offset: CGFloat, moves: Bool) {
    marqueeOffset = offset
    guard marqueeMoves != moves else { return }
    marqueeMoves = moves
    documentView?.marqueeDemandChanged()
  }

  /// Whether this component or any below it has a marquee that moves.
  var hasMovingMarquee: Bool {
    marqueeMoves || componentChildren.contains { $0.hasMovingMarquee }
  }

  private func keptTextSizes() -> NativeMacTextSizes {
    let kept = textSizes ?? NativeMacTextSizes()
    textSizes = kept
    return kept
  }

  // MARK: NativeLayoutItem

  var layoutChildren: [NativeMacComponentView] { componentChildren }

  /// What this view draws itself, for the engine's text and image measurements. This renderer has
  /// no host custom views, so a custom component measures as nothing.
  func layoutContentSize(fitting available: CGSize) -> CGSize {
    switch node.kind {
    case .text:
      guard let label = labels.first, let text = node.text else { return .zero }
      // A marquee's text is one unbroken line however narrow the box: the overflow scrolls rather
      // than wrapping, so it is measured unbounded and the box takes what fits.
      if node.marquee != nil {
        return CGSize(
          width: min(Self.unboundedWidth(of: label), available.width),
          height: Self.lineHeight(of: label))
      }
      if let autosize = text.autosize {
        guard
          let chosen = Self.autosizedText(
            label, text: text, autosize: autosize, available: available)
        else { return .zero }
        keptTextSizes().autosizedTexts[MacAvailableSpace(available)] = chosen
        return chosen.size
      }
      if text.value.isEmpty {
        return Self.measuredText(
          label, text: text, maxWidth: available.width, asksWholeLine: false
        ).size
      }
      return keptTextSizes().size(of: label, text: text, within: available.width) {
        Self.measuredText(label, text: text, maxWidth: $0, asksWholeLine: true)
      }
    case .image:
      return imageViews.first?.image.size ?? .zero
    default:
      return .zero
    }
  }

  /// Writes an arrangement the engine produced for this container onto its children.
  private func apply(
    _ arrangement: NativeLayoutArrangement<NativeMacComponentView>,
    in document: NativeMacDocumentView?
  ) {
    scrollMeasurement = arrangement.scrollMeasurement
    for change in arrangement.visibilityChanges {
      if change.isCompositional, let document {
        let node = change.item.node
        document.recordLayoutVisibility(
          componentID: node.componentID, isDisplayed: !change.isHidden,
          isOverriddenGone: change.isOverriddenGone, spec: node.animationSpec,
          specID: node.animationSpecID)
      }
      if change.item.isHidden != change.isHidden { change.item.isHidden = change.isHidden }
      if change.resetsAlpha, change.item.alphaValue != 1 { change.item.alphaValue = 1 }
      if change.isFitBoxAlternative { change.item.ignoresOwnVisibility = true }
    }
    if let containerIsHidden = arrangement.containerIsHidden { isHidden = containerIsHidden }
    guard leftOut != nil || holdsLeftOut else {
      for placement in arrangement.placements { placement.item.placedFrame = placement.frame }
      return
    }
    for placement in arrangement.placements {
      let item = placement.item
      var place = placement.frame
      // What a structural child holds stands in that child, which covers this component.
      if let leftOut, (item.superview as? NativeMacComponentView)?.isStructural != true {
        place = place.offsetBy(dx: leftOut.frame.minX, dy: leftOut.frame.minY)
      }
      item.place(at: place, in: document)
    }
  }

  /// Gives this component `frame`. A left out box, which AppKit never lays out, also arranges its
  /// children, or only moves them while it keeps its size and would place them as before.
  private func place(at frame: CGRect, in document: NativeMacDocumentView?) {
    guard let leftOut else {
      // A view at its clip follows its paddings also when its box stays.
      if clipPlace != nil || self.frame != frame { placedFrame = frame }
      return
    }
    let engine = NativeLayoutEngine(context: layoutContext)
    let bounds = CGRect(origin: .zero, size: frame.size)
    let measurement = engine.committedMeasurement(of: self, in: bounds)
    let last = leftOut.arrangedFrom
    leftOut.arrangedFrom = measurement
    let lastFrame = leftOut.frame
    leftOut.frame = frame
    if let last, lastFrame.size == frame.size, Self.placesTheSame(last, measurement) {
      // A new measurement takes the move down with it, so that each child is written once.
      if last !== measurement {
        keepPlace(measuredAs: measurement, in: document)
      } else if lastFrame.origin != frame.origin {
        standChild()
      }
      return
    }
    let arrangement = engine.arrangeCompositional(self, in: bounds, from: measurement)
    layoutContentFrame = arrangement.contentFrame
    prepareStructuralChildren()
    if componentChildren.first?.isStructural == true {
      leftOut.child = .wrapper
    } else if !arrangement.placements.isEmpty, let origin = measurement.children.first?.origin {
      leftOut.child = .measured(at: origin)
    } else {
      standChild()
    }
    apply(arrangement, in: document)
  }

  private static func placesTheSame(
    _ old: NativeCompositionalMeasurement, _ new: NativeCompositionalMeasurement
  ) -> Bool {
    old === new
      || old.contentFrame == new.contentFrame
        && old.children.elementsEqual(new.children) {
          $0.origin == $1.origin && $0.size == $1.size && $0.isGone == $1.isGone
        }
  }

  /// The one child of this left out box stays; if it is left out too, it looks at what the new
  /// measurement asks of it.
  private func keepPlace(
    measuredAs measurement: NativeCompositionalMeasurement, in document: NativeMacDocumentView?
  ) {
    guard let child = componentChildren.first else { return }
    // First the key, from which a child that is left out finds its own measurement.
    if child.isStructural {
      // What it holds was measured too, and keeps its place in it.
      for (item, state) in zip(child.flattenedLayoutItems, measurement.children) {
        if let key = state.key { item.layoutCache.committed = key }
      }
    } else if let key = measurement.children.first?.key {
      child.layoutCache.committed = key
    }
    // A box that may be left out is never gone: a visibility keeps its view.
    if child.leftOut != nil, let origin = childStand(of: child) {
      child.place(at: CGRect(origin: origin, size: child.placedFrame.size), in: document)
    } else {
      standChild()
    }
  }

  /// Where the one child of this left out box stands in the view around it. Worked out from the
  /// box's own place each time: a sum of moves would gather their rounding.
  private func childStand(of child: NativeMacComponentView) -> CGPoint? {
    guard let leftOut else { return nil }

    let box = leftOut.frame.origin
    let origin: CGPoint
    switch leftOut.child {
    case .wrapper: return box
    case .measured(let place): origin = place
    }
    let offset = child.placedOffset
    let content = layoutContentFrame?.origin ?? .zero
    // In the order in which a placement is worked out, so that both round alike.
    return CGPoint(
      x: box.x + (content.x + origin.x + offset.x), y: box.y + (content.y + origin.y + offset.y))
  }

  private func standChild() {
    guard let child = componentChildren.first, let origin = childStand(of: child) else { return }
    child.stand(at: origin)
  }

  /// Moves this component as it is, without a look at its size or its measurement.
  private func stand(at origin: CGPoint) {
    guard let leftOut else {
      if clipPlace != nil {
        placedFrame.origin = origin
      } else if frame.origin != origin {
        setFrameOrigin(origin)
      }
      return
    }
    leftOut.frame.origin = origin
    standChild()
  }

  private var isStructural: Bool {
    NativeLayoutEngine.isStructural(layoutNode)
  }
  /// What the last layout measured of this scroll; nil for a component that does not scroll.
  private(set) var scrollMeasurement: NativeSwiftScrollMeasurement?
  private var flattenedLayoutItems: [NativeMacComponentView] {
    NativeLayoutEngine.flattenedLayoutItems(of: self)
  }
  private func prepareStructuralChildren() {
    componentChildren.forEach { child in
      if child.isStructural {
        child.placedFrame = area
        child.prepareStructuralChildren()
      }
    }
  }
  /// This component's padding, which the tree dump takes back out of its children's positions
  /// (§2.7: padding is modifier translation, not the layout manager's assignment).
  var insets: MacInsets {
    if let content = layoutContentFrame {
      return MacInsets(
        top: content.minY, left: content.minX, bottom: area.height - content.maxY,
        right: area.width - content.maxX)
    }
    return MacInsets(
      top: CGFloat(node.paddingTop), left: CGFloat(node.paddingLeft),
      bottom: CGFloat(node.paddingBottom), right: CGFloat(node.paddingRight))
  }
  /// Where measure version 5's modifier chain put this component's content, from its last layout;
  /// nil under an earlier version, where the content box is the bounds less the padding.
  private var layoutContentFrame: CGRect?
  /// Where each element of measure version 5's modifier chain sat at the last layout, for the press
  /// regions; nil under an earlier version, where the padding insets place them.
  private var layoutChainFrames: NativeSwiftChainFrames?
  private var contentRect: CGRect {
    CGRect(
      x: insets.left, y: insets.top, width: max(area.width - insets.left - insets.right, 0),
      height: max(area.height - insets.top - insets.bottom, 0))
  }

  private static func makeLabel(
    _ text: NativeSwiftTextSnapshot, fontNames: [Int: String], conformanceFontName: String?
  ) -> NSTextField {
    let label = NSTextField(labelWithString: text.value)
    label.drawsBackground = false
    label.isSelectable = false
    configure(label, text: text, fontNames: fontNames, conformanceFontName: conformanceFontName)
    return label
  }

  /// A label's point size. A dp-typed literal (`sizeIsDensityTyped`) resolves at `densityScale`,
  /// the scale the host lays dp-typed padding out at: 1 normally, since AppKit points are this
  /// player's dp, and the capture density for a conformance capture of a DP document.
  private static func fontSize(of text: NativeSwiftTextSnapshot, densityScale: CGFloat) -> CGFloat
  {
    max(CGFloat(text.size) * (text.sizeIsDensityTyped ? densityScale : 1), 1)
  }

  /// Everything a label takes from its text snapshot, for a new label and an updated one alike.
  /// Each property is written only when it differs, so an unchanged label is not redisplayed.
  private static func configure(
    _ label: NSTextField, text: NativeSwiftTextSnapshot, fontNames: [Int: String],
    conformanceFontName: String?, densityScale: CGFloat = 1
  ) {
    if !NativeRedrawEquality.same(label.stringValue, text.value) {
      label.stringValue = text.value
    }
    let size = fontSize(of: text, densityScale: densityScale)
    let weight = NativeSystemFontWeight.nearest(cssWeight: CGFloat(text.weight))
    var font = NSFont.systemFont(ofSize: size, weight: weight)
    if let name = conformanceFontName ?? fontNames[text.familyID],
      let downloaded = NSFont(name: name, size: size)
    {
      font = downloaded
    }
    if text.style == NativeSwiftFontStyle.italic,
      let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) as NSFont?
    {
      font = italic
    }
    // Last, so a `wght` the document sets overrides the run's weight on a variable face.
    if !text.fontSettings.isEmpty {
      let applied = RemoteComposeFontSettings.descriptor(
        font.fontDescriptor as CTFontDescriptor,
        applyingAxes: NativeSwiftFontSettings.axes(text.fontSettings).map {
          (tag: $0.tag, value: CGFloat($0.value))
        },
        features: NativeSwiftFontSettings.features(text.fontSettings).map {
          (tag: $0.tag, value: $0.value)
        })
      font = NSFont(descriptor: applied as NSFontDescriptor, size: size) ?? font
    }
    if label.font != font { label.font = font }
    let textColor = NSColor(remoteComposeARGB: Int32(bitPattern: text.colorARGB))
    if label.textColor != textColor { label.textColor = textColor }
    // The same line count the component is measured with (`measuredText`), so the field paints
    // every line it was given room for: a multi-line clip or visible layout is not capped.
    let maximumLines = NativeTextPolicy.numberOfLines(
      overflow: text.overflow, maximum: text.maximumLines)
    if label.maximumNumberOfLines != maximumLines {
      label.maximumNumberOfLines = maximumLines
    }
    let lineBreakMode = Self.lineBreakMode(
      overflow: text.overflow, maximumLines: text.maximumLines)
    if label.lineBreakMode != lineBreakMode { label.lineBreakMode = lineBreakMode }
    // A truncating mode makes the field one line; several lines with an ellipsis wrap instead and
    // truncate only the last one they show.
    let truncatesLast =
      text.maximumLines > 1 && NativeTextPolicy.lineBreak(overflow: text.overflow) != .clip
      && NativeTextPolicy.lineBreak(overflow: text.overflow) != .wordWrap
    if label.cell?.truncatesLastVisibleLine != truncatesLast {
      label.cell?.truncatesLastVisibleLine = truncatesLast
    }
    let alignment = Self.alignment(
      text.alignment, direction: label.userInterfaceLayoutDirection)
    if label.alignment != alignment { label.alignment = alignment }
  }

  /// The shared `NativeTextPolicy` alignment, so AppKit and UIKit resolve start/end, RTL and the
  /// explicit values identically.
  private static func alignment(
    _ value: NativeSwiftTextAlignment, direction: NSUserInterfaceLayoutDirection
  ) -> NSTextAlignment {
    switch NativeTextPolicy.alignment(
      value: value, justified: false,
      direction: direction == .rightToLeft ? .rightToLeft : .leftToRight
    ) {
    case .left: return .left
    case .right: return .right
    case .center: return .center
    case .justified: return .justified
    }
  }

  /// The shared `NativeTextPolicy` line break. An `NSTextField` only wraps under a wrapping mode,
  /// so a multi-line clipped label wraps and is clipped by its frame rather than being cut to one
  /// line by `.byClipping`.
  private static func lineBreakMode(overflow: Int, maximumLines: Int) -> NSLineBreakMode {
    switch NativeTextPolicy.lineBreak(overflow: overflow) {
    case .clip: return maximumLines > 1 ? .byWordWrapping : .byClipping
    case .wordWrap: return .byWordWrapping
    case .tail: return maximumLines > 1 ? .byWordWrapping : .byTruncatingTail
    case .head: return maximumLines > 1 ? .byWordWrapping : .byTruncatingHead
    case .middle: return maximumLines > 1 ? .byWordWrapping : .byTruncatingMiddle
    }
  }
}

/// The reviewed AppKit performance contract. Budgets travel with the report so a CI artifact can be
/// judged without rerunning it; the timings are order-of-magnitude ceilings rather than a tuning
/// gate, because a hosted runner's clock is noisy.
struct NativeAppKitEvidenceReport: Codable {
  struct Metrics: Codable {
    let medianDecodeMilliseconds: Double
    let medianBuildMilliseconds: Double
    let medianCaptureMilliseconds: Double
    let medianSteadyFrameMilliseconds: Double
    let medianFeedArrivalMilliseconds: Double
    let feedCardCount: Int
    let viewCount: Int
    let labelCount: Int
    let controlCount: Int
    let residentByteGrowth: Int64
  }

  struct Budgets: Codable {
    var decodeMilliseconds: Double = 100
    var buildMilliseconds: Double = 250
    var captureMilliseconds: Double = 250
    // A drawn AppKit frame, not a resolved snapshot: the renderer reconciles its component tree,
    // lays it out and draws it every frame, so this ceiling is one 30Hz frame rather than the
    // core's 8ms.
    var steadyFrameMilliseconds: Double = 33
    var maximumViewCount: Int = 500
    var minimumLabelCount: Int = 1
    var residentByteGrowth: Int64 = 64 * 1024 * 1024
  }

  let schemaVersion: Int
  let sourceRevision: String
  let fixture: String
  let iterations: Int
  let frames: Int
  let metrics: Metrics
  let budgets: Budgets
  let overBudget: [String]
  let passed: Bool

  init(
    fixture: String, iterations: Int, frames: Int, minimumLabelCount: Int = 1, metrics: Metrics
  ) {
    var budgets = Budgets()
    budgets.minimumLabelCount = minimumLabelCount
    var failures: [String] = []
    if metrics.medianDecodeMilliseconds > budgets.decodeMilliseconds { failures.append("decode") }
    if metrics.medianBuildMilliseconds > budgets.buildMilliseconds { failures.append("build") }
    if metrics.medianCaptureMilliseconds > budgets.captureMilliseconds {
      failures.append("capture")
    }
    if metrics.medianSteadyFrameMilliseconds > budgets.steadyFrameMilliseconds {
      failures.append("steadyFrame")
    }
    if metrics.viewCount > budgets.maximumViewCount { failures.append("viewCount") }
    if metrics.labelCount < budgets.minimumLabelCount { failures.append("labelCount") }
    if metrics.residentByteGrowth > budgets.residentByteGrowth { failures.append("resident") }
    schemaVersion = 1
    sourceRevision = ProcessInfo.processInfo.environment["RC_SOURCE_REVISION"] ?? "unknown"
    self.fixture = fixture
    self.iterations = iterations
    self.frames = frames
    self.metrics = metrics
    self.budgets = budgets
    overBudget = failures
    passed = failures.isEmpty
  }
}

private func nativeAppKitContainsText(_ node: NativeSwiftNodeSnapshot) -> Bool {
  if node.text != nil { return true }
  return node.children.contains(where: nativeAppKitContainsText)
}

private func nativeAppKitMilliseconds(since start: TimeInterval) -> Double {
  (ProcessInfo.processInfo.systemUptime - start) * 1000
}

private func nativeAppKitMedian(_ samples: [Double]) -> Double {
  guard !samples.isEmpty else { return 0 }
  let sorted = samples.sorted()
  return sorted[sorted.count / 2]
}

@MainActor
private func nativeAppKitCount(
  _ view: NSView, views: inout Int, labels: inout Int, controls: inout Int
) {
  views += 1
  if view is NSTextField { labels += 1 }
  if view is NSControl, !(view is NSTextField) { controls += 1 }
  for subview in view.subviews {
    nativeAppKitCount(subview, views: &views, labels: &labels, controls: &controls)
  }
}

private func nativeAppKitResidentBytes() -> UInt64 {
  var information = task_vm_info_data_t()
  var count = mach_msg_type_number_t(
    MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
  let result = withUnsafeMutablePointer(to: &information) { pointer in
    pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  return result == KERN_SUCCESS ? UInt64(information.phys_footprint) : 0
}


/// The system wall clock for a document that reads a calendar or time-of-day variable.
///
/// The AppKit host plays in real time, so it publishes the real instant; a test or a capture that
/// needs a frozen clock supplies its own `NativeSwiftWallClock` instead.
private func nativeSystemWallClock() -> NativeSwiftWallClock {
  let date = Date()
  return NativeSwiftWallClock(
    epochMillis: Int64((date.timeIntervalSince1970 * 1000).rounded()),
    offsetSeconds: TimeZone.current.secondsFromGMT(for: date), timeZone: .current)
}
#endif
