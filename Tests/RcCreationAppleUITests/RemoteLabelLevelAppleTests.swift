import Foundation
import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A colour in each appearance, as ARGB.
private struct AppearanceARGB: Equatable {
  let light: UInt32
  let dark: UInt32
}

/// The public system greys, with UIKit's numbers for the colour of the same name.
private enum SystemLabel: CaseIterable {
  case label, secondaryLabel, tertiaryLabel, quaternaryLabel

  var color: RemoteColor {
    switch self {
    case .label: .label
    case .secondaryLabel: .secondaryLabel
    case .tertiaryLabel: .tertiaryLabel
    case .quaternaryLabel: .quaternaryLabel
    }
  }

  /// `3C3C43` and `EBEBF5` at 0.6, 0.3 and 0.18, the last 0.16 in the dark.
  var uiKitColor: AppearanceARGB {
    switch self {
    case .label: AppearanceARGB(light: 0xFF00_0000, dark: 0xFFFF_FFFF)
    case .secondaryLabel: AppearanceARGB(light: 0x993C_3C43, dark: 0x99EB_EBF5)
    case .tertiaryLabel: AppearanceARGB(light: 0x4D3C_3C43, dark: 0x4DEB_EBF5)
    case .quaternaryLabel: AppearanceARGB(light: 0x2E3C_3C43, dark: 0x29EB_EBF5)
    }
  }
}

/// White at main's share for a tertiary inside a set colour, 0.3.
private let tertiaryOfWhite = AppearanceARGB(light: 0x4DFF_FFFF, dark: 0x4DFF_FFFF)
/// Not a system colour, so it can only come from the tint set in the test.
private let tintRGB: UInt32 = 0x00FF00
private let opaqueTint = AppearanceARGB(light: 0xFF00_FF00, dark: 0xFF00_FF00)

private let documentSide = 100.0

/// An icon in a secondary at twice its opacity, set on the icon or on a stack around it.
private enum DoubleSecondaryIcon: CaseIterable {
  case setOnTheIcon, inherited

  /// `3C3C43` and `EBEBF5`, as an iPhone window shows it.
  static let grey = AppearanceARGB(light: 0xFF3C_3C43, dark: 0xFFEB_EBF5)
  /// 72, 72 and 80 of 255, and white: what the window shows inside a canvas.
  static let greyInACanvas = AppearanceARGB(light: 0xFF48_4850, dark: 0xFFFF_FFFF)

  private static let doubleOpacity = 2.0

  var document: RemoteDocument {
    let style = RemoteColor.secondary.opacity(Self.doubleOpacity)
    return RemoteDocument(width: documentSide, height: documentSide) {
      switch self {
      case .setOnTheIcon: RemoteIcon(.playFill).foregroundStyle(style)
      case .inherited: RemoteHStack { RemoteIcon(.playFill) }.foregroundStyle(style)
      }
    }
  }
}

private func borderlessButton(isDisabled: Bool) -> some RemoteView {
  RemoteButton("Text", action: .host(id: 1)).buttonStyle(.borderless).disabled(isDisabled)
}

/// A document whose bytes the levels leave as main writes them.
private enum UnchangedDocument: CaseIterable {
  case tertiaryTextInAnAccessoryWidget
  /// Main draws every disabled borderless button in its theme's tertiary label.
  case disabledBorderlessButtonInTertiary

  var encoded: Data {
    get throws {
      switch self {
      case .tertiaryTextInAnAccessoryWidget:
        try tertiaryTextWidget().encodedData()
      case .disabledBorderlessButtonInTertiary:
        try RemoteDocument(width: documentSide, height: documentSide) {
          borderlessButton(isDisabled: true).foregroundStyle(.tertiary)
        }.encodedData()
      }
    }
  }

  /// Recorded at 6757163a7.
  var mainBase64: String {
    switch self {
    case .tertiaryTextInAnAccessoryWidget:
      """
      AASMAAEAAAABAAAAAAAAAAMABQAEAAACBAAGAAQAAADkBAcABEBAAABmAAAAKgAAAARUZXh0UQAAACsA\
      AAAHQkwAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/////yv////7/////AAAAAQAAAAQ2AAAAAAAA\
      AAAAAAAAAAAAADcAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAA\
      AT+AAAA6AAAAAAAAAAAAAAAAAAAAAMn////90P////z/////AAAAKk3/////gAArAAAAAEPIAAD/////\
      AAAABQAAAAN/////yf////vW1tbW1g==
      """
    case .disabledBorderlessButtonInTertiary:
      """
      AASMAAEAAAABAAAAAAAAAAQABQAEAAAAZAAGAAQAAABkBAcABD+AAAAADgAEAAACAJYAAAAA////+wAA\
      ACqWAAAAAf////sAAAArZgAAACwAAAAEVGV4dMQAAAAtAAAAAAAAAABNPDxDTevr9VEAAAAuAAAAB0GI\
      AAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPI/////8r////+/////wAAAAIAAAAC+gAAAAAAAAAAAAAA\
      AAACAQDJ/////cr////8/////wAAAAIAAAACrsn////7rSgAAAAEAAAABAAAAAAAAAAIAAEADjMAAAAA\
      AAAAAP+AACr/gAArQSAAAEEgAACL1tD////6/////wAAACwAAAAt/4AALgAAAABDyAAA/////wABAAUA\
      AAADf////zoAAAAAQOAAAAAAAABA4AAAOgAAAAAAAAAAAAAAAAAAAADJ////+dbW1tbW1tY=
      """
    }
  }
}

private func tertiaryTextWidget() -> RemoteDocument {
  RemoteWidget(family: .accessoryRectangular) { RemoteText("Text").foregroundStyle(.tertiary) }
    .document
}

/// The hierarchical levels in the Apple components: icons, accessory widgets, borderless buttons.
@Suite struct RemoteLabelLevelAppleTests {
  @Test func anIconInTertiaryWithNothingSetIsTheTertiaryLabel() throws {
    let document = RemoteDocument(width: documentSide, height: documentSide) {
      RemoteIcon(.playFill).foregroundStyle(.tertiary)
    }

    let drawn = try drawnColor(document) { $0.commands.map(\.colorARGB) }

    #expect(drawn == SystemLabel.tertiaryLabel.uiKitColor)
  }

  @Test(arguments: DoubleSecondaryIcon.allCases)
  private func anIconAboveFullOpacityKeepsTheGrey(icon: DoubleSecondaryIcon) throws {
    let drawn = try drawnColor(icon.document) { $0.commands.map(\.colorARGB) }

    withKnownIssue("An icon is drawn through a canvas, whose channels go on above full opacity") {
      #expect(drawn == DoubleSecondaryIcon.grey)
    } matching: { _ in
      drawn == DoubleSecondaryIcon.greyInACanvas
    }
  }

  @Test(arguments: SystemLabel.allCases)
  private func aSystemLabelColorIsUIKitsOfTheSameName(label: SystemLabel) throws {
    let document = RemoteDocument(width: documentSide, height: documentSide) {
      RemoteText("Text").foregroundStyle(label.color)
    }

    let drawn = try drawnColor(document, textColors)

    #expect(drawn == label.uiKitColor)
  }

  @Test func aLevelAndTheSystemLabelOfItsColorShareOneColorTheme() throws {
    let document = RemoteDocument(width: documentSide, height: documentSide) {
      RemoteVStack {
        RemoteText("Level").foregroundStyle(.secondary)
        RemoteText("System label").foregroundStyle(.secondaryLabel)
      }
    }

    let colorThemes = try WireDocument.load(from: document.encode()).operations.filter {
      $0.opCode == .colorTheme
    }

    #expect(colorThemes.count == 1)
  }

  @Test func aLevelInAnAccessoryWidgetIsAShareOfItsWhite() throws {
    let drawn = try drawnColor(tertiaryTextWidget(), textColors)

    #expect(drawn == tertiaryOfWhite)
  }

  @Test func anEnabledBorderlessButtonWithNothingAroundDrawsTheTint() throws {
    let document = RemoteDocument(width: documentSide, height: documentSide) {
      borderlessButton(isDisabled: false).tint(.hex(tintRGB))
    }

    let drawn = try drawnColor(document, textColors)

    #expect(drawn == opaqueTint)
  }

  @Test(arguments: UnchangedDocument.allCases)
  private func aDocumentTheLevelsLeaveAloneEncodesAsOnMain(document: UnchangedDocument) throws {
    let encoded = try document.encoded

    #expect(encoded.base64EncodedString() == document.mainBase64)
  }

  private func textColors(_ node: NativeSwiftNodeSnapshot) -> [UInt32] {
    [node.text?.colorARGB].compactMap { $0 }
  }

  /// The one colour `colors` finds in the document's nodes, in each appearance.
  private func drawnColor(
    _ document: RemoteDocument, _ colors: (NativeSwiftNodeSnapshot) -> [UInt32]
  ) throws -> AppearanceARGB {
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    func onlyColor(in theme: Int) throws -> UInt32 {
      session.setRequestedTheme(theme)
      let drawn = try flatten(session.snapshot().root).flatMap(colors)
      try #require(drawn.count == 1)
      return try #require(drawn.first)
    }
    return try AppearanceARGB(
      light: onlyColor(in: NativeSwiftTheme.light), dark: onlyColor(in: NativeSwiftTheme.dark))
  }

  private func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(flatten)
  }
}
