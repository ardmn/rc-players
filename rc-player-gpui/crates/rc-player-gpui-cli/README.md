# `rc-player-gpui-cli`

Standalone GPUI desktop viewer, interactive inspector workbench, and structural `--dump` CLI for
[Remote Compose](https://developer.android.com/jetpack/androidx/releases/compose-remote) (`.rc`)
documents.

Part of the [`rc-player-gpui`](https://github.com/yschimke/rc-players/tree/main/rc-player-gpui)
workspace in [`yschimke/rc-players`](https://github.com/yschimke/rc-players).

## Install

```bash
cargo install rc-player-gpui-cli
```

## Usage

```bash
rc-player-gpui card.rc
rc-player-gpui --bare --theme dark card.rc
rc-player-gpui --dump card.rc
rc-player-gpui --wireframe rc3d-depth-scene.rc
```

Flags:

- `--dump`: decode the `.rc` document and print its header, `ComponentValue` table, modifiers, and
  component tree to stdout without opening a window.
- `--bare`: render only the `.rc` document at its logical dimensions without workbench chrome.
- `--theme light|dark`: select initial theme mode.
- `--no-inspector`: hide the inspector sidebar on launch.
- `--no-3d`: disable the draft 3D extension (opcodes 110–118, 120).
- `--wireframe`: render 3D meshes in hidden-line wireframe mode (`W` toggles at runtime).
