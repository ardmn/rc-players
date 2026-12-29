import RcCreation
import Testing

/// A value set on a spacer changes no layout, as SwiftUI's `environment(_:_:)`: the stack shares
/// its room as with the bare spacer.
@Suite struct RemoteEnvironmentSpacerTests {
  private static let documentSide = 100.0

  @Test func aSpacerWithASettingSharesTheRowsRoom() throws {
    let bareSpacers = RemoteHStack {
      RemoteSpacer()
      RemoteColor.red.frame(width: 20)
      RemoteSpacer()
    }
    let spacerWithASetting = RemoteHStack {
      RemoteSpacer().environment(\.tint, .blue)
      RemoteColor.red.frame(width: 20)
      RemoteSpacer()
    }

    #expect(try Self.encoded(spacerWithASetting) == Self.encoded(bareSpacers))
  }

  private static func encoded(_ content: some RemoteView) throws -> [UInt8] {
    try Array(
      RemoteDocument(width: documentSide, height: documentSide) { content }.encodedData())
  }
}
