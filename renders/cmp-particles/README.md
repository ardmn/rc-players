# Confetti burst (`ImpulseOperation` + `ParticlesCreate` + `ParticlesLoop`)

Sixty pieces of confetti, written with the creation fork's particle authoring
(`RemoteDrawScope.impulse`, `createParticles`, `particlesLoop`) and drawn by the CMP player. A press
stores the animation time; the impulse that starts then seeds each piece once with a direction
(±70° from vertical), a speed, a spin and one of six colours, and its process draws every piece each
frame from the time since the press: flying up, falling back under gravity, spinning. After 1.6 s
the impulse is over and nothing is drawn.

- `confetti-burst-150ms.png`, `confetti-burst-400ms.png`, `confetti-burst-800ms.png`,
  `confetti-burst-1300ms.png`: 0.15, 0.4, 0.8 and 1.3 s after a press at the centre, 320x320 on a
  transparent background.

The content is `confettiBurst` in
[`RcParticlesPlaybackTest`](../../rc-player/embedded/src/jvmTest/kotlin/ee/schimke/composeai/rcplayer/embedded/RcParticlesPlaybackTest.kt).
The random numbers come from the player's seeded generator, so the pictures are the same each run.

Regenerate:

```
RC_LAYOUT_EVIDENCE_DIR=$PWD/renders/cmp-particles \
  scripts/agent-gradle.sh :rc-player-embedded:jvmTest --tests '*RcParticlesPlaybackTest*' --rerun
```
