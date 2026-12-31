# Particles as in Compose Foundation (`RemoteParticlesState`, `RemoteModifier.particles`)

The [`Particles`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/Particles.kt)
sample drawn by the CMP player at 720x720 and a density of 2: snow and a fire from emitters, and a
burst of sparks at each tap.

- `sample.png`: a third of a second after the second of two taps.
- `sample.gif`: seven seconds of it at 360x360 and 15 frames a second.

`SamplesTest` draws the still: `./gradlew :rc-feature-samples:test --tests '*SamplesTest*'
-Prc.samples.renders=<directory>`.
