import RcWireOperations
import Testing

@testable import RcCreation

/// Which documents declare the AndroidX profile. `ColorTheme` (opcode 196) is not in AndroidX's
/// baseline: it is read under the AndroidX or widgets profile (Operations.java at 81a15b38f0c7), and
/// RcCreation declares the AndroidX one.
@Suite struct RemoteColorProfileSpaceTests {
  /// `HeaderProperty.docProfiles` in AndroidX's Header.java (`DOC_PROFILES`).
  private static let docProfilesKey = 14
  /// `RcProfiles.PROFILE_ANDROIDX`.
  private static let androidXProfile = 0x200

  private static let fixed = RemoteColor.hex(0x336699)
  private static let adaptive = RemoteColor.adaptive(light: .hex(0x336699), dark: .hex(0xFFCC00))
  private static let tint = RemoteColor.variable(
    RemoteVariable("tint", default: RemoteColorValue.hex(0x336699)))
  private static var side: RemoteFloat { 20 }
  private static let borderWidth = 2.0

  enum Cell: CaseIterable {
    case textWithNoColor, primaryText, secondaryText, adaptiveText
    case adaptiveBackground, adaptiveBorder, adaptiveCanvasFill, adaptiveView
    case adaptiveAmongFixedColors, sameAdaptiveColorTwice
    case emptyStack
    case fixedText, fixedBackground, fixedBorder, fixedCanvasFill, fixedView
    case variableText

    var needsAndroidXProfile: Bool {
      switch self {
      case .textWithNoColor, .primaryText, .secondaryText, .adaptiveText, .adaptiveBackground,
        .adaptiveBorder, .adaptiveCanvasFill, .adaptiveView, .adaptiveAmongFixedColors,
        .sameAdaptiveColorTwice:
        true
      case .emptyStack, .fixedText, .fixedBackground, .fixedBorder, .fixedCanvasFill, .fixedView,
        .variableText:
        false
      }
    }
  }

  private static func document(_ cell: Cell) -> RemoteDocument {
    RemoteDocument(width: 100, height: 100) {
      switch cell {
      case .textWithNoColor: RemoteText("Text")
      case .primaryText: RemoteText("Text").foregroundStyle(.primary)
      case .secondaryText: RemoteText("Text").foregroundStyle(.secondary)
      case .adaptiveText: RemoteText("Text").foregroundStyle(adaptive)
      case .adaptiveBackground: box().background(adaptive)
      case .adaptiveBorder: box().border(adaptive, width: borderWidth)
      case .adaptiveCanvasFill: canvas(filledWith: adaptive)
      case .adaptiveView: adaptive.frame(width: side, height: side)
      case .adaptiveAmongFixedColors:
        RemoteVStack {
          fixed.frame(width: side, height: side)
          adaptive.frame(width: side, height: side)
          fixed.frame(width: side, height: side)
        }
      case .sameAdaptiveColorTwice:
        RemoteVStack {
          adaptive.frame(width: side, height: side)
          adaptive.frame(width: side, height: side)
        }
      case .emptyStack: RemoteVStack {}
      case .fixedText: RemoteText("Text").foregroundStyle(fixed)
      case .fixedBackground: box().background(fixed)
      case .fixedBorder: box().border(fixed, width: borderWidth)
      case .fixedCanvasFill: canvas(filledWith: fixed)
      case .fixedView: fixed.frame(width: side, height: side)
      case .variableText: RemoteText("Text").foregroundStyle(tint)
      }
    }
  }

  /// A view with no colour of its own, so the modifier under test brings the only one.
  private static func box() -> some RemoteView {
    RemoteVStack {}.frame(width: side, height: side)
  }

  private static func canvas(filledWith color: RemoteColor) -> some RemoteView {
    RemoteCanvas { context, size in
      context.fill(.rect(size.bounds), with: color)
    }
    .frame(width: side, height: side)
  }

  private static func wire(_ cell: Cell) throws -> WireDocument {
    try WireDocument.load(from: document(cell).encode())
  }

  /// Keeps each cell honest: it has a `ColorTheme` exactly when it is listed as needing one.
  @Test(arguments: Cell.allCases)
  func colorThemeIsPresentOnlyInCellsThatNeedTheProfile(cell: Cell) throws {
    let document = try Self.wire(cell)

    let hasColorTheme = document.operations.contains {
      if case .colorTheme = $0 { true } else { false }
    }

    #expect(hasColorTheme == cell.needsAndroidXProfile)
  }

  @Test(arguments: Cell.allCases.filter(\.needsAndroidXProfile))
  func documentWithColorThemeDeclaresTheAndroidXProfileOnce(cell: Cell) throws {
    let document = try Self.wire(cell)

    let declared = document.properties.filter { Int($0.key) == Self.docProfilesKey }.map(\.value)

    #expect(declared == [.int(Int32(Self.androidXProfile))])
  }

  @Test(arguments: Cell.allCases.filter { !$0.needsAndroidXProfile })
  func documentWithoutColorThemeDeclaresNoProfile(cell: Cell) throws {
    let document = try Self.wire(cell)

    let declared = document.properties.filter { Int($0.key) == Self.docProfilesKey }.map(\.value)

    #expect(declared.isEmpty)
  }

  /// The profile is the only header difference a colour makes.
  @Test(arguments: Cell.allCases)
  func otherHeaderPropertiesMatchAnEmptyDocument(cell: Cell) throws {
    let empty = try Self.wire(.emptyStack).properties

    let others = try Self.wire(cell).properties.filter { Int($0.key) != Self.docProfilesKey }

    #expect(others.map(\.key) == empty.map(\.key))
    #expect(others.map(\.value) == empty.map(\.value))
  }
}
