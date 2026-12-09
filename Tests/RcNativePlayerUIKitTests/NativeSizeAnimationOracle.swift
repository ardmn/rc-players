import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// The 60 Hz frame clock the host size-animation tests show frames on, and AndroidX's default
/// motion on it.
enum SizeAnimationFrameClock {
  /// A 60 Hz display's frame rate, which the oracles were recorded at.
  static let framesPerSecond: TimeInterval = 60
  /// A frame one second in, after any default-spec motion started on frame 1 has ended.
  static let settledFrame = Int(framesPerSecond)
  /// AndroidX's default motion duration (AnimationSpec.java:43).
  static let androidXDefaultMotionMilliseconds: TimeInterval = 300
  static let defaultMotionSeconds = androidXDefaultMotionMilliseconds / millisecondsPerSecond
  static let millisecondsPerSecond: TimeInterval = 1_000

  /// The document time of 60 Hz frame `frame`; frames before 18 fall inside a 300 ms motion.
  static func seconds(ofFrame frame: Int) -> TimeInterval {
    TimeInterval(frame) / framesPerSecond
  }
}

/// One AndroidX run of a size-animation document: the host's inputs and the bounds AndroidX laid
/// out on each frame, from `androidx-main-core-*.tsv`.
struct NativeSizeAnimationOracle {
  /// The fixture document, `<documentName>.rc`.
  let documentName: String
  /// The host's `USER:v` write by 1-based frame.
  let hostValueWrites: [Int: Float]
  /// The host density by the frame that changes it; 1 until the first.
  let densityChanges: [Int: Float]
  /// The header's `animationEnabled`: false for the `-contextAnimOff` runs.
  let layoutAnimationsEnabled: Bool
  /// The document clock on each frame, in ms.
  let documentClockMillis: [Int]
  /// The document clock on each frame, in seconds.
  var documentClockSeconds: [TimeInterval] {
    documentClockMillis.map { TimeInterval($0) / SizeAnimationFrameClock.millisecondsPerSecond }
  }
  /// The bounds AndroidX laid out on each frame, by component id.
  let expectedBounds: [[Int: CGRect]]

  /// The bounds when each write lands on its own frame: AndroidX's next frame, since it lays out an
  /// idle write a frame late. The last frame stays the oracle's last, past every move.
  var expectedBoundsWithWritesOnTheirOwnFrame: [[Int: CGRect]] {
    expectedBounds.indices.map { frame in expectedBounds[min(frame + 1, expectedBounds.count - 1)] }
  }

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
    try #require(rows.allSatisfy { $0.count == firstBoundsColumn + componentIDs.count })
    return NativeSizeAnimationOracle(
      documentName: try field(documentNameField, of: header),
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

  /// The core suite's `Fixtures/size-animation`: a test bundle carries only its own resources.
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
        try #require(parts.count == 2, "\(entry)")
        return (try #require(Int(parts[0])), try #require(Float(parts[1])))
      })
  }

  /// An `x,y,w,h` cell.
  private static func rect(_ cell: String) throws -> CGRect {
    let edges = try cell.components(separatedBy: ",").map { try #require(Double($0)) }
    try #require(edges.count == rectEdgeCount, "\(cell)")
    return CGRect(x: edges[0], y: edges[1], width: edges[2], height: edges[3])
  }

  /// Field `index` of the space-separated `header`.
  private static func field(_ index: Int, of header: String) throws -> String {
    let fields = header.components(separatedBy: " ")
    try #require(fields.indices.contains(index), "\(header)")
    return fields[index]
  }

  private static let oraclePrefix = "androidx-main-core-"
  private static let animationsOffField = "animationEnabled=false"
  private static let columnSeparator = "\t"
  /// `# androidx-main-core <document> ...`: the header field naming the fixture document.
  private static let documentNameField = 2
  /// `x,y,w,h`.
  private static let rectEdgeCount = 4
  private static let clockColumn = 1
  /// `frame`, `clockMs`, `paints`, then one `x,y,w,h` column per component.
  private static let firstBoundsColumn = 3
}

/// Host steps an oracle run takes besides its writes, density changes and clock.
struct NativeSizeAnimationHostSteps {
  /// The frame from which animations are off, as `anim-off-mid`'s `setAnimationEnabled(false)`.
  var layoutAnimationsOffFromFrame: Int?
  /// The frame before which the host opens `documentName`, as `new-doc-mid` and `reopen-mid` do.
  var documentSwap: (frame: Int, documentName: String)?
  /// Layout passes per frame; a second pass lays the same frame out again.
  var layoutPassesPerFrame = 1
  /// The frame before which the host lays out an extra frame at the previous time with no change.
  var unrelatedFrameBefore: Int?
  /// The host clock by frame (from 1) and oracle clock; nil reads the oracle's clock.
  var hostClock: ((_ frame: Int, _ oracleClockSeconds: TimeInterval) -> TimeInterval)?
  /// Hands idle inputs over a frame late, as AndroidX lays them out (CoreDocument.java:103), so the
  /// oracle's frames line up with this player's.
  var writesWhileIdleLandAFrameLate = true
  /// The fallback clock while the document's clock stands still; still by default, as the oracles
  /// run on one injected clock.
  var systemSeconds: @MainActor () -> TimeInterval = { 0 }
}

/// Plays `oracle` without a window, laying each frame out as a host's views do; returns each
/// oracle component's bounds per frame.
@MainActor
func playSizeAnimationOracle(
  _ oracle: NativeSizeAnimationOracle,
  hostSteps: NativeSizeAnimationHostSteps = NativeSizeAnimationHostSteps()
) throws -> [[Int: CGRect]] {
  var session = try NativeSwiftDocumentSession.open(data: oracle.documentData())
  var layoutAnimations = NativeLayoutAnimations(systemSeconds: hostSteps.systemSeconds)
  var root: NativeSizeAnimationLayoutItem?
  var density = sizeAnimationDefaultDensity
  session.setHostDensity(density)
  var previousTimeSeconds: TimeInterval = 0
  var inputsOfTheNextFrame: (write: Float?, density: Float?)?
  func layOut(at timeSeconds: TimeInterval) throws -> NativeSizeAnimationLayoutItem {
    let snapshot = try session.snapshot(timeSeconds: timeSeconds)
    let item = root ?? NativeSizeAnimationLayoutItem(snapshot: snapshot.root)
    item.update(snapshot.root)
    root = item
    layoutAnimations.beginFrame(at: timeSeconds)
    // A host whose density changes reopens the session (S9), so only the root's size is reported.
    layoutAnimations.hostLaidOutRoot(size: sizeAnimationDocumentSize, densityScale: 1)
    item.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
    item.layoutAnimations = layoutAnimations
    let engine = NativeLayoutEngine(
      context: NativeLayoutContext(layoutDensityScale: CGFloat(density)))
    for _ in 0..<hostSteps.layoutPassesPerFrame { item.layOutTree(engine: engine) }
    return item
  }
  return try oracle.documentClockSeconds.enumerated().map { index, clockSeconds in
    let frame = index + 1
    if hostSteps.unrelatedFrameBefore == frame { _ = try layOut(at: previousTimeSeconds) }
    if let swap = hostSteps.documentSwap, swap.frame == frame {
      // A new document is a new session, with its own size animations.
      session = try NativeSwiftDocumentSession.open(
        data: NativeSizeAnimationOracle.documentData(named: swap.documentName))
      session.setHostDensity(density)
      layoutAnimations = NativeLayoutAnimations(systemSeconds: hostSteps.systemSeconds)
      root = nil
    }
    let animationsOff = hostSteps.layoutAnimationsOffFromFrame.map { frame >= $0 } ?? false
    layoutAnimations.animationsEnabled = oracle.layoutAnimationsEnabled && !animationsOff
    var inputs = (write: oracle.hostValueWrites[frame], density: oracle.densityChanges[frame])
    let deferred = inputsOfTheNextFrame
    inputsOfTheNextFrame = nil
    let hasInputs = inputs.write != nil || inputs.density != nil
    if hasInputs, hostSteps.writesWhileIdleLandAFrameLate, !layoutAnimations.needsNextFrame {
      inputsOfTheNextFrame = inputs
      inputs = (nil, nil)
    }
    for applied in [deferred, inputs].compactMap({ $0 }) {
      if let changed = applied.density {
        density = changed
        session.setHostDensity(density)
      }
      if let written = applied.write {
        #expect(session.setFloat(written, for: sizeAnimationHostValueName))
      }
    }
    let timeSeconds = hostSteps.hostClock?(frame, clockSeconds) ?? clockSeconds
    previousTimeSeconds = timeSeconds
    let laidOut = try layOut(at: timeSeconds)
    return try oracle.expectedBounds[index].keys.reduce(into: [:]) { bounds, componentID in
      bounds[componentID] = try #require(laidOut.item(withComponentID: componentID)).frame
    }
  }
}

/// A view-like layout item for one component of an oracle document.
@MainActor
final class NativeSizeAnimationLayoutItem: @preconcurrency NativeAnimatedLayoutItem {
  var layoutNode: NativeLayoutNode
  var layoutChildren: [NativeSizeAnimationLayoutItem]
  let layoutCache = NativeLayoutSizeCache()
  var frame: CGRect = .zero
  /// The scale a graphics layer applies, as a UIKit layer transform does: its frame is the scaled
  /// bounds.
  var transformScale: CGFloat = 1
  /// A graphics layer's quarter-turn rotation: its frame is the turned box, width and height
  /// swapped.
  var isTurnedAQuarter = false
  var bounds: CGRect {
    let turnedFrame = isTurnedAQuarter ? CGSize(width: frame.height, height: frame.width) : frame.size
    return CGRect(
      origin: .zero,
      size: CGSize(
        width: turnedFrame.width / transformScale, height: turnedFrame.height / transformScale))
  }
  var isHidden = false
  var laidOutFrame: CGRect?
  var shownFrame: CGRect?
  var boundsState = NativeSwiftComponentBoundsState()
  weak var layoutAnimations: NativeLayoutAnimations?
  var layoutSessionNumber: UInt64 = 0

  init(snapshot: NativeSwiftNodeSnapshot) {
    layoutNode = NativeLayoutNode(snapshot: snapshot)
    layoutChildren = snapshot.children.map(NativeSizeAnimationLayoutItem.init(snapshot:))
  }

  init(node: NativeLayoutNode, children: [NativeSizeAnimationLayoutItem] = []) {
    layoutNode = node
    layoutChildren = children
  }

  /// Takes the next frame's snapshot of the same tree in place.
  func update(_ snapshot: NativeSwiftNodeSnapshot) {
    layoutNode = NativeLayoutNode(snapshot: snapshot)
    layoutCache.removeAll()
    isHidden = layoutNode.visibility == NativeSwiftVisibility.gone
    for (child, childSnapshot) in zip(layoutChildren, snapshot.children) {
      child.update(childSnapshot)
    }
  }

  /// The oracle documents hold boxes only: nothing to measure.
  func layoutContentSize(fitting available: CGSize) -> CGSize { .zero }

  func setNeedsLayout() {}

  /// Lays this subtree out, parents first.
  func layOutTree(engine: NativeLayoutEngine) {
    for child in layoutChildren where NativeLayoutEngine.isStructural(child.layoutNode) {
      child.frame = arrangedBounds
    }
    if !NativeLayoutEngine.isStructural(layoutNode) {
      let arrangement = engine.arrange(self, in: arrangedBounds)
      for change in arrangement.visibilityChanges { change.item.isHidden = change.isHidden }
      place(arrangement, engine: engine)
    }
    for child in layoutChildren { child.layOutTree(engine: engine) }
  }

  /// The first item in this subtree laying out `componentID`, parents first.
  func item(withComponentID componentID: Int) -> NativeSizeAnimationLayoutItem? {
    layoutNode.componentID == componentID
      ? self : layoutChildren.lazy.compactMap { $0.item(withComponentID: componentID) }.first
  }
}

/// One line per frame where `actual` is off `expected` by more than `tolerance`, plus one when the
/// frame counts differ; empty on a match.
func sizeAnimationMismatches(
  expected: [[Int: CGRect]], actual: [[Int: CGRect]],
  tolerance: CGFloat = sizeAnimationBoundsTolerance
) -> [String] {
  let frameCountMismatch =
    expected.count == actual.count
    ? [] : ["expected \(expected.count) frames, laid out \(actual.count)"]
  let frameMismatches = zip(expected, actual).enumerated().compactMap { index, frames in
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
  return frameCountMismatch + frameMismatches
}

/// The oracles round AndroidX's float bounds to two decimals: a correct frame is off by <= 0.005 px.
let sizeAnimationBoundsTolerance: CGFloat = 0.01

/// The oracle of one width change animating over the default spec, frames 100 ms apart.
let sizeAnimationWidthOracle = "width-step100"
/// The frame `anim-off-mid`, `new-doc-mid` and `reopen-mid` change the host before, mid-animation.
let sizeAnimationHostChangeFrame = 4
/// The oracle whose host opens `sizeAnimationNextDocumentName` mid-animation.
let sizeAnimationNewDocumentOracle = "new-doc-mid-step100"
/// The fixture document `sizeAnimationNewDocumentOracle` swaps in.
let sizeAnimationNextDocumentName = "new-doc-mid-next"

/// The oracle documents are 100 x 100.
let sizeAnimationDocumentSize = CGSize(width: 100, height: 100)

/// The named float every oracle document lays its box out from.
let sizeAnimationHostValueName = "USER:v"

/// The density AndroidX's oracle runs start at.
private let sizeAnimationDefaultDensity: Float = 1
