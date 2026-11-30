import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// Replays the documents and steps Kotlin's `RcValueResolutionDifferentialTest` recorded in
/// `Fixtures/value-resolution-differential.json`; every observed view must match at every step.
@Suite struct NativeSwiftValueResolutionDifferentialTests {
  /// The fixture, as the Kotlin test writes it; `format` must be the one this suite reads.
  private struct Fixture: Decodable {
    let format: Int
    let epochMillis: Int64
    let frameTimes: [Double]
    let observedIDs: [Int]
    /// Kotlin's `RcSystemVariables.ALL`.
    let systemIDs: [Int]
    let textIDs: [Int]
    let colorIDs: [Int]
    let clickComponent: Int
    let namedFloat: String
    let namedInteger: String
    /// How many documents the Kotlin generator wrote.
    let documents: Int
    let cases: [Case]

    private enum CodingKeys: String, CodingKey {
      case format, epochMillis, frameTimes, clickComponent, namedFloat, namedInteger, documents
      case cases
      case observedIDs = "observedIds"
      case systemIDs = "systemIds"
      case textIDs = "textIds"
      case colorIDs = "colorIds"
    }
  }

  private struct Case: Decodable {
    let seed: Int64
    let document: String
    /// Every slot changes on the first step.
    let steps: [Step]
  }

  private struct Step: Decodable {
    let kind: StepKind
    /// A frame index, a float's bits, an integer, or 0 for a click.
    let argument: Int
    let id: Int
    let changes: [Change]

    init(from decoder: Decoder) throws {
      var container = try decoder.unkeyedContainer()
      kind = try container.decode(StepKind.self)
      argument = try container.decode(Int.self)
      id = try container.decode(Int.self)
      changes = try container.decode([Change].self)
      try container.expectEnd()
    }
  }

  /// One slot's new view: `[slot, value]`, the value `null` for a text that is not there.
  private struct Change: Decodable {
    let slot: Int
    let value: String?

    init(from decoder: Decoder) throws {
      var container = try decoder.unkeyedContainer()
      slot = try container.decode(Int.self)
      value = try container.decode(String?.self)
      try container.expectEnd()
    }
  }

  /// `RcValueResolutionDifferentialTest.StepKind`'s letters.
  private enum StepKind: String, Decodable {
    case frame = "P"
    case setFloatByID = "F"
    case setNamedFloat = "N"
    case setNamedInteger = "I"
    case click = "K"
  }

  private static let fixtureFormat = 2

  private static func fixture() throws -> Fixture {
    let data = try Data(contentsOf: NativeTestFixtures.url("value-resolution-differential.json"))
    return try JSONDecoder().decode(Fixture.self, from: data)
  }

  @Test func everyGeneratedDocumentResolvesAsTheKotlinPlayerDoes() throws {
    let fixture = try Self.fixture()
    try #require(fixture.format == Self.fixtureFormat)
    #expect(fixture.cases.count == fixture.documents, "\(fixture.cases.count) cases")
    let labels = Self.labels(fixture)
    var mismatches: [String] = []
    for testCase in fixture.cases {
      let data = try #require(Data(base64Encoded: testCase.document))
      let session = try NativeSwiftDocumentSession.open(data: data)
      var expected = [String?](repeating: nil, count: labels.count)
      for (index, step) in testCase.steps.enumerated() {
        for change in step.changes {
          try #require(expected.indices.contains(change.slot), "slot \(change.slot)")
          expected[change.slot] = change.value
        }
        let observed: NativeSwiftProbeValues
        switch step.kind {
        case .frame:
          try #require(fixture.frameTimes.indices.contains(step.argument), "time \(step.argument)")
          let time = fixture.frameTimes[step.argument]
          observed = try session.probeValues(
            timeSeconds: time,
            wallClock: NativeSwiftWallClock(
              epochMillis: fixture.epochMillis + Int64(time * 1000)))
        case .setFloatByID:
          _ = session.setFloat(Self.float(step.argument), forID: step.id)
          observed = session.currentValues()
        case .setNamedFloat:
          _ = session.setFloat(Self.float(step.argument), for: fixture.namedFloat)
          observed = session.currentValues()
        case .setNamedInteger:
          _ = session.setInteger(step.argument, for: fixture.namedInteger)
          observed = session.currentValues()
        case .click:
          _ = try session.click(componentID: fixture.clickComponent, timeSeconds: 0)
          observed = session.currentValues()
        }
        let actual = Self.views(observed, fixture)
        let differences = zip(labels, zip(expected, actual)).filter { _, views in
          views.0 != views.1
        }
        if !differences.isEmpty {
          let shown = differences.prefix(4).map { label, views in
            "\(label) Kotlin \(views.0 ?? "nil") Swift \(views.1 ?? "nil")"
          }
          mismatches.append(
            "seed \(testCase.seed) step \(index) \(step.kind): \(shown.joined(separator: "; "))")
          break
        }
      }
    }
    #expect(
      mismatches.isEmpty,
      "\(mismatches.count) cases differ:\n\(mismatches.prefix(20).joined(separator: "\n"))")
  }

  /// A float step argument: the value's bits, as the Kotlin test writes them.
  private static func float(_ bits: Int) -> Float {
    Float(bitPattern: UInt32(truncatingIfNeeded: bits))
  }

  /// The system ids are Kotlin's `RcSystemVariables.ALL` less the unsupplied ones, and a clocked
  /// resolution loads each.
  @Test func theSystemIDsAreKotlinsLessTheOnesThisCoreDoesNotLoad() throws {
    typealias System = NativeSwiftSystemVariables
    let fixture = try Self.fixture()
    // WINDOW_WIDTH, WINDOW_HEIGHT, ANIMATION_DELTA_TIME, by their Kotlin ids.
    #expect(System.unsuppliedIDs == [5, 6, 31])
    #expect(Set(System.allIDs) == Set(fixture.systemIDs).subtracting(System.unsuppliedIDs))
    let maskRange = 0..<System.maskWidth
    #expect(System.allIDs.allSatisfy(maskRange.contains))
    #expect(System.allIDs.allSatisfy(System.isSystem))
    let unlisted = maskRange.filter { !System.allIDs.contains($0) }
    #expect(!unlisted.contains(where: System.isSystem))
    let firstCase = try #require(fixture.cases.first)
    let session = try NativeSwiftDocumentSession.open(
      data: try #require(Data(base64Encoded: firstCase.document)))
    let values = try session.probeValues(
      timeSeconds: 0, wallClock: NativeSwiftWallClock(epochMillis: fixture.epochMillis))
    #expect(System.allIDs.allSatisfy { values.floats[$0] != nil }, "a system id was not loaded")
  }

  /// What each observed slot is, for a mismatch report.
  private static func labels(_ fixture: Fixture) -> [String] {
    fixture.observedIDs.map { "#\($0)" } + fixture.textIDs.map { "T\($0)" }
      + fixture.colorIDs.map { "C\($0)" }
  }

  /// The session's views in the fixture's spelling: `integer/floatBits` (`-` for none), text, hex.
  private static func views(_ values: NativeSwiftProbeValues, _ fixture: Fixture) -> [String?] {
    let numbers: [String?] = fixture.observedIDs.map { id in
      let integer = values.integers[id].map(String.init) ?? "-"
      let float = values.floats[id].map { String($0.bitPattern, radix: 16) } ?? "-"
      return "\(integer)/\(float)"
    }
    let texts: [String?] = fixture.textIDs.map { values.texts[$0] }
    let colors: [String?] = fixture.colorIDs.map { id in
      values.colors[id].map { String($0, radix: 16) } ?? "-"
    }
    return numbers + texts + colors
  }
}

extension UnkeyedDecodingContainer {
  /// Fails on an element this suite does not read, rather than dropping it.
  fileprivate func expectEnd() throws {
    guard isAtEnd else {
      throw DecodingError.dataCorruptedError(
        in: self, debugDescription: "an element this suite does not read")
    }
  }
}
