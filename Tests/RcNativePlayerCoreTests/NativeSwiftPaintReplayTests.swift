import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The laid-out and shown passes of a frame replaying its steps: each reads the values the frame's
/// walk wrote, and leaves the session as a frame that never painted.
@Suite struct NativeSwiftPaintReplayTests {
  typealias Shapes = CanvasAndroidXShapes
  typealias Matrix = CanvasWireOrderMatrix
  typealias Spec = SizeAnimationPaintSpec
  typealias RunActionSpec = NativeSwiftRunActionSpecTests

  /// The golden frames shown `shown`, by index.
  static func frames(
    _ golden: NativeSwiftCanvasAndroidXDifferentialTests.GoldenDocument,
    _ shown: RunActionSpec.FrameShown
  ) -> [Int] {
    golden.paints.indices.filter { shown.includes(golden.paints[$0]) }
  }

  // MARK: A counter beside an unread component value

  /// `counter := counter + step` before the canvas; the canvas rewrites `step` and draws `counter`.
  static let counterStepID = 603
  static let counterID = 604
  static let counterStep: Float = 1
  static let counterStart: Float = 0

  /// The counter, its box's width bound to `Matrix.widthID` (which nothing reads) or not.
  static func counterDocument(bindingTheBoxWidth: Bool) -> Data {
    Matrix.layoutDocument(
      prelude: { document in
        document.floatConstant(counterStepID, counterStep)
        document.floatConstant(counterID, counterStart)
        document.floatExpression(
          counterID, [.variable(counterID), .variable(counterStepID), .add])
      },
      boxContent: bindingTheBoxWidth ? Matrix.bindBoxWidth : { _ in },
      canvas: { canvas in
        canvas.floatExpression(counterStepID, [.literal(counterStep)])
        canvas.drawRect(widthFrom: counterID)
      })
  }

  /// A component value nothing reads changes no drawn counter: AndroidX draws the same with and
  /// without it (goldens shape-counterBesideAnUnreadComponentValueInLayout and
  /// shape-counterWithoutAComponentValueInLayout).
  @Test func anUnreadComponentValueAddsNoCounterStep() throws {
    let bound = Shapes.counterBesideAnUnreadComponentValueInLayout
    let unbound = Shapes.counterWithoutAComponentValueInLayout
    let boundGolden = try Shapes.golden(bound)
    let unboundGolden = try Shapes.golden(unbound)

    let withTheValue = try RunActionSpec.replay(bound, boundGolden)
    let withoutTheValue = try RunActionSpec.replay(unbound, unboundGolden)

    #expect(withTheValue.androidX == withoutTheValue.androidX)
    #expect(withTheValue.swift == withoutTheValue.swift)
  }

  // MARK: Two run actions writing one value

  /// The run actions' value, the width expression the first copies, and `value + 1`, which the
  /// second copies.
  static let runActionValueID = 605
  static let runActionWidthID = 606
  static let runActionValuePlusOneID = 607

  /// `value := width`, draw it, `value := value + 1`, draw it.
  static let twoRunActionsDocument = Matrix.layoutDocument(
    prelude: { document in
      document.floatConstant(runActionValueID, 0)
      document.floatExpression(runActionWidthID, [.variable(Matrix.widthID)])
      document.floatExpression(
        runActionValuePlusOneID, [.variable(runActionValueID), .literal(1), .add])
    },
    canvas: { canvas in
      canvas.runAction { $0.setFloat(runActionValueID, toExpression: runActionWidthID) }
      canvas.drawRect(widthFrom: runActionValueID)
      canvas.runAction { $0.setFloat(runActionValueID, toExpression: runActionValuePlusOneID) }
      canvas.drawRect(widthFrom: runActionValueID)
    })

  /// Mid-motion, the second run action steps the first one's write at the shown width, as
  /// AndroidX draws it (golden shape-twoRunActionsWritingOneValueInLayout).
  @Test func aSecondRunActionStepsTheFirstOnesWriteAtTheShownWidth() throws {
    let shape = Shapes.twoRunActionsWritingOneValueInLayout
    let golden = try Shapes.golden(shape)
    let midMotion = Self.frames(golden, .midMotion)

    let (swift, androidX) = try RunActionSpec.replay(shape, golden)

    #expect(!midMotion.isEmpty)
    #expect(midMotion.map { swift[$0].rightEdges } == midMotion.map { androidX[$0].rightEdges })
  }

  // MARK: A paint leaves an animation as it was

  /// A one-second linear tween towards the box's width, and the run action's copy of it.
  static let tweenedWidthID = 610
  static let tweenCopyID = 611
  static let linearTween = [
    Writer.literal(1), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
  ]
  /// The width the box grows to when the tween starts.
  static let grownWidth: Float = 80
  /// The frames: the start, the growth (laid out twice, as AppKit refines a measurement), then
  /// two later frames.
  static let startSeconds = 0.0
  static let growthSeconds = 0.1
  static let laterFrameSeconds = [0.2, 0.3]

  /// A canvas whose run action copies the tween, drawing the copy and the width.
  static let tweenCopyDocument = Spec.document(
    values: { $0.animatedFloat(tweenedWidthID, .variable(Spec.widthID), animation: linearTween) },
    canvas: { canvas in
      canvas.runAction { $0.setFloat(tweenCopyID, toExpression: tweenedWidthID) }
      canvas.drawRect(widthFrom: tweenCopyID)
      canvas.drawRect(widthFrom: Spec.widthID)
    })

  /// The later frames' widths of a session over `tweenCopyDocument`, painted shown
  /// `Spec.shownWidth` wide after the repeated growth frame when `painting`.
  static func laterTweenFrames(painting: Bool) throws -> [[Float]] {
    let session = try NativeSwiftDocumentSession.open(data: tweenCopyDocument)
    _ = try session.snapshot(
      timeSeconds: startSeconds, measuredComponents: Spec.box(width: Spec.laidOutWidth))
    for _ in 0..<2 {
      _ = try session.snapshot(
        timeSeconds: growthSeconds, measuredComponents: Spec.box(width: grownWidth))
    }
    if painting { _ = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth)) }
    return try laterFrameSeconds.map {
      try session.snapshot(timeSeconds: $0, measuredComponents: Spec.box(width: grownWidth))
        .drawnWidths
    }
  }

  /// A paint never changes the session: later frames equal those of a session that never painted.
  @Test func aPaintLeavesARunActionsTweenAsTheFramesLeftIt() throws {
    let unpainted = try Self.laterTweenFrames(painting: false)

    let painted = try Self.laterTweenFrames(painting: true)

    #expect(painted == unpainted)
  }

  // MARK: A host write after the frame

  /// The host value, `value + 1`, the run action's copy of it, the text the run action
  /// overwrites, and the host value as text.
  static let hostValueID = 613
  static let hostValuePlusOneID = 614
  static let hostCopyID = 615
  static let overwrittenTextID = 616
  static let hostValueTextID = 617
  static let hostValueBefore: Float = 5
  static let hostValueAfter: Float = 25
  static let textBeforeTheRunAction = "before"
  /// The box beside the canvas whose scroll the host releases.
  static let scrollBoxID = 9

  /// What the run action copies from the host value: a float expression, or a text.
  enum HostCopy: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case expression
    case text

    var testDescription: String { rawValue }
  }

  /// A canvas whose run action copies `copy` of the host value, drawing the width and the copy,
  /// beside a scrolling box.
  static func hostCopyDocument(_ copy: HostCopy) -> Data {
    Spec.document(
      values: { document in
        document.floatConstant(hostValueID, hostValueBefore)
        document.namedVariable(
          id: hostValueID, type: NativeSwiftNamedVariableType.float, name: Matrix.hostVariableName)
        document.floatExpression(hostValuePlusOneID, [.variable(hostValueID), .literal(1), .add])
        document.floatConstant(hostCopyID, 0)
        document.text(id: overwrittenTextID, textBeforeTheRunAction)
        document.textFromFloat(hostValueTextID, .variable(hostValueID))
      },
      canvas: { canvas in
        canvas.runAction { actions in
          switch copy {
          case .expression: actions.setFloat(hostCopyID, toExpression: hostValuePlusOneID)
          case .text: actions.setText(into: overwrittenTextID, fromTextAt: hostValueTextID)
          }
        }
        canvas.drawRect(widthFrom: Spec.widthID)
        switch copy {
        case .expression: canvas.drawRect(widthFrom: hostCopyID)
        case .text: canvas.drawText(overwrittenTextID)
        }
      },
      besideTheCanvas: { $0.box(componentID: scrollBoxID) { $0.scrollSettlingOnEvenNotches() } })
  }

  /// The shown paint of a frame of `hostCopyDocument(copy)` after a scroll release, the host
  /// writing `hostValueAfter` between the frame and the release when `writing`.
  static func paintAfterAScrollRelease(_ copy: HostCopy, writing: Bool) throws
    -> RunActionSpec.DrawnFrame
  {
    let frameSeconds = 1.0
    let session = try NativeSwiftDocumentSession.open(data: hostCopyDocument(copy))
    for timeSeconds in [0, frameSeconds] {
      _ = try session.snapshot(
        timeSeconds: timeSeconds, measuredComponents: Spec.box(width: Spec.laidOutWidth))
    }
    if writing { _ = session.setFloat(hostValueAfter, for: Matrix.hostVariableName) }
    _ = try session.releaseScroll(
      componentID: scrollBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
      measurement: nil, timeSeconds: frameSeconds)
    let paint = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
    return RunActionSpec.DrawnFrame(commands: try #require(paint[Spec.canvasID]), hostSaw: [])
  }

  /// A host write after the frame shows from the next frame: a paint before it, after a scroll
  /// release, draws the frame's values, as without the write (decided 2026-12-10).
  @Test(arguments: HostCopy.allCases)
  func aHostWriteBeforeAScrollReleaseStaysOutOfTheFramesPaint(copy: HostCopy) throws {
    let withoutTheWrite = try Self.paintAfterAScrollRelease(copy, writing: false)

    let withTheWrite = try Self.paintAfterAScrollRelease(copy, writing: true)

    #expect(withTheWrite == withoutTheWrite)
  }

  /// A constant the canvas declares, and the width times it.
  static let canvasConstantID = 618
  static let widthTimesConstantID = 619
  static let canvasConstant: Float = 2
  static let hostWrittenConstant: Float = 4

  /// A canvas declaring a constant and drawing the width times it.
  static let canvasConstantDocument = Spec.document(
    values: { _ in },
    canvas: { canvas in
      canvas.floatConstant(canvasConstantID, canvasConstant)
      canvas.floatExpression(
        widthTimesConstantID, [.variable(Spec.widthID), .variable(canvasConstantID), .multiply])
      canvas.drawRect(widthFrom: widthTimesConstantID)
    })

  /// A host write after the frame shows from the next frame: the frame's paint after it draws as
  /// the paint before it.
  @Test func aHostWriteToACanvasConstantStaysOutOfTheFramesPaint() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.canvasConstantDocument)
    _ = try session.snapshot(measuredComponents: Spec.box(width: Spec.laidOutWidth))
    let beforeTheWrite = try Self.shownPaint(session)
    _ = session.setFloat(Self.hostWrittenConstant, forID: Self.canvasConstantID)

    let afterTheWrite = try Self.shownPaint(session)

    #expect(afterTheWrite == beforeTheWrite)
  }

  /// The right edges of the rects `session`'s canvas paints with the box shown `Spec.shownWidth`
  /// wide.
  static func shownPaint(_ session: NativeSwiftDocumentSession) throws -> [Float] {
    let paint = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
    return Spec.rectRightEdges(try #require(paint[Spec.canvasID]))
  }

  // MARK: A frame whose snapshot throws

  /// A root run action stepping a counter and playing a sound, beside a text whose font size the
  /// host sets: a size of zero makes the snapshot throw after the run action ran.
  static let soundID = 630
  static let textID = 631
  static let failingCounterID = 632
  static let fontSizeID = 633
  static let failingCounterPlusOneID = 634
  static let textComponentID = 2
  static let goodFontSize: Float = 12
  static let failingFontSize: Float = 0
  static let soundBytes = Data([1, 2, 3])
  /// Any text, drawn in any opaque colour.
  static let anyText = "hello"
  static let opaqueBlack: UInt32 = 0xFF00_0000
  static let firstFrameSeconds = 0.0
  static let failingFrameSeconds = 1.0

  static let failingTextDocument = ResolutionTestDocument.data { document in
    document.u8(NativeSwiftWireOpcode.dataSound).int(soundID).int(soundBytes.count)
      .raw(soundBytes)
    document.text(id: textID, anyText)
    document.floatConstant(failingCounterID, 0)
    document.floatConstant(fontSizeID, goodFontSize)
    document.floatExpression(
      failingCounterPlusOneID, [.variable(failingCounterID), .literal(1), .add])
    document.root { root in
      root.runAction { actions in
        actions.setFloat(failingCounterID, toExpression: failingCounterPlusOneID)
        actions.u8(NativeSwiftWireOpcode.playSound).int(soundID)
      }
      root.textLayout(
        id: textComponentID, textID: textID, color: opaqueBlack,
        sizeWord: Writer.nanReference(fontSizeID))
    }
  }

  /// A session over `failingTextDocument` after its first frame, its effects taken.
  static func failingTextSession() throws -> NativeSwiftDocumentSession {
    let session = try NativeSwiftDocumentSession.open(data: failingTextDocument)
    _ = try session.snapshot(timeSeconds: firstFrameSeconds)
    _ = session.takeFrameEffects()
    return session
  }

  /// A frame whose snapshot throws leaves no state, values or effects.
  @Test func aSnapshotThatThrowsLeavesTheCounterAndNoEffects() throws {
    let session = try Self.failingTextSession()
    let counterBefore = session.currentValues().floats[Self.failingCounterID]
    _ = session.setFloat(Self.failingFontSize, forID: Self.fontSizeID)

    #expect(throws: (any Error).self) {
      try session.snapshot(timeSeconds: Self.failingFrameSeconds)
    }

    #expect(session.currentValues().floats[Self.failingCounterID] == counterBefore)
    #expect(session.takeFrameEffects().isEmpty)
  }

  /// A retry of the instant whose snapshot threw behaves as the first try: the counter and the
  /// sound of a session whose frame never failed.
  @Test func aRetryOfAFailedInstantStepsAndPlaysAsTheFirstTry() throws {
    let neverFailed = try Self.failingTextSession()
    _ = try neverFailed.snapshot(timeSeconds: Self.failingFrameSeconds)
    let failed = try Self.failingTextSession()
    _ = failed.setFloat(Self.failingFontSize, forID: Self.fontSizeID)
    _ = try? failed.snapshot(timeSeconds: Self.failingFrameSeconds)
    _ = failed.takeFrameEffects()
    _ = failed.setFloat(Self.goodFontSize, forID: Self.fontSizeID)

    _ = try failed.snapshot(timeSeconds: Self.failingFrameSeconds)

    #expect(
      failed.currentValues().floats[Self.failingCounterID]
        == neverFailed.currentValues().floats[Self.failingCounterID])
    #expect(failed.takeFrameEffects() == neverFailed.takeFrameEffects())
  }

  /// `failingTextDocument`'s text beside `linearTween` towards a value the host sets, drawn.
  static let tweenTargetID = 643
  static let failingTweenID = 644
  static let tweenStartTarget: Float = 0
  static let tweenNewTarget: Float = 80
  /// Mid-way through the tween started at `failingFrameSeconds`.
  static let midTweenSeconds = 1.5

  static let failingTweenDocument = ResolutionTestDocument.data { document in
    document.text(id: textID, anyText)
    document.floatConstant(fontSizeID, goodFontSize)
    document.floatConstant(tweenTargetID, tweenStartTarget)
    document.animatedFloat(failingTweenID, .variable(tweenTargetID), animation: linearTween)
    document.root { root in
      root.drawRect(widthFrom: failingTweenID)
      root.textLayout(
        id: textComponentID, textID: textID, color: opaqueBlack,
        sizeWord: Writer.nanReference(fontSizeID))
    }
  }

  /// What `failingTweenDocument` draws at `midTweenSeconds` once the host retargets the tween,
  /// after a snapshot at `failingFrameSeconds` that throws when `throwing`.
  static func tweenDrawnAfterRetarget(throwing: Bool) throws -> [Float] {
    let session = try NativeSwiftDocumentSession.open(data: failingTweenDocument)
    _ = try session.snapshot(timeSeconds: firstFrameSeconds)
    _ = session.setFloat(tweenNewTarget, forID: tweenTargetID)
    if throwing {
      _ = session.setFloat(failingFontSize, forID: fontSizeID)
      _ = try? session.snapshot(timeSeconds: failingFrameSeconds)
      _ = session.setFloat(goodFontSize, forID: fontSizeID)
    }
    return try session.snapshot(timeSeconds: midTweenSeconds).drawnWidths
  }

  /// A frame whose snapshot throws leaves a tween as it found it: it starts at the next frame.
  @Test func aSnapshotThatThrowsLeavesATweenAsItFoundIt() throws {
    let neverThrew = try Self.tweenDrawnAfterRetarget(throwing: false)

    let threw = try Self.tweenDrawnAfterRetarget(throwing: true)

    #expect(threw == neverThrew)
  }

  /// A root run action writing `actionWrite`, a value derived from it, and a second run action
  /// copying `1 / divisor`, which throws once the host sets the divisor to zero.
  static let actionWrittenID = 635
  static let divisorID = 636
  static let derivedFromTheWriteID = 637
  static let reciprocalID = 638
  static let reciprocalCopyID = 639
  static let actionWrite: Float = 10

  static let failingSecondActionDocument = ResolutionTestDocument.data { document in
    document.floatConstant(actionWrittenID, 0)
    document.floatConstant(divisorID, 1)
    document.root { root in
      root.runAction { $0.setFloat(actionWrittenID, to: actionWrite) }
      root.floatExpression(derivedFromTheWriteID, [.variable(actionWrittenID), .literal(1), .add])
      root.floatExpression(reciprocalID, [.literal(1), .variable(divisorID), .divide])
      root.runAction { $0.setFloat(reciprocalCopyID, toExpression: reciprocalID) }
      root.drawRect(widthFrom: derivedFromTheWriteID)
    }
  }

  /// A frame whose snapshot throws leaves no values: neither the run action's write nor a value
  /// derived from it.
  @Test func aSnapshotThatThrowsLeavesNoValueDerivedFromARunActionsWrite() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.failingSecondActionDocument)
    _ = session.setFloat(0, forID: Self.divisorID)
    let before = session.currentValues().floats

    #expect(throws: (any Error).self) { try session.snapshot(timeSeconds: 0) }

    let after = session.currentValues().floats
    #expect(after[Self.actionWrittenID] == before[Self.actionWrittenID])
    #expect(after[Self.derivedFromTheWriteID] == before[Self.derivedFromTheWriteID])
  }

  // MARK: A run action that throws at the shown width

  /// A canvas run action copying the width, then `1 / (width - shownWidth)`, which throws at the
  /// shown width; the canvas draws the copy.
  static let throwingRunWidthCopyID = 645
  static let throwingRunWidthID = 646
  static let throwingRunQuotientID = 647
  static let throwingRunQuotientCopyID = 648

  static func throwingRunAtTheShownWidth() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { document in
        document.floatConstant(throwingRunWidthCopyID, 0)
        document.floatExpression(throwingRunWidthID, [.variable(Spec.widthID)])
        document.floatExpression(
          throwingRunQuotientID,
          [.literal(1), .variable(Spec.widthID), .literal(Spec.shownWidth), .subtract, .divide])
      },
      canvas: { canvas in
        canvas.runAction {
          $0.setFloat(throwingRunWidthCopyID, toExpression: throwingRunWidthID)
          $0.setFloat(throwingRunQuotientCopyID, toExpression: throwingRunQuotientID)
        }
        canvas.drawRect(widthFrom: throwingRunWidthCopyID)
      })
  }

  /// A run action that throws at the shown width keeps the values its writes had, as any paint
  /// step that throws there does: its first write is not drawn.
  @Test func aRunActionThatThrowsAtTheShownWidthKeepsItsWritesLaidOut() throws {
    let host = try Self.throwingRunAtTheShownWidth()
    try host.layOut(timeSeconds: 1)

    let painted = Spec.rectRightEdges(try host.paint(boxWidth: Spec.shownWidth))

    #expect(painted == [Spec.laidOutWidth])
  }

  // MARK: Two forward reads in a laid-out frame

  /// `first := second + 1` and `second := width copy + 1` before the canvas; the canvas copies the
  /// width, then draws `first`.
  static let chainFirstID = 640
  static let chainSecondID = 641
  static let chainWidthCopyID = 642
  /// Each link adds one, so `first` is the width plus the chain's length.
  static let chainLength: Float = 2
  static let chainWidths: [Float] = [40, 80, 100]

  static let forwardChainDocument = Matrix.layoutDocument(
    prelude: { document in
      document.floatExpression(chainFirstID, [.variable(chainSecondID), .literal(1), .add])
      document.floatExpression(chainSecondID, [.variable(chainWidthCopyID), .literal(1), .add])
    },
    canvas: { canvas in
      canvas.floatExpression(chainWidthCopyID, [.variable(Matrix.widthID)])
      canvas.drawRect(widthFrom: chainFirstID)
    })

  /// Forward reads settle without lag: each laid-out frame draws its own width plus the chain.
  @Test func aChainOfTwoForwardReadsSettlesInTheLaidOutFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.forwardChainDocument)

    let drawn = try Self.chainWidths.enumerated().map { frame, width in
      try session.snapshot(
        timeSeconds: Double(frame),
        measuredComponents: NativeSwiftCanvasAndroidXDifferentialTests.box(width: width)
      ).drawnWidths
    }

    #expect(drawn == Self.chainWidths.map { [$0 + Self.chainLength] })
  }

  // MARK: A forward read inside a canvas at the shown width

  /// `width + 1`, which the canvas draws before it declares it.
  static let widthPlusOneID = 649

  /// A canvas drawing `width + 1`, then declaring it from the box's width.
  static func forwardReadInTheCanvas() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { _ in },
      canvas: { canvas in
        canvas.drawRect(widthFrom: widthPlusOneID)
        canvas.floatExpression(widthPlusOneID, [.variable(Spec.widthID), .literal(1), .add])
      })
  }

  /// A paint at the shown width settles a draw's forward read as the frame's walk does: the draw
  /// shows the shown width plus one, as a frame laid out at that width draws (canvas wire-order
  /// design, Revision 3 refinement; run-action frame-state design, Amendment (b)).
  @Test func aPaintAtTheShownWidthSettlesADrawsForwardRead() throws {
    let host = try Self.forwardReadInTheCanvas()
    try host.layOut(timeSeconds: 1)

    let painted = Spec.rectRightEdges(try host.paint(boxWidth: Spec.shownWidth))

    #expect(painted == [Spec.shownWidth + 1])
  }

  // MARK: A step that cannot be computed at the shown width

  /// `time + 1000 / width`, which divides by zero at a zero width.
  static let timePlusInverseWidthID = 650
  static let inverseWidthNumerator: Float = 1000
  static let earlierFrameSeconds = 1.0
  static let acceptedFrameSeconds = 2.0
  static let zeroWidth: Float = 0

  /// A canvas drawing `time + 1000 / width`, declared in the canvas.
  static func timePlusInverseWidthCanvas() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { _ in },
      canvas: { canvas in
        canvas.floatExpression(
          timePlusInverseWidthID,
          [
            .variable(NativeSwiftSystemVariables.animationTime), .literal(inverseWidthNumerator),
            .variable(Spec.widthID), .divide, .add,
          ])
        canvas.drawRect(widthFrom: timePlusInverseWidthID)
      })
  }

  /// A step that cannot be computed at the shown width keeps the accepted frame's value, not an
  /// earlier frame's (run-action frame-state design, Amendment (b)).
  @Test func aStepThatFailsAtTheShownWidthKeepsTheAcceptedFramesValue() throws {
    let host = try Self.timePlusInverseWidthCanvas()
    try host.layOut(timeSeconds: Self.earlierFrameSeconds)
    try host.layOut(timeSeconds: Self.acceptedFrameSeconds)

    let painted = Spec.rectRightEdges(try host.paint(boxWidth: Self.zeroWidth))

    let acceptedFrameValue =
      Float(Self.acceptedFrameSeconds) + Self.inverseWidthNumerator / Spec.laidOutWidth
    #expect(painted == [acceptedFrameValue])
  }
}
