import Foundation
import Testing

@testable import RcCreation

/// The documents `RccreationRoundedBackgroundTest` (rc-player/compat-tests) paints in AndroidX.
@Suite struct RemoteRoundedBackgroundSizeFixtureTests {
  private static let fixtureDirectory = "rc-player/compat-tests/src/test/resources"

  private static let documentSide = 100.0
  private static let frameWidth: RemoteFloat = 24
  private static let frameHeight: RemoteFloat = 40
  private static let paddingLength: RemoteFloat = 3
  private static let cornerRadius = 5.0
  private static let borderWidth = 2.0
  // Fixed colours: an adaptive one writes `ColorTheme`, which AndroidX refuses without a profile.
  private static let fillColor = RemoteColor.hex(0x336699)  // lint-ok: any fixed colour
  private static let backgroundColor = RemoteColor.hex(0xCC3300)  // lint-ok: any other one
  private static let borderColor = RemoteColor.hex(0x00AA44)  // lint-ok: a third one

  @Test func theWriterStillProducesTheDocumentAndroidXReads() throws {
    let shape = RemoteShape.roundedRectangle(cornerRadius: Self.cornerRadius)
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

  private static var shape: RemoteShape { .roundedRectangle(cornerRadius: cornerRadius) }

  private static func document(
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) -> RemoteDocument {
    RemoteDocument(width: documentSide, height: documentSide, displayScale: 1, content: content)
  }

  private static func expect(_ document: RemoteDocument, equals name: String) throws {
    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()

    let written = try document.encodedData()

    let fixture = try Data(
      contentsOf: repository.appendingPathComponent(fixtureDirectory).appendingPathComponent(name))
    #expect(written == fixture)
  }
}
