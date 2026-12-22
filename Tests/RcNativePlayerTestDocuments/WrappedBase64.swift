import Foundation
import Testing

/// Decodes the pinned main documents, which the suites store as line-wrapped base64.
public enum WrappedBase64 {
  /// The bytes `base64` encodes once its line breaks are removed; any other character outside the
  /// RFC 4648 alphabet fails the decode.
  public static func bytes(ofBase64 base64: String) throws -> Data {
    let unwrapped = base64.filter { !$0.isNewline }
    return try #require(Data(base64Encoded: unwrapped))
  }
}
