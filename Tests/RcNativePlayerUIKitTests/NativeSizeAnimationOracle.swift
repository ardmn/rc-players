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

  /// The 1-based frame each input applies on: a frame late while settled, as AndroidX updates
  /// variables after layout (CoreDocument.java:103@ef999e6c39ee), and on its own frame mid-motion.
  var inputFramesAsAndroidXAppliesThem: [Int: Int] {
    var appliedFrames: [Int: Int] = [:]  // lint-ok: filled through its subscript below
    var settledFrame = 0
    for inputFrame in Set(hostValueWrites.keys).union(densityChanges.keys).sorted() {
      let appliedFrame = inputFrame >= settledFrame ? inputFrame + 1 : inputFrame
      appliedFrames[inputFrame] = appliedFrame
      settledFrame = firstSettledFrame(from: appliedFrame)
    }
    return appliedFrames
  }

  /// The 1-based frame the oracle's first motion starts on, showing its origin: the frame before
  /// its bounds first change. Nil when they never change.
  var firstMotionStartFrame: Int? {
    // The 0-based index of the first changed frame is the 1-based number of the frame before it.
    expectedBounds.indices.dropFirst().first { expectedBounds[$0] != expectedBounds[$0 - 1] }
  }

  /// Each move the oracle shows after an input: the bounds from the frame the input applies on to
  /// the first frame they stop changing, one per oracle clock step.
  var moves: [[[Int: CGRect]]] {
    Set(inputFramesAsAndroidXAppliesThem.values).sorted().map { appliedFrame in
      Array(expectedBounds[(appliedFrame - 1)..<firstSettledFrame(from: appliedFrame)])
    }
  }

  /// The first 1-based frame from `frame` on whose bounds the next frame keeps, or the last frame.
  private func firstSettledFrame(from frame: Int) -> Int {
    (frame..<expectedBounds.count).first { expectedBounds[$0 - 1] == expectedBounds[$0] }
      ?? expectedBounds.count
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
  /// Applies each input on AndroidX's frame for it (`inputFramesAsAndroidXAppliesThem`), so the
  /// oracle's frames line up with this player's; false applies every input on its own frame.
  var writesWhileIdleLandAFrameLate = true
  /// Reports each density change to the animations as the host's own (`hostLaidOutRoot`), as a
  /// host whose display density changed does; by default only the session reads it.
  var hostReportsDensity = false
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
  let inputFramesByAppliedFrame = Dictionary(
    grouping: oracle.inputFramesAsAndroidXAppliesThem.keys.sorted(),
    by: { inputFrame in
      hostSteps.writesWhileIdleLandAFrameLate
        ? oracle.inputFramesAsAndroidXAppliesThem[inputFrame] ?? inputFrame : inputFrame
    })
  func layOut(at timeSeconds: TimeInterval) throws -> NativeSizeAnimationLayoutItem {
    let snapshot = try session.snapshot(timeSeconds: timeSeconds)
    let item = root ?? NativeSizeAnimationLayoutItem(snapshot: snapshot.root)
    item.update(snapshot.root)
    root = item
    layoutAnimations.beginFrame(at: timeSeconds)
    // By default only the session reads a density change, as AndroidX's oracle host sets it.
    layoutAnimations.hostLaidOutRoot(
      size: sizeAnimationDocumentSize,
      densityScale: hostSteps.hostReportsDensity ? CGFloat(density) : 1)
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
    for inputFrame in inputFramesByAppliedFrame[frame] ?? [] {
      if let changed = oracle.densityChanges[inputFrame] {
        density = changed
        session.setHostDensity(density)
      }
      if let written = oracle.hostValueWrites[inputFrame] {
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
  var bounds: CGRect {
    CGRect(
      origin: .zero,
      size: CGSize(width: frame.width / transformScale, height: frame.height / transformScale))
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

  /// Whether `setNeedsLayout()` asked for a layout that `layOutViewsUIKitWould` has not run yet.
  private var needsLayout = false
  /// The bounds size this view last arranged its children in; nil before its first layout.
  private var arrangedSize: CGSize?

  func setNeedsLayout() { needsLayout = true }

  /// Lays this subtree out, parents first.
  func layOutTree(engine: NativeLayoutEngine) {
    arrangeChildren(engine: engine)
    for child in layoutChildren { child.layOutTree(engine: engine) }
  }

  /// Lays out, parents first, only the views UIKit lays out: those marked by `setNeedsLayout()` or
  /// whose bounds size changed since their last layout (UIView `layoutSubviews`).
  func layOutViewsUIKitWould(engine: NativeLayoutEngine) {
    if needsLayout || arrangedSize != bounds.size { arrangeChildren(engine: engine) }
    for child in layoutChildren { child.layOutViewsUIKitWould(engine: engine) }
  }

  /// Arranges and places this view's children in its arranged bounds.
  private func arrangeChildren(engine: NativeLayoutEngine) {
    needsLayout = false
    arrangedSize = bounds.size
    for child in layoutChildren where NativeLayoutEngine.isStructural(child.layoutNode) {
      child.frame = arrangedBounds
    }
    guard !NativeLayoutEngine.isStructural(layoutNode) else { return }

    let arrangement = engine.arrange(self, in: arrangedBounds)
    for change in arrangement.visibilityChanges { change.item.isHidden = change.isHidden }
    place(arrangement, engine: engine)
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
      // Asked as "within", so a NaN error, never within, is a mismatch.
      return !edgeErrors.allSatisfy { abs($0) <= tolerance }
    }
    return differs ? "frame \(index + 1): expected \(expectedFrame), laid out \(actualFrame)" : nil
  }
  return frameCountMismatch + frameMismatches
}

/// The oracles round AndroidX's float bounds to two decimals: a correct frame is off by <= 0.005 px.
let sizeAnimationBoundsTolerance: CGFloat = 0.01

/// Whether `shown` is `expected`, width for width, to the oracles' rounding.
func sizeAnimationWidths(_ shown: [CGFloat], match expected: [CGFloat]) -> Bool {
  shown.count == expected.count
    && zip(shown, expected).allSatisfy { abs($0 - $1) <= sizeAnimationBoundsTolerance }
}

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

/// One move of `width-step100`'s box as AndroidX shows it: its width on each oracle clock step from
/// the step it starts on (its origin) to the one it lands on (its target).
struct SizeAnimationOracleMove {
  /// The width on each step after the move starts; the first is its origin, the last its target.
  let widths: [CGFloat]
  /// The time between the oracle's frames.
  let stepSeconds: TimeInterval

  var origin: CGFloat { widths[0] }
  var target: CGFloat { widths[widths.count - 1] }

  /// The time `step` oracle steps after a move that starts at `startSeconds`.
  func seconds(ofStep step: Int, after startSeconds: TimeInterval = 0) -> TimeInterval {
    startSeconds + TimeInterval(step) * stepSeconds
  }

  /// `width-step100`'s first move, 0 -> 16, and its second, 16 -> 100.
  static let firstMove = 0
  static let secondMove = 1

  /// Move `index` of `width-step100`.
  static func ofWidthOracle(_ index: Int) throws -> SizeAnimationOracleMove {
    let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
    let componentID = try #require(oracle.expectedBounds.first?.keys.first)
    let move = try #require(oracle.moves.dropFirst(index).first)
    let clock = oracle.documentClockSeconds
    return SizeAnimationOracleMove(
      widths: try move.map { try #require($0[componentID]).width },
      stepSeconds: clock[1] - clock[0])
  }
}
