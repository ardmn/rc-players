# `rc-player-gpui`

A GPUI-native [Remote Compose](https://developer.android.com/jetpack/androidx/releases/compose-remote)
(`.rc`) player library built on Zed's [GPUI](https://gpui.rs/) framework.

Part of the [`rc-player-gpui`](https://github.com/yschimke/rc-players/tree/main/rc-player-gpui)
workspace in [`yschimke/rc-players`](https://github.com/yschimke/rc-players).

## Usage

```toml
[dependencies]
rc-player-gpui = "0.1"
```

Disable the optional desktop workbench chrome if you only want to embed `RcPlayerView`:

```toml
[dependencies]
rc-player-gpui = { version = "0.1", default-features = false }
```

### Embedding inside a GPUI application

`rc-player-gpui` deliberately does **not** depend on `gpui_platform` — your host application owns
`gpui_platform::application()` and window creation. `rc-player-gpui` re-exports `gpui` (pinned to
`gpui-pre = "=0.3.15"` to align cleanly with `gpui-kit` / `gpui-pre`) and `rc_player_core`:

```rust
use std::sync::Arc;
use rc_player_gpui::{
    RcDocumentState, RcHostEvent, RcPlayerView, decode_document,
    gpui::{App, Context, Entity, IntoElement, Render, Window, prelude::*},
};

struct MyHostView {
    player: Entity<RcPlayerView>,
}

impl MyHostView {
    fn new(rc_bytes: &[u8], cx: &mut Context<Self>) -> Self {
        let doc = Arc::new(decode_document(rc_bytes).expect("valid .rc document"));
        let state = cx.new(|_| RcDocumentState::new(doc));
        cx.subscribe(&state, |_this, _state, event: &RcHostEvent, _cx| {
            println!("Remote Compose event: {event:?}");
        })
        .detach();
        let player = cx.new(|cx| RcPlayerView::new(state, cx));
        Self { player }
    }
}

impl Render for MyHostView {
    fn render(&mut self, _window: &mut Window, _cx: &mut Context<Self>) -> impl IntoElement {
        self.player.clone()
    }
}
```
