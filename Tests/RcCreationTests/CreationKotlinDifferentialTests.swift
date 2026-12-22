import Foundation
import Testing

@testable import RcCreation
@_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// A document written by `RcCreation` and the texts it must show after each batch of host writes.
/// The expected texts come from the spec tables of the condition and select suites, never from a
/// player's output. The Kotlin player replays the same cases in `RcCreationDifferentialTest`.
struct KotlinDifferentialCase {
  struct Stage {
    let writes: [ReaderHostWrite]
    let expectedTexts: [String]
  }

  let name: String
  let view: any RemoteView
  let stages: [Stage]
}

/// The cases both players replay: a host Bool through every reader, Int and Float comparisons, and
/// `RemoteBool.select` after load.
enum KotlinDifferentialCases {
  private static let host = ConditionHost()

  /// Host Ints written into a Bool's name outside the 0/1 contract; any non-zero value reads true
  /// (AndroidX `RemoteBoolean.kt:214-224`).
  private static let positiveOutOfContractBool = 2
  private static let negativeOutOfContractBool = -1

  static var all: [KotlinDifferentialCase] {
    hostBoolReaders + hostBoolOr + intNegativeSign + intComparisons + floatComparisons
      + selectAfterLoad + nestedSelect
  }

  // MARK: Host Bool through every reader

  private static var hostBoolReaders: [KotlinDifferentialCase] {
    let hostValues = [
      ConditionFixtures.oneHostInt, ConditionFixtures.zeroHostInt, positiveOutOfContractBool,
      ConditionFixtures.zeroHostInt, negativeOutOfContractBool,
    ]
    let initial = KotlinDifferentialCase.Stage(
      writes: [], expectedTexts: ConditionReaders.expectedTexts(false))
    let afterWrites = hostValues.map { hostValue in
      KotlinDifferentialCase.Stage(
        writes: [.integer(host.boolA.name, hostValue)],
        expectedTexts: ConditionReaders.expectedTexts(hostValue != ConditionFixtures.zeroHostInt))
    }
    return [
      KotlinDifferentialCase(
        name: "host Bool 1, 0, 2, 0, -1 through if, switch, visible and select",
        view: ConditionReadersView(condition: host.a), stages: [initial] + afterWrites)
    ]
  }

  // MARK: Or and the sign of an Int

  /// `a || b` over all four host Bool combinations; the expectation is the `||` rule of
  /// `RemoteConditionValueTests` (AndroidX `RemoteBoolean.kt`, OR of two Bool operands).
  private static var hostBoolOr: [KotlinDifferentialCase] {
    let (zero, one) = (ConditionFixtures.zeroHostInt, ConditionFixtures.oneHostInt)
    let combinations = [(zero, zero), (one, zero), (zero, one), (one, one)]
    let stages = combinations.map { (first, second) in
      KotlinDifferentialCase.Stage(
        writes: [.integer(host.boolA.name, first), .integer(host.boolB.name, second)],
        expectedTexts: ConditionReaders.expectedTexts(first == one || second == one))
    }
    return [
      KotlinDifferentialCase(
        name: "host Bool a || b, all four combinations",
        view: ConditionReadersView(condition: host.a || host.b), stages: stages)
    ]
  }

  /// `x < 0` over `ConditionFixtures.signHostInts`: the sign test AndroidX lowers to an
  /// unsigned shift (`IntRpnLowering.kt:563-688`); the expectation is plain integer order.
  private static var intNegativeSign: [KotlinDifferentialCase] {
    let stages = ConditionFixtures.signHostInts.map { hostInt in
      KotlinDifferentialCase.Stage(
        writes: [.integer(host.intX.name, hostInt)],
        expectedTexts: ConditionReaders.expectedTexts(hostInt < ConditionFixtures.zeroHostInt))
    }
    return [
      KotlinDifferentialCase(
        name: "Int x < 0 at the Int32 edges, next to zero and at zero",
        view: ConditionReadersView(condition: host.x < RemoteInt(ConditionFixtures.zeroHostInt)),
        stages: stages)
    ]
  }

  // MARK: Comparisons

  private static var intComparisons: [KotlinDifferentialCase] {
    ConditionFixtures.intRules.map { rule in
      let initial = KotlinDifferentialCase.Stage(
        writes: [], expectedTexts: ConditionReaders.expectedTexts(rule.holds(0, 0)))
      let afterWrites = ConditionFixtures.hostIntPairs.map { operands in
        KotlinDifferentialCase.Stage(
          writes: [
            .integer(host.intX.name, operands.first), .integer(host.intY.name, operands.second),
          ],
          expectedTexts: ConditionReaders.expectedTexts(rule.holds(operands.first, operands.second))
        )
      }
      return KotlinDifferentialCase(
        name: "Int x \(rule.name) y, over every host Int pair",
        view: ConditionReadersView(condition: rule.build(host.x, host.y)),
        stages: [initial] + afterWrites)
    }
  }

  static var floatComparisons: [KotlinDifferentialCase] {
    ConditionFixtures.floatRules.map { rule in
      let initial = KotlinDifferentialCase.Stage(
        writes: [], expectedTexts: ConditionReaders.expectedTexts(rule.holds(0, 0)))
      let afterWrites = ConditionFixtures.hostFloatWalkPairs.map { operands in
        KotlinDifferentialCase.Stage(
          writes: host.floatWrites(operands.first) + host.floatWrites(operands.second, toG: true),
          expectedTexts: ConditionReaders.expectedTexts(rule.holds(operands.first, operands.second))
        )
      }
      return KotlinDifferentialCase(
        name: "Float f \(rule.name) g, over every host float pair in write-walk order",
        view: ConditionReadersView(condition: rule.build(host.f, host.g)),
        stages: [initial] + afterWrites)
    }
  }

  // MARK: select after load

  private static func stage(_ writes: [ReaderHostWrite], _ text: String)
    -> KotlinDifferentialCase.Stage
  {
    KotlinDifferentialCase.Stage(writes: writes, expectedTexts: [text])
  }

  private static var selectAfterLoad: [KotlinDifferentialCase] {
    ConditionKind.allCases.flatMap { kind in
      let view = ConditionFixtures.hostTextSelectView(kind.condition(host))
      let holding = kind.writes(holding: true, host)
      let notHolding = kind.writes(holding: false, host)
      let writeTrueText = ReaderHostWrite.string(
        ConditionFixtures.hostTrueName, ConditionFixtures.hostTrueWritten)
      let writeFalseText = ReaderHostWrite.string(
        ConditionFixtures.hostFalseName, ConditionFixtures.hostFalseWritten)
      return [
        KotlinDifferentialCase(
          name: "select flips with the condition, \(kind.testDescription)", view: view,
          stages: [
            stage([], ConditionFixtures.hostFalseDefault),
            stage(holding, ConditionFixtures.hostTrueDefault),
            stage(notHolding, ConditionFixtures.hostFalseDefault),
          ]),
        KotlinDifferentialCase(
          name: "select flip, write chosen, write unchosen, flip back, "
            + kind.testDescription,
          view: view,
          stages: [
            stage([], ConditionFixtures.hostFalseDefault),
            stage(holding, ConditionFixtures.hostTrueDefault),
            stage([writeTrueText], ConditionFixtures.hostTrueWritten),
            stage([writeFalseText], ConditionFixtures.hostTrueWritten),
            stage(notHolding, ConditionFixtures.hostFalseWritten),
          ]),
        KotlinDifferentialCase(
          name: "select write chosen, write unchosen, flip, "
            + kind.testDescription,
          view: view,
          stages: [
            stage([writeFalseText], ConditionFixtures.hostFalseWritten),
            stage([writeTrueText], ConditionFixtures.hostFalseWritten),
            stage(holding, ConditionFixtures.hostTrueWritten),
          ]),
      ]
    }
  }

  private static let textWhenBothTrue = "outerTrueInnerTrue"
  private static let textWhenOuterTrueInnerFalse = "outerTrueInnerFalse"
  private static let textWhenOuterFalseInnerTrue = "outerFalseInnerTrue"
  private static let textWhenBothFalse = "outerFalseInnerFalse"

  private static var nestedSelect: [KotlinDifferentialCase] {
    let outer = host.a
    let inner = host.b
    let view = RemoteText(
      outer.select(
        ifTrue: inner.select(
          ifTrue: RemoteString(textWhenBothTrue),
          ifFalse: RemoteString(textWhenOuterTrueInnerFalse)),
        ifFalse: inner.select(
          ifTrue: RemoteString(textWhenOuterFalseInnerTrue),
          ifFalse: RemoteString(textWhenBothFalse))))
    func bools(_ outerValue: Int, _ innerValue: Int) -> [ReaderHostWrite] {
      [.integer(host.boolA.name, outerValue), .integer(host.boolB.name, innerValue)]
    }
    let (zero, one) = (ConditionFixtures.zeroHostInt, ConditionFixtures.oneHostInt)
    return [
      KotlinDifferentialCase(
        name: "select of selects follows both conditions", view: view,
        stages: [
          stage([], textWhenBothFalse), stage(bools(one, zero), textWhenOuterTrueInnerFalse),
          stage(bools(one, one), textWhenBothTrue),
          stage(bools(zero, one), textWhenOuterFalseInnerTrue),
          stage(
            bools(positiveOutOfContractBool, negativeOutOfContractBool), textWhenBothTrue),
        ])
    ]
  }
}

/// Plays `RcCreation` documents on the native Swift player against the spec texts, and keeps the
/// fixture that the Kotlin player replays in `RcCreationDifferentialTest`.
@Suite struct CreationKotlinDifferentialTests {
  private static let updateVariable = "RC_CREATION_KOTLIN_DIFFERENTIAL_UPDATE"
  private static let fixtureFormatVersion = 1

  @Test func everyCaseShowsTheSpecTextsOnTheNativePlayer() throws {
    for differentialCase in KotlinDifferentialCases.all {
      let hosted = try ConditionReaders.hosted(differentialCase.view)

      for (number, stage) in differentialCase.stages.enumerated() {
        hosted.apply(stage.writes)

        #expect(
          try hosted.player.readerTexts() == stage.expectedTexts,
          "\(differentialCase.name), stage \(number)")
      }
    }
  }

  @Test func theFloatWalkVisitsEveryHostFloatOnce() {
    let walkBits = ConditionFixtures.hostFloatWalk.map(\.bitPattern)

    #expect(walkBits.count == Set(walkBits).count)
    #expect(Set(walkBits) == Set(ConditionFixtures.hostFloats.map(\.bitPattern)))
  }

  @Test func everyHostFloatPairReachesThePlayerAsWrittenBits() throws {
    let host = ConditionHost()
    let names = [host.floatF.name, host.divisorF.name, host.floatG.name, host.divisorG.name]

    for floatCase in KotlinDifferentialCases.floatComparisons {
      let hosted = try ConditionReaders.hosted(floatCase.view)
      var bitsOnPlayerPerPair: Set<[UInt32?]> = []

      for stage in floatCase.stages.dropFirst() {
        hosted.apply(stage.writes)
        let writtenBits: [UInt32?] = names.map { name in
          stage.writes.compactMap { write in
            if case .float(name, let hostValue) = write { hostValue.bitPattern } else { nil }
          }.last
        }
        let playerBits = names.map { hosted.player.namedFloatCheckpoint($0)?.float?.bitPattern }

        #expect(playerBits == writtenBits, "\(floatCase.name)")
        bitsOnPlayerPerPair.insert(playerBits)
      }

      #expect(bitsOnPlayerPerPair.count == ConditionFixtures.hostFloatPairs.count)
    }
  }

  @Test func theCommittedFixtureIsWhatTheCasesSerialiseTo() throws {
    let generated = try Self.serialisedFixture()
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent(
        "../RcNativePlayerCoreTests/Fixtures/creation-kotlin-differential.json"
      ).standardized
    if ProcessInfo.processInfo.environment[Self.updateVariable] == "1" {
      try Data(generated.utf8).write(to: fixture)
    }

    let committed = try Data(contentsOf: fixture)

    let committedText = String(decoding: committed, as: UTF8.self)
    let staleNote =
      "\(fixture.lastPathComponent) is stale; rerun with \(Self.updateVariable)=1. "
      + (Self.firstDifference(committedText, generated) ?? "")
    #expect(committed == Data(generated.utf8), Comment(rawValue: staleNote))
  }

  // MARK: Fixture

  private struct FixtureWrite: Encodable {
    let kind: String
    let name: String
    let hostValueText: String

    init(_ write: ReaderHostWrite) {
      name = write.name
      switch write {
      case .integer(_, let hostValue): (kind, hostValueText) = ("integer", "\(hostValue)")
      case .float(_, let hostValue): (kind, hostValueText) = ("float", "\(hostValue)")
      case .string(_, let hostValue): (kind, hostValueText) = ("string", hostValue)
      }
    }
  }

  private struct FixtureStage: Encodable {
    let writes: [FixtureWrite]
    let expectedTexts: [String]
  }

  private struct FixtureCase: Encodable {
    let name: String
    let documentBase64: String
    let stages: [FixtureStage]
  }

  /// One case per line, so a stale fixture names the case that changed.
  private static func serialisedFixture() throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let caseLines = try KotlinDifferentialCases.all.map { differentialCase in
      let document = try ConditionReaders.document(differentialCase.view).encodedData()
      let line = FixtureCase(
        name: differentialCase.name, documentBase64: document.base64EncodedString(),
        stages: differentialCase.stages.map {
          FixtureStage(writes: $0.writes.map(FixtureWrite.init), expectedTexts: $0.expectedTexts)
        })
      return try String(decoding: encoder.encode(line), as: UTF8.self)
    }
    return "{\"formatVersion\":\(fixtureFormatVersion),\"cases\":[\n"
      + caseLines.joined(separator: ",\n") + "\n]}\n"
  }

  private static func firstDifference(_ committed: String, _ generated: String) -> String? {
    let committedLines = committed.split(separator: "\n", omittingEmptySubsequences: false)
    let generatedLines = generated.split(separator: "\n", omittingEmptySubsequences: false)
    let differing = (0..<max(committedLines.count, generatedLines.count)).first {
      committedLines.indices.contains($0) != generatedLines.indices.contains($0)
        || committedLines[$0] != generatedLines[$0]
    }
    return differing.map { "First different line: \($0 + 1)." }
  }
}
