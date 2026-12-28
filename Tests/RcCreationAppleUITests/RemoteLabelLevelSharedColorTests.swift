import RcCreationAppleUI
import RcWireOperations
import Testing

@testable import RcCreation

private let documentSide = 100.0
private let halfOpacity = 0.5
private let doubleOpacity = 2.0

/// Two ways to write one colour, by UIKit's numbers.
private enum EqualColors: CaseIterable {
  case primaryAndLabel, secondaryAndSecondaryLabel
  /// 0.6 at half is 0.3.
  case secondaryAndTertiaryLabel
  /// A `.primary` inside the faded level is that level.
  case nestedLevelAndSecondaryLabel
  case readLevelAndSecondary
  /// 1.2 of the red around is drawn as the red itself.
  case primaryAndDoubleSecondaryInRed

  /// The foreground both are drawn in.
  private var foregroundAround: RemoteColor? {
    switch self {
    case .primaryAndLabel, .secondaryAndSecondaryLabel, .secondaryAndTertiaryLabel: nil
    case .nestedLevelAndSecondaryLabel: .secondary.opacity(halfOpacity)
    case .readLevelAndSecondary: .secondary
    case .primaryAndDoubleSecondaryInRed: .red
    }
  }

  private func colors(read: RemoteColor) -> [RemoteColor] {
    switch self {
    case .primaryAndLabel: [.primary.opacity(halfOpacity), .label.opacity(halfOpacity)]
    case .secondaryAndSecondaryLabel:
      [.secondary.opacity(halfOpacity), .secondaryLabel.opacity(halfOpacity)]
    case .secondaryAndTertiaryLabel: [.secondary.opacity(halfOpacity), .tertiaryLabel]
    case .nestedLevelAndSecondaryLabel: [.primary, .secondaryLabel.opacity(halfOpacity)]
    case .readLevelAndSecondary: [read.opacity(halfOpacity), .secondary.opacity(halfOpacity)]
    case .primaryAndDoubleSecondaryInRed: [.primary, .secondary.opacity(doubleOpacity)]
    }
  }

  /// A document whose content gets the two colours, in this order or the other one.
  func document(
    isReversed: Bool, _ content: @escaping @Sendable (RemoteColor, RemoteColor) -> AnyRemoteView
  ) -> RemoteDocument {
    let painted = AnyRemoteView(
      RemoteEnvironmentReader { environment in
        let colors = self.colors(read: environment.foregroundStyle)
        return isReversed ? content(colors[1], colors[0]) : content(colors[0], colors[1])
      })
    return RemoteDocument(width: documentSide, height: documentSide) {
      if let foregroundAround {
        RemoteHStack { painted }.foregroundStyle(foregroundAround)
      } else {
        painted
      }
    }
  }
}

/// Two pairs of a light and a dark colour that differ in one of them.
private enum PairsApart: CaseIterable {
  case inTheLight, inTheDark

  private static let blueRGB: UInt32 = 0x336699
  private static let brownRGB: UInt32 = 0x664433
  private static let greenRGB: UInt32 = 0x449966

  private var pairs: [RemoteColor] {
    let pair = RemoteColor.adaptive(light: .hex(Self.blueRGB), dark: .hex(Self.brownRGB))
    return switch self {
    case .inTheLight: [pair, .adaptive(light: .hex(Self.greenRGB), dark: .hex(Self.brownRGB))]
    case .inTheDark: [pair, .adaptive(light: .hex(Self.blueRGB), dark: .hex(Self.greenRGB))]
    }
  }

  func colors(isReversed: Bool) -> [RemoteColor] { isReversed ? pairs.reversed() : pairs }
}

/// Equal colours are written once, however the author came to them.
@Suite struct RemoteLabelLevelSharedColorTests {
  @Test(arguments: EqualColors.allCases, [false, true])
  private func twoTextsInEqualColorsShareOneColorTheme(colors: EqualColors, isReversed: Bool)
    throws
  {
    let document = colors.document(isReversed: isReversed) { first, second in
      AnyRemoteView(
        RemoteVStack {
          RemoteText("First").foregroundStyle(first)
          RemoteText("Second").foregroundStyle(second)
        })
    }

    #expect(try count(of: .colorTheme, in: document) == 1)
  }

  @Test(arguments: EqualColors.allCases, [false, true])
  private func alternatingFillsInEqualColorsShareOnePaint(colors: EqualColors, isReversed: Bool)
    throws
  {
    let document = colors.document(isReversed: isReversed) { first, second in
      AnyRemoteView(
        RemoteCanvas { context, size in
          for color in [first, second, first, second] {
            context.fill(.rect(size.bounds), with: color)
          }
        })
    }

    #expect(try count(of: .colorTheme, in: document) == 1)
    #expect(try count(of: .paintData, in: document) == 1)
  }

  @Test(arguments: PairsApart.allCases, [false, true])
  private func pairsThatDifferInOneAppearanceAreTwoColorThemes(
    pairs: PairsApart, isReversed: Bool
  ) throws {
    let colors = pairs.colors(isReversed: isReversed)
    let texts = RemoteDocument(width: documentSide, height: documentSide) {
      RemoteVStack {
        RemoteText("First").foregroundStyle(colors[0])
        RemoteText("Second").foregroundStyle(colors[1])
      }
    }
    let canvas = RemoteDocument(width: documentSide, height: documentSide) {
      RemoteCanvas { context, size in
        for color in colors { context.fill(.rect(size.bounds), with: color) }
      }
    }

    #expect(try count(of: .colorTheme, in: texts) == colors.count)
    #expect(try count(of: .colorTheme, in: canvas) == colors.count)
  }

  /// 1.2 of black or white is the label's black or white.
  @Test(arguments: GaugeStyle.allCases)
  func aGaugeTintedAboveFullOpacitySharesTheColorThemeOfItsLabel(style: GaugeStyle) throws {
    let document = RemoteDocument(width: documentSide, height: documentSide) {
      RemoteGauge(value: 0.5, currentValueLabel: "50")
        .gaugeStyle(style.remote)
        .tint(.secondary.opacity(doubleOpacity))
    }

    let blackAndWhite = [RemoteColorValue.black.argb, RemoteColorValue.white.argb]
    let themes = try WireDocument.load(from: document.encode()).operations.compactMap {
      if case .colorTheme(let theme) = $0 {
        [theme.lightModeFallback, theme.darkModeFallback]
      } else {
        nil
      }
    }
    #expect(themes.count { $0 == blackAndWhite } == 1, "\(themes)")
  }

  private func count(of opCode: OpCode, in document: RemoteDocument) throws -> Int {
    try WireDocument.load(from: document.encode()).operations.count { $0.opCode == opCode }
  }
}
