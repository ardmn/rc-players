import Foundation

@testable import RcNativePlayerCore

/// The synthetic documents `NativeSwiftBenchmark` times value resolution on: n float expressions,
/// in the shapes a wire-order resolver treats differently, all moving with the animation clock.
enum NativeSwiftResolutionCostDocument {
  enum Shape: String, Codable, CaseIterable {
    /// n float constants, and n float expressions each adding one of them to the moving float.
    case floats
    /// `floats`, plus one integer expression over a constant float expression.
    case integerOverStatic
    /// `floats`, plus one integer expression over the moving float, read through its integer view.
    case integerOverMoving
    /// n integer-float expression pairs, each reading the one before it in wire order.
    case interleavedChain
  }

  /// Where each shape puts its values. The ranges are apart so no shape at n = 5000 overlaps.
  enum ValueID {
    /// The moving float: `ANIMATION_TIME * movingRate`.
    static let moving = 20_000
    /// `integerOverStatic`'s constant float expression.
    static let staticFloat = 20_001
    /// The first of the n float constants (`floats`-based shapes).
    static let firstConstant = 1_000
    /// The first float expression; `interleavedChain` writes its chain from here.
    static let firstExpression = 30_000
    /// The integer expression of `integerOverStatic` and `integerOverMoving`.
    static let integerExpression = 60
    /// `makeTexts`' text step output: the moving float, formatted. Past `interleavedChain`'s last
    /// id at n = 5000, `firstExpression + 10_000`.
    static let formattedText = 45_000
    /// The first of `makeTexts`' text constants, the one a host may write by name: past the float
    /// constants at n = 5000 and below AndroidX's `MAX_STATE_DATA`, which keeps a host's text.
    static let firstText = 6_000
  }

  /// The name `makeTexts` gives its first text constant.
  static let hostTextName = "USER:benchmarkText"

  /// The text constant `makeTexts` declares at `firstText + index`.
  static func textConstant(at index: Int) -> String { "text \(index)" }

  /// `textCount` text constants, the first named so a host can write it, and one text step
  /// formatting the moving float, so every frame writes exactly one text.
  static func makeTexts(count textCount: Int) -> Data {
    let writer = Writer()
    writer.header(width: documentSide, height: documentSide)
    writeFloat(
      writer, at: ValueID.moving,
      tokens: [
        Writer.nanReference(NativeSwiftSystemVariables.animationTime), Writer.literal(movingRate),
        multiply,
      ])
    for index in 0..<textCount {
      writer.text(id: ValueID.firstText + index, textConstant(at: index))
    }
    writer.namedVariable(
      id: ValueID.firstText, type: NativeSwiftNamedVariableType.string, name: hostTextName)
    writer.textFromFloat(ValueID.formattedText, .variable(ValueID.moving))
    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(rootComponentID)
      .u8(NativeSwiftWireOpcode.containerEnd)
    return writer.data
  }

  /// How fast the moving float moves, per second of animation time, so each 60 fps frame
  /// resolves new values.
  static let movingRate: Float = 100
  /// The value `integerOverStatic`'s integer expression reads.
  static let staticValue: Float = 3
  /// The fraction each float constant adds over its index, so no constant is an integer.
  static let constantFraction: Float = 0.5
  /// What each `interleavedChain` float expression adds to the integer before it.
  static let chainFloatStep: Float = 0.5

  static func make(shape: Shape, size: Int) -> Data {
    let writer = Writer()
    writer.header(width: documentSide, height: documentSide)
    writeFloat(
      writer, at: ValueID.moving,
      tokens: [
        Writer.nanReference(NativeSwiftSystemVariables.animationTime), Writer.literal(movingRate),
        multiply,
      ])
    switch shape {
    case .interleavedChain: writeChain(writer, pairs: size)
    case .floats, .integerOverStatic, .integerOverMoving:
      writeFloats(writer, shape: shape, size: size)
    }
    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(rootComponentID)
      .u8(NativeSwiftWireOpcode.containerEnd)
    return writer.data
  }

  /// The id of `interleavedChain`'s last float expression for `pairs` pairs.
  static func lastChainFloatID(pairs: Int) -> Int { ValueID.firstExpression + pairs * 2 }

  private static let documentSide = 100
  private static let rootComponentID = 1
  private static let add = Writer.floatOperator(NativeSwiftFloatOperator.add)
  private static let multiply = Writer.floatOperator(NativeSwiftFloatOperator.mul)
  /// Integer-expression masks: bit n set marks token n as a variable id or an operator.
  private static let variableThenLiteralThenOperator = 0b101
  private static let singleVariable = 0b1

  /// A float expression at `id` over RPN `tokens`.
  private static func writeFloat(_ writer: Writer, at id: Int, tokens: [Int]) {
    writer.u8(NativeSwiftWireOpcode.animatedFloat).int(id).int(tokens.count)
    for token in tokens { writer.int(token) }
  }

  /// An integer expression at `id` over RPN `tokens`; `mask` marks the variables and operators.
  private static func writeInteger(_ writer: Writer, at id: Int, mask: Int, tokens: [Int]) {
    writer.u8(NativeSwiftWireOpcode.integerExpression).int(id).int(mask).int(tokens.count)
    for token in tokens { writer.int(token) }
  }

  /// I(2k+1) = [2k] + 1 and F(2k+2) = [2k+1] + 0.5, from F(0) = [moving], ids offset by
  /// `firstExpression`: each step reads the one before it, written earlier in the same pass.
  private static func writeChain(_ writer: Writer, pairs: Int) {
    writeFloat(writer, at: ValueID.firstExpression, tokens: [Writer.nanReference(ValueID.moving)])
    let integerAdd = Writer.integerOperator(NativeSwiftIntegerOperator.add)
    for pair in 0..<pairs {
      let floatID = ValueID.firstExpression + pair * 2
      writeInteger(
        writer, at: floatID + 1, mask: variableThenLiteralThenOperator,
        tokens: [floatID, 1, integerAdd])
      writeFloat(
        writer, at: floatID + 2,
        tokens: [Writer.nanReference(floatID + 1), Writer.literal(chainFloatStep), add])
    }
  }

  private static func writeFloats(_ writer: Writer, shape: Shape, size: Int) {
    for index in 0..<size {
      writer.u8(NativeSwiftWireOpcode.dataFloat).int(ValueID.firstConstant + index)
        .float(Float(index) + constantFraction)
    }
    for index in 0..<size {
      writeFloat(
        writer, at: ValueID.firstExpression + index,
        tokens: [
          Writer.nanReference(ValueID.firstConstant + index), Writer.nanReference(ValueID.moving),
          add,
        ])
    }
    switch shape {
    case .integerOverStatic:
      writeFloat(writer, at: ValueID.staticFloat, tokens: [Writer.literal(staticValue)])
      writeInteger(
        writer, at: ValueID.integerExpression, mask: singleVariable, tokens: [ValueID.staticFloat])
    case .integerOverMoving:
      writeInteger(
        writer, at: ValueID.integerExpression, mask: singleVariable, tokens: [ValueID.moving])
    case .floats, .interleavedChain: break
    }
  }
}
