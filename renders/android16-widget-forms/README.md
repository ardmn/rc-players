# What Android 16's widget player reads another way

Terrazzo's cards at launcher sizes, drawn by Android 16's own `RemoteViews` player under Robolectric
(API 36), before and after the rewrites in rows 26 to 30 of
[`VERSION_QUIRKS.md`](../../docs/design/VERSION_QUIRKS.md) and the accessibility semantics that no
longer keep a component's size unknown:

- **Grid:** its sizes in dp were left for a player that has none, which failed and drew its warning
  sign. The semantics on the widget's surface kept `hardcodeLayoutSizes` from resolving them.
- **Entities, media:** a one-line name ends in an ellipsis instead of being cut mid-letter.
- **Button:** a circle is clipped to a circle.
- **To-do list:** a list too tall for its widget starts at its title and is cut at the end.

![before and after](before-after.png)
