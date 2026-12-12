import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// Canvas cells outside the step alphabet: a host write, a clock-driven matrix, a function-body
/// matrix, two writers at one id, a counter, a cycle and a document without layout.
extension NativeSwiftSizeAnimationPaintOrderTests {

  /// The named float a host writes, its value before the write and the value it writes.
  private static let hostFloatID = 350
  private static let hostFloatName = "hostFloat"
  private static let initialHostFloat: Float = 3
  private static let hostWrittenFloat: Float = 13

  /// A canvas whose `PaintData` and two rects read the host float, and whose first rect reads the
  /// width, so a paint mid-motion replays the canvas.
  private static func hostFloatSession() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { document in
        document.floatConstant(hostFloatID, initialHostFloat)
        document.namedVariable(
          id: hostFloatID, type: NativeSwiftNamedVariableType.float, name: hostFloatName)
      },
      canvas: { canvas in
        for step in hostFloatProgram { write(step, into: canvas) }
      })
  }

  private static let hostFloatProgram: [Step] = [
    .paintStrokeWidth(register: hostFloatID),
    .writeFromWidth(register: register, scale: unitScale, offset: noOffset),
    .read(register: register), .read(register: hostFloatID), .read(register: hostFloatID),
  ]

  /// The host float values one paint of `hostFloatProgram` drew: every stroke width, then the
  /// right edges of the rects that read it.
  private static func hostFloatReads(_ commands: [NativeSwiftDrawCommandSnapshot]) -> [Float] {
    let rects = commands.filter { $0.kind == NativeSwiftDrawKind.rect }
    return rects.map(\.strokeWidth) + Spec.rectRightEdges(rects).dropFirst()
  }

  /// A host write is shown by the host's next frame; AndroidX invalidates and repaints, and every
  /// op re-reads the one state in order (CanvasLayout.java:214-229@eea249910d72).
  @Test func aHostWriteReachesEveryReaderOfTheNextFrameMidMotion() throws {
    let host = try Self.hostFloatSession()
    _ = try host.paint(boxWidth: Spec.shownWidth)
    #expect(host.session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))

    try host.layOut()
    let painted = try host.paint(boxWidth: Spec.shownWidth)

    #expect(Self.hostFloatReads(painted).allSatisfy { $0 == Self.hostWrittenFloat })
    #expect(Spec.rectRightEdges(painted).first == Spec.shownWidth)
  }

  @Test func aHostWriteReachesEveryReaderOfTheNextFrameAtRest() throws {
    let host = try Self.hostFloatSession()
    #expect(host.session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))

    let laidOut = try host.layOut()

    #expect(Self.hostFloatReads(laidOut).allSatisfy { $0 == Self.hostWrittenFloat })
  }

  /// Between a host write and the next frame a paint shows one frame: never a mix of the value
  /// before the write and the written one.
  @Test func aPaintBetweenAHostWriteAndTheNextFrameShowsOneValue() throws {
    let host = try Self.hostFloatSession()
    _ = try host.paint(boxWidth: Spec.shownWidth)
    #expect(host.session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))

    let reads = Self.hostFloatReads(try host.paint(boxWidth: Spec.shownWidth))

    #expect(Set(reads).count == 1, "\(reads)")
    #expect(Set(reads).isSubset(of: [Self.initialHostFloat, Self.hostWrittenFloat]), "\(reads)")
  }

  /// The matrix a clock drives, and a frame half a second after `KotlinReference.epochMillis`,
  /// where CONTINUOUS_SEC is `KotlinReference.continuousSeconds`.
  private static let timedMatrixID = 347
  private static let frameIntervalSeconds: TimeInterval = 0.5
  private static let millisecondsPerSecond: Double = 1_000
  private static let firstFrameClock = NativeSwiftWallClock(
    epochMillis: KotlinReference.epochMillis)
  private static let secondFrameClock = NativeSwiftWallClock(
    epochMillis: KotlinReference.epochMillis + Int64(frameIntervalSeconds * millisecondsPerSecond))

  /// A canvas multiplying the clock-driven matrix before the `MatrixExpression` that computes it,
  /// then drawing the product's x, after a frame at `firstFrameClock`.
  private static func timedMatrixSession() throws -> Spec.HostFrames {
    let host = try Spec.laidOutSession(
      values: { document in
        writeValues(document)
        document.matrixTranslate(
          timedMatrixID, x: .literal(initialWidthMatrixTranslation), y: .literal(noTranslationY))
      },
      canvas: { canvas in
        canvas.multiply(timedMatrixID, by: matrixInput, into: registerIDs)
        canvas.matrixTranslate(
          timedMatrixID, x: .variable(NativeSwiftSystemVariables.continuousSeconds),
          y: .literal(noTranslationY))
        canvas.drawRect(widthFrom: register)
      })
    try host.layOut(wallClock: firstFrameClock)
    return host
  }

  /// The product's x on the second frame: the matrix of that frame, as the layout pass runs the
  /// canvas at the frame's time before its paint (forward-read probe, out-resize.txt).
  private static let secondFrameProductX =
    matrixInput[0] + KotlinReference.continuousSeconds + Float(frameIntervalSeconds)

  @Test func aMatrixProductBeforeItsClockDrivenMatrixIsNotAFrameBehindAtRest() throws {
    let host = try Self.timedMatrixSession()

    let laidOut = try host.layOut(
      timeSeconds: Self.frameIntervalSeconds, wallClock: Self.secondFrameClock)

    #expect(Spec.rectRightEdges(laidOut) == [Self.secondFrameProductX])
  }

  @Test func aMatrixProductBeforeItsClockDrivenMatrixIsNotAFrameBehindMidMotion() throws {
    let host = try Self.timedMatrixSession()
    try host.layOut(timeSeconds: Self.frameIntervalSeconds, wallClock: Self.secondFrameClock)

    let painted = try host.paint(boxWidth: Spec.shownWidth)

    #expect(Spec.rectRightEdges(painted) == [Self.secondFrameProductX])
  }

  /// A `FloatFunctionDefine` whose body computes a matrix from the box width; body ops register
  /// their listeners like top-level ones (CoreDocument.java:1548-1562, MatrixExpression.java:89-93,
  /// MatrixVectorMath.java:76-84@eea249910d72), so the product follows the width.
  private static let widthFunctionID = 360
  private static let widthFunctionArgumentID = 361
  private static let functionMatrixID = 362

  private static func functionMatrixSession() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { document in
        writeValues(document)
        document.floatFunction(widthFunctionID, argumentID: widthFunctionArgumentID) { body in
          body.matrixTranslate(
            functionMatrixID, x: .variable(Spec.widthID), y: .literal(noTranslationY))
        }
        document.multiply(functionMatrixID, by: matrixInput, into: registerIDs)
      },
      canvas: { $0.drawRect(widthFrom: register) })
  }

  private static let functionBodyMatrixIssue: Comment =
    "pre-existing: matrix ops inside a FloatFunctionDefine body are refused; fixed separately"

  @Test func aMatrixFromAFunctionBodyFollowsTheShownWidthMidMotion() throws {
    withKnownIssue(Self.functionBodyMatrixIssue) {
      let host = try Self.functionMatrixSession()
      _ = try host.paint(boxWidth: Spec.shownWidth)

      let painted = try host.paint(boxWidth: Spec.shownWidth)

      #expect(Spec.rectRightEdges(painted) == [Self.matrixInput[0] + Spec.shownWidth])
    }
  }

  @Test func aMatrixFromAFunctionBodyFollowsTheLaidOutWidthAtRest() throws {
    withKnownIssue(Self.functionBodyMatrixIssue) {
      let host = try Self.functionMatrixSession()
      _ = try host.paint(boxWidth: Spec.shownWidth)

      let laidOut = try host.layOut()

      #expect(Spec.rectRightEdges(laidOut) == [Self.matrixInput[0] + Spec.laidOutWidth])
    }
  }

  /// A bitmap, and one id that a canvas float constant and the bitmap's width attribute both
  /// write. Inside a canvas both run in wire order every paint, so each draw sees the nearest
  /// earlier write (CyclesProbe, review-kit/research/androidx-logs/out-bitmap*-{rest,resize}.txt).
  private static let bitmapID = 370
  private static let bitmapSide = 4
  private static let sharedSizeID = 371

  private static func sizeWritersSession(constantFirst: Bool) throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { $0.opaqueBitmap(bitmapID, side: bitmapSide) },
      canvas: { canvas in
        let writers: [(Writer) -> Void] = [
          { $0.floatConstant(sharedSizeID, independentConstant) },
          { $0.imageWidth(sharedSizeID, of: bitmapID) },
        ]
        for writer in constantFirst ? writers : writers.reversed() {
          writer(canvas)
          canvas.drawRect(widthFrom: sharedSizeID)
        }
      })
  }

  /// The right edges each order draws: the constant, then the width, or the reverse.
  private static func sizeWriterEdges(constantFirst: Bool) -> [Float] {
    let edges = [independentConstant, Float(bitmapSide)]
    return constantFirst ? edges : edges.reversed()
  }

  @Test(arguments: [true, false])
  func aFloatConstantAndABitmapWidthAtOneIDPaintInWireOrderMidMotion(constantFirst: Bool) throws {
    let host = try Self.sizeWritersSession(constantFirst: constantFirst)
    _ = try host.paint(boxWidth: Spec.shownWidth)

    let painted = try host.paint(boxWidth: Spec.shownWidth)

    #expect(Spec.rectRightEdges(painted) == Self.sizeWriterEdges(constantFirst: constantFirst))
  }

  @Test(arguments: [true, false])
  func aFloatConstantAndABitmapWidthAtOneIDPaintInWireOrderAtRest(constantFirst: Bool) throws {
    let host = try Self.sizeWritersSession(constantFirst: constantFirst)
    _ = try host.paint(boxWidth: Spec.shownWidth)

    let laidOut = try host.layOut()

    #expect(Spec.rectRightEdges(laidOut) == Self.sizeWriterEdges(constantFirst: constantFirst))
  }

  /// A counter `c = c + 1` beside a two-write forward chain. R40: AndroidX steps once per pass, so
  /// twice per animated frame (layout + paint; androidx-logs/out-counter-resize.txt); we step once
  /// per frame, as AndroidX does at rest, and the chain still settles (see `chainCases`).
  private static let counterID = 380
  private static let counterStep: Float = 1
  private static let counterProgram: [Step] = [
    .writeFromRegister(register: counterID, source: counterID, offset: counterStep),
    .read(register: counterID),
    .read(register: register),
    .writeFromRegister(register: register, source: otherRegister, offset: offsets[0]),
    .writeFromWidth(register: otherRegister, scale: unitScale, offset: offsets[0]),
  ]

  private static func counterSession(_ program: [Step] = counterProgram) throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { document in
        writeValues(document)
        document.floatConstant(counterID, 0)
      },
      canvas: { canvas in
        for step in program { write(step, into: canvas) }
      })
  }

  /// The chain's settled laid-out value, which every frame of `counterProgram` draws.
  private static let settledChainEdge = Spec.laidOutWidth + offsets[0] + offsets[0]

  /// The chain mid-motion, settled at the shown width on every frame. R40 (Ardmn, 2026-12-10, "no
  /// jerks"): AndroidX shows it a frame late (golden canvasInLayout-forwardChain-none-drawBefore,
  /// frames 6-19: its rest line, width + 2, at the previous frame's shown width).
  private static let chainEdgeAtShownWidth = Spec.shownWidth + offsets[0] + offsets[0]

  /// Whether two consecutive frames of `counterProgram` drew the counter one step apart and the
  /// chain at `earlierChain` then `laterChain`.
  private static func isOneCounterStep(
    from earlier: [Float], to later: [Float], earlierChain: Float, laterChain: Float
  ) -> Bool {
    later.count == 2 && earlier.count == 2 && later[0] - earlier[0] == counterStep
      && earlier[1] == earlierChain && later[1] == laterChain
  }

  /// The right edges the canvas draws on frame `frame`, one `frameIntervalSeconds` apart: laid
  /// out at rest; mid-motion, laid out and then painted at the shown width.
  private static func frameEdges(
    _ host: Spec.HostFrames, frame: Int, midMotion: Bool
  ) throws -> [Float] {
    let laidOut = try host.layOut(timeSeconds: Double(frame) * frameIntervalSeconds)
    guard midMotion else { return Spec.rectRightEdges(laidOut) }

    return Spec.rectRightEdges(try host.paint(boxWidth: Spec.shownWidth))
  }

  @Test func aCounterBesideAForwardChainStepsOncePerFrameMidMotion() throws {
    let host = try Self.counterSession()
    let earlier = try Self.frameEdges(host, frame: 1, midMotion: true)

    let later = try Self.frameEdges(host, frame: 2, midMotion: true)

    #expect(
      Self.isOneCounterStep(
        from: earlier, to: later, earlierChain: Self.chainEdgeAtShownWidth,
        laterChain: Self.chainEdgeAtShownWidth),
      "\(earlier) then \(later)")
  }

  @Test func aCounterBesideAForwardChainStepsOncePerFrameAtRest() throws {
    let host = try Self.counterSession()
    let earlier = try Self.frameEdges(host, frame: 1, midMotion: false)

    let later = try Self.frameEdges(host, frame: 2, midMotion: false)

    #expect(
      Self.isOneCounterStep(
        from: earlier, to: later, earlierChain: Self.settledChainEdge,
        laterChain: Self.settledChainEdge),
      "\(earlier) then \(later)")
  }

  /// `draw c; c = c + 1`, then a draw of `c` that shows the step. At rest AndroidX steps once a
  /// frame and the first draw shows `c` before the step (golden canvasInLayout-selfCounter-none-
  /// drawBefore frames 1-5 and 23-28, one below drawAfter's). R40: the same mid-motion.
  private static let counterReadBeforeItsStep: [Step] = [
    .read(register: counterID),
    .writeFromRegister(register: counterID, source: counterID, offset: counterStep),
    .read(register: counterID),
  ]

  /// Whether each frame drew the counter, then the counter one step on, and each frame's first
  /// draw is one step past the previous frame's.
  private static func stepsOncePerFrameAfterItsDraw(_ frames: [[Float]]) -> Bool {
    let drawnBeforeTheStep = frames.compactMap(\.first)
    return frames.allSatisfy { $0.count == 2 && $0[1] - $0[0] == counterStep }
      && zip(drawnBeforeTheStep, drawnBeforeTheStep.dropFirst()).allSatisfy {
        $1 - $0 == counterStep
      }
  }

  @Test func aCounterDrawnBeforeItsStepStepsOncePerFrameMidMotionAndOnLanding() throws {
    let host = try Self.counterSession(Self.counterReadBeforeItsStep)
    let midMotion = try [1, 2].map { try Self.frameEdges(host, frame: $0, midMotion: true) }

    let landing = try Self.frameEdges(host, frame: 3, midMotion: false)

    #expect(Self.stepsOncePerFrameAfterItsDraw(midMotion + [landing]), "\(midMotion), \(landing)")
  }

  /// `counterReadBeforeItsStep` beside a two-write forward chain: the first draw of `c` reads it
  /// before its write, yet shows `c` before this frame's step, not a settled value.
  private static let counterReadBeforeItsStepBesideAForwardChain: [Step] =
    counterReadBeforeItsStep + [
      .read(register: register),
      .writeFromRegister(register: register, source: otherRegister, offset: offsets[0]),
      .writeFromWidth(register: otherRegister, scale: unitScale, offset: offsets[0]),
    ]

  /// Where a frame of `counterReadBeforeItsStep` draws the counter after its step.
  private static let counterAfterItsStepIndex = 1

  /// The counter at the end of the frame `host` shows. The first frame is a measure frame with
  /// more than one pass, so later frames count from it.
  private static func counterAtTheEndOfTheFrame(_ host: Spec.HostFrames) throws -> Float {
    try #require(Spec.rectRightEdges(try host.commands()).dropFirst(counterAfterItsStepIndex).first)
  }

  /// The counter before its one step on `frame`, frames counted from the one that ended at `start`.
  private static func counterBeforeItsStep(onFrame frame: Int, after start: Float) -> Float {
    start + Float(frame - 1) * counterStep
  }

  @Test func aCounterDrawnBeforeItsStepBesideAForwardChainShowsItsValueBeforeTheStepMidMotion()
    throws
  {
    let host = try Self.counterSession(Self.counterReadBeforeItsStepBesideAForwardChain)
    let counterAfterTheFirstFrame = try Self.counterAtTheEndOfTheFrame(host)
    let frames = [1, 2]

    let drawn = try frames.map { try Self.frameEdges(host, frame: $0, midMotion: true) }

    let expected = frames.map { frame in
      let beforeTheStep = Self.counterBeforeItsStep(
        onFrame: frame, after: counterAfterTheFirstFrame)
      return [beforeTheStep, beforeTheStep + Self.counterStep, Self.chainEdgeAtShownWidth]
    }
    #expect(drawn == expected, "\(drawn) expected \(expected)")
  }

  /// `draw r; r = w + 0.5`: a forward read with no clock and no counter. AndroidX paints again
  /// only when something asks (CoreDocument.java:2276-2280@eea249910d72); a write never asks.
  private static let forwardReadWithoutClockOrCounter: [Step] = [
    .read(register: register),
    .writeFromWidth(register: register, scale: unitScale, offset: offsets[0]),
  ]

  /// Frames laid out with nothing changed but the time: each one's paint snapshot version, which
  /// a reused frame keeps, and the right edges it draws.
  private static func unchangedFrames(
    _ host: Spec.HostFrames, frames: [Int]
  ) throws -> [(version: UInt64, edges: [Float])] {
    try frames.map { frame in
      let laidOut = try host.layOut(timeSeconds: Double(frame) * frameIntervalSeconds)
      return (host.frame.componentPaintSnapshotVersion, Spec.rectRightEdges(laidOut))
    }
  }

  @Test func aSettledForwardReadReusesItsFrameWhileNothingChanges() throws {
    let host = try Self.hostFrames(Self.forwardReadWithoutClockOrCounter)
    try host.layOut(timeSeconds: Self.frameIntervalSeconds)
    let settledVersion = host.frame.componentPaintSnapshotVersion

    let later = try Self.unchangedFrames(host, frames: [2, 3])

    #expect(later.map(\.version) == [settledVersion, settledVersion])
    let settledEdges = [Spec.laidOutWidth + Self.offsets[0]]
    #expect(later.map(\.edges) == [settledEdges, settledEdges])
  }

  @Test func aCanvasCounterIsNeverServedAReusedFrame() throws {
    let host = try Self.counterSession(Self.counterReadBeforeItsStepBesideAForwardChain)
    let counterAfterTheFirstFrame = try Self.counterAtTheEndOfTheFrame(host)
    let frames = [1, 2, 3]

    let later = try Self.unchangedFrames(host, frames: frames)

    #expect(Set(later.map(\.version)).count == frames.count, "\(later.map(\.version))")
    #expect(
      later.compactMap(\.edges.first)
        == frames.map { Self.counterBeforeItsStep(onFrame: $0, after: counterAfterTheFirstFrame) })
  }

  /// A forward cycle `r = s + 1; s = r + 1` after a draw of `r`. AndroidX has no cycle guard and
  /// runs it once per pass, so r grows by two per paint at rest (CyclesProbe,
  /// review-kit/research/androidx-logs/out-cycle-{rest,resize}.txt); we expect that per frame, never settling.
  private static let cycleProgram: [Step] = [
    .read(register: register),
    .writeFromRegister(register: register, source: otherRegister, offset: offsets[1]),
    .writeFromRegister(register: otherRegister, source: register, offset: offsets[1]),
  ]
  private static let cycleGrowthPerFrame = offsets[1] + offsets[1]

  @Test func aForwardCycleGrowsByOneRoundPerFrameMidMotion() throws {
    let host = try Self.hostFrames(Self.cycleProgram)
    let earlier = try Self.frameEdges(host, frame: 1, midMotion: true)

    let later = try Self.frameEdges(host, frame: 2, midMotion: true)

    #expect(zip(earlier, later).map { $1 - $0 } == [Self.cycleGrowthPerFrame])
  }

  @Test func aForwardCycleGrowsByOneRoundPerFrameAtRest() throws {
    let host = try Self.hostFrames(Self.cycleProgram)
    let earlier = try Self.frameEdges(host, frame: 1, midMotion: false)

    let later = try Self.frameEdges(host, frame: 2, midMotion: false)

    #expect(zip(earlier, later).map { $1 - $0 } == [Self.cycleGrowthPerFrame])
  }

  /// A tween the canvas draws, its target `H + 1` and `H`, which the host writes by id.
  private static let tweenedID = 400
  private static let tweenTargetID = 401
  private static let tweenHostID = 402
  /// `H` at open, the `+ 1` of the target, and what the host writes to `H` once the tween rests.
  private static let tweenHostInitial: Float = 0
  private static let tweenTargetOffset: Float = 1
  private static let tweenHostWritten: Float = 50
  private static let tweenSeconds: Float = 1
  private static let linearTween = [
    Writer.literal(tweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
  ]
  /// Frames before the host write, then frames across the tween it starts and after it lands.
  private static let tweenFramesBeforeWrite: [TimeInterval] = [0, 0.5]
  private static let tweenFramesAfterWrite: [TimeInterval] = [1, 1.25, 1.5, 2, 2.5]

  /// The canvas draws the tween of `H + 1`; the target is written before or after the tween.
  private static func tweenDocument(targetFirst: Bool) -> Data {
    Spec.document(
      values: { values in
        values.floatConstant(tweenHostID, tweenHostInitial)
        let writers: [(Writer) -> Void] = [
          {
            $0.floatExpression(
              tweenTargetID, [.variable(tweenHostID), .literal(tweenTargetOffset), .add])
          },
          { $0.animatedFloat(tweenedID, .variable(tweenTargetID), animation: linearTween) },
        ]
        for writer in targetFirst ? writers : writers.reversed() { writer(values) }
      },
      canvas: { $0.drawRect(widthFrom: tweenedID) })
  }

  /// The right edges the canvas draws at each frame, the host writing `H` after the frames before
  /// the write.
  private static func tweenFrameEdges(targetFirst: Bool) throws -> [[Float]] {
    let session = try NativeSwiftDocumentSession.open(
      data: tweenDocument(targetFirst: targetFirst))
    func edges(at timeSeconds: TimeInterval) throws -> [Float] {
      let frame = try session.snapshot(
        timeSeconds: timeSeconds, measuredComponents: Spec.box(width: Spec.laidOutWidth))
      return Spec.rectRightEdges(try #require(Spec.node(Spec.canvasID, in: frame.root)).commands)
    }
    let beforeWrite = try tweenFramesBeforeWrite.map(edges)
    #expect(session.setFloat(tweenHostWritten, forID: tweenHostID))
    return try beforeWrite + tweenFramesAfterWrite.map(edges)
  }

  /// A tween whose target is written later in wire order draws, frame by frame, what it draws with
  /// its target written first: the chain settles with no lag (canvas wire-order design).
  @Test func aTweenOfALaterTargetDrawsAsWithItsTargetFirst() throws {
    let targetFirst = try Self.tweenFrameEdges(targetFirst: true)

    let targetLater = try Self.tweenFrameEdges(targetFirst: false)

    #expect(targetLater == targetFirst)
  }

  /// Opening the document starts no tween: before any write, every frame draws the target.
  @Test func aTweenOfALaterTargetRestsAtItsTargetFromOpen() throws {
    let frames = try Self.tweenFrameEdges(targetFirst: false)

    let beforeWrite = frames.prefix(Self.tweenFramesBeforeWrite.count)

    let target = Self.tweenHostInitial + Self.tweenTargetOffset
    #expect(beforeWrite.allSatisfy { $0 == [target] }, "\(beforeWrite)")
  }

  /// A tween the canvas draws and the later id its target reads, which reads the tween back.
  private static let selfTargetedTweenID = 504
  private static let tweenReadBackID = 505
  /// `X = T + 10`: the offset the read-back adds to the tween.
  private static let readBackOffset: Float = 10
  /// `T = tween(X > 50 ? 0 : 100)`: the threshold and the two targets it picks between.
  private static let pingPongThreshold: Float = 50
  private static let pingPongTargetAbove: Float = 0
  private static let pingPongTargetAtOrBelow: Float = 100
  /// The frame times both AndroidX and these tests paint, in seconds.
  private static let readBackFrames: [TimeInterval] = [0, 0.5, 1, 1.5, 2, 3]

  /// The rect widths each frame draws for `rect(T); T = tween(target); X = readBack`, every
  /// operation inside one canvas.
  private static func readBackFrameWidths(
    target: [FloatWord], readBack: [FloatWord]
  ) throws -> [[Float]] {
    let document = ResolutionTestDocument.data { document in
      document.root { root in
        root.canvas(componentID: Spec.canvasID) { canvas in
          canvas.drawRect(widthFrom: selfTargetedTweenID)
          canvas.animatedFloat(selfTargetedTweenID, target, animation: linearTween)
          canvas.floatExpression(tweenReadBackID, readBack)
        }
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document)
    return try readBackFrames.map { try session.snapshot(timeSeconds: $0).drawnWidths }
  }

  /// `rect(T); T = tween(X); X = T + 10` draws AndroidX's frames at eea249910d72: one pass of the
  /// canvas per paint restarts the tween toward the read-back before the next paint
  /// (review-kit/research/androidx-logs/out-tweencycle-tween.txt, TweenCycleProbe.java).
  @Test func aTweenWhoseTargetReadsItBackDrawsAndroidXsFrames() throws {
    let frames = try Self.readBackFrameWidths(
      target: [.variable(Self.tweenReadBackID)],
      readBack: [.variable(Self.selfTargetedTweenID), .literal(Self.readBackOffset), .add])

    let androidXWidths: [Float] = [0, 0, 5, 10, 15, 20]
    #expect(frames == androidXWidths.map { [$0] })
  }

  /// `rect(T); T = tween(X > 50 ? 0 : 100); X = T` swings as AndroidX's frames at eea249910d72
  /// (review-kit/research/androidx-logs/out-tweencycle-pingpong.txt, TweenCycleProbe.java).
  @Test func aPingPongTweenOfItsOwnReadBackDrawsAndroidXsFrames() throws {
    let ifElse = FloatWord.operation(NativeSwiftFloatOperator.ifElse)
    let frames = try Self.readBackFrameWidths(
      target: [
        .literal(Self.pingPongTargetAtOrBelow), .literal(Self.pingPongTargetAbove),
        .variable(Self.tweenReadBackID), .literal(Self.pingPongThreshold), .subtract, ifElse,
      ],
      readBack: [.variable(Self.selfTargetedTweenID)])

    let androidXWidths: [Float] = [100, 100, 50, 0, 50, 100]
    #expect(frames == androidXWidths.map { [$0] })
  }

  /// The two constants the probe writes to one id, and any document size.
  private static let legacyConstants: [Float] = [10, 20]
  private static let legacyDocumentSide = 100

  /// A document without layout drawing at its root: `x = 10; rect(x); x = 20; rect(x)`. AndroidX
  /// applies top-level constants once at load, last write wins, and repaints only draws
  /// (CoreDocument.java:1620, 2477-2490; review-kit/research/androidx-logs/out-legacy-rest.txt).
  @Test func aDocumentWithoutLayoutDrawsTheLastConstantOnEveryFrame() throws {
    let document = Writer()
    document.header(width: Self.legacyDocumentSide, height: Self.legacyDocumentSide)
    for constant in Self.legacyConstants {
      document.floatConstant(Self.register, constant)
      document.drawRect(widthFrom: Self.register)
    }
    let session = try NativeSwiftDocumentSession.open(data: document.data)
    let lastConstantTwice = Array(repeating: try #require(Self.legacyConstants.last), count: 2)

    let first = Spec.rectRightEdges(try session.snapshot().root.commands)
    let second = Spec.rectRightEdges(try session.snapshot().root.commands)

    #expect(first == lastConstantTwice)
    #expect(second == lastConstantTwice)
  }
}
