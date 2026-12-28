import RcCreation
import RcCreationAppleUI
import Testing

/// The numbers of the library's own themes: iOS 27's against measured pixels, vibrant's as
/// WidgetKit draws an accessory widget, and iOS 18's as the look without a theme.
@Suite struct RemoteThemeSystemValueTests {
  private static let white = ExpectedColor.white().light.argb
  private static let black = ExpectedColor.black.light.argb

  /// A pixel of iOS 27.2, `0xRRGGBB`, measured in light and in dark over a plain screen.
  struct MeasuredPixel: CustomTestStringConvertible {
    let field: ThemeField
    let light: UInt32
    let dark: UInt32
    /// The player keeps an opacity in a byte, the system in a float: a channel may differ by one.
    var byteStep = 0
    /// What lies under the colour: the screen, unless it is a list's row.
    var background: (light: UInt32, dark: UInt32) = (0xFFFFFF, 0x000000)

    var testDescription: String { field.rawValue }

    static let iOS27: [MeasuredPixel] = [
      MeasuredPixel(field: .accent, light: 0x0088FF, dark: 0x0091FF),
      MeasuredPixel(field: .destructive, light: 0xFF383C, dark: 0xFF4245),
      MeasuredPixel(field: .toggleOff, light: 0xC5C5C7, dark: 0x464649, byteStep: 1),
      MeasuredPixel(field: .stepperFill, light: 0xEEEEEF, dark: 0x121213),
      MeasuredPixel(field: .stepperDivider, light: 0xB9B9BC, dark: 0x535356),
      MeasuredPixel(
        field: .separator, light: 0xE8E8E8, dark: 0x38383B, byteStep: 1,
        background: (0xFFFFFF, 0x1C1C1E)),
    ]
  }

  @Test(arguments: MeasuredPixel.iOS27)
  func aColorOfIOS27IsTheMeasuredPixel(pixel: MeasuredPixel) throws {
    let session = try ThemeSession {
      ThemeReader.client(pixel.field).view.appleTheme(.iOS27)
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
        .destructive,
      ])
  }

  @Test func theThemeOfIOS18ChangesNothing() throws {
    #expect(
      try document(everyReader.appleTheme(.iOS18)).encode() == everyControl().encode())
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

  @Test func anAccessoryWidgetDrawsInWhiteOnClear() throws {
    let widget = RemoteWidget(family: .accessoryRectangular) {
      ThemeReader.text.view
      ThemeReader.borderlessButton.view
    }

    for appearance in ThemeAppearance.allCases {
      #expect(try ThemeSession(widget.document).colors(in: appearance) == [Self.white])
    }
  }

  @Test func aHomeScreenWidgetIsDrawnOnItsBackground() throws {
    let session = try ThemeSession(
      RemoteWidget(family: .systemSmall) { ThemeReader.text.view }.document)

    #expect(try session.colors(in: .light) == [Self.white, Self.black])
    #expect(try session.colors(in: .dark) == [Self.black, Self.white])
  }

  /// Every reader, enabled and disabled.
  private var everyReader: AnyRemoteView {
    AnyRemoteView(
      RemoteVStack {
        RemoteForEach(ThemeReader.all) { $0.view }
        RemoteForEach(ThemeReader.all) { $0.view.disabled() }
      })
  }

  private func everyControl() -> RemoteDocument { document(everyReader) }

  private func document(_ view: some RemoteView) -> RemoteDocument {
    RemoteDocument(
      width: ThemeSession.documentWidth, height: ThemeSession.documentHeight
    ) { view }
  }
}
