import Foundation
#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// Immutable limits for a single native execution strategy.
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

  /// The longest UTF-8 text a document can make itself: a `TextMerge` result of at most 16K UTF-16
  /// units (TextMerge.java:41), 3 bytes each. Longer strings are charged as host strings.
  public static let longestDocumentTextBytes = 3 * 16 * 1024

  /// Maximum work units charged for one host-string placement. Each UTF-8 byte adds one unit up to
  /// this cap. Repeating the string at another placement adds work again.
  public static let hostStringPlacementWork = 4_096
}

/// An aggregate frame budget was exceeded. `actual` is the running total including the current
/// operation. `maximum` is the configured threshold for the same budget.
public enum RemoteComposeNativeBudgetExcess: Equatable, Sendable {
  /// UTF-8 bytes charged under `RemoteComposeNativeExecutionLimits.maximumTextBytes`.
  case textBytes(actual: Int, maximum: Int)
  /// Work units charged under `RemoteComposeNativeExecutionLimits.maximumFrameWork`.
  case frameWork(actual: Int, maximum: Int)
}

/// Owns a native player's limits and its response to text and work budget overages.
public struct RemoteComposeNativeExecutionStrategy: Sendable {
  public let limits: RemoteComposeNativeExecutionLimits
  private let policy: OveragePolicy
  private let hasValidLimits: Bool

  private enum OveragePolicy: Sendable {
    case conservative
    case trusted
    case custom(@Sendable (RemoteComposeNativeBudgetExcess) -> Bool)
  }

  /// With no callback, the conservative strategy rejects both budget overages as before.
  /// The callback runs synchronously after an overage, possibly off the main actor. Return `true`
  /// to allow the check. Retries can repeat a check, so give the same answer for the same input.
  public init(
    limits: RemoteComposeNativeExecutionLimits = .init(),
    permitsExceeding: (@Sendable (RemoteComposeNativeBudgetExcess) -> Bool)? = nil
  ) {
    self.init(limits: limits, policy: permitsExceeding.map(OveragePolicy.custom) ?? .conservative)
  }

  /// Sets both frame budget thresholds to `Int.max` for host-controlled inputs.
  /// All other limits keep their configured values and still apply.
  public static func trusted(limits: RemoteComposeNativeExecutionLimits = .init()) -> Self {
    Self(limits: limits, policy: .trusted)
  }

  private init(limits: RemoteComposeNativeExecutionLimits, policy: OveragePolicy) {
    self.policy = policy
    if case .trusted = policy {
      self.limits = RemoteComposeNativeExecutionLimits(
        maximumDocumentBytes: limits.maximumDocumentBytes, maximumNodeCount: limits.maximumNodeCount,
        maximumNestingDepth: limits.maximumNestingDepth,
        maximumDrawCommandCount: limits.maximumDrawCommandCount,
        maximumPathElementCount: limits.maximumPathElementCount, maximumTextBytes: .max,
        maximumCanvasDimension: limits.maximumCanvasDimension,
        maximumCoordinateMagnitude: limits.maximumCoordinateMagnitude, maximumFrameWork: .max)
    } else {
      self.limits = limits
    }
    hasValidLimits = Self.validates(self.limits)
  }

  func replacingLimits(_ limits: RemoteComposeNativeExecutionLimits) -> Self {
    Self(limits: limits, policy: policy)
  }

  func permitsExceeding(_ excess: RemoteComposeNativeBudgetExcess) -> Bool {
    if case .custom(let decide) = policy { return decide(excess) }
    return false
  }

  func validateLimits() throws {
    guard hasValidLimits else { throw RemoteComposeNativeLimitError.invalidLimits }
  }

  private static func validates(_ limits: RemoteComposeNativeExecutionLimits) -> Bool {
    limits.maximumDocumentBytes > 0 && limits.maximumNodeCount > 0 && limits.maximumNestingDepth > 0
      && limits.maximumDrawCommandCount > 0 && limits.maximumPathElementCount > 0
      && limits.maximumTextBytes > 0 && limits.maximumCanvasDimension.isFinite
      && limits.maximumCanvasDimension > 0 && limits.maximumCoordinateMagnitude.isFinite
      && limits.maximumCoordinateMagnitude > 0 && limits.maximumFrameWork > 0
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

  init(hostStrings: [String] = []) {
    onceChargedStrings = NativeOnceChargedStrings(hostStrings)
  }

  mutating func recordNode(
    depth: Int, strategy: RemoteComposeNativeExecutionStrategy
  ) throws {
    let limits = strategy.limits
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
    try validateWork(strategy)
  }

  mutating func recordCommand(
    pathElementCount: Int, additionalWork: Int = 0, strings: [String?] = [],
    strategy: RemoteComposeNativeExecutionStrategy
  ) throws {
    let limits = strategy.limits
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
    try recordStrings(strings, strategy: strategy)
  }

  mutating func recordStrings(
    _ strings: [String?], strategy: RemoteComposeNativeExecutionStrategy
  ) throws {
    let longest = RemoteComposeNativeExecutionLimits.longestDocumentTextBytes
    var addedBytes = 0
    var addedWork = 0
    // The strings of one place (a node's text and the accessibility copies of it) lay out once.
    var onceChargedAtThisPlace: Set<NativeOnceChargedStrings.Position> = []
    for case let string? in strings {
      let bytes = string.utf8.count
      let onceChargedPosition =
        onceChargedStrings.position(of: string)
        ?? (bytes > longest ? onceChargedStrings.insert(string) : nil)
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
    let maximum = strategy.limits.maximumTextBytes
    guard
      textBytes <= maximum || strategy.permitsExceeding(.textBytes(actual: textBytes, maximum: maximum))
    else {
      throw RemoteComposeNativeLimitError.textTooLong(actual: textBytes, maximum: maximum)
    }
    try validateWork(strategy)
  }

  mutating func recordEvent(
    additionalWork: Int = 0, strings: [String?] = [],
    strategy: RemoteComposeNativeExecutionStrategy
  ) throws {
    work += 1 + additionalWork
    try recordStrings(strings, strategy: strategy)
  }

  mutating func recordWork(
    _ additionalWork: Int, strategy: RemoteComposeNativeExecutionStrategy
  ) throws {
    work += additionalWork
    try validateWork(strategy)
  }

  func validateNumbers(
    _ values: [Double], componentID: Int, field: String,
    limits: RemoteComposeNativeExecutionLimits
  ) throws {
    for value in values {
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

  private func validateWork(_ strategy: RemoteComposeNativeExecutionStrategy) throws {
    let maximum = strategy.limits.maximumFrameWork
    guard
      work <= maximum || strategy.permitsExceeding(.frameWork(actual: work, maximum: maximum))
    else {
      throw RemoteComposeNativeLimitError.frameWorkExceeded(actual: work, maximum: maximum)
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
