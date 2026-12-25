# Idle-first benchmarks for the Remote Compose players

Status: **proposal**. Nothing here is implemented yet.

A watch face spends almost all its life doing nothing, so for watch faces **the idle schedule is
the main performance number**. A digital face that shows seconds should wake exactly once a second,
on the boundary. An ambient face should wake once a minute. After a complication value lands, the
face should go quiet again within a known time. Even an animating face should stay under a fixed
operation budget per frame. Faster frames help, but they are a second-order win. What matters more
is how many frames, wakeups and operations happen per wall-clock minute, and whether each one was
needed.

This document proposes how to **see** that, **assert** it in CI, and **measure whether a fix
worked**. It builds on what already exists:

- [`:rc-player-trace`](../../rc-player/trace) and [RC_PLAYER_PROFILING.md](RC_PLAYER_PROFILING.md):
  `androidx.tracing` 2.x to Perfetto on JVM/Android, User Timing on Wasm, and the common-code
  `RcTraceRecorder`.
- The Macrobenchmark setup in [`rc-player/baselineprofile`](../../rc-player/baselineprofile), on
  `androidx.benchmark` 1.5.0.
- The catalog corpus (`scripts/rc-catalog-corpus/corpus/`) and the `renders/` A/B evidence
  workflow.

## 1. What the player does today, and what we cannot see

The CMP player (`RcFrameScheduler.kt`) already tries to idle. Frames come from a small set of
`LaunchedEffect` loops:

| Source | Code | Cadence |
| --- | --- | --- |
| Continuous clock | `needsContinuousFrames` loop (`withInfiniteFrameNanos`) | every vsync while the document reads a continuous clock. Drops to per-second after `QUIET_FRAMES_BEFORE_IDLE = 3` frames without such a read |
| Float animation | `floatAnimationLoop` | every vsync while `hasActiveFloatAnimations`, then stops |
| Clock tick | `tickMillis` loop: `delay(period - now % period)` | 1/s on the boundary for a document reading whole seconds; 1/min on the minute for one reading only minutes, hours or the calendar. Drops a level after `QUIET_TICKS_BEFORE_IDLE = 2` ticks without a read at its rate |
| Wake interval | `wakeRequests` (`RcWakeIn`) | one frame after a document-requested delay |
| Next-frame request | `nextFrameRequests` | one frame |
| Named / host values | `LaunchedEffect(state, namedValues)`, `hostChanges`, deferred changes | one recomposition per change |
| Repaint | `state.onRepaint` → `paintVersion` | one draw |
| First frame | `LaunchedEffect(document) { withFrameNanos(recordFrame) }` | once |

None of this is visible in a trace. `rc:drawRoot` and `rc:drawCanvas` tell us that a frame drew,
but not **why** it was scheduled, how much document work it did, or when the player next means to
wake. So today nobody can answer "why did this face draw 60 times between 12:00:01 and 12:00:02?"
without a debugger.

## 2. Instrumentation (`:rc-player-trace` + the players)

Every app that plays a document pays for this instrumentation, not only benchmarks. So the rules
for its cost are a hard requirement of this proposal (§2.5): **zero cost in a release build, and as
close to zero as can be measured in a benchmark build.**

### 2.1 One mark per document frame, with its reason

- **`rc:frame`** (`rc-player.frame`) marks the start of each document frame, where the player calls
  `RcPlayerState.beginFrame`. The per-phase spans that frame opens (`rc:beginFrame`, `rc:drawRoot`,
  `rc:drawCanvas`, …) follow it on the same thread. *As built (P0):* it is an instant
  (`RcTrace.frame`), not a span. A layout document's frame begins in composition and draws later in
  the draw phase, so no single call wraps the whole pass. Frame cost is read from the phase spans.
- **`rc:wake/<reason>`** is an instant emitted **when a scheduling loop resumes**: on return from
  its `delay` or `withFrameNanos`, before any early-exit check. It names the loop. A resumption that
  then exits without asking for a frame still leaves its instant. One case already exists: the
  second-tick loop breaks after `QUIET_TICKS_BEFORE_IDLE` and asks for no frame. So wakes that
  produce no frame are countable. A frame that follows is tied to its wake by the nearest preceding
  instant on the same thread, or by the `reason` argument on `rc:frame`. The reasons come from the table above: `first`, `continuous`, `floatAnimation`,
  `secondTick`, `minuteTick`, `wakeInterval`, `nextFrame`, `namedValue`, `hostChange`, `repaint`, `input`,
  `resize`. There is also `external`: a frame Compose gave us that no player loop requested, such
  as a parent recomposition.
- **`rc:event/<kind>`** (`namedValue`, `hostChange`, `input`) is an instant emitted when an external
  event **arrives**, before any frame handles it. Settle times are measured from this instant, not
  from the frame that applied the event.
- `rc:frame` carries `reason`, `epochMillis` (the `frameEpochMillis` the frame used) and `frameId`
  as arguments. On the JVM and Android these are Perfetto debug annotations, written through
  `androidx.tracing`'s `EventMetadata.addMetadataEntry`. Wasm folds them into the mark name, and the
  recorder keeps them as `RcTraceFrame`. **`epochMillis` matters a lot:** Perfetto timestamps are boot
  time, and "on the second boundary" is a wall-clock property.

### 2.2 Work counters, per frame

These are emitted as counter samples at the end of each `rc:frame`: once the root has drawn, so a
layout document's composition, measurement and every component's canvas are in the frame they
belong to. Each player owns an `RcFrameStats` (`rc-player-trace`) and makes it current around its own work
(its frame's start, its root draw, a host value it applies), so players sharing a scene, or one
embedded in another, count their own work. Once the root has drawn, the player emits one sample of
each counter and starts again from zero. Several players' samples share the counter names,
interleaved in time.

| Counter | Meaning |
| --- | --- |
| `rc:opsExecuted` | operations the draw stream walked, containers and each loop iteration included |
| `rc:exprsEvaluated` | float, integer and colour expressions evaluated |
| `rc:drawCommands` | drawing operations issued to a canvas (shapes, paths, text, bitmaps, meshes); a layout component's own background and border, drawn by its modifiers, are not among them |
| `rc:textMeasures` / `rc:textMeasureMisses` | text layouts the draw stream asked for, and those laid out afresh. `TextMeasurer`'s cache hands back a copy around the same paragraph on a hit, so a paragraph among the 32 most recently used is a hit |
| `rc:bitmapUploads` | bitmaps created while drawing (today, the raster an ink measurement scans); each is uploaded on first draw |
| `rc:offscreenAllocs` | offscreen targets allocated rather than reused from the pool |
| `rc:namedValueWrites` | host values written into the document, counted into the frame that draws them |

### 2.3 Scheduling intent

These are emitted as counters whenever they change.

- **`rc:clockReads`**: 0 means none, 1 means every minute, 2 means every second, 3 means
  continuous. This is the
  player's own classification (`CLOCK_READS_*`).
- **`rc:nextWakeEpochMillis`**: when the player has decided to wake next. Every loop that `delay`s
  sets it. `Long.MAX_VALUE` means it is waiting on an external event. An external event voids the
  value, and the player declares a new one once it has handled the event.
- **`rc:activeAnimations`**: the count behind `hasActiveFloatAnimations`.

With these, a trace shows the player's **intent** ("asleep until 12:01:00.000") alongside its
**behaviour**. A wake that comes before the declared intent is a bug in itself.

### 2.4 Recorder changes

`RcTraceRecorder` needs three changes:

1. **An injectable clock.** Today it hard-wires `TimeSource.Monotonic`. The deterministic lane
   needs virtual time.
2. **Counters as a time series** rather than the last value per name (`counters: Map<String,
   Long>`).
3. **Instants and counters in `toChromeTraceJson`**, so the JVM lane's timelines open in Perfetto UI
   with the same names as a device trace.

### 2.5 Cost to every player user

**What tracing costs today.** Each `rcTrace` site costs one read of `RcTrace.recorder` plus one
`Tracer.global.isCategoryEnabled(category)` call. That is cheap, but it is not free: the category
check is a virtual call into whatever tracer the process installed, and on Android it reaches the
platform's atrace enable state. The player has about 16 such sites, most of them per frame or per
canvas. This proposal must not multiply that cost by adding a check **per operation**.

The design follows six rules.

1. **One gate per frame, not per operation.** `rc:frame` reads the gate once:
   `RcPerf.counting`, a plain `@JvmField` static boolean, set from `RcTrace.isEnabled(FRAME)` at
   frame start. Every counter in §2.2 is accumulated in a per-frame `RcFrameStats` that already
   exists only when the gate is on. When the gate is off, nothing in the operation, expression or
   draw loops changes. Where a counter needs a hook inside a hot loop, it is one
   `if (stats != null) stats.ops++` on a local captured once per frame. That is a predictable,
   never-taken branch with no memory traffic.
2. **Count without hooks where possible.** Most counts can be derived after the frame instead of
   per operation: operations walked from the draw stream's index range, draw commands from the
   canvas recorder, text measures from the existing cache's own hit/miss fields. Only expression
   evaluations need a counting hook in the evaluator.
3. **Nothing allocates when off.** Wake reasons are an `Int` the scheduling loops write anyway (one
   field store). The `rc:wake/<reason>` names are a precomputed `const val` table, never string
   concatenation. No lambdas, no boxing, no `RcTraceSpan`. A Lane A test asserts this directly: run
   10,000 idle frames with tracing off, then assert that
   `ThreadMXBean.getThreadAllocatedBytes` grew by 0 bytes inside `rc:frame`, and that the frame cost
   matches `main` within the noise band.
4. **Release builds can remove it entirely.** Before P0, `RcTrace.begin`, `instant` and `counter`
   each read `recorder` and called `RcTracePlatform.isEnabled` directly, without going through
   `RcTrace.isEnabled`, so a rule on `isEnabled` alone would have stripped nothing. *As built (P0):*
   **`RcTrace.isEnabled(category)` is the one gate**, and every emission entry point checks it first:
   - `rcTrace` is `if (!RcTrace.isEnabled(category)) return block()` before it reaches `begin`;
   - `begin`, `instant`, `counter` and `frame` return immediately when the gate is false;
   - the player's scheduling instrumentation (`RcFrameScheduleTrace`) checks it before doing
     anything else, including recording the pending reason;
   - the per-frame work counters are gated on it too: `RcFrameStats.current` is set only when the
     gate is on at frame start, and every counting site reads it into a local and branches on
     `null`.

   `:rc-player-trace` ships an **opt-in** rules file, `rc-player/trace/rc-player-no-trace.pro`, that
   apps add to their release build type:

   ```proguard
   -assumevalues class ee.schimke.composeai.rcplayer.trace.RcTrace {
     boolean isEnabled(java.lang.String) return false;
   }
   ```

   R8 then removes every counting branch and every span/instant/counter emission as dead code. The
   release dex check in item 4 verifies this against the real emission path: it looks for no
   `RcTracePlatform` or `RcTraceRecorder` references at `rcTrace` call sites. A test that only checks
   the gate method would not catch a missed path. It is opt-in, not a consumer
   rule, because a consumer rule would also apply to the `benchmark` build type. That build type is
   minified too (Macrobenchmark requires non-debuggable, release-like builds), and a consumer rule
   cannot be undone there. Without the rule, the residual cost is the current one: one static
   boolean read per frame, plus today's per-site category check. The release lane of the Wear
   benchmark host applies the rule, and a check asserts the `RcPerf` call sites are gone from the
   dex (`apkanalyzer dex code` / R8 mapping).
5. **Benchmark builds stay close to zero.** Emission happens once per frame at frame end: one
   `rc:frame` slice, one wake instant and about 8 counter samples. Nothing is emitted per
   operation, and there is no per-operation span anywhere. Macrobenchmark measurements are split by
   what overhead can distort:
   - **Counts** (frames, wakes, operations per frame, settle) use everything on. Overhead does not
     change a count.
   - **Time and power** use only `rc:frame` and `rc:wake/*`, with the work counters off through a
     second category, `rc-player.frame.stats`. A Perfetto config can then enable the cheap slice and
     drop the counters.
   - **Overhead itself** is a pair of benchmarks: tracing off and everything on, on the same
     fixture and device. The budget is **< 1% of frame CPU time and < 2 µs per frame** on a Pixel
     Watch-class device. Going over it fails the nightly job.
6. **Wasm and Apple are unchanged.** Wasm still emits nothing unless the host opts in
   (`?rcTrace=1`). On Apple targets the platform tracer is a no-op, so only an installed recorder
   pays.

The rest of §2 is written against these rules. Lane A's pixel hashing, damage area and allocation
measurement live in the **test harness**, not in the library, and cost the library nothing.

## 3. Three lanes, one budget

```
               ┌──────────── budget spec (per document / scenario) ────────────┐
               │  cadence · quiet windows · settle time · ops/frame · memory   │
               └───────────────┬───────────────────────┬───────────────────────┘
                               │                       │
   A. JVM virtual-time lane    │  B. Wear Macrobenchmark lane   C. Trace analyser
   exact counts, every PR      │  real device/emulator, nightly  any .perfetto-trace
   RcTraceRecorder             │  Perfetto + TraceMetric (SQL)   same SQL, CLI + report
```

The budget is written once. Lane A checks it exactly and cheaply. Lane B checks it on real
hardware, where time and power are real. Lane C runs the same queries on any trace, including a
field trace from a real watch, so a human can find out *why* a budget failed.

### Lane A: deterministic JVM lane (the workhorse)

This is a JVM test harness, `:rc-player-perf` with `jvmTest` support:

- It hosts `RcComposePlayer` under `runComposeUiTest` / `ImageComposeScene` with
  `mainClock.autoAdvance = false`. Driving `mainClock` drives `withFrameNanos` **and** the `delay`s
  in the tick and wake loops.
- It provides `LocalRcTimeSource` from the same virtual clock. That is the `latestTimeSource` the
  loops read for boundary alignment. Starting time is configurable. watchface-remote's `FrozenClock`
  / `clockAt` already does this for single frames.
- It installs an `RcTraceRecorder` on the virtual clock.
- It **simulates minutes in milliseconds**: advance 5 virtual minutes and collect every
  `rc:frame`.

Because time is virtual, the counts are **exact and repeatable**. "Zero frames between 12:00:01.016
and 12:00:01.984" is an `assertEquals`, not a threshold. This lane runs on every PR in seconds. It
owns the cadence, quiet-window, settle and ops-per-frame assertions.

It can also do two things a device cannot do cheaply:

- **Detect wasted frames.** Rasterise each frame at 1× and hash it. A frame whose pixels equal the
  previous frame's (with no input pending) is a **wasted frame**. That one number catches most
  scheduling bugs: tail frames after an animation, ticks for a clock no longer shown, and
  re-composition on a named value that did not change what is drawn.
- **Measure damage area.** Diff consecutive frames and report the changed bounding box as a
  fraction of the screen. A seconds face that repaints 100% of pixels to move a 40 px digit shows
  where partial redraw or layering would pay off.

It also gives us **allocation per frame**: `ThreadMXBean.getThreadAllocatedBytes` around
`rc:frame`. An idle frame should allocate nothing, because every GC is a CPU wake.

### Lane B: Wear Macrobenchmark lane (the truth)

This needs two new modules, modelled on `rc-player/baselineprofile/{host,generator}`:

- **`:rc-player-benchmark-host`**: a Wear OS app (minSdk 30, round 454 px). It plays a fixture
  full-screen in either the **CMP player** or the **AndroidX player**
  (`third_party/remote-compose-player`), chosen by an intent extra. It exposes a debug broadcast
  that sets named values (`watchface.ambient`, `watchface.complication.<slot>.<field>`,
  `watchface.inset.bottom`, …). That makes "complication data changed" and "enter ambient"
  scriptable from the benchmark without a real system watch face.
- **`:rc-player-benchmark`**: a `com.android.test` module with `MacrobenchmarkRule` tests.
  - **Metrics:**
    - `FrameTimingMetric` for jank during animations.
    - `PowerMetric` (energy and power) on devices with power rails.
    - `TraceSectionMetric("rc:frame", Mode.Count/Sum)`.
    - **custom `TraceMetric` subclasses** that run the SQL from Lane C through
      `androidx.benchmark.traceprocessor`. That is how "frames between seconds" becomes a
      Macrobenchmark metric with min/median/max over iterations.
  - **Assertions** run after `measureRepeated`, on the metric results. Counts are exact. Times use
    thresholds against a committed baseline.
  - **Long quiet windows.** Each scenario idles 60–120 s per iteration. Most of the energy signal
    is in the idle time, so short iterations would hide it.
  - **Emulator vs device.** CI runs the emulator for **counts only**, using the
    `baseline-profiles.yml` emulator recipe. Timing and power run nightly or manually on a physical
    watch. Emulator timing is not evidence.

Beyond our own player, a Perfetto system trace on a real watch also captures `sched`, `cpu_freq`,
`power/suspend` and the system's own watch-face rendering. That is where we confirm the player
never *prevents suspend*. A `delay` that wakes a coroutine without drawing still costs a CPU
wakeup, so Lane B also counts `rc:wake/*` instants that are **not** followed by an `rc:frame`.

### Lane C: trace analyser (diagnosis)

`scripts/rc-perf/` holds:

- **`queries/*.sql`**: the canonical definitions, shared with the Lane B `TraceMetric`s.
- **`analyze.py <trace> [--budget face.perf.toml]`**, built on Perfetto's Python `TraceProcessor`.
  It produces a markdown report:
  - frames per second and per minute, split by wake reason;
  - the quiet windows found and the longest one;
  - settle times after each `rc:event/*` instant;
  - an ops-per-frame histogram and the top 10 most expensive frames, with their reasons;
  - wakeups without frames;
  - when the budget is given, a pass/fail table.

Lane A writes Chrome-JSON and Perfetto files with the same names, so the analyser runs on CI
output, Macrobenchmark output and hand-captured traces alike.

Example query: frames that land away from a second boundary, which should be zero for a seconds
face.

```sql
-- rc:frame carries epochMillis (as an arg, or a same-ts counter: see §2.1)
SELECT s.ts, s.dur, a.int_value AS epoch_ms, w.name AS reason
FROM slice s
JOIN args a ON a.arg_set_id = s.arg_set_id AND a.key = 'debug.epochMillis'
LEFT JOIN slice w ON w.name GLOB 'rc:wake/*' AND w.ts BETWEEN s.ts - 20e6 AND s.ts
WHERE s.name = 'rc:frame'
  AND (a.int_value % 1000) BETWEEN 20 AND 980;   -- tolerance window: ±20 ms of the boundary
```

Example query: settle time after a complication value lands. It is anchored to the
`rc:event/namedValue` instant the player emits when the value **arrives** (§2.1), not to the frame
that applied it. It ignores frames that the face's baseline cadence would have drawn anyway
(`secondTick`, `minuteTick`, `continuous`, `wakeInterval`). A once-a-second face therefore settles as soon as the
update's own frames stop. An update that is applied in a single frame settles in that frame's
duration, not NULL.

Each frame is classified by the `reason` recorded **on that frame**, not by whichever wake instant
happens to fall in a window before it. Otherwise, at 60 Hz, the next baseline `continuous` frame
would be attributed to the preceding update. Where the tracer has no slice arguments (§2.1
fallback), the player emits a monotonically increasing `rc:frameId` counter on both the wake and
the frame, and the query joins on that id instead of on time.

```sql
WITH events AS (
  SELECT ts FROM slice WHERE name = 'rc:event/namedValue'
),
update_frames AS (           -- frames whose OWN recorded reason is the update or what it set moving
  SELECT f.ts, f.dur FROM slice f
  JOIN args r ON r.arg_set_id = f.arg_set_id AND r.key = 'debug.reason'
  WHERE f.name = 'rc:frame'
    AND r.string_value IN ('namedValue', 'hostChange', 'floatAnimation', 'nextFrame')
)
SELECT e.ts,
       (SELECT MAX(u.ts + u.dur) FROM update_frames u
         WHERE u.ts >= e.ts
           AND u.ts < COALESCE((SELECT MIN(n.ts) FROM events n WHERE n.ts > e.ts), e.ts + 10e9)
       ) - e.ts AS settle_ns
FROM events e;
```

## 4. The budget spec

A budget sits next to each fixture, for example `digital-seconds.perf.kts` (a Kotlin DSL, so Lane
A evaluates it directly and it exports to TOML for Lane C):

```kotlin
rcPerfBudget("digital-seconds") {
  scenario("interactive", duration = 60.seconds) {
    frames { exactly(1).perSecond().alignedTo(secondBoundary, tolerance = 20.milliseconds) }
    wakeReasons { only(SecondTick) }
    quiet { between(secondBoundaries) }            // nothing between ticks
    opsPerFrame { max(350) }
    allocationPerIdleFrame { max(0.bytes) }        // Lane A only
    wastedFrames { max(0) }                        // Lane A only
  }
  scenario("ambient", start = "12:00:30", duration = 5.minutes) {
    setNamedValue("watchface.ambient", 1f, at = 0.seconds)
    frames { atMost(1).perMinute().alignedTo(minuteBoundary) }
    quiet { between(minuteBoundaries) }
    wakeReasons { none(Continuous, FloatAnimation) }
  }
  scenario("complication update") {
    setNamedValue("watchface.complication.top.value", 72f, at = 2.seconds)
    afterEvent { settlesWithin(1500.milliseconds); framesAtMost(100) }
  }
  scenario("system inset animation") {
    setNamedValue("watchface.inset.bottom", 0.33f, at = 1.seconds)
    afterEvent {
      settlesWithin(animationDuration + 3.frames)   // QUIET_FRAMES_BEFORE_IDLE is visible here
      opsPerFrame { max(600) }
      jank { maxPercent(1) }                       // Lane B only
    }
  }
}
```

These are the primitive assertions. Each is a Lane A predicate and a Lane C query.

| Assertion | Meaning |
| --- | --- |
| `frames.perSecond / perMinute` + `alignedTo` | cadence, with boundary alignment in wall time |
| `quiet.between(boundaries)` / `quiet.for(window)` | no `rc:frame` **and** no `rc:wake/*` in the window |
| `wakeReasons.only / none` | which loops may run in this scenario |
| `afterEvent.settlesWithin` | last `rc:frame` minus event time |
| `afterEvent.framesAtMost` | total frames the event may cost |
| `opsPerFrame` / `exprsPerFrame` / `drawCommandsPerFrame` | max and p95 work per frame |
| `wastedFrames`, `allocationPerIdleFrame`, `damageArea` | Lane A rendering-side checks |
| `memory.afterLoad / steadyState` | heap, bitmap and offscreen bytes (Lane B: `MemoryUsageMetric`) |
| `nextWakeHonoured` | no **scheduled** frame (`secondTick`, `minuteTick`, `wakeInterval`, `continuous`) earlier than the `rc:nextWakeEpochMillis` the player declared. Frames answering an `rc:event/*` (`namedValue`, `hostChange`, `input`, `repaint`, `resize`) are exempt: an external event cancels the previous promise, and the player re-declares its next wake after handling it |

### Expected cadence from the document

The budget can often be **inferred** from the document rather than written by hand. A static pass
over the linked document can work out:

- which time variables it reads, at what granularity (continuous, second or minute);
- which animations exist and their durations;
- which named values it listens to.

Together these give an *expected cadence*. A corpus sweep (section 6) compares expected with
observed. That separates two kinds of bug:

- **player bug**: the document needs only 1/s but the player drew at 60 Hz;
- **document bug**: the document reads continuous seconds to draw a digit that changes once a
  second. `rc/seconds-trail` is the known case. A lint should name it, and UI Builder could show
  "this face wakes 60×/s in interactive" next to the WFF memory budget.

## 5. Measuring the effect of a fix

`scripts/rc-perf/ab.sh <base-ref> <head-ref> [fixtures…]` runs Lane A on both refs and writes
`renders/perf-ab/<fixture>.md`, a before/after table per scenario:

| scenario | frames/min | wakes/min | wasted | ops/frame p95 | settle | alloc/idle frame |
| --- | --- | --- | --- | --- | --- | --- |
| digital-seconds · ambient | 61 → **5** | 61 → **5** | 56 → **0** | 310 → 310 | — | 1.2 KB → **0** |

It also writes the Perfetto/JSON timelines for both sides. This mirrors the existing
render-evidence rule, which this proposal extends: **a PR that changes frame scheduling, invalidation
or evaluation cost carries the perf A/B table** in its description, the way a PR that changes
pixels carries `render-ab.sh` images. Lane B is the follow-up confirmation for changes that claim a
time or power win. Its baselines are committed as JSON, and the nightly job flags regressions
beyond the noise band using Macrobenchmark's per-iteration distributions.

## 6. Fixtures and sweeps

- **Hand-written fixtures.** These live in `rc-player/perf/fixtures/` and are exported from
  watchface-remote so they track the real primitives:
  - digital with seconds;
  - digital HH:MM;
  - analog with a ticking seconds hand;
  - analog with a sweeping seconds hand (continuous by design);
  - ambient-only;
  - three-complication face;
  - the adaptive-layout pose animation (`watchface.inset.bottom`, `…complication.<slot>.expanded`);
  - `rc/seconds-trail` (a known continuous reader).
- **Corpus sweep.** Run Lane A in nightly CI over every document in
  `scripts/rc-catalog-corpus/corpus/` with the inferred budget. Output one row per document: expected
  cadence, observed cadence, wasted frames per minute, and ops per frame. This finds the documents
  and the player paths that never idle. The same sweep caught the "every `remote-m3` button
  keeps a spring loop alive" class of bug the float-animation loop now avoids.
- **Two players.** Lane B runs every fixture in both the CMP and AndroidX players. Matching cadence
  is a conformance property (see [RC_CONFORMANCE.md](RC_CONFORMANCE.md)). A difference is either a
  bug or a documented divergence.

## 7. What else to measure

Beyond the four examples in the brief:

1. **Tail frames after settle.** `QUIET_FRAMES_BEFORE_IDLE = 3` and `QUIET_TICKS_BEFORE_IDLE = 2`
   are deliberate costs. Measure them per scenario so changing them is a measured decision.
2. **Wakeups without frames.** Coroutine `delay`s, `wakeIntervalSeconds` timers and host polling
   all cost a CPU wake even when nothing draws. Count them separately.
3. **Ambient correctness, not just cadence.**
   - **Lit-pixel ratio**: WFF expects ≤ ~15% lit in ambient. Lane A computes it from the
     rasterised frame.
   - **No colour in ambient**, where required.
   - **No animation running in ambient.**
   - **The transition into ambient completes in one frame.**
4. **Ambient → interactive wake latency.** Measure from the ambient-off event to the first
   fully interactive frame. Users see this every time they raise their wrist.
5. **Document load cost**: `rc:decode`, `rc:link`, `rc:layoutTree`, image and font decode. This
   covers time, and also peak memory against the WFF active and ambient memory budgets that UI
   Builder already estimates. It matters for watch-face switch and Watch Face Push install.
6. **Steady-state memory and leaks.** In an hour-long soak (Lane B, nightly), heap, bitmap bytes and
   `RcOffscreenTargetPool` size should be flat.
7. **CPU time, not wall time.** On a watch, thread CPU time and the CPU frequency a frame ran at
   (Perfetto `thread_state`, `cpu_freq`) say more about battery than frame duration does.
8. **Expression hot spots.** Track evaluations per expression id across a run. Most cost
   concentrates in a few expressions, and these are the ones a document author can change.
9. **Text-measure cache effectiveness.** Track the hit rate per frame. A seconds face should not
   re-measure static text every tick.
10. **Invalidation precision.** When a named value changes, which components re-evaluate or redraw?
    Measure the ratio of drawn components to components that depend on the value.
11. **Tap latency on complications**: input to the `rc:actions` span to the next frame.
12. **Instrumentation overhead** is a gated metric with its own budget, not a footnote (§2.5):
    - zero allocation and no slowdown against `main` with tracing off (Lane A);
    - no `RcPerf` call sites left in a release build that applies `rc-player-no-trace.pro`;
    - < 1% frame CPU with everything on (Lane B).
13. **Thermal and long-run drift.** In a 30-minute animation loop on a device, check that frame
    cost does not climb.

## 8. Phasing

| Phase | Deliverable | Gate |
| --- | --- | --- |
| **P0** | §2 instrumentation (`rc:frame`, `rc:wake/*`, the work counters, `rc:nextWakeEpochMillis`), built to the §2.5 cost rules, with the zero-allocation-when-off test and an off-vs-`main` frame-cost check. `RcTraceRecorder` with an injectable clock and counter series. Lane A harness with 4 fixtures (digital seconds, digital HH:MM, ambient, complication update). Baselines recorded, nothing fixed yet. | the harness's own tests |
| **P1** | Budget DSL with the §4 assertions (built; see P1 status). `wastedFrames` and damage area (built), allocation per frame. Corpus sweep report. `ab.sh`. PR rule for scheduling changes. | Lane A in `check` for fixtures with a budget |
| **P2** | `:rc-player-benchmark-host` + `:rc-player-benchmark`. Shared SQL as `TraceMetric`s. The tracing-overhead benchmark pair and the release dex check (§2.5). Emulator CI job for counts. Device runbook for power and timing. | nightly, non-blocking at first |
| **P3** | `analyze.py` report. Inferred budgets from static document analysis. Lint for continuous-clock reads that only need second granularity. Expected-cadence surfaced to UI Builder / watchface-remote. | — |

P0 and P1 need no device and catch the scheduling bugs that matter most. P2 turns counts into
milliwatts.

## P0 status and first baselines

These are built: the gate and recorder changes, `rc:frame`, `rc:wake/*`, `rc:event/namedValue`,
`rc:clockReads` and `rc:nextWakeEpochMillis`, and the Lane A harness with five fixtures
(`rc-player/compose/src/jvmTest/.../perf/`). The per-frame work counters of §2.2 are built
too, tested by `RcFrameWorkCountersTest`. The first baselines on virtual time:

| Fixture | Needs | Measured | |
| --- | --- | --- | --- |
| static | 1 frame | 1 frame, then 0 frames and 0 wakes over 60 s | ✓ |
| seconds | 1 frame/s on the boundary | 1 wake and 1 frame/s on the boundary, each showing its own second | ✓ |
| minutes (HH:MM, ambient) | 1 frame/min | 1 wake and 1 frame/min, on the minute | ✓ |
| date (day of month) | 1 frame/min, to catch midnight | 1 wake and 1 frame/min | ✓ |
| continuous | every vsync | every vsync | ✓ |
| complication update | settle fast, then quiet | 1 frame in the vsync the value lands, then quiet | ✓ |
| wake-in (`RcWakeIn` 2 s) | 1 frame per wake | 1 frame per wake, every 2 s on the dot | ✓ |
| impulse (next-frame chain) | 1 frame per requested frame | 1 frame per vsync, the first on the vsync after the first draw | ✓ |

The seconds face first measured **2 frames/s**. The tick loop bumped its invalidation after the
tick's frame had returned, so a second frame one vsync later drew the same second again. The work
counters put a price on that frame. With one expression and one label (`labelledSecondsFace`), it
walked all 5 operations again, issued both draws and asked for the label's layout again. It skipped
only the expression, whose value for that second was already known. The bump is now written inside
the tick's frame callback, so that frame's composition and draw apply it, and each tick draws once.
`eachTickDrawsItsOwnSecondInOneFrame` checks that the one frame shows the tick's second, on a plain
canvas and inside a layout tree.

The wake-interval and next-frame loops had the same late bump, and a second cost on top. A draw's
`RcWakeIn` or next-frame request was written to snapshot state that composition read (each loop's
`LaunchedEffect` key), so making the request recomposed the player and drew the frame again. A
wake-in face drew **3 frames per wake**: the wake, the late bump and that recomposition. Because
its next delay started only after those frames, every 2 s wake also drifted 16 ms later than the
one before. Both loops now invalidate inside their frame callback. The requests travel through a
flow and a channel that only the loops read. A wake-in face draws once per wake, on its interval,
and a next-frame chain starts one vsync sooner.

The minutes face first measured **60 wakes and 60 frames/min**. The player sorted clock reads into
none, per-second and continuous, so a face that read only minutes was ticked every second. A
per-minute level now sits below per-second. Whole seconds (`TIME_IN_SEC`, `EPOCH_SECOND`) and time
attributes ask for a tick each second. Minutes, hours, the calendar fields and the UTC offset
change at most once a minute, on the minute, so they ask for a tick each minute. A face reading both
ticks every second, and one that stops showing seconds drops to minutes after two quiet ticks.

`RcIdleBudgetTest` asserts the budget where it is met. Where it is not, it pins the baseline, so a
fix shows up as a deliberate change to the expected number.

## P1 status: wasted frames and the budget DSL

Lane A now compares each render's pixels with the render before. `RcIdleRun.damage` holds the
changed bounding box as a fraction of the screen, and `wastedRenders` lists the renders that
changed nothing. The §4 DSL is built as `rcPerfBudget` (`perf/RcPerfBudget.kt`), and every fixture
has a budget (`perf/RcIdleBudgets.kt`) that `RcPerfBudgetTest` plays. It supports these
assertions:

- `frames { exactly(n) / atMost(n) / between(a, b) .perSecond() / perMinute() / every(period)
  .aligned(within) }`
- `quiet { after / between / betweenTicks(period) }`
- `wakeReasons { only / none }`
- `afterEvent { settlesWithin; framesAtMost }`, measured from each `setNamedValue`
- `opsPerFrame` / `exprsPerFrame` / `drawCommandsPerFrame { max; p95 }`
- `wastedFrames { max / exactly }`
- `damageArea { max; p95 }`
- `nextWakeHonoured()`

A budget takes its document as an argument, and `start = "12:00:30"` sets the wall clock. `check()`
returns every violation in one run instead of stopping at the first. The budgets run in
`:rc-player-compose:jvmTest`, so they are part of `check`. Still to do from §4:
`allocationPerIdleFrame`, `memory`, and the TOML export for Lane C.

The pixel check found a wasted frame on its first run. Every face that reads the clock drew a
second frame at 16 ms, with reason `external`, whose pixels matched the first frame; faces that
read no clock (static, complication, wake-in) did not. The first draw raises `clockReads` from none.
Two places read that value: composition, to key the tick and continuous loops, and the root draw
itself, whose `noteClockReads()` compared against it. Raising it therefore redrew the frame at the
unchanged time. Now the loops follow `clockReads` through `snapshotFlow` and the draw reads it
unobserved, so every budget holds `wastedFrames { max(0) }`.

Wasted frames also tell a player bug from a document bug. The wake-in fixture's 4 wakes and the
impulse fixture's roughly 60 frames all draw identical pixels, because those documents ask for
frames that show nothing new. Cadence is what the document asked for, and only the pixels show it
was wasted.

## Open questions

- **Category-check cost on Android.** How much does `Tracer.global.isCategoryEnabled` cost on
  Android with no driver installed? If it is measurable, sample it once per frame for all sites, not
  per `rcTrace` call. That would cut today's cost as well.

- **Trace args — answered.** `androidx.tracing` 2.0.5's `Tracer.instant` and `beginSection` take an
  `EventMetadata` block (`addMetadataEntry` for string, long, double and boolean), so `rc:frame`
  carries its arguments directly and the queries can join on `arg_set_id`.
- **Coverage of production watch faces.** On a real watch, a published RC/WFF face is rendered by
  the system, not by this player. Lanes A and B bound *our* players. Only a system Perfetto trace
  on a device shows the production renderer. Lane C's queries need only the span names *we* emit,
  so the system renderer is covered only to the extent it emits comparable sections.
- **Virtual time — answered.** Lane A does not use `runComposeUiTest`. It builds an
  `ImageComposeScene` on a `StandardTestDispatcher`, so the player's `delay`s follow the test
  scheduler. It renders a vsync only when `hasInvalidations()` says the scene has work, and it stamps
  the wall clock and the recorder from the same scheduler (`RcIdleHarness`).
