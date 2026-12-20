# Measure version default: 4 against 5 on documents that declare none

Every checked-in `.rc` document — the 701-document catalog corpus
(`scripts/rc-catalog-corpus/corpus`), the CMP, AndroidX-embedded, native Swift, Apple sample,
edit and 3D fixtures, and the `.rc` inputs under `renders/` — played by the CMP player with
`LocalRcDefaultMeasureVersion` 4 (`ENFORCE_CONSTRAINTS`, what every released AndroidX player and
the Android 16 platform player read an undeclared document as) and 5 (`COMPOSITIONAL_MEASURE`, the
CMP and GPUI default since #1191 / #1190, and androidx-main's).

**None of the 816 documents declares `FEATURE_MEASURE_VERSION` (header key 17)**, so every one of
them is laid out by the host's default.

| Verdict | Documents |
| --- | ---: |
| Same pixels under 4 and 5 | 795 |
| **Different** | **1** |
| Animated (draws differently twice under one version, so not compared) | 9 |
| Not decodable by the CMP codec (input-field and 3D fixtures) | 11 |

Per-document verdicts are in [`results.tsv`](results.tsv).

## What differs

### `corpus/buttongroup__ideal__default__compact.rc` — 1,667 px

![buttongroup, measure version 4 on the left, 5 on the right](buttongroup__ideal__default__compact-v4-v5.png)

Two weighted buttons in a row spaced 8 px apart. Measure version 4 shares the whole row between
the weights and then adds the gap: each button is 158 px wide and the pair 324 px, the gap wider
than under version 5, spilling 4 px further out on each side. Measure version 5 shares what the gap
leaves (`CompositionalLinearMeasure`): each button is 154 px and the pair 316 px. This is the
"weights after spacing" change; the other version 5 changes (modifier order such as `width(50).widthIn(100, 200)`,
`SPACE_*` placement, `fillParentMax*` inside a scroll) appear in none of these documents.

Separate frames: [`-v4.png`](buttongroup__ideal__default__compact-v4.png),
[`-v5.png`](buttongroup__ideal__default__compact-v5.png).

## Not compared

Animated, so no single frame compares: the indeterminate circular progress indicators (corpus
`__192dp` … `__240dp`, and the `IndeterminateCircularProgress-400x400.rc` fixture in three places)
and `PressureGaugeCanvasContent-500x500.rc`.

## Reproduce

```
scripts/agent-gradle.sh :rc-player-compose:jvmTest \
  --tests '*RcMeasureVersionDefaultEvidenceTest*' --rerun \
  -Prc.measureVersion.out=/absolute/output/dir
python3 scripts/rc-lane-ab/measure-version-side-by-side.py /absolute/output/dir renders/measure-version-default
```

The output directory must be absolute: the test resolves paths against the module directory.
