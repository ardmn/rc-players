# `rc-gpui-render`: the Rust GPUI player as a headless render tool

`rc-gpui-render` runs `rc-player-gpui` offscreen over GPUI's headless renderer (`wgpu` / Vulkan on
Linux — including Mesa Lavapipe software Vulkan with no GPU — and Metal on macOS) so the preview
server (`preview.coo.ee`, `compose-preview serve`) can offer **Rust GPUI** (`rust-gpui`) as an
alternative Remote Compose renderer alongside `androidx-embedded`, `cmp-jvm`, and `swift-appkit`.

## What it is

An internal binary target (`rc-gpui-render`) in `rc-player-gpui/crates/rc-player-gpui-conformance`
over `HeadlessGpuiRenderer::render_png`. It speaks the exact same contract as `rc-render-jvm` and
`rc-swift-render` in both modes, so one server client drives all three renderers:

```sh
rc-gpui-render --input doc.rc --output out.png --width 640 --height 480 \
  [--density 2] [--fontScale 1] [--format png] [--theme light|dark] \
  [--seeds file] [--time seconds]

rc-gpui-render --worker   # rc-render-jvm's binary frame protocol, version 2, over stdin/stdout
```

- **Sizing.** The document lays out at `(width / density, height / density)` logical pixels with
  GPUI's backing scale factor set to `density`, producing an output PNG of exact `width × height`
  pixels with Porter-Duff alpha recovered across transparent backgrounds.
- **Seeds.** Parses `rc-render-jvm` seed lines (`str`, `float`, `int`, `color`). Unknown names and
  malformed lines are ignored.
- **SVG.** A request for SVG fails that one request: GPUI renders to a GPU raster surface.
- **GPU memory hygiene.** Pooled workers drop all document bitmaps (`drop_gpu_images`) and unmount
  the view between requests so GPU sprite-atlas memory stays bounded across long worker lifetimes.

## Where it comes from

`scripts/package-gpui-render.sh` builds `rc-gpui-render` in release mode and validates it with
`scripts/check-gpui-render.sh` (both one-shot and pooled worker protocol) before archiving:

```
rc-gpui-render-linux-x86_64.zip          rc-gpui-render-linux-x86_64/bin/rc-gpui-render
rc-gpui-render-linux-x86_64.zip.sha256
rc-gpui-render-linux-arm64.zip           rc-gpui-render-linux-arm64/bin/rc-gpui-render
rc-gpui-render-linux-arm64.zip.sha256
rc-gpui-render-macos-arm64.zip           rc-gpui-render-macos-arm64/bin/rc-gpui-render
rc-gpui-render-macos-arm64.zip.sha256
```

## Who uses it

compose-ai-tools' `render-host` defines `RcPlayerBackend.RUST_GPUI` (`rust-gpui`) backed by
`RcGpuiServerRenderer`. It resolves `rc-gpui-render` from `-Dcomposeai.rcgpui.binary`,
`COMPOSEAI_RC_GPUI_RENDER`, `PATH`, or the cached release asset (auto-downloading from the
`yschimke/rc-players` release matching its `rcplayers` version). On headless Linux hosts with
`mesa-vulkan-drivers` installed, `VK_ICD_FILENAMES` automatically falls back to Lavapipe when unset.
