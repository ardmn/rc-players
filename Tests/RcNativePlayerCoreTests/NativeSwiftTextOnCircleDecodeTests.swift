import Foundation
import Testing

@_spi(Conformance) @testable import RcNativePlayerCore

/// How the core decodes op 57, `DrawTextOnCircle`: five NaN-boxable geometry words, then the
/// alignment and placement as single ordinal bytes. Reading either byte any wider would
/// desynchronise every operation after it.
@Suite struct NativeSwiftTextOnCircleDecodeTests {
  private typealias Alignment = NativeSwiftTextOnCircleAlignment
  private typealias Placement = NativeSwiftTextOnCirclePlacement
  private typealias ValueIndex = NativeSwiftTextOnCircle.ValueIndex

  /// One `DrawTextOnCircle` as AndroidX `DrawTextOnCircle.apply` writes it: the text id, five
  /// geometry words, then the alignment and placement bytes.
  struct WireTextOnCircle {
    let textID: Int
    let centerX: Int
    let centerY: Int
    let radius: Int
    let startAngle: Int
    let warpRadiusOffset: Int
    let alignment: Int
    let placement: Int

    /// The geometry words in wire order.
    var geometryWords: [Int] { [centerX, centerY, radius, startAngle, warpRadiusOffset] }

    /// A document holding only this operation, after a header.
    var document: Data {
      let writer = Writer()
      writer.header(width: Self.documentSide, height: Self.documentSide)
      writer.u8(NativeSwiftWireOpcode.drawTextOnCircle).int(textID)
      for geometryWord in geometryWords { writer.int(geometryWord) }
      writer.u8(alignment).u8(placement)
      return writer.data
    }

    /// The source documents' size: AndroidX's `Header.apply(buffer, 100, 100, ...)`.
    static let documentSide = 100
  }

  /// The source's size check: 1 opcode + 4 id + 5 * 4 words + 2 bytes.
  private static let textOnCircleWireBytes = 27

  /// The command the decoder made of `wire` and the byte extent it read for it.
  private static func decodeSingleOperation(_ wire: WireTextOnCircle) throws
    -> (command: ParsedDrawCommand, span: NativeSwiftOperationSpan)
  {
    var spans: [NativeSwiftOperationSpan] = []
    let parsed = try NativeSwiftDocumentDecoder.decode(
      wire.document, spans: &spans, toleratingRootlessData: true)
    let command = try #require(parsed.root.commands.first)
    let span = try #require(spans.first { $0.opcode == NativeSwiftWireOpcode.drawTextOnCircle })
    return (command, span)
  }

  /// Every field of `wire` is in `command` as written: the geometry words unchanged (a NaN-boxed
  /// reference keeps its id), then the two bytes as literal floats, and the operation spans
  /// exactly its wire size.
  private static func expectDecodedAsWritten(
    _ wire: WireTextOnCircle, _ command: ParsedDrawCommand, _ span: NativeSwiftOperationSpan
  ) {
    #expect(command.textID == wire.textID)
    #expect(
      command.words.prefix(ValueIndex.geometryCount)
        == wire.geometryWords.map { UInt32(truncatingIfNeeded: $0) }[...])
    #expect(command.words[ValueIndex.alignment] == Float(wire.alignment).bitPattern)
    #expect(command.words[ValueIndex.placement] == Float(wire.placement).bitPattern)
    #expect(span.endOffset - span.offset == textOnCircleWireBytes)
  }

  // Ported from rc-players `RcDocumentCodecTest.drawTextOnCircleRoundTripsIncludingItsNanEncodedGeometry`
  // (rc-player/protocol/src/commonTest/kotlin/ee/schimke/composeai/rcplayer/protocol/RcDocumentCodecTest.kt):
  // the same field values, read by the Swift decoder rather than round-tripped by the Kotlin codec.

  /// The Kotlin codec's reference form: a quiet NaN whose low bits are the float id.
  private static let kotlinCodecReferencePrefix: UInt32 = 0x7fc0_0000
  /// The source's start angle, `RcFloatWord(0x7fc0002a)`: a reference to float id 42.
  private static let codecStartAngleID = 42
  private static let kotlinCodecCase = WireTextOnCircle(
    textID: 7, centerX: Writer.literal(120), centerY: Writer.literal(120),
    radius: Writer.literal(96),
    startAngle: Int(Int32(bitPattern: kotlinCodecReferencePrefix | UInt32(codecStartAngleID))),
    warpRadiusOffset: Writer.literal(-4), alignment: Alignment.center,
    placement: Placement.inside)

  @Test func aStartAngleVariableAndTheTwoOrdinalBytesDecodeAsTheKotlinCodecWritesThem() throws {
    let (command, span) = try Self.decodeSingleOperation(Self.kotlinCodecCase)

    Self.expectDecodedAsWritten(Self.kotlinCodecCase, command, span)
    #expect(
      NativeSwiftFloatExpression.referenceID(command.words[ValueIndex.startAngle])
        == Self.codecStartAngleID)
  }

  // Ported from rc-players `AndroidxWireCompatibilityTest.androidXTextOnCircleWireRoundTripsExactly`
  // (rc-player/compat-tests/src/test/kotlin/ee/schimke/composeai/rcplayer/compat/AndroidxWireCompatibilityTest.kt):
  // the fields AndroidX `DrawTextOnCircle.apply` writes there, in its layout, decoded by the Swift
  // core. Writer (Apache 2.0), revision 66ea9cc4:
  // https://github.com/androidx/androidx/blob/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/DrawTextOnCircle.java

  /// The source's radius, `Utils.asNan(9)`: a reference to float id 9 in AndroidX's form.
  private static let androidXRadiusID = 9
  private static let androidXCase = WireTextOnCircle(
    textID: 7, centerX: Writer.literal(50), centerY: Writer.literal(60),
    radius: Writer.nanReference(androidXRadiusID), startAngle: Writer.literal(-30),
    warpRadiusOffset: Writer.literal(2), alignment: Alignment.center,
    placement: Placement.inside)

  @Test func theOperationAndroidXWritesDecodesFieldForField() throws {
    let (command, span) = try Self.decodeSingleOperation(Self.androidXCase)

    Self.expectDecodedAsWritten(Self.androidXCase, command, span)
    #expect(
      NativeSwiftFloatExpression.referenceID(command.words[ValueIndex.radius])
        == Self.androidXRadiusID)
  }
}
