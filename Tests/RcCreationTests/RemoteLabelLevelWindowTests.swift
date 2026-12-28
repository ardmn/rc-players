import Testing

@testable import RcCreation

/// Where the measured iPhone window shows a level.
private enum WindowPlace: CaseIterable {
  case text, container, fill, background, canvas

  var usage: ColorUsage {
    switch self {
    case .text, .container: .text
    case .fill: .view
    case .background: .background
    case .canvas: .canvasFill
    }
  }

  func document(_ style: AuthoredStyle) -> RemoteDocument {
    switch self {
    case .container:
      labelDocument { RemoteHStack { RemoteText("Text") }.foregroundStyle(style.color) }
    case .text, .fill, .background, .canvas: labelDocument(style, as: usage)
    }
  }
}

/// The red, green and blue seen over black, of 255.
private struct ScreenRGB: Equatable {
  let red: Double
  let green: Double
  let blue: Double

  var channels: [Double] { [red, green, blue] }

  init(redAndGreen: Double, blue: Double) {
    (red, green, self.blue) = (redAndGreen, redAndGreen, blue)
  }

  /// `argb` over black.
  init(argb: UInt32) {
    let channelMask: UInt32 = 0xFF
    let alphaShift: UInt32 = 24
    let redShift: UInt32 = 16
    let greenShift: UInt32 = 8
    let alpha = Double(argb >> alphaShift) / Double(channelMask)
    red = Double(argb >> redShift & channelMask) * alpha
    green = Double(argb >> greenShift & channelMask) * alpha
    blue = Double(argb & channelMask) * alpha
  }

  static let white = ScreenRGB(redAndGreen: 255, blue: 255)
  static let lightGrey = ScreenRGB(redAndGreen: 60, blue: 67)
  static let darkGrey = ScreenRGB(redAndGreen: 235, blue: 245)
}

/// What an iPhone window showed for a level with one `.opacity(factor)`.
private struct WindowReading: Sendable, CustomTestStringConvertible {
  struct Colors: Sendable {
    /// The same in a text, a container, a fill and a background.
    let plain: ScreenRGB
    let canvas: ScreenRGB

    init(_ plain: ScreenRGB, canvas: ScreenRGB? = nil) {
      self.plain = plain
      self.canvas = canvas ?? plain
    }
  }

  let level: LabelLevel
  let factor: Double
  let light: Colors
  let dark: Colors

  init(_ level: LabelLevel, factor: Double, light: Colors, dark: Colors) {
    (self.level, self.factor, self.light, self.dark) = (level, factor, light, dark)
  }

  var testDescription: String { "\(level) at \(factor)" }

  func color(at place: WindowPlace, in appearance: LabelAppearance) -> ScreenRGB {
    let colors = appearance == .light ? light : dark
    return place == .canvas ? colors.canvas : colors.plain
  }

  /// How far a channel may be from the reading.
  func tolerance(at place: WindowPlace, in appearance: LabelAppearance) -> Double {
    // Half a level for the document's alpha byte and half for the screen's.
    let rounding = 1.0
    let maxAlpha = 255.0
    let grey = appearance == .light ? ScreenRGB.lightGrey : .darkGrey
    let brightest = place == .canvas ? ScreenRGB.white : grey
    let reading = color(at: place, in: appearance)
    guard reading != brightest else { return rounding }

    // SwiftUI drops the fraction of the level's alpha byte, and `factor` multiplies the loss.
    let alpha = appearance.color(of: level.labelColors).opacity * maxAlpha
    let droppedAlpha = alpha - alpha.rounded(.down)
    return rounding + droppedAlpha * factor * grey.blue / maxAlpha
  }

  private static let pastEveryFloat = 1e40

  static let all = [
    WindowReading(
      .secondary, factor: 1, light: Colors(ScreenRGB(redAndGreen: 36, blue: 40)),
      dark: Colors(ScreenRGB(redAndGreen: 141, blue: 147))),
    WindowReading(
      .secondary, factor: 2,
      light: Colors(.lightGrey, canvas: ScreenRGB(redAndGreen: 72, blue: 80)),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .secondary, factor: 4,
      light: Colors(.lightGrey, canvas: ScreenRGB(redAndGreen: 144, blue: 161)),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .secondary, factor: 10, light: Colors(.lightGrey, canvas: .white),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .secondary, factor: pastEveryFloat, light: Colors(.lightGrey, canvas: .white),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .tertiary, factor: 1, light: Colors(ScreenRGB(redAndGreen: 18, blue: 20)),
      dark: Colors(ScreenRGB(redAndGreen: 70, blue: 73))),
    WindowReading(
      .tertiary, factor: 2, light: Colors(ScreenRGB(redAndGreen: 36, blue: 40)),
      dark: Colors(ScreenRGB(redAndGreen: 140, blue: 146))),
    WindowReading(
      .tertiary, factor: 4, light: Colors(.lightGrey, canvas: ScreenRGB(redAndGreen: 72, blue: 80)),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .tertiary, factor: 10,
      light: Colors(.lightGrey, canvas: ScreenRGB(redAndGreen: 179, blue: 200)),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .tertiary, factor: pastEveryFloat, light: Colors(.lightGrey, canvas: .white),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .quaternary, factor: 1, light: Colors(ScreenRGB(redAndGreen: 11, blue: 12)),
      dark: Colors(ScreenRGB(redAndGreen: 37, blue: 38))),
    WindowReading(
      .quaternary, factor: 2, light: Colors(ScreenRGB(redAndGreen: 21, blue: 24)),
      dark: Colors(ScreenRGB(redAndGreen: 74, blue: 77))),
    WindowReading(
      .quaternary, factor: 4, light: Colors(ScreenRGB(redAndGreen: 42, blue: 47)),
      dark: Colors(ScreenRGB(redAndGreen: 147, blue: 154))),
    WindowReading(
      .quaternary, factor: 10,
      light: Colors(.lightGrey, canvas: ScreenRGB(redAndGreen: 106, blue: 118)),
      dark: Colors(.darkGrey, canvas: .white)),
    WindowReading(
      .quaternary, factor: pastEveryFloat, light: Colors(.lightGrey, canvas: .white),
      dark: Colors(.darkGrey, canvas: .white)),
  ]
}

/// Levels at opacities up to and above 1, as an iPhone window shows them.
@Suite struct RemoteLabelLevelWindowTests {
  @Test(arguments: WindowReading.all, WindowPlace.allCases)
  private func aLevelWithAnOpacityLooksAsInAnIPhoneWindow(
    reading: WindowReading, place: WindowPlace
  ) throws {
    let style = AuthoredStyle.level(reading.level, opacities: [reading.factor])

    let player = try LabelPlayer(place.document(style))

    for appearance in LabelAppearance.allCases {
      let drawn = ScreenRGB(argb: try player.argb(as: place.usage, in: appearance))
      let expected = reading.color(at: place, in: appearance)
      let tolerance = reading.tolerance(at: place, in: appearance)
      let errors = zip(drawn.channels, expected.channels).map { abs($0 - $1) }
      #expect(
        errors.allSatisfy { $0 <= tolerance },
        "\(appearance): \(drawn), expected \(expected) within \(tolerance)")
    }
  }
}
