import Foundation

/// Controls how Android and Google font family names map to Apple system font designs when no
/// bundled or downloaded face is registered for the family.
public enum RemoteComposeAppleFontCompatibility: Hashable, Sendable {
  /// Only standard generic families (`sans-serif`, `serif`, `monospace`) and explicit `apple:`
  /// families are resolved; unrecognized families fall back to the default system sans-serif.
  case standard
  /// Maps common Android and Google font families (such as `Roboto`, `Roboto Serif`, `Roboto Mono`,
  /// `Google Sans`, `Google Sans Flex`, `Google Sans Mono`, and `Noto Serif`, with or without a
  /// `google:` prefix) to matching Apple system font designs (`SF Pro`, `SF Pro Rounded`,
  /// `New York`, `SF Mono`).
  ///
  /// Any font registered via `downloadableFontResolver` (bundled or downloaded) still takes
  /// precedence over these substitutions.
  case appleSystemSubstitutions
}

/// The Apple system font design selected for a document font family.
public enum RemoteComposeAppleSystemFontDesign: Hashable, Sendable {
  case `default`
  case rounded
  case serif
  case monospaced
}

/// Resolves Android and Google font family names to Apple system font designs when
/// ``RemoteComposeAppleFontCompatibility/appleSystemSubstitutions`` is enabled.
public enum RemoteComposeAppleFontSubstitution {
  /// Returns the Apple system font design that best approximates `familyName`, or `nil` when
  /// `compatibility` is ``RemoteComposeAppleFontCompatibility/standard`` or `familyName` has no
  /// compatibility mapping.
  public static func systemDesign(
    for familyName: String?,
    compatibility: RemoteComposeAppleFontCompatibility
  ) -> RemoteComposeAppleSystemFontDesign? {
    guard compatibility == .appleSystemSubstitutions, let raw = familyName else { return nil }
    let normalized = normalize(raw)
    guard !normalized.isEmpty else { return nil }

    switch normalized {
    case "robotomono", "googlesansmono", "notosansmono", "droidsansmono", "jetbrainsmono",
      "ubuntumono", "firamono", "firacode", "sourcecodepro", "inconsolata":
      return .monospaced
    case "robotoserif", "robotoslab", "notoserif", "droidserif", "merriweather",
      "playfairdisplay", "lora", "ptserif", "sourceserif4", "sourceserifpro":
      return .serif
    case "googlesans", "googlesansflex", "googlesanstext", "googlesansdisplay", "productsans",
      "nunito", "nunitosans", "quicksand", "rubik", "varelaround":
      return .rounded
    case "roboto", "robotoflex", "robotocondensed", "notosans", "droidsans", "inter", "opensans",
      "lato", "montserrat", "poppins", "sourcesans3", "sourcesanspro":
      return .default
    default:
      return nil
    }
  }

  private static func normalize(_ raw: String) -> String {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.lowercased().hasPrefix("google:") {
      trimmed = String(trimmed.dropFirst("google:".count))
    }
    return String(
      trimmed.lowercased().unicodeScalars.filter {
        !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "-" && $0 != "_"
      })
  }
}
