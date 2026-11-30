import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// Replays the documents and steps Kotlin's `RcValueResolutionDifferentialTest` recorded in
/// `Fixtures/value-resolution-differential.json`; every observed view must match at every step,
/// with no allow-list. The generator avoids differences that are not about order: it declares
/// every id before a read (an unset reference is NaN in Kotlin, 0 here), writes one float
/// expression per id (Kotlin's input memo skips a second) and keeps expressions within the
/// evaluator's 128-entry stack.
@Suite struct NativeSwiftValueResolutionDifferentialTests {
  /// The recording, as the Kotlin test writes it; `format` must be the one this suite reads.
  private struct KotlinRecording: Decodable {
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
    let documentCount: Int
    let recordedDocuments: [RecordedDocument]

    private enum CodingKeys: String, CodingKey {
      case format, epochMillis, frameTimes, clickComponent, namedFloat, namedInteger
      case documentCount = "documents"
      case recordedDocuments = "cases"
      case observedIDs = "observedIds"
      case systemIDs = "systemIds"
      case textIDs = "textIds"
      case colorIDs = "colorIds"
    }
  }

  /// One generated document, base64, and the views Kotlin observed at each step over it.
  private struct RecordedDocument: Decodable {
    let seed: Int64
    let document: String
    /// Every slot changes on the first step.
    let steps: [Step]
  }

  private struct Step: Decodable {
    let kind: StepKind
    /// A frame index, a float's bits, an integer, or 0 for a click.
    let argument: Int
    /// The id a `setFloatByID` step writes; unused by the other kinds.
    let targetID: Int
    let changes: [Change]

    init(from decoder: Decoder) throws {
      var container = try decoder.unkeyedContainer()
      kind = try container.decode(StepKind.self)
      argument = try container.decode(Int.self)
      targetID = try container.decode(Int.self)
      changes = try container.decode([Change].self)
      try container.expectEnd()
    }
  }

  /// One slot's new view: `[slot, view]`, the view `null` for a text that is not there.
  private struct Change: Decodable {
    let slot: Int
    let view: String?

    init(from decoder: Decoder) throws {
      var container = try decoder.unkeyedContainer()
      slot = try container.decode(Int.self)
      view = try container.decode(String?.self)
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

  private static let recordingFormat = 2
  private static let millisecondsPerSecond = 1000.0
  /// How many differing slots a mismatch report shows per document, and how many documents.
  private static let (shownDifferencesPerDocument, shownDocuments) = (4, 20)

  private static func recording() throws -> KotlinRecording {
    let json = try Data(contentsOf: NativeTestFixtures.url("value-resolution-differential.json"))
    return try JSONDecoder().decode(KotlinRecording.self, from: json)
  }

  @Test func everyGeneratedDocumentResolvesAsTheKotlinPlayerDoes() throws {
    let recording = try Self.recording()
    try #require(recording.format == Self.recordingFormat)
    #expect(
      recording.recordedDocuments.count == recording.documentCount,
      "\(recording.recordedDocuments.count) documents")
    let labels = Self.labels(recording)
    var mismatches: [String] = []

    for recorded in recording.recordedDocuments {
      let documentBytes = try #require(Data(base64Encoded: recorded.document))
      let session = try NativeSwiftDocumentSession.open(data: documentBytes)
      var expected = [String?](repeating: nil, count: labels.count)
      for (index, step) in recorded.steps.enumerated() {
        for change in step.changes {
          try #require(expected.indices.contains(change.slot), "slot \(change.slot)")
          expected[change.slot] = change.view
        }
        let observed: NativeSwiftProbeValues
        switch step.kind {
        case .frame:
          try #require(
            recording.frameTimes.indices.contains(step.argument), "time \(step.argument)")
          let time = recording.frameTimes[step.argument]
          observed = try session.probeValues(
            timeSeconds: time,
            wallClock: NativeSwiftWallClock(
              epochMillis: recording.epochMillis + Int64(time * Self.millisecondsPerSecond)))
        case .setFloatByID:
          _ = session.setFloat(Self.float(step.argument), forID: step.targetID)
          observed = session.currentValues()
        case .setNamedFloat:
          _ = session.setFloat(Self.float(step.argument), for: recording.namedFloat)
          observed = session.currentValues()
        case .setNamedInteger:
          _ = session.setInteger(step.argument, for: recording.namedInteger)
          observed = session.currentValues()
        case .click:
          _ = try session.click(componentID: recording.clickComponent, timeSeconds: 0)
          observed = session.currentValues()
        }
        let actual = Self.views(observed, recording)
        let differences = zip(labels, zip(expected, actual)).filter { _, views in
          views.0 != views.1
        }
        if !differences.isEmpty {
          let shown = differences.prefix(Self.shownDifferencesPerDocument).map { label, views in
            "\(label) Kotlin \(views.0 ?? "nil") Swift \(views.1 ?? "nil")"
          }
          mismatches.append(
            "seed \(recorded.seed) step \(index) \(step.kind): \(shown.joined(separator: "; "))")
          break
        }
      }
    }

    let shownMismatches = mismatches.prefix(Self.shownDocuments).joined(separator: "\n")
    #expect(mismatches.isEmpty, "\(mismatches.count) documents differ:\n\(shownMismatches)")
  }

  /// A float step argument: the value's bits, as the Kotlin test writes them.
  private static func float(_ bits: Int) -> Float {
    Float(bitPattern: UInt32(truncatingIfNeeded: bits))
  }

  /// The system ids are Kotlin's `RcSystemVariables.ALL` less the unsupplied ones, and a clocked
  /// resolution loads each.
  @Test func theSystemIDsAreKotlinsLessTheOnesThisCoreDoesNotLoad() throws {
    typealias System = NativeSwiftSystemVariables
    /// Kotlin's `RcSystemVariables` ids of WINDOW_WIDTH, WINDOW_HEIGHT and ANIMATION_DELTA_TIME.
    let (kotlinWindowWidth, kotlinWindowHeight, kotlinAnimationDeltaTime) = (5, 6, 31)
    let recording = try Self.recording()

    #expect(
      System.unsuppliedIDs == [kotlinWindowWidth, kotlinWindowHeight, kotlinAnimationDeltaTime])
    #expect(Set(System.allIDs) == Set(recording.systemIDs).subtracting(System.unsuppliedIDs))
    let maskRange = 0..<System.maskWidth
    #expect(System.allIDs.allSatisfy(maskRange.contains))
    #expect(System.allIDs.allSatisfy(System.isSystem))
    let unlisted = maskRange.filter { !System.allIDs.contains($0) }
    #expect(!unlisted.contains(where: System.isSystem))
    let firstRecorded = try #require(recording.recordedDocuments.first)
    let session = try NativeSwiftDocumentSession.open(
      data: try #require(Data(base64Encoded: firstRecorded.document)))
    let values = try session.probeValues(
      timeSeconds: 0, wallClock: NativeSwiftWallClock(epochMillis: recording.epochMillis))
    #expect(System.allIDs.allSatisfy { values.floats[$0] != nil }, "a system id was not loaded")
  }

  /// What each observed slot is, for a mismatch report.
  private static func labels(_ recording: KotlinRecording) -> [String] {
    recording.observedIDs.map { "#\($0)" } + recording.textIDs.map { "T\($0)" }
      + recording.colorIDs.map { "C\($0)" }
  }

  /// The session's views in the recording's spelling: `integer/floatBits` (`-` for none), text,
  /// hex.
  private static func views(_ values: NativeSwiftProbeValues, _ recording: KotlinRecording)
    -> [String?]
  {
    let numbers: [String?] = recording.observedIDs.map { valueID in
      let integer = values.integers[valueID].map(String.init) ?? "-"
      let float = values.floats[valueID].map { String($0.bitPattern, radix: 16) } ?? "-"
      return "\(integer)/\(float)"
    }
    let texts: [String?] = recording.textIDs.map { values.texts[$0] }
    let colors: [String?] = recording.colorIDs.map { colorID in
      values.colors[colorID].map { String($0, radix: 16) } ?? "-"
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
