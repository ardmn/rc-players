# Lottie fixtures

Three small Lottie animations (`*.json`, written for these tests) and the `.rc` documents
Horologist's Lottie compiler made from them (`*.rc`). `:rc-player-aot-sample` compiles the `.rc`
files in both ahead-of-time modes, and `RcAotLottieTest` checks the compose mode draws what the
player draws at 0, 0.25, 0.5, 1 and 1.5 s, and that each animation moves.

| Fixture | What animates |
| --- | --- |
| `pulse` | an ellipse's scale (and opacity, see below) |
| `spinner` | a rounded rectangle's rotation through 360° |
| `star` | a five-point star's position, over a solid-colour layer |

## How the `.rc` files were made

Horologist's `remotecompose/lottie` is a Lottie *compiler*: `LottieAnimation(json = …)` is a
`@RemoteComposable` that re-emits the animation's layers, shapes and keyframes as Remote Compose
operations over the document's `ANIMATION_TIME`. This repository vendored it once (36e4f32a,
upstream `5a5e0cd`) and later moved it to yschimke/wear-m3-catalog (c302c9fc), so it is not built
here. The fixtures were captured from that snapshot, restored from git history into a throwaway
Android library, under Robolectric with AndroidX's `captureSingleRemoteDocument` at 200 × 200 px and
160 dpi:

```kotlin
captureSingleRemoteDocument(context, RemoteCreationDisplayInfo(200, 200, 160)) {
  LottieAnimation(json = text, modifier = RemoteModifier.fillMaxSize())
}
```

The snapshot needed one change to build against the `remote-creation` this repository pins: inside
`drawWithContent`, `drawContent()` takes an explicit receiver.

## What the compiler leaves out

These are compiler-side, so both players agree on them:

- **Fill colour is static.** An animated `fl.c` fails to decode, so `star` keeps one colour.
- **`pulse`'s opacity keyframes and `star`'s solid-colour layer do not show** in the captured
  documents.

## Compose mode coverage

All three compile in compose mode. The two things they needed are now part of it: float lists
(the keyframe tables, read with `A_DEREF`) and `ANIMATION_TIME`, a frame clock that the
`LocalRcAotAnimationClock` of a package's support file can pin, as `LocalRcAnimationClock` pins the
player's.
