import Foundation
import Testing

@_spi(Conformance) @testable import RcNativePlayerCore

/// Op 57 decodes as AndroidX `DrawTextOnCircle.apply` writes it (Apache 2.0, revision 66ea9cc4):
/// https://github.com/androidx/androidx/blob/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/DrawTextOnCircle.java
@Suite struct NativeSwiftTextOnCircleDecodeTests {
  private typealias Alignment = NativeSwiftTextOnCircleAlignment
  private typealias Placement = NativeSwiftTextOnCirclePlacement
  private typealias ValueIndex = NativeSwiftTextOnCircle.ValueIndex

  /// A geometry field's word: a float literal, or a NaN-boxed reference written with `reference`.
  struct GeometryWord: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    let bits: Int

    init(floatLiteral literalValue: Float) { bits = Writer.literal(literalValue) }
    init(integerLiteral literalValue: Int) { bits = Writer.literal(Float(literalValue)) }
    private init(bits: Int) { self.bits = bits }

    static func reference(_ referenceWord: Int) -> Self { Self(bits: referenceWord) }
  }

  /// One `DrawTextOnCircle` as AndroidX `DrawTextOnCircle.apply` writes it: the text id, five
  /// geometry words, then the alignment and placement bytes.
  struct WireTextOnCircle {
    let textID: Int
    let centerX: GeometryWord
    let centerY: GeometryWord
    let radius: GeometryWord
    let startAngle: GeometryWord
    let warpRadiusOffset: GeometryWord
    let alignment: Int
    let placement: Int

    /// The geometry words in wire order.
    var geometryWords: [Int] {
      [centerX, centerY, radius, startAngle, warpRadiusOffset].map(\.bits)
    }

    /// A document holding only this operation, after a header.
    var document: Data {
      let writer = Writer()
      writer.header(width: Self.documentSide, height: Self.documentSide)
      writer.u8(NativeSwiftWireOpcode.drawTextOnCircle).int(textID)
      for geometryWord in geometryWords { writer.int(geometryWord) }
      writer.u8(alignment).u8(placement)
      return writer.data
    }

    /// The document's size, as AndroidX's `Header.apply(buffer, 100, 100, ...)` in the compat
    /// source; the codec source's header has none, and nothing here reads it.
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
    let writtenGeometry = wire.geometryWords.map { UInt32(truncatingIfNeeded: $0) }
    #expect(command.textID == wire.textID)
    #expect(Array(command.words.prefix(ValueIndex.geometryCount)) == writtenGeometry)
    #expect(command.words[ValueIndex.alignment] == Float(wire.alignment).bitPattern)
    #expect(command.words[ValueIndex.placement] == Float(wire.placement).bitPattern)
    #expect(span.endOffset - span.offset == textOnCircleWireBytes)
  }

  /// The Kotlin codec's reference form: a quiet NaN whose low bits are the float id.
  private static let kotlinCodecReferencePrefix: UInt32 = 0x7fc0_0000
  /// The source's start angle, `RcFloatWord(0x7fc0002a)`: a reference to float id 42.
  private static let codecStartAngleID = 42
  /// Ported: the fields of `drawTextOnCircleRoundTripsIncludingItsNanEncodedGeometry` in
  /// rc-player/protocol/src/commonTest/kotlin/ee/schimke/composeai/rcplayer/protocol/RcDocumentCodecTest.kt
  private static let kotlinCodecCase = WireTextOnCircle(
    textID: 7, centerX: 120, centerY: 120, radius: 96,
    startAngle: .reference(
      Int(Int32(bitPattern: kotlinCodecReferencePrefix | UInt32(codecStartAngleID)))),
    warpRadiusOffset: -4, alignment: Alignment.center, placement: Placement.inside)

  @Test func aStartAngleVariableAndTheTwoOrdinalBytesDecodeAsTheKotlinCodecWritesThem() throws {
    let (command, span) = try Self.decodeSingleOperation(Self.kotlinCodecCase)

    Self.expectDecodedAsWritten(Self.kotlinCodecCase, command, span)
    #expect(
      NativeSwiftFloatExpression.referenceID(command.words[ValueIndex.startAngle])
        == Self.codecStartAngleID)
  }

  /// The source's radius, `Utils.asNan(9)`: a reference to float id 9 in AndroidX's form.
  private static let androidXRadiusID = 9
  /// Ported: the operation AndroidX writes in `androidXTextOnCircleWireRoundTripsExactly` in
  /// rc-player/compat-tests/src/test/kotlin/ee/schimke/composeai/rcplayer/compat/AndroidxWireCompatibilityTest.kt
  private static let androidXCase = WireTextOnCircle(
    textID: 7, centerX: 50, centerY: 60, radius: .reference(Writer.nanReference(androidXRadiusID)),
    startAngle: -30, warpRadiusOffset: 2, alignment: Alignment.center, placement: Placement.inside)

  @Test func theOperationAndroidXWritesDecodesFieldForField() throws {
    let (command, span) = try Self.decodeSingleOperation(Self.androidXCase)

    Self.expectDecodedAsWritten(Self.androidXCase, command, span)
    #expect(
      NativeSwiftFloatExpression.referenceID(command.words[ValueIndex.radius])
        == Self.androidXRadiusID)
  }

  /// Not ported: both sources write CENTER (1) and INSIDE (1), so a decoder that swapped the two
  /// bytes would pass them. END (2) and OUTSIDE (0) tell the bytes apart.
  @Test func theAlignmentAndPlacementBytesKeepTheirOrder() throws {
    let distinctOrdinals = WireTextOnCircle(
      textID: Self.androidXCase.textID, centerX: Self.androidXCase.centerX,
      centerY: Self.androidXCase.centerY, radius: Self.androidXCase.radius,
      startAngle: Self.androidXCase.startAngle,
      warpRadiusOffset: Self.androidXCase.warpRadiusOffset, alignment: Alignment.end,
      placement: Placement.outside)

    let (command, span) = try Self.decodeSingleOperation(distinctOrdinals)

    Self.expectDecodedAsWritten(distinctOrdinals, command, span)
  }
}
