# Whole-label images on Wear

Pixel Watch 4, API 37, renderer 1.6.5.46.982310602, Glance Wear 1.0.0-alpha25 and Remote Compose 1.0.0-alpha26. The carousel requested a tile compatibility container. The labels “States” and “Disabled” identify the two test services.

Both services capture a centered white single-line time range at 17 sp. Each supplies a local bold font to the Android Compose rasterizer. The purple captures use bitmap font runs from rc-player-edit 4.19.0. The blue captures use the following edit on the decoded capture before re-encoding it with the original extras and title.

```kotlin
val result = document.styledTextAsImages(
  RcTargetProfiles.WEAR_WIDGETS,
  RcComposeTextRasterizer(context, loader),
  RcDisplay(context.resources.displayMetrics.density),
) { style ->
  style.hasCustomFamily() || style.fontAxes.any { it.first == "tnum" }
}
```

| Font | Bitmap font | Whole label |
| --- | --- | --- |
| Space Mono | ![Invisible bitmap glyphs](bitmap-font-space-mono.png) | ![Space Mono](space-mono.png) |
| Poppins | ![Invisible bitmap glyphs](bitmap-font-poppins.png) | ![Poppins](poppins.png) |

Each edit converted one label and skipped none. The resulting documents were 2694 and 2461 bytes respectively. See [issue 1330](https://github.com/yschimke/rc-players/issues/1330) for the bitmap font investigation.
