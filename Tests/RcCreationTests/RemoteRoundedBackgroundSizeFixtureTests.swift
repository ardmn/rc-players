import Foundation
import Testing

@testable import RcCreation

/// The document `RccreationRoundedBackgroundTest` (rc-player/compat-tests) paints in AndroidX.
@Suite struct RemoteRoundedBackgroundSizeFixtureTests {
  private static let fixturePath =
    "rc-player/compat-tests/src/test/resources/rccreation-rounded-background.rc"

  private static let documentSide = 100.0
  private static let frameWidth: RemoteFloat = 24
  private static let frameHeight: RemoteFloat = 40
  private static let paddingLength: RemoteFloat = 3
  private static let cornerRadius = 5.0
  // Fixed colours: an adaptive one writes `ColorTheme`, which AndroidX refuses without a profile.
  private static let fillColor = RemoteColor.hex(0x336699)  // lint-ok: any fixed colour
  private static let backgroundColor = RemoteColor.hex(0xCC3300)  // lint-ok: any other one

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
    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()

    let written = try document.encodedData()

    let fixture = try Data(contentsOf: repository.appendingPathComponent(Self.fixturePath))
    #expect(written == fixture)
  }
}
