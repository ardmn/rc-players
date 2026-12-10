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

  /// A canvas whose `PaintData` and two rects all read the host float.
  private static func hostFloatSession() throws -> NativeSwiftDocumentSession {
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
    .paintStrokeWidth(register: hostFloatID), .read(register: hostFloatID),
    .read(register: hostFloatID),
  ]

  /// AndroidX writes a host value into its one state and every op re-reads it in order on the next
  /// paint (CanvasLayout.java:214-229@eea249910d72): each reader shows the written value.
  private static let hostWrittenDraws = Array(
    repeating: Drawn.rect(
      rightEdge: hostWrittenFloat, color: nil, strokeWidth: hostWrittenFloat),
    count: 2)

  @Test func aHostWriteBetweenSnapshotAndPaintReachesEveryReaderOfThePaint() throws {
    let session = try Self.hostFloatSession()
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))
    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(Self.observedDraws(painted, of: Self.hostFloatProgram) == Self.hostWrittenDraws)
  }

  @Test func aHostWriteReachesEveryReaderOfTheNextSnapshot() throws {
    let session = try Self.hostFloatSession()

    #expect(session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))
    let laidOut = try Spec.laidOutCommands(session)

    #expect(Self.observedDraws(laidOut, of: Self.hostFloatProgram) == Self.hostWrittenDraws)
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
  private static func timedMatrixSession() throws -> NativeSwiftDocumentSession {
    let session = try Spec.laidOutSession(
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
    _ = try session.snapshot(
      timeSeconds: 0, wallClock: firstFrameClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))
    return session
  }

  /// The product's x on the second frame: the matrix of that frame, as the layout pass runs the
  /// canvas at the frame's time before its paint (forward-read probe, out-resize.txt).
  private static let secondFrameProductX =
    matrixInput[0] + KotlinReference.continuousSeconds + Float(frameIntervalSeconds)

  @Test func aMatrixProductBeforeItsClockDrivenMatrixIsNotAFrameBehindAtRest() throws {
    let session = try Self.timedMatrixSession()

    let snapshot = try session.snapshot(
      timeSeconds: Self.frameIntervalSeconds, wallClock: Self.secondFrameClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))

    let canvas = try #require(Spec.node(Spec.canvasID, in: snapshot.root))
    #expect(Spec.rectRightEdges(canvas.commands) == [Self.secondFrameProductX])
  }

  @Test func aMatrixProductBeforeItsClockDrivenMatrixIsNotAFrameBehindMidMotion() throws {
    let session = try Self.timedMatrixSession()
    _ = try session.snapshot(
      timeSeconds: Self.frameIntervalSeconds, wallClock: Self.secondFrameClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))

    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(Spec.rectRightEdges(painted) == [Self.secondFrameProductX])
  }

  /// A `FloatFunctionDefine` whose body computes a matrix from the box width; body ops register
  /// their listeners like top-level ones (CoreDocument.java:1548-1562, MatrixExpression.java:89-93,
  /// MatrixVectorMath.java:76-84@eea249910d72), so the product follows the width.
  private static let widthFunctionID = 360
  private static let widthFunctionArgumentID = 361
  private static let functionMatrixID = 362

  private static func functionMatrixSession() throws -> NativeSwiftDocumentSession {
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
      let session = try Self.functionMatrixSession()
      _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

      let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

      #expect(Spec.rectRightEdges(painted) == [Self.matrixInput[0] + Spec.shownWidth])
    }
  }

  @Test func aMatrixFromAFunctionBodyFollowsTheLaidOutWidthAtRest() throws {
    withKnownIssue(Self.functionBodyMatrixIssue) {
      let session = try Self.functionMatrixSession()
      _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

      let laidOut = try Spec.laidOutCommands(session)

      #expect(Spec.rectRightEdges(laidOut) == [Self.matrixInput[0] + Spec.laidOutWidth])
    }
  }

  /// A bitmap, and one id that a canvas float constant and the bitmap's width attribute both
  /// write. Inside a canvas both run in wire order every paint, so each draw sees the nearest
  /// earlier write (CyclesProbe, review-kit/research/androidx-logs/out-bitmap*-{rest,resize}.txt).
  private static let bitmapID = 370
  private static let bitmapSide = 4
  private static let sharedSizeID = 371

  private static func sizeWritersSession(constantFirst: Bool) throws -> NativeSwiftDocumentSession {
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
    let session = try Self.sizeWritersSession(constantFirst: constantFirst)
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(Spec.rectRightEdges(painted) == Self.sizeWriterEdges(constantFirst: constantFirst))
  }

  @Test(arguments: [true, false])
  func aFloatConstantAndABitmapWidthAtOneIDPaintInWireOrderAtRest(constantFirst: Bool) throws {
    let session = try Self.sizeWritersSession(constantFirst: constantFirst)
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let laidOut = try Spec.laidOutCommands(session)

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

  private static func counterSession() throws -> NativeSwiftDocumentSession {
    try Spec.laidOutSession(
      values: { document in
        writeValues(document)
        document.floatConstant(counterID, 0)
      },
      canvas: { canvas in
        for step in counterProgram { write(step, into: canvas) }
      })
  }

  /// The chain's settled laid-out value, which every frame of `counterProgram` draws.
  private static let settledChainEdge = Spec.laidOutWidth + offsets[0] + offsets[0]

  /// Whether two consecutive frames of `counterProgram` drew the counter one step apart and the
  /// chain at its settled value.
  private static func isOneCounterStep(from earlier: [Float], to later: [Float]) -> Bool {
    later.count == 2 && earlier.count == 2 && later[0] - earlier[0] == counterStep
      && later[1] == settledChainEdge && earlier[1] == settledChainEdge
  }

  /// The right edges the canvas draws on frame `frame`, one `frameIntervalSeconds` apart: laid
  /// out at rest; mid-motion, laid out and then painted at the shown width.
  private static func frameEdges(
    _ session: NativeSwiftDocumentSession, frame: Int, midMotion: Bool
  ) throws -> [Float] {
    let snapshot = try session.snapshot(
      timeSeconds: Double(frame) * frameIntervalSeconds,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))
    guard midMotion else {
      return Spec.rectRightEdges(try #require(Spec.node(Spec.canvasID, in: snapshot.root)).commands)
    }

    return Spec.rectRightEdges(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))
  }

  @Test func aCounterBesideAForwardChainStepsOncePerFrameMidMotion() throws {
    let session = try Self.counterSession()
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: true)

    let later = try Self.frameEdges(session, frame: 2, midMotion: true)

    #expect(Self.isOneCounterStep(from: earlier, to: later), "\(earlier) then \(later)")
  }

  @Test func aCounterBesideAForwardChainStepsOncePerFrameAtRest() throws {
    let session = try Self.counterSession()
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: false)

    let later = try Self.frameEdges(session, frame: 2, midMotion: false)

    #expect(Self.isOneCounterStep(from: earlier, to: later), "\(earlier) then \(later)")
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
    let session = try Self.session(Self.cycleProgram)
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: true)

    let later = try Self.frameEdges(session, frame: 2, midMotion: true)

    #expect(zip(earlier, later).map { $1 - $0 } == [Self.cycleGrowthPerFrame])
  }

  @Test func aForwardCycleGrowsByOneRoundPerFrameAtRest() throws {
    let session = try Self.session(Self.cycleProgram)
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: false)

    let later = try Self.frameEdges(session, frame: 2, midMotion: false)

    #expect(zip(earlier, later).map { $1 - $0 } == [Self.cycleGrowthPerFrame])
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
