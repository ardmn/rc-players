# A two-line clipped UIKit text

`NativeTextLabel` on an iOS simulator, 3x, 120 pt wide, a box two lines high, the text
"The quick brown fox jumps over the lazy dog and keeps running past the fence", overflow Clip,
maxLines 2, left aligned.

| Before | After |
|---|---|
| ![before](clip-two-lines-before.png) | ![after](clip-two-lines-after.png) |

Before, the last line carried the rest of the text and was cut at the box edge ("brown fox jumps");
after, it wraps at a word ("brown fox"), as AndroidX's `StaticLayout` does for Clip.
They were drawn by a one-off test that lays out the label as `NativeTextMeasurementTests` does and
draws it with `drawText(in:)`, the "before" one with the label's `lineBreakMode` set back to
`.byClipping`.
