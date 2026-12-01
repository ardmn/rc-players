# `rc-player-core`

Pure-Rust [Remote Compose](https://developer.android.com/jetpack/androidx/releases/compose-remote)
(`.rc`) wire decoder, expression/layout runtime, structural dumper, and draft 3D software engine
with **zero UI framework dependencies** (only `thiserror`).

Part of the [`rc-player-gpui`](https://github.com/yschimke/rc-players/tree/main/rc-player-gpui)
workspace in [`yschimke/rc-players`](https://github.com/yschimke/rc-players).

## Usage

```toml
[dependencies]
rc-player-core = "0.1"
```

```rust
use rc_player_core::{decode_document, dump_document};

let bytes = std::fs::read("card.rc")?;
let doc = decode_document(&bytes)?;
println!("{}", dump_document(&doc));
```

## What is included

- **Wire decoder (`wire`, `model`, `decoder`)**: bounds-checked big-endian `.rc` parser covering
  all 169 implemented Remote Compose manifest operations plus the 10 draft 3D extension opcodes
  (110–118, 120; opt-out via `DecodeOptions::core_only()`).
- **Expressions & runtime (`expr`, `runtime`)**: Float/Int RPN, `ColorExpression`,
  `ColorAttribute`, text formatting/transforms, path tweening/flattening, spring/impulse physics,
  and particle simulation.
- **Draft 3D engine (`three_d`)**: 23 parametric primitives, `MESH_EXPRESSION_3D`,
  `VECTOR_EXPRESSION`, lighting/specular, depth occlusion, hidden-line wireframe, and cropped BGRA
  output buffers (`Rc3DBgraComposite`).
- **Structural dumper (`dump`)**: human-readable header, variable, modifier, and component tree
  inspection.
