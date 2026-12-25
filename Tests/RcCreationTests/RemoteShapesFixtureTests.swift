import Foundation
import Testing

@testable import RcCreation

/// The document `RccreationShapesTest` (rc-player/compat-tests) paints in AndroidX.
@Suite struct RemoteShapesFixtureTests {
  private static let fixturePath = "rc-player/compat-tests/src/test/resources/rccreation-shapes.rc"

  private static let documentSide = 100.0
  private static let width: RemoteFloat = 30
  private static let height: RemoteFloat = 20
  // Another size than the rest, so that the capsule's radius can come from its own size only.
  private static let capsuleWidth: RemoteFloat = 40
  private static let capsuleHeight: RemoteFloat = 16
  private static let cornerRadius = 6.0
  // Fixed colours: an adaptive one writes `ColorTheme`, which AndroidX refuses without a profile.
  private static let color = RemoteColor.hex(0x336699)  // lint-ok: any fixed colour

  @Test func theWriterStillProducesTheDocumentAndroidXReads() throws {
    let document = RemoteDocument(
      width: Self.documentSide, height: Self.documentSide, displayScale: 1
    ) {
      RemoteVStack {
        RemoteRectangle().fill(Self.color).frame(width: Self.width, height: Self.height)
        RemoteRoundedRectangle(cornerRadius: Self.cornerRadius).fill(Self.color)
          .frame(width: Self.width, height: Self.height)
        RemoteCircle().fill(Self.color).frame(width: Self.width, height: Self.height)
        RemoteCapsule().fill(Self.color)
          .frame(width: Self.capsuleWidth, height: Self.capsuleHeight)
      }
    }
    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()

    let written = try document.encodedData()

    let fixture = try Data(contentsOf: repository.appendingPathComponent(Self.fixturePath))
    #expect(written == fixture)
  }
}
