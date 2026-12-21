import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// Distinct encoded values stay distinct: 1 / +0.0 and 1 / -0.0 are +/-infinity (IEEE 754); texts
/// are equal by exact UTF-16 units (`RemoteComposeWriter.java:3127-3133` at be1fd5a015b8).
@Suite struct RemoteExactValueIdentityTests {
  /// "é" as one code point (NFC) and as "e" plus a combining acute accent (NFD). Swift `String`
  /// equality treats them as equal, so every check below compares UTF-8 bytes.
  private static let composedAccent = "\u{E9}"
  private static let decomposedAccent = "e\u{301}"
  private static let composedAccentBytes: [UInt8] = [0xC3, 0xA9]
  private static let decomposedAccentBytes: [UInt8] = [0x65, 0xCC, 0x81]

  /// The host float read by the divisions, and the clamp that turns each infinity into a number
  /// the text can show: +inf clamps to the upper bound, -inf to the lower one.
  private static let hostFloatName = "x"
  private static let hostPositive = 1.0
  private static let hostNegative = -1.0
  private static let clampRange = hostNegative...hostPositive
  private static let clampedPositive = "1"
  private static let clampedNegative = "-1"

  private static let documentWidth = 200.0
  private static let documentHeight = 100.0
  private static let hostTextName = "name"
  private static let hostTextDefault = "n"

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  private func shownTexts(_ session: NativeSwiftDocumentSession) throws -> [String] {
    func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      [node] + node.children.flatMap(flatten)
    }
    return try flatten(session.snapshot().root).compactMap(\.text?.value)
  }

  private func shownBytes(_ session: NativeSwiftDocumentSession) throws -> [[UInt8]] {
    try shownTexts(session).map { Array($0.utf8) }
  }

  private func textDataBytes(_ document: RemoteDocument) throws -> [[UInt8]] {
    try WireDocument.load(from: document.encode()).operations.compactMap {
      if case .textData(let text) = $0 { Array(text.text.utf8) } else { nil }
    }
  }

  /// Shows `dividedByPositiveZero` over `dividedByNegativeZero`, clamped to the range.
  private func infinitiesDocument(
    positiveZero: RemoteFloat, negativeZero: RemoteFloat
  ) -> RemoteDocument {
    let host = RemoteFloat(RemoteVariable(Self.hostFloatName, default: Self.hostPositive))
    return RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText("\((host / positiveZero).clamped(to: Self.clampRange), decimals: 0)")
        RemoteText("\((host / negativeZero).clamped(to: Self.clampRange), decimals: 0)")
      }
    }
  }

  @Test func oneDividedByPositiveAndNegativeZeroAreOppositeInfinities() throws {
    let document = infinitiesDocument(
      positiveZero: RemoteFloat(0.0), negativeZero: RemoteFloat(-0.0))
    let session = try open(document)

    #expect(try shownTexts(session) == [Self.clampedPositive, Self.clampedNegative])
    #expect(session.setFloat(Float(Self.hostNegative), for: Self.hostFloatName))
    #expect(try shownTexts(session) == [Self.clampedNegative, Self.clampedPositive])
  }

  @Test func theNegatedZeroConstantDividesAsMinusZero() throws {
    let document = infinitiesDocument(
      positiveZero: RemoteFloat(0.0), negativeZero: -RemoteFloat(0.0))

    #expect(try shownTexts(open(document)) == [Self.clampedPositive, Self.clampedNegative])
  }

  @Test func canonicallyEqualTextsWithDifferentBytesAreTwoTextsEachPlayedAsWritten() throws {
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(Self.composedAccent)
        RemoteText(Self.decomposedAccent)
      }
    }

    let declared = try textDataBytes(document)
    #expect(declared.filter { $0 == Self.composedAccentBytes }.count == 1)
    #expect(declared.filter { $0 == Self.decomposedAccentBytes }.count == 1)
    #expect(
      try shownBytes(open(document)) == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  @Test func floatsWithZeroOfEitherSignAreDifferentAndHashApart() {
    let positiveZero = RemoteFloat(0.0)
    let negativeZero = RemoteFloat(-0.0)

    #expect(positiveZero != negativeZero)
    #expect(Set([positiveZero, negativeZero]).count == 2)
  }

  @Test func textsWithCanonicallyEqualButDifferentBytesAreDifferentAndHashApart() {
    let composed = RemoteString(Self.composedAccent)
    let decomposed = RemoteString(Self.decomposedAccent)

    #expect(composed != decomposed)
    #expect(Set([composed, decomposed]).count == 2)
  }

  private func textBytesByID(_ document: RemoteDocument) throws -> [Int32: [UInt8]] {
    var bytes: [Int32: [UInt8]] = [:]
    for case .textData(let text) in try WireDocument.load(from: document.encode()).operations {
      bytes[text.textId] = Array(text.text.utf8)
    }
    return bytes
  }

  @Test func setTextActionsWithDifferentBytesWriteTwoTextsEachWrittenAsGiven() throws {
    let label = RemoteVariable("label", default: Self.hostTextDefault)
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText("a").onTapGesture(.set(label, to: Self.composedAccent))
        RemoteText("b").onTapGesture(.set(label, to: Self.decomposedAccent))
      }
    }

    let texts = try textBytesByID(document)
    let written = try WireDocument.load(from: document.encode()).operations.compactMap {
      if case .valueStringChangeActionOperation(let action) = $0 {
        texts[action.valueId]
      } else {
        nil
      }
    }

    #expect(written == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  @Test func hostActionsNamedWithDifferentBytesWriteTwoNamesEachWrittenAsGiven() throws {
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText("a").onTapGesture(.host(Self.composedAccent))
        RemoteText("b").onTapGesture(.host(Self.decomposedAccent))
      }
    }

    let texts = try textBytesByID(document)
    let names = try WireDocument.load(from: document.encode()).operations.compactMap {
      if case .hostNamedAction(let action) = $0 { texts[action.textId] } else { nil }
    }

    #expect(names == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  /// Two quiet NaNs whose payloads differ (lowest bits 01 and 10).
  private static let nanPayloadBits: UInt32 = 0x7FC0_0001
  private static let otherNanPayloadBits: UInt32 = 0x7FC0_0002

  @Test func floatsWithTheSameNaNBitsAreEqualAndHashEqual() {
    let first = RemoteFloat(Float(bitPattern: Self.nanPayloadBits))
    let second = RemoteFloat(Float(bitPattern: Self.nanPayloadBits))

    #expect(first == second)
    #expect(Set([first, second]).count == 1)
  }

  @Test func floatsWithDifferentNaNBitsAreDifferent() {
    let first = RemoteFloat(Float(bitPattern: Self.nanPayloadBits))
    let second = RemoteFloat(Float(bitPattern: Self.otherNanPayloadBits))

    #expect(first != second)
    #expect(Set([first, second]).count == 2)
  }

  @Test func textsJoinedToAHostTextWithDifferentBytesAreTwoExpressionsEachShownAsWritten() throws {
    let name = RemoteString(RemoteVariable(Self.hostTextName, default: Self.hostTextDefault))
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(name + RemoteString(Self.composedAccent))
        RemoteText(name + RemoteString(Self.decomposedAccent))
      }
    }
    let nameBytes = Array(Self.hostTextDefault.utf8)

    #expect(
      try shownBytes(open(document)) == [
        nameBytes + Self.composedAccentBytes, nameBytes + Self.decomposedAccentBytes,
      ])
  }
}
