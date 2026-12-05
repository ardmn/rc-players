# Remote Compose Rune Player

A native Rust [Remote Compose](https://developer.android.com/jetpack/androidx/releases/compose-remote)
(`.rc`) player workspace built on Anomaly's [Rune](https://github.com/anomalyco/rune) GPU-rendered
UI framework.

Reuses [`rc-player-core`](../rc-player-gpui/crates/rc-player-core) (pure-Rust `.rc` wire decoder,
expression/layout/particle runtime, and draft 3D engine) so decoding and runtime evaluation stay
shared with the GPUI player.

## Workspace crates

| Crate | Purpose |
| --- | --- |
| [`rc-player-rune`](crates/rc-player-rune) | Rune-native player library (`RcPlayerState`, `HasRcPlayer`, `render_rc_player`, `rc_player_view`, canvas/shape renderer, optional `workbench` feature). |
| [`rc-player-rune-cli`](crates/rc-player-rune-cli) | Standalone Rune desktop viewer, headless PNG/tree snapshot renderer (`--snap`, `--tree`), and `--dump` binary (`rc-player-rune`). |

## Architecture: Rune-native

| Remote Compose concept | Rune implementation |
| --- | --- |
| Document state & expressions | [`RcPlayerState`](crates/rc-player-rune/src/state.rs) & `RcRuntimeStore` driven by `rc-player-core` |
| Layout tree (`Root`, `Box`, `Row`, `Column`, `Flow`, `State`, `FitBox`, `Text`, `Image`) | Declarative Rune `el()` / `row()` / `col()` / `text()` tree laid out by Rune's Taffy engine ([`view.rs`](crates/rc-player-rune/src/view.rs)) |
| Ordered modifier chains (`Width`, `Height`, `Padding`, `Background`, `Border`, `ClipRect`, `RoundedClipRect`, `Offset`, `Visibility`, `ZIndex`, `GraphicsLayer`, `Scroll`, `Click`, `MultiClick`, `TouchDown`, `TouchUp`, `Semantics`) | Reverse-folded Rune element wrappers preserving Compose modifier ordering and AccessKit semantics |
| `Canvas` / `CanvasContent` & draw commands | [`canvas.rs`](crates/rc-player-rune/src/canvas.rs): 2D affine matrix stack -> `rune::Shape` (`Path`, `FillRule`, `Gradient`, `LineCap`) interleaved with positioned Rune text, bitmap (`Pixels`), and draft 3D (`Rc3DEngine`) layers |
| Headless rendering & testing | Rune's built-in `Runtime` and GPU offscreen `--snap` / `--tree` tooling |

## Building & running

```bash
cd rc-player-rune
cargo test

# Interactive desktop workbench
cargo run -p rc-player-rune-cli -- ../renders/swift-creation/card.rc

# Headless PNG snapshot via Rune's offscreen GPU backend
cargo run -p rc-player-rune-cli -- --bare ../renders/swift-creation/card.rc --snap /tmp/card.png

# Structural tree dump
cargo run -p rc-player-rune-cli -- --dump ../renders/swift-creation/card.rc
```

## Rune version pin

Rune is pre-release and pinned to a specific `dev` git revision in [`Cargo.toml`](Cargo.toml) along
with its required `[patch.crates-io]` entries. When bumping the Rune revision, update `rune` and all
entries in `[patch.crates-io]` to the same commit SHA.
