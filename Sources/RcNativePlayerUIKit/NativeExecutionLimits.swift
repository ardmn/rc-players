import CoreGraphics
import Foundation
#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// Work limits applied before a native frame reaches UIKit or Core Graphics.
public struct RemoteComposeNativeExecutionLimits: Equatable, Sendable {
  public var maximumDocumentBytes: Int
  public var maximumNodeCount: Int
  public var maximumNestingDepth: Int
  public var maximumDrawCommandCount: Int
  public var maximumPathElementCount: Int
  /// The UTF-8 bytes of text one frame may lay out: a document's string at each text showing it
  /// and once for a canvas's draws, a host's once and at most `longestDocumentTextBytes`.
  public var maximumTextBytes: Int
  /// The largest view or canvas side. The document's own size over it is refused; the UIKit
  /// player clamps a resolved exact width or height to it instead (`layoutDimension`).
  public var maximumCanvasDimension: Double
  /// The largest coordinate magnitude: resolved layout values, and on UIKit draw coordinates, are
  /// clamped to it rather than refusing the frame; a transform's operands and angles are not.
  public var maximumCoordinateMagnitude: Double
  public var maximumFrameWork: Int

  public init(
    maximumDocumentBytes: Int = 16 * 1024 * 1024,
    maximumNodeCount: Int = 20_000,
    maximumNestingDepth: Int = 256,
    maximumDrawCommandCount: Int = 50_000,
    maximumPathElementCount: Int = 100_000,
    maximumTextBytes: Int = 4 * longestDocumentTextBytes,
    maximumCanvasDimension: Double = 16_384,
    maximumCoordinateMagnitude: Double = 1_000_000,
    maximumFrameWork: Int = 200_000
  ) {
    self.maximumDocumentBytes = maximumDocumentBytes
    self.maximumNodeCount = maximumNodeCount
    self.maximumNestingDepth = maximumNestingDepth
    self.maximumDrawCommandCount = maximumDrawCommandCount
    self.maximumPathElementCount = maximumPathElementCount
    self.maximumTextBytes = maximumTextBytes
    self.maximumCanvasDimension = maximumCanvasDimension
    self.maximumCoordinateMagnitude = maximumCoordinateMagnitude
    self.maximumFrameWork = maximumFrameWork
  }

  public static let `default` = RemoteComposeNativeExecutionLimits()

  /// The longest UTF-8 text a document can make itself: a `TextMerge` result of at most 16K UTF-16
  /// units (TextMerge.java:41), 3 bytes each. Any longer string is a host's.
  public static let longestDocumentTextBytes = 3 * 16 * 1024

  /// The most work one place showing a host's string costs, so the document, which chooses how
  /// often it is shown, gets about 48 places a frame (the corpus's headphone card uses 17).
  public static let hostStringPlacementWork = 4 * 1024

  /// A resolved layout float (padding, spacing, offset, constraint, z-index) as UIKit can take it:
  /// NaN reads 0, as Java's `(int)` cast in AndroidX reads it; the rest is held to the coordinate
  /// limit.
  func layoutCoordinate(_ resolved: Float) -> CGFloat {
    resolved.isNaN ? 0 : Self.clamped(CGFloat(resolved), to: maximumCoordinateMagnitude)
  }

  /// An exact width or height held to ±`maximumCanvasDimension`, NaN as 0; a parent clamps it
  /// further, as AndroidX's `BaseModernMeasurePolicy.measure` does. Any other type keeps NaN,
  /// which a fill reads as a bare `fillMaxWidth()`.
  func layoutDimension(_ resolved: Float, type: Int) -> CGFloat {
    switch type {
    case NativeSwiftDimensionType.exact, NativeSwiftDimensionType.exactDp:
      return resolved.isNaN ? 0 : Self.clamped(CGFloat(resolved), to: maximumCanvasDimension)
    default:
      return resolved.isNaN
        ? .nan : Self.clamped(CGFloat(resolved), to: maximumCoordinateMagnitude)
    }
  }

  /// A draw command's float within ±`maximumCoordinateMagnitude`; NaN is kept, as some commands
  /// carry it as a sentinel (`unsetValueIndices`).
  func drawCoordinate(_ coordinate: Float) -> CGFloat {
    coordinate.isNaN ? .nan : Self.clamped(CGFloat(coordinate), to: maximumCoordinateMagnitude)
  }

  /// A draw command's values as UIKit draws them: coordinates through `drawCoordinate`, and a
  /// transform's operands and an arc's angles as they are, since clamping one changes the drawing.
  func drawValues(of command: NativeSwiftDrawCommandSnapshot) -> [CGFloat] {
    switch command.kind {
    case NativeSwiftDrawKind.matrixTranslate, NativeSwiftDrawKind.matrixScale,
      NativeSwiftDrawKind.matrixRotate, NativeSwiftDrawKind.matrixSkew,
      NativeSwiftDrawKind.matrixFromPath:
      return command.values.map { CGFloat($0) }
    case NativeSwiftDrawKind.arc, NativeSwiftDrawKind.sector:
      return command.values.enumerated().map { index, operand in
        Self.arcAngleIndices.contains(index) ? CGFloat(operand) : drawCoordinate(operand)
      }
    default:
      return command.values.map(drawCoordinate)
    }
  }

  /// `DrawArc` and `DrawSector`'s start and sweep angles, in degrees, after the oval's four
  /// edges (`[left, top, right, bottom, startAngle, sweepAngle]`).
  private static let arcAngleIndices = 4...5

  /// Whether a draw command's geometry, paint and path are all finite: Skia draws nothing for a
  /// non-finite shape (`SkCanvas::quickReject`). Only a stroke reads the stroke width, and
  /// `DrawLine` is always one (`Canvas.drawLine` ignores the paint's style).
  func isDrawable(_ command: NativeSwiftDrawCommandSnapshot) -> Bool {
    let geometryIsFinite = command.geometryValues.allSatisfy(\.isFinite)
    let readsStrokeWidth = command.isStroke || command.kind == NativeSwiftDrawKind.line
    let strokeIsFinite = !readsStrokeWidth || command.strokeWidth.isFinite
    let paintIsFinite = strokeIsFinite && command.alpha.isFinite
    return geometryIsFinite && paintIsFinite
      && command.path.allSatisfy { $0.values.allSatisfy(\.isFinite) }
  }

  private static func clamped(_ coordinate: CGFloat, to bound: Double) -> CGFloat {
    min(max(coordinate, -CGFloat(bound)), CGFloat(bound))
  }
}

public enum RemoteComposeNativeLimitError: Error, Equatable, LocalizedError, Sendable {
  case invalidLimits
  case documentTooLarge(actual: Int, maximum: Int)
  case tooManyNodes(actual: Int, maximum: Int)
  case nestingTooDeep(actual: Int, maximum: Int)
  case tooManyDrawCommands(actual: Int, maximum: Int)
  case tooManyPathElements(actual: Int, maximum: Int)
  case textTooLong(actual: Int, maximum: Int)
  case invalidCanvasDimension(actual: Double)
  case canvasTooLarge(actual: Double, maximum: Double)
  /// Not thrown: a non-finite canvas size is `invalidCanvasDimension`, and a resolved value is
  /// normalised or dropped. Kept as public API.
  case nonFiniteValue(componentID: Int, field: String)
  /// Not thrown: resolved coordinates are clamped to `maximumCoordinateMagnitude`. Kept as public
  /// API.
  case coordinateTooLarge(componentID: Int, field: String, actual: Double, maximum: Double)
  /// Not thrown: every resolved width and height renders. Kept as public API.
  case invalidDimensionValue(componentID: Int, field: String, actual: Double)
  /// Not thrown. Kept as public API.
  case invalidGradientStop(componentID: Int, actual: Double)
  case frameWorkExceeded(actual: Int, maximum: Int)

  public var errorDescription: String? {
    switch self {
    case .invalidLimits: return "Native execution limits must be finite and positive"
    case .documentTooLarge(let actual, let maximum):
      return "Document is \(actual) bytes; the native limit is \(maximum)"
    case .tooManyNodes(let actual, let maximum):
      return "Native frame contains \(actual) nodes; the limit is \(maximum)"
    case .nestingTooDeep(let actual, let maximum):
      return "Native frame nesting is \(actual) levels; the limit is \(maximum)"
    case .tooManyDrawCommands(let actual, let maximum):
      return "Native frame contains \(actual) draw commands; the limit is \(maximum)"
    case .tooManyPathElements(let actual, let maximum):
      return "Native frame contains \(actual) path elements; the limit is \(maximum)"
    case .textTooLong(let actual, let maximum):
      return "Native frame text is \(actual) UTF-8 bytes; the limit is \(maximum)"
    case .invalidCanvasDimension(let actual):
      return "Native canvas dimension must be finite and positive; got \(actual)"
    case .canvasTooLarge(let actual, let maximum):
      return "Native canvas dimension is \(actual); the limit is \(maximum)"
    case .nonFiniteValue(let componentID, let field):
      return "Component \(componentID) has a non-finite \(field) value"
    case .coordinateTooLarge(let componentID, let field, let actual, let maximum):
      return "Component \(componentID) has \(field)=\(actual); the magnitude limit is \(maximum)"
    case .invalidDimensionValue(let componentID, let field, let actual):
      return "Component \(componentID) has invalid \(field)=\(actual)"
    case .invalidGradientStop(let componentID, let actual):
      return "Component \(componentID) has gradient stop \(actual); stops must be between 0 and 1"
    case .frameWorkExceeded(let actual, let maximum):
      return "Native frame requires \(actual) work units; the limit is \(maximum)"
    }
  }
}

struct NativeFrameBudget: Equatable, Sendable {
  private(set) var nodes = 0
  private(set) var drawCommands = 0
  private(set) var pathElements = 0
  private(set) var textBytes = 0
  private(set) var work = 0
  /// The frame's host strings (`NativeSwiftDocumentSnapshot.hostStrings`), then each string longer
  /// than a document can make, as the frame meets it: each is charged once in `textBytes`.
  private var onceChargedStrings: NativeOnceChargedStrings
  /// The `onceChargedStrings` counted in `textBytes` so far.
  private var countedOnceChargedStrings: Set<NativeOnceChargedStrings.Position> = []
  /// The document strings a canvas has drawn this frame, each charged once.
  private var drawnDocumentStrings: Set<String> = []

  init(hostStrings: [String] = []) {
    onceChargedStrings = NativeOnceChargedStrings(hostStrings)
  }

  static func validate(_ limits: RemoteComposeNativeExecutionLimits) throws {
    guard
      limits.maximumDocumentBytes > 0,
      limits.maximumNodeCount > 0,
      limits.maximumNestingDepth > 0,
      limits.maximumDrawCommandCount > 0,
      limits.maximumPathElementCount > 0,
      limits.maximumTextBytes > 0,
      limits.maximumCanvasDimension.isFinite,
      limits.maximumCanvasDimension > 0,
      limits.maximumCoordinateMagnitude.isFinite,
      limits.maximumCoordinateMagnitude > 0,
      limits.maximumFrameWork > 0
    else { throw RemoteComposeNativeLimitError.invalidLimits }
  }

  mutating func recordNode(
    depth: Int, limits: RemoteComposeNativeExecutionLimits
  ) throws {
    nodes += 1
    work += 1
    guard nodes <= limits.maximumNodeCount else {
      throw RemoteComposeNativeLimitError.tooManyNodes(
        actual: nodes, maximum: limits.maximumNodeCount)
    }
    guard depth <= limits.maximumNestingDepth else {
      throw RemoteComposeNativeLimitError.nestingTooDeep(
        actual: depth, maximum: limits.maximumNestingDepth)
    }
    try validateWork(limits)
  }

  mutating func recordCommand(
    pathElementCount: Int, additionalWork: Int = 0, strings: [String?] = [],
    limits: RemoteComposeNativeExecutionLimits
  ) throws {
    drawCommands += 1
    pathElements += pathElementCount
    work += 1 + pathElementCount + additionalWork
    guard drawCommands <= limits.maximumDrawCommandCount else {
      throw RemoteComposeNativeLimitError.tooManyDrawCommands(
        actual: drawCommands, maximum: limits.maximumDrawCommandCount)
    }
    guard pathElements <= limits.maximumPathElementCount else {
      throw RemoteComposeNativeLimitError.tooManyPathElements(
        actual: pathElements, maximum: limits.maximumPathElementCount)
    }
    try recordStrings(strings, limits: limits)
    try validateWork(limits)
  }

  /// A canvas text draw: a host's string costs what a text node's does at every draw, a
  /// document's its bytes once a frame, as AndroidX draws a document's label any number of times.
  mutating func recordCanvasText(
    _ text: String?, limits: RemoteComposeNativeExecutionLimits
  ) throws {
    guard let text else { return }

    let isHostString =
      text.utf8.count > RemoteComposeNativeExecutionLimits.longestDocumentTextBytes
      || onceChargedStrings.position(of: text) != nil
    if isHostString || drawnDocumentStrings.insert(text).inserted {
      try recordStrings([text], limits: limits)
    }
  }

  mutating func recordStrings(
    _ strings: [String?], limits: RemoteComposeNativeExecutionLimits
  ) throws {
    let longest = RemoteComposeNativeExecutionLimits.longestDocumentTextBytes
    var addedBytes = 0
    var addedWork = 0
    // The strings of one place (a node's text and the accessibility copies of it) lay out once.
    var onceChargedAtThisPlace: Set<NativeOnceChargedStrings.Position> = []
    for string in strings.compactMap({ $0 }) {
      let bytes = string.utf8.count
      let onceChargedPosition =
        onceChargedStrings.position(of: string)
        ?? (bytes > longest ? onceChargedStrings.insert(string) : nil)
      // A host's string counts once in the text and bounded work per place.
      if let onceChargedPosition {
        if countedOnceChargedStrings.insert(onceChargedPosition).inserted {
          addedBytes += min(bytes, longest)
        }
        if onceChargedAtThisPlace.insert(onceChargedPosition).inserted {
          addedWork += min(bytes, RemoteComposeNativeExecutionLimits.hostStringPlacementWork)
        }
      } else {
        addedBytes += bytes
        addedWork += bytes
      }
    }
    textBytes += addedBytes
    work += addedWork
    guard textBytes <= limits.maximumTextBytes else {
      throw RemoteComposeNativeLimitError.textTooLong(
        actual: textBytes, maximum: limits.maximumTextBytes)
    }
    try validateWork(limits)
  }

  mutating func recordEvent(
    additionalWork: Int = 0, strings: [String?] = [],
    limits: RemoteComposeNativeExecutionLimits
  ) throws {
    work += 1 + additionalWork
    try recordStrings(strings, limits: limits)
    try validateWork(limits)
  }

  mutating func recordWork(
    _ additionalWork: Int, limits: RemoteComposeNativeExecutionLimits
  ) throws {
    work += additionalWork
    try validateWork(limits)
  }

  func validateCanvasDimensions(
    _ values: [Double], limits: RemoteComposeNativeExecutionLimits
  ) throws {
    for value in values {
      guard value.isFinite else {
        throw RemoteComposeNativeLimitError.invalidCanvasDimension(actual: value)
      }
      guard value >= 0, value <= limits.maximumCanvasDimension else {
        throw RemoteComposeNativeLimitError.canvasTooLarge(
          actual: value, maximum: limits.maximumCanvasDimension)
      }
    }
  }

  func validateDocumentDimensions(
    _ values: [Double], limits: RemoteComposeNativeExecutionLimits
  ) throws {
    for value in values {
      guard value.isFinite, value > 0 else {
        throw RemoteComposeNativeLimitError.invalidCanvasDimension(actual: value)
      }
    }
    try validateCanvasDimensions(values, limits: limits)
  }

  private func validateWork(_ limits: RemoteComposeNativeExecutionLimits) throws {
    guard work <= limits.maximumFrameWork else {
      throw RemoteComposeNativeLimitError.frameWorkExceeded(
        actual: work, maximum: limits.maximumFrameWork)
    }
  }
}

/// Strings a frame charges once, found without hashing: `==` (O(1) for copies of one string) on
/// equal UTF-8 lengths only, so `é` and `e` + U+0301 never match and separate copies read in full.
struct NativeOnceChargedStrings: Equatable, Sendable {
  struct Position: Hashable, Sendable {
    let utf8Length: Int
    let index: Int
  }

  private var stringsByUTF8Length: [Int: [String]] = [:]

  init(_ strings: [String]) {
    for string in strings { insert(string) }
  }

  func position(of string: String) -> Position? {
    let utf8Length = string.utf8.count
    return stringsByUTF8Length[utf8Length]?.firstIndex(of: string).map {
      Position(utf8Length: utf8Length, index: $0)
    }
  }

  @discardableResult
  mutating func insert(_ string: String) -> Position {
    let utf8Length = string.utf8.count
    let index = stringsByUTF8Length[utf8Length, default: []].count
    stringsByUTF8Length[utf8Length, default: []].append(string)
    return Position(utf8Length: utf8Length, index: index)
  }
}
