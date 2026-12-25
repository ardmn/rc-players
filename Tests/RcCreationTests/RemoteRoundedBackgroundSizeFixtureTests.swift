import Foundation
import Testing

@testable import RcCreation

/// The documents `RccreationRoundedBackgroundTest` (rc-player/compat-tests) paints in AndroidX.
@Suite struct RemoteRoundedBackgroundSizeFixtureTests {
  private static let fixtureDirectory = "rc-player/compat-tests/src/test/resources"
  private static let appKitFixtureDirectory = "Tests/RcNativePlayerUIKitTests/Fixtures"

  private static let documentSide = 100.0
  private static let frameWidth: RemoteFloat = 24
  private static let frameHeight: RemoteFloat = 40
  private static let paddingLength: RemoteFloat = 3
  private static let cornerRadius = 5.0
  private static let borderWidth = 2.0
  private static let cardWidth: RemoteFloat = 30
  private static let cardHeight: RemoteFloat = 50
  private static let outerWidth: RemoteFloat = 100
  private static let outerPadding: RemoteFloat = 4
  // Fixed colours: an adaptive one writes `ColorTheme`, which AndroidX refuses without a profile.
  private static let fillColor = RemoteColor.hex(0x336699)  // lint-ok: any fixed colour
  private static let backgroundColor = RemoteColor.hex(0xCC3300)  // lint-ok: any other one
  private static let borderColor = RemoteColor.hex(0x00AA44)  // lint-ok: a third one

  @Test func theWriterStillProducesTheDocumentAndroidXReads() throws {
    let shape = RemoteRoundedRectangle(cornerRadius: Self.cornerRadius)
    let view = Self.fillColor
    let document = RemoteDocument(
      width: Self.documentSide, height: Self.documentSide, displayScale: 1
    ) {
      RemoteHStack(spacing: 0) {
        view.frame(width: Self.frameWidth, height: Self.frameHeight)
          .background(Self.backgroundColor, in: shape)
        view.frame(width: Self.frameWidth, height: Self.frameHeight)
          .padding(Self.paddingLength)
          .background(Self.backgroundColor, in: shape)
        view.padding(Self.paddingLength)
          .frame(width: Self.frameWidth, height: Self.frameHeight)
          .background(Self.backgroundColor, in: shape)
      }
    }
    try Self.expect(document, equals: "rccreation-rounded-background.rc")
  }

  @Test func theWriterStillProducesTheBorderDocumentAndroidXReads() throws {
    let document = Self.document {
      RemoteZStack {}
        .frame(width: Self.frameWidth, height: Self.frameHeight)
        .background(Self.backgroundColor, in: Self.shape)
        .border(Self.borderColor, width: Self.borderWidth, cornerRadius: Self.cornerRadius)
    }

    try Self.expect(document, equals: "rccreation-rounded-background-border.rc")
  }

  /// A style as `RemoteButtonStyle`'s documentation writes one.
  private struct Pill: RemoteButtonStyle {
    func makeBody(configuration: Configuration) -> some RemoteView {
      configuration.label.background(backgroundColor, in: shape)
    }
  }

  @Test func theWriterStillProducesTheBorderedButtonDocumentAndroidXReads() throws {
    let document = Self.document {
      RemoteButton(action: .host(id: 1)) {
        RemoteZStack {}.frame(width: Self.frameWidth, height: Self.frameHeight)
      }
      .buttonStyle(Pill())
      .border(Self.borderColor, width: Self.borderWidth, cornerRadius: Self.cornerRadius)
    }

    try Self.expect(document, equals: "rccreation-rounded-background-button.rc")
  }

  @Test func theWriterStillProducesTheHostWidthDocumentAndroidXReads() throws {
    let side = RemoteVariable("side", default: 24.0)
    let document = Self.document {
      Self.fillColor
        .frame(width: RemoteFloat(side), height: Self.frameHeight)
        .background(Self.backgroundColor, in: Self.shape)
    }

    try Self.expect(document, equals: "rccreation-rounded-background-host-width.rc")
  }

  @Test func theWriterStillProducesTheFillingDocumentAndroidXReads() throws {
    let document = Self.document {
      Self.fillColor
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.backgroundColor, in: Self.shape)
    }

    try Self.expect(document, equals: "rccreation-rounded-background-fill.rc")
  }

  /// What can follow a border that has to stay around its content.
  enum AfterBorder: String, CaseIterable {
    case width, maxWidth, weight, padding
  }

  @Test(arguments: AfterBorder.allCases)
  func theWriterStillProducesTheDocumentAppKitPlaces(after: AfterBorder) throws {
    let card = Self.fillColor
      .frame(width: Self.cardWidth, height: Self.cardHeight)
      .background(Self.backgroundColor, in: Self.shape)
      .border(Self.borderColor, width: Self.borderWidth)
    let document = Self.document {
      switch after {
      case .width: card.frame(width: Self.outerWidth)
      case .maxWidth: card.frame(maxWidth: .infinity)
      case .weight: RemoteHStack { card.flexWeight(1) }
      case .padding: card.padding(Self.outerPadding)
      }
    }

    try Self.expect(
      document, equals: "rccreation-border-then-\(after.rawValue).rc",
      in: Self.appKitFixtureDirectory)
  }

  private static var shape: RemoteRoundedRectangle { .roundedRectangle(cornerRadius: cornerRadius) }

  private static func document(
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) -> RemoteDocument {
    RemoteDocument(width: documentSide, height: documentSide, displayScale: 1, content: content)
  }

  private static func expect(
    _ document: RemoteDocument, equals name: String, in directory: String = fixtureDirectory
  ) throws {
    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()

    let written = try document.encodedData()

    let fixture = try Data(
      contentsOf: repository.appendingPathComponent(directory).appendingPathComponent(name))
    #expect(written == fixture)
  }
}
