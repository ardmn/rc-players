import Foundation

/// Decodes the pinned main documents, which the suites store as line-wrapped base64.
public enum WrappedBase64 {
  /// Thrown for text that is not base64 once its line breaks are removed.
  public struct NotBase64: Error {}

  /// The bytes `base64` encodes once its line breaks are removed; any other character outside the
  /// RFC 4648 alphabet throws ``NotBase64``.
  public static func bytes(ofBase64 base64: String) throws -> Data {
    let unwrapped = base64.filter { !$0.isNewline }
    guard let bytes = Data(base64Encoded: unwrapped) else { throw NotBase64() }

    return bytes
  }
}
