import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// One AndroidX remote-core run of a size-animation document: the host's inputs before each frame
/// and the component bounds AndroidX laid out on it, read from `androidx-main-core-*.tsv` in the
/// fixture directory the Kotlin player's tests share.
struct NativeSizeAnimationOracle {
  /// The fixture document, `<documentName>.rc`.
  let documentName: String
  /// The host's `USER:v` write before each frame that has one, by 1-based frame number.
  let hostValueWrites: [Int: Float]
  /// The host density set before each frame that changes it; 1 until the first.
  let densityChanges: [Int: Float]
  /// Whether the host lets layout changes animate (`animationEnabled` in the header): false for the
  /// `-contextAnimOff` runs, which turn it off for the whole run.
  let layoutAnimationsEnabled: Bool
  /// The document clock on each frame, in ms.
  let documentClockMillis: [Int]
  /// The bounds AndroidX laid out on each frame, by component id.
  let expectedBounds: [[Int: CGRect]]

  /// Reads `androidx-main-core-<oracleName>.tsv`, e.g. `width-step100`.
  static func load(_ oracleName: String) throws -> NativeSizeAnimationOracle {
    let text = try String(
      contentsOf: fixtureDirectory.appendingPathComponent("\(oraclePrefix)\(oracleName).tsv"),
      encoding: .utf8)
    let lines = text.split(separator: "\n").map(String.init)
    let header = try #require(lines.first)
    let columns = try #require(lines.dropFirst().first).components(separatedBy: columnSeparator)
    let componentIDs = try columns.dropFirst(firstBoundsColumn).map { column in
      try #require(Int(column.prefix { $0 != " " }.dropFirst()))
    }
    let rows = lines.dropFirst(2).map { $0.components(separatedBy: columnSeparator) }
    return NativeSizeAnimationOracle(
      documentName: header.components(separatedBy: " ")[documentNameWord],
      hostValueWrites: try frameMap(named: "writes", in: header),
      densityChanges: try frameMap(named: "density", in: header),
      layoutAnimationsEnabled: !header.contains(animationsOffField),
      documentClockMillis: try rows.map { try #require(Int($0[clockColumn])) },
      expectedBounds: try rows.map { row in
        let bounds = try row.dropFirst(firstBoundsColumn).map(rect)
        return Dictionary(uniqueKeysWithValues: zip(componentIDs, bounds))
      })
  }

  /// The fixture document's bytes.
  func documentData() throws -> Data {
    try Self.documentData(named: documentName)
  }

  /// The bytes of fixture document `<name>.rc`.
  static func documentData(named name: String) throws -> Data {
    try Data(contentsOf: fixtureDirectory.appendingPathComponent("\(name).rc"))
  }

  /// The core suite's `Fixtures/size-animation`, read from the source tree: a test bundle can only
  /// carry resources from its own target's directory.
  private static let fixtureDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("RcNativePlayerCoreTests/Fixtures/size-animation")

  /// `name={2=16.0, 8=100.0}` in the header as frame -> value; empty when absent.
  private static func frameMap(named name: String, in header: String) throws -> [Int: Float] {
    guard let start = header.range(of: "\(name)={") else { return [:] }
    let entries = header[start.upperBound...].prefix { $0 != "}" }
    return try Dictionary(
      uniqueKeysWithValues: entries.components(separatedBy: ", ").filter { !$0.isEmpty }.map {
        entry in
        let parts = entry.components(separatedBy: "=")
        return (try #require(Int(parts[0])), try #require(Float(parts[1])))
      })
  }

  /// An `x,y,w,h` cell.
  private static func rect(_ cell: String) throws -> CGRect {
    let edges = try cell.components(separatedBy: ",").map { try #require(Double($0)) }
    return CGRect(x: edges[0], y: edges[1], width: edges[2], height: edges[3])
  }

  private static let oraclePrefix = "androidx-main-core-"
  private static let animationsOffField = "animationEnabled=false"
  private static let columnSeparator = "\t"
  /// `# androidx-main-core <document> ...`.
  private static let documentNameWord = 2
  private static let clockColumn = 1
  /// `frame`, `clockMs`, `paints`, then one `x,y,w,h` column per component.
  private static let firstBoundsColumn = 3
}

/// What a host does in an oracle's run besides its writes, density changes and clock: the steps the
/// oracle's case notes name, and host behaviour the reference never shows.
struct NativeSizeAnimationHostSteps {
  /// The host turns layout animation off before this frame and leaves it off, as the reference run
  /// of `anim-off-mid` does (`RemoteContext.setAnimationEnabled(false)` from frame 4).
  var layoutAnimationsOffFromFrame: Int?
  /// Before `frame`, the host opens a new session over fixture document `documentName`, as the
  /// reference runs of `new-doc-mid` and `reopen-mid` do before frame 4.
  var documentSwap: (frame: Int, documentName: String)?
  /// How many times the host lays each frame out: a refinement or a second layout pass lays the
  /// same frame out again.
  var layoutPassesPerFrame = 1
  /// Before this frame, the host resolves and lays out one frame more at the previous frame's
  /// time, with nothing new: an update unrelated to the animation, such as another view's input.
  var unrelatedFrameBefore: Int?
}

/// Plays `oracle` on the native player the way a host does each frame, with no window: the core
/// session resolves a snapshot at the oracle's document clock, and the shared layout engine lays it
/// out at the oracle's size and density, through the session's bounds animations. Returns each
/// oracle component's bounds on each frame.
func playSizeAnimationOracle(
  _ oracle: NativeSizeAnimationOracle,
  hostSteps: NativeSizeAnimationHostSteps = NativeSizeAnimationHostSteps()
) throws -> [[Int: CGRect]] {
  var session = try NativeSwiftDocumentSession.open(data: oracle.documentData())
  var density = sizeAnimationDefaultDensity
  session.setHostDensity(density)
  var frameNumber: UInt64 = 0
  var previousTimeSeconds: TimeInterval = 0
  func layOut(at timeSeconds: TimeInterval) throws -> NativeLayoutFrameTree {
    let snapshot = try session.snapshot(timeSeconds: timeSeconds)
    let engine = NativeLayoutEngine(
      context: NativeLayoutContext(layoutDensityScale: CGFloat(density)))
    frameNumber += 1
    var tree: NativeLayoutFrameTree?
    for _ in 0..<hostSteps.layoutPassesPerFrame {
      tree =
        engine.animatedFrameTree(
          root: snapshot.root, size: sizeAnimationDocumentSize, measurer: NoMeasuredContent(),
          session: session, timeSeconds: timeSeconds, frameNumber: frameNumber
        ).tree
    }
    return try #require(tree)
  }
  return try oracle.documentClockMillis.enumerated().map { index, clockMillis in
    let frame = index + 1
    if hostSteps.unrelatedFrameBefore == frame { _ = try layOut(at: previousTimeSeconds) }
    if let swap = hostSteps.documentSwap, swap.frame == frame {
      session = try NativeSwiftDocumentSession.open(
        data: NativeSizeAnimationOracle.documentData(named: swap.documentName))
      session.setHostDensity(density)
    }
    let animationsOff = hostSteps.layoutAnimationsOffFromFrame.map { frame >= $0 } ?? false
    session.setLayoutAnimationsEnabled(oracle.layoutAnimationsEnabled && !animationsOff)
    if let changed = oracle.densityChanges[frame] {
      density = changed
      session.setHostDensity(density)
    }
    if let written = oracle.hostValueWrites[frame] {
      #expect(session.setFloat(written, for: sizeAnimationHostValueName))
    }
    let timeSeconds = TimeInterval(clockMillis) / millisecondsPerSecond
    previousTimeSeconds = timeSeconds
    let tree = try layOut(at: timeSeconds)
    return try oracle.expectedBounds[index].keys.reduce(into: [:]) { bounds, componentID in
      bounds[componentID] = try #require(tree.frame(ofComponent: componentID)).frame
    }
  }
}

/// The frames on which `actual` differs from `expected` by more than `tolerance` on any edge, one
/// line each with both tables' values; empty when they match.
func sizeAnimationMismatches(
  expected: [[Int: CGRect]], actual: [[Int: CGRect]],
  tolerance: CGFloat = sizeAnimationBoundsTolerance
) -> [String] {
  zip(expected, actual).enumerated().compactMap { index, frames in
    let (expectedFrame, actualFrame) = frames
    let differs = expectedFrame.contains { componentID, bounds in
      guard let laidOut = actualFrame[componentID] else { return true }
      let edgeErrors = [
        bounds.minX - laidOut.minX, bounds.minY - laidOut.minY,
        bounds.width - laidOut.width, bounds.height - laidOut.height,
      ]
      return edgeErrors.contains { abs($0) > tolerance }
    }
    return differs ? "frame \(index + 1): expected \(expectedFrame), laid out \(actualFrame)" : nil
  }
}

/// The oracles print AndroidX's float bounds to two decimals, and this player keeps float bounds
/// too, so a correct frame differs from the oracle by its rounding: at most 0.005 px.
let sizeAnimationBoundsTolerance: CGFloat = 0.01

/// The oracle documents are 100 x 100.
let sizeAnimationDocumentSize = CGSize(width: 100, height: 100)

/// The named float every oracle document lays its box out from.
let sizeAnimationHostValueName = "USER:v"

/// The density AndroidX's oracle runs start at.
private let sizeAnimationDefaultDensity: Float = 1

let millisecondsPerSecond: TimeInterval = 1_000

/// The oracle documents hold boxes only: nothing to measure.
private struct NoMeasuredContent: NativeLayoutContentMeasuring {
  func size(of text: NativeSwiftTextSnapshot, maximumWidth: CGFloat) -> CGSize { .zero }
}
