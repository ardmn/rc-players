import Testing

@testable import RcNativePlayerCore

/// `NativeSwiftColorMath` against the HSV definition AndroidX's `ColorAttribute` and
/// `ColorExpression` use (hue as a fraction of the colour wheel), and `Utils.interpolateColor`.
@Suite struct NativeSwiftColorMathTests {
  private typealias Attribute = NativeSwiftColorAttributeType

  private static let opaqueRed: UInt32 = 0xFFFF_0000
  private static let opaqueGreen: UInt32 = 0xFF00_FF00
  private static let opaqueBlue: UInt32 = 0xFF00_00FF
  private static let opaqueGrey: UInt32 = 0xFF80_8080
  /// Red, green and blue sit a third of the wheel apart, red at 0.
  private static let greenHue: Float = 1.0 / 3
  private static let blueHue: Float = 2.0 / 3

  @Test func primariesHaveTheirHues() {
    let hues = [Self.opaqueRed, Self.opaqueGreen, Self.opaqueBlue].map {
      NativeSwiftColorMath.colorAttribute(Attribute.hue, of: $0)
    }

    #expect(hues == [0, Self.greenHue, Self.blueHue])
  }

  @Test func aGreyHasNoHueOrSaturation() {
    let hue = NativeSwiftColorMath.colorAttribute(Attribute.hue, of: Self.opaqueGrey)
    let saturation = NativeSwiftColorMath.colorAttribute(Attribute.saturation, of: Self.opaqueGrey)

    #expect(hue == 0)
    #expect(saturation == 0)
  }

  @Test func aPrimaryIsFullySaturatedAndBright() {
    let saturation = NativeSwiftColorMath.colorAttribute(Attribute.saturation, of: Self.opaqueRed)
    let brightness = NativeSwiftColorMath.colorAttribute(Attribute.brightness, of: Self.opaqueRed)

    #expect(saturation == 1)
    #expect(brightness == 1)
  }

  @Test func hsvBuildsThePrimariesBack() {
    let colors = [0, Self.greenHue, Self.blueHue].map {
      NativeSwiftColorMath.hsvColor(alpha: 1, hue: $0, saturation: 1, brightness: 1)
    }

    #expect(colors == [Self.opaqueRed, Self.opaqueGreen, Self.opaqueBlue])
  }

  @Test func interpolationEndsAtEachColour() {
    let start = NativeSwiftColorMath.interpolateColor(Self.opaqueRed, Self.opaqueBlue, tween: 0)
    let end = NativeSwiftColorMath.interpolateColor(Self.opaqueRed, Self.opaqueBlue, tween: 1)

    #expect(start == Self.opaqueRed)
    #expect(end == Self.opaqueBlue)
  }

  /// `Utils.interpolateColor` returns the first colour for a NaN tween.
  @Test func aNaNTweenKeepsTheFirstColour() {
    let color = NativeSwiftColorMath.interpolateColor(
      Self.opaqueRed, Self.opaqueBlue, tween: .nan)

    #expect(color == Self.opaqueRed)
  }

  /// A channel a document computes as infinite saturates instead of trapping.
  @Test func aNonFiniteChannelSaturates() {
    let color = NativeSwiftColorMath.argbColor(alpha: 1, red: .infinity, green: -.infinity, blue: 0)

    #expect(color == Self.opaqueRed)
  }
}
