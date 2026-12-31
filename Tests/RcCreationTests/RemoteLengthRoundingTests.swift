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
    let start = RemoteFloat(0.1)
    let side = RemoteFloat(0.2)

    let square = try square(from: start, side: side, displayScale: unevenScale)

    #expect([square.right, square.bottom].map(\.bitPattern) == [addedThenScaled, addedThenScaled])
    #expect(square.right.bitPattern != scaledThenAdded)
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

  private func square(
    from start: RemoteFloat, side: RemoteFloat, displayScale: Double
  ) throws -> DrawRect {
    let document = RemoteDocument(width: 100, height: 100, displayScale: displayScale) {
      RemoteCanvas { context, _ in
        context.fill(
          .rect(RemoteRect(x: start, y: start, width: side, height: side)), with: .red)
      }
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    return try #require(
      operations.lazy.compactMap { operation -> DrawRect? in
        guard case .drawRect(let rect) = operation else { return nil }
        return rect
      }.first)
  }
}
