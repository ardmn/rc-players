import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// A host event after a paint pass, beside the spec's host-event cells.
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
}
