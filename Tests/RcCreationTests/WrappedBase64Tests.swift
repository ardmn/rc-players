import Foundation
import RcNativePlayerTestDocuments
import Testing

/// Pinned main documents decode strictly: corrupt bytes must fail, not be skipped.
@Suite struct WrappedBase64Tests {
  private static let wrapped = "AAEC\nAwQF"

  @Test func lineBreaksAreIgnored() throws {
    #expect(try WrappedBase64.bytes(ofBase64: Self.wrapped) == Data([0, 1, 2, 3, 4, 5]))
  }

  @Test func aCharacterOutsideTheAlphabetFailsTheDecode() {
    #expect(throws: WrappedBase64.NotBase64.self) {
      try WrappedBase64.bytes(ofBase64: "AAEC\nAw!QF")
    }
  }
}
