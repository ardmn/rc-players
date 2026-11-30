# Size-change animation oracles

- `<case>.rc`: generated with AndroidX `RemoteComposeBuffer` from `androidx.compose.remote` 1.0.0-alpha24.
- `androidx-main-core-<case>-<variant>.tsv`: per-frame bounds from AndroidX remote-core `CoreDocument` at androidx-main `eea249910d72`; the header names the host writes, density changes and clock schedule.
- Generator: a standalone Gradle build (not in this repository) that compiles androidx-main `compose/remote/remote-core` at that commit and runs one JUnit test, `SizeAnimationCoreOracleTest`, as `./gradlew :core:test`. It plays each document through `CoreDocument` with the host's writes before the listed frames, the context's current time set to a start time plus `clockMs` on each frame, and animations on, or off for `-contextAnimOff`, and writes every component's bounds per frame to these files.
- Readers: `RcSizeAnimationParityTest` and `RcAnimateBoundsTest` (Kotlin); the Swift size-animation change reads the same files.
- Not read yet, kept for the change that adds the one-frame lag, host animations off and fresh documents: `width-disabled-step0`, `width-disabled-step100`, `anim-off-mid-step100`, `new-doc-mid-step100`, `reopen-mid-step100`, and every `-contextAnimOff` variant except `width-step100-contextAnimOff`.
