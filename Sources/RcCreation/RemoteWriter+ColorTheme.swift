import RcWireOperations

extension RemoteWriter {
  /// A colour theme's light and dark ARGB words.
  struct ColorThemeKey: Hashable {
    let light: Int32
    let dark: Int32
  }

  /// The id of the colour theme of `light` and `dark`, declared once for the words they become.
  func colorThemeID(light: RemoteColorValue, dark: RemoteColorValue) -> Int32 {
    let key = ColorThemeKey(light: light.argb, dark: dark.argb)
    if let writtenID = colorThemeIDs[key] { return writtenID }
    let colorID = newDataID()
    // No colour group and no index into one: the player takes the fallback for its
    // appearance, as `GenerateBaselineFixture` writes a themed colour.
    declare(
      .colorTheme(
        ColorTheme(
          id: colorID, groupId: 0, lightModeIndex: 0, darkModeIndex: 0,
          lightModeFallback: key.light, darkModeFallback: key.dark)))
    colorThemeIDs[key] = colorID
    return colorID
  }
}
