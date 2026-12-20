# Remote Compose GPUI Player

A native Rust [Remote Compose](https://developer.android.com/jetpack/androidx/releases/compose-remote)
(`.rc`) player workspace built directly on Zed's [GPUI](https://gpui.rs/) framework.

## Workspace crates

| Crate | Published (`crates.io`) | Dependencies | Purpose |
| --- | --- | --- | --- |
| [`rc-player-core`](crates/rc-player-core) | **Yes** | Pure Rust (`thiserror` only) | `.rc` wire decoder (all 169 manifest ops + 10 draft 3D ops), expression/layout/particle runtime, draft 3D engine, and structural dumper. Zero UI dependencies. |
| [`rc-player-gpui`](crates/rc-player-gpui) | **Yes** | `rc-player-core` + `gpui` (`gpui-pre = "=0.3.15"`) | GPUI-native player library (`RcDocumentState`, `RcPlayerView`, `RcCanvasElement`, optional `workbench` feature). No `gpui_platform` or `test-support` dependency — your host app owns `gpui_platform`. |
| [`rc-player-gpui-cli`](crates/rc-player-gpui-cli) | **Yes** | `rc-player-gpui` + `gpui_platform` | Standalone desktop viewer and `--dump` binary (`rc-player-gpui`). Installable with `cargo install rc-player-gpui-cli`. |
| [`rc-player-gpui-conformance`](crates/rc-player-gpui-conformance) | No (`publish = false`) | `rc-player-gpui` + `gpui/test-support` | Internal headless conformance worker used locally by `:rc-conformance:conformance -Prc.player=gpui`. |

## Consuming in a GPUI application

Add `rc-player-gpui` to your app's `Cargo.toml` (or `rc-player-core` alone for pure-Rust decoding):

```toml
[dependencies]
rc-player-gpui = "0.1"
# Or without the interactive desktop workbench chrome:
# rc-player-gpui = { version = "0.1", default-features = false }
```

`rc-player-gpui` re-exports `gpui` (pinned to `gpui-pre = "=0.3.15"`, matching `gpui-kit`) and
`rc_player_core`, so your app can embed `RcPlayerView` directly inside its own GPUI window and
subscribe to `RcHostEvent` via `cx.subscribe(...)`.

## Architecture: GPUI-native, not a ported Java/Kotlin player

| Remote Compose concept | GPUI-native implementation |
| --- | --- |
| Document runtime state (variables, theme, named values, event log) | [`Entity<RcDocumentState>`](crates/rc-player-gpui/src/state.rs) managed by GPUI's `App` with `cx.observe` / `cx.notify()` |
| Host actions (`HostAction`, `HostNamedAction`, `HostMetadataAction`, state changes) | `EventEmitter<RcHostEvent>` subscribed by host views via `cx.subscribe` |
| Layout tree (`Root`, `Box`, `Row`, `Column`, `CollapsibleRow`, `CollapsibleColumn`, `Flow`, `State`, `FitBox`, `Loop`) | Measure version 5 (`COMPOSITIONAL_MEASURE`, the default when a document does not declare header key 17): a port of AndroidX's compositional measure policy ([`layout.rs`](crates/rc-player-core/src/layout.rs)) computes every size, position and modifier frame, rendered as absolutely positioned GPUI elements ([`view_v5.rs`](crates/rc-player-gpui/src/view_v5.rs)). Documents that declare versions 0–4 keep the declarative GPUI `div()` tree and custom layout `Element`s (`RcBoxElement`, `RcCollapsibleElement`, `RcFlowElement`, `RcStateElement`, `RcFitBoxElement`) laid out by GPUI's Taffy engine ([`view.rs`](crates/rc-player-gpui/src/view.rs)) |
| Ordered modifier chains (`Padding`, `Background`, `Border`, `Clip`, `RoundedClip`, `GraphicsLayer`, `Marquee`, `Visibility`, `ZIndex`, `Semantics`, `DimensionConstraints`) | Composable nested GPUI wrappers preserving Compose modifier ordering and exact `ComponentValue` local/root coordinate spaces |
| Click / Double-click / Long-press / Touch / Scroll modifiers | GPUI `Stateful<Div>` hit-testing, viewport-level pointer forwarding into `TouchExpression` / `TOUCH_POS_X/Y`, scroll offset sync back to bound float variables, and inertia fling decay |
| `TextLayout` / `CoreText` (including `AutoSize`) & `ImageLayout` | GPUI text styling, exact bisection `AutoSize` wrapping, and pre-decoded BGRA `Arc<RenderImage>` with clamped bilinear resampling |
| `CanvasLayout` & container draw layers | Low-level custom GPUI `Element` ([`RcCanvasElement`](crates/rc-player-gpui/src/canvas.rs)): `request_layout` for Taffy sizing, `prepaint` to bind Taffy bounds into `ComponentValue` slots and shape text via `WindowTextSystem::shape_line`, and `paint` submitting quads, `PathBuilder` paths, sRGB gradients, AGSL shaders, images, and content masks directly to GPUI's GPU scene |
| Animated documents (`ANIMATION_TIME`, `CONTINUOUS_SEC`, `Spring`, `Impulse`, `Particles`, `AnimationSpec`) | Vsync-aligned `window.on_next_frame(...)` scheduling; static documents consume zero idle CPU |
| Draft 3D extension (`androidx.remote.draft-3d`, opcodes 110–118 & 120) | Pure-Rust mesh/rasterizer in [`rc-player-core`](crates/rc-player-core/src/three_d/mod.rs) + retained GPUI per-element state via `Window::with_element_state` in [`canvas.rs`](crates/rc-player-gpui/src/canvas.rs) with `window.drop_image(...)` eviction |
| Desktop viewer chrome & interactive 3D inspection | Optional `workbench` feature ([`workbench.rs`](crates/rc-player-gpui/src/workbench.rs)): typed `actions!`, `KeyBinding`, `FocusHandle`/`Focusable`, `Global` `WorkbenchPalette`, and mouse-drag orbit / scroll zoom |

## Operation coverage

The decoder and runtime cover **all 179 known opcodes**: all 169 implemented operations listed in
[`rc-player/protocol/src/main/rc-operations.manifest`](../rc-player/protocol/src/main/rc-operations.manifest)
plus the 10 draft 3D extension opcodes (110–118, 120).

## Building & running

On Linux (Ubuntu/Debian), GPUI requires X11/Wayland/XKB and fontconfig development headers plus a
Vulkan driver (hardware GPU or Mesa Lavapipe via `mesa-vulkan-drivers`):

```bash
sudo apt-get install -y \
  libfontconfig-dev libfreetype-dev libxkbcommon-dev libxkbcommon-x11-dev \
  libxcb1-dev libxcb-render0-dev libxcb-shape0-dev libxcb-xfixes0-dev \
  mesa-vulkan-drivers
```

Build and test the publishable crates:

```bash
cd rc-player-gpui
cargo test
cargo run -p rc-player-gpui-cli -- ../renders/swift-creation/card.rc
```

Verify packaging for `crates.io`:

```bash
cargo package --workspace --exclude rc-player-gpui-conformance --locked
```

## Publishing

Published crates (`rc-player-core`, `rc-player-gpui`, `rc-player-gpui-cli`) are released to
`crates.io` in dependency order via [`.github/workflows/publish-crates.yml`](../.github/workflows/publish-crates.yml)
(manual dispatch or `gpui-v*` tags, supporting crates.io Trusted Publishing OIDC or
`CARGO_REGISTRY_TOKEN`). The internal `rc-player-gpui-conformance` crate is marked
`publish = false` and never published.
