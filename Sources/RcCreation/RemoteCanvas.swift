import Foundation
import RcWireOperations

/// A point, in points from a canvas's top-leading corner.
public struct RemotePoint: Hashable, Sendable {
  public var x: RemoteFloat
  public var y: RemoteFloat

  public init(x: RemoteFloat, y: RemoteFloat) {
    self.x = x
    self.y = y
  }

  public static let zero = RemotePoint(x: 0, y: 0)
}

/// A size, in points.
public struct RemoteSize: Hashable, Sendable {
  public var width: RemoteFloat
  public var height: RemoteFloat

  public init(width: RemoteFloat, height: RemoteFloat) {
    self.width = width
    self.height = height
  }
}

/// A rectangle, in points.
public struct RemoteRect: Hashable, Sendable {
  public var origin: RemotePoint
  public var size: RemoteSize

  public init(origin: RemotePoint, size: RemoteSize) {
    self.origin = origin
    self.size = size
  }

  public init(x: RemoteFloat, y: RemoteFloat, width: RemoteFloat, height: RemoteFloat) {
    self.init(origin: RemotePoint(x: x, y: y), size: RemoteSize(width: width, height: height))
  }

  public var center: RemotePoint {
    RemotePoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
  }
}

/// A canvas's size, as its layout gives it while the document plays.
public struct RemoteCanvasSize: Hashable, Sendable {
  public let width: RemoteFloat
  public let height: RemoteFloat

  public var center: RemotePoint { RemotePoint(x: width / 2, y: height / 2) }

  /// The whole canvas.
  public var bounds: RemoteRect {
    RemoteRect(origin: .zero, size: RemoteSize(width: width, height: height))
  }
}

/// A geometric angle expressed in radians or degrees.
public struct RemoteAngle: Comparable, Codable, Hashable, Sendable {
  private static let degreesPerHalfTurn: Double = 180

  public var radians: Double

  public var degrees: Double {
    get { radians * (Self.degreesPerHalfTurn / .pi) }
    set { radians = newValue * (.pi / Self.degreesPerHalfTurn) }
  }

  var drawingDegrees: Double {
    let degrees = self.degrees
    guard abs(degrees) > 360, radians.isFinite else { return degrees }
    // Keep the geometric rotation when many full turns would lose precision in the wire Float.
    return atan2(sin(radians), cos(radians)) * (Self.degreesPerHalfTurn / .pi)
  }

  public static var zero: Self { Self() }

  public init() { self.init(radians: 0) }
  public init(radians: Double) { self.radians = radians }
  public init(degrees: Double) { self.init(radians: degrees * (.pi / Self.degreesPerHalfTurn)) }

  public static func radians(_ value: Double) -> Self { Self(radians: value) }
  public static func degrees(_ value: Double) -> Self { Self(degrees: value) }

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.radians < rhs.radians }

  public init(from decoder: any Decoder) throws {
    radians = try decoder.singleValueContainer().decode(Double.self)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(radians)
  }
}

/// How a stroke ends, as `CGLineCap`.
public enum RemoteLineCap: Hashable, Sendable {
  case butt, round, square

  var wire: Int32 {
    switch self {
    case .butt: PaintConstants.capButt
    case .round: PaintConstants.capRound
    case .square: PaintConstants.capSquare
    }
  }
}

/// How a stroke turns a corner, as `CGLineJoin`.
public enum RemoteLineJoin: Hashable, Sendable {
  case miter, round, bevel

  var wire: Int32 {
    switch self {
    case .miter: PaintConstants.joinMiter
    case .round: PaintConstants.joinRound
    case .bevel: PaintConstants.joinBevel
    }
  }
}

/// Something a ``RemoteGraphicsContext`` fills or strokes.
public struct RemoteDrawShape: Hashable, Sendable {
  enum Kind: Hashable, Sendable {
    case rect(RemoteRect)
    case roundedRect(RemoteRect, cornerRadius: Double)
    case ellipse(RemoteRect)
    case circle(center: RemotePoint, radius: RemoteFloat)
    case line(from: RemotePoint, to: RemotePoint)
    case path(RemotePath)
    case arc(center: RemotePoint, radius: RemoteFloat, startAngle: RemoteFloat, sweep: RemoteFloat)
  }

  let kind: Kind

  public static func rect(_ rect: RemoteRect) -> RemoteDrawShape {
    RemoteDrawShape(kind: .rect(rect))
  }

  public static func roundedRect(_ rect: RemoteRect, cornerRadius: Double) -> RemoteDrawShape {
    RemoteDrawShape(kind: .roundedRect(rect, cornerRadius: cornerRadius))
  }

  public static func ellipse(in rect: RemoteRect) -> RemoteDrawShape {
    RemoteDrawShape(kind: .ellipse(rect))
  }

  public static func circle(center: RemotePoint, radius: RemoteFloat) -> RemoteDrawShape {
    RemoteDrawShape(kind: .circle(center: center, radius: radius))
  }

  /// Part of a circle's outline: from `startAngle` degrees (0 at three o'clock, increasing
  /// clockwise) through `sweep` degrees. Both may be live: a gauge's sweep follows its value.
  public static func arc(
    center: RemotePoint, radius: RemoteFloat, startAngle: RemoteFloat, sweep: RemoteFloat
  ) -> RemoteDrawShape {
    RemoteDrawShape(
      kind: .arc(center: center, radius: radius, startAngle: startAngle, sweep: sweep))
  }

  /// A vector path, in the canvas's points.
  public static func path(_ path: RemotePath) -> RemoteDrawShape {
    RemoteDrawShape(kind: .path(path))
  }

  /// A segment; it has no area, so only ``RemoteGraphicsContext/stroke(_:with:lineWidth:lineCap:lineJoin:)``
  /// draws it.
  public static func line(from start: RemotePoint, to end: RemotePoint) -> RemoteDrawShape {
    RemoteDrawShape(kind: .line(from: start, to: end))
  }
}

/// What a ``RemoteCanvas`` draws, as SwiftUI's `GraphicsContext` takes it.
public struct RemoteGraphicsContext: Sendable {
  enum Style: Hashable, Sendable {
    case fill
    case stroke(lineWidth: Double, cap: RemoteLineCap, join: RemoteLineJoin)
  }

  final class DrawingState: Sendable {
    enum Change: Sendable {
      case translate(x: RemoteFloat, y: RemoteFloat)
      case scale(x: RemoteFloat, y: RemoteFloat)
      case rotate(RemoteAngle)
      case clip(RemotePath)

      var readsCanvasSize: Bool {
        switch self {
        case .translate(let x, let y), .scale(let x, let y): x.readsCanvasSize || y.readsCanvasSize
        case .rotate, .clip: false
        }
      }
    }

    let change: Change
    let previous: DrawingState?
    let depth: Int
    let readsCanvasSize: Bool

    init(_ change: Change, previous: DrawingState?) {
      self.change = change
      self.previous = previous
      depth = (previous?.depth ?? 0) + 1
      readsCanvasSize = change.readsCanvasSize || previous?.readsCanvasSize == true
    }

    func commonAncestor(with other: DrawingState?) -> DrawingState? {
      guard let other else { return nil }
      var first: DrawingState? = self
      var second: DrawingState? = other
      while let state = first, state.depth > other.depth { first = state.previous }
      while let state = second, state.depth > depth { second = state.previous }
      while first !== second {
        first = first?.previous
        second = second?.previous
      }
      return first
    }
  }

  struct Command: Sendable {
    let shape: RemoteDrawShape
    let color: RemoteColor
    let style: Style
    let state: DrawingState?

    init(shape: RemoteDrawShape, color: RemoteColor, style: Style, state: DrawingState? = nil) {
      self.shape = shape
      self.color = color
      self.style = style
      self.state = state
    }

    var readsCanvasSize: Bool {
      if state?.readsCanvasSize == true { return true }
      let values: [RemoteFloat]
      switch shape.kind {
      case .rect(let rect), .roundedRect(let rect, _), .ellipse(let rect):
        values = [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height]
      case .circle(let center, let radius): values = [center.x, center.y, radius]
      case .line(let start, let end): values = [start.x, start.y, end.x, end.y]
      case .path: values = []
      case .arc(let center, let radius, let startAngle, let sweep):
        values = [center.x, center.y, radius, startAngle, sweep]
      }
      return values.contains { $0.readsCanvasSize }
    }
  }

  // SwiftUI-style context copies share the authoring recording and keep their own drawing state.
  // The lock protects reads and writes when a Sendable context copy crosses an executor.
  private final class Recording: @unchecked Sendable {
    private let lock = NSLock()
    private var commands: [Command] = []

    func append(_ command: Command) {
      lock.withLock { commands.append(command) }
    }

    var snapshot: [Command] { lock.withLock { commands } }
  }

  private let recording: Recording?
  private var localCommands: [Command] = []
  private var state: DrawingState?

  init(sharesDraws: Bool) {
    recording = sharesDraws ? Recording() : nil
  }

  var commands: [Command] { recording?.snapshot ?? localCommands }

  private mutating func append(_ command: Command) {
    if let recording {
      recording.append(command)
    } else {
      localCommands.append(command)
    }
  }

  /// Translates subsequent drawing, in points from the current origin.
  public mutating func translateBy(x: RemoteFloat, y: RemoteFloat) {
    state = DrawingState(.translate(x: x, y: y), previous: state)
  }

  @_disfavoredOverload
  public mutating func translateBy(x: CGFloat, y: CGFloat) {
    translateBy(x: RemoteFloat(Double(x)), y: RemoteFloat(Double(y)))
  }

  /// Scales subsequent drawing about the current origin.
  public mutating func scaleBy(x: RemoteFloat, y: RemoteFloat) {
    state = DrawingState(.scale(x: x, y: y), previous: state)
  }

  @_disfavoredOverload
  public mutating func scaleBy(x: CGFloat, y: CGFloat) {
    scaleBy(x: RemoteFloat(Double(x)), y: RemoteFloat(Double(y)))
  }

  /// Rotates subsequent drawing about the current origin.
  public mutating func rotate(by angle: RemoteAngle) {
    state = DrawingState(.rotate(angle), previous: state)
  }

  /// Intersects the current clip with `path` using the non-zero winding rule.
  public mutating func clip(to path: RemotePath) {
    state = DrawingState(.clip(path), previous: state)
  }

  private func fillCommand(_ shape: RemoteDrawShape, color: RemoteColor) -> Command {
    Command(shape: shape, color: color, style: .fill, state: state)
  }

  private func strokeCommand(
    _ shape: RemoteDrawShape, color: RemoteColor, lineWidth: Double,
    lineCap: RemoteLineCap, lineJoin: RemoteLineJoin
  ) -> Command {
    Command(
      shape: shape, color: color,
      style: .stroke(lineWidth: lineWidth, cap: lineCap, join: lineJoin),
      state: state)
  }

  // The SwiftUI facade always receives a context from the shared-recording Canvas initializer.
  package func recordSharedFill(_ shape: RemoteDrawShape, color: RemoteColor) {
    recording?.append(fillCommand(shape, color: color))
  }

  package func recordSharedStroke(
    _ shape: RemoteDrawShape, color: RemoteColor, lineWidth: Double,
    lineCap: RemoteLineCap, lineJoin: RemoteLineJoin
  ) {
    recording?.append(
      strokeCommand(shape, color: color, lineWidth: lineWidth, lineCap: lineCap, lineJoin: lineJoin)
    )
  }

  public mutating func fill(_ shape: RemoteDrawShape, with color: RemoteColor) {
    append(fillCommand(shape, color: color))
  }

  public mutating func stroke(
    _ shape: RemoteDrawShape, with color: RemoteColor, lineWidth: Double = 1,
    lineCap: RemoteLineCap = .butt, lineJoin: RemoteLineJoin = .miter
  ) {
    append(
      strokeCommand(shape, color: color, lineWidth: lineWidth, lineCap: lineCap, lineJoin: lineJoin)
    )
  }
}

/// Drawing, as SwiftUI's `Canvas`: the closure runs once, while the document is written, and
/// records what to draw; the player draws it, at the size the layout gives the canvas.
///
/// ```swift
/// RemoteCanvas { context, size in
///   context.fill(.circle(center: size.center, radius: 20), with: .hex(0x3D5AFE))
///   context.stroke(.circle(center: size.center, radius: 12), with: .white, lineWidth: 3)
/// }
/// .frame(width: 40, height: 40)
/// ```
///
/// `size` is live: coordinates built from it follow the canvas as it resizes. A canvas fills the
/// space it is offered on any axis its frame does not fix.
public struct RemoteCanvas: RemoteView, RemotePrimitive {
  public typealias Body = Never

  let commands: [RemoteGraphicsContext.Command]

  public init(_ draw: (inout RemoteGraphicsContext, RemoteCanvasSize) -> Void) {
    self.init(sharesDraws: false, draw)
  }

  package init(
    sharesDraws: Bool, _ draw: (inout RemoteGraphicsContext, RemoteCanvasSize) -> Void
  ) {
    var context = RemoteGraphicsContext(sharesDraws: sharesDraws)
    draw(
      &context,
      RemoteCanvasSize(
        width: RemoteFloat(node: .canvasSize(.width)),
        height: RemoteFloat(node: .canvasSize(.height))))
    commands = context.commands
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeCanvas(commands)
  }
}
