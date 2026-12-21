import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A document keeps every distinct encoded value distinct. Spec: IEEE 754 division, 1 / +0.0 is
/// +infinity and 1 / -0.0 is -infinity; AndroidX dedups texts by Java String equality, that is by
/// exact UTF-16 code units (`RemoteComposeWriter.java:3127-3133` at be1fd5a015b8), so canonically
/// equal texts with different bytes are two texts, each played as written.
@Suite struct RemoteExactValueIdentityTests {
  /// "é" as one code point (NFC) and as "e" plus a combining acute accent (NFD). Swift `String`
  /// equality treats them as equal, so every check below compares UTF-8 bytes.
  private static let composedAccent = "\u{E9}"
  private static let decomposedAccent = "e\u{301}"
  private static let composedAccentBytes: [UInt8] = [0xC3, 0xA9]
  private static let decomposedAccentBytes: [UInt8] = [0x65, 0xCC, 0x81]

  /// The host float read by the divisions, and the clamp that turns each infinity into a number
  /// the text can show: +inf clamps to the upper bound, -inf to the lower one.
  private static let hostName = "x"
  private static let hostPositive = 1.0
  private static let hostNegative = -1.0
  private static let clampRange = -1.0...1.0
  private static let clampedPositive = "1"
  private static let clampedNegative = "-1"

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
    let host = RemoteFloat(RemoteVariable(Self.hostName, default: Self.hostPositive))
    return RemoteDocument(width: 200, height: 100) {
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
    #expect(session.setFloat(Float(Self.hostNegative), for: Self.hostName))
    #expect(try shownTexts(session) == [Self.clampedNegative, Self.clampedPositive])
  }

  @Test func theNegatedZeroConstantDividesAsMinusZero() throws {
    let document = infinitiesDocument(
      positiveZero: RemoteFloat(0.0), negativeZero: -RemoteFloat(0.0))

    #expect(try shownTexts(open(document)) == [Self.clampedPositive, Self.clampedNegative])
  }

  @Test func canonicallyEqualTextsWithDifferentBytesAreTwoTextsEachPlayedAsWritten() throws {
    let document = RemoteDocument(width: 200, height: 100) {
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

  @Test func floatsAndTextsAreEqualOnlyWhenTheirEncodedValueIsIdentical() {
    let positiveZero = RemoteFloat(0.0)
    let negativeZero = RemoteFloat(-0.0)
    let composed = RemoteString(Self.composedAccent)
    let decomposed = RemoteString(Self.decomposedAccent)

    #expect(positiveZero != negativeZero)
    #expect(positiveZero.hashValue != negativeZero.hashValue)
    #expect(Set([positiveZero, negativeZero]).count == 2)
    #expect(composed != decomposed)
    #expect(Set([composed, decomposed]).count == 2)
  }

  @Test func textsJoinedToAHostTextWithDifferentBytesAreTwoExpressionsEachShownAsWritten() throws {
    let name = RemoteString(RemoteVariable("name", default: "n"))
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteVStack {
        RemoteText(name + "\u{E9}")
        RemoteText(name + "e\u{301}")
      }
    }
    let nameBytes = Array("n".utf8)

    #expect(
      try shownBytes(open(document)) == [
        nameBytes + Self.composedAccentBytes, nameBytes + Self.decomposedAccentBytes,
      ])
  }
}
