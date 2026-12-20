# On-device benchmark: runtime player vs ahead-of-time modes

The JVM numbers in [`docs/design/RC_AOT_PLAYER.md`](../../docs/design/RC_AOT_PLAYER.md) come from
`:rc-player-aot-sample` on a desktop JVM. This pair measures the same comparison on Android, where
the cost that matters is ART's: a cold process, code interpreted or JIT-compiled until a baseline
profile covers it.

| Module | Role |
| --- | --- |
| `:rc-player-aot-benchmark-app` | Plays one list of documents in the mode the `mode` extra names |
| `:rc-player-aot-benchmark` | `com.android.test` macrobenchmarks of that app, and its baseline profile generator |

The app plays the seven sample documents the compose mode compiles (buttons, a checkbox, a card,
indicators and a shape), each eight times, in fixed-height rows, three ways:

| `mode` | What plays each document |
| --- | --- |
| `runtime` | `.rc` bytes read from assets, decoded and played by `RcComposePlayer` |
| `player` | the ahead-of-time player mode: bytes compiled in, optimized, played by `RcComposePlayer` |
| `compose` | the ahead-of-time compose mode: plain Compose UI, no player |

Both ahead-of-time modes are generated per build variant by `RcAotMain`, as the
`rc-player-aot` Gradle plugin does for an app (the plugin cannot be applied inside the build that
produces it); compose mode runs `--strict`, so a document it stops accepting fails the build.

## Benchmarks

| Class | Metric | Per |
| --- | --- | --- |
| `RcAotStartupBenchmark` | `StartupTimingMetric`: cold start to first frame, and to `ReportDrawn` | mode × compilation |
| `RcAotScrollBenchmark` | `FrameTimingMetric`: the list flung end to end and back | mode × compilation |

Compilation is `none` (interpreted and JIT only) or `profile`
(`CompilationMode.Partial(UseIfAvailable)`: the app's baseline profile when it has one, so generate
it first to measure that case).

## Running

On a connected device (a physical one for numbers worth comparing; an emulator only checks the
harness):

```sh
# Optional: the app's own baseline profile, generated code included.
./gradlew :rc-player-aot-benchmark-app:generateBaselineProfile

./gradlew :rc-player-aot-benchmark:connectedBenchmarkReleaseAndroidTest
# One class or mode:
./gradlew :rc-player-aot-benchmark:connectedBenchmarkReleaseAndroidTest \
  -Pandroid.testInstrumentationRunnerArguments.class=ee.schimke.composeai.rcplayer.aot.benchmark.RcAotStartupBenchmark
```

Add `-Paot.benchmark.gmd=true` to the profile generation to let Gradle boot an emulator
(`pixel6Api34`) instead.

Results land in
`rc-player/aot-benchmark/macrobenchmark/build/outputs/connected_android_test_additional_output/`
as `*-benchmarkData.json`, with a Perfetto trace per iteration.

Or by hand: install the `benchmarkRelease` APK and start a mode with

```sh
adb shell am start -n ee.schimke.composeai.rcplayer.aot.benchmark.app/.BenchmarkActivity --es mode compose
```
