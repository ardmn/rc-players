import Foundation
import RcPlayerAppleFonts
import Testing

@Suite struct NativeAppleFontCompatibilityTests {
  @Test func standardModeDoesNotSubstituteAndroidOrGoogleFamilies() {
    for family in [
      "Roboto", "Roboto Flex", "Roboto Mono", "Roboto Serif",
      "Google Sans", "Google Sans Flex", "GoogleSansFlex", "google:Google Sans Flex",
    ] {
      #expect(
        RemoteComposeAppleFontSubstitution.systemDesign(for: family, compatibility: .standard)
          == nil)
    }
  }

  @Test func appleSystemSubstitutionsMapRobotoAndGoogleSansFamilies() {
    for family in ["Roboto", "Roboto Flex", "google:Roboto", "Roboto Condensed", "Noto Sans"] {
      #expect(
        RemoteComposeAppleFontSubstitution.systemDesign(
          for: family, compatibility: .appleSystemSubstitutions) == .default)
    }

    for family in [
      "Google Sans", "GoogleSans", "Google Sans Flex", "GoogleSansFlex",
      "google:Google Sans Flex", "google:GoogleSansFlex", "Google Sans Text",
      "Google Sans Display", "Product Sans",
    ] {
      #expect(
        RemoteComposeAppleFontSubstitution.systemDesign(
          for: family, compatibility: .appleSystemSubstitutions) == .rounded)
    }

    for family in ["Roboto Serif", "Roboto Slab", "Noto Serif", "google:Roboto Serif"] {
      #expect(
        RemoteComposeAppleFontSubstitution.systemDesign(
          for: family, compatibility: .appleSystemSubstitutions) == .serif)
    }

    for family in ["Roboto Mono", "Google Sans Mono", "JetBrains Mono", "google:Roboto Mono"] {
      #expect(
        RemoteComposeAppleFontSubstitution.systemDesign(
          for: family, compatibility: .appleSystemSubstitutions) == .monospaced)
    }

    #expect(
      RemoteComposeAppleFontSubstitution.systemDesign(
        for: "SomeUnknownCustomFont", compatibility: .appleSystemSubstitutions) == nil)
    #expect(
      RemoteComposeAppleFontSubstitution.systemDesign(
        for: nil, compatibility: .appleSystemSubstitutions) == nil)
  }
}
