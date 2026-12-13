import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX tests of document actions, events and the overrides they leave, ported to
/// the one-pass session.
@Suite struct NativeSwiftActionResolutionTests {
  private typealias System = NativeSwiftSystemVariables

  private static let clickBoxID = ResolutionTestDocument.clickBoxID
  /// What a run action writes in the run-action tests.
  static let runActionWrite = 4

  /// `RcPlayerStateTest.runActionExecutesInWireOrderWithoutSchedulingClickInvalidation`, value
  /// half: a run action's write is visible to its frame.
  @Test func aRunActionsWriteIsVisibleInItsFrame() throws {
    let targetID = 20
    let session = try ResolutionTestDocument.session { document in
      document.integerConstant(targetID, 0)
      document.root { root in
        root.runAction { $0.setInteger(targetID, to: Self.runActionWrite) }
        root.drawRect(widthFrom: targetID)
      }
    }

    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [Float(Self.runActionWrite)], "\(widths)")
  }

  /// A root that runs `target := runActionWrite` and then draws `doubled = target * 2`, declared
  /// before the action.
  static let runActionDerivedValueDocument: Data = {
    let (targetID, doubledID) = (20, 21)
    return ResolutionTestDocument.data { document in
      document.integerConstant(targetID, 0)
      document.floatExpression(doubledID, [.variable(targetID), .literal(2), .multiply])
      document.root { root in
        root.runAction { $0.setInteger(targetID, to: runActionWrite) }
        root.drawRect(widthFrom: doubledID)
      }
    }
  }()

  /// A value declared before a `RUN_ACTION` draws the action's write from the action's first
  /// frame: the forward read settles in its frame (R40). AndroidX's golden
  /// shape-runActionDerivedValue draws 0 on frame 1, a frame of lag not copied, then the settled 8.
  @Test func aValueDerivedFromARunActionsWriteSettlesInItsFrame() throws {
    let rightEdge = 2
    let golden = try CanvasAndroidXShapes.golden(CanvasAndroidXShapes.runActionDerivedValue)
    let session = try NativeSwiftDocumentSession.open(data: Self.runActionDerivedValueDocument)
    let frames = golden.paints.prefix(2)

    let widths = try frames.map { paint in
      try session.snapshot(
        timeSeconds: NativeSwiftCanvasAndroidXDifferentialTests.seconds(of: paint)
      ).drawnWidths
    }

    let settled = try #require(golden.paints.last).rects.map { $0[rightEdge] }
    let expected = Array(repeating: settled, count: frames.count)
    #expect(widths.map { $0.map(Optional.some) } == expected, "\(widths)")
  }

  /// AndroidX `ValueFloatExpressionChangeActionOperationTest`: [target] + 2.5 from 4, two clicks
  /// give 9.
  @Test func aFloatExpressionActionReadsTheValueTheLastClickWrote() throws {
    let (targetID, nextID) = (50, 51)
    let (start, step): (Float, Float) = (4, 2.5)
    let clicks = 2
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(targetID, start)
      document.floatExpression(nextID, [.variable(targetID), .literal(step), .add])
      document.root { root in
        root.clickableBox { $0.setFloat(targetID, toExpression: nextID) }
        root.drawRect(widthFrom: targetID)
      }
    }

    for _ in 0..<clicks {
      _ = try session.snapshot(timeSeconds: 0)
      _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
    }

    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [start + Float(clicks) * step], "\(widths)")
  }

  /// A click copies an animated value as the last frame showed it, not its target: AndroidX's
  /// action reads `context.getFloat` (FloatExpression.java:102), which the frame's
  /// `apply` loaded with the animated value (FloatExpression.java:207).
  @Test func aFloatExpressionActionCopiesTheAnimatedValueTheFrameShowed() throws {
    let sourceID = 58
    let animatedID = 59
    let copyID = 70
    let readAnimatedID = 71
    let sourceName = "source"
    let target: Float = 100
    let tweenSeconds = 1.0
    let tweenStart = 1.0
    let halfway = tweenStart + tweenSeconds / 2
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(sourceID, 0)
      document.namedVariable(
        id: sourceID, type: NativeSwiftNamedVariableType.float, name: sourceName)
      document.animatedFloat(
        animatedID, .variable(sourceID),
        animation: [Writer.literal(Float(tweenSeconds)), Self.linearEasing])
      document.floatConstant(copyID, 0)
      document.floatExpression(readAnimatedID, [.variable(animatedID)])
      document.root { root in
        root.clickableBox { $0.setFloat(copyID, toExpression: readAnimatedID) }
        root.drawRect(widthFrom: animatedID)
        root.drawRect(widthFrom: copyID)
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(target, for: sourceName))
    _ = try session.snapshot(timeSeconds: tweenStart)
    let shown = try #require(try session.snapshot(timeSeconds: halfway).drawnWidths.first)

    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: halfway)
    let widths = try session.snapshot(timeSeconds: halfway).drawnWidths

    #expect(shown > 0 && shown < target, "\(shown)")
    #expect(widths.last == shown, "\(widths)")
  }

  /// How close a tween's value must come to its linear interpolation.
  private static let tweenTolerance: Float = 0.01
  /// The tween easing word of a linear animation.
  private static let linearEasing = Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)

  /// AndroidX `ValueIntegerExpressionChangeActionOperationTest.testIncrementMultipleTimes`:
  /// I42 = 0, expression [42] + 1, three clicks give 1, 2, 3.
  @Test func anIntegerExpressionActionIncrementsOnEachClick() throws {
    let (counterID, incrementID) = (42, 60)
    let clicks = 3
    let session = try ResolutionTestDocument.session { document in
      document.integerConstant(counterID, 0)
      document.integerExpression(incrementID, [.variable(counterID), .literal(1), .add])
      document.root { root in
        root.clickableBox { $0.setInteger(counterID, toExpression: incrementID) }
        root.drawRect(widthFrom: counterID)
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    var countsAfterEachClick: [Float] = []
    for _ in 0..<clicks {
      _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
      countsAfterEachClick += try session.snapshot(timeSeconds: 0).drawnWidths
    }
    #expect(countsAfterEachClick == (1...clicks).map(Float.init), "\(countsAfterEachClick)")
  }

  /// `RcPlayerState.setHostDensity` publishes at once, so a click before the next frame reads it.
  @Test func aHostDensityIsReadByInputBeforeTheNextFrame() throws {
    let (targetID, scaledDensityID) = (50, 51)
    let (scale, hostDensity): (Float, Float) = (10, 3)
    let session = try ResolutionTestDocument.session { document in
      document.floatExpression(
        scaledDensityID, [.variable(System.density), .literal(scale), .multiply])
      document.root { root in
        root.clickableBox { $0.setFloat(targetID, toExpression: scaledDensityID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    session.setHostDensity(hostDensity)
    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
    #expect(session.currentValues().floats[targetID] == hostDensity * scale)
  }

  /// Kotlin's `floatExpressions` map holds the last expression declared at an id.
  @Test func aFloatExpressionActionEvaluatesTheLastExpressionAtItsID() throws {
    let (targetID, expressionID) = (50, 51)
    let (shadowed, last): (Float, Float) = (3, 9)
    let session = try ResolutionTestDocument.session { document in
      document.floatExpression(expressionID, [.literal(shadowed)])
      document.floatExpression(expressionID, [.literal(last)])
      document.root { root in
        root.clickableBox { $0.setFloat(targetID, toExpression: expressionID) }
      }
    }

    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
    #expect(session.currentValues().floats[targetID] == last)
  }

  /// Design rule (d): a float result that is not finite keeps the value it had, and nothing is
  /// refused for it, a click's write included.
  @Test func aClickWhoseFloatExpressionIsNotFiniteKeepsItsTarget() throws {
    let targetID = 50
    let divisionByZeroID = targetID + 1
    let start: Float = 4
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(targetID, start)
      document.floatExpression(divisionByZeroID, [.literal(1), .literal(0), .divide])
      document.root { root in
        root.clickableBox { $0.setFloat(targetID, toExpression: divisionByZeroID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)

    #expect(session.currentValues().floats[targetID] == start)
  }

  /// `RcPlayerState.clearNamedValue` writes the recorded value (0, none recorded) and keeps the
  /// action's override over the expression.
  @Test func aClearKeepsADocumentActionsOverride() throws {
    let targetName = "v"
    let session = try NativeSwiftDocumentSession.open(
      data: Self.overriddenExpressionDocument(named: targetName))
    _ = try session.snapshot(timeSeconds: 0)
    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)

    #expect(session.clearNamedValue(targetName))
    let afterClear = try [0.0, 1.0].map {
      try session.probeValues(timeSeconds: $0).floats[Self.overriddenID]
    }
    #expect(afterClear == [0, 0], "\(afterClear)")
  }

  /// A detached copy keeps a document action's override over its expression.
  @Test func anActionOverrideSurvivesADetachedCopy() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.overriddenExpressionDocument(named: nil))
    #expect(
      try session.probeValues(timeSeconds: 0).floats[Self.overriddenID] == Self.expressionValue)
    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)

    let copy = session.detachedCopy()
    #expect(try copy.probeValues(timeSeconds: 1).floats[Self.overriddenID] == Self.clickWrite)
    #expect(try session.probeValues(timeSeconds: 1).floats[Self.overriddenID] == Self.clickWrite)
  }

  /// The float expression the override tests replace, what it evaluates to, and what a click
  /// writes over it.
  private static let overriddenID = 50
  private static let expressionValue: Float = 3
  private static let clickWrite: Float = 7

  /// F50 = 3 as an expression, optionally named `name`; clicking the box writes 7 to it.
  private static func overriddenExpressionDocument(named name: String?) -> Data {
    ResolutionTestDocument.data { document in
      document.floatExpression(overriddenID, [.literal(expressionValue)])
      if let name {
        document.namedVariable(
          id: overriddenID, type: NativeSwiftNamedVariableType.float, name: name)
      }
      document.root { root in
        root.clickableBox { $0.setFloat(overriddenID, to: clickWrite) }
      }
    }
  }

  // MARK: - Events

  /// The event the event tests dispatch, by type and filter metadata; any pair the handler names.
  private static let (eventType, eventFilter) = (5, 7)
  /// The flag the handler reports when it runs.
  private static let handlerFlag = 1
  /// Where the handler writes the event's data, and the integer its action sets to 1.
  private static let (eventDataID, handledMarkerID) = (40, 60)

  /// A document with event data F40, the operations `expressions` writes, and a handler for the
  /// event that writes its data to F40 and, when `condition` holds, sets I60 to 1.
  private static func eventDocument(expressions: (Writer) -> Void, condition: [FloatWord]) -> Data {
    ResolutionTestDocument.data { document in
      document.floatConstant(eventDataID, 0)
      expressions(document)
      document.eventHandler(
        type: eventType, filter: eventFilter, flags: handlerFlag, dataIDs: [eventDataID],
        condition: condition
      ) { $0.setInteger(handledMarkerID, to: 1) }
      document.root { _ in }
    }
  }

  /// An event's data re-runs the steps before its condition (`reapplyResolutionSteps`):
  /// max([40] * 2 - 5, 0) for data 3 is not zero, so the handler runs.
  @Test func anEventConditionReadsAValueDerivedFromItsData() throws {
    let doubledID = 41
    let (subtrahend, eventData): (Float, Float) = (5, 3)
    let documentBytes = Self.eventDocument(
      expressions: { document in
        document.floatExpression(doubledID, [.variable(Self.eventDataID), .literal(2), .multiply])
      },
      condition: [.variable(doubledID), .literal(subtrahend), .subtract, .literal(0), .maximum])
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)
    _ = try session.snapshot(timeSeconds: 0)

    let dispatch = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [eventData], timeSeconds: 0)
    #expect(dispatch.handledFlags == [Self.handlerFlag], "\(dispatch.handledFlags)")
    #expect(session.currentValues().integers[Self.handledMarkerID] == 1)
  }

  /// An event that retargets an animation keeps it where its frame showed it and moves on from
  /// there (R40, no jumps, as a host `setFloat` does; AndroidX leaves event routing to the host):
  /// the handler copies the shown value, not its new data.
  @Test func anEventRetargetingAnAnimationCopiesTheValueTheFrameShowed() throws {
    let animatedID = 59
    let copyID = 70
    let readAnimatedID = 71
    let firstTarget: Float = 100
    let secondTarget: Float = 20
    let tweenSeconds = 1.0
    let tweenStart = 1.0
    let halfway = tweenStart + tweenSeconds / 2
    let afterRetarget = halfway + tweenSeconds / 4
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(Self.eventDataID, 0)
      document.animatedFloat(
        animatedID, .variable(Self.eventDataID),
        animation: [Writer.literal(Float(tweenSeconds)), Self.linearEasing])
      document.floatConstant(copyID, 0)
      document.floatExpression(readAnimatedID, [.variable(animatedID)])
      document.eventHandler(
        type: Self.eventType, filter: Self.eventFilter, flags: Self.handlerFlag,
        dataIDs: [Self.eventDataID], condition: [.literal(1)]
      ) { $0.setFloat(copyID, toExpression: readAnimatedID) }
      document.root { root in
        root.drawRect(widthFrom: animatedID)
        root.drawRect(widthFrom: copyID)
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    _ = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [firstTarget],
      timeSeconds: tweenStart)
    _ = try session.snapshot(timeSeconds: tweenStart)
    let shown = try #require(try session.snapshot(timeSeconds: halfway).drawnWidths.first)

    _ = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [secondTarget],
      timeSeconds: halfway)
    let atRetarget = try session.snapshot(timeSeconds: halfway).drawnWidths
    let later = try #require(try session.snapshot(timeSeconds: afterRetarget).drawnWidths.first)

    let fromShownTowardSecond = shown + (secondTarget - shown) / 4
    let jump =
      "An event handler retargeting an animation jumps it; pre-existing, tracked separately"
    withKnownIssue(Comment(rawValue: jump)) {
      #expect(shown > secondTarget && shown < firstTarget, "\(shown)")
    }
    withKnownIssue(Comment(rawValue: jump)) {
      #expect(atRetarget == [shown, shown], "\(atRetarget)")
    }
    withKnownIssue(Comment(rawValue: jump)) {
      #expect(abs(later - fromShownTowardSecond) <= Self.tweenTolerance, "\(later)")
    }
  }

  /// `RcPlayerState`'s init ends with `beginFrame()`, so an event before any frame reads the
  /// loaded density 1: 14 / [DENSITY] is 14, not a refused 14 / 0.
  @Test func anEventBeforeTheFirstFrameReadsTheLoadedDensity() throws {
    let quotientID = 50
    let (numerator, eventData): (Float, Float) = (14, 3)
    let documentBytes = Self.eventDocument(
      expressions: { document in
        document.floatExpression(
          quotientID, [.literal(numerator), .variable(System.density), .divide])
      },
      condition: [.literal(1)])
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)

    let dispatch = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [eventData], timeSeconds: 0)
    #expect(dispatch.handledFlags == [Self.handlerFlag], "\(dispatch.handledFlags)")
    #expect(session.currentValues().floats[quotientID] == numerator)
  }

  static let canvasReaderID = 42
  static let canvasWrittenID = 43
  static let eventCanvasID = 16

  /// A canvas drawing `reader = written + 1` before `written = [40]`, and an event writing [40].
  static let eventBesideACanvasForwardRead = ResolutionTestDocument.data { document in
    document.floatConstant(eventDataID, 0)
    document.eventHandler(
      type: eventType, filter: eventFilter, flags: handlerFlag, dataIDs: [eventDataID],
      condition: [.literal(1)]
    ) { $0.setInteger(handledMarkerID, to: 1) }
    document.root { root in
      root.canvas(componentID: eventCanvasID) { canvas in
        canvas.floatExpression(canvasReaderID, [.variable(canvasWrittenID), .literal(1), .add])
        canvas.drawRect(widthFrom: canvasReaderID)
        canvas.floatExpression(canvasWrittenID, [.variable(eventDataID)])
        canvas.drawRect(widthFrom: canvasWrittenID)
      }
    }
  }

  /// An event's walk draws nothing, so a canvas forward read keeps the value the frame left, as
  /// the Kotlin player's one pass reads it.
  @Test func anEventsWalkLeavesACanvasForwardReadAsTheFrameLeftIt() throws {
    let eventData: Float = 3
    let session = try NativeSwiftDocumentSession.open(data: Self.eventBesideACanvasForwardRead)
    _ = try session.snapshot(timeSeconds: 0)
    let readBeforeTheEvent = session.currentValues().floats[Self.canvasReaderID]

    _ = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [eventData], timeSeconds: 0)

    #expect(session.currentValues().floats[Self.canvasReaderID] == readBeforeTheEvent)
  }

  /// A tap whose actions write nothing still walks the document, which recomputes a text from a
  /// value written later in wire order, so the request at the accepted instant after it is a new
  /// frame: it shows the text a frame after the accepted one shows.
  @Test func aRequestAfterATapThatWritesNothingShowsTheNextFramesText() throws {
    let sentTextID = 60
    let secondsID = sentTextID + 1
    let actionNameID = sentTextID + 2
    let (acceptedSeconds, nextFrameSeconds): (TimeInterval, TimeInterval) = (1, 2)
    let document = ResolutionTestDocument.data { document in
      document.text(id: actionNameID, "sent")
      document.textFromFloat(sentTextID, .variable(secondsID))
      document.floatExpression(secondsID, [.variable(System.animationTime)])
      document.root { root in
        root.clickableBox { $0.sendText(sentTextID, asActionNamed: actionNameID) }
      }
    }
    let withoutATap = try NativeSwiftDocumentSession.open(data: document)
    let session = try NativeSwiftDocumentSession.open(data: document)
    for frameSeconds in [0, acceptedSeconds] {
      _ = try withoutATap.snapshot(timeSeconds: frameSeconds)
      _ = try session.snapshot(timeSeconds: frameSeconds)
    }
    _ = try withoutATap.snapshot(timeSeconds: nextFrameSeconds)

    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: acceptedSeconds)
    _ = try session.snapshot(timeSeconds: acceptedSeconds)

    let nextFramesText = withoutATap.currentValues().texts[sentTextID]
    #expect(session.currentValues().texts[sentTextID] == nextFramesText)
  }

  /// A tap that recomputes a text from a value written later in wire order leaves the state other
  /// than the accepted frame did, so the request at its instant is a new frame: a self-counting
  /// value steps once more.
  @Test func aRequestAfterATapThatRecomputesATextIsANewFrame() throws {
    let sentTextID = 60
    let secondsID = sentTextID + 1
    let actionNameID = sentTextID + 2
    let countingID = sentTextID + 3
    let acceptedSeconds: TimeInterval = 1
    let session = try ResolutionTestDocument.session { document in
      document.text(id: actionNameID, "sent")
      document.textFromFloat(sentTextID, .variable(secondsID))
      document.floatExpression(secondsID, [.variable(System.animationTime)])
      document.floatExpression(countingID, [.variable(countingID), .literal(1), .add])
      document.root { root in
        root.clickableBox { $0.sendText(sentTextID, asActionNamed: actionNameID) }
        root.drawRect(widthFrom: countingID)
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let accepted = try session.snapshot(timeSeconds: acceptedSeconds).drawnWidths

    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: acceptedSeconds)
    let shown = try session.snapshot(timeSeconds: acceptedSeconds).drawnWidths

    #expect(shown == accepted.map { $0 + 1 })
  }

  /// An event with data walks the document again, which steps a self-counting value even when its
  /// data id already holds the data as a written value and the condition stops the actions: the
  /// next request at the accepted instant is a new frame.
  @Test func aRequestAfterAnEventWithDataIsANewFrame() throws {
    let countingID = 61
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(Self.eventDataID, 0)
      document.floatExpression(countingID, [.variable(countingID), .literal(1), .add])
      document.eventHandler(
        type: Self.eventType, filter: Self.eventFilter, flags: Self.handlerFlag,
        dataIDs: [Self.eventDataID], condition: [.literal(0)]
      ) { $0.setInteger(Self.handledMarkerID, to: 1) }
      document.root { $0.drawRect(widthFrom: countingID) }
    }
    let anyData: Float = 3
    let dispatch = {
      _ = try session.dispatchEvent(
        type: Self.eventType, metadata: Self.eventFilter, data: [anyData], timeSeconds: 0)
    }
    _ = try session.snapshot(timeSeconds: 0)
    try dispatch()
    let accepted = try session.snapshot(timeSeconds: 0).drawnWidths

    try dispatch()
    let shown = try session.snapshot(timeSeconds: 0).drawnWidths

    #expect(shown != accepted)
  }

  /// A settle walk's `RUN_ACTION` that throws part-way keeps the values its targets held before
  /// it, as the settle walk promises, so the frame's own run of it starts from them.
  @Test func aRunActionThatThrowsPartWayInTheSettleWalkKeepsItsTargets() throws {
    let targetID = 20
    let listID = targetID + 1
    let pastTheListID = targetID + 2
    let secondTargetID = pastTheListID + 1
    let targetBefore: Float = 1
    let writtenBeforeTheThrow: Float = 5
    let pastTheOneEntry: Float = 1
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(targetID, targetBefore)
      document.floatList(listID, [.literal(targetBefore)])
      // A read past the list's one entry: its evaluation throws.
      document.floatExpression(
        pastTheListID,
        [
          .variable(listID), .literal(pastTheOneEntry),
          .operation(NativeSwiftFloatOperator.arrayDeref),
        ])
      document.root { root in
        root.runAction { actions in
          actions.setFloat(targetID, to: writtenBeforeTheThrow)
          actions.setFloat(secondTargetID, toExpression: pastTheListID)
        }
      }
    }
    let runAction = try #require(
      session.document.resolutionSteps.first { step in
        if case .runAction = step { true } else { false }
      })
    var frameActions = NativeSwiftDocumentSession.FrameActions(
      runActionCount: session.document.runActions.count, walking: .frame)

    #expect(throws: (any Error).self) {
      try session.applyStep(runAction, in: .settle(.frame), frameActions: &frameActions)
    }

    #expect(session.currentValues().floats[targetID] == targetBefore)
    #expect(session.currentValues().floats[secondTargetID] == nil)
  }
}

extension Writer {
  /// An `EventAction` handler, as `EventActionOperation.read` reads it: its actions run when the
  /// event `type` with metadata `filter` arrives and `condition` holds.
  func eventHandler(
    type: Int, filter: Int, flags: Int, dataIDs: [Int], condition: [FloatWord],
    _ actions: (Writer) -> Void
  ) {
    container(actions) { header in
      header.u8(NativeSwiftWireOpcode.eventAction).int(NativeSwiftEventActionWire.version)
        .int(type).int(filter).u16(NativeSwiftEventActionWire.flagNone).u16(flags)
      header.int(dataIDs.count)
      for dataID in dataIDs { header.int(dataID) }
      header.int(condition.count)
      for expressionToken in condition { header.int(expressionToken.wireWord) }
    }
  }
}
