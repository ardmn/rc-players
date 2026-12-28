import Testing

@testable import RcCreation

/// How the author spreads the opacities of a level.
private enum OpacityRoute: CaseIterable {
  case oneView, twoViews
  /// A reader inside the level fades what it reads.
  case reader

  /// The documents of `opacities` on `level`: one, or one for each place to split them. Each has a
  /// name that says where they are split.
  func documents(_ level: LabelLevel, opacities: [Double]) -> [(name: String, RemoteDocument)] {
    let splits = opacities.indices.dropFirst().map { (opacities[..<$0], opacities[$0...]) }
    return switch self {
    case .oneView: [("\(opacities)", labelDocument(.level(level, opacities: opacities)))]
    case .twoViews:
      splits.map { outer, inner in
        let document = labelDocument(
          .level(.primary, opacities: Array(inner)),
          inside: [.level(level, opacities: Array(outer))])
        return ("\(outer) then \(inner)", document)
      }
    case .reader:
      splits.map { outer, inner in
        let document = labelDocument {
          RemoteEnvironmentReader { environment in
            RemoteText("Text")
              .foregroundStyle(inner.reduce(environment.foregroundStyle) { $0.opacity($1) })
          }
          .styled(.level(level, opacities: Array(outer)))
        }
        return ("\(outer) then \(inner)", document)
      }
    }
  }
}

private enum DecimalOpacities {
  /// Every pair of decimals up to three digits whose byte in some level is another in `Double`.
  /// Found by trying all of them.
  private static let pairsOfAnotherByteInDouble = [
    [0.16, 0.625], halfByteInPrimary, halfByteInQuaternary,  // lint-ok: found by the search
    [0.839, 0.891],  // lint-ok: found by the search
  ]
  /// 76.5 of 255 in `Double`, and a hair less in `Float`.
  static let halfByteInPrimary = [0.48, 0.625]
  /// 30.4999992 of 255 in `Double`, which is 30.5 once the byte is computed in `Float`. Multiplied
  /// in `Float` it stays below.
  static let halfByteInQuaternary = [0.792, 0.839]
  /// A few such triples for each level, light and dark.
  private static let triplesOfAnotherByteInDouble = [
    [0.004, 0.854, 0.574], [0.091, 0.843, 0.639], [0.137, 0.909, 0.803],  // lint-ok: searched
    [0.039, 0.843, 0.497], [0.171, 0.544, 0.808], [0.213, 0.819, 0.843],  // lint-ok: searched
    [0.281, 0.71, 0.819], [0.326, 0.79, 0.939], [0.395, 0.939, 0.652],  // lint-ok: searched
    [0.021, 0.923, 0.562], [0.273, 0.562, 0.923], [0.351, 0.281, 0.994],  // lint-ok: searched
    [0.159, 0.916, 0.589], [0.589, 0.636, 0.687], [0.703, 0.519, 0.571],  // lint-ok: searched
  ]
  /// Finite in this order, and past the largest `Float` in others.
  private static let productNearTheLargestFloat = [0.9, 0.9, 2, 2.1005084e38, 1e-30, 1e-30]

  private static let randomChains: [[Double]] = {
    var generator = SeededGenerator(state: 0)
    let chainCount = 100
    return (0..<chainCount).map { _ in
      let length = Int.random(in: 2...3, using: &generator)
      return (0..<length).map { _ in
        let steps = Bool.random(using: &generator) ? 100 : 1000
        return Double(Int.random(in: 1..<steps, using: &generator)) / Double(steps)
      }
    }
  }()

  static let all =
    pairsOfAnotherByteInDouble + triplesOfAnotherByteInDouble + [productNearTheLargestFloat]
    + [
      OpacityChain.halvesThenHugeThenTiny.opacities, OpacityChain.halvesThenTinyThenHuge.opacities,
    ]
    + randomChains
}

/// A level's alpha is the byte of its opacities multiplied in `Float`, one after the other.
@Suite struct RemoteLabelLevelOpacitySweepTests {
  @Test(arguments: LabelLevel.allCases, OpacityRoute.allCases)
  private func theAlphaOfDecimalOpacitiesIsExact(level: LabelLevel, route: OpacityRoute) throws {
    for opacities in DecimalOpacities.all {
      let expected = LabelLevelRules.drawnColors(of: [.level(level, opacities: opacities)])

      for (name, document) in route.documents(level, opacities: opacities) {
        let player = try LabelPlayer(document)

        try expectDrawn(player, expected, name)
      }
    }
  }

  @Test func theRulesGiveTheBytesOfFloat() {
    let byteInPrimary: UInt32 = 76
    let byteInQuaternary: UInt32 = 30

    let primary = LabelLevelRules.drawnColors(
      of: [.level(.primary, opacities: DecimalOpacities.halfByteInPrimary)])
    let quaternary = LabelLevelRules.drawnColors(
      of: [.level(.quaternary, opacities: DecimalOpacities.halfByteInQuaternary)])

    #expect(primary.light.alphaByte == byteInPrimary)
    #expect(quaternary.light.alphaByte == byteInQuaternary)
  }
}
