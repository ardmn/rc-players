# CMP `FitBox` hand-over and the no-fit case

Written by `RcFitBoxFilmstripTest` (`RC_FITBOX_FILMSTRIP=<dir>`, run with
`--no-configuration-cache` so the variable reaches the test JVM).

- **`fitbox-swap-*.png`:** a `FitBox` in a 120×60 box, with a red 100 px alternative and a green
  50 px one, each with its own 300 ms fade. A click narrows the `FitBox` to 70 px. The frames are at
  rest, one frame after the click, then +75, +150, +225 and +625 ms. Before, the switch happened at
  once. After, as in AndroidX's `FitBoxLayout`, the red alternative fades out where it was, at its whole
  100 px, while the green one fades in.
- **`fitbox-nothing-fits-*.png`:** a 100×100 `FitBox` with a blue background, whose alternatives are
  200 and 150 px wide. Before, the smallest alternative was drawn over the box anyway. After, the box
  and every alternative are GONE, as in AndroidX, and nothing is drawn.
