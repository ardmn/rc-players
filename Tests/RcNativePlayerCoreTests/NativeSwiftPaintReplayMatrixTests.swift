import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The paint replay rules over an enumerated input space: 11 document features × 8 host calls
/// between a frame and its paint × 3 passes = 264 cells (`PaintReplayMatrix`).
///
/// Rules (approved 2026-12-10/11):
/// - A: a counter or cycle steps once per frame.
/// - B: forward reads settle without lag.
/// - C: a RUN_ACTION runs once per frame; its effects come only from the frame.
/// - D: a host write after a frame shows from the next frame; a paint before it draws the frame's
///   values.
/// - E: a paint never changes the session: later frames equal a session that never painted.
/// - F: a paint produces no effects.
/// - G: a frame whose snapshot throws leaves no state, values or effects.
///
/// Every cell plays a frame 20 wide, the frame under test laid out 40 wide, the host call, a
/// paint shown 60 wide and the next frame 40 wide. What each pass checks, by host call:
///
/// | Host call                 | laid-out frame                 | shown paint at 60           | next frame                 |
/// |---------------------------|--------------------------------|-----------------------------|----------------------------|
/// | none                      | spec; the frame's effects      | spec; no effects (F)        | spec; = never painted (E)  |
/// | host float write          | untested (1)                   | spec; = no write (D); F     | spec; = never painted (D,E)|
/// | host text write           | untested (1)                   | spec; = no write (D); F     | spec; = never painted (D,E)|
/// | repeat snapshot, same t   | = the frame; no effects (A, C) | spec; = no call; F          | spec; = never painted (E)  |
/// | releaseScroll             | untested (1)                   | spec; = no call (A, C); F   | spec; = never painted (E)  |
/// | particleSnapshot          | untested (1)                   | spec; = no call (A, C); F   | spec; = never painted (E)  |
/// | dispatchEvent             | untested (1)                   | spec; = no call (A, C); F   | spec; = never painted (E)  |
/// | throwing snapshot + retry | the failure leaves values and  | spec; = never failed (G); F | spec; = never painted (E,G)|
/// |                           | no effects; retry = never failed (G) |                       |                            |
///
/// (1) No rule applies: the call comes after the laid-out pass; the next frame checks what it
/// changes. 55 cells.
///
/// "spec" is the value the rules give each feature's draws (`Feature.expected`):
///
/// | Feature                         | spec value                         | rules   | golden                  |
/// |---------------------------------|------------------------------------|---------|-------------------------|
/// | RUN_ACTION value write          | width + host value                 | C, D    | yes                     |
/// | RUN_ACTION text append          | "a" + each frame's host text       | A, C, D | yes                     |
/// | cyclic x = x + 1 (unbound)      | frame number × step                | A       | one step a frame (R40)  |
/// | forward-read chain of 1         | width + 1                          | B       | yes                     |
/// | forward-read chain of 2         | width + 2                          | B       | settled frames (R40)    |
/// | AnimatedFloat tween, run copy   | none: AndroidX copies the untweened width, so only E and G | C, E | the tween's value (R40) |
/// | scroll position                 | width + 0, never dragged           | B, E    | no: the probe sends no touch |
/// | ComponentValue bound and read   | width                              | B       | yes                     |
/// | ComponentValue bound and unread | frame number × step                | A       | one step a frame (R40)  |
/// | canvas constant                 | width × (2 + host value)           | D       | yes                     |
/// | sound in RUN_ACTION             | one sound per frame                | C, F    | no: AndroidX refuses DATA_SOUND |
///
/// Every canvas also draws the host value and text, and all but the two counters draw the width,
/// so a paint at another width replays them. A document carries only the targets its calls need
/// (scroll box, particles, throwing text): each extra one changed how frames settle and hid the
/// two-link chain's lag.
///
/// Beyond the cells: a host write then a call that makes no frame (releaseScroll,
/// particleSnapshot, dispatchEvent) before the paint, 11 × 2 × 3 = 66 sequences (D, E); a
/// repeated or retried snapshot after a write is a frame, which shows the write. Goldens
/// (scripts/canvas-androidx-goldens, remote-core eea249910d72) back the calls AndroidX's probe can
/// make, none, a host float write and an event, at rest and mid-motion: 9 features × 3 × 2 = 54,
/// less 3 mid-motion two-link chain cells (R40). The text write, repeat, scroll, particle and
/// throwing calls have no AndroidX analogue (particles step in paint, ParticlesLoop.java:371; the
/// probe sets no named string and sends no touch). The paint's discarded sound synthesis costs
/// time only, which no cell observes.
@Suite struct NativeSwiftPaintReplayMatrixTests {
  typealias Matrix = PaintReplayMatrix
  typealias Spec = SizeAnimationPaintSpec
  typealias Shapes = CanvasAndroidXShapes
  typealias RunActionSpec = NativeSwiftRunActionSpecTests
  typealias Differential = NativeSwiftCanvasAndroidXDifferentialTests

  static func cells(_ pass: Matrix.Pass) -> [Matrix.Cell] {
    Matrix.testedCells.filter { $0.pass == pass }
  }

  /// The inputs of a frame the host values at load reach, `frames` frames after the start.
  static func atLoadHostValues(
    width: Float, frames: Int, timeSeconds: TimeInterval
  ) -> Matrix.FrameInputs {
    Matrix.FrameInputs(
      width: width, number: frames, timeSeconds: timeSeconds, hostValue: Matrix.hostValueAtLoad,
      hostTexts: Array(repeating: Matrix.hostTextAtLoad, count: frames))
  }

  @Test func everyCellIsTestedOrNamesWhyNot() {
    let untested = Matrix.allCells.filter { Matrix.untestedReason($0) != nil }

    #expect(Matrix.testedCells.count + untested.count == Matrix.allCells.count)
    #expect(untested.allSatisfy { $0.pass == .laidOut })
  }

  // MARK: The laid-out frame

  /// The laid-out frame draws the spec's values and delivers the frame's effects; a repeated
  /// snapshot of its instant draws the same and delivers none (A, C); a snapshot that throws
  /// leaves the values and no effects, and its retry plays as a session that never failed (G).
  @Test(arguments: cells(.laidOut))
  func theLaidOutFrameDrawsTheSpecAndOnlyItsEffects(_ cell: Matrix.Cell) throws {
    let feature = cell.feature

    switch cell.call {
    case .repeatSnapshot:
      let run = try Matrix.play(feature, cell.call, painting: false)

      #expect(run.callLaidOut == run.laidOut)
      #expect(run.callEffects.isEmpty)
      #expect(run.valuesAfterTheCall == run.valuesAfterTheFrame)
    case .throwingSnapshotThenRetry:
      let failed = try Matrix.play(feature, cell.call, painting: false)
      let neverFailed = try Matrix.play(feature, cell.call, painting: false, failing: false)
      let retried = Self.atLoadHostValues(
        width: Spec.laidOutWidth, frames: cell.call.framesBeforeThePaint,
        timeSeconds: Matrix.retrySeconds)

      #expect(
        failed.valuesAfterTheFailure?.without(Matrix.fontSizeID)
          == failed.valuesAfterTheFrame?.without(Matrix.fontSizeID))
      #expect(failed.failureEffects.isEmpty)
      #expect(failed.callLaidOut == neverFailed.callLaidOut)
      #expect(failed.callEffects == feature.effectsPerFrame)
      let retry = try #require(failed.callLaidOut)
      let expected = feature.expected(retried)
      #expect(retry.matches(expected), "\(retry) != \(String(describing: expected))")
    default:
      let run = try Matrix.play(feature, cell.call, painting: false)
      let frame = Self.atLoadHostValues(
        width: Spec.laidOutWidth, frames: Matrix.frameUnderTestNumber,
        timeSeconds: Matrix.frameSeconds)

      let expected = feature.expected(frame)
      #expect(run.laidOut.matches(expected), "\(run.laidOut) != \(String(describing: expected))")
      #expect(run.frameEffects == feature.effectsPerFrame)
    }
  }

  // MARK: The shown paint

  /// The paint at the shown width after any host call draws the frame's values at that width, as
  /// a session without the call (D, C; G for the retry), and produces no effects (F).
  @Test(arguments: cells(.shown))
  func theShownPaintDrawsTheFramesValuesAndNoEffects(_ cell: Matrix.Cell) throws {
    let feature = cell.feature
    let withoutTheCall =
      cell.call == .throwingSnapshotThenRetry
      ? try Matrix.play(feature, cell.call, painting: true, failing: false)
      : try Matrix.play(feature, .none, painting: true)
    let frame = Self.atLoadHostValues(
      width: Spec.shownWidth, frames: cell.call.framesBeforeThePaint,
      timeSeconds: cell.call.paintedFrameSeconds)

    let run = try Matrix.play(feature, cell.call, painting: true)

    let shown = try #require(run.shown)
    let expected = feature.expected(frame)
    #expect(shown.matches(expected), "\(shown) != \(String(describing: expected))")
    #expect(run.shown == withoutTheCall.shown)
    #expect(run.paintEffects.isEmpty)
  }

  // MARK: The next frame

  /// The frame after a paint draws and stores what a session that never painted does (E), with
  /// any host write shown (D) and one frame's effects (C).
  @Test(arguments: cells(.nextFrame))
  func theNextFrameEqualsASessionThatNeverPainted(_ cell: Matrix.Cell) throws {
    let feature = cell.feature
    let framesBefore = cell.call.framesBeforeThePaint
    let next = Matrix.FrameInputs(
      width: Spec.laidOutWidth, number: framesBefore + 1, timeSeconds: Matrix.nextFrameSeconds,
      hostValue: cell.call.hostValueAfter,
      hostTexts: Array(repeating: Matrix.hostTextAtLoad, count: framesBefore)
        + [cell.call.hostTextAfter])
    let neverPainted = try Matrix.play(feature, cell.call, painting: false)

    let painted = try Matrix.play(feature, cell.call, painting: true)

    let expected = feature.expected(next)
    #expect(painted.next.matches(expected), "\(painted.next) != \(String(describing: expected))")
    #expect(painted.next == neverPainted.next)
    #expect(painted.valuesAfterTheNextFrame == neverPainted.valuesAfterTheNextFrame)
    #expect(painted.nextEffects == feature.effectsPerFrame)
  }

  // MARK: A host write, then another call

  /// A host write followed by a call that makes no frame stays out of the paint (D), and the next
  /// frame equals a session that never painted (E).
  @Test(arguments: Matrix.writesThenCalls)
  func aHostWriteThenAnotherCallStaysOutOfThePaint(_ sequence: Matrix.WriteThenCall) throws {
    let feature = sequence.feature
    let withoutTheWrite = try Matrix.play(feature, [sequence.call], painting: true)
    let neverPainted = try Matrix.play(feature, [sequence.write, sequence.call], painting: false)

    let run = try Matrix.play(feature, [sequence.write, sequence.call], painting: true)

    #expect(run.shown == withoutTheWrite.shown)
    #expect(run.paintEffects.isEmpty)
    #expect(run.next == neverPainted.next)
    #expect(run.valuesAfterTheNextFrame == neverPainted.valuesAfterTheNextFrame)
  }

  // MARK: Goldens

  /// A feature draws what AndroidX draws with the host calls its probe makes, at rest and
  /// mid-motion (goldens shape-paintReplayMatrix-*), less the R40 counter and tween deviations.
  @Test(arguments: Matrix.goldenCells.filter { $0.untestedReason == nil })
  func aGoldenCellDrawsWhatAndroidXDraws(_ cell: Matrix.GoldenCell) throws {
    let golden = try Shapes.golden(cell.shapeName)
    let frames = cell.comparedFrames(golden)

    let (swift, androidX) = try RunActionSpec.replay(cell.shapeName, golden)

    #expect(!frames.isEmpty)
    let expected = { (frame: Int) in
      cell.expected(androidX[frame], frame: golden.paints[frame].frame)
    }
    guard cell.feature == .tween, let resize = Differential.resizeIndex(golden.paints) else {
      #expect(frames.map { swift[$0] } == frames.map(expected))
      return
    }
    let (beforeTheResize, afterTheResize) = (
      frames.filter { $0 < resize }, frames.filter { $0 >= resize }
    )
    #expect(beforeTheResize.map { swift[$0] } == beforeTheResize.map(expected))
    withKnownIssue(Self.tweenRetargetIssue) {
      #expect(afterTheResize.map { swift[$0] } == afterTheResize.map(expected))
    }
  }

  static let tweenRetargetIssue: Comment =
    "A run action reading a tween retargets it to the shown width in AndroidX; decision pending, tracked separately"

  // MARK: Two writers around a read before the canvas

  /// `k := 3w; y := k + c; k := 5w` before the canvas; the canvas writes `c := w` and draws `y`.
  static let writtenTwiceID = 730
  static let readBetweenTheWritersID = 731
  static let canvasWidthCopyID = 732
  static let firstWriterFactor: Float = 3
  static let secondWriterFactor: Float = 5

  static let twoWritersAroundAnOutsideRead = CanvasWireOrderMatrix.layoutDocument(
    prelude: { document in
      let width = FloatWord.variable(CanvasWireOrderMatrix.widthID)
      document.floatExpression(writtenTwiceID, [width, .literal(firstWriterFactor), .multiply])
      document.floatExpression(
        readBetweenTheWritersID, [.variable(writtenTwiceID), .variable(canvasWidthCopyID), .add])
      document.floatExpression(writtenTwiceID, [width, .literal(secondWriterFactor), .multiply])
    },
    canvas: { canvas in
      canvas.floatExpression(canvasWidthCopyID, [.variable(CanvasWireOrderMatrix.widthID)])
      canvas.drawRect(widthFrom: readBetweenTheWritersID)
    })

  /// Settled at rest, the read between two writers draws the first writer plus the canvas's copy
  /// read forward, 4w, in wire order. R40: AndroidX draws the later writer, 6w, as its root
  /// operations follow listeners (golden shape-twoWritersAroundAnOutsideReadInLayout).
  @Test func aSettledReadBetweenTwoWritersDrawsTheFirstWriter() throws {
    let shape = Shapes.twoWritersAroundAnOutsideReadInLayout
    let golden = try Shapes.golden(shape)
    let settled = Matrix.settledFrames(golden)

    let (swift, androidX) = try RunActionSpec.replay(shape, golden)

    let plusCopy = { (factor: Float) in
      settled.map { [golden.paints[$0].layoutWidth.map { $0 * (factor + 1) }] }
    }
    #expect(!settled.isEmpty)
    #expect(settled.map { androidX[$0].rightEdges } == plusCopy(Self.secondWriterFactor))
    #expect(settled.map { swift[$0].rightEdges } == plusCopy(Self.firstWriterFactor))
  }
}
