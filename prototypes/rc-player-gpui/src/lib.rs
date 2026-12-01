//! Experimental Remote Compose (`.rc`) player built natively on Zed's GPUI framework.

pub mod canvas;
pub mod conformance;
pub mod decoder;
pub mod dump;
pub mod expr;
pub mod model;
pub mod runtime;
pub mod state;
pub mod three_d;
pub mod view;
pub mod wire;
pub mod workbench;

pub use decoder::{DecodeOptions, decode_document, decode_document_with_options};
pub use dump::dump_document;
pub use model::RcDocument;
pub use state::{RcDocumentState, RcFrameSnapshot, RcHostEvent, RcThemeMode};
pub use three_d::Rc3DOrbit;
pub use view::RcPlayerView;
pub use workbench::{LoadedRcDoc, RcWorkbenchView, WorkbenchPalette, bind_default_keys};
