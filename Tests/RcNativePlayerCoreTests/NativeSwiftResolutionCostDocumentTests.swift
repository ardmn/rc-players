import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// The benchmark's documents resolve to what each shape's definition says, so the benchmark times
/// the work it claims to.
@Suite struct NativeSwiftResolutionCostDocumentTests {
  private typealias Document = NativeSwiftResolutionCostDocument
  private typealias ValueID = NativeSwiftResolutionCostDocument.ValueID

  /// Small enough to check every value, large enough to be a chain.
  private static let size = 4
  /// A frame time whose moving value, 0.5 x `movingRate` = 50, is an integer: integer views of it
  /// are exact.
  private static let frameTime: TimeInterval = 0.5
  private static let laterFrameTime: TimeInterval = 1
  private static var movingValue: Float { Float(frameTime) * Document.movingRate }

  private static func values(
    _ shape: Document.Shape, at time: TimeInterval = frameTime
  ) throws -> NativeSwiftProbeValues {
    let session = try NativeSwiftDocumentSession.open(
      data: Document.make(shape: shape, size: size))
    return try session.probeValues(timeSeconds: time)
  }

  @Test(arguments: [
    NativeSwiftResolutionCostDocument.Shape.floats, .integerOverStatic, .integerOverMoving,
  ])
  func eachFloatExpressionAddsItsConstantToTheMovingFloat(
    shape: NativeSwiftResolutionCostDocument.Shape
  ) throws {
    let values = try Self.values(shape)

    let expected = (0..<Self.size).map { Float($0) + Document.constantFraction + Self.movingValue }
    let resolved = (0..<Self.size).map { values.floats[ValueID.firstExpression + $0] }
    #expect(resolved == expected)
  }

  @Test func integerOverStaticReadsTheStaticFloat() throws {
    let values = try Self.values(.integerOverStatic)

    #expect(values.integers[ValueID.integerExpression] == Int(Document.staticValue))
  }

  @Test func integerOverMovingReadsTheMovingFloatsIntegerView() throws {
    let values = try Self.values(.integerOverMoving)

    #expect(values.integers[ValueID.integerExpression] == Int(Self.movingValue))
  }

  @Test func theFloatsShapeDeclaresNoIntegerExpression() throws {
    let values = try Self.values(.floats)

    #expect(values.integers[ValueID.integerExpression] == nil)
  }

  /// Each pair adds 1 through the integer view and `chainFloatStep` through the float, all in one
  /// pass: the last float is the moving value + pairs + `chainFloatStep`.
  @Test func theChainResolvesEveryPairInOnePass() throws {
    let values = try Self.values(.interleavedChain)

    let lastFloat = values.floats[Document.lastChainFloatID(pairs: Self.size)]
    #expect(lastFloat == Self.movingValue + Float(Self.size) + Document.chainFloatStep)
  }

  /// Every text constant holds its value, the host's write replaces the named one, and the text
  /// step formats the moving float.
  @Test func theTextsDocumentHoldsItsTextsTakesAHostWriteAndFormatsTheMovingFloat() throws {
    let hostText = "written by the host"
    let session = try NativeSwiftDocumentSession.open(data: Document.makeTexts(count: Self.size))
    #expect(session.setString(hostText, for: Document.hostTextName))

    let values = try session.probeValues(timeSeconds: Self.frameTime)

    let unwrittenIndices = 1..<Self.size
    let unwritten = unwrittenIndices.map { values.texts[ValueID.firstText + $0] }
    #expect(unwritten == unwrittenIndices.map(Document.textConstant(at:)))
    #expect(values.texts[ValueID.firstText] == hostText)
    #expect(values.texts[ValueID.formattedText] == "\(Int(Self.movingValue))")
  }

  @Test(arguments: NativeSwiftResolutionCostDocument.Shape.allCases)
  func everyShapeMovesWithTheClock(shape: NativeSwiftResolutionCostDocument.Shape) throws {
    let first = try Self.values(shape).floats[ValueID.moving]
    let later = try Self.values(shape, at: Self.laterFrameTime).floats[ValueID.moving]

    #expect(first == Self.movingValue)
    #expect(later == Float(Self.laterFrameTime) * Document.movingRate)
  }
}
