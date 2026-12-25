import RcCreation
import Testing

/// A client fades a colour where it is used, with nothing to unwrap.
@Suite struct RemoteColorOpacityClientTests {
  @Test func aFadedColorIsPassedStraightToAModifier() throws {
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteVStack {
        RemoteText("Note").foregroundStyle(.white.opacity(0.7))  // lint-ok: any fraction
        RemoteText("Note").background(.blue.opacity(0.5))
      }
    }

    #expect(!(try document.encodedData()).isEmpty)
  }
}
