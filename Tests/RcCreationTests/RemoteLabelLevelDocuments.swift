@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

enum LabelAppearance: CaseIterable, Sendable {
  case light, dark

  var theme: Int { self == .light ? NativeSwiftTheme.light : NativeSwiftTheme.dark }

  func color(of colors: AppearanceColors) -> DrawnColor {
    self == .light ? colors.light : colors.dark
  }
}

/// What the colour under test paints.
enum ColorUsage: CaseIterable, Sendable {
  case text
  /// A path an author draws in a canvas, in the foreground a reader gets.
  case foregroundCanvas
  case background, border, canvasFill, view

  /// Whether it draws in the foreground set around it, not in a colour handed to it.
  var drawsInTheForeground: Bool {
    switch self {
    case .text, .foregroundCanvas: true
    case .background, .border, .canvasFill, .view: false
    }
  }

  /// Whether the author draws it in a `RemoteCanvas`.
  var isDrawnInACanvas: Bool {
    switch self {
    case .foregroundCanvas, .canvasFill: true
    case .text, .background, .border, .view: false
    }
  }
}

/// How the style under test reaches the view.
enum StyleSetter: CaseIterable, Sendable {
  case foregroundStyle, environmentValue
  /// A reader inside the style sets the foreground it read once more.
  case readerSettingWhatItRead
}

private let documentSide = 100.0
private let subjectSideInPoints = 10.0
private let subjectSide = RemoteFloat(subjectSideInPoints)
private let triangle = RemotePath { path in
  path.move(to: 0, 0)
  path.addLine(to: subjectSideInPoints, 0)
  path.addLine(to: 0, subjectSideInPoints)
  path.closeSubpath()
}

/// A view that paints with the foreground around it.
struct ForegroundCanvas: RemoteView {
  var body: some RemoteView {
    RemoteEnvironmentReader { environment in
      canvas(filledWith: environment.foregroundStyle, in: .path(triangle))
    }
  }
}

private func canvas(
  filledWith color: RemoteColor, in shape: RemoteDrawShape? = nil
) -> some RemoteView {
  RemoteCanvas { context, size in
    context.fill(shape ?? .rect(size.bounds), with: color)
  }
  .frame(width: subjectSide, height: subjectSide)
}

/// A view with no colour of its own.
func colorlessBox() -> some RemoteView {
  RemoteVStack {}.frame(width: subjectSide, height: subjectSide)
}

/// The one view of the document, painted in `style`; `setter` counts only where `usage` draws in
/// the foreground.
@RemoteViewBuilder func labelSubject(
  _ style: AuthoredStyle, as usage: ColorUsage, setBy setter: StyleSetter
) -> some RemoteView {
  switch usage {
  case .text: RemoteText("Text").styled(style, setBy: setter)
  case .foregroundCanvas: ForegroundCanvas().styled(style, setBy: setter)
  case .background: colorlessBox().background(style.color)
  case .border: colorlessBox().border(style.color)
  case .canvasFill: canvas(filledWith: style.color)
  case .view: style.color.frame(width: subjectSide, height: subjectSide)
  }
}

extension RemoteView {
  func styled(_ style: AuthoredStyle, setBy setter: StyleSetter = .foregroundStyle)
    -> AnyRemoteView
  {
    switch setter {
    case .foregroundStyle: AnyRemoteView(foregroundStyle(style.color))
    case .environmentValue: AnyRemoteView(environment(\.foregroundStyle, style.color))
    case .readerSettingWhatItRead:
      AnyRemoteView(settingTheForegroundItReads().foregroundStyle(style.color))
    }
  }

  func settingTheForegroundItReads() -> AnyRemoteView {
    let content = AnyRemoteView(self)
    return AnyRemoteView(
      RemoteEnvironmentReader { environment in
        content.foregroundStyle(environment.foregroundStyle)
      })
  }
}

func labelDocument(@RemoteViewBuilder _ content: () -> some RemoteView) -> RemoteDocument {
  RemoteDocument(width: documentSide, height: documentSide, content: content)
}

/// A view painted in `style` as `usage`, inside `around`, the outermost style first.
func labelDocument(
  _ style: AuthoredStyle, as usage: ColorUsage = .text, inside around: [AuthoredStyle] = [],
  setBy setter: StyleSetter = .foregroundStyle
) -> RemoteDocument {
  let painted = AnyRemoteView(labelSubject(style, as: usage, setBy: setter))
  return labelDocument {
    around.reversed().reduce(painted) { content, outer in content.styled(outer) }
  }
}

/// A document open in the native player, read as the colours it resolves to.
struct LabelPlayer {
  let session: NativeSwiftDocumentSession

  init(_ document: RemoteDocument) throws {
    session = try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// The one colour drawn as `usage` in `appearance`, as ARGB.
  func argb(as usage: ColorUsage = .text, in appearance: LabelAppearance) throws -> UInt32 {
    session.setRequestedTheme(appearance.theme)
    let nodes = try flatten(session.snapshot().root)
    let colors =
      switch usage {
      case .text: nodes.compactMap(\.text?.colorARGB)
      case .foregroundCanvas, .canvasFill: nodes.flatMap(\.commands).map(\.colorARGB)
      case .background, .view: nodes.compactMap(\.backgroundARGB)
      case .border: nodes.compactMap(\.borderARGB)
      }
    try #require(colors.count == 1)
    return try #require(colors.first)
  }

  func alphaByte(as usage: ColorUsage, in appearance: LabelAppearance) throws -> UInt32 {
    try argb(as: usage, in: appearance) >> alphaShift
  }

  private func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(flatten)
  }
}

private let maxChannel = 255.0
private let alphaShift: UInt32 = 24
private let rgbMask: UInt32 = 0x00FF_FFFF
/// The error of multiplying opacities in `Float`, so that an exact half may round either way.
private let productError = 0.001

/// Whether `argb` has the hue of `color` exactly and its alpha as exactly as it is known.
private func isDrawn(_ argb: UInt32, as color: DrawnColor) -> Bool {
  let alphaError = abs(Double(argb >> alphaShift) - color.opacity * maxChannel)
  return argb & rgbMask == color.rgb && alphaError <= color.alphaTolerance + productError
}

/// Expects `player` to draw `expected`, the hue exactly and the alpha as exactly as it is known.
func expectDrawn(
  _ player: LabelPlayer, as usage: ColorUsage = .text, _ expected: AppearanceColors,
  in appearances: [LabelAppearance] = LabelAppearance.allCases,
  sourceLocation: SourceLocation = #_sourceLocation
) throws {
  for appearance in appearances {
    let argb = try player.argb(as: usage, in: appearance)

    let color = appearance.color(of: expected).painted(as: usage)
    #expect(
      isDrawn(argb, as: color), "\(appearance): \(String(argb, radix: 16)), expected \(color)",
      sourceLocation: sourceLocation)
  }
}
