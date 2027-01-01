# Adding a conformance lane for a new player

How to score a new Remote Compose player — any language, any toolkit — against the AndroidX
conformance corpus, using this repository's runner or writing your own.

The normative documents are upstream's, and they win wherever this page disagrees:

- [`CONFORMANCE_FORMAT.md`][format] — the gold schema, every step kind, every probe, the result
  format.
- [`PLAYER_IMPLEMENTATION_GUIDE.md`][guide] — upstream's how-to, including the raster metric in full.

## 1. Get the corpus

Follow [Reproduce a result](RC_CONFORMANCE.md#reproduce-a-result) to check out the specification
and run the existing CMP lane. Keep the corpus external. The Gradle task looks up
`-Prc.specDir`, then `RC_SPEC_DIR`, then the default sibling worktree. Use an absolute path when
overriding the location.

The specification directory contains `gold/<category>/*.gold.json`, the test font under `fonts/`,
and the upstream report generators. The [vendor branch][branch] records the exact source revision.
Derive counts from that checkout. Bundled results can cover a different revision.

### What a gold looks like

```jsonc
{
  "format_version": 2,                     // anything else → SKIP
  "name": "column_basic", "category": "layout", "profile": "core",
  "harness":    { "text_metrics": "ahem" },  // "ahem" | "native" | absent
  "parameters": { "width": 300, "height": 400, "tolerance": 0.5 },
  "document_base64": "…",                  // the compiled .rc document — this is what you play
  "timeline": [
    { "id": "initial",  "kind": "paint",  "frames": 2, "animation_enabled": false },
    { "id": "resize_0", "kind": "resize", "width": 300, "height": 400, "frames": 2 }
  ],
  "checks": [
    { "at": "initial",  "probe": "tree",   "tolerance": 0.5, "expect": [ /* nodes */ ] },
    { "at": "resize_0", "probe": "raster", "advisory": true, "expect": "data:image/png;base64,…" },
    { "at": "initial",  "probe": "float",  "target": "res_nested_if", "expect": 1 }
  ],
  "unasserted": [ … ],                     // facts no player can observe — ignore
  "tags": ["suspicious"]                   // optional — excluded from the pass rate
}
```

**The gold is the player-facing API.** A player only needs a binary `.rc` loader: decode
`document_base64` and play it. Never parse `tests/**`.

## 2. Reuse this runner, or write your own

`rc-conformance/` already implements everything player-agnostic — gold parsing, the timeline loop,
check binding, every comparator, the exact raster metric, the results file and the scorecard:

```
rc-conformance/runner/src/main/kotlin/ee/schimke/composeai/rcconformance/
  corpus/   Gold.kt, Results.kt            # the formats; knows no player
  runner/   ConformanceRunner.kt           # the loop: step → bound checks → diffs
            ConformanceEngine.kt           # ← the interface you implement
            Comparators.kt                 # tree / value / presence / subsequence / relation / raster
            Pixelmatch.kt, DiffHeatmap.kt, Png.kt
  Scorecard.kt
rc-conformance/src/test/kotlin/…/
  RcPlayerConformance.kt                   # entry point; picks the engine from -Prc.player
  engine/CmpEngine.kt                      # Compose Multiplatform lane (in-process)
  engine/NativeSwiftEngine.kt              # Swift/AppKit lane (subprocess)
  engine/GpuiEngine.kt                     # Rust GPUI lane (subprocess)
```

**If your player can be driven from the JVM — in process, or as a subprocess speaking a batch
protocol the way `NativeSwiftEngine` does — add one file to `engine/` and register it in
`RcPlayerConformance`.** That is the cheap path, and it guarantees your score is computed by the
same comparators as every other lane here.

The seam is deliberately narrow:

```kotlin
interface ConformanceEngine {
  val name: String       // also the results/<name>/ directory and the report label
  val version: String
  fun <T> withSession(gold: Gold, block: (ConformanceSession) -> T): T
}
interface ConformanceSession {
  fun execute(step: Step, onCapture: (String) -> Unit = {})  // throw UnsupportedStepKind if you can't
  fun observe(check: Check): Observation                     // Value(json) | Raster(w,h,rgba) | NotImplemented
}
```

> [!IMPORTANT]
> **An engine drives and observes; it never decides pass/fail.** Return what the player saw in the
> corpus's own JSON vocabulary and let the runner compare. A score computed by a second comparator
> is not comparable with anyone else's.

A player in another repository can use the same runner as a library:
see [the suite](RC_CONFORMANCE_SUITE.md).

After registration, run the [same command](RC_CONFORMANCE.md#reproduce-a-result) with your lane
name in `-Prc.player`. Add any worker build steps to the
[nightly workflow](../../.github/workflows/conformance.yml).

## 3. What the harness has to do

### The loop

```
for gold in spec/gold/**/*.gold.json:
    if gold.format_version != 2: SKIP
    install text-metrics policy from gold.harness.text_metrics   # BEFORE constructing the document
    register the corpus font                               # BEFORE any drawing surface
    doc = load(base64decode(gold.document_base64))
    install event recorders (host actions, gesture handled, draw log, glyph runs)  # BEFORE first paint
    run the data-operations pass
    install branch instrumentation                               # AFTER the data pass
    checksByStep = group(gold.checks by .at)
    for step in gold.timeline:
        execute(step)              # frame_sequence also fires capture ids frame_<n>
        evaluate every check bound to step.id (or to the capture id), NOW
    fail every check whose `at` never ran as STEP_NOT_RUN
emit results JSON
```

### Timeline steps

A gold is runnable only if you support every kind in its timeline. Common steps include the following.

| kind | do this |
|---|---|
| `paint` | `frames` × (measure unless `measure:false`, then paint), advancing animation time 1/60 s per frame. Honour `animation_enabled`, `animation_time_seconds`. |
| `resize` | Set the viewport **and write width/height into float slots 5 and 6**, then measure+paint `frames` times. Documents read their own size from those slots. |
| `click` | Dispatch; record whether consumed (`trace:handled`); then paint/measure/paint unless `repaint:false`. |
| `advance_time` | Advance by exactly `advance_millis`, then paint/measure/paint at that instant. Rounding to 60 Hz frames changes the starting bounds of an interrupted animation (see [§20](RC_CONFORMANCE_PUSHBACK.md#intermediate-bounds-during-layout-and-state-transitions)). |
| `frame_sequence` | Paint frames `0…total_frames` (`inclusive`), writing wall clock to `currentTime`, elapsed seconds to slot 30, delta to slot 31. **Capture at each frame in `capture` under the synthetic id `frame_<n>`** — checks bind to those ids, not the step's. |
| `touch_down` / `touch_drag` / `touch_up` | As `click`; `touch_up` carries `dx`/`dy` for fling. |
| `settle` | Nothing. A terminal anchor for "after everything". |
| `time` | Paint at absolute time `seconds` (honouring `measure`). **Not in the format doc's table** — `CmpEngine` handles it. |
| `trigger` | One-shot `resize` or `click` stimulus, then a single measure/paint. |
| `clock_snapshot` | **Rebuild the document** against the frozen `clock`, then paint. The clock is read at construction; repainting compares the same instant three times. |
| `longPress`, `doubleClick` | As `click`. |
| `theme` | Paint with theme code light `-3`, dark `-2`, normal `-1`. |

An unknown kind is an error, never a skip: throw `UnsupportedStepKind` and let its checks fail as
`STEP_NOT_RUN`.

### Five rules that silently produce a wrong score

Every one of these was made by a real runner first.

1. **Evaluate each check at its step, not at the end.** Probes read mutable state; a light-theme
   colour check evaluated after the dark-theme step compares against dark values and still looks
   like a real assertion.
2. **Never let an unimplemented probe pass or vanish.** `PROBE_NOT_IMPLEMENTED` and `STEP_NOT_RUN`
   are failures.
3. **Honour `measure:false` and `repaint:false`.** A measure pass walks every container, including
   branches paint would skip (inflating `trace:branches`); the post-gesture repaint clears touch
   slots 13 (x) and 14 (y) that interactivity checks read.
4. **Branch instrumentation goes after the data pass.** Before it, every branch looks taken.
5. **Validate the runner before interpreting a score.** Compare the evaluated checks to the gold
   files in your checkout. Perturb an expectation in a temporary fixture and verify the failure.
   See `RunnerAccountingTest` for missing steps and unsupported probes.

## 4. Probes

A check is `{at, probe, channel?, target?, expect, tolerance?, advisory?}`.

```
tolerance = check.tolerance ?? gold.parameters.tolerance ?? 0     # every probe except raster
raster    = check.tolerance ?? 16                                 # a pixel count; see §5
```

Start with the probes below.

| probe[:channel] | what the player must report |
|---|---|
| `raster` | the rendered frame as straight RGBA, at the current viewport — §5 |
| `tree` | the laid-out component tree — below |
| `float` | a float slot by numeric id **or variable name** |
| `ops:present` | operation class names present in the decoded document |
| `particles` | `[[x, y, vx, vy], …]` for one simulation frame; no `target` — the doc defines one system |
| `text`, `color`, `int` | text by id; ARGB as unsigned 32-bit; int slot by id or name |
| `trace:handled` | `{stepId: bool}` — was each gesture consumed |
| `ops:count`, `ops:counts`, `ops:absent`, … | operation census — see the warning below |
| `draw_log:commands` | ordered draw calls in the portable vocabulary; matched as an **ordered subsequence** |
| `records:*`, `matrix`, `float_array:*`, `trace:branches`, `trace:host_actions`, `relation:anchor_runs`, … | decoded-record field reads and transient-event recorders; long tail |

`tree` + `float` + `ops:present` covers most binding checks. The transient-event channels
(`draw_log:commands`, `records:glyph_runs`, `records:anchor_runs`, `trace:branches`) need the
player to expose a hook that fires during paint; leave them `NotImplemented` until everything else
works.

### `tree`

Each node: `{id, kind, depth, x, y, width, height, isGone, visibility}`, plus `scroll_x`/`scroll_y`
**only when non-zero**. Treat an omitted scroll coordinate as zero on either side for a
visible node. The comparator applies the check tolerance after filling omitted coordinates.
See [the scroll example in §29](RC_CONFORMANCE_PUSHBACK.md).

- Sorted by component id ascending. Ids are descending negatives in creation order, so a node comes
  *after* its descendants.
- `x`/`y` are **parent-relative and exclude modifier translation**. Padding and offset are paint-time;
  a padded child reports `x: 0` and the parent is larger. Counting padding into `x`/`y` was ~17
  failing golds here.
- `kind` is the AndroidX class name with leading underscores stripped (`BoxLayout`,
  `ColumnLayout`, `RootLayoutComponent`). Map your own type names onto it.
- `visibility` is `VISIBLE` / `INVISIBLE` / `GONE` and is **inherited**: a child of a gone container
  is gone. A component the layout measured but never placed (a collapsible dropping a child) is gone
  too. Geometry of `isGone` nodes is not compared.
- `harness.text_metrics: "ahem"` means the gold's geometry came from closed-form arithmetic — 1 em
  advance per glyph, ascent 0.8 em, descent 0.2 em, greedy word wrap on character counts. Install
  that model before constructing the document, or multi-line text trees will not match. `native`
  means measure with your real text stack (against the corpus font). Honour it per gold.

### Scalar probes (`float`, `int`, `color`, `text`)

- Resolve a **name** through the document's own `NamedVariable` table. A name the document never
  declared is `NotImplemented` — never fall back to slot 0, which exists and holds a plausible
  number.
- Check how your lane reports an unwritten numeric slot. CMP records JSON null when the
  read returns no value. A gold expecting zero can therefore fail even if the document never
  evaluated an expression. See [the bitwise example, entry 4](RC_CONFORMANCE_PUSHBACK.md).
- A matrix lives in the object registry. The float slot sharing its id holds a dirty tick, not a
  value.

### Operation census (`ops:*`)

Report names under the AndroidX operation names, and count absent ones as zero. Matching
`ops:count` exactly depends on rules the corpus never states (the header counts; a container holds
its children; linking's expansion counts; a macro definition does not; a referenced-operations
block does). Compute it in the *harness* from the decoded document — do not make the player keep a
census it has no other use for.

### The font

Register `fonts/RcTestBlock.ttf` (formerly `fonts/Ahem.ttf`) and draw **every** text run with it, whatever family the document names.
Verify rather than assume: `"ABC"` at 24 px must measure exactly `72.0`. Without it every
text-bearing raster fails for reasons unrelated to your player.

## 5. Image comparisons

`raster` checks carry the reference frame as a `data:image/png;base64,…` URI in `expect`. The
check's tolerance is a **count of differing pixels**, not an RMSE. Read it from the check itself;
when the check has none, the budget is a fixed **16** — never `parameters.tolerance`. (The corpus
generator stamps a gold's `parameters.max_raster_pixels` onto each raster check as its `tolerance`,
so a runner never reads that parameter.)

**Port the metric exactly** — it is part of the contract, because every lane computes its own
verdict. It is `mapbox/pixelmatch`'s antialiased-pixel detector (Vyšniauskas), after flattening
onto white:

1. Flatten RGBA onto white per channel: `out = 255 + (c − 255) · a/255`.
2. Per pixel, YIQ distance `0.5053·Δy² + 0.299·Δi² + 0.1957·Δq²`.
3. Skip if `≤ 35215 × 0.1²`.
4. Skip if the pixel is antialiasing in **either** image (extreme of its 8-neighbourhood by Y, ≤ 2
   identical neighbours, and that extreme neighbour has > 2 identical neighbours in both images).
5. Count what is left; pass if `count ≤ tolerance`.

The reference JS is in the [guide §10][guide]; the Kotlin port is
[`Pixelmatch.kt`](../../rc-conformance/runner/src/main/kotlin/ee/schimke/composeai/rcconformance/runner/Pixelmatch.kt).
If you are on the JVM, use it.

Rules that matter:

- **Compare at the reference image's own dimensions.** A size mismatch is itself a failure (report
  `dimensions`). Never scale either image, and never crop both to the document's declared size — a
  resize step then scores zero while proving nothing.
- **Hand the runner straight (non-premultiplied) RGBA**, row-major, at the current viewport.
- **Honour `"advisory": true`.** Count advisory disagreements separately. A raster without
  that flag can fail a gold.
- **Self-check the metric.** A gold image against itself must score 0;
  `gold/layout/column_background_border`'s image against a copy shifted 1 px right must score in the
  hundreds. If not, `antialiased()` is excusing real differences and the channel is silently
  permissive. `PixelmatchTest` pins both.
- **Report evidence, not just the verdict.** This runner attaches the player's frame, a diff
  heatmap, raw and AA-aware counts, RMSE and max channel delta to each comparison. RMSE is a
  diagnostic only — at a gate of 8 it hid 34 real differences in this corpus.
- **Check the recorder.** For resize differences, check the viewport used to capture the
  [reference frame](RC_CONFORMANCE.md#the-raster-baselines-and-the-recorder-that-stamps-them).
- **Native toolkits differ legitimately.** Text line breaking, bitmap filtering and animation
  timing that come from the platform's own primitives stay failing as documented divergences
  (see `RC_CONFORMANCE.md` → *Native AppKit text and transition policy*). Do not reimplement drawing
  below the platform's primitives to match Skia.

## 6. Results

Write `results/<your-player>/conformance-results.json` per [`CONFORMANCE_FORMAT.md` §5][format] —
`player`, `summary`, and per gold `status` (`PASS | FAIL | ERROR | SKIP | SUSPICIOUS`),
`raw_status`, `diffs`, and **`observed`** keyed by step id then `probe[:channel]` (scalars nested by
target). Populate `observed`: most golds assert values, and it is the only "actual" side the HTML
report has. Score as passed ÷ (total − suspicious − skipped), core and extended reported
separately.

Then `node generate-audit-report.mjs --player <your-player>` in the spec dir renders the audit.

## 7. Reading the number

Use the [triage guide](RC_CONFORMANCE.md#the-rule-never-trade-the-player-for-a-number) to
separate probe gaps, playback errors and disputed expectations.

[branch]: https://github.com/yschimke/rc-players/tree/vendor/androidx-rc-conformance
[format]: https://github.com/yschimke/rc-players/blob/vendor/androidx-rc-conformance/third_party/rc-conformance-spec/compose/remote/specification/conformance/CONFORMANCE_FORMAT.md
[guide]: https://github.com/yschimke/rc-players/blob/vendor/androidx-rc-conformance/third_party/rc-conformance-spec/compose/remote/specification/conformance/PLAYER_IMPLEMENTATION_GUIDE.md
