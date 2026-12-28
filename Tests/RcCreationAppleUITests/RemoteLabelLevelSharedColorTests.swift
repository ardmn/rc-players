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

extension GaugeStyle {
  /// A gauge with the one text its style draws.
  fileprivate func gaugeWithAText(_ text: RemoteString) -> RemoteGauge {
    let halfway: RemoteFloat = 0.5
    let gauge =
      switch self {
      case .linearCapacity: RemoteGauge(value: halfway, label: text)
      case .accessoryCircular, .accessoryCircularCapacity:
        RemoteGauge(value: halfway, currentValueLabel: text)
      }
    return gauge.gaugeStyle(remote)
  }
}

extension WireOperation {
  /// The id of the colour a text is drawn in.
  fileprivate var textColorID: Int32? {
    if case .textLayout(let text) = self, text.isDynamicColor != 0 { text.color } else { nil }
  }

  /// The id of a theme of opaque black and white.
  fileprivate var blackAndWhiteThemeID: Int32? {
    guard case .colorTheme(let theme) = self else { return nil }

    let isBlackAndWhite =
      theme.lightModeFallback == RemoteColorValue.black.argb
      && theme.darkModeFallback == RemoteColorValue.white.argb
    return isBlackAndWhite ? theme.id : nil
  }

  /// The ids of the colours a paint sets, each the word after its tag.
  fileprivate var paintColorIDs: [Int32] {
    guard case .paintData(let paint) = self else { return [] }

    return zip(paint.words, paint.words.dropFirst()).compactMap { tag, id in
      tag == PaintCommandTags.colorId ? id : nil
    }
  }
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
      style.gaugeWithAText("50").tint(.secondary.opacity(doubleOpacity))
    }

    let operations = try WireDocument.load(from: document.encode()).operations
    let textColorIDs = operations.compactMap { $0.textColorID }
    let blackAndWhiteIDs = operations.compactMap { $0.blackAndWhiteThemeID }

    // The track has a theme of its own, so the fill is the paint in black and white.
    let fillColorIDs = operations.flatMap(\.paintColorIDs).filter(blackAndWhiteIDs.contains)
    try #require(textColorIDs.count == 1)
    try #require(!fillColorIDs.isEmpty)
    #expect(Set(fillColorIDs) == Set(textColorIDs))
  }

  private func count(of opCode: OpCode, in document: RemoteDocument) throws -> Int {
    try WireDocument.load(from: document.encode()).operations.count { $0.opCode == opCode }
  }
}
