# Ahead-of-time `.rc` documents (`rc-player-aot`)

An app that ships `.rc` documents in its build (cards, tiles, widgets it renders from its own
assets) knows every document at build time. This note looks at what compiling those documents
ahead of time can buy, measures the options, and records the choice:

- **`player` mode (`bytes` in the compiler, the default):** each document becomes a Kotlin file with
  a `@Composable` function that plays it through the normal `RcComposePlayer`, plus an index of
  every compiled document. It shares all of the player and plays every document.
- **`compose` mode (`direct` in the compiler):** each document becomes plain Compose UI (`Box`,
  `Row`, `BasicText`, `drawWithCache`) with no player library behind it. Faster and much smaller,
  but it is a second implementation of the document semantics and covers about 74% of the corpus.

Both ship, through the `ee.schimke.composeai.rc-player-aot` Gradle plugin, so a library can compile
its documents and publish the result as ordinary Kotlin API. Which one to pick:

- **Use `player` when the app plays other documents too** — streamed, downloaded, or more than a
  handful of its own. The player is already in the app, so each compiled document costs about its
  own size, and it plays everything the format can say.
- **Use `compose` when the app plays one or two documents and nothing else.** Then the player
  libraries (~2.6 MB) exist only for those documents, and compiling them to Compose removes them,
  with a third less cold start. A document it cannot compile fails the build, so move that one to
  a `player` set.

## The modules

| Module | What it is |
| --- | --- |
| `rc-player/aot` (`ee.schimke.composeai:rc-player-aot`) | The compiler: `RcAotCompiler` (`bytes`/`document` modes), `RcAotDirectCompiler` (`direct`), and the `RcAotMain` command line a build runs. JVM only; build-time code. |
| `rc-player/aot-gradle-plugin` (`ee.schimke.composeai:rc-player-aot-gradle-plugin`, plugin id `ee.schimke.composeai.rc-player-aot`) | Runs the compiler in a user's build and adds the players to its Kotlin sources. |
| `rc-player/aot-sample` (`:rc-player-aot-sample`) | Compiles ten corpus documents in every mode into `build/generated/rcAot/<variant>`, tests them, and measures them. |

```
RcAotMain --package=<p> --out=<dir> [--mode=bytes|document|direct] [--optimize=true|false]
          [--visibility=public|internal] [--strict=true|false] <.rc>...
```

For each document `appcard__ideal.rc` it writes `AppcardIdealRc.kt` with an
`object AppcardIdealRcDocument` (`WIDTH`, `HEIGHT`, `Names` constants for the document's named
values, `document`, `prepared`) and `@Composable fun AppcardIdealRc(modifier, theme, namedValues,
onEvent)`. `RcAotDocuments.kt` indexes them (`build`, `prepared`, `players`), which is what a
baseline-profile journey walks.

### The Gradle plugin

```kotlin
plugins {
  kotlin("multiplatform") // or kotlin("jvm"), kotlin("android")
  id("org.jetbrains.kotlin.plugin.compose")
  id("ee.schimke.composeai.rc-player-aot") version "<version>"
}

rcAot {
  documentSets {
    register("cards") {          // the .rc files in src/rc/cards
      packageName = "com.example.cards"
      // mode = "player" is the default
    }
    register("badge") {          // the .rc files in src/rc/badge
      packageName = "com.example.badge"
      compose()                  // mode = "compose"
      visibility = "internal"    // wrap it in your own API rather than publishing it
    }
  }
}
```

Each set gets a `generate<Name>RcAot` task. Its output is a source directory of the project's
Kotlin main source set — `commonMain` under Kotlin Multiplatform (the generated code uses no JVM
API), `main` under Kotlin JVM or Android — so the players compile, ship and publish with the rest of
the project. Every generated declaration states its visibility and type, so a library under
`explicitApi()` takes them as they are.

- **`player` sets** add `ee.schimke.composeai:rc-player-compose` to the source set's `api`
  dependencies, because the generated functions name its types (`RcPlayerTheme`, `RcNamedValue`,
  `RcPreparedDocument`). Its version defaults to the one released with the plugin
  (`rcAot.playerVersion`); `rcAot.addPlayerDependency = false` leaves it to the build, for one that
  aligns it through `rc-players-bom`.
- **`compose` sets** depend on nothing of this project's. The project brings Compose `foundation`
  itself, as any Compose library does. A document the compiler cannot compile fails the build with
  its name and the feature that stopped it, for example
  `appcard__ideal__default__compact.rc: layout Image`.
- **The compiler** runs in its own JVM from the `rcAotCompiler` configuration, which defaults to
  `ee.schimke.composeai:rc-player-aot` at the plugin's version (`rcAot.compilerVersion`). Out of
  process so neither the player stack nor the compiler's Kotlin runtime lands on Gradle's
  classpath beside the build's own Kotlin plugin. The task is cacheable; documents are keyed by
  name and content, because the name is the function's name.
- **Consumers** of the published library need neither the plugin nor the `.rc` files: they depend
  on the library and call `CardsHeroRc(modifier)`.

The plugin is built for the Kotlin that Gradle 9.0 embeds, so it loads in Gradle 9 builds whatever
Kotlin they compile with. `RcAotPluginFunctionalTest` is the round trip: it publishes the player
stack, the compiler and the plugin to the root build's `build/local-build-repo`, applies the plugin
by id and version to a library under `explicitApi()` with one set in each mode, publishes the
library, and renders both components from a consumer build that knows nothing of the plugin. It
also checks that a document `compose` refuses fails the build by name, and that `internal` sets
publish nothing.

In the baseline-profile generator, compose every entry of a set's index once:

```kotlin
RcAotDocuments.players.forEach { (name, player) -> /* show player(Modifier) and wait a frame */ }
```

## Options considered

| Option | What the generated code holds | Shares the player |
| --- | --- | --- |
| `file` (baseline) | nothing: the app loads `.rc` bytes from assets at runtime | all |
| `bytes` | the `.rc` bytes as a string constant, decoded on first use | all |
| `bytes` + optimize | the same, after `rc-player-edit`'s `optimize()` at build time | all |
| `document` | the decoded operations as constructor calls (no decoding at runtime) | all but the codec |
| `document` + optimize | the same, optimized | all but the codec |
| `direct` | Compose UI generated from the layout tree and draw operations | none |

`document` emits every operation reflectively from the protocol's data classes (`RcAotLiteralEmitter`),
chunked into functions under the JVM's 64 KiB method limit, so it needs no per-operation code.

## Measurements

JVM 17, 4 CPUs, Compose Desktop `ImageComposeScene` (skiko software raster), headless. Ten corpus
documents (cards, buttons, slider, stepper, indicators, a shape). Rough numbers, but stable across
runs. `-Xint` stands in for a device with no baseline profile (ART interpreting), JIT for a warmed
or profiled one. Reproduce with `./gradlew :rc-player-aot-sample:rcAotBenchmark`
(`-Prc.aot.sections=warm,cold,size,direct`).

### Shared-player modes

Warm (median, all ten documents):

| | file | bytes | bytes + opt | document | document + opt |
| --- | ---: | ---: | ---: | ---: | ---: |
| get the document | 266 µs | 377 µs | 307 µs | 381 µs | 365 µs |
| prepare | 1.80 ms | | 1.59 ms | | 1.59 ms |
| first frame | 177 ms | | | | 173 ms |
| steady frame | 2.51 ms | | 2.05 ms | | 2.05 ms |

Cold, fresh JVM per run (median of 5, ms; documents / prepare / first frames):

| | JIT | -Xint |
| --- | --- | --- |
| file | 149 / 195 / 1103 | 307 / 421 / 2484 |
| bytes | 220 / 205 / 1231 | 398 / 414 / 2481 |
| bytes + opt | 186 / 168 / 1036 | 401 / 421 / 2607 |
| document | 87 / 259 / 1035 | 142 / 574 / 2582 |
| document + opt | 100 / 281 / 1089 | 156 / 612 / 2494 |

Size (d8 `--release --min-api 26`, ten documents):

| | bytes |
| --- | ---: |
| `.rc` files | 32,203 (15,809 compressed) |
| `bytes` DEX | 108,144 |
| `bytes` + opt DEX | 107,716 |
| `document` DEX | 223,824 |
| `document` + opt DEX | 222,112 |
| player libraries DEX (protocol 669 K, runtime 392 K, compose 1,294 K, edit-stream 195 K, trace 22 K) | ~2.57 M |

What this says:

- **Getting the document is noise.** Decoding takes tens of microseconds per document; the first
  frame takes 8–37 ms. Removing the decoder (`document`) saves ~100 ms cold, but the time moves to
  prepare (loading and running the generated class), so the total is a wash — and the generated
  code is twice the DEX of the bytes it replaces.
- **Build-time `optimize()` is the real win for a shared player**: ~18% off every steady frame and
  ~12% off prepare, for free, because the build folds what the player would compute every frame.
- **The per-document function is what a baseline profile needs**, not literal operations: the
  profile covers the player code a journey runs, and the index gives the journey every document.

### Direct Compose (proof of concept)

Nine of the ten sample documents compile (`appcard` uses an `Image` layout, which `direct` refuses).
Warm, median, after `drawWithCache`:

| Document | first frame: player | first frame: direct | frame: player | frame: direct | pixels differ |
| --- | ---: | ---: | ---: | ---: | ---: |
| titlecard | 34.64 ms | 24.01 ms | 493.6 µs | 467.6 µs | 0.17% |
| button-filled | 19.94 ms | 15.52 ms | 149.5 µs | 128.0 µs | 0.30% |
| checkboxbutton | 21.83 ms | 16.21 ms | 209.1 µs | 217.9 µs | 0.34% |
| edgebutton | 17.44 ms | 14.68 ms | 75.0 µs | 58.1 µs | 0.07% |
| slider | 11.41 ms | 7.49 ms | 104.5 µs | 97.5 µs | 0.17% |
| levelindicator | 9.17 ms | 7.20 ms | 92.2 µs | 93.3 µs | 0.00% |
| circularprogressindicator | 8.69 ms | 7.00 ms | 327.0 µs | 329.6 µs | 0.00% |
| stepper | 12.20 ms | 7.77 ms | 205.4 µs | 199.2 µs | 0.13% |
| shape-materialshapes | 8.52 ms | 6.75 ms | 121.1 µs | 120.6 µs | 0.00% |
| **total** | **143.84 ms** | **106.63 ms** | **1.78 ms** | **1.71 ms** | |

The player here already has the optimized document prepared, so the comparison is the player's
composition and drawing against the generated UI's, nothing else.

Cold, fresh JVM, all nine documents (median of 5, ms; documents + prepare + first frames):

| | JIT | -Xint |
| --- | ---: | ---: |
| file + player | 142 + 77 + 1027 = 1246 | 281 + 174 + 2502 = 2957 |
| optimized `document` + player | 81 + 152 + 1035 = 1268 | 139 + 345 + 2505 = 2989 |
| direct | 832 | 1608 |

Size: the nine direct documents are 142,356 bytes of DEX (plus a 3 KB support file), and need
**none** of the ~2.57 MB of player libraries.

Coverage over the 701-document catalog corpus: **518 compile (73.9%)**. The rest are refused at build
time, with a reason, and keep playing through the player: 70 click actions other than an integer
expression (62 float changes, 6 host events, 2 integer sets), 58 graphics layer, 32 `Image` layout,
7 bitmaps, 5 system variables, 5 animated floats, 2 paint, 2 `Text` layout, 1 background modifier,
1 font axis (each document counted under the first reason met). Scroll, touch-action and
layout-compute blocks, and any `CoreText` property direct mode does not implement, are refused too.
A canvas stream is drawn after every modifier, inside the clips and with the paddings undone, as
the player draws it. A named integer becomes an `Int` parameter like the other named values. A
named or `google:` font family is drawn in the default family, as the player draws it when no
typeface loader knows the name; an embedded font is refused.

Fidelity against the player (`rcAotCompare -Prc.aot.all=true`): every one of the 518 draws within
1% of the player's pixels (median 0.00%, p90 0.04%, p99 0.21%, max 0.38%). A click on the sample
checkbox changes the direct drawing and leaves it matching the player's
(`RcAotDirectFidelityTest`).

## Trade-offs

| | bytes + optimize | document | direct |
| --- | --- | --- | --- |
| Performance | baseline player, ~18% faster frames from optimize | same as bytes | ~25% faster first frames, ~35–45% faster cold start, frames on par |
| Code size | ≈ the `.rc` file + ~6 KB per document wrapper; player libraries ~2.6 MB | 2× bytes | ~15 KB per document; no player libraries |
| Maintenance | none: the generated code is a string and a call | breaks when protocol constructors change (reflective, so only regenerating) | a second implementation of document semantics: every operation it supports has to match the player, guarded by the fidelity test |
| Coverage | everything the player plays | everything | ~74%, falls back to the player; named fonts drawn in the default family |

## Decision

- **Ship `bytes` with build-time `optimize()` as the default.** It gives every ahead-of-time document
  a named, typed player function and an index a baseline-profile journey can walk, makes frames
  ~18% cheaper, costs about the size of the `.rc` file, and has nothing to keep in step with the
  player. `document` mode stays available but has no measured win and doubles the code.
- **Ship `direct` too, as the plugin's `compose` mode, for apps with one or two documents.** It is
  the only option that removes real cost (no player libraries, a third less cold start), so it is
  worth having for an app with a small, fixed set of simple documents — behind the fidelity test,
  failing the build for what it refuses so a library never ships a component that silently fell
  back, and with the understanding that each feature it learns is a second copy of the player's
  semantics. The next steps would be animated floats (`remember` + time), `Image`, and graphics
  layers, which together cover most of the remaining refusals.

## Tests

- `RcAotCompilerTest`: identifiers, literal escaping, chunking, both shared-player modes, the direct
  output's shape and a refusal.
- `RcAotRoundTripTest`: every variant's compiled documents equal the decoded (or optimized) ones,
  operation by operation and as encoded bytes.
- `RcAotDirectFidelityTest`: every direct document within 1% of the player's pixels.
- `RcAotPluginFunctionalTest` (`:rc-player-aot-gradle-plugin:functionalTest`): the plugin applied to
  a library and the library consumed, as above.
