import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// A host event after a paint pass, and a run whose write is not finite only in a paint's settle
/// walk, beside the spec's cells.
extension NativeSwiftRunActionSpecTests {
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

  /// A counter a canvas draws before and after the run action that steps it.
  static let settleCounterID = 491
  static let settleCounterStart: Float = 10
  static let settleCounterPlusOneID = 492
  /// The box width, copied after the run action, so the action reads it forward.
  static let widthCopyID = 493
  /// What the run action's second write divides: by the copied width less the shown width, zero
  /// only in a paint's settle walk at the shown width.
  static let settleQuotientID = 494
  static let settleQuotientExpressionID = 495
  static let settleDividend: Float = 100

  /// `draw counter; RUN_ACTION { counter += 1; quotient = 100 / (copy - shown) }; draw counter;
  /// copy = width`: the draw before the action reads the counter forward, so the settle walk runs
  /// the action, after the copy it reads forward.
  static let runNonFiniteInThePaintSettleDocument = SizeAnimationPaintSpec.document(
    values: { document in
      document.floatConstant(settleCounterID, settleCounterStart)
      document.floatExpression(
        settleCounterPlusOneID, [.variable(settleCounterID), .literal(1), .add])
      document.floatConstant(settleQuotientID, 0)
      document.floatExpression(
        settleQuotientExpressionID,
        [
          .literal(settleDividend), .variable(widthCopyID),
          .literal(SizeAnimationPaintSpec.shownWidth), .subtract, .divide,
        ])
    },
    canvas: { canvas in
      canvas.drawRect(widthFrom: settleCounterID)
      canvas.runAction { actions in
        actions.setFloat(settleCounterID, toExpression: settleCounterPlusOneID)
        actions.setFloat(settleQuotientID, toExpression: settleQuotientExpressionID)
      }
      canvas.drawRect(widthFrom: settleCounterID)
      canvas.floatExpression(widthCopyID, [.variable(SizeAnimationPaintSpec.widthID)])
    })

  /// A run whose write is not finite only in a paint's settle walk keeps its counter step: both
  /// draws show the counter stepped once.
  // AndroidX writes Infinity there (AnimatedFloatExpression.java:876); rule (d) skips that write.
  @Test func aRunWithANonFiniteWriteInAPaintsSettleKeepsItsOtherWrite() throws {
    typealias Spec = SizeAnimationPaintSpec
    let frames = try Spec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.runNonFiniteInThePaintSettleDocument))

    let painted = Spec.rectRightEdges(try frames.paint(boxWidth: Spec.shownWidth))

    let steppedOnce = Self.settleCounterStart + 1
    #expect(painted == [steppedOnce, steppedOnce])
  }
}
