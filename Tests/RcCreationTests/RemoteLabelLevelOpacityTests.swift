import Testing

@testable import RcCreation

/// `secondaryLabel`'s hue, which every fainter label colour shares.
private let lightGrey: UInt32 = 0x3C3C43
private let darkGrey: UInt32 = 0xEBEBF5

/// What SwiftUI drew on the iPhone for a level inside `.secondary.opacity(0.5).opacity(2)`.
private struct LevelInsideRestoredSecondary: Sendable, CustomTestStringConvertible {
  let inner: LabelLevel
  let lightOpacity: Double
  let darkOpacity: Double

  var testDescription: String { "\(inner)" }

  var drawnColors: AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: lightGrey, opacity: lightOpacity, opacitySource: .measured),
      dark: DrawnColor(rgb: darkGrey, opacity: darkOpacity, opacitySource: .measured))
  }

  static let all = [
    LevelInsideRestoredSecondary(inner: .primary, lightOpacity: 0.6, darkOpacity: 0.6),
    LevelInsideRestoredSecondary(inner: .secondary, lightOpacity: 0.298, darkOpacity: 0.298),
    LevelInsideRestoredSecondary(inner: .tertiary, lightOpacity: 0.176, darkOpacity: 0.157),
    LevelInsideRestoredSecondary(inner: .quaternary, lightOpacity: 0.086, darkOpacity: 0.078),
  ]
}

/// What SwiftUI draws in an iPhone window for `.secondary.opacity(2)`.
private enum DoubleSecondary {
  /// 72, 72 and 80 of 255.
  private static let strongerLightGrey: UInt32 = 0x484850
  private static let white: UInt32 = 0xFFFFFF

  static func drawnColors(as usage: ColorUsage) -> AppearanceColors {
    usage.isDrawnInACanvas
      ? opaque(light: strongerLightGrey, dark: white) : opaque(light: lightGrey, dark: darkGrey)
  }

  private static func opaque(light: UInt32, dark: UInt32) -> AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: light, opacity: 1), dark: DrawnColor(rgb: dark, opacity: 1))
  }
}

/// The alpha of a secondary with a chain of opacities, of 255.
private struct ChainedSecondaryAlpha: Sendable, CustomTestStringConvertible {
  let chain: OpacityChain
  /// Read in an iPhone window, or for `justBelowHalfAByte` the product rounded.
  let withNothingSet: UInt32
  /// What main at 6757163a7 encodes.
  let insideRed: UInt32

  var testDescription: String { "\(chain)" }

  static let all = [
    ChainedSecondaryAlpha(chain: .hugeThenTiny, withNothingSet: 0, insideRed: 31),
    ChainedSecondaryAlpha(chain: .hugeTwiceThenTinyTwice, withNothingSet: 255, insideRed: 153),
    ChainedSecondaryAlpha(chain: .justBelowHalfAByte, withNothingSet: 128, insideRed: 128),
    ChainedSecondaryAlpha(chain: .halvesThenHugeThenTiny, withNothingSet: 255, insideRed: 38),
    ChainedSecondaryAlpha(chain: .halvesThenTinyThenHuge, withNothingSet: 0, insideRed: 38),
  ]
}

/// Opacities split between an outer view and an inner one: past the largest `Float` at the second
/// factor, and `1e-30` in all in `Double`.
private struct SplitChain: Sendable, CustomTestStringConvertible {
  let outer: [Double]
  let inner: [Double]

  var testDescription: String { "\(outer), then \(inner)" }

  /// Chains whose product is 1, one factor after the other.
  static let cancellingOut =
    [2, 4, hugeOpacity].flatMap { opacity in
      [
        SplitChain(outer: [opacity], inner: [1 / opacity]),
        SplitChain(outer: [1 / opacity], inner: [opacity]),
      ]
    } + [
      // The inner opacities alone are 0 in `Float`, and then infinite.
      SplitChain(outer: [hugeOpacity], inner: [tinyOpacity, tinyOpacity, hugeOpacity]),
      SplitChain(outer: [tinyOpacity], inner: [hugeOpacity, hugeOpacity, tinyOpacity]),
    ]

  private static let hugeOpacity = 1e30
  private static let tinyOpacity = 1 / hugeOpacity
  private static let opacities = [hugeOpacity, hugeOpacity, tinyOpacity, tinyOpacity, tinyOpacity]

  static let all = opacities.indices.dropFirst().map { split in
    SplitChain(outer: Array(opacities[..<split]), inner: Array(opacities[split...]))
  }
}

/// A subject in the foreground an environment reader gets, with opacities on it.
private enum FadedForegroundReader {
  static func document(
    inside around: [AuthoredStyle], opacities: [Double] = [AuthoredStyle.halfOpacity],
    _ subject: @escaping @Sendable (RemoteColor) -> AnyRemoteView
  ) -> RemoteDocument {
    let reader = AnyRemoteView(
      RemoteEnvironmentReader { environment in
        subject(opacities.reduce(environment.foregroundStyle) { $0.opacity($1) })
      })
    return labelDocument {
      around.reversed().reduce(reader) { content, outer in content.styled(outer) }
    }
  }
}

/// Levels with two opacities and with an opacity above 1.
@Suite struct RemoteLabelLevelOpacityTests {
  private static let textAndOneShape = [ColorUsage.text, .background]

  @Test(arguments: LabelLevel.allCases, textAndOneShape)
  func opacitiesThatCancelOutDrawTheWholeLevel(level: LabelLevel, usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(.restoredLevel(level), as: usage))

    try expectDrawn(player, as: usage, level.labelColors)
  }

  @Test(arguments: LevelInsideRestoredSecondary.all, textAndOneShape)
  private func aLevelInsideOpacitiesThatCancelOutCountsOnFromTheLevel(
    measured: LevelInsideRestoredSecondary, usage: ColorUsage
  ) throws {
    let player = try LabelPlayer(
      labelDocument(.level(measured.inner), as: usage, inside: [.restoredLevel(.secondary)]))

    try expectDrawn(player, as: usage, measured.drawnColors)
  }

  @Test(arguments: LabelLevel.allCases, textAndOneShape)
  func aLevelInsideALevelAtFullOpacityReplacesIt(level: LabelLevel, usage: ColorUsage) throws {
    let secondaryAtFullOpacity = AuthoredStyle.level(.secondary, opacities: [1])

    let player = try LabelPlayer(
      labelDocument(.level(level), as: usage, inside: [secondaryAtFullOpacity]))

    try expectDrawn(player, as: usage, level.labelColors)
  }

  @Test(arguments: ColorUsage.allCases)
  func onlyACanvasDrawsStrongerChannelsAboveFullOpacity(usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(.doubleLevel(.secondary), as: usage))

    try expectDrawn(player, as: usage, DoubleSecondary.drawnColors(as: usage))
  }

  @Test(arguments: ColorUsage.allCases)
  func aPrimaryInAForegroundAboveFullOpacityIsThatForeground(usage: ColorUsage) throws {
    let player = try LabelPlayer(
      labelDocument(.level(.primary), as: usage, inside: [.doubleLevel(.secondary)]))

    try expectDrawn(player, as: usage, DoubleSecondary.drawnColors(as: usage))
  }

  @Test(arguments: SplitChain.cancellingOut, textAndOneShape)
  private func opacitiesOnTwoLevelsThatCancelOutDrawTheWholeLevel(
    chain: SplitChain, usage: ColorUsage
  ) throws {
    let outer = AuthoredStyle.level(.secondary, opacities: chain.outer)
    let inner = AuthoredStyle.level(.primary, opacities: chain.inner)

    let player = try LabelPlayer(labelDocument(inner, as: usage, inside: [outer]))

    try expectDrawn(player, as: usage, LabelLevel.secondary.labelColors)
  }

  /// SwiftUI in an iPhone window draws the full grey wherever the chain is split.
  /// An opacity of 1 is no fading, on a level that was read as on an authored one.
  @Test(arguments: LabelLevel.allCases, LabelLevel.allCases)
  func aLevelInsideAReadLevelAtFullOpacityReplacesIt(level: LabelLevel, around: LabelLevel) throws {
    let document = FadedForegroundReader.document(inside: [.level(around)], opacities: [1]) {
      whole in
      AnyRemoteView(
        RemoteHStack { RemoteText("Text").foregroundStyle(level.color) }.foregroundStyle(whole))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, level.labelColors)
  }

  @Test(arguments: SplitChain.all, textAndOneShape)
  private func aChainSplitBetweenTwoLevelsGoesOnInFloat(chain: SplitChain, usage: ColorUsage)
    throws
  {
    let outer = AuthoredStyle.level(.secondary, opacities: chain.outer)
    let inner = AuthoredStyle.level(.primary, opacities: chain.inner)

    let player = try LabelPlayer(labelDocument(inner, as: usage, inside: [outer]))

    try expectDrawn(player, as: usage, DoubleSecondary.drawnColors(as: usage))
  }

  @Test(arguments: SplitChain.all)
  private func aChainSplitBetweenALevelThatWasReadAndItsOpacitiesGoesOnInFloat(
    chain: SplitChain
  ) throws {
    let outer = AuthoredStyle.level(.secondary, opacities: chain.outer)
    let document = FadedForegroundReader.document(inside: [outer], opacities: chain.inner) {
      AnyRemoteView(RemoteText("Text").foregroundStyle($0))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, DoubleSecondary.drawnColors(as: .text))
  }

  @Test(arguments: SplitChain.cancellingOut)
  private func opacitiesOnALevelThatWasReadThatCancelItsOwnDrawTheWholeLevel(
    chain: SplitChain
  ) throws {
    let outer = AuthoredStyle.level(.secondary, opacities: chain.outer)
    let document = FadedForegroundReader.document(inside: [outer], opacities: chain.inner) {
      AnyRemoteView(RemoteText("Text").foregroundStyle($0))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, LabelLevel.secondary.labelColors)
  }

  @Test func aLevelThatWasReadBrightensACanvasAboveFullOpacity() throws {
    let document = FadedForegroundReader.document(
      inside: [.level(.secondary)], opacities: [AuthoredStyle.doubleOpacity]
    ) { doubled in
      AnyRemoteView(
        RemoteCanvas { context, size in context.fill(.rect(size.bounds), with: doubled) })
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, as: .canvasFill, DoubleSecondary.drawnColors(as: .canvasFill))
  }

  /// Checks the rules the other tests take their expected colours from, not a document.
  @Test(arguments: ChainedSecondaryAlpha.all)
  private func theRulesMultiplyAChainInFloatWithNothingSetAndInDoubleInsideRed(
    alpha: ChainedSecondaryAlpha
  ) {
    let secondary = AuthoredStyle.level(.secondary, opacities: alpha.chain.opacities)

    let withNothingSet = LabelLevelRules.drawnColors(of: [secondary])
    let insideRed = LabelLevelRules.drawnColors(of: [.set(.red), secondary])

    for appearance in LabelAppearance.allCases {
      let byteWithNothingSet = appearance.color(of: withNothingSet).alphaByte
      let byteInsideRed = appearance.color(of: insideRed).alphaByte

      #expect(byteWithNothingSet == alpha.withNothingSet)
      #expect(byteInsideRed == alpha.insideRed)
    }
  }

  @Test(arguments: LabelLevel.allCases)
  func anOpacityOnTheForegroundReadInsideALevelFadesThatLevel(level: LabelLevel) throws {
    let document = FadedForegroundReader.document(inside: [.level(level)]) { faded in
      AnyRemoteView(RemoteText("Text").foregroundStyle(faded))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, level.labelColors.faded(by: AuthoredStyle.halfOpacity))
  }

  @Test(arguments: textAndOneShape)
  func anOpacityOnTheForegroundReadWithNothingSetFadesTheLabel(usage: ColorUsage) throws {
    let document = FadedForegroundReader.document(inside: []) { faded in
      usage == .text
        ? AnyRemoteView(RemoteText("Text").foregroundStyle(faded))
        : AnyRemoteView(colorlessBox().background(faded))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(
      player, as: usage, LabelRank.label.colors.faded(by: AuthoredStyle.halfOpacity))
  }

  /// The faded foreground is a colour of its own, so the level inside goes down from it.
  @Test(arguments: LabelLevel.allCases, LabelLevel.allCases)
  func aLevelInsideAFadedForegroundThatWasReadGoesDownFromIt(
    level: LabelLevel, around: LabelLevel
  ) throws {
    let document = FadedForegroundReader.document(inside: [.level(around)]) { faded in
      AnyRemoteView(
        RemoteHStack { RemoteText("Text").foregroundStyle(level.color) }.foregroundStyle(faded))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(
      player, LabelLevelRules.drawnColors(of: [.halfLevel(around), .level(level)]))
  }
}
