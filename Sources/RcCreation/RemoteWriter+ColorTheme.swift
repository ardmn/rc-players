import RcWireOperations

extension RemoteWriter {
  /// A label colour as it is written: how far below the label, and how faded.
  struct LabelColorKey: Hashable {
    let rank: Int
    let opacity: Double
  }

  /// The id of `level` as a part of `drawing`.
  func labelColorID(
    _ level: RemoteColor.LabelLevel, in drawing: RemoteCanvas.Drawing
  ) -> Int32 {
    // A canvas above full opacity and a gauge have paints of their own.
    guard drawing == .component || drawing == .canvas && level.opacity <= 1 else {
      let paint = RemoteColor.paint(level, in: drawing)
      return adaptiveColorID(light: paint.light, dark: paint.dark)
    }
    let key = LabelColorKey(rank: level.rank, opacity: level.opacity)
    if let writtenID = labelColorIDs[key] { return writtenID }
    let grey = RemoteColor.paint(level, in: drawing)
    let colorID = adaptiveColorID(light: grey.light, dark: grey.dark)
    labelColorIDs[key] = colorID
    return colorID
  }

  func adaptiveColorID(light: RemoteColorValue, dark: RemoteColorValue) -> Int32 {
    let storage = RemoteColor.Storage.adaptive(light: light, dark: dark)
    if let writtenID = colorIDs[storage] { return writtenID }
    let colorID = newDataID()
    // No colour group and no index into one: the player takes the fallback for its
    // appearance, as `GenerateBaselineFixture` writes a themed colour.
    declare(
      .colorTheme(
        ColorTheme(
          id: colorID, groupId: 0, lightModeIndex: 0, darkModeIndex: 0,
          lightModeFallback: light.argb, darkModeFallback: dark.argb)))
    colorIDs[storage] = colorID
    return colorID
  }
}
