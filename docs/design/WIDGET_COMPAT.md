# Remote Compose widgets on older Android

Only launchers on Android 16 (API 36) and later play a Remote Compose document.
`RcCompatWidgets.remoteViews` in `rc-widget-launcher-core` publishes one document on every version:

```kotlin
val widget =
  RcCompatWidgets.remoteViews(
    context,
    document,
    sizes = RcWidgetSizing.slotsOf(appWidgetManager, widgetId),
    onTap = RcCompatWidgets.tapBroadcast(context, MyTapReceiver::class.java, widgetId),
  )
appWidgetManager.updateAppWidget(widgetId, widget.views)
```

`MyTapReceiver` reads each tap with `RcPlatformWidgets.tapOf`, the same on every version. Call it on
the main thread, with the document's values already written in, and catch what it throws to show a
fallback of your own. For a document from `captureLauncherWidget`, pass its `actions` too.

## What the launcher gets

- **The document** (`Rendering.Document`), where the launcher's player can read all of it.
- **A picture** (`Rendering.Picture`) before Android 16, and where the document uses something that
  launcher's player lacks, such as system-themed colours on Android 16. The AndroidX player draws
  it in the app's process, and a transparent view with its own `PendingIntent` covers each thing
  that can be tapped.

![One document on Android 11, 15 and 17](../../renders/widget-compat/versions.png)

## How a picture matches the document

| The document | The picture |
| --- | --- |
| Numeric, text-carrying and named host actions, and click areas | One tappable area each, in drawing order. A named action gets a number; its text is fixed when drawn. |
| Light and dark | Two bitmaps when they differ. The launcher's own theme picks one, through `values-night`. |
| Several sizes | One layout per size on Android 12 and later; landscape and portrait before that. |
| Text and descriptions | A tap area is described by the component's description, or its text; the picture by the document's. |

A launcher refuses a widget with more than one and a half screens of pixels, so when all the
pictures together are larger they are scaled down together. The tap areas keep their size.

## What is lost

`Widget.problems` lists what a tap does that the picture can't: changing a value in the document, a
second host action, a value that isn't text, and taps after the 32nd. Not reported:

- Animation, clocks, scrolling and live values stop at the moment it was drawn. Publish again to
  change them.
- Long presses, double taps and drags do nothing.
- A component moved or scaled by a graphics layer is tapped where it was laid out, as in the
  AndroidX player.

On Android 17 the launcher's own player never switches a `createThemedRemoteColor(light, dark)` pair
inside a layout, so that widget stays light there; a picture does switch it. A colour with a system
group and fallbacks switches in both.

`widgetSnapshot` is the strict form for a provider that prefers its own fallback: numeric actions
only, one size, and it throws where this reports a problem.

## Tests

`RcCompatWidgetsTest` publishes one document on Android 11, 15, 16 and 17 under Robolectric.
`SnapshotDocumentTest` covers click areas, action numbering, the bitmap limit and sizes.
