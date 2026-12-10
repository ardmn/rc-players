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

  /// The rects' right edges `session` draws on each of `golden`'s frames after the shape's host
  /// events, and those AndroidX drew.
  static func replay(
    _ shape: String, _ golden: NativeSwiftCanvasAndroidXDifferentialTests.GoldenDocument
  ) throws -> (swift: [[Float?]], androidX: [[Float?]]) {
    let rightEdge = 2
    let session = try NativeSwiftDocumentSession.open(data: try #require(Shapes.documents[shape]))
    var drawn: [[Float?]] = []
    for paint in golden.paints {
      let timeSeconds = NativeSwiftCanvasAndroidXDifferentialTests.seconds(of: paint)
      for event in Shapes.hostEvents(shape, beforeFrame: paint.frame) {
        switch event {
        case .write(let written): _ = session.setFloat(written, for: Matrix.hostVariableName)
        case .click: _ = try session.click(componentID: Matrix.clickBoxID, timeSeconds: timeSeconds)
        }
      }
      drawn.append(try session.snapshot(timeSeconds: timeSeconds).drawnWidths.map(Optional.some))
    }
    return (drawn, golden.paints.map { $0.rects.map { $0[rightEdge] } })
  }

  // MARK: Tests

  /// A click between frames sees its own write, not a run action's: the click target reads
  /// `clickWrite` until the next frame, and the counter steps once a frame, not on the click.
  @Test func aClickDoesNotRunTheRunActions() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.clickBesideRunActionDocument)
    _ = try session.snapshot(timeSeconds: 0)

    _ = try session.click(componentID: Matrix.clickBoxID, timeSeconds: 0)

    let values = session.currentValues()
    #expect(values.floats[Self.clickTargetID] == Self.clickWrite)
    #expect(values.floats[Self.clickProbeID] == Self.clickWrite + Self.clickProbeOffset)
    #expect(values.floats[Self.counterID] == Self.counterStart + 1)
    let nextFrame = try session.snapshot(timeSeconds: Self.frameSeconds).drawnWidths
    #expect(nextFrame.first == Self.counterStart + 2, "\(nextFrame)")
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

  /// A canvas drawing a rect and the run-action-written text before its paint data and run action,
  /// then the width as text: what a paint changes is visible to the next frame's first draws.
  static func paintChangingDocument() -> Data {
    SizeAnimationPaintSpec.document(
      values: { document in
        document.text(id: paintWrittenTextID, unwrittenText)
        document.textFromFloat(widthTextID, .variable(SizeAnimationPaintSpec.widthID))
      },
      canvas: { canvas in
        canvas.drawRect(left: .literal(0), top: .literal(0), right: .literal(strokeProbeRightEdge))
        canvas.drawText(paintWrittenTextID)
        canvas.paintValues([
          NativeSwiftPaintCommand.strokeWidth,
          FloatWord.variable(SizeAnimationPaintSpec.widthID).wireWord,
        ])
        canvas.runAction { $0.setText(into: paintWrittenTextID, fromTextAt: widthTextID) }
        canvas.drawText(widthTextID)
        canvas.drawRect(widthFrom: SizeAnimationPaintSpec.widthID)
      })
  }

  /// A paint at the shown width is a replay of the frame, not a frame: the next frame draws
  /// what it draws in a session that never painted (stroke, texts, widths) and holds its values.
  @Test func aPaintLeavesNoTraceOnTheNextFrame() throws {
    let nextFrameSeconds = 0.5
    let painted = try SizeAnimationPaintSpec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.paintChangingDocument()))
    let neverPainted = try SizeAnimationPaintSpec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.paintChangingDocument()))

    _ = try painted.paint(boxWidth: SizeAnimationPaintSpec.shownWidth)

    let nextFrame = try painted.layOut(timeSeconds: nextFrameSeconds)
    let expected = try neverPainted.layOut(timeSeconds: nextFrameSeconds)
    #expect(nextFrame == expected, "\(nextFrame)")
    #expect(painted.session.currentValues().texts == neverPainted.session.currentValues().texts)
  }

  /// The next frame after a paint at the shown width draws the laid-out width's RUN_ACTION text,
  /// 40, not the shown 60: a paint is a replay, never a frame.
  @Test func theNextFrameAfterAPaintDrawsTheLaidOutRunActionText() throws {
    let laidOutWidthText = "\(Int(SizeAnimationPaintSpec.laidOutWidth))"
    let frames = try SizeAnimationPaintSpec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.paintChangingDocument()))
    _ = try frames.paint(boxWidth: SizeAnimationPaintSpec.shownWidth)

    let nextFrame = try frames.layOut()

    let texts = nextFrame.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
    #expect(texts == [laidOutWidthText, laidOutWidthText], "\(texts)")
    #expect(frames.session.currentValues().texts[Self.paintWrittenTextID] == laidOutWidthText)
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

  /// A host event between frames keeps its own writes: dispatch runs the handler's actions only
  /// (EventManager.java:80-88, EventHandlerModifierOperation.java:98-130@eea249910d72), and
  /// RUN_ACTION runs only in a paint (RunActionOperation.java:79-98).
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

  /// A run action whose first walk fails on the seeded width runs once, after layout
  /// (Component.java:425): 100 / (40 - 1), and its sound once, as the player did before. AndroidX
  /// skips a sound in a run action (RunActionOperation.java:95-98); tracked separately.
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
  @Test(arguments: RunActionPlacement.allCases)
  func aPaintAfterAGoodFrameAddsNoSound(at placement: RunActionPlacement) throws {
    let session = try Self.dividingSession(at: placement)
    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)

    _ = try session.paintCommands(
      shownComponents: SizeAnimationPaintSpec.box(width: SizeAnimationPaintSpec.shownWidth))

    #expect(session.takeFrameEffects() == Self.oneSound)
  }

  /// A frame that fails delivers none of its run action's effects, first frame or later.
  @Test(arguments: RunActionPlacement.allCases)
  func aFailedFrameDeliversNoEffects(at placement: RunActionPlacement) throws {
    let session = try Self.dividingSession(at: placement)
    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)
    _ = session.takeFrameEffects()

    Self.failedFrame(session, timeSeconds: Self.frameSeconds)

    #expect(session.takeFrameEffects().isEmpty)
  }

  /// A paint after a failed first frame is no frame: it delivers no sound.
  @Test(arguments: RunActionPlacement.allCases)
  func aPaintAfterAFailedFrameDeliversNoEffects(at placement: RunActionPlacement) throws {
    let session = try Self.dividingSession(at: placement)
    Self.failedFrame(session)

    _ = try session.paintCommands(
      shownComponents: SizeAnimationPaintSpec.box(width: SizeAnimationPaintSpec.laidOutWidth))

    #expect(session.takeFrameEffects().isEmpty)
  }

  /// A run action that throws after two writes in the first frame leaves neither written.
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

  /// A run action that writes a text and then throws leaves the text unwritten: the next frame
  /// draws what a session that never failed draws, and the session holds one append a finished
  /// frame.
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

  /// A canvas whose run action appends `appendedSuffix` to a text each frame, then draws it.
  static let runActionAppendingToItsDrawnTextDocument = SizeAnimationPaintSpec.document(
    values: appendingValues,
    canvas: { canvas in
      canvas.runAction {
        $0.setText(into: appendedTextID, fromTextAt: appendedTextWithSuffixID)
      }
      canvas.drawText(appendedTextID)
    })

  /// How the host shows a frame: laid out at rest, or painted at the shown width mid-motion.
  enum FrameShown: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case atRest
    case midMotion

    var testDescription: String { rawValue }

    /// The texts the canvas draws in `frames`' current frame shown this way.
    func drawnTexts(_ frames: SizeAnimationPaintSpec.HostFrames) throws -> [String?] {
      let commands =
        switch self {
        case .atRest: try frames.commands()
        case .midMotion: try frames.paint(boxWidth: SizeAnimationPaintSpec.shownWidth)
        }
      return commands.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
    }
  }

  /// `frameCount` frames of the appending-to-its-drawn-text document a frame apart, each shown
  /// as `shown`; returns each frame's drawn texts and the text stored after it.
  static func appendingToADrawnTextFrames(
    _ frameCount: Int, shown: FrameShown
  ) throws -> (drawn: [[String?]], stored: [String?]) {
    let frames = try SizeAnimationPaintSpec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: runActionAppendingToItsDrawnTextDocument))
    var drawn: [[String?]] = []
    var stored: [String?] = []
    for frame in 0..<frameCount {
      if frame > 0 { try frames.layOut(timeSeconds: Double(frame) * frameSeconds) }
      drawn.append(try shown.drawnTexts(frames))
      stored.append(frames.session.currentValues().texts[appendedTextID])
    }
    return (drawn, stored)
  }

  /// Each frame draws the text its run action stored, one append a frame: AndroidX's setText
  /// stores the merged value (ValueStringChangeActionOperation.java:91, RcDocLayout.java:1287-1292
  /// @eea249910d72) and DrawText draws the current text (DrawText.java:72-73).
  @Test(arguments: FrameShown.allCases)
  func eachFrameDrawsTheTextItsRunActionStored(shown: FrameShown) throws {
    let frameCount = 3
    let expected = (1...frameCount).map {
      Self.unwrittenText + String(repeating: Self.appendedSuffix, count: $0)
    }

    let (drawn, stored) = try Self.appendingToADrawnTextFrames(frameCount, shown: shown)

    #expect(drawn == expected.map { [$0] }, "\(drawn)")
    #expect(stored == expected, "\(stored)")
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
      root.clickableBox { actions in
        actions.sendText(sentTextID, asActionNamed: actionNameID)
        actions.u8(NativeSwiftWireOpcode.hostMetadataAction).int(metadataActionID)
          .int(actionMetadataID)
      }
      root.textMerge(into: actionNameID, actionNamePrefixID, hostValueTextID)
      root.textMerge(into: actionMetadataID, actionNamePrefixID, hostValueTextID)
    }
  }

  /// A click after a frame names its actions by the texts that frame wrote later in the document:
  /// AndroidX reads the name and metadata at click time (HostNamedActionOperation.java:110,
  /// HostActionMetadataOperation.java:98@eea249910d72), after the paint wrote them.
  @Test func aClickNamesItsActionsByTextsTheFrameWroteLater() throws {
    let writtenName = Self.actionNamePrefix + "\(Int(Self.writtenHostValue))"
    let session = try NativeSwiftDocumentSession.open(data: Self.actionTextsWrittenLaterDocument)
    _ = try session.snapshot(timeSeconds: 0)
    _ = session.setFloat(Self.writtenHostValue, for: Matrix.hostVariableName)
    _ = try session.snapshot(timeSeconds: Self.frameSeconds)

    let events = try session.click(
      componentID: ResolutionTestDocument.clickBoxID, timeSeconds: Self.frameSeconds)

    #expect(
      events == [
        .namedAction(name: writtenName, value: .text(Self.unwrittenText)),
        .actionWithMetadata(id: Self.metadataActionID, metadata: writtenName),
      ], "\(String(describing: events))")
  }

  // MARK: Host calls between a frame and a paint

  /// The scroll box beside the canvas, and the particle system with its one variable.
  static let scrollBoxID = 460
  static let particleSystemID = 461
  static let particleVariableID = 462

  /// A canvas whose run action copies the box's width as text and plays a sound, then draws the
  /// copy; a scroll box beside it and a particle system the host can step.
  static let runActionTextDocument = SizeAnimationPaintSpec.document(
    values: { document in
      document.u8(NativeSwiftWireOpcode.dataSound).int(soundID).int(soundBytes.count)
        .raw(soundBytes)
      document.text(id: paintWrittenTextID, unwrittenText)
      document.textFromFloat(widthTextID, .variable(SizeAnimationPaintSpec.widthID))
      steppableParticles(document)
    },
    canvas: { canvas in
      canvas.runAction { actions in
        actions.setText(into: paintWrittenTextID, fromTextAt: widthTextID)
        actions.u8(NativeSwiftWireOpcode.playSound).int(soundID)
      }
      canvas.drawText(paintWrittenTextID)
    },
    besideTheCanvas: { $0.box(componentID: scrollBoxID) { $0.scrollSettlingOnEvenNotches() } })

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

  /// A particle snapshot after a failed frame runs no run action and reads the text unwritten:
  /// AndroidX runs a run action whole (RunActionOperation.java:80-98@eea249910d72).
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

  /// A host call between the frame at time 0 and the paint.
  enum HostCall: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case none
    case repeatSnapshot
    case releaseScroll
    case particleSnapshot
    case hostEvent

    var testDescription: String { rawValue }

    func call(on session: NativeSwiftDocumentSession) throws {
      let spec = NativeSwiftRunActionSpecTests.self
      switch self {
      case .none: break
      case .repeatSnapshot:
        try spec.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)
      case .releaseScroll:
        _ = try session.releaseScroll(
          componentID: spec.scrollBoxID,
          sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
          measurement: nil, timeSeconds: 0)
      case .particleSnapshot:
        _ = try session.particleSnapshot(id: spec.particleSystemID, timeSeconds: 0)
      case .hostEvent:
        _ = try session.dispatchEvent(
          type: spec.eventType, metadata: spec.eventFilter, data: [], timeSeconds: 0)
      }
    }
  }

  /// A paint at the shown width runs the run action at that width whatever the host called since
  /// the frame: it draws the shown width's text, not the laid-out one.
  @Test(arguments: HostCall.allCases)
  func aPaintDrawsTheShownWidthsRunActionText(after hostCall: HostCall) throws {
    let shownWidthText = "\(Int(SizeAnimationPaintSpec.shownWidth))"
    let frames = try SizeAnimationPaintSpec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.runActionTextDocument))
    try hostCall.call(on: frames.session)

    let painted = try frames.paint(boxWidth: SizeAnimationPaintSpec.shownWidth)

    let texts = painted.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
    #expect(texts == [shownWidthText], "\(texts)")
  }

  /// A host call after a frame runs no run action: the frame's one sound, nothing more, and the
  /// text the frame wrote.
  @Test(arguments: HostCall.allCases)
  func aHostCallRunsNoRunAction(_ hostCall: HostCall) throws {
    let laidOutWidthText = "\(Int(SizeAnimationPaintSpec.laidOutWidth))"
    let session = try NativeSwiftDocumentSession.open(data: Self.runActionTextDocument)
    try Self.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)

    try hostCall.call(on: session)

    #expect(session.takeFrameEffects() == Self.oneSound)
    #expect(session.currentValues().texts[Self.paintWrittenTextID] == laidOutWidthText)
  }

  /// A host call between frames leaves the run action's counter at one step a frame.
  @Test(arguments: HostCall.allCases)
  func aHostCallDoesNotStepTheRunActionCounter(_ hostCall: HostCall) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.runActionCounterDocument)
    _ = try session.snapshot(timeSeconds: 0)

    try hostCall.call(on: session)

    #expect(session.currentValues().floats[Self.counterID] == Self.counterStart + 1)
  }
}
