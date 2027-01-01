# Player conformance

[Published reports](https://github.com/yschimke/rc-players/tree/reports/conformance) ·
[Nightly runs](https://github.com/yschimke/rc-players/actions/workflows/conformance.yml) ·
[Implement a lane](RC_CONFORMANCE_NEW_PLAYER.md) · [Other platforms](RC_CONFORMANCE_PLATFORMS.md)

A **gold** contains compiled document bytes, a timeline of inputs and checks tied to individual
steps. The runner plays those bytes and compares observations at the requested steps. A successful
nightly workflow means the jobs completed. Open the report to see which checks passed.

## Reproduce a result

Use the player commit in the dated report and the corpus revision from the corresponding
[workflow](../../.github/workflows/conformance.yml). The vendor branch moves. Record both SHAs
when investigating a regression. From a clean player checkout, create the sibling worktree once.

```bash
git fetch origin vendor/androidx-rc-conformance
git worktree add --detach ../rc-players-conformance-spec FETCH_HEAD
git rev-parse HEAD
git -C ../rc-players-conformance-spec rev-parse HEAD
```

```bash
spec="$PWD"/../rc-players-conformance-spec/third_party/rc-conformance-spec/compose/remote/specification/conformance
scripts/agent-gradle.sh :rc-conformance-runner:test :rc-conformance:conformance \
  -Prc.specDir="$spec" -Prc.player=cmp
```

The first task tests the runner. The second plays the corpus. Add `-Prc.filter=particles` for a
category or `-Prc.filter=particle_linear_drift` for a name substring. Keep filtered output
separate from full runs. Full and filtered runs write under `rc-conformance/build/conformance/` by default.
Read `scorecard.md` for totals and `conformance-results.json` for per-step observations,
diffs, images and errors. Each check is also a test of its own: add `-Prc.onChange=fail` to fail on
any change from the recorded results ([the suite](RC_CONFORMANCE_SUITE.md)). For native workers, follow the build steps in the workflow.

| Lane | What runs |
| --- | --- |
| `cmp` | Headless Compose on the JVM with a controlled clock and semantics inspection |
| `native-appkit` | Swift core and the macOS AppKit batch renderer |
| `gpui` | Rust GPUI conformance worker |
| `typescript` | Precomputed results shipped with the corpus. No local replay in this workflow. |

## Read the scorecard

1. Compare core and extended profiles separately. Check errors, skips and suspicious cases
   before interpreting a change in the pass rate. A decode error can prevent every observation
   in a document.
2. Count failed **checks** separately from failed **golds**. One check can produce several
   property diffs. A single animation can contribute hundreds of checks.
3. Inspect raster results separately. The check's `advisory` flag determines whether a mismatch
   affects the verdict. Compare at the reference dimensions and use the antialias-aware pixel
   count against the check's budget. RMSE and raw differences help diagnose a mismatch.
4. Verify that two runs tested the same inputs, steps and expectations. A shared name alone
   cannot establish that. A passing tree or value check says nothing about untested pixels.

### The reference is the corpus, not another player

The [report generator](../../scripts/conformance-report/render-report.mjs) joins golds by name
and lists failures without a scored reference separately. Matching names can still hide changed
expectations. A frame counts as unique only when every selected reference measured the same
step against the same image and tolerance and passed. Missing evidence stays unmatched.

For example, the [December 21 run](https://github.com/yschimke/rc-players/tree/4fbb29ec70b2c2c54b942b9c6de2cdfe1722f270/runs/2026-12-21)
scored 413 documents locally. The bundled TypeScript results covered 364. Of CMP's 50 failed or
errored documents, 21 had no TypeScript entry. Those 21 accounted for 641 of 751 failed binding
checks. The comparison alone missed all 20 failing Lean cases.

## The rule: never trade the player for a number

Reproduce the first disagreement before changing code. Keep the original expectation visible.

| Evidence | Next step |
| --- | --- |
| Decode error | Inspect the byte offset, opcode and format version. Check whether the document uses an extension before changing limits. |
| `STEP_NOT_RUN` or `PROBE_NOT_IMPLEMENTED` | Check timeline dispatch, synthetic frame IDs and observation support in the adapter. |
| Correct state, wrong observation | Fix the probe and add a runner regression test. Report this separately from a player fix. |
| Wrong state or pixels | Reduce to the same document and input sequence in a player test. Compare the first divergent frame. |
| Questionable expectation | Record the corpus revision, evidence and proposed upstream change in [the dispute log](RC_CONFORMANCE_PUSHBACK.md). Keep scoring the check. |

### Reproduce a disputed result

Use `-Prc.filter=lean_state_transition` to compare the active children and the hidden panes,
`-Prc.filter=lean_box` for whole-pixel placement, or `-Prc.filter=modifier_scroll` for omitted
scroll coordinates. Inspect `observed` alongside `diffs`. The [decision log](RC_CONFORMANCE_PUSHBACK.md)
records the evidence in §§20, 28 and 29. The [site data](conformance-pushback.json) defines
optional filters for accepted differences and disputed expectations. These leave raw scores intact.

### Native AppKit text and transition policy

Keep native text wrapping, bitmap interpolation and animation scheduling. Check the requested
state, geometry and final frame before attributing a difference to platform rendering. Document
specific differences such as Core Graphics sampling on a scaled bitmap.

### The raster baselines, and the recorder that stamps them

The [vendor provenance](https://github.com/yschimke/rc-players/blob/vendor/androidx-rc-conformance/third_party/rc-conformance-spec/PROVENANCE.md)
tracks Gerrit revisions, font changes and regenerated expectations. An earlier View recorder
painted resize steps at the initial viewport. Patch set 2 retired the local image correction.
The [recorder analysis and patches](../../renders/conformance-goldens/golden-recorder-analysis.md)
remain useful for diagnosing a regression. Use the images shipped with the selected revision.

## Implementation

The [runner](../../rc-conformance/runner/src/main/kotlin/ee/schimke/composeai/rcconformance/runner/)
owns step accounting, comparison and raster evidence. The
[engine adapters](../../rc-conformance/src/test/kotlin/ee/schimke/composeai/rcconformance/engine/)
own playback and observation. CMP uses semantics to inspect the placed tree. Keep the observation
independent of the expected value and read it before advancing the timeline.

For historical measurements and the retired AndroidX desktop lane, see the
[earlier analysis](https://github.com/yschimke/rc-players/blob/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53/docs/design/RC_CONFORMANCE.md).
