//! Rune-native Remote Compose (`.rc`) player library built on
//! [anomalyco/rune](https://github.com/anomalyco/rune).
//!
//! Re-exports [`rune`] and [`rc_player_core`] so host applications can embed
//! [`render_rc_player`] directly in their own Rune views or run standalone headless/desktop
//! players.

#![forbid(unsafe_code)]

pub use rc_player_core;
pub use rc_player_core::{decoder, dump, expr, model, runtime, three_d, wire};
pub use rune;

pub mod canvas;
pub mod state;
pub mod view;
#[cfg(feature = "workbench")]
pub mod workbench;

pub use rc_player_core::{
    DecodeOptions, Rc3DBgraComposite, Rc3DEngine, Rc3DMeshData, Rc3DOrbit, Rc3DTexture, RcDocument,
    decode_document, decode_document_with_options, dump_document,
};
pub use state::{
    RcHostActionRecord, RcHostActionValue, RcHostEvent, RcPlayerState, RcRuntimeStore, RcThemeMode,
    RcVisibility, argb_to_color,
};
pub use view::{HasRcPlayer, rc_player_view, render_rc_player};
#[cfg(feature = "workbench")]
pub use workbench::{LoadedRcDoc, RcWorkbenchState, rc_workbench_view, workbench_poll};
