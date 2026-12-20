//! Pure-Rust Remote Compose (`.rc`) wire decoder, expression/layout runtime, structural dumper,
//! and draft 3D engine with zero UI framework dependencies.

pub mod decoder;
pub mod dump;
pub mod expr;
pub mod layout;
pub mod model;
pub mod runtime;
pub mod state;
pub mod three_d;
pub mod wire;

pub use decoder::{DecodeOptions, decode_document, decode_document_with_options};
pub use dump::dump_document;
pub use model::RcDocument;
pub use state::{
    Affine2D, RcActiveScrollDrag, RcFrameParams, RcHostActionRecord, RcHostActionValue,
    RcHostEvent, RcLaidOutComponent, RcLayoutBoundsAnim, RcLayoutTracker, RcRuntimeStore,
    RcScrollFling, RcTextRunRecord, RcThemeMode, RcVisibility, dp_unit_scale, eval_layout_easing,
    find_named_var, logical_doc_size, logical_unit_scale, rgba_to_3d_texture,
};
pub use three_d::{Rc3DBgraComposite, Rc3DEngine, Rc3DMeshData, Rc3DOrbit, Rc3DTexture};
