# Size-change animation oracles

Reference runs of AndroidX remote-core's compositional layout path (`LayoutManager.COMPOSITIONAL_MEASURE`,
the default since androidx-main 02ee036d85c7) for layout size and position animation. The Swift player's
tests replay the same documents and inputs and compare their bounds with these tables, frame by
frame.

## Documents (`<case>.rc`)

Each document is 100 x 100 px and names measure version 5 (`COMPOSITIONAL_MEASURE`) in its header. It declares a float named `USER:v` (id 80) that the host writes.
Box 10 sits in a column (a row for `row-shift`), and `USER:v` sets one of its sizes. Box 10 has no
`AnimationSpec` of its own, so AndroidX animates it with the default: 300 ms, `CUBIC_STANDARD`.

| Document | Content |
|---|---|
| `width.rc` | Box 10: width `USER:v` (starts at 0), height 5. |
| `height.rc` | Box 10: width 20, height `USER:v` (starts at 10). |
| `row-shift.rc` | A row: box 10 (width `USER:v`, starts at 10; height 10), then box 11 (20 x 10). |
| `width-disabled.rc` | As `width.rc`, but box 10 carries `AnimationSpec` id 0 (`AnimationSpec.DISABLED`). |
| `density-between.rc`, `density-mid.rc` | As `width.rc`, but the width is `EXACT_DP` and starts at 10 dp. |
| `new-doc-mid-next.rc` | As `width.rc`, but `USER:v` starts at 50. |
| every other `.rc` | The same bytes as `width.rc`, one file per case. |

## Cases

Frames are numbered from 1. A write "before frame N" happens after frame N-1 is painted.

| Case | What the host does |
|---|---|
| `width` | Writes 16 before frame 2 and 100 before frame 8. |
| `height` | Writes 40 before frame 2. |
| `row-shift` | Writes 50 before frame 2; box 11 moves right. |
| `width-disabled` | As `width`, on the document whose box never animates. |
| `width-retarget` | Writes 16 before frame 2 and 100 before frame 4, while the first change is still animating. |
| `clock-back-mid` | Writes 16 before frame 2; the clock goes back from 300 ms to 100 ms on frame 5, mid-animation. |
| `clock-back-after-end` | As `width`; the clock goes back from 500 ms to 0 on frame 7, after the first animation ends. |
| `clock-jump-mid` | Writes 16 before frame 2; the clock jumps 10 s forward on frame 5, mid-animation. |
| `clock-jump-idle` | As `width`; the clock jumps 10 s forward on frame 7, while nothing animates. |
| `density-between` | No writes; density goes from 1 to 2 before frame 2. |
| `density-mid` | Writes 30 dp before frame 2; density goes from 1 to 2 before frame 4, mid-animation. |
| `anim-off-mid` | As `width`; the host calls `RemoteContext.setAnimationEnabled(false)` before frame 4 and leaves it off. |
| `new-doc-mid` | As `width`; before frame 4 the host opens `new-doc-mid-next.rc` in a new `CoreDocument` on the same context. |
| `reopen-mid` | As `width`; before frame 4 the host opens the same bytes again in a new `CoreDocument`. |

## Tables (`androidx-compositional-<case>-<variant>.tsv`)

| Variant | Clock | Host animation switch |
|---|---|---|
| `step100` | 0, 100, 200 ms, ... (frame f reads (f-1) x 100 ms) | on |
| `step0` | Frozen at 0 on every frame. | on |
| `clock` | The case's own schedule, listed in the header (`clock-*` cases only). | on |
| `-contextAnimOff` suffix | As the variant before it. | off for the whole run (`RemoteContext.setAnimationEnabled(false)`) |

`width`, `height`, `row-shift`, `width-disabled` and `width-retarget` have `step100`, `step0` and
`step100-contextAnimOff`. The other cases have `step100` (or `clock`) and the same with
`-contextAnimOff`.

Each table has 12 frames and this layout:

```
# androidx-compositional width step=100ms animationEnabled=true writes={2=16.0, 8=100.0}
frame	clockMs	paints	c10 x,y,w,h
1	0	1	0,0,0,5
...
4	300	1	0,0,7.32,5
```

- Line 1: `#`, the producer, the document's case name, then `step=<ms>ms` or `clockMs=[...]`,
  `animationEnabled=<true|false>`, `writes={frame=value, ...}` and, for every case except the first
  five, `density={frame=density, ...}`. Tests read the host inputs from this line.
- Line 2: the column names, tab-separated.
- Then one row per frame: `frame`, `clockMs` (the document clock), `paints` (always 1), then
  `x,y,w,h` in px for each recorded component (`c10`, and `c11` for `row-shift`). Whole numbers
  are printed bare, others with two decimals.

## Tests that read them

`NativeLayoutMotionOracleTests` replays the width, height, row-shift, width-disabled,
width-retarget and clock tables through the native UIKit player's real views. The rest wait for the
change that implements their rule: `anim-off-mid` (the host animation switch mid-motion),
`new-doc-mid` and `reopen-mid` (a new document mid-motion), and the density tables, where the
native player's density handling differs from AndroidX even with animations off.

## Idle writes land a frame late in AndroidX

A write made while nothing animates is laid out on the next paint (`width-step100`: 16 written before
frame 2 starts moving at frame 3; 100 before frame 8 starts at frame 9). A write made while a component
animates is laid out on its own paint (`width-retarget`, frame 4), because `CoreDocument.paint` lays out
again after the bounds tick (CoreDocument.java:2468-2477). The native player lays every write out on
its own frame, so a replay hands an idle write over one frame late.

## How they were made

- The tables come from AndroidX remote-core `CoreDocument` at androidx-main `2aaa8d5aa2cf`
  (compositional measure), with no player around it. The generator sets `context.currentTime` for each frame, applies density and
  the animation switch, writes `USER:v` with `RemoteContext.loadFloat`, then calls `paint` and
  records each component's bounds.
- Compared with the earlier legacy-path tables (`eea249910d72`), only `width-retarget-step100` and
  `density-mid-step100` differ: a retarget restarts the clock from the shown bounds
  (ComponentAnimation.java:346-359), where the legacy path kept the old start time.

## Regenerating

The generator is `scripts/size-animation-oracles/src/SizeAnimationOracleGenerator.kt`. Its
standalone Gradle build compiles remote-core (with its tests, for their `TestRemoteContext`) from
an AndroidX checkout.

```sh
# A clean copy of AndroidX compose/remote at the revision the fixtures use.
mkdir <androidx-at-2aaa8d5aa2cf>
git -C <androidx> archive 2aaa8d5aa2cf compose/remote | tar -x -C <androidx-at-2aaa8d5aa2cf>

# From the rc-players root; the build uses JDK 17.
./gradlew -p scripts/size-animation-oracles :core:generateSizeAnimationOracles \
  -PandroidxDir=<androidx-at-2aaa8d5aa2cf> \
  -PoutputDir=<output directory>

diff -r -x README.md Tests/RcNativePlayerUIKitTests/Fixtures/size-animation <output directory>
```

Generated on 2026-12-15 from `2aaa8d5aa2cf`: the build exits 0 and writes the 48 files here
(15 `.rc`, 33 `.tsv`). Copy the output over this
directory only when the AndroidX behaviour is meant to change, and say why in the pull request.
