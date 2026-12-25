@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

/// Generated constants: two are equal exactly when they are encoded alike. A float is compared by
/// its bits (`RemoteStateCacheKey.kt:581-585`), a text by its bytes
/// (`RemoteComposeWriter.java:3127-3133`, both at be1fd5a015b8), never by Swift's own `==`.
@Suite struct RemoteExactValueSpaceTests {
  private static let seed: UInt64 = 533
  private static let randomFloatCount = 60
  private static let randomTextCount = 400
  private static let playedTextCount = 120
  /// Past two of the eight-byte words the comparison reads.
  private static let longestAtomCount = 20

  /// Zeros, infinities, the ends of the finite range and NaNs that differ in sign or payload.
  private static let edgeFloats: [Float] =
    [
      0, 1, .infinity, .greatestFiniteMagnitude, .leastNormalMagnitude, .leastNonzeroMagnitude,
      .nan, .signalingNaN, Float(nan: 1, signaling: false),
    ].flatMap { [$0, -$0] }

  /// Letters written in one way and, side by side, the same letters written in another.
  private static let respelledLetters = [
    ("\u{E9}", "e\u{301}"), ("\u{C5}", "\u{212B}"), ("\u{AC00}", "\u{1100}\u{1161}"),
  ]
  private static let plainLetters = ["a", "b", "0", "\u{1F600}"]

  @Test func generatedFloatsAreEqualExactlyWhenTheirBitsAre() {
    var random = SeededGenerator(state: Self.seed)
    let floats =
      Self.edgeFloats
      + (0..<Self.randomFloatCount).map { _ in
        Float(bitPattern: UInt32.random(in: .min ... .max, using: &random))
      }

    for first in floats {
      for second in floats {
        let sameBits = first.bitPattern == second.bitPattern

        #expect(
          (RemoteFloat(first) == RemoteFloat(second)) == sameBits,
          "\(first.bitPattern) and \(second.bitPattern)")
        #expect(Set([RemoteFloat(first), RemoteFloat(second)]).count == (sameBits ? 1 : 2))
      }
    }
  }

  @Test func generatedTextsAreEqualExactlyWhenTheirBytesAre() {
    var random = SeededGenerator(state: Self.seed)

    for _ in 0..<Self.randomTextCount {
      let (first, second) = textPair(using: &random)
      let sameBytes = Array(first.utf8) == Array(second.utf8)

      #expect(
        (RemoteString(first) == RemoteString(second)) == sameBytes,
        "\(Array(first.utf8)) and \(Array(second.utf8))")
      #expect(Set([RemoteString(first), RemoteString(second)]).count == (sameBytes ? 1 : 2))
    }
  }

  @Test func generatedTextsOfOneDocumentAreEachPlayedAsWritten() throws {
    var random = SeededGenerator(state: Self.seed)

    for _ in 0..<Self.playedTextCount {
      let (first, second) = textPair(using: &random)
      let document = RemoteDocument(width: 200, height: 100) {
        RemoteVStack {
          RemoteText(first)
          RemoteText(second)
        }
      }

      let shown = try NativeSwiftDocumentSession.open(data: document.encodedData()).allNodeTexts()

      #expect(shown.map { Array($0.utf8) } == [Array(first.utf8), Array(second.utf8)])
    }
  }

  /// A text and the same text again, respelled, with another letter, or with one letter more.
  private func textPair(using random: inout SeededGenerator) -> (String, String) {
    let letters = Self.plainLetters + Self.respelledLetters.map(\.0)
    let atoms = (0..<Int.random(in: 1...Self.longestAtomCount, using: &random)).map { _ in
      letters.randomElement(using: &random) ?? ""
    }
    let changedIndex = Int.random(in: atoms.indices, using: &random)
    var changed = atoms
    switch Int.random(in: 0..<4, using: &random) {
    case 0: break
    case 1:
      let respelled = Dictionary(uniqueKeysWithValues: Self.respelledLetters)
      changed = atoms.map { respelled[$0] ?? $0 }
    case 2: changed[changedIndex] = letters.randomElement(using: &random) ?? ""
    default: changed.insert("a", at: changedIndex)
    }
    return (atoms.joined(), changed.joined())
  }
}

/// SplitMix64: the same scenes on every run.
private struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}
