import Foundation
import Testing

@testable import RcCreation

/// The document `RccreationPaddedCanvasTest` (rc-player/compat-tests) lays out in AndroidX.
@Suite struct RemoteCanvasSizeFixtureTests {
  private static let fixturePath =
    "rc-player/compat-tests/src/test/resources/rccreation-padded-canvas.rc"

  private static let documentSide = 100.0
  private static let frameWidth: RemoteFloat = 24
  private static let frameHeight: RemoteFloat = 40
  private static let paddingLength: RemoteFloat = 3
  private static let markRadius: RemoteFloat = 4
  // Fixed colours: an adaptive one writes `ColorTheme`, which AndroidX refuses without a profile.
  private static let fillColor = RemoteColor.hex(0x336699)  // lint-ok: any fixed colour
  private static let markColor = RemoteColor.hex(0xCC3300)  // lint-ok: any other one

  @Test func theWriterStillProducesTheDocumentAndroidXReads() throws {
    let document = RemoteDocument(
      width: Self.documentSide, height: Self.documentSide, displayScale: 1
    ) {
      RemoteCanvas { context, size in
        context.fill(.rect(size.bounds), with: Self.fillColor)
        context.fill(.circle(center: size.center, radius: Self.markRadius), with: Self.markColor)
      }
      .padding(Self.paddingLength)
      .frame(width: Self.frameWidth, height: Self.frameHeight)
    }
    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()

    let written = try document.encodedData()

    let fixture = try Data(contentsOf: repository.appendingPathComponent(Self.fixturePath))
    #expect(written == fixture)
  }
}
