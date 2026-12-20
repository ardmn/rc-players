//! GPUI-native Remote Compose (`.rc`) player library built on Zed's GPUI framework.
//!
//! Re-exports [`gpui`] and [`rc_player_core`] so host applications can align cleanly against the
//! same `gpui` snapshot and inspect or decode `.rc` documents without extra dependencies.

pub use gpui;
pub use rc_player_core;
pub use rc_player_core::{decoder, dump, expr, model, runtime, three_d, wire};

pub mod canvas;
pub mod outline_fonts;
pub mod state;
pub mod view;
#[cfg(feature = "workbench")]
pub mod workbench;

pub use rc_player_core::{
    DecodeOptions, Rc3DBgraComposite, Rc3DEngine, Rc3DMeshData, Rc3DOrbit, Rc3DTexture, RcDocument,
    decode_document, decode_document_with_options, dump_document,
};
pub use state::{RcDocumentState, RcFrameSnapshot, RcHostActionValue, RcHostEvent, RcThemeMode};
pub use view::RcPlayerView;
#[cfg(feature = "workbench")]
pub use workbench::{LoadedRcDoc, RcWorkbenchView, WorkbenchPalette, bind_default_keys};
