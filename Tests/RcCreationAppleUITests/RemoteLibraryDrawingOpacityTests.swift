import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

private let documentSide = 200.0
private let subjectSide: RemoteFloat = 20
private let doubleOpacity = 2.0

/// `3C3C43` or `EBEBF5`, what an iPhone window shows for `.secondary` above full opacity.
private let fullGrey = RemoteColor.adaptive(light: .hex(lightGreyRGB), dark: .hex(darkGreyRGB))
private let lightGreyRGB: UInt32 = 0x3C3C43
private let darkGreyRGB: UInt32 = 0xEBEBF5

private enum Appearance: CaseIterable {
  case light, dark

  var theme: Int { self == .light ? NativeSwiftTheme.light : NativeSwiftTheme.dark }

  /// ``fullGrey`` as ARGB.
  var fullGreyARGB: UInt32 { self == .light ? 0xFF3C_3C43 : 0xFFEB_EBF5 }

  /// `.secondary.opacity(2)` in the window's `Canvas`: 72, 72 and 80 of 255, or white.
  var doubleSecondaryInACanvasARGB: UInt32 { self == .light ? 0xFF48_4850 : 0xFFFF_FFFF }
}

/// What the library draws itself in a colour the author hands it. A spinner takes no tint.
private enum LibraryDrawing: CaseIterable {
  case filledIcon, strokedIcon
  case filledIconInheriting, strokedIconInheriting
  case linearProgress, circularProgress
  case circularGauge, circularCapacityGauge, linearCapacityGauge
  case plainBackground, roundedBackground, unevenlyRoundedBackground

  /// The drawings with no track beside the colour.
  static let oneColorDrawings = [
    filledIcon, strokedIcon, filledIconInheriting, strokedIconInheriting,
    plainBackground, roundedBackground, unevenlyRoundedBackground,
  ]

  private static let filledSymbol = RemoteSymbol.playFill
  private static let strokedSymbol = RemoteSymbol.chevronRight
  private static let halfway: RemoteFloat = 0.5

  func document(in color: RemoteColor) -> RemoteDocument {
    RemoteDocument(width: documentSide, height: documentSide) {
      switch self {
      case .filledIcon: RemoteIcon(Self.filledSymbol).foregroundStyle(color)
      case .strokedIcon: RemoteIcon(Self.strokedSymbol).foregroundStyle(color)
      case .filledIconInheriting:
        RemoteHStack { RemoteIcon(Self.filledSymbol) }.foregroundStyle(color)
      case .strokedIconInheriting:
        RemoteHStack { RemoteIcon(Self.strokedSymbol) }.foregroundStyle(color)
      case .linearProgress: progress(.linear).tint(color)
      case .circularProgress: progress(.circular).tint(color)
      case .circularGauge: gauge(.accessoryCircular).tint(color)
      case .circularCapacityGauge: gauge(.accessoryCircularCapacity).tint(color)
      case .linearCapacityGauge: gauge(.linearCapacity).tint(color)
      case .plainBackground: box().background(color)
      case .roundedBackground:
        box().background(color, in: .roundedRectangle(cornerRadius: 4))
      case .unevenlyRoundedBackground:
        box().background(
          color,
          in: .roundedCorners(topLeading: 8, topTrailing: 4, bottomLeading: 2, bottomTrailing: 0))
      }
    }
  }

  private func progress(_ style: RemoteProgressViewStyle) -> RemoteProgressView {
    RemoteProgressView(value: Self.halfway).progressViewStyle(style)
  }

  private func gauge(_ style: RemoteGaugeStyle) -> RemoteGauge {
    RemoteGauge(value: Self.halfway).gaugeStyle(style)
  }

  private func box() -> some RemoteView {
    RemoteVStack {}.frame(width: subjectSide, height: subjectSide)
  }
}

/// Which of an author's canvas and an icon comes first in the document.
private enum CanvasAndIcon: CaseIterable {
  case canvasFirst, iconFirst

  func document(in color: RemoteColor) -> RemoteDocument {
    let canvas = RemoteCanvas { context, size in
      context.fill(.rect(size.bounds), with: color)
    }
    .frame(width: subjectSide, height: subjectSide)
    let icon = RemoteIcon(.playFill).foregroundStyle(color)

    return RemoteDocument(width: documentSide, height: documentSide) {
      switch self {
      case .canvasFirst:
        RemoteVStack {
          canvas
          icon
        }
      case .iconFirst:
        RemoteVStack {
          icon
          canvas
        }
      }
    }
  }

  func inDocumentOrder(canvas: UInt32, icon: UInt32) -> [UInt32] {
    self == .canvasFirst ? [canvas, icon] : [icon, canvas]
  }
}

/// Above full opacity only an author's `RemoteCanvas` brightens; the library's drawings stay grey.
@Suite struct RemoteLibraryDrawingOpacityTests {
  private static let fourfoldOpacity = 4.0
  private static let tenfoldOpacity = 10.0
  /// Its square is past the largest `Float`.
  private static let hugeOpacity = 1e30
  private static let tinyOpacity = 1 / hugeOpacity

  /// The last two pass the largest `Float`, in which SwiftUI multiplies opacities.
  private static let opacitiesAboveFull = [
    [doubleOpacity], [fourfoldOpacity], [tenfoldOpacity], [1e308],
    [hugeOpacity, hugeOpacity, tinyOpacity, tinyOpacity],
  ]
  /// `1e-300` is 0 in `Float`, whatever comes before it.
  private static let opacitiesEndingInZero = [1e308, 2, 1e-300, 1e-9]

  /// A track beside the grey is compared too: it is the one drawn beside a grey the author set.
  @Test(arguments: LibraryDrawing.allCases, opacitiesAboveFull)
  private func aLibraryDrawingAboveFullOpacityIsTheFullGrey(
    drawing: LibraryDrawing, opacities: [Double]
  ) throws {
    let level = drawing.document(in: secondary(at: opacities))
    let grey = drawing.document(in: fullGrey)

    for appearance in Appearance.allCases {
      let drawn = try colors(of: level, in: appearance)
      let expected = try colors(of: grey, in: appearance)

      #expect(drawn.contains(appearance.fullGreyARGB), "\(appearance): \(hex(drawn))")
      #expect(drawn == expected, "\(appearance): \(hex(drawn)), expected \(hex(expected))")
    }
  }

  @Test(arguments: LibraryDrawing.oneColorDrawings)
  private func aLibraryDrawingWhoseOpacitiesEndInZeroIsInvisible(drawing: LibraryDrawing) throws {
    let document = drawing.document(in: secondary(at: Self.opacitiesEndingInZero))

    for appearance in Appearance.allCases {
      let drawn = try colors(of: document, in: appearance)

      let alphaShift: UInt32 = 24
      #expect(drawn.allSatisfy { $0 >> alphaShift == 0 }, "\(appearance): \(hex(drawn))")
    }
  }

  @Test(arguments: CanvasAndIcon.allCases)
  private func anIconStaysGreyBesideACanvasThatBrightensTheSameLevel(
    order: CanvasAndIcon
  ) throws {
    let document = order.document(in: .secondary.opacity(doubleOpacity))

    for appearance in Appearance.allCases {
      let drawn = try colors(of: document, in: appearance)

      let expected = order.inDocumentOrder(
        canvas: appearance.doubleSecondaryInACanvasARGB, icon: appearance.fullGreyARGB)
      #expect(drawn == expected, "\(appearance): \(hex(drawn)), expected \(hex(expected))")
    }
  }

  private func secondary(at opacities: [Double]) -> RemoteColor {
    opacities.reduce(.secondary) { $0.opacity($1) }
  }

  /// Every background and drawn shape, in the document's order.
  private func colors(of document: RemoteDocument, in appearance: Appearance) throws -> [UInt32] {
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    session.setRequestedTheme(appearance.theme)
    return try session.snapshot().root.shownNodes.flatMap { node in
      [node.backgroundARGB].compactMap { $0 } + node.commands.map(\.colorARGB)
    }
  }

  private func hex(_ colors: [UInt32]) -> [String] { colors.map { String($0, radix: 16) } }
}
