import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// `RUN_ACTION` runs when AndroidX paints it (RunActionOperation.java:80-98@eea249910d72), never on
/// a click (CoreDocument.java:1777-1793, Component.java:919-962, ClickModifierOperation.java:201-232).
@Suite struct NativeSwiftRunActionSpecTests {
  typealias Shapes = CanvasAndroidXShapes
  typealias Matrix = CanvasWireOrderMatrix

  // MARK: Documents

  // Ids start at 400, above remote-core's system ids (RemoteContext.java ID_* = 1...35).

  /// A run action's counter, the expression that steps it, and its value before any frame.
  static let counterID = 400
  static let counterStepID = 401
  static let counterStart: Float = 0
  /// What a run action writes to `clickTargetID` each frame, and what a click writes there.
  static let clickTargetID = 402
  static let runActionClickTargetWrite: Float = 1
  static let clickWrite: Float = 0
  /// The click's copy of `[clickTargetID] + clickProbeOffset`, taken after the click's write.
  static let clickProbeID = 403
  static let clickProbeExpressionID = 404
  static let clickProbeOffset: Float = 10
  /// Marks a register nothing has written: far above anything a step writes.
  static let unwrittenMarker: Float = 1_000

  /// `counter := counter + 1` as an expression change action.
  static func stepCounter(_ actions: Writer) {
    actions.setFloat(counterID, toExpression: counterStepID)
  }

  /// The counter and its step expression.
  static func counter(_ document: Writer) {
    document.floatConstant(counterID, counterStart)
    document.floatExpression(counterStepID, [.variable(counterID), .literal(1), .add])
  }

  /// A root running `counter := counter + 1` each frame and drawing the counter.
  static let runActionCounterDocument = ResolutionTestDocument.data { document in
    counter(document)
    document.root { root in
      root.runAction(stepCounter)
      root.drawRect(widthFrom: counterID)
    }
  }

  /// A click box at the probe's click point whose click writes `clickWrite` to the click target,
  /// then copies the target plus `clickProbeOffset`; a run action steps the counter and writes
  /// `runActionClickTargetWrite` to the target each frame. Draws the counter and the copy.
  static let clickBesideRunActionDocument = ResolutionTestDocument.data { document in
    counter(document)
    document.floatConstant(clickTargetID, unwrittenMarker)
    document.floatConstant(clickProbeID, unwrittenMarker)
    document.floatExpression(
      clickProbeExpressionID, [.variable(clickTargetID), .literal(clickProbeOffset), .add])
    document.root { root in
      root.box(componentID: Matrix.clickBoxID) { box in
        box.width(.literal(Matrix.clickBoxSide))
        box.height(.literal(Matrix.clickBoxSide))
        box.container({ actions in
          actions.setFloat(clickTargetID, to: clickWrite)
          actions.setFloat(clickProbeID, toExpression: clickProbeExpressionID)
        }) { $0.u8(NativeSwiftWireOpcode.modifierClick) }
      }
      root.runAction { actions in
        stepCounter(actions)
        actions.setFloat(clickTargetID, to: runActionClickTargetWrite)
      }
      root.drawRect(widthFrom: counterID)
      root.drawRect(widthFrom: clickProbeID)
    }
  }

  /// The host-named value the run action reads, its id, the expression scaling it, and the copy
  /// the run action writes.
  static let hostValueID = 410
  static let scaledHostValueID = 411
  static let hostValueCopyID = 412
  static let hostValueScale: Float = 2

  /// A root whose run action copies `USER:t * 2` each frame; draws the copy, then the expression.
  static let runActionReadingAHostValueDocument = ResolutionTestDocument.data { document in
    document.floatConstant(hostValueID, 0)
    document.namedVariable(
      id: hostValueID, type: NativeSwiftNamedVariableType.float, name: Matrix.hostVariableName)
    document.floatExpression(
      scaledHostValueID, [.variable(hostValueID), .literal(hostValueScale), .multiply])
    document.floatConstant(hostValueCopyID, unwrittenMarker)
    document.root { root in
      root.runAction { $0.setFloat(hostValueCopyID, toExpression: scaledHostValueID) }
      root.drawRect(widthFrom: hostValueCopyID)
      root.drawRect(widthFrom: scaledHostValueID)
    }
  }

  /// The register a run action fills from an expression id that holds no expression.
  static let missingExpressionTargetID = 420
  static let missingExpressionID = 421
  /// The host action's name and the text it would send.
  static let hostActionNameID = 422
  static let hostActionTextID = 423

  /// A root whose run action evaluates an expression id that holds none, then steps the counter;
  /// draws the counter and the first action's target.
  static let runActionWithAMissingExpressionDocument = ResolutionTestDocument.data { document in
    counter(document)
    document.floatConstant(missingExpressionTargetID, unwrittenMarker)
    document.root { root in
      root.runAction { actions in
        actions.setFloat(missingExpressionTargetID, toExpression: missingExpressionID)
        stepCounter(actions)
      }
      root.drawRect(widthFrom: counterID)
      root.drawRect(widthFrom: missingExpressionTargetID)
    }
  }

  /// A root whose run action sends a host named action, then steps the counter; draws the counter.
  static let runActionWithAHostActionDocument = ResolutionTestDocument.data { document in
    counter(document)
    document.text(id: hostActionNameID, "ha")
    document.text(id: hostActionTextID, "sent")
    document.root { root in
      root.runAction { actions in
        actions.sendText(hostActionTextID, asActionNamed: hostActionNameID)
        stepCounter(actions)
      }
      root.drawRect(widthFrom: counterID)
    }
  }

  /// One frame later than time 0 (CanvasGoldenProbe.FRAME_MS).
  static let frameSeconds = 0.016

  /// The frames before which the golden probe clicks.
  static let clickFrames = [2, 4]

  // MARK: Replay

  typealias Differential = NativeSwiftCanvasAndroidXDifferentialTests

  /// A frame as the golden records a paint: the rects' right edges, the texts drawn, and what the
  /// host saw before the paint.
  struct DrawnFrame: Equatable {
    static let rightEdge = 2

    let rightEdges: [Float?]
    let texts: [String]
    let hostSaw: [[String]]

    init(commands: [NativeSwiftDrawCommandSnapshot], hostSaw: [[String]]) {
      rightEdges = Differential.rects(commands).map { $0[Self.rightEdge] }
      texts = commands.filter { $0.kind == NativeSwiftDrawKind.text }.compactMap(\.text)
      self.hostSaw = hostSaw
    }

    init(paint: Differential.GoldenPaint) {
      rightEdges = paint.rects.map { $0[Self.rightEdge] }
      texts = paint.texts ?? []
      hostSaw = paint.actions ?? []
    }
  }

  /// Plays `document`, else `shape`'s, over `golden`'s frames: `shape`'s host events before each
  /// frame, `hostCall` between its snapshot and paint. Returns its commands and what the host saw.
  static func replayCommands(
    _ shape: String, _ golden: Differential.GoldenDocument, playing document: Data? = nil,
    hostCall: (NativeSwiftDocumentSession, Differential.GoldenPaint) throws -> Void = { _, _ in }
  ) throws -> [(commands: [NativeSwiftDrawCommandSnapshot], hostSaw: [[String]])] {
    let session = try NativeSwiftDocumentSession.open(
      data: try document ?? #require(Shapes.documents[shape]))
    return try golden.paints.map { paint in
      let timeSeconds = Differential.seconds(of: paint)
      let hostSaw = try Shapes.hostEvents(shape, beforeFrame: paint.frame).flatMap {
        try Shapes.apply($0, to: session, timeSeconds: timeSeconds)
      }
      let commands = try Differential.frameCommands(session, paint, timeSeconds: timeSeconds) {
        try hostCall(session, paint)
      }
      return (commands, hostSaw)
    }
  }

  /// The frames `session` draws for `shape` over `golden`'s frames, and those AndroidX drew.
  static func replay(
    _ shape: String, _ golden: Differential.GoldenDocument, playing document: Data? = nil,
    hostCall: (NativeSwiftDocumentSession, Differential.GoldenPaint) throws -> Void = { _, _ in }
  ) throws -> (swift: [DrawnFrame], androidX: [DrawnFrame]) {
    let swift = try replayCommands(shape, golden, playing: document, hostCall: hostCall).map {
      DrawnFrame(commands: $0.commands, hostSaw: $0.hostSaw)
    }
    return (swift, golden.paints.map(DrawnFrame.init(paint:)))
  }

  // MARK: Tests

  /// A click between frames sees its own write, not a run action's, and steps no counter: the
  /// values AndroidX draws around the click (golden shape-clickBesideRunAction).
  @Test func aClickDoesNotRunTheRunActions() throws {
    let golden = try Shapes.golden(Shapes.clickBesideRunAction)
    let beforeClick = DrawnFrame(paint: golden.paints[0]).rightEdges
    let afterClick = DrawnFrame(
      paint: try #require(golden.paints.first { $0.frame == Self.clickFrames[0] })
    )
    .rightEdges
    let session = try NativeSwiftDocumentSession.open(data: Self.clickBesideRunActionDocument)
    _ = try session.snapshot(timeSeconds: 0)

    _ = try session.click(componentID: Matrix.clickBoxID, timeSeconds: 0)

    let values = session.currentValues().floats
    #expect(
      [values[Self.counterID], values[Self.clickProbeID]] == [beforeClick[0], afterClick[1]])
    let nextFrame = try session.snapshot(timeSeconds: Self.frameSeconds).drawnWidths
    #expect(nextFrame.map(Optional.some) == afterClick, "\(nextFrame)")
  }

  /// Clicks between frames leave the run action's counter at one step a frame and draw the
  /// click's copy, as AndroidX draws them (golden shape-clickBesideRunAction).
  @Test func clicksBesideARunActionDrawWhatAndroidXDraws() throws {
    let golden = try Shapes.golden(Shapes.clickBesideRunAction)

    let (swift, androidX) = try Self.replay(Shapes.clickBesideRunAction, golden)

    #expect(swift == androidX)
  }

  /// `counter := counter + 1` in a run action steps once a frame, as AndroidX
  /// (golden shape-runActionCounter).
  @Test func aRunActionThatIsNotIdempotentRunsOnceAFrame() throws {
    let golden = try Shapes.golden(Shapes.runActionCounter)

    let (swift, androidX) = try Self.replay(Shapes.runActionCounter, golden)

    #expect(swift == androidX)
  }

  /// A run action reading a host-named value draws a host write on the frames AndroidX draws it
  /// (golden shape-runActionReadingAHostValue).
  @Test func aRunActionReadingAHostValueDrawsAWriteOnAndroidXsFrame() throws {
    let golden = try Shapes.golden(Shapes.runActionReadingAHostValue)

    let (swift, androidX) = try Self.replay(Shapes.runActionReadingAHostValue, golden)

    #expect(swift == androidX)
  }

  /// An expression id with no expression writes nothing in AndroidX (CoreDocument.java:705-712)
  /// and the run action goes on to its next action, every frame
  /// (golden shape-runActionWithAMissingExpression).
  @Test func aMissingExpressionDoesNotStopTheRunActionsOtherActions() throws {
    let golden = try Shapes.golden(Shapes.runActionWithAMissingExpression)

    try withKnownIssue("a missing action expression refuses the document; tracked separately") {
      let (swift, androidX) = try Self.replay(Shapes.runActionWithAMissingExpression, golden)

      #expect(swift == androidX)
    }
  }

  /// AndroidX skips a host action in a run action with `continue` and runs the rest, every frame
  /// (RunActionOperation.java:87-93; golden shape-runActionWithAHostAction).
  @Test func aHostActionDoesNotStopTheRunActionsOtherActions() throws {
    let golden = try Shapes.golden(Shapes.runActionWithAHostAction)

    let (swift, androidX) = try Self.replay(Shapes.runActionWithAHostAction, golden)

    #expect(swift == androidX)
  }

  // MARK: Paint pass

  /// The text a canvas run action overwrites each paint, its start, and the width as text.
  static let paintWrittenTextID = 440
  static let widthTextID = 441
  static let unwrittenText = "-"
  /// The rect right edge drawn before the canvas's paint data: it carries the stroke in effect.
  static let strokeProbeRightEdge: Float = 13

  /// A canvas in a layout drawing a rect and the run action's text before its paint data and run
  /// action, then the width as text: what a paint changes shows in the next frame's first draws.
  static let paintChangingDocument = Matrix.layoutDocument(
    prelude: { document in
      document.text(id: paintWrittenTextID, unwrittenText)
      document.textFromFloat(widthTextID, .variable(Matrix.widthID))
    },
    canvas: { canvas in
      canvas.drawRect(left: .literal(0), top: .literal(0), right: .literal(strokeProbeRightEdge))
      canvas.drawText(paintWrittenTextID)
      canvas.paintValues([
        NativeSwiftPaintCommand.strokeWidth, FloatWord.variable(Matrix.widthID).wireWord,
      ])
      canvas.runAction { $0.setText(into: paintWrittenTextID, fromTextAt: widthTextID) }
      canvas.drawText(widthTextID)
      canvas.drawRect(widthFrom: Matrix.widthID)
    })

  /// Each frame, at rest and mid-motion, draws the rects and strokes AndroidX draws: a paint at
  /// the shown width leaves no trace on the next frame (golden shape-paintChangingCanvasInLayout).
  @Test func aPaintLeavesNoTraceOnTheNextFrame() throws {
    let golden = try Shapes.golden(Shapes.paintChangingCanvasInLayout)

    let frames = try Self.replayCommands(Shapes.paintChangingCanvasInLayout, golden)

    for (frame, paint) in zip(frames, golden.paints) {
      let drawn = Differential.rects(frame.commands)
      let matches =
        drawn.count == paint.rects.count
        && zip(drawn, paint.rects).allSatisfy(Differential.matches)
      #expect(matches, "frame \(paint.frame): \(drawn), AndroidX \(paint.rects)")
    }
  }

  /// Each frame draws every text at the value AndroidX settles on after the run action, mid-motion
  /// included: AndroidX draws a text before its run action a frame late, a lag dropped (R40).
  @Test func theNextFrameAfterAPaintDrawsTheLaidOutRunActionText() throws {
    let golden = try Shapes.golden(Shapes.paintChangingCanvasInLayout)

    let (swift, androidX) = try Self.replay(Shapes.paintChangingCanvasInLayout, golden)

    let settledTexts = androidX.map { frame in frame.texts.map { _ in frame.texts.last } }
    #expect(swift.map(\.texts) == settledTexts)
  }

  // MARK: Host events

  /// The event's type and filter metadata: any pair the handler names.
  static let (eventType, eventFilter) = (5, 7)
  static let eventHandledFlag = 1
  /// The register the event's data fills and the one its action writes; a run action writes
  /// `runActionWrite` to both each frame, the event `eventWrite`.
  static let eventDataTargetID = 430
  static let eventActionTargetID = 431
  static let runActionWrite: Float = 9
  static let eventWrite: Float = 3
  /// The event the host sends before the matrix's event frames.
  static let hostEvent = Matrix.HostEvent.event(
    type: eventType, metadata: eventFilter, data: [eventWrite])

  /// A handler writing the event's data and `eventWrite`, beside a run action writing
  /// `runActionWrite` to the same registers each frame.
  static let eventBesideRunActionDocument = ResolutionTestDocument.data { document in
    document.floatConstant(eventDataTargetID, unwrittenMarker)
    document.floatConstant(eventActionTargetID, unwrittenMarker)
    document.eventHandler(
      type: eventType, filter: eventFilter, flags: eventHandledFlag, dataIDs: [eventDataTargetID],
      condition: [.literal(1)]
    ) { $0.setFloat(eventActionTargetID, to: eventWrite) }
    document.root { root in
      root.runAction { actions in
        actions.setFloat(eventDataTargetID, to: runActionWrite)
        actions.setFloat(eventActionTargetID, to: runActionWrite)
      }
      root.drawRect(widthFrom: eventDataTargetID)
      root.drawRect(widthFrom: eventActionTargetID)
    }
  }

  /// A host event between frames keeps its own writes: dispatch runs the handler's actions only.
  // No AndroidX analogue at eea249910d72: opcode 110 is DEFINE_MESH_3D there (Operations.java:377).
  @Test func aHostEventDoesNotRunTheRunActions() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.eventBesideRunActionDocument)
    _ = try session.snapshot(timeSeconds: 0)

    let dispatch = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [Self.eventWrite], timeSeconds: 0)

    #expect(dispatch.handledFlags == [Self.eventHandledFlag], "\(dispatch.handledFlags)")
    let values = session.currentValues().floats
    #expect(values[Self.eventDataTargetID] == Self.eventWrite)
    #expect(values[Self.eventActionTargetID] == Self.eventWrite)
  }

  /// A counter a run action beside a size-bound canvas steps once per frame.
  static let steppedCounterID = 486
  static let steppedCounterPlusOneID = 487

  /// The size-animation canvas, a host event handler writing its data into the counter, and a run
  /// action stepping the counter.
  static let eventAfterAPaintDocument = SizeAnimationPaintSpec.document(
    values: { document in
      document.floatConstant(steppedCounterID, 0)
      document.floatExpression(
        steppedCounterPlusOneID, [.variable(steppedCounterID), .literal(1), .add])
      document.eventHandler(
        type: eventType, filter: eventFilter, flags: eventHandledFlag,
        dataIDs: [steppedCounterID], condition: [.literal(1)]
      ) { _ in }
    },
    canvas: { $0.drawRect(widthFrom: SizeAnimationPaintSpec.widthID) },
    besideTheCanvas: { root in
      root.runAction { $0.setFloat(steppedCounterID, toExpression: steppedCounterPlusOneID) }
    })

  /// A paint pass runs `RUN_ACTION` only inside itself: a host event after it runs none, so the
  /// event's write holds (AndroidX runs it only in a paint, RunActionOperation.java:80-98@eea249910d72).
  @Test func aHostEventAfterAPaintDoesNotRunTheRunActions() throws {
    typealias Spec = SizeAnimationPaintSpec
    let session = try NativeSwiftDocumentSession.open(data: Self.eventAfterAPaintDocument)
    _ = try session.snapshot(measuredComponents: Spec.box(width: Spec.laidOutWidth))
    #expect(try !session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth)).isEmpty)

    _ = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [Self.eventWrite], timeSeconds: 0)

    #expect(session.currentValues().floats[Self.steppedCounterID] == Self.eventWrite)
  }

  // MARK: Frames that resolve twice

  /// The sound the run action plays, and its bytes: any three.
  static let soundID = 450
  static let soundBytes = Data([1, 2, 3])
  /// `quotient := dividend / (width - 1)`, and the run action's copy of it.
  static let quotientID = 451
  static let quotientCopyID = 452
  static let dividend: Float = 100
  /// What the run action writes before it divides: the counter stepped and a text appended to
  /// itself, so a second run in one frame shows.
  static let appendedTextID = 454
  static let appendedTextWithSuffixID = 455
  static let suffixTextID = 456
  static let appendedSuffix = "+"
  /// The width every component has before layout (Component.java:260-262@eea249910d72): a box
  /// kept at it divides by zero.
  static let seededWidth: Float = 1

  /// Where the dividing run action sits: in the root, or in a canvas that a paint pass replays.
  enum RunActionPlacement: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case root
    case canvas

    var testDescription: String { rawValue }
  }

  /// The values the dividing run action reads and writes, beside the measured box's width.
  static func dividingValues(_ document: Writer) {
    document.u8(NativeSwiftWireOpcode.dataSound).int(soundID).int(soundBytes.count)
      .raw(soundBytes)
    quotientValues(document)
    counter(document)
    appendingValues(document)
  }

  /// `quotient := dividend / (width - 1)` and its copy, still `unwrittenMarker`.
  static func quotientValues(_ document: Writer) {
    document.floatExpression(
      quotientID,
      [
        .literal(dividend), .variable(SizeAnimationPaintSpec.widthID), .literal(1), .subtract,
        .divide,
      ])
    document.floatConstant(quotientCopyID, unwrittenMarker)
  }

  /// The appended text at `unwrittenText`, the suffix, and their merge.
  static func appendingValues(_ document: Writer) {
    document.text(id: appendedTextID, unwrittenText)
    document.text(id: suffixTextID, appendedSuffix)
    document.textMerge(into: appendedTextWithSuffixID, appendedTextID, suffixTextID)
  }

  /// A run action stepping the counter, appending to a text, copying `quotient`, then playing a
  /// sound: a walk before the box's measurement divides by zero after the writes.
  static func dividingRunAction(_ actions: Writer) {
    stepCounter(actions)
    actions.setText(into: appendedTextID, fromTextAt: appendedTextWithSuffixID)
    actions.setFloat(quotientCopyID, toExpression: quotientID)
    actions.u8(NativeSwiftWireOpcode.playSound).int(soundID)
  }

  /// The measured box, the dividing run action at `placement`, and a canvas drawing the copy.
  static func runActionDividingByAMeasuredWidth(at placement: RunActionPlacement) -> Data {
    let drawCopy = { (canvas: Writer) in canvas.drawRect(widthFrom: quotientCopyID) }
    return switch placement {
    case .root:
      SizeAnimationPaintSpec.document(
        values: dividingValues, canvas: drawCopy,
        besideTheCanvas: { $0.runAction(dividingRunAction) })
    case .canvas:
      SizeAnimationPaintSpec.document(
        values: dividingValues,
        canvas: { canvas in
          canvas.runAction(dividingRunAction)
          drawCopy(canvas)
        })
    }
  }

  /// A session over the dividing document at `placement`.
  static func dividingSession(at placement: RunActionPlacement) throws
    -> NativeSwiftDocumentSession
  {
    try NativeSwiftDocumentSession.open(data: runActionDividingByAMeasuredWidth(at: placement))
  }

  /// Lays `session` out with the box `width` wide at `timeSeconds`.
  static func frame(
    _ session: NativeSwiftDocumentSession, boxWidth width: Float, timeSeconds: TimeInterval = 0
  ) throws {
    _ = try session.snapshot(
      timeSeconds: timeSeconds, measuredComponents: SizeAnimationPaintSpec.box(width: width))
  }

  /// A frame that keeps the box at the seeded width; it throws on the division.
  static func failedFrame(
    _ session: NativeSwiftDocumentSession, timeSeconds: TimeInterval = 0
  ) {
    #expect(throws: (any Error).self) {
      try frame(session, boxWidth: seededWidth, timeSeconds: timeSeconds)
    }
  }

  /// The one sound a frame of the dividing run action delivers.
  static let oneSound: [NativeSwiftEvent] = [.playSound(id: soundID, data: soundBytes)]

  /// A run action whose first walk fails on the seeded width runs once after layout, sound
  /// included: 100 / (40 - 1).
  // No AndroidX analogue: its division gives Infinity (AnimatedFloatExpression.java:876).
  @Test(arguments: RunActionPlacement.allCases)
  func aRunActionWhoseFirstWalkFailsRunsOnceAfterLayout(at placement: RunActionPlacement) throws {
    let session = try Self.dividingSession(at: placement)

    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)

    #expect(session.takeFrameEffects() == Self.oneSound)
    let values = session.currentValues()
    #expect(
      values.floats[Self.quotientCopyID]
        == Self.dividend / (SizeAnimationPaintSpec.laidOutWidth - 1))
    #expect(values.floats[Self.counterID] == Self.counterStart + 1)
    #expect(values.texts[Self.appendedTextID] == Self.unwrittenText + Self.appendedSuffix)
  }

  /// A paint pass at the shown width after a good frame adds no sound to the frame's one.
  // No AndroidX analogue: a run action plays no sound (RunActionOperation.java:95-98).
  @Test(arguments: RunActionPlacement.allCases)
  func aPaintAfterAGoodFrameAddsNoSound(at placement: RunActionPlacement) throws {
    let session = try Self.dividingSession(at: placement)
    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)

    _ = try session.paintCommands(
      shownComponents: SizeAnimationPaintSpec.box(width: SizeAnimationPaintSpec.shownWidth))

    #expect(session.takeFrameEffects() == Self.oneSound)
  }

  /// A frame that fails delivers none of its run action's effects, first frame or later.
  // No AndroidX analogue: its division gives Infinity (AnimatedFloatExpression.java:876).
  @Test(arguments: RunActionPlacement.allCases)
  func aFailedFrameDeliversNoEffects(at placement: RunActionPlacement) throws {
    let session = try Self.dividingSession(at: placement)
    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)
    _ = session.takeFrameEffects()

    Self.failedFrame(session, timeSeconds: Self.frameSeconds)

    #expect(session.takeFrameEffects().isEmpty)
  }

  /// A paint after a failed first frame is no frame: it delivers no sound.
  // No AndroidX analogue: its division gives Infinity (AnimatedFloatExpression.java:876).
  @Test(arguments: RunActionPlacement.allCases)
  func aPaintAfterAFailedFrameDeliversNoEffects(at placement: RunActionPlacement) throws {
    let session = try Self.dividingSession(at: placement)
    Self.failedFrame(session)

    _ = try session.paintCommands(
      shownComponents: SizeAnimationPaintSpec.box(width: SizeAnimationPaintSpec.laidOutWidth))

    #expect(session.takeFrameEffects().isEmpty)
  }

  /// A run action that throws after two writes in the first frame leaves neither written.
  // No AndroidX analogue: its division gives Infinity (AnimatedFloatExpression.java:876).
  @Test(arguments: RunActionPlacement.allCases)
  func aRunActionThatThrowsInTheFirstFrameLeavesNoneOfItsWrites(
    at placement: RunActionPlacement
  ) throws {
    let session = try Self.dividingSession(at: placement)

    Self.failedFrame(session)

    let values = session.currentValues()
    #expect(values.floats[Self.counterID] == Self.counterStart)
    #expect(values.texts[Self.appendedTextID] == Self.unwrittenText)
  }

  /// A run action that throws after two writes in a later frame leaves the good frame's values.
  // No AndroidX analogue: its division gives Infinity (AnimatedFloatExpression.java:876).
  @Test(arguments: RunActionPlacement.allCases)
  func aRunActionThatThrowsAfterAGoodFrameLeavesNoneOfItsWrites(
    at placement: RunActionPlacement
  ) throws {
    let session = try Self.dividingSession(at: placement)
    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)

    Self.failedFrame(session, timeSeconds: Self.frameSeconds)

    let values = session.currentValues()
    #expect(values.floats[Self.counterID] == Self.counterStart + 1)
    #expect(values.texts[Self.appendedTextID] == Self.unwrittenText + Self.appendedSuffix)
  }

  /// When the good frame after a failed one is shown: at the failed frame's time, or a frame later.
  static let goodFrameSecondsAfterAFailedOne = [0, frameSeconds]

  /// The good frame after a failed one runs its run action once: one sound, one step, one append.
  // No AndroidX analogue: a second resolve at one instant is the approved once-per-frame rule.
  @Test(arguments: RunActionPlacement.allCases, goodFrameSecondsAfterAFailedOne)
  func aFinishedFrameAfterAFailedOneRunsTheRunActionOnce(
    at placement: RunActionPlacement, timeSeconds: TimeInterval
  ) throws {
    let session = try Self.dividingSession(at: placement)
    Self.failedFrame(session)

    try Self.frame(
      session, boxWidth: SizeAnimationPaintSpec.laidOutWidth, timeSeconds: timeSeconds)

    #expect(session.takeFrameEffects() == Self.oneSound)
    let values = session.currentValues()
    #expect(values.floats[Self.counterID] == Self.counterStart + 1)
    #expect(values.texts[Self.appendedTextID] == Self.unwrittenText + Self.appendedSuffix)
  }

  /// The dividing run action in a canvas that draws the text the action appends to, after it.
  static let runActionAppendingADrawnTextDocument = SizeAnimationPaintSpec.document(
    values: dividingValues,
    canvas: { canvas in
      canvas.runAction(dividingRunAction)
      canvas.drawText(appendedTextID)
    })

  /// The texts the canvas of the appending document draws in `snapshot`.
  static func drawnTexts(_ snapshot: NativeSwiftDocumentSnapshot) throws -> [String?] {
    let canvas = try #require(
      SizeAnimationPaintSpec.node(SizeAnimationPaintSpec.canvasID, in: snapshot.root))
    return canvas.commands.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
  }

  /// `finishedFrames` frames of the appending document a frame apart, with a failed frame before
  /// the last one when `failingBeforeTheLast`; returns what the last frame draws.
  static func appendingFrames(
    _ session: NativeSwiftDocumentSession, finishedFrames: Int, failingBeforeTheLast: Bool
  ) throws -> [String?] {
    var drawn: [String?] = []
    for frame in 0..<finishedFrames {
      let seconds = Double(frame + 1) * frameSeconds
      if failingBeforeTheLast && frame == finishedFrames - 1 {
        failedFrame(session, timeSeconds: seconds - frameSeconds / 2)
      }
      drawn = try drawnTexts(
        session.snapshot(
          timeSeconds: seconds,
          measuredComponents: SizeAnimationPaintSpec.box(width: SizeAnimationPaintSpec.laidOutWidth)
        ))
    }
    return drawn
  }

  /// A run action that writes a text and then throws leaves it unwritten: the next frame draws
  /// what a session that never failed draws, one append a finished frame.
  // No AndroidX analogue: its division gives Infinity (AnimatedFloatExpression.java:876).
  @Test(arguments: [1, 2])
  func aRunActionThatThrowsAfterATextWriteLeavesTheTextUnwritten(finishedFrames: Int) throws {
    let failed = try NativeSwiftDocumentSession.open(
      data: Self.runActionAppendingADrawnTextDocument)
    let neverFailed = try NativeSwiftDocumentSession.open(
      data: Self.runActionAppendingADrawnTextDocument)

    let drawn = try Self.appendingFrames(
      failed, finishedFrames: finishedFrames, failingBeforeTheLast: true)

    let expected = try Self.appendingFrames(
      neverFailed, finishedFrames: finishedFrames, failingBeforeTheLast: false)
    #expect(drawn == expected, "\(drawn)")
    #expect(
      failed.currentValues().texts[Self.appendedTextID]
        == Self.unwrittenText + String(repeating: Self.appendedSuffix, count: finishedFrames))
  }

  /// A canvas in a layout whose run action appends `appendedSuffix` to a text each frame, then
  /// draws it.
  static let runActionAppendingToItsDrawnTextDocument = Matrix.layoutDocument(
    prelude: appendingValues,
    canvas: { canvas in
      canvas.runAction {
        $0.setText(into: appendedTextID, fromTextAt: appendedTextWithSuffixID)
      }
      canvas.drawText(appendedTextID)
    })

  /// How the golden shows a frame: at rest, or mid-motion short of its laid-out width.
  enum FrameShown: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case atRest
    case midMotion

    var testDescription: String { rawValue }

    /// Whether `paint` is shown this way.
    func includes(_ paint: Differential.GoldenPaint) -> Bool {
      (paint.layoutWidth == paint.shownWidth) == (self == .atRest)
    }
  }

  /// Each frame draws the text its run action stored, as AndroidX draws it
  /// (golden shape-runActionAppendingToItsDrawnTextInLayout).
  @Test(arguments: FrameShown.allCases)
  func eachFrameDrawsTheTextItsRunActionStored(shown: FrameShown) throws {
    let shape = Shapes.runActionAppendingToItsDrawnTextInLayout
    let golden = try Shapes.golden(shape)
    let shownFrames = golden.paints.indices.filter { shown.includes(golden.paints[$0]) }

    let (swift, androidX) = try Self.replay(shape, golden)

    #expect(shownFrames.map { swift[$0].texts } == shownFrames.map { androidX[$0].texts })
  }

  // MARK: A text formatting a run action's counter

  /// The counter's text.
  static let counterTextID = 490

  /// Where the counter's `TextFromFloat` sits: before the canvas, or in it after the run action.
  enum CounterTextPlacement: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case beforeTheRunAction
    case afterTheRunAction

    var testDescription: String { rawValue }

    var shape: String {
      switch self {
      case .beforeTheRunAction: Shapes.counterTextBeforeTheRunActionInLayout
      case .afterTheRunAction: Shapes.counterTextAfterTheRunActionInLayout
      }
    }
  }

  /// A canvas in a layout whose run action steps the counter, then draws the counter's text and
  /// a rect as wide as the counter.
  static func counterTextDocument(_ placement: CounterTextPlacement) -> Data {
    let counterText: (Writer) -> Void = { $0.textFromFloat(counterTextID, .variable(counterID)) }
    return Matrix.layoutDocument(
      prelude: { document in
        counter(document)
        if placement == .beforeTheRunAction { counterText(document) }
      },
      canvas: { canvas in
        canvas.runAction(stepCounter)
        if placement == .afterTheRunAction { counterText(canvas) }
        canvas.drawText(counterTextID)
        canvas.drawRect(widthFrom: counterID)
      })
  }

  /// Each frame draws the counter's text AndroidX settles on in the frame, the text after the run
  /// action: AndroidX draws a text declared before it a frame late, a lag dropped (R40).
  @Test(arguments: CounterTextPlacement.allCases)
  func eachFrameDrawsTheRunActionCountersSettledText(_ placement: CounterTextPlacement) throws {
    let golden = try Shapes.golden(placement.shape)
    let settled = try Shapes.golden(Shapes.counterTextAfterTheRunActionInLayout).paints

    let (swift, androidX) = try Self.replay(placement.shape, golden)

    #expect(swift.map(\.rightEdges) == androidX.map(\.rightEdges))
    #expect(swift.map(\.texts) == settled.map { $0.texts ?? [] })
  }

  // MARK: Action inputs named by text

  /// A host value and its text, the texts a click's host actions are named by, both written
  /// after the clicked box, and the text the named action sends.
  static let hostValueTextID = 470
  static let actionNamePrefixID = 471
  static let actionNameID = 472
  static let actionMetadataID = 473
  static let sentTextID = 474
  static let metadataActionID = 5
  static let actionNamePrefix = "n"
  static let writtenHostValue: Float = 5
  /// The frame before which the golden probe clicks, one after the host's write.
  static let namingClickFrame = Matrix.eventFrames[0] + 1

  /// A clicked box sending a named action and a metadata action, then merges, later in the
  /// root, writing their name and metadata texts from the host value.
  static let actionTextsWrittenLaterDocument = ResolutionTestDocument.data { document in
    document.floatConstant(hostValueID, 0)
    document.namedVariable(
      id: hostValueID, type: NativeSwiftNamedVariableType.float, name: Matrix.hostVariableName)
    document.textFromFloat(hostValueTextID, .variable(hostValueID))
    document.text(id: actionNamePrefixID, actionNamePrefix)
    document.text(id: actionNameID, unwrittenText)
    document.text(id: actionMetadataID, unwrittenText)
    document.text(id: sentTextID, unwrittenText)
    document.root { root in
      root.box(componentID: Matrix.clickBoxID) { box in
        box.width(.literal(Matrix.clickBoxSide))
        box.height(.literal(Matrix.clickBoxSide))
        box.container({ actions in
          actions.sendText(sentTextID, asActionNamed: actionNameID)
          actions.u8(NativeSwiftWireOpcode.hostMetadataAction).int(metadataActionID)
            .int(actionMetadataID)
        }) { $0.u8(NativeSwiftWireOpcode.modifierClick) }
      }
      root.textMerge(into: actionNameID, actionNamePrefixID, hostValueTextID)
      root.textMerge(into: actionMetadataID, actionNamePrefixID, hostValueTextID)
    }
  }

  /// A click after a frame names its actions by the texts that frame wrote later in the document,
  /// as AndroidX names them (golden shape-actionTextsWrittenLater).
  @Test func aClickNamesItsActionsByTextsTheFrameWroteLater() throws {
    let golden = try Shapes.golden(Shapes.actionTextsWrittenLater)

    let (swift, androidX) = try Self.replay(Shapes.actionTextsWrittenLater, golden)

    withKnownIssue("AndroidX names the click by the texts at load, n0; tracked separately") {
      #expect(swift.map(\.hostSaw) == androidX.map(\.hostSaw))
    }
    #expect(androidX.contains { !$0.hostSaw.isEmpty }, "the golden probe's click missed the box")
  }

  // MARK: Host calls between a frame and a paint

  /// The scroll box beside the canvas, and the particle system with its one variable.
  static let scrollBoxID = 460
  static let particleSystemID = 461
  static let particleVariableID = 462

  /// A canvas in a layout whose run action copies the box's width as text, then draws the copy.
  /// The probe's remote-core refuses `playingASound` (DATA_SOUND, 169) and lays out no box beside
  /// `hostCallTargets`: a scroll box and a particle system the host can step.
  static func runActionTextDocument(playingASound: Bool, hostCallTargets: Bool) -> Data {
    Matrix.layoutDocument(
      prelude: { document in
        if playingASound {
          document.u8(NativeSwiftWireOpcode.dataSound).int(soundID).int(soundBytes.count)
            .raw(soundBytes)
        }
        document.text(id: paintWrittenTextID, unwrittenText)
        document.textFromFloat(widthTextID, .variable(Matrix.widthID))
        if hostCallTargets { steppableParticles(document) }
      },
      canvas: { canvas in
        canvas.runAction { actions in
          actions.setText(into: paintWrittenTextID, fromTextAt: widthTextID)
          if playingASound { actions.u8(NativeSwiftWireOpcode.playSound).int(soundID) }
        }
        canvas.drawText(paintWrittenTextID)
      },
      afterCanvas: { root in
        if hostCallTargets {
          root.box(componentID: scrollBoxID) { $0.scrollSettlingOnEvenNotches() }
        }
      })
  }

  /// A particle system the host can step, with its one variable.
  static func steppableParticles(_ document: Writer) {
    document.particles(particleSystemID, variableID: particleVariableID, initially: [.literal(0)])
    document.particleLoop(
      particleSystemID, restart: [.literal(0)], update: [.variable(particleVariableID)])
  }

  /// The text a failing run action overwrites, its start, and the text it copies there.
  static let overwrittenTextID = 480
  static let overwritingTextID = 481
  static let textBeforeTheRunAction = "a"
  static let textTheRunActionWrites = "x"
  /// `divisorQuotient := dividend / (divisor - 1)`, its copy, the divisor at a good value, and
  /// the expression a run action writes to the divisor to divide by zero.
  static let divisorID = 482
  static let divisorQuotientID = 483
  static let divisorQuotientCopyID = 484
  static let zeroingDivisorID = 485
  static let goodDivisor: Float = 2
  static let zeroingDivisor: Float = 1

  /// A canvas whose run action copies `overwritingTextID` into `overwrittenTextID`, sets the
  /// divisor to divide by zero and copies the quotient; a particle system the host can step.
  static let runActionOverwritingATextThenDividingByZeroDocument =
    SizeAnimationPaintSpec.document(
      values: { document in
        document.floatConstant(divisorID, goodDivisor)
        document.floatExpression(zeroingDivisorID, [.literal(zeroingDivisor)])
        document.floatExpression(
          divisorQuotientID,
          [.literal(dividend), .variable(divisorID), .literal(1), .subtract, .divide])
        document.floatConstant(divisorQuotientCopyID, unwrittenMarker)
        document.text(id: overwrittenTextID, textBeforeTheRunAction)
        document.text(id: overwritingTextID, textTheRunActionWrites)
        steppableParticles(document)
      },
      canvas: { canvas in
        canvas.runAction { actions in
          actions.setText(into: overwrittenTextID, fromTextAt: overwritingTextID)
          actions.setFloat(divisorID, toExpression: zeroingDivisorID)
          actions.setFloat(divisorQuotientCopyID, toExpression: divisorQuotientID)
        }
        canvas.drawText(overwrittenTextID)
      })

  /// A particle snapshot after a failed frame runs no run action and reads the text unwritten.
  // No AndroidX analogue: its division gives Infinity (AnimatedFloatExpression.java:876).
  @Test func aParticleSnapshotAfterAFailedFrameReadsTheTextBeforeTheRunAction() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.runActionOverwritingATextThenDividingByZeroDocument)
    #expect(throws: (any Error).self) {
      try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)
    }

    let particles = try session.particleSnapshot(id: Self.particleSystemID, timeSeconds: 0)

    #expect(particles != nil)
    let values = session.currentValues()
    #expect(values.floats[Self.divisorID] == Self.goodDivisor)
    #expect(values.texts[Self.overwrittenTextID] == Self.textBeforeTheRunAction)
  }

  /// A host call between a frame's snapshot and its paint. AndroidX has no repeat or particle
  /// snapshot (particles run in paint, ParticlesLoop.java:371) and the probe sends no touch.
  enum HostCall: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case none
    case repeatSnapshot
    case releaseScroll
    case particleSnapshot
    case hostEvent

    var testDescription: String { rawValue }

    /// The golden of `shape` played with this call: `withEvent` for the host event, else `shape`.
    func golden(_ shape: String, withEvent: String) throws -> Differential.GoldenDocument {
      try Shapes.golden(self == .hostEvent ? withEvent : shape)
    }

    /// Makes this call at the matrix's event frames of a golden replay.
    func call(on session: NativeSwiftDocumentSession, during paint: Differential.GoldenPaint) throws
    {
      guard Matrix.eventFrames.contains(paint.frame) else { return }
      try call(
        on: session, timeSeconds: Differential.seconds(of: paint),
        measuredComponents: paint.layoutWidth.map { Differential.box(width: $0) } ?? [:])
    }

    func call(
      on session: NativeSwiftDocumentSession, timeSeconds: TimeInterval,
      measuredComponents: [Int: NativeSwiftMeasuredSize]
    ) throws {
      let spec = NativeSwiftRunActionSpecTests.self
      switch self {
      case .none: break
      case .repeatSnapshot:
        _ = try session.snapshot(timeSeconds: timeSeconds, measuredComponents: measuredComponents)
      case .releaseScroll:
        _ = try session.releaseScroll(
          componentID: spec.scrollBoxID,
          sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
          measurement: nil, timeSeconds: timeSeconds)
      case .particleSnapshot:
        _ = try session.particleSnapshot(id: spec.particleSystemID, timeSeconds: timeSeconds)
      case .hostEvent:
        _ = try Shapes.apply(spec.hostEvent, to: session, timeSeconds: timeSeconds)
      }
    }
  }

  /// A paint after a host call draws the run action's text at the width AndroidX shows, mid-motion
  /// included (goldens shape-runActionTextInLayout, shape-runActionTextAfterAHostEvent).
  @Test(arguments: HostCall.allCases)
  func aPaintDrawsTheShownWidthsRunActionText(after hostCall: HostCall) throws {
    let golden = try hostCall.golden(
      Shapes.runActionTextInLayout, withEvent: Shapes.runActionTextAfterAHostEvent)

    let (swift, androidX) = try Self.replay(
      Shapes.runActionTextInLayout, golden,
      playing: Self.runActionTextDocument(playingASound: false, hostCallTargets: true)
    ) {
      try hostCall.call(on: $0, during: $1)
    }

    #expect(swift.map(\.texts) == androidX.map(\.texts))
  }

  /// The next frame after a paint at the shown width draws the laid-out width's run action text.
  // No golden: AndroidX paints once per frame, never again at a second width.
  @Test func aPaintAtTheShownWidthLeavesNoRunActionTextForTheNextFrame() throws {
    let laidOutWidthText = "\(Int(SizeAnimationPaintSpec.laidOutWidth))"
    let frames = try SizeAnimationPaintSpec.HostFrames(
      session: NativeSwiftDocumentSession.open(
        data: Self.runActionTextDocument(playingASound: false, hostCallTargets: false)))
    _ = try frames.paint(boxWidth: SizeAnimationPaintSpec.shownWidth)

    let nextFrame = try frames.layOut(of: Matrix.canvasContentID, timeSeconds: Self.frameSeconds)

    let texts = nextFrame.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
    #expect(texts == [laidOutWidthText], "\(texts)")
  }

  /// A host call after a frame runs no run action: the frame's one sound, nothing more, and the
  /// text the frame wrote.
  // No AndroidX analogue: a run action plays no sound (RunActionOperation.java:95-98).
  @Test(arguments: HostCall.allCases)
  func aHostCallRunsNoRunAction(_ hostCall: HostCall) throws {
    let laidOutWidthText = "\(Int(SizeAnimationPaintSpec.laidOutWidth))"
    let session = try NativeSwiftDocumentSession.open(
      data: Self.runActionTextDocument(playingASound: true, hostCallTargets: true))
    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)

    try hostCall.call(
      on: session, timeSeconds: 0,
      measuredComponents: SizeAnimationPaintSpec.box(width: SizeAnimationPaintSpec.laidOutWidth))

    #expect(session.takeFrameEffects() == Self.oneSound)
    #expect(session.currentValues().texts[Self.paintWrittenTextID] == laidOutWidthText)
  }

  /// A host call between frames leaves the run action's counter at one step a frame, as AndroidX
  /// (goldens shape-runActionCounter, shape-runActionCounterAfterAHostEvent).
  @Test(arguments: HostCall.allCases)
  func aHostCallDoesNotStepTheRunActionCounter(_ hostCall: HostCall) throws {
    let golden = try hostCall.golden(
      Shapes.runActionCounter, withEvent: Shapes.runActionCounterAfterAHostEvent)

    let (swift, androidX) = try Self.replay(Shapes.runActionCounter, golden) {
      try hostCall.call(on: $0, during: $1)
    }

    #expect(swift.map(\.rightEdges) == androidX.map(\.rightEdges))
  }
}
