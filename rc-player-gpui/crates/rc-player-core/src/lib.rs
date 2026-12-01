//! Pure-Rust Remote Compose (`.rc`) wire decoder, expression/layout runtime, structural dumper,
//! and draft 3D engine with zero UI framework dependencies.

pub mod decoder;
pub mod dump;
pub mod expr;
pub mod model;
pub mod runtime;
pub mod three_d;
pub mod wire;

pub use decoder::{DecodeOptions, decode_document, decode_document_with_options};
pub use dump::dump_document;
pub use model::RcDocument;
pub use three_d::{Rc3DBgraComposite, Rc3DEngine, Rc3DMeshData, Rc3DOrbit, Rc3DTexture};
