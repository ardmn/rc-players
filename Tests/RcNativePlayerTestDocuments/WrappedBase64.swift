import Foundation
import Testing

/// Decodes the pinned main documents, which the suites store as line-wrapped base64.
public enum WrappedBase64 {
  /// The bytes `base64` encodes, ignoring its line breaks.
  public static func bytes(ofBase64 base64: String) throws -> Data {
    try #require(Data(base64Encoded: base64, options: .ignoreUnknownCharacters))
  }
}
