# Remote Compose GPUI Player (Prototype)

An experimental, native Rust [Remote Compose](https://developer.android.com/jetpack/androidx/releases/compose-remote)
(`.rc`) player built directly on Zed's [GPUI](https://gpui.rs/) framework.

## Architecture: GPUI-native, not a ported Java/Kotlin player

Rather than porting an imperative Android/Kotlin layout pass and software canvas into Rust, this
prototype maps Remote Compose concepts directly onto GPUI's three-tier architecture and idioms:

| Remote Compose concept | GPUI-native implementation |
| --- | --- |
| Document runtime state (variables, theme, named values, event log) | [`Entity<RcDocumentState>`](src/state.rs) managed by GPUI's `App` with `cx.observe` / `cx.notify()` |
| Host actions (`HostAction`, `HostNamedAction`, `HostMetadataAction`, state changes) | `EventEmitter<RcHostEvent>` subscribed by host views via `cx.subscribe` |
| Layout tree (`Root`, `Box`, `Row`, `Column`, `CollapsibleRow`, `CollapsibleColumn`, `Flow`, `State`, `FitBox`, `Loop`) | Declarative GPUI `div()` tree and custom layout `Element`s (`RcBoxElement`, `RcCollapsibleElement`, `RcFlowElement`, `RcStateElement`, `RcFitBoxElement`) laid out natively by GPUI's Taffy engine ([`src/view.rs`](src/view.rs)) |
| Ordered modifier chains (`Padding`, `Background`, `Border`, `Clip`, `RoundedClip`, `GraphicsLayer`, `Marquee`, `Visibility`, `ZIndex`, `Semantics`, `DimensionConstraints`) | Composable nested GPUI wrappers preserving Compose modifier ordering and exact `ComponentValue` local/root coordinate spaces |
| Click / Touch / Scroll / Drag / Pinch / Value-change modifiers | GPUI `Stateful<Div>` hit-testing (`.on_click`, `.on_mouse_down`, `.on_mouse_up`, scroll offset sync back to bound float variables, inertia fling decay) |
| `TextLayout` / `CoreText` (including `AutoSize`) & `ImageLayout` | GPUI text styling, exact bisection `AutoSize` wrapping, and pre-decoded BGRA `Arc<RenderImage>` with clamped bilinear resampling |
| `CanvasLayout` & container draw layers (primitives, paths, boolean `PathCombine`, `PathExpression`, `TextOnPath`, `TextOnCircle`, sRGB `Linear`/`Radial`/`Sweep` gradients, AGSL shader evaluation, `DrawToBitmap` offscreen targets, particle systems, LOOM macros, affine/3D camera matrix stack) | Low-level custom GPUI `Element` ([`RcCanvasElement`](src/canvas.rs)): `request_layout` for Taffy sizing, `prepaint` to bind Taffy bounds into `ComponentValue` slots and shape text via `WindowTextSystem::shape_line`, and `paint` submitting quads, `PathBuilder` paths, images, and content masks directly to GPUI's GPU scene |
| Animated documents (`ANIMATION_TIME`, `CONTINUOUS_SEC`, `Spring`, `Impulse`, `Particles`, `AnimationSpec`) | Vsync-aligned `window.on_next_frame(...)` scheduling; static documents consume zero idle CPU |
| Draft 3D extension (`androidx.remote.draft-3d`, opcodes 110–118 & 120: 23 parametric primitives, `MESH_EXPRESSION_3D`, `VECTOR_EXPRESSION`, lighting/specular, depth bias, textures, hidden-line wireframe) | Retained GPUI per-element state via `Window::with_element_state` ([`src/canvas.rs`](src/canvas.rs), [`src/three_d/`](src/three_d/mod.rs)): caches generated meshes & depth buffers at HiDPI `window.scale_factor()`, outputs directly to BGRA cropped dirty-rect `Arc<RenderImage>` tiles interleaved with native GPUI 2D primitives in document order, reuses static frames with zero CPU/GPU work, and explicitly evicts stale composites via `window.drop_image(...)` so animated 3D scenes never leak GPU sprite-atlas memory |
| Desktop viewer chrome & interactive 3D inspection | Typed GPUI `actions!` (`ToggleWireframe3D`, `ResetCamera3D`, theme/doc/inspector actions), `KeyBinding`, `FocusHandle`/`Focusable`, `Global` `WorkbenchPalette`, stateless `#[derive(IntoElement)]` + `RenderOnce` components ([`src/workbench.rs`](src/workbench.rs)), and mouse-drag orbit / scroll zoom on 3D scenes |

## Operation coverage

The decoder and runtime cover **all 179 known opcodes**: all 169 implemented operations listed in
[`rc-player/protocol/src/main/rc-operations.manifest`](../../rc-player/protocol/src/main/rc-operations.manifest)
plus the 10 draft 3D extension opcodes (110–118, 120), decoding all 364 official Remote Compose
conformance golds and all 31 committed `renders/` fixtures with **0 decode errors** and **0
unsupported operations**.

## Crate dependency note

The prototype consumes upstream Zed's current split-platform GPUI snapshot via `gpui-pre` /
`gpui-pre-platform` (`v0.3.15`, `zed@a36d485`), aliased to `gpui` and `gpui_platform` in
[`Cargo.toml`](Cargo.toml). Official `gpui 0.2.2` on crates.io dates from October 2025 and fails to
compile on Linux against current `libc` (`xattr 0.2.3` / `ENOATTR`). Keeping the crate aliases as
`gpui` and `gpui_platform` lets this prototype switch directly to Zed's upcoming official `0.3`
release with a two-line `Cargo.toml` edit.

## Building & running

On Linux (Ubuntu/Debian), GPUI requires X11/Wayland/XKB and fontconfig development headers plus a
Vulkan driver (hardware GPU or Mesa Lavapipe via `mesa-vulkan-drivers`):

```bash
sudo apt-get install -y \
  libfontconfig-dev libfreetype-dev libxkbcommon-dev libxkbcommon-x11-dev \
  libxcb1-dev libxcb-render0-dev libxcb-shape0-dev libxcb-xfixes0-dev \
  mesa-vulkan-drivers
```

Build and run tests:

```bash
cd prototypes/rc-player-gpui
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json cargo test
```

Open one or more `.rc` files (or a directory of `.rc` files) in the interactive GPUI workbench:

```bash
cargo run -- ../../renders/swift-creation/
cargo run -- ../../renders/swift-creation/card.rc
cargo run -- ../../rc-player/three-d/src/jvmTest/resources/rc-fixtures/rc3d-depth-scene.rc
```

Useful CLI flags:

- `--bare`: render only the `.rc` document at its logical dimensions with no viewer chrome.
- `--theme light|dark`: select initial `ColorTheme` / `Theme` mode.
- `--no-inspector`: hide the inspector sidebar on launch.
- `--no-3d`: disable the draft 3D extension (rejects opcodes 110–118 and 120 via `DecodeOptions::core_only()`).
- `--wireframe`: override 3D mesh draws to hidden-line wireframe mode (toggleable at runtime with `W` in workbench mode).
- `--dump`: decode the `.rc` stream and print its header, `ComponentValue` table, 3D stats, modifiers,
  and component tree to stdout without opening a window.
- `--conformance-batch <job.json>`: run a headless conformance batch job and emit JSON probe results + PNG frames.
- `--conformance-daemon`: run as a persistent line-delimited JSON headless conformance worker (used by `GpuiEngine` in `:rc-conformance`).

Headless software-Vulkan rendering on Linux (useful in CI or remote devboxes):

```bash
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  xvfb-run -a -s "-screen 0 900x600x24" \
  ./target/debug/rc-player-gpui --bare ../../renders/swift-creation/card.rc
```

## Conformance test suite

`rc-conformance` includes a [`GpuiEngine`](../../rc-conformance/src/test/kotlin/ee/schimke/composeai/rcconformance/engine/GpuiEngine.kt)
that builds the release binary on demand and drives it through `--conformance-daemon` over
GPUI's headless `TestAppContext` + software Vulkan (Lavapipe) renderer:

```bash
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  ./gradlew :rc-conformance:conformance -Prc.player=gpui
```

Measured against the 361-gold scored conformance corpus (3 suspicious excluded):

| Metric | Result |
| --- | --- |
| Overall score | **93.6% (338 / 361 golds)** |
| Core profile | **93.5% (330 / 353)** |
| Extended profile | **100.0% (8 / 8)** |
| Crashes | **0** |
| Unimplemented probes | **0 (100% observable)** |
| Subsystems at 100.0% | **11 / 18** (`animationspec`, `colortheme`, `conditionals`, `dataoperations`, `loom`, `matrixmath`, `pathoperations`, `scheduling`, `semantics`, `shaders`, `textoperations`) |

19 of the 23 remaining failing golds are documented corpus quirks in
[`docs/design/RC_CONFORMANCE_PUSHBACK.md`](../../docs/design/RC_CONFORMANCE_PUSHBACK.md)
(mid-frame animation timing, `StateLayout` hidden-state bookkeeping, TypeScript-only op aliases, and
header-only 68-byte stub documents); the remaining 4 are minor sub-pixel anti-aliasing and native
system font metric tolerances on binding raster checks.

## Deliberate prototype limits

- This crate is intentionally standalone and not wired into Maven Central publication or `Package.swift`.
- GPUI's `ContentMask` clips rectangularly, so `RoundedClipRect` on a container clips child overflow
  to its bounding box rather than a rounded corner mask when children paint opaque quads directly
  into the corners.
- `ComponentValue` is resolved from Taffy's exact laid-out bounds (including `LOCAL_X`/`LOCAL_Y`
  and `ROOT_X`/`ROOT_Y` across nested padded containers), while cross-component layout expressions
  outside canvas elements are resolved in a single layout pass.
