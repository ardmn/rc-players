# Running the Compose corpus on another platform

The [nightly workflow](../../.github/workflows/conformance.yml) runs Compose on the JVM.
The AppKit and GPUI jobs measure separate implementations. The
[Compose module](../../rc-player/compose/build.gradle.kts) also targets Android, iOS, macOS
and Wasm. Building a target does not give it a conformance score.

## Proposed adapters

Keep comparison and reporting in the [shared runner](RC_CONFORMANCE_NEW_PLAYER.md). A worker
can receive the document, viewport and timeline, then return observations and frames. This
keeps filesystem access and PNG decoding on the JVM. A standalone runner instead needs a way
to deliver the corpus and collect the results.

| Target | Test surface | Corpus and results |
| --- | --- | --- |
| Android | Start with Robolectric host tests for `android.graphics`. Use instrumentation to measure a device. | Read files on the host or push fixtures and retrieve results with `adb`. |
| macOS arm64 | Compose UI test with a controlled frame clock | Read and write host files. Keep the lane distinct from `native-appkit`. |
| iOS arm64 simulator | Test app with a sized root | Bundle fixtures and retrieve output from the app container with `xcrun simctl`. |
| Wasm | Headless browser using the [smoke test setup](../../scripts/wasm-smoke/) | Serve fixtures over HTTP and return results to the test host. |

## First checks

1. Render a nonempty root and capture a frame. A zero-sized capture can fail before the
   renderer has drawn anything.
2. Resize the same session. Check the viewport, component tree and image dimensions at the
   next capture. Resizing the output image alone would hide layout errors.
3. Replay a gesture and a timed animation. Check the capture IDs and clock against the JVM
   run before comparing raster differences.
4. Record the target, renderer, corpus revision and any unsupported probes in the results.

The [original feasibility study](https://github.com/yschimke/rc-players/blob/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53/docs/design/RC_CONFORMANCE_PLATFORMS.md)
includes the native test experiments and the historical constraints on each target.
