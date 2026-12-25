# Joined text is measured again when it changes

A text the document joins from others (`TextMerge`) reached the paint context, but nothing told the
`CoreText` that draws it. The line kept the size of its first value, often an empty one, and was
clipped to it. `WebRemoteContext.loadText` now marks the text's listeners dirty when it changes, as
the reference's `updateData` does, and a paint that changed the layout is followed by another.

| Before | After |
| --- | --- |
| ![Venue and room missing](before.png) | ![Venue and room drawn](after.png) |

`header.rc` and `session-header.rc` are the `androidmakers-header` and `devfest-session-header`
in-app designs of [Confetti](https://github.com/joreilly/Confetti) (Apache-2.0), from its
published catalog. `capture.mjs` loads each in `dist/bundle.js` before and after, and sets its values through
`createHostApi`. It needs `scripts/wasm-smoke`'s npm packages; `PLAYWRIGHT_MODULE` and
`PLAYWRIGHT_CHROMIUM_EXECUTABLE` select installed ones.
