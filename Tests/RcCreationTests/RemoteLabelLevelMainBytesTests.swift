import Testing

@testable import RcCreation

/// Every level, whole and at half its opacity, painted as `usage` inside a set colour.
struct SetColorDocuments: Hashable, Sendable, CustomTestStringConvertible {
  let around: SetColor
  let usage: ColorUsage

  var testDescription: String { "\(usage) inside \(around)" }

  static let all = SetColor.allCases.flatMap { around in
    ColorUsage.allCases.map { SetColorDocuments(around: around, usage: $0) }
  }

  /// The documents' bytes as one digest.
  func digest(setBy setter: StyleSetter) throws -> String {
    try digest(of: AuthoredStyle.levels + AuthoredStyle.halfLevels, setBy: setter)
  }

  /// The bytes of a document for each of `styles`, as one digest.
  func digest(of styles: [AuthoredStyle], setBy setter: StyleSetter = .foregroundStyle) throws
    -> String
  {
    let documents = try styles.map { style in
      try labelDocument(style, as: usage, inside: [.set(around)], setBy: setter).encode()
    }
    return fnv1aDigest(of: documents.joined())
  }
}

/// The bytes as a digest of 16 hex digits: FNV-1a, 64 bits
/// (http://www.isthe.com/chongo/tech/comp/fnv/#FNV-param).
private func fnv1aDigest(of bytes: some Sequence<UInt8>) -> String {
  let offsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
  let prime: UInt64 = 0x100_0000_01b3
  let hash = bytes.reduce(offsetBasis) { hash, byte in (hash ^ UInt64(byte)) &* prime }
  let hexDigits = 16
  let hex = String(hash, radix: hexDigits)
  return String(repeating: "0", count: hexDigits - hex.count) + hex
}

/// A light and a dark colour the author set, and main's bytes for them above full opacity in an
/// author's canvas.
enum SetPair: CaseIterable {
  case blackAndWhite
  /// Brighter channels would show, as they cannot in black and white.
  case midtones

  private static let blue: UInt32 = 0x336699
  private static let brown: UInt32 = 0x664433

  private var color: RemoteColor {
    switch self {
    case .blackAndWhite: SetColor.blackWhitePair.color
    case .midtones: .adaptive(light: .hex(Self.blue), dark: .hex(Self.brown))
    }
  }

  func doubledCanvasDigest() throws -> String {
    let doubled = color.opacity(AuthoredStyle.doubleOpacity)
    return try fnv1aDigest(of: labelDocument { Self.canvas(filledWith: doubled) }.encode())
  }

  /// Every level at 2 and at 4, inside the pair.
  func levelsInsideCanvasDigest() throws -> String {
    let fourfoldOpacity = 4.0
    let documents = try LabelLevel.allCases.flatMap { level in
      try [AuthoredStyle.doubleOpacity, fourfoldOpacity].map { opacity in
        try labelDocument {
          RemoteHStack { Self.canvas(filledWith: level.color.opacity(opacity)) }
            .foregroundStyle(color)
        }
        .encode()
      }
    }
    return fnv1aDigest(of: documents.joined())
  }

  private static func canvas(filledWith color: RemoteColor) -> some RemoteView {
    RemoteCanvas { context, size in context.fill(.rect(size.bounds), with: color) }
  }

  var mainLevelsInsideDigest: String {
    switch self {
    case .blackAndWhite: "517509f1d25bff65"
    case .midtones: "8f6e86597cbd2c05"
    }
  }

  var mainDigest: String {
    switch self {
    case .blackAndWhite: "81c6762bb053726a"
    case .midtones: "f91e6a61e3111a8a"
    }
  }
}

/// `.secondary` with several opacities inside red, and what main at 6757163a7 encodes for it.
private enum SecondaryInRed: CaseIterable {
  case opacitiesThatCancelOut
  /// Their product is a hair under half an alpha byte, so the order of rounding shows.
  case productJustBelowHalfAByte
  case hugeThenTinyOpacities

  var style: AuthoredStyle {
    switch self {
    case .opacitiesThatCancelOut: .restoredLevel(.secondary)
    case .productJustBelowHalfAByte:
      .level(.secondary, opacities: OpacityChain.justBelowHalfAByte.opacities)
    case .hugeThenTinyOpacities:
      .level(.secondary, opacities: OpacityChain.hugeThenTiny.opacities)
    }
  }

  /// Red at an alpha of 153, 128 and 31.
  var mainARGB: UInt32 {
    switch self {
    case .opacitiesThatCancelOut: 0x99FF_0000
    case .productJustBelowHalfAByte: 0x80FF_0000
    case .hugeThenTinyOpacities: 0x1FFF_0000
    }
  }

  var mainDigests: [ColorUsage: String] {
    switch self {
    case .opacitiesThatCancelOut:
      [
        .text: "9e240a6b566b2b9e",
        .foregroundCanvas: "0454820b1f7696d5",
        .background: "783376291310c7af",
        .border: "5e688e17ec057cd3",
        .canvasFill: "c9d8615e97cf5613",
        .view: "094b0be949d82400",
      ]
    case .productJustBelowHalfAByte:
      [
        .text: "2f1e0305029ab32b",
        .foregroundCanvas: "3579c9cb3e29a602",
        .background: "1feea6561c2f9f1b",
        .border: "31bef57a2cd548af",
        .canvasFill: "502fe60f10feb530",
        .view: "3e713d92cd81de0c",
      ]
    case .hugeThenTinyOpacities:
      [
        .text: "7dff734ca21c2430",
        .foregroundCanvas: "8bfa9eecceaf6e43",
        .background: "d0ba6aa9985f3735",
        .border: "d7a79a98e74a8969",
        .canvasFill: "1155a669fe0926ad",
        .view: "5c79c23a77f94b0a",
      ]
    }
  }
}

/// Where a colour is set around, the bytes of a document with one style in it are main's, recorded
/// at 6757163a7. Two styles that draw one colour share its declaration, which main wrote twice.
@Suite struct RemoteLabelLevelMainBytesTests {
  @Test(arguments: SetColorDocuments.all)
  func oneLevelInsideASetColorEncodesAsOnMain(documents: SetColorDocuments) throws {
    let digest = try documents.digest(setBy: .foregroundStyle)

    #expect(digest == Self.mainDigests[documents])
  }

  @Test(
    arguments: SetColorDocuments.all.filter(\.usage.drawsInTheForeground),
    [StyleSetter.environmentValue, .readerSettingWhatItRead])
  func everySetterOfOneLevelInsideASetColorEncodesAsOnMain(
    documents: SetColorDocuments, setter: StyleSetter
  ) throws {
    let digest = try documents.digest(setBy: setter)

    #expect(digest == Self.mainDigests[documents])
  }

  @Test(arguments: SecondaryInRed.allCases, ColorUsage.allCases)
  private func opacitiesOnOneLevelInsideRedEncodeAsOnMain(
    secondary: SecondaryInRed, usage: ColorUsage
  ) throws {
    let documents = SetColorDocuments(around: .red, usage: usage)

    let digest = try documents.digest(of: [secondary.style])

    #expect(digest == secondary.mainDigests[usage])
  }

  @Test(arguments: SecondaryInRed.allCases)
  private func opacitiesOnALevelInsideRedDrawMainsAlpha(secondary: SecondaryInRed) throws {
    let player = try LabelPlayer(labelDocument(secondary.style, inside: [.set(.red)]))

    for appearance in LabelAppearance.allCases {
      let drawn = try player.argb(in: appearance)

      #expect(drawn == secondary.mainARGB)
    }
  }

  @Test(arguments: SetPair.allCases)
  func oneSetPairAboveFullOpacityInACanvasEncodesAsOnMain(pair: SetPair) throws {
    let digest = try pair.doubledCanvasDigest()

    #expect(digest == pair.mainDigest)
  }

  @Test(arguments: SetPair.allCases)
  func oneLevelAboveFullOpacityInsideASetPairInACanvasEncodesAsOnMain(pair: SetPair) throws {
    let digest = try pair.levelsInsideCanvasDigest()

    #expect(digest == pair.mainLevelsInsideDigest)
  }

  /// Printed by main's own encoder, the same for every setter.
  private static let mainDigests: [SetColorDocuments: String] = [
    SetColorDocuments(around: .red, usage: .text): "82597e3b10bbc71c",
    SetColorDocuments(around: .red, usage: .foregroundCanvas): "6b2388ec3b3b0782",
    SetColorDocuments(around: .red, usage: .background): "1f7600a30ef0c68f",
    SetColorDocuments(around: .red, usage: .border): "a7487a855059928f",
    SetColorDocuments(around: .red, usage: .canvasFill): "12bb19205e70182a",
    SetColorDocuments(around: .red, usage: .view): "9aa476e90fdeda87",
    SetColorDocuments(around: .white, usage: .text): "3349e53522819db4",
    SetColorDocuments(around: .white, usage: .foregroundCanvas): "8e4be510bc89734a",
    SetColorDocuments(around: .white, usage: .background): "52b4b22b21b4ff8f",
    SetColorDocuments(around: .white, usage: .border): "a1b983a5abc7a48f",
    SetColorDocuments(around: .white, usage: .canvasFill): "5f38ae2ed4ebec02",
    SetColorDocuments(around: .white, usage: .view): "2c278a4a66a79147",
    SetColorDocuments(around: .blackWhitePair, usage: .text): "dcfdfa0ec1d9e875",
    SetColorDocuments(around: .blackWhitePair, usage: .foregroundCanvas): "7d563ef037bd413d",
    SetColorDocuments(around: .blackWhitePair, usage: .background): "9381d09f5a20cf75",
    SetColorDocuments(around: .blackWhitePair, usage: .border): "53b7d7a034be05e5",
    SetColorDocuments(around: .blackWhitePair, usage: .canvasFill): "5a2281f8094dcbc5",
    SetColorDocuments(around: .blackWhitePair, usage: .view): "e1838a771651994d",
    SetColorDocuments(around: .variable, usage: .text): "0b3fa4d6758253a7",
    SetColorDocuments(around: .variable, usage: .foregroundCanvas): "7c12da2bce3af2b7",
    SetColorDocuments(around: .variable, usage: .background): "4fac37e820741367",
    SetColorDocuments(around: .variable, usage: .border): "af2b17dd0e35da6b",
    SetColorDocuments(around: .variable, usage: .canvasFill): "41f92052be105f07",
    SetColorDocuments(around: .variable, usage: .view): "56633bee4198f243",
  ]
}
