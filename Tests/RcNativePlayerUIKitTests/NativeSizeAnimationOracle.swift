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
  /// The document clock on each frame, in seconds, as a host resolves it.
  var documentClockSeconds: [TimeInterval] {
    documentClockMillis.map { TimeInterval($0) / Self.millisecondsPerSecond }
  }
  /// The bounds AndroidX laid out on each frame, by component id.
  let expectedBounds: [[Int: CGRect]]

  /// What this player shows on each frame when every write lands on its own frame and the oracle's
  /// clock steps evenly: AndroidX's frame after it, since AndroidX lays out a write made while
  /// nothing animates a frame late. The last frame is past every move, as the oracle's last.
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

  private static let millisecondsPerSecond: TimeInterval = 1_000
  private static let oraclePrefix = "androidx-main-core-"
  private static let animationsOffField = "animationEnabled=false"
  private static let columnSeparator = "\t"
  /// `# androidx-main-core <document> ...`: the header field naming the fixture document.
  private static let documentNameField = 2
  /// `x,y,w,h`.
  private static let rectEdgeCount = 4

  /// Field `index` of the space-separated `header`.
  private static func field(_ index: Int, of header: String) throws -> String {
    let fields = header.components(separatedBy: " ")
    try #require(fields.indices.contains(index), "\(header)")
    return fields[index]
  }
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
  /// The time the host's clock reads on each frame, given the frame (from 1) and the oracle's
  /// clock; nil reads the oracle's clock, as the Kotlin test's `hostClock`.
  var hostClock: ((_ frame: Int, _ oracleClockSeconds: TimeInterval) -> TimeInterval)?
  /// Whether a write or density change made while nothing animates is handed over a frame late, as
  /// AndroidX lays it out (`UPDATE_VARIABLES_BEFORE_LAYOUT = false`, CoreDocument.java:103): only
  /// then do the oracle's frames line up with this player, which shows it on its own frame.
  var writesWhileIdleLandAFrameLate = true
  /// The system clock the size animations fall back on while the document's clock stands still.
  /// The AndroidX runs time motions on their one injected clock, so by default it never moves.
  var systemSeconds: @MainActor () -> TimeInterval = { 0 }
}

/// Plays `oracle` with no window: a session snapshot per frame at the oracle's clock, laid out by
/// `NativeSizeAnimationLayoutItem`s through the session's size animations, as a host's views lay
/// out; returns each oracle component's bounds per frame.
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
    // The reference's density is a document input (S9): a Swift host whose own density changes
    // reopens the session, so the harness reports the root's size only.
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

/// A component of an oracle document laid out as a host's view is: its container places it
/// through the session's size animations, and it arranges its own children in its laid-out size.
@MainActor
final class NativeSizeAnimationLayoutItem: @preconcurrency NativeAnimatedLayoutItem {
  var layoutNode: NativeLayoutNode
  let layoutChildren: [NativeSizeAnimationLayoutItem]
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
  var layoutAnimations: NativeLayoutAnimations?

  init(snapshot: NativeSwiftNodeSnapshot) {
    layoutNode = NativeLayoutNode(snapshot: snapshot)
    layoutChildren = snapshot.children.map(NativeSizeAnimationLayoutItem.init(snapshot:))
  }

  init(node: NativeLayoutNode, children: [NativeSizeAnimationLayoutItem] = []) {
    layoutNode = node
    layoutChildren = children
  }

  /// Takes the next frame's snapshot of the same tree, as a host's view updates in place.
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

  /// Lays this item and everything under it out, parents first, as a host's layout pass does.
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

/// The oracle of one width change animating over the default spec, frames 100 ms apart.
let sizeAnimationWidthOracle = "width-step100"
/// The frame before which the reference runs of `anim-off-mid`, `new-doc-mid` and `reopen-mid`
/// change the host: the width animation started on frame 3 is then running.
let sizeAnimationHostChangeFrame = 4
/// The oracle whose host opens `sizeAnimationNextDocumentName` mid-animation.
let sizeAnimationNewDocumentOracle = "new-doc-mid-step100"
let sizeAnimationNextDocumentName = "new-doc-mid-next"

/// The oracle documents are 100 x 100.
let sizeAnimationDocumentSize = CGSize(width: 100, height: 100)

/// The named float every oracle document lays its box out from.
let sizeAnimationHostValueName = "USER:v"

/// The density AndroidX's oracle runs start at.
private let sizeAnimationDefaultDensity: Float = 1
