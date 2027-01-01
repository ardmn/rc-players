# One core, two creation bindings

rc-players adds to Remote Compose creation: particles, impulses, texture atlases, 2D meshes and
runtime shaders. They used to come only with its fork of AndroidX's library, so an app had to move
all of its content to the fork to use one of them. Now they are published twice, from one source:

| Artifact | For content written with | Targets | Package |
| --- | --- | --- | --- |
| `rc-creation-compose` | rc-players' `ee.schimke.composeai.rccreation.compose` | JVM, Android, iOS, macOS, wasmJs | the same |
| `rc-creation-androidx` | AndroidX's `androidx.compose.remote.creation.compose` | Android | `ee.schimke.composeai.rccreation.androidx` |

With the second one, the content stays AndroidX's, and so does the capture:

```kotlin
import androidx.compose.remote.creation.compose.layout.RemoteBox
import androidx.compose.remote.creation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.androidx.layout.RemoteParticlesState
import ee.schimke.composeai.rccreation.androidx.layout.particles

RemoteBox(RemoteModifier.fillMaxSize().clickable(burst).particles(state, atlas) { particle, _ ->
  particle.centerY += 120f.rf * deltaTime
})
```

An app can have both. No class is in both.

## The split

- **The core** is the source of the additions: `RemoteParticles.kt`, `RemoteParticlesState.kt`,
  `RemoteTextureAtlas.kt`, `RemoteMesh2D.kt`, `RemoteRuntimeShader.kt` and `RemoteMeshColor.kt`, in
  `third_party/remote-creation-compose`. `rc-creation/androidx/build.gradle.kts` copies them at
  build time with their packages rewritten, as `rc-widget-creation-androidx` does. Nothing generated
  is committed.
- **The seam** is `capture/BindingSeam.kt`, of which each binding has its own. It is the only way
  the core reaches what a library keeps internal: record a body, record an operation, write a
  particle system, a mesh or a run action. Each binding also has its own `RemoteSpriteDrawScope`
  and `MeshExpressionLowering`.

It is shared source and not a shared module because the two libraries' `RemoteFloat`, `RemoteCanvas`
and the rest are unrelated types: a compiled core could name only one of them.

To add to the core, write against public API and the seam. If the AndroidX binding stops compiling,
the addition uses something AndroidX's library lacks or hides. Extend the seam, on both sides.

## What the AndroidX binding does itself

rc-players' writer handles these; AndroidX's does not, so the binding's seam does.

- **An expression first written in a body** is only up to date while the body runs, yet later
  readers refer to it. The binding forgets such ids after the body, so the next reader writes its
  own.
- **A constant or a named value first read in a body** is unset until the body has run: two bursts
  sharing a named color drew without it when only the second was tapped. The binding moves these
  declarations ahead of the operation (`Declarations.kt`).
- **The paint** is sent as what changed since the last one, which is unknown around a body. The
  binding makes the writer send it whole.
- **Per-particle expressions** must stay inline, and AndroidX's library decides that by length. The
  binding lowers them one operation at a time (`MeshExpressionLowering.kt`).

`AndroidxInternals.java` names what is `internal` in AndroidX's library, which Java can. Nothing is
looked up at run time: an AndroidX release that moves one of these breaks the build here. It also
means the published binding is only known to work with the AndroidX release it was built with
(`compose-remote` in the version catalog), so move both together.

## Differences

- `RemoteSpriteDrawScope` is an interface in `rc-creation-compose` and a class in
  `rc-creation-androidx`, because AndroidX's `RemoteDrawScope` is sealed.
- 2D meshes are experimental operations: with either binding the capture profile has to allow them.
- Not in the AndroidX binding: rc-players' vendor extensions (time series, live media, localised
  text and part visibility), and everything else only the fork has.

`ExtrasParityTest` (`rc-creation/coexistence`) writes the same content with both bindings, plays
both documents in AndroidX's View player, and compares them pixel by pixel.
