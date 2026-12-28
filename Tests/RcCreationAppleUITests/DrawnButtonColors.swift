import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore

@testable import RcCreation

let alphaShift: UInt32 = 24

typealias ColorByAppearance = (light: UInt32, dark: UInt32)

enum DocumentAppearance: CaseIterable, Sendable {
  case light, dark

  var theme: Int { self == .light ? NativeSwiftTheme.light : NativeSwiftTheme.dark }

  func pick(_ colors: ColorByAppearance) -> UInt32 { self == .light ? colors.light : colors.dark }
}

/// The colours a document's buttons are drawn in, in document order.
struct DrawnButtonColors {
  /// The fills that can be seen: a transparent one is left out.
  let fills: [UInt32]
  let labels: [UInt32]

  init(of document: RemoteDocument, in appearance: DocumentAppearance) throws {
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    session.setRequestedTheme(appearance.theme)
    let nodes = try session.snapshot().root.shownNodes
    fills = nodes.flatMap(\.commands).filter { $0.kind == NativeSwiftDrawKind.roundRect }
      .map(\.colorARGB).filter { $0 >> alphaShift > 0 }
    labels = nodes.compactMap(\.text?.colorARGB)
  }

  init(
    in appearance: DocumentAppearance, @RemoteViewBuilder _ content: () -> some RemoteView
  ) throws {
    try self.init(of: RemoteDocument(width: 390, height: 100) { content() }, in: appearance)
  }
}

/// iOS's button colours, HIG "Color" and an iPhone window.
enum ButtonPalette {
  static let red: ColorByAppearance = (light: 0xFF3B30, dark: 0xFF453A)
  static let blue: ColorByAppearance = (light: 0x007AFF, dark: 0x0A84FF)
  /// The untinted fill: 787880 at 16 % and at 32 %.
  static let greyFill: ColorByAppearance = (light: 0x2978_7880, dark: 0x5278_7880)
  static let opaqueAlpha: UInt32 = 0xFF

  /// The word of an opaque `rgb`.
  static func opaque(_ rgb: UInt32) -> UInt32 { opaqueAlpha << alphaShift | rgb }
}

/// The roles a button may have, with the colour of its label where no tint is set.
enum ButtonRole: CaseIterable, Sendable {
  case none, destructive, cancel

  var role: RemoteButtonRole? {
    switch self {
    case .none: nil
    case .destructive: .destructive
    case .cancel: .cancel
    }
  }

  var rgb: ColorByAppearance { self == .destructive ? ButtonPalette.red : ButtonPalette.blue }

  var button: some RemoteView { RemoteButton("Go", role: role, action: .host("go")) }
}
