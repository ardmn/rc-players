import Foundation

/// The repository's other sources, read by the parity tests that hold a Swift constant to a
/// platform the Swift core does not link (the Kotlin player, the vendored AndroidX port).
enum RepositorySource {
  static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  /// The text of the file at `path`, relative to the repository root.
  static func text(_ path: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
  }

  /// The integer literal `pattern`'s single capture group matches in `source`, digit separators
  /// removed; nil when nothing matches.
  static func integer(in source: String, matching pattern: String) throws -> Int? {
    let regex = try NSRegularExpression(pattern: pattern)
    let range = NSRange(source.startIndex..., in: source)
    guard let match = regex.firstMatch(in: source, range: range),
      let literal = Range(match.range(at: 1), in: source)
    else { return nil }
    return Int(source[literal].replacingOccurrences(of: "_", with: ""))
  }
}
