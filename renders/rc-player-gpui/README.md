# GPUI Remote Compose player renders

Rendered with [`rc-player-gpui`](../../rc-player-gpui) on Linux under `xvfb-run` + Mesa Lavapipe software Vulkan:

- `card.png` — [`renders/swift-creation/card.rc`](../swift-creation/card.rc) (`--bare`)
- `widget-medium.png` — [`renders/swift-creation/apple/widget-medium.rc`](../swift-creation/apple/widget-medium.rc) (`--bare`)
- `carousel.png` — [`renders/swift-creation/carousel.rc`](../swift-creation/carousel.rc) (`--bare`)
- `scroll-top.png` — [`renders/swift-creation/scroll-top.rc`](../swift-creation/scroll-top.rc) (`--bare`)
- `workbench.png` — interactive GPUI workbench shell displaying `card.rc` with diagnostics and host event inspector
- `depth-scene-3d.png` — [`rc-player/three-d/src/jvmTest/resources/rc-fixtures/rc3d-depth-scene.rc`](../../rc-player/three-d/src/jvmTest/resources/rc-fixtures/rc3d-depth-scene.rc) (`--bare`): depth-buffered torus intersecting orange cube, interleaved 2D red bar, and front green sphere
- `depth-scene-3d-wireframe.png` — `rc3d-depth-scene.rc` (`--bare --wireframe`): two-pass hidden-line wireframe override
- `workbench-3d.png` — interactive GPUI workbench shell displaying `rc3d-depth-scene.rc` with 3D diagnostics, wireframe toggle, and orbit/zoom camera controls
