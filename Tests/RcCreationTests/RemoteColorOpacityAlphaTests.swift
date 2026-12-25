import RcWireOperations
import Testing

@testable import RcCreation
@testable import RcNativePlayerCore

private let halfOpaque = 0.5
/// The alpha id is the upper half of an IDARGB `ColorExpression`'s mode word.
private let alphaIDShift = 16

/// The alpha a faded host colour's document computes. AndroidX's `ColorExpression` packs it into a
/// byte without clamping, so the document itself keeps it in 0...1.
@Suite struct RemoteColorOpacityAlphaTests {
  @Test(arguments: [(3.0, 1.0), (-1.0, 0.0), (1.5, 0.75)])
  func aFactorBeyondOneLeavesTheDrawnAlphaInRange(factor: Double, expected: Double) throws {
    let accent = RemoteVariable("accent", default: RemoteColorValue.white)
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteColor(accent).opacity(factor)
    }

    let alpha = try alphaTheDocumentComputes(document, from: halfOpaque)

    #expect(alpha == Float(expected))
  }

  /// The colour expression's alpha, when the source colour's alpha reads `sourceAlpha`.
  private func alphaTheDocumentComputes(
    _ document: RemoteDocument, from sourceAlpha: Double
  ) throws -> Float {
    let operations = try WireDocument.load(from: document.encode()).operations
    let alphaID = try #require(
      operations.compactMap { operation -> Int32? in
        guard case .colorExpression(let color) = operation else { return nil }
        return color.flagsAndMode >> alphaIDShift
      }.first)
    let sourceID = try #require(
      operations.compactMap { operation -> Int32? in
        guard case .colorAttribute(let attribute) = operation,
          Int32(attribute.type) == ColorAttribute.colorAlpha
        else { return nil }
        return attribute.id
      }.first)
    let expression = try #require(
      operations.compactMap { operation -> FloatExpression? in
        guard case .floatExpression(let expression) = operation, expression.id == alphaID
        else { return nil }
        return expression
      }.first)
    return try NativeSwiftFloatExpression.evaluate(
      expression.expression.map(\.bitPattern), values: [Int(sourceID): Float(sourceAlpha)],
      opcode: Int(OpCode.floatExpression.rawValue), offset: 0)
  }
}
