import Testing

@testable import RcNativePlayerCore

@Suite struct NativeSwiftTextSizeWeightTests {
  /// Android's text size before any is set: `SkFont`'s 12 px (SkFont.cpp:47).
  private static let androidDefaultSizePixels: Float = 12
  /// A size `Paint.setTextSize` ignores (hwui Paint.cpp:1001).
  private static let negativeSize: Float = -5
  /// Past any screen but finite: `Paint.setTextSize` has no cap.
  private static let hugeSize: Float = 1e30
  /// A fraction above .5, and the weight AndroidX's `(int)` makes of it (CoreText.java:517).
  private static let fractionalWeight: Float = 450.7
  private static let truncatedWeight: Float = 450
  /// Exactly a half, which rounding would carry to 700.
  private static let weightAtAHalf: Float = 699.5
  /// Above the heaviest weight, with a fraction that truncation drops.
  private static let weightAboveRange: Float = 1_000.9
  /// The id the test document stores its text under.
  private static let textID = 60
  private static let weightAtAHalfTruncated: Float = 699
  /// Compose's `FontWeight.Normal` and the ends of the range `FontWeight` accepts.
  private static let normalWeight: Float = 400
  private static let lightestWeight: Float = 1
  private static let heaviestWeight: Float = 1_000

  @Test func aNaNNegativeOrInfiniteSizeIsNotTakenAndAZeroOrFiniteOneIs() {
    for ignored in [Float.nan, Self.negativeSize, -Float.infinity, Float.infinity] {
      #expect(!NativeSwiftTextSnapshot.paintTakesTextSize(ignored), "\(ignored)")
    }
    for taken in [Float(0), Self.hugeSize, Float.greatestFiniteMagnitude] {
      #expect(NativeSwiftTextSnapshot.paintTakesTextSize(taken), "\(taken)")
    }
  }

  @Test func aFractionalWeightIsTruncated() {
    #expect(NativeSwiftTextSnapshot.fontWeight(Self.fractionalWeight) == Self.truncatedWeight)
    #expect(NativeSwiftTextSnapshot.fontWeight(Self.weightAtAHalf) == Self.weightAtAHalfTruncated)
  }

  @Test func aNaNWeightIsNormalAndOthersAreHeldToFontWeightsRange() {
    let expectedWeights: [(Float, Float)] = [
      (.nan, Self.normalWeight), (-.infinity, Self.lightestWeight), (-1, Self.lightestWeight),
      (0.5, Self.lightestWeight), (Self.weightAboveRange, Self.heaviestWeight), (.infinity, Self.heaviestWeight),
    ]

    for (weight, expected) in expectedWeights {
      #expect(NativeSwiftTextSnapshot.fontWeight(weight) == expected, "\(weight)")
    }
  }

  @Test func aTextLayoutWithANegativeSizeDrawsAtAndroidsDefaultPixels() throws {
    let text = try textLayoutSnapshot(size: Self.negativeSize, weight: Self.fractionalWeight)

    #expect(text.size == Self.androidDefaultSizePixels)
    #expect(!text.sizeIsDensityTyped)
    #expect(text.weight == Self.truncatedWeight)
  }

  @Test func aTextLayoutWithAHugeSizeKeepsIt() throws {
    let text = try textLayoutSnapshot(size: Self.hugeSize, weight: Self.normalWeight)

    #expect(text.size == Self.hugeSize)
    #expect(text.sizeIsDensityTyped)
  }

  /// The text of a DP document holding one `TextLayout` of `size` and `weight`.
  private func textLayoutSnapshot(size: Float, weight: Float) throws -> NativeSwiftTextSnapshot {
    let writer = Writer()
    writer.header(
      width: 200, height: 200, density: 2, densityBehavior: NativeSwiftDensityBehavior.dp)
    writer.text(id: Self.textID, "hello")
    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
    writer.u8(NativeSwiftWireOpcode.layoutText).int(6).int(0).int(Self.textID)
      .int(Int(Int32(bitPattern: 0xFF00_0000)))
      .int(Writer.literal(size)).int(NativeSwiftFontStyle.normal)
      .int(Writer.literal(weight)).int(-1).int(1).int(1).int(1)
    writer.u8(NativeSwiftWireOpcode.containerEnd)
    writer.u8(NativeSwiftWireOpcode.containerEnd)

    let snapshot = try NativeSwiftDocumentSession.open(data: writer.data).snapshot()
    return try #require(snapshot.root.children.first?.text)
  }
}
