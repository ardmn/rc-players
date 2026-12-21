import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// Distinct encoded values stay distinct: 1 / +0.0 and 1 / -0.0 are +/-infinity (IEEE 754); texts
/// are equal by exact UTF-8 bytes, which for valid strings match the UTF-16 units Java compares
/// (`RemoteComposeWriter.java:3127-3133` at be1fd5a015b8).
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
  /// What AndroidX formats +0 and -0 as with one decimal.
  private static let zeroWithOneDecimal = "0.0"

  private static let documentWidth = 200.0
  private static let documentHeight = 100.0
  private static let hostTextName = "name"
  private static let hostTextDefault = "n"
  private static let labelName = "label"
  private static let firstTapLabel = "a"
  private static let sharedSuffix = "a"
  private static let secondTapLabel = "b"

  /// Two quiet NaNs whose payloads differ (lowest bits 01 and 10).
  private static let nanPayloadBits: UInt32 = 0x7FC0_0001
  private static let otherNanPayloadBits: UInt32 = 0x7FC0_0002

  /// Same length and first byte, different last byte.
  private static let textEndingInA = "xa"
  private static let textEndingInB = "xb"
  private static let nonAsciiText = "caf\u{E9} \u{1F600}"

  /// Byte lengths around the 8-byte chunk the comparison reads at a time (0, one chunk, a tail, two
  /// chunks, a long text); the filler letter and the one letter that replaces it in the other text.
  private static let comparedLengths = [0, 1, 7, 8, 9, 15, 16, 17, 64, 65]
  /// The text comparison reads a `UInt64` at a time, so the boundary cells sit at its size.
  private static let chunkByteCount = MemoryLayout<UInt64>.size
  private static let fillerLetter: Character = "a"
  private static let differingLetter: Character = "b"

  /// A text of `length` bytes that differs from the all-filler text only at `position`.
  struct OneByteDifference: CustomTestStringConvertible {
    let length: Int
    let position: Int
    var testDescription: String { "length \(length), byte \(position)" }
  }

  /// Every length with the positions that exist in it: the first byte, the last byte of the first
  /// chunk, the first byte of the tail and the last byte.
  private static let oneByteDifferences: [OneByteDifference] = comparedLengths.flatMap { length in
    let firstTailByte = length / chunkByteCount * chunkByteCount
    let positions = Set([0, chunkByteCount - 1, firstTailByte, length - 1]).filter {
      (0..<length).contains($0)
    }
    return positions.sorted().map { OneByteDifference(length: length, position: $0) }
  }

  private static func fillerText(length: Int) -> String {
    String(repeating: fillerLetter, count: length)
  }

  private static func fillerText(length: Int, differingAt position: Int) -> String {
    var letters = Array(fillerText(length: length))
    letters[position] = differingLetter
    return String(letters)
  }

  private func twoTextsDocument(_ first: String, _ second: String) -> RemoteDocument {
    RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(first)
        RemoteText(second)
      }
    }
  }

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  private func shownBytes(_ session: NativeSwiftDocumentSession) throws -> [[UInt8]] {
    try session.allNodeTexts().map { Array($0.utf8) }
  }

  private func operations(_ document: RemoteDocument) throws -> [WireOperation] {
    try WireDocument.load(from: document.encode()).operations
  }

  /// Each `TextData` as (id, UTF-8 bytes), in document order.
  private func textData(_ operations: [WireOperation]) -> [(id: Int32, bytes: [UInt8])] {
    operations.compactMap {
      if case .textData(let text) = $0 { (text.textId, Array(text.text.utf8)) } else { nil }
    }
  }

  private func textDataBytes(_ operations: [WireOperation]) -> [[UInt8]] {
    textData(operations).map(\.bytes)
  }

  private func textsByID(_ operations: [WireOperation]) -> [Int32: [UInt8]] {
    Dictionary(uniqueKeysWithValues: textData(operations).map { ($0.id, $0.bytes) })
  }

  /// Shows the host float divided by `positiveZero`, then by `negativeZero`, each clamped to the range.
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

    #expect(try session.allNodeTexts() == [Self.clampedPositive, Self.clampedNegative])
    #expect(session.setFloat(Float(Self.hostNegative), for: Self.hostFloatName))
    #expect(try session.allNodeTexts() == [Self.clampedNegative, Self.clampedPositive])
  }

  @Test func theNegatedZeroConstantDividesAsMinusZero() throws {
    let document = infinitiesDocument(
      positiveZero: RemoteFloat(0.0), negativeZero: -RemoteFloat(0.0))

    #expect(try open(document).allNodeTexts() == [Self.clampedPositive, Self.clampedNegative])
  }

  /// `StringUtils.floatToString` tests `value < 0` (`StringUtils.java:159` at be1fd5a015b8), so
  /// +0 and -0 both show "0.0" (run on JDK 17 with 9 digits before, 1 after, no padding before,
  /// zero padding after: `[0.0]` and `[0.0]`); the two stay two `TextFromFloat` operations.
  @Test func textsOfPositiveAndNegativeZeroAreTwoOperationsEachShowingAndroidXsText() throws {
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText("\(RemoteFloat(0.0), decimals: 1)")
        RemoteText("\(RemoteFloat(-0.0), decimals: 1)")
      }
    }
    let formattedZeroOperations = try operations(document).compactMap { operation in
      if case .textFromFloat(let formatted) = operation { formatted } else { nil }
    }

    #expect(
      try open(document).allNodeTexts() == [Self.zeroWithOneDecimal, Self.zeroWithOneDecimal])
    #expect(formattedZeroOperations.count == 2)
    #expect(
      formattedZeroOperations.map(\.value.bitPattern)
        == [Float(0.0).bitPattern, Float(-0.0).bitPattern])
  }

  @Test func canonicallyEqualTextsWithDifferentBytesAreTwoTextsEachPlayedAsWritten() throws {
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(Self.composedAccent)
        RemoteText(Self.decomposedAccent)
      }
    }

    let declared = try textDataBytes(operations(document))
    #expect(declared.filter { $0 == Self.composedAccentBytes }.count == 1)
    #expect(declared.filter { $0 == Self.decomposedAccentBytes }.count == 1)
    #expect(
      try shownBytes(open(document)) == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  @Test func floatsWithZeroOfEitherSignAreDifferentSetMembers() {
    let positiveZero = RemoteFloat(0.0)
    let negativeZero = RemoteFloat(-0.0)

    #expect(positiveZero != negativeZero)
    #expect(Set([positiveZero, negativeZero]).count == 2)
  }

  @Test func textsWithCanonicallyEqualButDifferentBytesAreDifferentSetMembers() {
    let composed = RemoteString(Self.composedAccent)
    let decomposed = RemoteString(Self.decomposedAccent)

    #expect(composed != decomposed)
    #expect(Set([composed, decomposed]).count == 2)
  }

  @Test func textsWithTheSameLengthAndFirstByteButADifferentLaterByteAreDifferent() {
    let endingInA = ByteExactText(Self.textEndingInA)
    let endingInB = ByteExactText(Self.textEndingInB)

    #expect(endingInA != endingInB)
    #expect(Set([endingInA, endingInB]).count == 2)
  }

  @Test(arguments: oneByteDifferences)
  func textsDifferingInOneByteAreDifferentAndGetTwoTextDataIDs(_ difference: OneByteDifference)
    throws
  {
    let plain = Self.fillerText(length: difference.length)
    let changed = Self.fillerText(length: difference.length, differingAt: difference.position)

    let declared = try textData(operations(twoTextsDocument(plain, changed)))
      .filter { $0.bytes.count == difference.length }

    #expect(ByteExactText(plain) != ByteExactText(changed))
    #expect(declared.map(\.bytes) == [Array(plain.utf8), Array(changed.utf8)])
    #expect(Set(declared.map(\.id)).count == 2)
  }

  @Test(arguments: comparedLengths)
  func identicalTextsAreEqualHashEqualAndShareOneTextDataID(_ length: Int) throws {
    let first = Self.fillerText(length: length)
    let second = String(decoding: Array(first.utf8), as: UTF8.self)

    let declared = try textData(operations(twoTextsDocument(first, second)))
      .filter { $0.bytes.count == length }

    #expect(ByteExactText(first) == ByteExactText(second))
    #expect(ByteExactText(first).hashValue == ByteExactText(second).hashValue)
    #expect(Set(declared.map(\.id)).count == 1)
  }

  /// Two different texts of one byte length: the hash must read the bytes, not only the count.
  struct SameLengthTexts: CustomTestStringConvertible {
    let name: String
    let first: String
    let second: String
    var testDescription: String { name }
  }

  private static let asciiLength = 16
  private static let largeTextLength = 64 * 1024
  private static let sameLengthTexts: [SameLengthTexts] = [
    SameLengthTexts(
      name: "ASCII differing in the last byte",
      first: fillerText(length: asciiLength),
      second: fillerText(length: asciiLength, differingAt: asciiLength - 1)),
    SameLengthTexts(
      name: "composed accent plus a letter vs decomposed accent, three bytes each",
      first: composedAccent + sharedSuffix, second: decomposedAccent),
    SameLengthTexts(
      name: "64 KB differing in the middle byte",
      first: fillerText(length: largeTextLength),
      second: fillerText(length: largeTextLength, differingAt: largeTextLength / 2)),
  ]

  /// `Hasher` is seeded per process but deterministic within it, so two different fixed 64-bit
  /// hashes colliding is a 2^-64 event.
  @Test(arguments: sameLengthTexts)
  func textsOfTheSameLengthWithDifferentBytesHashDifferently(_ texts: SameLengthTexts) {
    #expect(ByteExactText(texts.first).hashValue != ByteExactText(texts.second).hashValue)
  }

  #if canImport(ObjectiveC)
    @Test func aBridgedNonContiguousTextHashesEqualToTheSameNativeText() {
      let bridged = NSMutableString(string: Self.nonAsciiText) as String
      let native = String(decoding: Array(Self.nonAsciiText.utf8), as: UTF8.self)

      #expect(ByteExactText(bridged).hashValue == ByteExactText(native).hashValue)
    }
  #endif

  @Test(arguments: comparedLengths.dropFirst())
  func aTextAndItsOneByteShorterPrefixAreDifferent(_ length: Int) {
    let longer = ByteExactText(Self.fillerText(length: length))
    let prefix = ByteExactText(Self.fillerText(length: length - 1))

    #expect(longer != prefix)
    #expect(Set([longer, prefix]).count == 2)
  }

  @Test func setTextActionsWithDifferentBytesWriteTwoTextsEachWrittenAsGiven() throws {
    let label = RemoteVariable(Self.labelName, default: Self.hostTextDefault)
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(Self.firstTapLabel).onTapGesture(.set(label, to: Self.composedAccent))
        RemoteText(Self.secondTapLabel).onTapGesture(.set(label, to: Self.decomposedAccent))
      }
    }

    let operations = try operations(document)
    let texts = textsByID(operations)
    let written = operations.compactMap {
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
        RemoteText(Self.firstTapLabel).onTapGesture(.host(Self.composedAccent))
        RemoteText(Self.secondTapLabel).onTapGesture(.host(Self.decomposedAccent))
      }
    }

    let operations = try operations(document)
    let texts = textsByID(operations)
    let names = operations.compactMap {
      if case .hostNamedAction(let action) = $0 { texts[action.textId] } else { nil }
    }

    #expect(names == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  #if canImport(ObjectiveC)
    /// A bridged `NSString` becomes contiguous UTF-8 in `init`, so it equals a native copy of the
    /// same bytes.
    @Test func aBridgedTextAndANativeCopyWithTheSameBytesAreOneText() throws {
      let bridged = NSString(string: Self.nonAsciiText) as String
      let native = String(decoding: Array(Self.nonAsciiText.utf8), as: UTF8.self)
      #expect(!bridged.isContiguousUTF8)
      let bridgedText = ByteExactText(bridged)
      let bridgedIsContiguous = bridgedText.text.isContiguousUTF8
      let nativeText = ByteExactText(native)
      let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
        RemoteVStack {
          RemoteText(bridged)
          RemoteText(native)
        }
      }
      let nonAsciiBytes = Array(Self.nonAsciiText.utf8)

      #expect(bridgedIsContiguous)
      #expect(bridgedText == nativeText)
      #expect(bridgedText.hashValue == nativeText.hashValue)
      #expect(try textDataBytes(operations(document)).filter { $0 == nonAsciiBytes }.count == 1)
    }
  #endif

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

  /// A text constant joined after a concatenation that already ends in a constant merges with
  /// it; the merged constant keeps each spelling's own bytes.
  @Test func aConstantAfterAConcatenationEndingInAConstantShowsItsOwnBytes() throws {
    let name = RemoteString(RemoteVariable(Self.hostTextName, default: Self.hostTextDefault))
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText("\(name)\(Self.composedAccent)" + RemoteString(Self.sharedSuffix))
        RemoteText("\(name)\(Self.decomposedAccent)" + RemoteString(Self.sharedSuffix))
      }
    }
    let nameBytes = Array(Self.hostTextDefault.utf8)
    let suffix = Array(Self.sharedSuffix.utf8)

    #expect(
      try shownBytes(open(document)) == [
        nameBytes + Self.composedAccentBytes + suffix,
        nameBytes + Self.decomposedAccentBytes + suffix,
      ])
  }
}
