import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// AndroidX `RcPlayerImperativeExpressionTest` ([b618c2fa5d64](https://android.googlesource.com/platform/frameworks/support/+/b618c2fa5d64/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerImperativeExpressionTest.kt)):
/// a draw sees the value written before it. `loopAccumulator_readsTheValueAfterTheLoop` is in
/// `NativeSwiftLoopConditionalResolutionTests.aLoopAccumulatorReadsTheValueAfterTheLoop`.
@Suite struct NativeSwiftImperativeExpressionTests {
  /// The bar widths the AndroidX tests assign: 20 then 80.
  private static let (firstWidth, secondWidth): (Float, Float) = (20, 80)
  /// `drawBar`'s tops: the first bar at 0, the second at 50.
  private static let (firstBarTop, secondBarTop): (Float, Float) = (0, 50)
  /// The first id `createFloatId` hands out (`RemoteComposeState.START_ID`).
  private static let widthID = 42
  /// The frames `framesWithStateChangesWhileDrawing` settles, then counts.
  private static let (settleFrames, countedFrames) = (3, 10)
  /// One `mainClock.advanceTimeByFrame()`: the Compose test clock's 16 ms frame.
  private static let frameSeconds: TimeInterval = 0.016

  /// The document `reassignedVariable_…` and `variableReassignedEachPass_…` share: width = 20,
  /// a bar, width = 80, a bar.
  private static let reassignedDocument = ResolutionTestDocument.data { document in
    document.floatExpression(widthID, [.literal(firstWidth)])
    document.drawBar(top: firstBarTop, widthFrom: widthID)
    document.floatExpression(widthID, [.literal(secondWidth)])
    document.drawBar(top: secondBarTop, widthFrom: widthID)
  }

  /// `RcPlayerImperativeExpressionTest.snapshotOfFunctionOutput_keepsTheValueFromItsCall`: a
  /// copy of a function's output taken after each call keeps that call's value, 20 then 80.
  @Test func aSnapshotOfAFunctionOutputKeepsTheValueFromItsCall() throws {
    let (functionID, argumentID, firstCopyID, secondCopyID) = (43, 44, 45, 46)
    let documentBytes = ResolutionTestDocument.data { document in
      document.floatFunction(functionID, argumentID: argumentID) { body in
        body.floatExpression(Self.widthID, [.variable(argumentID)])
      }
      document.callFloatFunction(functionID, Self.firstWidth)
      document.floatExpression(firstCopyID, [.variable(Self.widthID), .literal(0), .add])
      document.callFloatFunction(functionID, Self.secondWidth)
      document.floatExpression(secondCopyID, [.variable(Self.widthID), .literal(1), .multiply])
      document.drawBar(top: Self.firstBarTop, widthFrom: firstCopyID)
      document.drawBar(top: Self.secondBarTop, widthFrom: secondCopyID)
    }

    let result = Result { try NativeSwiftDocumentSession.open(data: documentBytes).snapshot() }

    try withKnownIssue("a FloatFunctionCall is refused at decode") {
      let widths = try result.get().drawnWidths
      #expect(widths == [Self.firstWidth, Self.secondWidth], "\(widths)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "operation family not migrated")
    }
  }

  /// `RcPlayerImperativeExpressionTest.reassignedVariable_readsTheLatestAssignment`: each bar
  /// reads the assignment just before it, 20 then 80.
  @Test func aReassignedVariableReadsTheLatestAssignment() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.reassignedDocument)

    let widths = try session.snapshot().drawnWidths

    #expect(widths == [Self.firstWidth, Self.secondWidth], "\(widths)")
  }

  /// AndroidX applies each canvas operation after its variables update, in wire order
  /// (CanvasLayout.java:214-229@eea249910d72): T merged to "A", drawn, merged to "B", drawn.
  @Test func aReassignedTextDrawsTheMergeBeforeIt() throws {
    let (firstID, secondID, unwrittenID, mergedID) = (43, 44, 45, 46)
    let session = try ResolutionTestDocument.session { document in
      document.text(id: firstID, "A")
      document.text(id: secondID, "B")
      document.textMerge(into: mergedID, firstID, unwrittenID)
      document.drawText(mergedID)
      document.textMerge(into: mergedID, secondID, unwrittenID)
      document.drawText(mergedID)
    }

    let texts = try session.snapshot().drawnTexts

    #expect(texts == ["A", "B"], "\(texts)")
  }

  /// As `aReassignedTextDrawsTheMergeBeforeIt`, for the integer that selects a drawn path: each
  /// draw takes the path selected just before it.
  @Test func aReselectedPathDrawsThePathSelectedBeforeIt() throws {
    let (firstPathID, secondPathID, selectorID) = (43, 44, 45)
    let session = try ResolutionTestDocument.session { document in
      document.pathData(firstPathID, lineTo: Self.firstWidth)
      document.pathData(secondPathID, lineTo: Self.secondWidth)
      document.integerExpression(selectorID, [.literal(firstPathID)])
      document.drawPath(selectedBy: selectorID)
      document.integerExpression(selectorID, [.literal(secondPathID)])
      document.drawPath(selectedBy: selectorID)
    }

    let pathEnds = try session.snapshot().allDrawCommands
      .filter { $0.kind == NativeSwiftDrawKind.path }.map { $0.path.last?.values.last }

    #expect(pathEnds == [Self.firstWidth, Self.secondWidth], "\(pathEnds)")
  }

  /// `RcPlayerImperativeExpressionTest.conditionalAssignment_readsTheBranchValue`: width = 20,
  /// then 80 inside `1 > 0`; the bar after the conditional is 80 wide.
  @Test func aConditionalAssignmentReadsTheBranchValue() throws {
    let (holdingLeft, holdingRight): (Float, Float) = (1, 0)
    let documentBytes = ResolutionTestDocument.data { document in
      document.floatExpression(Self.widthID, [.literal(Self.firstWidth)])
      document.conditional(
        NativeSwiftConditionalType.greaterThan, .literal(holdingLeft), .literal(holdingRight)
      ) { branch in
        branch.floatExpression(Self.widthID, [.literal(Self.secondWidth)])
      }
      document.drawBar(top: Self.firstBarTop, widthFrom: Self.widthID)
    }

    let result = Result { try NativeSwiftDocumentSession.open(data: documentBytes).snapshot() }

    try withKnownIssue("a float expression inside a conditional body is refused at decode") {
      let widths = try result.get().drawnWidths
      #expect(widths == [Self.secondWidth], "\(widths)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "not yet structurally migrated")
    }
  }

  /// `RcPlayerImperativeExpressionTest.loopDrawingAtItsIndex_doesNotChangeStateEachFrame`: a
  /// four-pass loop drawing [index] * 20 to + 10 asks for no frame of its own.
  @Test func aLoopDrawingAtItsIndexDoesNotChangeStateEachFrame() throws {
    let (indexID, leftID, rightID) = (Self.widthID, 43, 44)
    let (passes, spacing, rectWidth, rectHeight): (Float, Float, Float, Float) = (4, 20, 10, 10)
    let documentBytes = ResolutionTestDocument.data { document in
      document.loop(indexID: indexID, from: 0, until: passes) { body in
        body.floatExpression(leftID, [.variable(indexID), .literal(spacing), .multiply])
        body.floatExpression(rightID, [.variable(leftID), .literal(rectWidth), .add])
        body.drawRect(
          left: .variable(leftID), top: .literal(0), right: .variable(rightID),
          bottom: .literal(rectHeight))
      }
    }

    let result = Result { try Self.framesWithStateChanges(drawing: documentBytes) }

    try withKnownIssue("a float expression inside a loop body is refused at decode") {
      let changedFrames = try result.get()
      #expect(changedFrames == 0)
    } matching: {
      ResolutionTestDocument.isRefusal($0, "not yet structurally migrated")
    }
  }

  /// `RcPlayerImperativeExpressionTest.variableReassignedEachPass_doesNotChangeStateEachFrame`:
  /// the reassigned document asks for no frame of its own.
  @Test func aVariableReassignedEachPassDoesNotChangeStateEachFrame() throws {
    let changedFrames = try Self.framesWithStateChanges(drawing: Self.reassignedDocument)

    #expect(changedFrames == 0)
  }

  /// `framesWithStateChangesWhileDrawing`: of `countedFrames` frames after `settleFrames`, those
  /// that ask the host for another frame or draw differently from the frame before.
  private static func framesWithStateChanges(drawing documentBytes: Data) throws -> Int {
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)
    let frames = (0..<(settleFrames + countedFrames)).map { TimeInterval($0) * frameSeconds }
    var previousRects: [[Float]]?
    var changedFrames = 0
    for (frame, timeSeconds) in frames.enumerated() {
      let snapshot = try session.snapshot(timeSeconds: timeSeconds)
      let rects = snapshot.allDrawCommands.filter { $0.kind == NativeSwiftDrawKind.rect }
        .map(\.values)
      let asksForAFrame = snapshot.needsContinuousFrames || snapshot.hostWakeAfter != nil
      let changed = asksForAFrame || (previousRects.map { $0 != rects } ?? false)
      if frame >= settleFrames, changed { changedFrames += 1 }
      previousRects = rects
    }
    return changedFrames
  }
}

extension Writer {
  /// `drawBar`: a rect from x 0 to `[valueID]`, between `top` and `top + 50`.
  fileprivate func drawBar(top: Float, widthFrom valueID: Int) {
    let barHeight: Float = 50
    drawRect(
      left: .literal(0), top: .literal(top), right: .variable(valueID),
      bottom: .literal(top + barHeight))
  }

  /// `FloatFunctionDefine` of one argument: `functionID`, `argumentID`, then `body`.
  fileprivate func floatFunction(_ functionID: Int, argumentID: Int, _ body: (Writer) -> Void) {
    let argumentCount = 1
    container(body) {
      $0.u8(NativeSwiftWireOpcode.functionDefine).int(functionID).int(argumentCount)
        .int(argumentID)
    }
  }

  /// `FloatFunctionCall` of `functionID` with one argument.
  fileprivate func callFloatFunction(_ functionID: Int, _ argument: Float) {
    let argumentCount = 1
    u8(NativeSwiftWireOpcode.functionCall).int(functionID).int(argumentCount).float(argument)
  }
}
