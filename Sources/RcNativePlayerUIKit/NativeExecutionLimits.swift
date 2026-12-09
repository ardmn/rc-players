import Foundation

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// Validated, immutable limits for native document execution.
public struct RemoteComposeNativeExecutionLimits: Equatable, Sendable {
  /// Encoded document size in bytes, checked before decoding.
  public let maximumDocumentBytes: Int
  /// Total number of nodes visited while preparing a frame.
  public let maximumNodeCount: Int
  /// Maximum node depth, with the document root at depth 1.
  public let maximumNestingDepth: Int
  /// Total number of drawing commands in a frame.
  public let maximumDrawCommandCount: Int
  /// Total number of path elements across the frame's drawing commands.
  public let maximumPathElementCount: Int
  /// Text budget in UTF-8 bytes per frame. Document text is charged at each placement.
  /// Host strings are charged once per distinct value, up to `longestDocumentTextBytes` each.
  /// The same accounting applies to strings longer than `longestDocumentTextBytes`.
  public let maximumTextBytes: Int
  /// Largest allowed document canvas width or height. UIKit also checks explicit layout sizes.
  public let maximumCanvasDimension: Double
  /// Largest allowed absolute value for checked coordinates and other geometry values.
  public let maximumCoordinateMagnitude: Double
  /// Work units per frame. Nodes, draw commands, path elements and events each add a base unit.
  /// Operations may add more units, including for text at each placement.
  public let maximumFrameWork: Int

  @usableFromInline
  enum Defaults {
    @usableFromInline static let maximumDocumentBytes = 16_777_216  // 16 MiB
    @usableFromInline static let maximumNodeCount: Int = 20_000
    @usableFromInline static let maximumNestingDepth: Int = 256
    @usableFromInline static let maximumDrawCommandCount: Int = 50_000
    @usableFromInline static let maximumPathElementCount: Int = 100_000
    @usableFromInline static let maximumTextBytes: Int =
      4 * RemoteComposeNativeExecutionLimits.longestDocumentTextBytes
    @usableFromInline static let maximumCanvasDimension: Double = 16_384
    @usableFromInline static let maximumCoordinateMagnitude: Double = 1_000_000
    @usableFromInline static let maximumFrameWork: Int = 200_000
  }

  /// The standard native execution limits.
  public init() {
    self.init(
      uncheckedDocumentBytes: Defaults.maximumDocumentBytes,
      maximumNodeCount: Defaults.maximumNodeCount,
      maximumNestingDepth: Defaults.maximumNestingDepth,
      maximumDrawCommandCount: Defaults.maximumDrawCommandCount,
      maximumPathElementCount: Defaults.maximumPathElementCount,
      maximumTextBytes: Defaults.maximumTextBytes,
      maximumCanvasDimension: Defaults.maximumCanvasDimension,
      maximumCoordinateMagnitude: Defaults.maximumCoordinateMagnitude,
      maximumFrameWork: Defaults.maximumFrameWork)
  }

  /// Creates limits with custom thresholds. Throws `invalidLimits` for nonpositive or nonfinite values.
  public init(
    maximumDocumentBytes: Int = Defaults.maximumDocumentBytes,
    maximumNodeCount: Int = Defaults.maximumNodeCount,
    maximumNestingDepth: Int = Defaults.maximumNestingDepth,
    maximumDrawCommandCount: Int = Defaults.maximumDrawCommandCount,
    maximumPathElementCount: Int = Defaults.maximumPathElementCount,
    maximumTextBytes: Int = Defaults.maximumTextBytes,
    maximumCanvasDimension: Double = Defaults.maximumCanvasDimension,
    maximumCoordinateMagnitude: Double = Defaults.maximumCoordinateMagnitude,
    maximumFrameWork: Int = Defaults.maximumFrameWork
  ) throws {
    guard
      maximumDocumentBytes > 0,
      maximumNodeCount > 0,
      maximumNestingDepth > 0,
      maximumDrawCommandCount > 0,
      maximumPathElementCount > 0,
      maximumTextBytes > 0,
      maximumCanvasDimension.isFinite,
      maximumCanvasDimension > 0,
      maximumCoordinateMagnitude.isFinite,
      maximumCoordinateMagnitude > 0,
      maximumFrameWork > 0
    else { throw RemoteComposeNativeLimitError.invalidLimits }
    self.init(
      uncheckedDocumentBytes: maximumDocumentBytes,
      maximumNodeCount: maximumNodeCount,
      maximumNestingDepth: maximumNestingDepth,
      maximumDrawCommandCount: maximumDrawCommandCount,
      maximumPathElementCount: maximumPathElementCount,
      maximumTextBytes: maximumTextBytes,
      maximumCanvasDimension: maximumCanvasDimension,
      maximumCoordinateMagnitude: maximumCoordinateMagnitude,
      maximumFrameWork: maximumFrameWork)
  }

  /// Returns a validated copy with the supplied thresholds. Omitted or `nil` values keep the
  /// corresponding thresholds from this instance. Throws `invalidLimits` for invalid overrides.
  public func copy(
    maximumDocumentBytes: Int? = nil,
    maximumNodeCount: Int? = nil,
    maximumNestingDepth: Int? = nil,
    maximumDrawCommandCount: Int? = nil,
    maximumPathElementCount: Int? = nil,
    maximumTextBytes: Int? = nil,
    maximumCanvasDimension: Double? = nil,
    maximumCoordinateMagnitude: Double? = nil,
    maximumFrameWork: Int? = nil
  ) throws -> Self {
    try Self(
      maximumDocumentBytes: maximumDocumentBytes ?? self.maximumDocumentBytes,
      maximumNodeCount: maximumNodeCount ?? self.maximumNodeCount,
      maximumNestingDepth: maximumNestingDepth ?? self.maximumNestingDepth,
      maximumDrawCommandCount: maximumDrawCommandCount ?? self.maximumDrawCommandCount,
      maximumPathElementCount: maximumPathElementCount ?? self.maximumPathElementCount,
      maximumTextBytes: maximumTextBytes ?? self.maximumTextBytes,
      maximumCanvasDimension: maximumCanvasDimension ?? self.maximumCanvasDimension,
      maximumCoordinateMagnitude: maximumCoordinateMagnitude ?? self.maximumCoordinateMagnitude,
      maximumFrameWork: maximumFrameWork ?? self.maximumFrameWork)
  }

  private init(
    uncheckedDocumentBytes maximumDocumentBytes: Int,
    maximumNodeCount: Int,
    maximumNestingDepth: Int,
    maximumDrawCommandCount: Int,
    maximumPathElementCount: Int,
    maximumTextBytes: Int,
    maximumCanvasDimension: Double,
    maximumCoordinateMagnitude: Double,
    maximumFrameWork: Int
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

  /// The longest UTF-8 text a document can make itself: a `TextMerge` result of at most 16K UTF-16
  /// units (TextMerge.java:41), 3 bytes each. Longer strings are charged as host strings.
  public static let longestDocumentTextBytes = 3 * 16 * 1024

  /// Maximum work units charged for one host-string placement. Each UTF-8 byte adds one unit up to
  /// this cap. Repeating the string at another placement adds work again.
  public static let hostStringPlacementWork = 4_096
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
  case nonFiniteValue(componentID: Int, field: String)
  case coordinateTooLarge(componentID: Int, field: String, actual: Double, maximum: Double)
  case invalidDimensionValue(componentID: Int, field: String, actual: Double)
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

/// A draw command as a host keeps it, read for what `NativeFrameBudget` charged for it.
protocol NativeAccountedDrawCommand {
  var pathElementCount: Int { get }
  var text: String? { get }
}

extension NativeSwiftDrawCommandSnapshot: NativeAccountedDrawCommand {
  var pathElementCount: Int { path.count }
}

struct NativeFrameBudget: Equatable, Sendable {
  static let paintField = "paint"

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

  init(hostStrings: [String] = []) {
    onceChargedStrings = NativeOnceChargedStrings(hostStrings)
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

  /// A paint-only refinement with the same command, path, and typeset-string cost can validate
  /// the changed coordinates against the already-accounted frame.
  func validatePaintGeometry(
    _ commands: [NativeSwiftDrawCommandSnapshot], componentID: Int,
    limits: RemoteComposeNativeExecutionLimits
  ) throws {
    for command in commands {
      for coordinate in command.geometryValues {
        try validateNumber(Double(coordinate), componentID: componentID, field: "draw", limits: limits)
      }
      try validateNumber(
        Double(command.strokeWidth), componentID: componentID, field: Self.paintField, limits: limits)
      try validateNumber(
        Double(command.alpha), componentID: componentID, field: Self.paintField, limits: limits)
      if command.kind == NativeSwiftDrawKind.textOnCircle {
        try validateNumber(
          Double(command.textSize), componentID: componentID, field: Self.paintField, limits: limits)
      }
      for element in command.path {
        for coordinate in element.values {
          try validateNumber(Double(coordinate), componentID: componentID, field: "path", limits: limits)
        }
      }
    }
  }

  /// True when `next` spends the text budget and work `previous` spent in this accounted frame:
  /// document text costs its UTF-8 length at each placement, so a string of the same length costs
  /// the same; a host or longer string, charged once per frame, only when it is the same string.
  func chargesTheSame(_ previous: String?, as next: String?) -> Bool {
    guard let previous, let next, chargesAtEachPlacement(previous), chargesAtEachPlacement(next)
    else { return NativeRedrawEquality.same(previous, next) }

    return previous.utf8.count == next.utf8.count
  }

  /// Whether `next` spends what `previous`, the commands this frame accounted, spent: then
  /// replacing them needs no new accounting.
  func chargesTheSame(
    _ previous: [some NativeAccountedDrawCommand], as next: [NativeSwiftDrawCommandSnapshot]
  ) -> Bool {
    guard previous.count == next.count else { return false }

    return zip(previous, next).allSatisfy { previous, next in
      previous.pathElementCount == next.path.count
        && (next.kind != NativeSwiftDrawKind.textOnCircle
          || chargesTheSame(previous.text, as: next.text))
    }
  }

  /// Whether `recordStrings` charges `string` in full at each placement rather than once a frame.
  private func chargesAtEachPlacement(_ string: String) -> Bool {
    !Self.chargesOnce(
      utf8Count: string.utf8.count, onceChargedPosition: onceChargedStrings.position(of: string))
  }

  /// Whether a string of `utf8Count` bytes is charged once a frame rather than at each placement:
  /// a host string (found at `onceChargedPosition`) or one longer than any document text.
  private static func chargesOnce(
    utf8Count: Int, onceChargedPosition: NativeOnceChargedStrings.Position?
  ) -> Bool {
    onceChargedPosition != nil
      || utf8Count > RemoteComposeNativeExecutionLimits.longestDocumentTextBytes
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
  }

  mutating func recordStrings(
    _ strings: [String?], limits: RemoteComposeNativeExecutionLimits
  ) throws {
    let longest = RemoteComposeNativeExecutionLimits.longestDocumentTextBytes
    var addedBytes = 0
    var addedWork = 0
    // The strings of one place (a node's text and the accessibility copies of it) lay out once.
    var onceChargedAtThisPlace: Set<NativeOnceChargedStrings.Position> = []
    for case let string? in strings {
      let bytes = string.utf8.count
      let knownPosition = onceChargedStrings.position(of: string)
      let onceChargedPosition: NativeOnceChargedStrings.Position? =
        if Self.chargesOnce(utf8Count: bytes, onceChargedPosition: knownPosition) {
          knownPosition ?? onceChargedStrings.insert(string)
        } else {
          nil
        }
      // A host's string counts once in the text and bounded work per place.
      if let onceChargedPosition {
        if countedOnceChargedStrings.insert(onceChargedPosition).inserted {
          addedBytes += min(bytes, longest)
        }
        if strings.count == 1 || onceChargedAtThisPlace.insert(onceChargedPosition).inserted {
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
  }

  mutating func recordWork(
    _ additionalWork: Int, limits: RemoteComposeNativeExecutionLimits
  ) throws {
    work += additionalWork
    try validateWork(limits)
  }

  func validateNumbers(
    _ values: [Double], componentID: Int, field: String,
    limits: RemoteComposeNativeExecutionLimits
  ) throws {
    for value in values {
      try validateNumber(value, componentID: componentID, field: field, limits: limits)
    }
  }

  private func validateNumber(
    _ value: Double, componentID: Int, field: String, limits: RemoteComposeNativeExecutionLimits
  ) throws {
    guard value.isFinite else {
      throw RemoteComposeNativeLimitError.nonFiniteValue(
        componentID: componentID, field: field)
    }
    guard abs(value) <= limits.maximumCoordinateMagnitude else {
      throw RemoteComposeNativeLimitError.coordinateTooLarge(
        componentID: componentID, field: field, actual: value,
        maximum: limits.maximumCoordinateMagnitude)
    }
  }

  func validateFinite(_ values: [Double], componentID: Int, field: String) throws {
    for value in values where !value.isFinite {
      throw RemoteComposeNativeLimitError.nonFiniteValue(
        componentID: componentID, field: field)
    }
  }

  func validateGradientStops(_ values: [Double], componentID: Int) throws {
    try validateFinite(values, componentID: componentID, field: "gradient stop")
    for value in values where !(0...1).contains(value) {
      throw RemoteComposeNativeLimitError.invalidGradientStop(
        componentID: componentID, actual: value)
    }
  }

  func validateCanvasDimensions(
    _ values: [Double], limits: RemoteComposeNativeExecutionLimits
  ) throws {
    for value in values {
      guard value.isFinite else {
        throw RemoteComposeNativeLimitError.nonFiniteValue(componentID: 0, field: "canvas")
      }
      guard value >= 0, value <= limits.maximumCanvasDimension else {
        throw RemoteComposeNativeLimitError.canvasTooLarge(
          actual: value, maximum: limits.maximumCanvasDimension)
      }
    }
  }

  func validateLayoutDimension(
    value: Double, type: Int, componentID: Int, field: String,
    limits: RemoteComposeNativeExecutionLimits
  ) throws {
    switch type {
    case NativeSwiftDimensionType.exact, NativeSwiftDimensionType.exactDp:
      try validateNumbers([value], componentID: componentID, field: field, limits: limits)
      try validateCanvasDimensions([abs(value)], limits: limits)
    case NativeSwiftDimensionType.fill, NativeSwiftDimensionType.fillParentMaxWidth,
      NativeSwiftDimensionType.fillParentMaxHeight:
      if value.isNaN { return }
      guard value.isFinite, value >= 0 else {
        throw RemoteComposeNativeLimitError.invalidDimensionValue(
          componentID: componentID, field: field, actual: value)
      }
    case NativeSwiftDimensionType.weight:
      guard value.isFinite, value >= 0 else {
        throw RemoteComposeNativeLimitError.invalidDimensionValue(
          componentID: componentID, field: field, actual: value)
      }
    default:
      try validateFinite([value], componentID: componentID, field: field)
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
