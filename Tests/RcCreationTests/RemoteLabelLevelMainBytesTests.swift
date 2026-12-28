import Testing

@testable import RcCreation

/// Every level, whole and at half its opacity, painted as `usage` inside a set colour.
struct SetColorDocuments: Hashable, Sendable, CustomTestStringConvertible {
  let around: SetColor
  let usage: ColorUsage

  var testDescription: String { "\(usage) inside \(around)" }

  private static let hexDigits = 16

  static let all = SetColor.allCases.flatMap { around in
    ColorUsage.allCases.map { SetColorDocuments(around: around, usage: $0) }
  }

  /// The documents' bytes as one digest.
  func digest(setBy setter: StyleSetter) throws -> String {
    try digest(of: AuthoredStyle.levels + AuthoredStyle.halfLevels, setBy: setter)
  }

  /// The bytes of a document for each of `styles`, as one FNV-1a digest in hex.
  func digest(of styles: [AuthoredStyle], setBy setter: StyleSetter = .foregroundStyle) throws
    -> String
  {
    let documents = try styles.map { style in
      try labelDocument(style, as: usage, inside: [.set(around)], setBy: setter).encode()
    }
    let hex = String(fnv1a(documents.joined()), radix: 16)
    return String(repeating: "0", count: Self.hexDigits - hex.count) + hex
  }

  /// FNV-1a, 64 bits (http://www.isthe.com/chongo/tech/comp/fnv/#FNV-param).
  private func fnv1a(_ bytes: some Sequence<UInt8>) -> UInt64 {
    let offsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    let prime: UInt64 = 0x100_0000_01b3
    return bytes.reduce(offsetBasis) { hash, byte in (hash ^ UInt64(byte)) &* prime }
  }
}

/// Where a colour is set around, a document's bytes are main's, recorded at 6757163a7.
@Suite struct RemoteLabelLevelMainBytesTests {
  @Test(arguments: SetColorDocuments.all)
  func aLevelInsideASetColorEncodesAsOnMain(documents: SetColorDocuments) throws {
    let digest = try documents.digest(setBy: .foregroundStyle)

    #expect(digest == Self.mainDigests[documents])
  }

  @Test(
    arguments: SetColorDocuments.all.filter(\.usage.drawsInTheForeground),
    [StyleSetter.environmentValue, .readerSettingWhatItRead])
  func everySetterInsideASetColorEncodesAsOnMain(
    documents: SetColorDocuments, setter: StyleSetter
  ) throws {
    let digest = try documents.digest(setBy: setter)

    #expect(digest == Self.mainDigests[documents])
  }

  @Test(arguments: ColorUsage.allCases)
  func opacitiesThatCancelOutOnALevelInsideRedEncodeAsOnMain(usage: ColorUsage) throws {
    let documents = SetColorDocuments(around: .red, usage: usage)

    let digest = try documents.digest(of: [.restoredLevel(.secondary)])

    #expect(digest == Self.mainRestoredSecondaryInRedDigests[usage])
  }

  private static let mainRestoredSecondaryInRedDigests: [ColorUsage: String] = [
    .text: "9e240a6b566b2b9e",
    .icon: "0454820b1f7696d5",
    .background: "783376291310c7af",
    .border: "5e688e17ec057cd3",
    .canvasFill: "c9d8615e97cf5613",
    .view: "094b0be949d82400",
  ]

  /// Printed by main's own encoder, the same for every setter.
  private static let mainDigests: [SetColorDocuments: String] = [
    SetColorDocuments(around: .red, usage: .text): "82597e3b10bbc71c",
    SetColorDocuments(around: .red, usage: .icon): "6b2388ec3b3b0782",
    SetColorDocuments(around: .red, usage: .background): "1f7600a30ef0c68f",
    SetColorDocuments(around: .red, usage: .border): "a7487a855059928f",
    SetColorDocuments(around: .red, usage: .canvasFill): "12bb19205e70182a",
    SetColorDocuments(around: .red, usage: .view): "9aa476e90fdeda87",
    SetColorDocuments(around: .white, usage: .text): "3349e53522819db4",
    SetColorDocuments(around: .white, usage: .icon): "8e4be510bc89734a",
    SetColorDocuments(around: .white, usage: .background): "52b4b22b21b4ff8f",
    SetColorDocuments(around: .white, usage: .border): "a1b983a5abc7a48f",
    SetColorDocuments(around: .white, usage: .canvasFill): "5f38ae2ed4ebec02",
    SetColorDocuments(around: .white, usage: .view): "2c278a4a66a79147",
    SetColorDocuments(around: .blackWhitePair, usage: .text): "dcfdfa0ec1d9e875",
    SetColorDocuments(around: .blackWhitePair, usage: .icon): "7d563ef037bd413d",
    SetColorDocuments(around: .blackWhitePair, usage: .background): "9381d09f5a20cf75",
    SetColorDocuments(around: .blackWhitePair, usage: .border): "53b7d7a034be05e5",
    SetColorDocuments(around: .blackWhitePair, usage: .canvasFill): "5a2281f8094dcbc5",
    SetColorDocuments(around: .blackWhitePair, usage: .view): "e1838a771651994d",
    SetColorDocuments(around: .variable, usage: .text): "0b3fa4d6758253a7",
    SetColorDocuments(around: .variable, usage: .icon): "7c12da2bce3af2b7",
    SetColorDocuments(around: .variable, usage: .background): "4fac37e820741367",
    SetColorDocuments(around: .variable, usage: .border): "af2b17dd0e35da6b",
    SetColorDocuments(around: .variable, usage: .canvasFill): "41f92052be105f07",
    SetColorDocuments(around: .variable, usage: .view): "56633bee4198f243",
  ]
}
