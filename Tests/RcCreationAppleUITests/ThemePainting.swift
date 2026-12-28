import RcCreation
import RcCreationAppleUI
@_spi(RemoteComposeController) import RcNativePlayerCore

/// What a user sees of a document in one appearance: the colours and the thickness of its lines.
/// A clear colour draws nothing, so it is left out.
struct ThemePainting: Equatable, CustomStringConvertible {
  struct Line: Hashable {
    let argb: UInt32
    let thickness: Float
  }

  let colors: Set<UInt32>
  let lines: Set<Line>

  var description: String {
    let colorWords = colors.map(Self.word).sorted()
    let lineWords = lines.map { "\(Self.word($0.argb)) x \($0.thickness)" }.sorted()
    return "colors \(colorWords), lines \(lineWords)"
  }

  private static func word(_ argb: UInt32) -> String { String(argb, radix: 16, uppercase: true) }

  static func isVisible(_ argb: UInt32) -> Bool { argb >> 24 != 0 }

  /// What `reader` is expected to draw inside `layers`.
  static func expected(
    _ reader: ThemeReader, inside layers: [ThemeLayer], in appearance: ThemeAppearance
  ) -> ThemePainting {
    let environment = ExpectedEnvironment(layers)
    let line = reader.line(in: environment).map {
      Line(argb: $0.color.argb(in: appearance), thickness: Float($0.thickness))
    }
    return ThemePainting(
      colors: Set(
        reader.colors(in: environment).map { $0.argb(in: appearance) }.filter(isVisible)),
      lines: Set([line].compactMap { $0 }.filter { isVisible($0.argb) }))
  }

  /// What `node` draws: its colours, and each line of `reader` painted in one of `lineColors`.
  static func drawn(
    by node: NativeSwiftNodeSnapshot, of reader: ThemeReader, lineColors: Set<UInt32>
  ) -> ThemePainting {
    let nodes = node.shownNodes
    let lines = nodes.compactMap { node -> Line? in
      guard let argb = node.backgroundARGB, lineColors.contains(argb) else { return nil }
      return Line(
        argb: argb, thickness: reader.hasVerticalLine ? node.widthValue : node.heightValue)
    }
    return ThemePainting(colors: nodes.visibleColors, lines: Set(lines))
  }
}

extension [NativeSwiftNodeSnapshot] {
  var visibleColors: Set<UInt32> { Set(flatMap(\.paintedColors).filter(ThemePainting.isVisible)) }

  var textColors: [UInt32] { compactMap(\.text?.colorARGB) }
}

/// A document on the native player, read as a user sees it.
struct ThemeSession {
  let player: NativeSwiftDocumentSession

  /// Room for the longest reader twice, in points.
  static let documentWidth = 390.0
  static let documentHeight = 800.0

  init(_ document: RemoteDocument) throws {
    player = try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  init(@RemoteViewBuilder content: () -> some RemoteView) throws {
    try self.init(
      RemoteDocument(
        width: Self.documentWidth, height: Self.documentHeight, content: content))
  }

  func root(in appearance: ThemeAppearance) throws -> NativeSwiftNodeSnapshot {
    player.setRequestedTheme(appearance.playerTheme)
    return try player.snapshot().root
  }

  func shownNodes(in appearance: ThemeAppearance) throws -> [NativeSwiftNodeSnapshot] {
    try root(in: appearance).shownNodes
  }

  func colors(in appearance: ThemeAppearance) throws -> Set<UInt32> {
    try shownNodes(in: appearance).visibleColors
  }

  func textColors(in appearance: ThemeAppearance) throws -> [UInt32] {
    try shownNodes(in: appearance).textColors
  }
}
