import Foundation
import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

private let fixedRGB: UInt32 = 0x123456

private enum Role: CaseIterable, Sendable {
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

private struct UntintedCell: Sendable, CustomTestStringConvertible {
  let role: Role
  let size: RemoteControlSize

  var testDescription: String { "\(role) \(size)" }

  static let all = Role.allCases.flatMap { role in
    [RemoteControlSize.mini, .small, .regular, .large].map { Self(role: role, size: $0) }
  }
}

private struct DisabledCell: Sendable, CustomTestStringConvertible {
  enum Tint: CaseIterable, Sendable {
    case hex, systemBlue, translucent, secondary, hostVariable

    var color: RemoteColor {
      switch self {
      case .hex: .hex(fixedRGB)
      case .systemBlue: .blue
      case .translucent: .hex(fixedRGB, opacity: 0.5)
      case .secondary: .secondary
      case .hostVariable:
        RemoteColor(RemoteVariable("accent", default: RemoteColorValue.hex(fixedRGB)))
      }
    }
  }

  let role: Role
  let tint: Tint?
  let isProminent: Bool

  var testDescription: String {
    "\(isProminent ? "prominent" : "bordered") \(role) \(tint.map { "\($0)" } ?? "untinted")"
  }

  static let all = Role.allCases.flatMap { role in
    ([nil] + Tint.allCases).flatMap { tint in
      [false, true].map { Self(role: role, tint: tint, isProminent: $0) }
    }
  }
}

/// With no tint around it a bordered button is grey and its label has the role's colour; disabled,
/// it is that grey whatever its tint.
@Suite struct RemoteUntintedButtonFillTests {
  @RemoteViewBuilder private func disabledButton(_ cell: DisabledCell) -> some RemoteView {
    if cell.isProminent {
      cell.role.button.buttonStyle(.borderedProminent).disabled()
    } else {
      cell.role.button.buttonStyle(.bordered).disabled()
    }
  }

  @Test(arguments: UntintedCell.all, DocumentAppearance.allCases)
  private func anUntintedButtonIsGrey(cell: UntintedCell, appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      cell.role.button.buttonStyle(.bordered).controlSize(cell.size)
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
    #expect(drawn.labels == [ButtonPalette.opaque(appearance.pick(cell.role.rgb))])
  }

  @Test(arguments: Role.allCases, DocumentAppearance.allCases)
  private func aForegroundStyleLeavesTheGreyFill(
    role: Role, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { role.button.buttonStyle(.bordered) }.foregroundStyle(.green)
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
  }

  @Test(arguments: DisabledCell.all, DocumentAppearance.allCases)
  private func aDisabledButtonIsGrey(cell: DisabledCell, appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      if let tint = cell.tint {
        disabledButton(cell).tint(tint.color)
      } else {
        disabledButton(cell)
      }
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aReaderStillSeesTheDefaultBlueTint(appearance: DocumentAppearance) throws {
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteEnvironmentReader { environment in
        environment.tint.frame(width: 10, height: 10)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    session.setRequestedTheme(appearance.theme)

    let backgrounds = try session.snapshot().root.shownNodes.compactMap(\.backgroundARGB)

    #expect(backgrounds == [ButtonPalette.opaque(appearance.pick(ButtonPalette.blue))])
  }

  @Test(arguments: Role.allCases, DocumentAppearance.allCases)
  private func anUntintedBorderlessButtonKeepsItsColors(
    role: Role, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) { role.button.buttonStyle(.borderless) }

    #expect(drawn.fills.isEmpty)
    #expect(drawn.labels == [ButtonPalette.opaque(appearance.pick(role.rgb))])
  }

  @Test(arguments: Role.allCases, DocumentAppearance.allCases)
  private func anUntintedProminentButtonKeepsItsColors(
    role: Role, appearance: DocumentAppearance
  ) throws {
    let whiteRGB: UInt32 = 0xFFFFFF

    let drawn = try DrawnButtonColors(in: appearance) {
      role.button.buttonStyle(.borderedProminent)
    }

    #expect(drawn.fills == [ButtonPalette.opaque(appearance.pick(role.rgb))])
    #expect(drawn.labels == [ButtonPalette.opaque(whiteRGB)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func tintedButtonsOfTheOtherStylesKeepTheirFill(appearance: DocumentAppearance) throws {
    let tint = RemoteColor.hex(fixedRGB)
    let button = Role.none.button

    let prominent = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.borderedProminent).tint(tint)
    }
    let borderless = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.borderless).tint(tint)
    }
    let plain = try DrawnButtonColors(in: appearance) { button.buttonStyle(.plain).tint(tint) }

    #expect(prominent.fills == [ButtonPalette.opaque(fixedRGB)])
    #expect(borderless.fills.isEmpty)
    #expect(plain.fills.isEmpty)
  }

  /// The document main a4d7ce6d1 writes for ``lockScreenWidget``; SwiftUI was not measured.
  private static let mainLockScreenWidgetBase64 = """
    AASMAAEAAAABAAAAAAAAAAMABQAEAAACBAAGAAQAAADkBAcABEBAAABmAAAAKgAAAAJnb5YAAAAA////+QAAACuWAAAA
    Af////kAAAAsZgAAAC0AAAACR29RAAAALgAAAAdCTAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADyP/////K/////v//
    //8AAAABAAAABDYAAAAAAAAAAAAAAAAAAAAANwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAB
    P4AAAEMAAAABP4AAADoAAAAAAAAAAAAAAAAAAAAAyf////3K/////P////8AAAACAAAAAjvSAAAAKv//////////1voA
    AAAAAAAAAAAAAAAAAgEByf////vK////+v////8AAAACAAAAAq7J////+a0oAAAABAAAAAQm////AAAACAABAA4zAAAA
    AAAAAAD/gAAr/4AALEHwAABB8AAAi9bQ////+P////8AAAAt//////+AAC4AAAAAQ8gAAP////8AAAAFAAAAA3////86
    AAAAAEGoAAAAAAAAQagAADpCKAAAAAAAAEIoAAAAAAAAyf////fW1tbW1tbW1tY=
    """

  private static let lockScreenWidget = RemoteWidget(family: .accessoryRectangular) {
    RemoteButton("Go", action: .host("go")).buttonStyle(.bordered)
  }

  @Test func aLockScreenWidgetsButtonIsWrittenAsOnMain() throws {
    let expected = try #require(
      Data(base64Encoded: Self.mainLockScreenWidgetBase64, options: .ignoreUnknownCharacters))

    #expect(try Self.lockScreenWidget.document.encodedData() == expected)
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aLockScreenWidgetsButtonIsFilledAsOnMain(appearance: DocumentAppearance) throws {
    /// White at 15 %, printed by main a4d7ce6d1.
    let mainFill: UInt32 = 0x26FF_FFFF

    let drawn = try DrawnButtonColors(of: Self.lockScreenWidget.document, in: appearance)

    #expect(drawn.fills == [mainFill])
  }

  /// Every fill of a widget on the Lock Screen is of white: ``RemoteAppleTheme/vibrant``.
  @Test(arguments: DocumentAppearance.allCases)
  private func aDisabledButtonOfALockScreenWidgetIsWhite(appearance: DocumentAppearance) throws {
    let whiteAt15Percent: UInt32 = 0x26FF_FFFF
    let widget = RemoteWidget(family: .accessoryRectangular) {
      RemoteButton("Go", action: .host("go")).buttonStyle(.bordered).disabled()
    }

    let drawn = try DrawnButtonColors(of: widget.document, in: appearance)

    #expect(drawn.fills == [whiteAt15Percent])
  }
}
