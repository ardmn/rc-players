/// One text in two Unicode forms: equal by canonical equivalence (Swift's `==`), different by code
/// units (Kotlin's `String.equals`).
public enum UnicodeTestStrings {
  /// U+00E9.
  public static let composedEAcute = "\u{E9}"
  /// U+0065 U+0301.
  public static let decomposedEAcute = "e\u{301}"
}
