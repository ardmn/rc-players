import Foundation
import Testing

/// Pinned documents of the control suites.
enum PlayedControls {
  /// The bytes of a document pinned as line-wrapped base64.
  static func bytes(ofBase64 base64: String) throws -> Data {
    try #require(Data(base64Encoded: base64, options: .ignoreUnknownCharacters))
  }
}
