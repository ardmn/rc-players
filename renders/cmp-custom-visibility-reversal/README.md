# cmp-custom-visibility-reversal — a turned-back CUSTOM visibility restarts its function

AndroidX's `ComponentAnimation` restarts the presence track on every visibility change: the new
`CUSTOM` function is called with a fresh progress that runs 0 → 1 over the spec's duration. The CMP
player drove that progress with a Compose `Transition`, which turns a running animation back with
its interruption spring from where it was. The enter function therefore started half done,
snapped toward 1 within a few frames, and was then dropped, so the component showed whole long
before the enter's duration ended. The player now keys the custom progress on the transition's
segment, so each turn starts a fresh 0 → 1 track. Fades keep Compose's interruption behaviour.

A 30 px red component after a 10 px spacer. Its exit function keeps `width * (1 - progress)` and
its enter function keeps `width * progress`, each drawing a 3 px green bar on the edge. The exit
(300 ms, linear) is turned back half way. Frames, zoomed 4×: half way out; then 0, 50, 100, 150,
200 and 300 ms after the turn.

| | strip |
| --- | --- |
| before | ![before](before-custom-reversal.png) |
| after | ![after](after-custom-reversal.png) |

Before, the enter starts at the exit's half-way width and the function is gone by 150 ms. After,
it wipes in from nothing and reaches the full width when its 300 ms are up, which is what the
reference player draws (`lean_custom_visibility_reversal`).

Regenerate with (the "before" strip comes from the same test run on the previous player):

```
RC_LAYOUT_EVIDENCE_DIR=<dir> ./gradlew :rc-player-compose:jvmTest --tests '*RcCustomVisibilityAnimationRenderTest.writeReversedCustomVisibilityEvidence'
```
