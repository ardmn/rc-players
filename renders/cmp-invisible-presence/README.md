# INVISIBLE presence (CMP player)

Before/after strips for the CMP player's INVISIBLE handling, rendered by the Skiko test host at
density 1 and scaled 4× (nearest neighbour), from the row fixture in
`rc-player/compose/src/jvmTest/.../RcInvisiblePresenceTest.kt`.

- `fade.png` — VISIBLE → INVISIBLE with a 400 ms linear FadeOut. On main the component vanished at
  once; it now fades in place over the spec, keeping its space, as AndroidX's `ComponentAnimation`
  does.
- `gone.png` — INVISIBLE → GONE with the exit sequenced Before. Nothing is shown, so AndroidX plays
  no presence animation and the space goes at once; main held it for the whole exit.
