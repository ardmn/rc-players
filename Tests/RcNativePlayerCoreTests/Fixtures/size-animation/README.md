# Size-change animation oracles

- `<case>.rc`: generated with AndroidX `RemoteComposeBuffer` from `androidx.compose.remote` 1.0.0-alpha24.
- `androidx-main-core-<case>-<variant>.tsv`: per-frame bounds from AndroidX remote-core `CoreDocument` at androidx-main `eea249910d72`; the header names the host writes, density changes and clock schedule.
- Generator: a standalone Gradle build (not in this repository) that compiles androidx-main `compose/remote/remote-core` at that commit and runs one JUnit test, `SizeAnimationCoreOracleTest`, as `./gradlew :core:test`. It plays each document through `CoreDocument` with the host's writes before the listed frames, the context's current time set to a start time plus `clockMs` on each frame, and animations on, or off for `-contextAnimOff`, and writes every component's bounds per frame to these files.
- Readers: `RcSizeAnimationParityTest` (Kotlin) and the Swift size-animation tests. The `new-doc-mid`, `reopen-mid`, `anim-off-mid` and `width-disabled-step100` oracles and the `-contextAnimOff` variants other than `width-step100` cover a document swap, a reopened document and animations turned off, which a later change uses.
