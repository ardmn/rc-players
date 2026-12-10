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
  static let paintWrittenTextID = 70
  static let widthTextID = 71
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
  static let soundID = 6
  static let soundBytes = Data([1, 2, 3])
  /// `quotient := dividend / (width - 1)`, and the run action's copy of it.
  static let quotientID = 30
  static let quotientCopyID = 41
  static let dividend: Float = 100

  /// A box whose width `quotient` divides by, and a run action copying `quotient` and playing a
  /// sound. Before layout the width is seeded 1 (Component.java:260-262@eea249910d72), so a walk
  /// before the measurement divides by zero.
  static let runActionDividingByAMeasuredWidthDocument =
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.u8(NativeSwiftWireOpcode.dataSound).int(soundID).int(soundBytes.count)
        .raw(soundBytes)
      document.componentWidth(
        of: SizeAnimationPaintSpec.boxID, into: SizeAnimationPaintSpec.widthID)
      document.floatExpression(
        quotientID,
        [
          .literal(dividend), .variable(SizeAnimationPaintSpec.widthID), .literal(1), .subtract,
          .divide,
        ])
      document.root { root in
        root.box(componentID: SizeAnimationPaintSpec.boxID)
        root.runAction { actions in
          actions.setFloat(quotientCopyID, toExpression: quotientID)
          actions.u8(NativeSwiftWireOpcode.playSound).int(soundID)
        }
      }
    }

  /// A run action whose first walk fails on the seeded width runs once, after layout
  /// (Component.java:425): 100 / (40 - 1), and its sound once, as the player did before. AndroidX
  /// skips a sound in a run action (RunActionOperation.java:95-98); tracked separately.
  @Test func aRunActionWhoseFirstWalkFailsRunsOnceAfterLayout() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.runActionDividingByAMeasuredWidthDocument)

    _ = try session.snapshot(
      measuredComponents: SizeAnimationPaintSpec.box(width: SizeAnimationPaintSpec.laidOutWidth))

    #expect(session.takeFrameEffects() == [.playSound(id: Self.soundID, data: Self.soundBytes)])
    #expect(
      session.currentValues().floats[Self.quotientCopyID]
        == Self.dividend / (SizeAnimationPaintSpec.laidOutWidth - 1))
  }
}
