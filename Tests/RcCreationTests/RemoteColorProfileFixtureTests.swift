import Foundation
import Testing

@testable import RcCreation

/// The document `RccreationDefaultColourTest` opens with AndroidX, kept equal to what the writer
/// writes. `RC_WRITE_FIXTURES=1` rewrites it after an intended wire change.
@Suite struct RemoteColorProfileFixtureTests {
  private static let fixture = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("rc-player/compat-tests/src/test/resources")
    .appendingPathComponent("rccreation-default-colour.rc")

  @Test func defaultColourFixtureIsWhatTheWriterWrites() throws {
    let document = RemoteDocument(width: 100, height: 100, displayScale: 1) {
      RemoteVStack {
        RemoteText("Default")
        RemoteColor.adaptive(light: .hex(0x336699), dark: .hex(0xFFCC00))
          .frame(width: 30, height: 20)
      }
    }

    let written = try document.encodedData()
    if ProcessInfo.processInfo.environment["RC_WRITE_FIXTURES"] == "1" {
      try FileManager.default.createDirectory(
        at: Self.fixture.deletingLastPathComponent(), withIntermediateDirectories: true)
      try written.write(to: Self.fixture)
    }

    #expect(try Data(contentsOf: Self.fixture) == written)
  }
}
