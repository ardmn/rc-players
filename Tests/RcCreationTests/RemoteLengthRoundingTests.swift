import RcWireOperations
import Testing

@testable import RcCreation

/// A length is written as the `Float` nearest to the points times the display scale, and an edge
/// as the nearest one to the sum of its start and length, times the scale.
@Suite struct RemoteLengthRoundingTests {
  private let unevenScale = 1.3

  @Test func anEdgeIsAddedInPointsAndScaledAfterwards() throws {
    let addedThenScaled: UInt32 = 0x3EC7_AE15
    let scaledThenAdded: UInt32 = 0x3EC7_AE14
    let (start, side) = (0.1, 0.2)  // lint-ok: two numbers whose rounded sum shows the order

    let square = try square(
      from: RemoteFloat(start), side: RemoteFloat(side), displayScale: unevenScale)

    #expect([square.right, square.bottom].map(\.bitPattern) == [addedThenScaled, addedThenScaled])
    #expect(square.right.bitPattern != scaledThenAdded)
  }

  @Test func theEdgesOfAnArcAreAddedInPointsAndScaledAfterwards() throws {
    let subtractedThenScaled: UInt32 = 0x3EC7_AE15
    let addedThenScaled: UInt32 = 0x3FD8_51EA
    let (middle, radius) = (0.8, 0.5)  // lint-ok: scaled first, both edges have another last bit
    let center = RemotePoint(x: RemoteFloat(middle), y: RemoteFloat(middle))
    let arc = RemoteDrawShape.arc(
      center: center, radius: RemoteFloat(radius), startAngle: 0, sweep: 90)

    let written = try first(of: arc, displayScale: unevenScale) { operation -> DrawArc? in
      guard case .drawArc(let arc) = operation else { return nil }
      return arc
    }

    #expect(
      [written.left, written.top].map(\.bitPattern) == [subtractedThenScaled, subtractedThenScaled])
    #expect(
      [written.right, written.bottom].map(\.bitPattern) == [addedThenScaled, addedThenScaled])
  }

  /// The size of a text style is rounded to a `Float` before it is scaled, not only afterwards.
  @Test func theSizeOfATextStyleIsScaledAsAFloat() throws {
    let roundedThenScaled: UInt32 = 0x41B3_EB84
    let styleSize = 17.3  // lint-ok: scaled as a Double, it has another last bit
    let document = RemoteDocument(width: 100, height: 100, displayScale: unevenScale) {
      RemoteText("Styled").font(.textStyle(size: styleSize))
    }

    let operations = try WireDocument.load(from: document.encode()).operations

    let size = try #require(
      operations.lazy.compactMap { operation -> FloatExpression? in
        guard case .floatExpression(let expression) = operation else { return nil }
        return expression
      }.first)
    #expect(size.expression.first?.bitPattern == roundedThenScaled)
  }

  @Test(arguments: [1.0, 2.0])
  func aNegativeZeroKeepsItsSign(displayScale: Double) throws {
    let negativeZero = RemoteFloat(-0.0)

    let square = try square(from: negativeZero, side: negativeZero, displayScale: displayScale)

    #expect(
      [square.left, square.top, square.right, square.bottom].allSatisfy { $0.sign == .minus })
  }

  /// Each number is finite, but not the one that would be written.
  @Test(arguments: [
    (start: 3e38, side: 3e38, displayScale: 1.0), (start: 0, side: 3e38, displayScale: 2),
    (start: -3e38, side: 3e38, displayScale: 2),
  ])
  func aLengthBeyondEveryFloatIsRefused(start: Double, side: Double, displayScale: Double) {
    #expect(throws: RemoteEncodingError.nonFiniteValue) {
      try square(from: RemoteFloat(start), side: RemoteFloat(side), displayScale: displayScale)
    }
  }

  /// Only the left and top edges are beyond every `Float`.
  @Test func anArcThatStartsBeyondEveryFloatIsRefused() {
    let farMiddle = RemoteFloat(-3e38)
    let arc = RemoteDrawShape.arc(
      center: RemotePoint(x: farMiddle, y: farMiddle), radius: 3e38, startAngle: 0, sweep: 90)

    #expect(throws: RemoteEncodingError.nonFiniteValue) {
      try first(of: arc, displayScale: 1) { _ in true }
    }
  }

  private func square(
    from start: RemoteFloat, side: RemoteFloat, displayScale: Double
  ) throws -> DrawRect {
    let square = RemoteDrawShape.rect(RemoteRect(x: start, y: start, width: side, height: side))
    return try first(of: square, displayScale: displayScale) { operation in
      guard case .drawRect(let rect) = operation else { return nil }
      return rect
    }
  }

  private func first<Drawing>(
    of shape: RemoteDrawShape, displayScale: Double, _ drawing: (WireOperation) -> Drawing?
  ) throws -> Drawing {
    let document = RemoteDocument(width: 100, height: 100, displayScale: displayScale) {
      RemoteCanvas { context, _ in context.fill(shape, with: .red) }
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    return try #require(operations.lazy.compactMap(drawing).first)
  }
}
