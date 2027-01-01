import RcCreation
import RcCreationAppleUI
import Testing

/// The numbers of the library's own themes: those of iOS 27 and iOS 18 against measured pixels, and
/// vibrant's as WidgetKit draws an accessory widget.
@Suite struct RemoteThemeSystemValueTests {
  private static let white = ExpectedColor.white().light.argb

  /// A pixel of a SwiftUI application, `0xRRGGBB`, measured in light and in dark over a plain screen.
  struct MeasuredPixel: CustomTestStringConvertible {
    let field: ThemeField
    let light: UInt32
    let dark: UInt32
    /// The player keeps an opacity in a byte, the system in a float: a channel may differ by one.
    var byteStep = 0
    /// What lies under the colour: the screen, unless it is a list's row.
    var background: (light: UInt32, dark: UInt32) = (0xFFFFFF, 0x000000)

    var testDescription: String { field.rawValue }

    /// In iOS 27.2.
    static let iOS27: [MeasuredPixel] = [
      MeasuredPixel(field: .accent, light: 0x0088FF, dark: 0x0091FF),
      MeasuredPixel(field: .destructive, light: 0xFF383C, dark: 0xFF4245),
      MeasuredPixel(field: .toggleOff, light: 0xC5C5C7, dark: 0x464649),
      MeasuredPixel(field: .stepperFill, light: 0xEEEEEF, dark: 0x121213),
      MeasuredPixel(
        field: .separator, light: 0xE8E8E8, dark: 0x38383B, byteStep: 1,
        background: (0xFFFFFF, 0x1C1C1E)),
    ]

    /// An application with the look from before iOS 26, in iOS 26.4. The system's accent and red are
    /// those of iOS 26 there.
    static let iOS18: [MeasuredPixel] = [
      MeasuredPixel(field: .toggleOff, light: 0xE9E9EB, dark: 0x262629, byteStep: 1),
      MeasuredPixel(field: .stepperFill, light: 0xEEEEEF, dark: 0x1C1C1F, byteStep: 1),
    ]
  }

  @Test(arguments: MeasuredPixel.iOS27)
  func aColorOfIOS27IsTheMeasuredPixel(pixel: MeasuredPixel) throws {
    try expect(pixel, in: .iOS27)
  }

  @Test(arguments: MeasuredPixel.iOS18)
  func aColorOfIOS18IsTheMeasuredPixel(pixel: MeasuredPixel) throws {
    try expect(pixel, in: .iOS18)
  }

  private func expect(_ pixel: MeasuredPixel, in theme: RemoteAppleTheme) throws {
    let session = try ThemeSession {
      ThemeReader.client(pixel.field).view.appleTheme(theme)
    }

    let light = try #require(try session.colors(in: .light).first)
    let dark = try #require(try session.colors(in: .dark).first)

    #expect(
      ScreenColor(light, overRGB: pixel.background.light).distance(to: pixel.light)
        <= pixel.byteStep)
    #expect(
      ScreenColor(dark, overRGB: pixel.background.dark).distance(to: pixel.dark)
        <= pixel.byteStep)
  }

  /// The line lies on the stepper's fill, and the fill on the screen.
  @Test(arguments: [(ThemeAppearance.light, UInt32(0xB9B9BC)), (.dark, 0x535356)])
  func theStepperLineOfIOS27IsTheMeasuredPixel(
    appearance: ThemeAppearance, measured: UInt32
  ) throws {
    let session = try ThemeSession { ThemeReader.stepper.view.appleTheme(.iOS27) }

    let pixel = try session.stepperLinePixel(in: appearance)

    #expect(pixel.distance(to: measured) <= 1, "\(String(pixel.rgb, radix: 16))")
  }

  /// A selected segment of iOS 27.2: white in light; in dark C1C1CC at 46.7 % together with the
  /// control's fill, so what lies behind the control shows through.
  @Test(arguments: [
    (ThemeAppearance.light, UInt32(0xFFFFFF), UInt32(0xFFFFFF)),
    (.dark, 0x000000, 0x5A5A5F), (.dark, 0xFFFFFF, 0xE2E2E7),
  ])
  func theSelectedSegmentOfIOS27IsTheMeasuredPixel(
    appearance: ThemeAppearance, background: UInt32, measured: UInt32
  ) throws {
    let session = try ThemeSession { ThemeReader.segments.view.appleTheme(.iOS27) }

    let layers = try #require(
      try session.root(in: appearance).paintedLayers { $0.backgroundARGB != nil }
    ).filter(ThemePainting.isVisible)
    try #require(layers.count == 2, "the fill and the selected segment")
    let fill = ScreenColor(layers[0], overRGB: background)
    let selected = ScreenColor(layers[1], overRGB: fill.rgb)

    #expect(selected.distance(to: measured) <= 1, "\(String(selected.rgb, radix: 16))")
  }

  @Test func onlyTheMeasuredDifferencesOfIOS27ChangeTheDrawing() throws {
    var iOS27Environment = RemoteEnvironmentValues()
    iOS27Environment.appleTheme = .iOS27
    let withoutTheme = try everyControl().encode()

    let changing = try ThemeField.allCases.filter { field in
      let changed =
        switch field.place {
        case .color(_, let path):
          AnyRemoteView(everyReader.environment(path, iOS27Environment[keyPath: path]))
        case .length(_, let path):
          AnyRemoteView(everyReader.environment(path, iOS27Environment[keyPath: path]))
        }
      return try document(changed).encode() != withoutTheme
    }

    #expect(
      Set(changing) == [
        .accent, .separator, .separatorThickness, .toggleOff, .stepperFill, .stepperDivider,
        .selectedSegment, .destructive,
      ])
  }

  @Test func noColorOfVibrantIsIOS18s() {
    let vibrant = ThemeWalk.values(of: RemoteAppleTheme.vibrant)
    let iOS18 = ThemeWalk.values(of: RemoteAppleTheme.iOS18)

    let shared = zip(vibrant, iOS18).filter { $0.color != nil && $0.color == $1.color }

    // Two of the values are widths of lines.
    #expect(vibrant.compactMap(\.color).count == ThemeField.allCases.count - 2)
    #expect(vibrant.map(\.name) == iOS18.map(\.name))
    #expect(shared.map(\.0.name).isEmpty)
  }

  @Test func vibrantIsWhiteForTextsAndAccents() throws {
    let session = try ThemeSession {
      RemoteVStack {
        ThemeReader.text.view
        ThemeReader.borderlessButton.view
      }
      .appleTheme(.vibrant)
    }

    for appearance in ThemeAppearance.allCases {
      #expect(try session.textColors(in: appearance) == [Self.white, Self.white])
    }
  }

  /// The library's own views, enabled and disabled: a client's reader would draw any field.
  private var everyReader: AnyRemoteView {
    AnyRemoteView(
      RemoteVStack {
        RemoteForEach(ThemeReader.builtIn) { $0.view }
        RemoteForEach(ThemeReader.builtIn) { $0.view.disabled() }
      })
  }

  private func everyControl() -> RemoteDocument { document(everyReader) }

  private func document(_ view: some RemoteView) -> RemoteDocument {
    RemoteDocument(
      width: ThemeSession.documentWidth, height: ThemeSession.documentHeight
    ) { view }
  }
}

extension ThemeSession {
  /// The thickness of a stepper's line in a theme that keeps the system's.
  private static let hairline: Float = 0.5

  /// A stepper's line as the screen shows it: over the stepper's fill, over a plain screen.
  func stepperLinePixel(in appearance: ThemeAppearance) throws -> ScreenColor {
    let layers = try #require(
      try root(in: appearance).paintedLayers {
        $0.backgroundARGB != nil && $0.widthValue == Self.hairline
      }
    ).filter(ThemePainting.isVisible)
    try #require(layers.count == 2, "the fill and the line")
    return ScreenColor(layers[1], overRGB: ScreenColor(layers[0], over: appearance).rgb)
  }
}
