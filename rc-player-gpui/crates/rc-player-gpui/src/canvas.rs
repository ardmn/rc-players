//! Low-level custom GPUI [`Element`] for Remote Compose `CanvasLayout` / `CanvasContent`.
//!
//! Follows GPUI's 3-phase element architecture:
//! - `request_layout`: lets Taffy size the canvas box alongside declarative elements.
//! - `prepaint`: resolves the 2D affine matrix stack, geometry, and shapes canvas text runs
//!   through GPUI's `WindowTextSystem::shape_line`.
//! - `paint`: submits quads, vector paths (`PathBuilder`), linear gradients, images, content masks,
//!   and shaped text directly to GPUI's GPU scene.

use std::collections::HashMap;
use std::collections::hash_map::DefaultHasher;
use std::f32::consts::PI;
use std::hash::{Hash, Hasher};
use std::panic::Location;
use std::sync::Arc;

use gpui::{
    App, Background, Bounds, ColorSpace, ContentMask, Corners, Element, ElementId, Font,
    FontWeight, GlobalElementId, Hsla, InspectorElementId, LayoutId, LineCap, LineJoin, Path,
    PathBuilder, PathStyle, Pixels, Point, RenderImage, ShapedLine, SharedString, StrokeOptions,
    Style, TextAlign, TextRun, Window, fill, linear_color_stop, linear_gradient, outline, point,
    px, size,
};
use image::{Frame, RgbaImage};
use smallvec::smallvec;

use crate::model::{Rc3DCommand, RcDrawCommand, RcGradient, RcPaint, RcPath};
use crate::runtime::{
    ImpulsePhase, flatten_path_points, measure_ahem_single_line, sample_path_at_distance,
    tween_paths,
};
use crate::state::{RcFrameSnapshot, RcTextRunRecord, argb_to_hsla, argb_with_alpha};
use crate::three_d::{Rc3DBgraComposite, Rc3DEngine, Rc3DMeshData};
use crate::wire::{FloatWord, bitmap_scale, path_cmd, stroke_cap, stroke_join, three_d};

/// Tight cropped BGRA GPU image composite produced from a core [`Rc3DBgraComposite`].
#[derive(Clone)]
struct Rc3DComposite {
    pixel_rect: (usize, usize, usize, usize),
    buffer_size: (usize, usize),
    image: Arc<RenderImage>,
}

impl Rc3DComposite {
    fn from_bgra(bgra: Rc3DBgraComposite) -> Option<Self> {
        let img = RgbaImage::from_raw(bgra.width, bgra.height, bgra.pixels_bgra)?;
        Some(Self {
            pixel_rect: bgra.pixel_rect,
            buffer_size: bgra.buffer_size,
            image: Arc::new(RenderImage::new(smallvec![Frame::new(img)])),
        })
    }
}

/// A 2D affine transform `[a, b, c, d, tx, ty]` mapping `(x, y)` to `(a*x + c*y + tx, b*x + d*y + ty)`.
#[derive(Debug, Clone, Copy)]
struct Affine2D {
    a: f32,
    b: f32,
    c: f32,
    d: f32,
    tx: f32,
    ty: f32,
}

impl Affine2D {
    const IDENTITY: Self = Self {
        a: 1.0,
        b: 0.0,
        c: 0.0,
        d: 1.0,
        tx: 0.0,
        ty: 0.0,
    };

    fn is_axis_aligned(self) -> bool {
        self.b.abs() < 1e-4 && self.c.abs() < 1e-4
    }

    fn apply(self, x: f32, y: f32) -> (f32, f32) {
        (
            self.a * x + self.c * y + self.tx,
            self.b * x + self.d * y + self.ty,
        )
    }

    fn concat(self, other: Self) -> Self {
        Self {
            a: self.a * other.a + self.c * other.b,
            b: self.b * other.a + self.d * other.b,
            c: self.a * other.c + self.c * other.d,
            d: self.b * other.c + self.d * other.d,
            tx: self.a * other.tx + self.c * other.ty + self.tx,
            ty: self.b * other.tx + self.d * other.ty + self.ty,
        }
    }

    fn translate(self, dx: f32, dy: f32) -> Self {
        self.concat(Self {
            tx: dx,
            ty: dy,
            ..Self::IDENTITY
        })
    }

    fn scale_around(self, sx: f32, sy: f32, px: f32, py: f32) -> Self {
        self.translate(px, py)
            .concat(Self {
                a: sx,
                d: sy,
                ..Self::IDENTITY
            })
            .translate(-px, -py)
    }

    fn rotate_around(self, degrees: f32, px: f32, py: f32) -> Self {
        let rad = degrees * PI / 180.0;
        let (s, c) = rad.sin_cos();
        self.translate(px, py)
            .concat(Self {
                a: c,
                b: s,
                c: -s,
                d: c,
                tx: 0.0,
                ty: 0.0,
            })
            .translate(-px, -py)
    }

    fn skew(self, kx: f32, ky: f32) -> Self {
        self.concat(Self {
            c: kx,
            b: ky,
            ..Self::IDENTITY
        })
    }

    fn avg_scale(self) -> f32 {
        let sx = self.a.hypot(self.b);
        let sy = self.c.hypot(self.d);
        ((sx + sy) * 0.5).max(0.01)
    }
}

/// Per-frame 2D generated `RenderImage` cache (gradients & resampled bitmaps).
///
/// Reuses images whose deterministic fingerprint matches the previous frame with zero CPU
/// rasterization or GPU sprite-atlas upload, and tracks unused previous-frame images for
/// `window.drop_image(...)` eviction.
#[derive(Default)]
struct ImageCache2D {
    prev: HashMap<u64, Arc<RenderImage>>,
    next: HashMap<u64, Arc<RenderImage>>,
}

impl ImageCache2D {
    fn from_prev(prev: HashMap<u64, Arc<RenderImage>>) -> Self {
        Self {
            prev,
            next: HashMap::new(),
        }
    }

    fn get_or_build(
        &mut self,
        fingerprint: u64,
        build: impl FnOnce() -> Option<Arc<RenderImage>>,
    ) -> Option<Arc<RenderImage>> {
        if let Some(existing) = self.next.get(&fingerprint) {
            return Some(existing.clone());
        }
        if let Some(reused) = self.prev.remove(&fingerprint) {
            self.next.insert(fingerprint, reused.clone());
            return Some(reused);
        }
        let built = build()?;
        self.next.insert(fingerprint, built.clone());
        Some(built)
    }

    fn finish(self, window: &mut Window) -> HashMap<u64, Arc<RenderImage>> {
        for (_, stale) in self.prev {
            let _ = window.drop_image(stale);
        }
        self.next
    }
}

/// Retained per-element canvas state stored inside GPUI's element state tree via
/// [`Window::with_element_state`].
///
/// - Reuses 3D depth/color buffers and cached meshes across frames, skipping rasterization when a
///   3D scene's resolved inputs are unchanged.
/// - Reuses 2D software-rasterized gradient and resampled bitmap [`RenderImage`]s when unchanged.
/// - Explicitly evicts stale 3D and 2D [`RenderImage`] tiles via [`Window::drop_image`] so animated
///   documents never leak GPU sprite-atlas memory.
struct CanvasElementState {
    doc_ptr: usize,
    engine_3d: Option<Rc3DEngine>,
    mesh_cache_3d: HashMap<usize, (Vec<u32>, Option<Arc<Rc3DMeshData>>)>,
    last_3d_fingerprint: Option<u64>,
    cached_3d_composites: Vec<Option<Rc3DComposite>>,
    cached_2d_images: HashMap<u64, Arc<RenderImage>>,
}

impl CanvasElementState {
    fn new(doc_ptr: usize) -> Self {
        Self {
            doc_ptr,
            engine_3d: None,
            mesh_cache_3d: HashMap::new(),
            last_3d_fingerprint: None,
            cached_3d_composites: Vec::new(),
            cached_2d_images: HashMap::new(),
        }
    }

    fn evict_all_images(&mut self, window: &mut Window) {
        for comp in self.cached_3d_composites.drain(..).flatten() {
            let _ = window.drop_image(comp.image);
        }
        for (_, img) in self.cached_2d_images.drain() {
            let _ = window.drop_image(img);
        }
    }
}

/// Custom GPUI [`Element`] that renders Remote Compose canvas draw commands natively on the GPU.
pub struct RcCanvasElement {
    id: ElementId,
    owner_ids: Vec<i32>,
    commands: Vec<RcDrawCommand>,
    snapshot: Arc<RcFrameSnapshot>,
    style: Style,
    clip_to_bounds: bool,
}

impl RcCanvasElement {
    pub fn new(
        id: impl Into<ElementId>,
        owner_ids: Vec<i32>,
        commands: Vec<RcDrawCommand>,
        snapshot: Arc<RcFrameSnapshot>,
        style: Style,
    ) -> Self {
        Self {
            id: id.into(),
            owner_ids,
            commands,
            snapshot,
            style,
            clip_to_bounds: true,
        }
    }

    /// Lets draw commands paint outside the element's bounds, as AndroidX does: a component never
    /// clips what it draws unless a clip modifier asks for it.
    pub fn unclipped(mut self) -> Self {
        self.clip_to_bounds = false;
        self
    }
}

/// Prepainted GPU draw list produced in `Element::prepaint` and consumed in `Element::paint`.
pub enum PreparedOp {
    PushClip(Bounds<Pixels>),
    PopClip,
    QuadFill {
        bounds: Bounds<Pixels>,
        bg: Background,
        radii: Corners<Pixels>,
    },
    QuadStroke {
        bounds: Bounds<Pixels>,
        color: Hsla,
        width: Pixels,
        radii: Corners<Pixels>,
    },
    Path {
        path: Option<Path>,
        bg: Background,
    },
    Text {
        line: Box<ShapedLine>,
        /// Top of the line's ascent box: the baseline is `origin.y + line.ascent`.
        origin: Point<Pixels>,
        /// Always [`unleaded_line_height`]: `ShapedLine::paint` centres the font in the line, so
        /// any taller line moves the baseline down by half the extra leading.
        line_height: Pixels,
    },
    Image {
        bounds: Bounds<Pixels>,
        image_bounds: Bounds<Pixels>,
        image: Arc<RenderImage>,
    },
}

pub struct CanvasPrepaintState {
    ops: Vec<PreparedOp>,
}

impl Element for RcCanvasElement {
    type RequestLayoutState = ();
    type PrepaintState = CanvasPrepaintState;

    fn id(&self) -> Option<ElementId> {
        Some(self.id.clone())
    }

    fn source_location(&self) -> Option<&'static Location<'static>> {
        None
    }

    fn request_layout(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        window: &mut Window,
        cx: &mut App,
    ) -> (LayoutId, Self::RequestLayoutState) {
        let layout_id = window.request_layout(self.style.clone(), [], cx);
        (layout_id, ())
    }

    fn prepaint(
        &mut self,
        global_id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        _cx: &mut App,
    ) -> Self::PrepaintState {
        let has_3d_cmds = self
            .commands
            .iter()
            .any(|c| matches!(c, RcDrawCommand::ThreeD(_)));
        let has_vec_expr = self.commands.iter().any(|c| {
            matches!(
                c,
                RcDrawCommand::ThreeD(Rc3DCommand::VectorExpression { .. })
            )
        });
        let has_comp_vals = self
            .snapshot
            .doc
            .component_values
            .iter()
            .any(|cv| self.owner_ids.contains(&cv.component_id));

        // Build a single live snapshot synced directly from the shared runtime store (avoiding the
        // previous double-clone where `self.snapshot` was cloned and then 5 maps were overwritten).
        let mut live_snap: RcFrameSnapshot = {
            let rt = self.snapshot.runtime.borrow();
            RcFrameSnapshot {
                doc: self.snapshot.doc.clone(),
                floats: rt.floats.clone(),
                integers: rt.integers.clone(),
                texts: rt.texts.clone(),
                colors: rt.colors.clone(),
                float_arrays: rt.float_arrays.clone(),
                images: self.snapshot.images.clone(),
                textures_3d: self.snapshot.textures_3d.clone(),
                runtime: self.snapshot.runtime.clone(),
                layout_tracker: self.snapshot.layout_tracker.clone(),
                theme: self.snapshot.theme,
                unit_scale: self.snapshot.unit_scale,
                dp_scale: self.snapshot.dp_scale,
                dp_behavior: self.snapshot.dp_behavior,
                viewport_width: self.snapshot.viewport_width,
                viewport_height: self.snapshot.viewport_height,
                font_scale: self.snapshot.font_scale,
                orbit_3d: self.snapshot.orbit_3d,
                wireframe_3d: self.snapshot.wireframe_3d,
                ahem_text_metrics: self.snapshot.ahem_text_metrics,
                forced_font_family: self.snapshot.forced_font_family.clone(),
                animations_enabled: self.snapshot.animations_enabled,
            }
        };

        // Bind Taffy's exact laid-out width/height/local/root positions into any `ComponentValue`
        // slots owned by this canvas/container and sync into the live runtime store.
        if has_comp_vals {
            let doc_w = f32::from(bounds.size.width) / live_snap.unit_scale;
            let doc_h = f32::from(bounds.size.height) / live_snap.unit_scale;
            let (root_x, root_y, local_x, local_y) = {
                let tracker = live_snap.layout_tracker.borrow();
                let root_o = tracker.root_origin.unwrap_or((0.0, 0.0));
                let bx = f32::from(bounds.origin.x) / live_snap.unit_scale;
                let by = f32::from(bounds.origin.y) / live_snap.unit_scale;
                let rx = bx - root_o.0;
                let ry = by - root_o.1;
                let tracked = self
                    .owner_ids
                    .iter()
                    .rev()
                    .find_map(|id| tracker.components.iter().find(|c| c.id == *id));
                if let Some(c) = tracked {
                    (c.root_x, c.root_y, c.x, c.y)
                } else {
                    let ((px, py), _) = tracker.current_parent();
                    (rx, ry, bx - px, by - py)
                }
            };
            let mut rt = live_snap.runtime.borrow_mut();
            for cv in &live_snap.doc.component_values {
                if self.owner_ids.contains(&cv.component_id) {
                    let val = match cv.value_type {
                        0 | 6 => doc_w, // WIDTH / CONTENT_WIDTH
                        1 | 7 => doc_h, // HEIGHT / CONTENT_HEIGHT
                        2 => local_x,   // POS_X (parent-local)
                        3 => local_y,   // POS_Y (parent-local)
                        4 => root_x,    // POS_ROOT_X
                        5 => root_y,    // POS_ROOT_Y
                        _ => continue,
                    };
                    live_snap.floats.insert(cv.value_id, val);
                    rt.floats.insert(cv.value_id, val);
                }
            }
            for expr in &live_snap.doc.float_expressions {
                let v =
                    crate::expr::eval_float_expr(&expr.words, &rt.floats, &rt.float_arrays, &[]);
                if v.is_finite() {
                    live_snap.floats.insert(expr.id, v);
                    rt.floats.insert(expr.id, v);
                }
            }
            for expr in &live_snap.doc.color_expressions {
                let c = crate::expr::eval_color_expr(expr, &rt.colors, &rt.floats);
                live_snap.colors.insert(expr.out_id, c);
                rt.colors.insert(expr.out_id, c);
            }
        }

        // Pre-resolve 3D inputs if present.
        let resolved_3d = if has_3d_cmds {
            let scale_factor = window.scale_factor().max(1.0);
            let buf_w = (f32::from(bounds.size.width) * scale_factor)
                .round()
                .clamp(1.0, 4096.0) as usize;
            let buf_h = (f32::from(bounds.size.height) * scale_factor)
                .round()
                .clamp(1.0, 4096.0) as usize;
            let (fingerprint, resolved_pass) = if has_vec_expr {
                prepare_3d_pass_mut(&self.commands, &mut live_snap, buf_w, buf_h)
            } else {
                prepare_3d_pass_ref(&self.commands, &live_snap, buf_w, buf_h)
            };
            Some((buf_w, buf_h, fingerprint, resolved_pass))
        } else {
            None
        };

        let doc_ptr = Arc::as_ptr(&live_snap.doc) as usize;
        let ops = if let Some(gid) = global_id {
            window.with_element_state::<CanvasElementState, _>(gid, |prev, window| {
                let mut st = prev.unwrap_or_else(|| CanvasElementState::new(doc_ptr));
                if st.doc_ptr != doc_ptr {
                    st.evict_all_images(window);
                    st.mesh_cache_3d.clear();
                    st.last_3d_fingerprint = None;
                    st.doc_ptr = doc_ptr;
                }
                let mut composites_3d: Vec<Option<Rc3DComposite>> =
                    if let Some((buf_w, buf_h, fingerprint, resolved_pass)) = resolved_3d {
                        if st.last_3d_fingerprint != Some(fingerprint) {
                            for comp in st.cached_3d_composites.drain(..).flatten() {
                                let _ = window.drop_image(comp.image);
                            }
                            let engine = st.engine_3d.get_or_insert_with(Rc3DEngine::new);
                            st.cached_3d_composites = execute_3d_pass(
                                engine,
                                &mut st.mesh_cache_3d,
                                &resolved_pass,
                                &live_snap,
                                buf_w,
                                buf_h,
                            );
                            st.last_3d_fingerprint = Some(fingerprint);
                        }
                        st.cached_3d_composites.clone()
                    } else {
                        Vec::new()
                    };

                let prev_2d = std::mem::take(&mut st.cached_2d_images);
                let mut ctx = CanvasExecCtx {
                    ops: Vec::with_capacity(self.commands.len()),
                    matrix: Affine2D::IDENTITY,
                    matrix_stack: Vec::new(),
                    active_clips: 0,
                    theme_filter: -1,
                    bounds,
                    ox: f32::from(bounds.origin.x),
                    oy: f32::from(bounds.origin.y),
                    composites_3d: &mut composites_3d,
                    draw3d_cursor: 0,
                    image_cache: ImageCache2D::from_prev(prev_2d),
                };
                execute_draw_commands(&self.commands, &mut live_snap, &mut ctx, window, 0);
                while ctx.active_clips > 0 {
                    ctx.ops.push(PreparedOp::PopClip);
                    ctx.active_clips -= 1;
                }
                st.cached_2d_images = ctx.image_cache.finish(window);
                (ctx.ops, st)
            })
        } else {
            let mut composites_3d: Vec<Option<Rc3DComposite>> =
                if let Some((buf_w, buf_h, _fingerprint, resolved_pass)) = resolved_3d {
                    let mut engine = Rc3DEngine::new();
                    let mut cache = HashMap::new();
                    execute_3d_pass(
                        &mut engine,
                        &mut cache,
                        &resolved_pass,
                        &live_snap,
                        buf_w,
                        buf_h,
                    )
                } else {
                    Vec::new()
                };
            let mut ctx = CanvasExecCtx {
                ops: Vec::with_capacity(self.commands.len()),
                matrix: Affine2D::IDENTITY,
                matrix_stack: Vec::new(),
                active_clips: 0,
                theme_filter: -1,
                bounds,
                ox: f32::from(bounds.origin.x),
                oy: f32::from(bounds.origin.y),
                composites_3d: &mut composites_3d,
                draw3d_cursor: 0,
                image_cache: ImageCache2D::default(),
            };
            execute_draw_commands(&self.commands, &mut live_snap, &mut ctx, window, 0);
            while ctx.active_clips > 0 {
                ctx.ops.push(PreparedOp::PopClip);
                ctx.active_clips -= 1;
            }
            ctx.ops
        };

        CanvasPrepaintState { ops }
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        let mut ops = std::mem::take(&mut prepaint.ops);
        let mut cursor = 0usize;
        let clip = if self.clip_to_bounds {
            bounds
        } else {
            window.content_mask().bounds
        };
        paint_ops_range(&mut ops, &mut cursor, clip, window, cx);
    }
}

struct CanvasExecCtx<'a> {
    ops: Vec<PreparedOp>,
    matrix: Affine2D,
    matrix_stack: Vec<(Affine2D, usize)>,
    active_clips: usize,
    theme_filter: i32,
    bounds: Bounds<Pixels>,
    ox: f32,
    oy: f32,
    composites_3d: &'a mut [Option<Rc3DComposite>],
    draw3d_cursor: usize,
    image_cache: ImageCache2D,
}

impl CanvasExecCtx<'_> {
    fn to_pt(&self, scale: f32, x: f32, y: f32) -> Point<Pixels> {
        let (tx, ty) = self.matrix.apply(x * scale, y * scale);
        point(px(self.ox + tx), px(self.oy + ty))
    }
}

fn sync_snap_from_runtime(snap: &mut RcFrameSnapshot) {
    let rt = snap.runtime.borrow();
    snap.floats = rt.floats.clone();
    snap.integers = rt.integers.clone();
    snap.texts = rt.texts.clone();
    snap.colors = rt.colors.clone();
    snap.float_arrays = rt.float_arrays.clone();
}

/// Synchronizes only the variable(s) potentially written by `op` from `snap.runtime` into `snap`,
/// avoiding full 5-HashMap deep clones inside hot `Loop` / `ParticleLoop` bodies.
fn sync_eval_op_to_snap(op: &crate::model::RcEvalOp, snap: &mut RcFrameSnapshot) {
    use crate::model::{RcEvalOp, RcTextOp};
    match op {
        RcEvalOp::Theme(_)
        | RcEvalOp::PathCreate { .. }
        | RcEvalOp::PathAppend { .. }
        | RcEvalOp::PathTween { .. }
        | RcEvalOp::PathCombine { .. }
        | RcEvalOp::PathExpr { .. }
        | RcEvalOp::MatrixExpr { .. }
        | RcEvalOp::ParticleReseed { .. }
        | RcEvalOp::WakeIn { .. } => {}

        RcEvalOp::FloatConst { id, .. }
        | RcEvalOp::TextMeasure { out_id: id, .. }
        | RcEvalOp::BitmapTextMeasure { out_id: id, .. }
        | RcEvalOp::TextAttr { out_id: id, .. }
        | RcEvalOp::ImageAttr { out_id: id, .. }
        | RcEvalOp::TimeAttr { out_id: id, .. } => {
            let rt = snap.runtime.borrow();
            if let Some(&v) = rt.floats.get(id) {
                snap.floats.insert(*id, v);
            }
        }
        RcEvalOp::FloatExpr(expr) => {
            let rt = snap.runtime.borrow();
            if let Some(&v) = rt.floats.get(&expr.id) {
                snap.floats.insert(expr.id, v);
            }
        }
        RcEvalOp::ColorAttr(attr) => {
            let rt = snap.runtime.borrow();
            if let Some(&v) = rt.floats.get(&attr.out_id) {
                snap.floats.insert(attr.out_id, v);
            }
        }
        RcEvalOp::IntConst { id, .. } => {
            let rt = snap.runtime.borrow();
            if let Some(&v) = rt.integers.get(id) {
                snap.integers.insert(*id, v);
            }
            if let Some(&v) = rt.floats.get(id) {
                snap.floats.insert(*id, v);
            }
        }
        RcEvalOp::IntExpr(expr) => {
            let rt = snap.runtime.borrow();
            if let Some(&v) = rt.integers.get(&expr.out_id) {
                snap.integers.insert(expr.out_id, v);
            }
            if let Some(&v) = rt.floats.get(&expr.out_id) {
                snap.floats.insert(expr.out_id, v);
            }
        }
        RcEvalOp::ColorConst { id, .. } | RcEvalOp::ColorTheme { out_id: id, .. } => {
            let rt = snap.runtime.borrow();
            if let Some(&c) = rt.colors.get(id) {
                snap.colors.insert(*id, c);
            }
        }
        RcEvalOp::ColorExpr(expr) => {
            let rt = snap.runtime.borrow();
            if let Some(&c) = rt.colors.get(&expr.out_id) {
                snap.colors.insert(expr.out_id, c);
            }
        }
        RcEvalOp::TextOp(top) => {
            let rt = snap.runtime.borrow();
            let out_id = match top {
                RcTextOp::FromFloat { out_id, .. }
                | RcTextOp::Merge { out_id, .. }
                | RcTextOp::Subtext { out_id, .. }
                | RcTextOp::Transform { out_id, .. }
                | RcTextOp::Length { out_id, .. }
                | RcTextOp::Lookup { out_id, .. }
                | RcTextOp::LookupInt { out_id, .. } => *out_id,
            };
            if let Some(s) = rt.texts.get(&out_id) {
                snap.texts.insert(out_id, s.clone());
            }
            if let Some(&v) = rt.floats.get(&out_id) {
                snap.floats.insert(out_id, v);
            }
            if let Some(&v) = rt.integers.get(&out_id) {
                snap.integers.insert(out_id, v);
            }
        }
        RcEvalOp::IdLookup { out_id, .. }
        | RcEvalOp::DataMapLookup { out_id, .. }
        | RcEvalOp::PropertyBundleLookup {
            value_id: out_id, ..
        } => {
            let rt = snap.runtime.borrow();
            if let Some(&v) = rt.floats.get(out_id) {
                snap.floats.insert(*out_id, v);
            }
            if let Some(&v) = rt.integers.get(out_id) {
                snap.integers.insert(*out_id, v);
            }
            if let Some(&c) = rt.colors.get(out_id) {
                snap.colors.insert(*out_id, c);
            }
            if let Some(s) = rt.texts.get(out_id) {
                snap.texts.insert(*out_id, s.clone());
            }
        }
        RcEvalOp::DynamicFloatList { id, .. }
        | RcEvalOp::UpdateDynamicFloatList { list_id: id, .. } => {
            let rt = snap.runtime.borrow();
            if let Some(arr) = rt.float_arrays.get(id) {
                snap.float_arrays.insert(*id, arr.clone());
            }
        }
        RcEvalOp::MatrixVectorMath { outputs, .. } => {
            let rt = snap.runtime.borrow();
            for &id in outputs {
                if let Some(&v) = rt.floats.get(&id) {
                    snap.floats.insert(id, v);
                }
            }
        }
        RcEvalOp::VectorExpr(vexpr) => {
            let rt = snap.runtime.borrow();
            for lane in 0..i32::from(vexpr.dimension) {
                let id = vexpr.id + lane;
                if let Some(&v) = rt.floats.get(&id) {
                    snap.floats.insert(id, v);
                }
            }
        }
        RcEvalOp::Conditional { body, .. } => {
            for child in body {
                sync_eval_op_to_snap(child, snap);
            }
        }
        RcEvalOp::Loop { index_id, body, .. } => {
            if *index_id != 0 {
                let rt = snap.runtime.borrow();
                if let Some(&v) = rt.floats.get(index_id) {
                    snap.floats.insert(*index_id, v);
                }
            }
            for child in body {
                sync_eval_op_to_snap(child, snap);
            }
        }
        RcEvalOp::Impulse {
            init_ops,
            process_ops,
            ..
        } => {
            for child in init_ops {
                sync_eval_op_to_snap(child, snap);
            }
            for child in process_ops {
                sync_eval_op_to_snap(child, snap);
            }
        }
        RcEvalOp::ParticleLoop { .. }
        | RcEvalOp::ParticleCompare { .. }
        | RcEvalOp::FunctionCall { .. }
        | RcEvalOp::RunAction { .. } => {
            sync_snap_from_runtime(snap);
        }
        RcEvalOp::DebugMessage { .. }
        | RcEvalOp::HapticFeedback { .. }
        | RcEvalOp::PlaySound { .. } => {}
    }
}

fn log_draw_cmd(snap: &RcFrameSnapshot, name: &str) {
    snap.runtime
        .borrow_mut()
        .draw_commands_log
        .push(name.to_string());
}

fn canvas_font_family(snap: &RcFrameSnapshot) -> SharedString {
    match &snap.forced_font_family {
        Some(f) => SharedString::from(f.clone()),
        None => SharedString::from(".SystemUIFont"),
    }
}

fn execute_draw_commands(
    commands: &[RcDrawCommand],
    snap: &mut RcFrameSnapshot,
    ctx: &mut CanvasExecCtx<'_>,
    window: &mut Window,
    depth: usize,
) {
    if depth > 16 {
        return;
    }
    let scale = snap.unit_scale;
    for cmd in commands {
        match cmd {
            RcDrawCommand::EvalOp(eval_op) => {
                let mut tf = ctx.theme_filter;
                snap.runtime.borrow_mut().execute_eval_op(
                    eval_op,
                    &snap.doc,
                    snap.theme,
                    &mut tf,
                    snap.animations_enabled,
                    depth,
                );
                ctx.theme_filter = tf;
                sync_eval_op_to_snap(eval_op, snap);
            }
            RcDrawCommand::Conditional {
                uid,
                cond_type,
                left,
                right,
                body,
            } => {
                if !snap.theme_matches(ctx.theme_filter) {
                    continue;
                }
                let cond = snap
                    .runtime
                    .borrow_mut()
                    .evaluate_conditional(*uid, *cond_type, *left, *right);
                if cond {
                    execute_draw_commands(body, snap, ctx, window, depth + 1);
                }
            }
            RcDrawCommand::Loop {
                index_id,
                from,
                step,
                until,
                body,
            } => {
                if !snap.theme_matches(ctx.theme_filter) {
                    continue;
                }
                let f = snap.float(*from);
                let s = snap.float(*step);
                let u = snap.float(*until);
                if f.is_finite() && s.is_finite() && u.is_finite() && f < u && s > 0.0 {
                    let mut val = f;
                    let mut iters = 0usize;
                    while val < u && iters < 10_000 {
                        iters += 1;
                        if *index_id != 0 {
                            snap.runtime.borrow_mut().floats.insert(*index_id, val);
                            snap.floats.insert(*index_id, val);
                        }
                        execute_draw_commands(body, snap, ctx, window, depth + 1);
                        let next = val + s;
                        if next <= val {
                            break;
                        }
                        val = next;
                    }
                }
            }
            RcDrawCommand::Impulse {
                uid,
                duration,
                start_at,
                init_cmds,
                process_cmds,
            } => {
                if !snap.theme_matches(ctx.theme_filter) {
                    continue;
                }
                let start = snap.float(*start_at);
                let dur = snap.float(*duration);
                let phase = {
                    let mut rt = snap.runtime.borrow_mut();
                    let t = rt.frame_anim_secs;
                    let ph = rt
                        .impulse_timelines
                        .entry(*uid)
                        .or_default()
                        .evaluate(t, start, dur);
                    if matches!(ph, ImpulsePhase::Initialize | ImpulsePhase::Process) {
                        rt.has_active_animations = true;
                    }
                    ph
                };
                match phase {
                    ImpulsePhase::Initialize => {
                        execute_draw_commands(init_cmds, snap, ctx, window, depth + 1);
                    }
                    ImpulsePhase::Process => {
                        execute_draw_commands(process_cmds, snap, ctx, window, depth + 1);
                    }
                    ImpulsePhase::Waiting | ImpulsePhase::Idle => {}
                }
            }
            RcDrawCommand::ParticleReseed { id } => {
                if !snap.theme_matches(ctx.theme_filter) || snap.runtime.borrow().freeze_simulation
                {
                    continue;
                }
                {
                    let mut rt = snap.runtime.borrow_mut();
                    rt.refresh_float_arrays(&snap.doc);
                    let mut pr = std::mem::take(&mut rt.particle_runtime);
                    pr.reseed(*id, &rt.floats, &rt.float_arrays);
                    rt.particle_runtime = pr;
                }
            }
            RcDrawCommand::ParticleLoop { spec, body } => {
                if !snap.theme_matches(ctx.theme_filter) {
                    continue;
                }
                let var_ids: Vec<i32> = snap
                    .doc
                    .particle_defines
                    .iter()
                    .find(|p| p.id == spec.id)
                    .map(|p| p.variable_ids.clone())
                    .unwrap_or_default();
                let frozen = snap.runtime.borrow().freeze_simulation;
                let rows: Vec<Vec<f32>> = if frozen {
                    snap.runtime.borrow().particle_runtime.snapshot(spec.id)
                } else {
                    let mut rt = snap.runtime.borrow_mut();
                    rt.refresh_float_arrays(&snap.doc);
                    let mut pr = std::mem::take(&mut rt.particle_runtime);
                    let arrays = std::mem::take(&mut rt.float_arrays);
                    let mut out = Vec::new();
                    pr.for_each(spec, &mut rt.floats, &arrays, |fl| {
                        out.push(
                            var_ids
                                .iter()
                                .map(|vid| fl.get(vid).copied().unwrap_or(0.0))
                                .collect(),
                        );
                    });
                    rt.float_arrays = arrays;
                    rt.particle_runtime = pr;
                    out
                };
                for row in rows {
                    {
                        let mut rt = snap.runtime.borrow_mut();
                        for (&vid, &val) in var_ids.iter().zip(row.iter()) {
                            rt.floats.insert(vid, val);
                            snap.floats.insert(vid, val);
                        }
                    }
                    execute_draw_commands(body, snap, ctx, window, depth + 1);
                }
            }
            RcDrawCommand::ParticleCompare { spec, body } => {
                if !snap.theme_matches(ctx.theme_filter) || snap.runtime.borrow().freeze_simulation
                {
                    continue;
                }
                let var_ids: Vec<i32> = snap
                    .doc
                    .particle_defines
                    .iter()
                    .find(|p| p.id == spec.id)
                    .map(|p| p.variable_ids.clone())
                    .unwrap_or_default();
                let rows: Vec<Vec<f32>> = {
                    let mut rt = snap.runtime.borrow_mut();
                    rt.refresh_float_arrays(&snap.doc);
                    let mut pr = std::mem::take(&mut rt.particle_runtime);
                    let arrays = std::mem::take(&mut rt.float_arrays);
                    let mut out = Vec::new();
                    pr.compare(spec, &mut rt.floats, &arrays, |fl| {
                        out.push(
                            var_ids
                                .iter()
                                .map(|vid| fl.get(vid).copied().unwrap_or(0.0))
                                .collect(),
                        );
                    });
                    rt.float_arrays = arrays;
                    rt.particle_runtime = pr;
                    out
                };
                for row in rows {
                    {
                        let mut rt = snap.runtime.borrow_mut();
                        for (&vid, &val) in var_ids.iter().zip(row.iter()) {
                            rt.floats.insert(vid, val);
                            snap.floats.insert(vid, val);
                        }
                    }
                    execute_draw_commands(body, snap, ctx, window, depth + 1);
                }
            }
            RcDrawCommand::FunctionCall { id, args } => {
                if !snap.theme_matches(ctx.theme_filter) {
                    continue;
                }
                if let Some(func) = snap.doc.functions.get(id).cloned() {
                    let resolved: Vec<f32> = args.iter().map(|&w| snap.float(w)).collect();
                    {
                        let mut rt = snap.runtime.borrow_mut();
                        for (&arg_id, &val) in func.arg_ids.iter().zip(resolved.iter()) {
                            rt.floats.insert(arg_id, val);
                            snap.floats.insert(arg_id, val);
                        }
                    }
                    execute_draw_commands(&func.draw_body, snap, ctx, window, depth + 1);
                }
            }
            RcDrawCommand::RunAction { actions } => {
                if !snap.theme_matches(ctx.theme_filter) {
                    continue;
                }
                snap.runtime
                    .borrow_mut()
                    .execute_actions_in_place(actions, &snap.doc);
                sync_snap_from_runtime(snap);
            }
            _ => {
                if !snap.theme_matches(ctx.theme_filter) {
                    continue;
                }
                execute_single_draw_command(cmd, snap, ctx, window, scale);
            }
        }
    }
}

fn execute_single_draw_command(
    cmd: &RcDrawCommand,
    snap: &mut RcFrameSnapshot,
    ctx: &mut CanvasExecCtx<'_>,
    window: &mut Window,
    scale: f32,
) {
    match cmd {
        RcDrawCommand::MatrixSave => {
            log_draw_cmd(snap, "save");
            ctx.matrix_stack.push((ctx.matrix, ctx.active_clips));
        }
        RcDrawCommand::MatrixRestore => {
            log_draw_cmd(snap, "restore");
            if let Some((prev_m, prev_clips)) = ctx.matrix_stack.pop() {
                ctx.matrix = prev_m;
                while ctx.active_clips > prev_clips {
                    ctx.ops.push(PreparedOp::PopClip);
                    ctx.active_clips -= 1;
                }
            }
        }
        RcDrawCommand::MatrixTranslate { dx, dy } => {
            log_draw_cmd(snap, "translate");
            ctx.matrix = ctx.matrix.translate(snap.coord(*dx), snap.coord(*dy));
        }
        RcDrawCommand::MatrixScale {
            sx,
            sy,
            px: cx_w,
            py: cy_w,
        } => {
            log_draw_cmd(snap, "scale");
            ctx.matrix = ctx.matrix.scale_around(
                snap.float(*sx),
                snap.float(*sy),
                snap.coord(*cx_w),
                snap.coord(*cy_w),
            );
        }
        RcDrawCommand::MatrixRotate {
            angle,
            px: cx_w,
            py: cy_w,
        } => {
            log_draw_cmd(snap, "rotate");
            ctx.matrix =
                ctx.matrix
                    .rotate_around(snap.float(*angle), snap.coord(*cx_w), snap.coord(*cy_w));
        }
        RcDrawCommand::MatrixSkew { kx, ky } => {
            log_draw_cmd(snap, "skew");
            ctx.matrix = ctx.matrix.skew(snap.float(*kx), snap.float(*ky));
        }
        RcDrawCommand::MatrixFromPath {
            path_id,
            fraction,
            v_offset,
            flags,
        } => {
            log_draw_cmd(snap, "fromPath");
            if let Some(path) = snap.path(*path_id) {
                let resolve = |w: FloatWord| snap.float(w);
                let pts = flatten_path_points(&path, &resolve);
                if let Some(first_sample) = sample_path_at_distance(&pts, 0.0) {
                    let frac = snap.float(*fraction);
                    let dist = frac * first_sample.total_length;
                    if let Some(sample) = sample_path_at_distance(&pts, dist) {
                        let v_off = snap.float(*v_offset);
                        // Normal vector (-ty, tx)
                        let px_pos = (sample.x - sample.ty * v_off) * scale;
                        let py_pos = (sample.y + sample.tx * v_off) * scale;
                        let apply_pos = (*flags & 1) != 0 || *flags == 0;
                        let apply_tan = (*flags & 2) != 0;
                        let m = if apply_tan {
                            Affine2D {
                                a: sample.tx,
                                b: sample.ty,
                                c: -sample.ty,
                                d: sample.tx,
                                tx: if apply_pos { px_pos } else { 0.0 },
                                ty: if apply_pos { py_pos } else { 0.0 },
                            }
                        } else {
                            Affine2D {
                                tx: if apply_pos { px_pos } else { 0.0 },
                                ty: if apply_pos { py_pos } else { 0.0 },
                                ..Affine2D::IDENTITY
                            }
                        };
                        ctx.matrix = ctx.matrix.concat(m);
                    }
                }
            }
        }
        RcDrawCommand::MatrixFromMesh2D {
            mesh_id,
            u,
            v,
            flags,
        } => {
            log_draw_cmd(snap, "fromMesh2D");
            let u_val = snap.float(*u);
            let v_val = snap.float(*v);
            let mat_opt = snap
                .runtime
                .borrow()
                .computed_meshes_2d
                .get(mesh_id)
                .and_then(|g| g.frame_matrix(u_val, v_val, *flags));
            if let Some(m) = mat_opt {
                ctx.matrix = ctx.matrix.concat(Affine2D {
                    a: m[0],
                    b: m[1],
                    c: m[2],
                    d: m[3],
                    tx: m[4] * scale,
                    ty: m[5] * scale,
                });
            }
        }
        RcDrawCommand::ClipRect {
            left,
            top,
            right,
            bottom,
        } => {
            log_draw_cmd(snap, "clipRect");
            let p0 = ctx.to_pt(scale, snap.float(*left), snap.float(*top));
            let p1 = ctx.to_pt(scale, snap.float(*right), snap.float(*bottom));
            let clip_bounds = bounds_from_corners(p0, p1);
            ctx.ops.push(PreparedOp::PushClip(clip_bounds));
            ctx.active_clips += 1;
        }
        RcDrawCommand::ClipPath { path_id, .. } => {
            log_draw_cmd(snap, "clipPath");
            // Approximate path clip with its tight axis-aligned bounding box in GPUI content masks.
            if let Some(path) = snap.path(*path_id) {
                let resolve = |w: FloatWord| snap.float(w);
                let pts = flatten_path_points(&path, &resolve);
                if let Some(&(x0, y0)) = pts.first() {
                    let mut min_x = x0;
                    let mut min_y = y0;
                    let mut max_x = x0;
                    let mut max_y = y0;
                    for &(x, y) in &pts {
                        min_x = min_x.min(x);
                        min_y = min_y.min(y);
                        max_x = max_x.max(x);
                        max_y = max_y.max(y);
                    }
                    let p0 = ctx.to_pt(scale, min_x, min_y);
                    let p1 = ctx.to_pt(scale, max_x, max_y);
                    ctx.ops
                        .push(PreparedOp::PushClip(bounds_from_corners(p0, p1)));
                    ctx.active_clips += 1;
                }
            }
        }

        RcDrawCommand::DrawRect {
            left,
            top,
            right,
            bottom,
            paint,
        } => {
            log_draw_cmd(snap, "drawRect");
            let l = snap.float(*left);
            let t = snap.float(*top);
            let r = snap.float(*right);
            let b = snap.float(*bottom);
            if ctx.matrix.is_axis_aligned() {
                let rect = bounds_from_corners(ctx.to_pt(scale, l, t), ctx.to_pt(scale, r, b));
                emit_quad_shape(
                    &mut ctx.ops,
                    &mut ctx.image_cache,
                    rect,
                    Corners::default(),
                    paint,
                    snap,
                    ctx.matrix,
                    ctx.ox,
                    ctx.oy,
                    scale,
                );
            } else {
                let pts = [
                    ctx.to_pt(scale, l, t),
                    ctx.to_pt(scale, r, t),
                    ctx.to_pt(scale, r, b),
                    ctx.to_pt(scale, l, b),
                ];
                emit_polygon(&mut ctx.ops, &pts, true, paint, snap, ctx.matrix);
            }
        }

        RcDrawCommand::DrawRoundRect {
            left,
            top,
            right,
            bottom,
            rx,
            ry,
            paint,
        } => {
            log_draw_cmd(snap, "drawRoundRect");
            let l = snap.float(*left);
            let t = snap.float(*top);
            let r = snap.float(*right);
            let b = snap.float(*bottom);
            let rx_v = snap.float(*rx).max(0.0);
            let ry_v = snap.float(*ry).max(0.0);
            if ctx.matrix.is_axis_aligned() {
                let radius =
                    ((snap.coord(*rx) + snap.coord(*ry)) * 0.5).max(0.0) * ctx.matrix.avg_scale();
                let rect = bounds_from_corners(ctx.to_pt(scale, l, t), ctx.to_pt(scale, r, b));
                emit_quad_shape(
                    &mut ctx.ops,
                    &mut ctx.image_cache,
                    rect,
                    Corners::all(px(radius)),
                    paint,
                    snap,
                    ctx.matrix,
                    ctx.ox,
                    ctx.oy,
                    scale,
                );
            } else {
                let pts = sample_round_rect(l, t, r, b, rx_v, ry_v, |x, y| ctx.to_pt(scale, x, y));
                emit_polygon(&mut ctx.ops, &pts, true, paint, snap, ctx.matrix);
            }
        }

        RcDrawCommand::DrawCircle {
            cx: cx_w,
            cy: cy_w,
            radius,
            paint,
        } => {
            log_draw_cmd(snap, "drawCircle");
            let cx_v = snap.float(*cx_w);
            let cy_v = snap.float(*cy_w);
            let r_v = snap.float(*radius).max(0.0);
            let uniform_axis_aligned = ctx.matrix.is_axis_aligned()
                && (ctx.matrix.a.abs() - ctx.matrix.d.abs()).abs() < 1e-4;
            if uniform_axis_aligned {
                let center = ctx.to_pt(scale, cx_v, cy_v);
                let r_px = px(r_v * scale * ctx.matrix.a.abs());
                let rect = Bounds {
                    origin: point(center.x - r_px, center.y - r_px),
                    size: size(r_px * 2.0, r_px * 2.0),
                };
                emit_quad_shape(
                    &mut ctx.ops,
                    &mut ctx.image_cache,
                    rect,
                    Corners::all(r_px),
                    paint,
                    snap,
                    ctx.matrix,
                    ctx.ox,
                    ctx.oy,
                    scale,
                );
            } else {
                let pts = sample_ellipse_arc(cx_v, cy_v, r_v, r_v, 0.0, 360.0, 96, |x, y| {
                    ctx.to_pt(scale, x, y)
                });
                emit_polygon(&mut ctx.ops, &pts, true, paint, snap, ctx.matrix);
            }
        }

        RcDrawCommand::DrawOval {
            left,
            top,
            right,
            bottom,
            paint,
        } => {
            log_draw_cmd(snap, "drawOval");
            let l = snap.float(*left);
            let t = snap.float(*top);
            let r = snap.float(*right);
            let b = snap.float(*bottom);
            let cx_v = (l + r) * 0.5;
            let cy_v = (t + b) * 0.5;
            let rx = (r - l).abs() * 0.5;
            let ry = (b - t).abs() * 0.5;
            let pts = sample_ellipse_arc(cx_v, cy_v, rx, ry, 0.0, 360.0, 96, |x, y| {
                ctx.to_pt(scale, x, y)
            });
            emit_polygon(&mut ctx.ops, &pts, true, paint, snap, ctx.matrix);
        }

        RcDrawCommand::DrawLine {
            x1,
            y1,
            x2,
            y2,
            paint,
        } => {
            log_draw_cmd(snap, "drawLine");
            let p0 = ctx.to_pt(scale, snap.float(*x1), snap.float(*y1));
            let p1 = ctx.to_pt(scale, snap.float(*x2), snap.float(*y2));
            let stroke_w = (snap.coord(paint.stroke_width) * ctx.matrix.avg_scale()).max(1.0);
            let mut pb = stroke_builder(paint, stroke_w, snap);
            pb.move_to(p0);
            pb.line_to(p1);
            if let Ok(path) = pb.build() {
                ctx.ops.push(PreparedOp::Path {
                    path: Some(path),
                    bg: resolve_paint_background(paint, snap, ctx.bounds),
                });
            }
        }

        RcDrawCommand::DrawArc {
            left,
            top,
            right,
            bottom,
            start_angle,
            sweep_angle,
            paint,
        } => {
            log_draw_cmd(snap, "drawArc");
            let l = snap.float(*left);
            let t = snap.float(*top);
            let r = snap.float(*right);
            let b = snap.float(*bottom);
            let cx_v = (l + r) * 0.5;
            let cy_v = (t + b) * 0.5;
            let rx = (r - l).abs() * 0.5;
            let ry = (b - t).abs() * 0.5;
            let start = snap.float(*start_angle);
            let sweep = snap.float(*sweep_angle);
            let steps = ((sweep.abs() / 6.0).ceil() as usize).clamp(8, 96);
            let pts = sample_ellipse_arc(cx_v, cy_v, rx, ry, start, sweep, steps, |x, y| {
                ctx.to_pt(scale, x, y)
            });
            emit_polygon(&mut ctx.ops, &pts, false, paint, snap, ctx.matrix);
        }

        RcDrawCommand::DrawSector {
            left,
            top,
            right,
            bottom,
            start_angle,
            sweep_angle,
            paint,
        } => {
            log_draw_cmd(snap, "drawSector");
            let l = snap.float(*left);
            let t = snap.float(*top);
            let r = snap.float(*right);
            let b = snap.float(*bottom);
            let cx_v = (l + r) * 0.5;
            let cy_v = (t + b) * 0.5;
            let rx = (r - l).abs() * 0.5;
            let ry = (b - t).abs() * 0.5;
            let start = snap.float(*start_angle);
            let sweep = snap.float(*sweep_angle);
            let steps = ((sweep.abs() / 6.0).ceil() as usize).clamp(8, 96);
            let mut pts = Vec::with_capacity(steps + 2);
            pts.push(ctx.to_pt(scale, cx_v, cy_v));
            pts.extend(sample_ellipse_arc(
                cx_v,
                cy_v,
                rx,
                ry,
                start,
                sweep,
                steps,
                |x, y| ctx.to_pt(scale, x, y),
            ));
            emit_polygon(&mut ctx.ops, &pts, true, paint, snap, ctx.matrix);
        }

        RcDrawCommand::DrawPath { path_id, paint } => {
            log_draw_cmd(snap, "drawPath");
            let resolved_id = if (*path_id & (1 << 30)) != 0 {
                snap.int_value(*path_id & 0xffff)
            } else {
                *path_id
            };
            if let Some(rc_path) = snap.path(resolved_id) {
                emit_rc_path(
                    &mut ctx.ops,
                    &rc_path.words,
                    paint,
                    snap,
                    ctx.matrix,
                    ctx.ox,
                    ctx.oy,
                    scale,
                    ctx.bounds,
                );
            }
        }

        RcDrawCommand::DrawTweenPath {
            path1_id,
            path2_id,
            tween,
            paint,
            ..
        } => {
            log_draw_cmd(snap, "drawTweenPath");
            if let (Some(p1), Some(p2)) = (snap.path(*path1_id), snap.path(*path2_id)) {
                let t = snap.float(*tween);
                let resolve = |w: FloatWord| snap.float(w);
                let tweened: RcPath = tween_paths(-1, &p1, &p2, t, &resolve);
                emit_rc_path(
                    &mut ctx.ops,
                    &tweened.words,
                    paint,
                    snap,
                    ctx.matrix,
                    ctx.ox,
                    ctx.oy,
                    scale,
                    ctx.bounds,
                );
            }
        }

        RcDrawCommand::DrawText {
            text_id,
            start,
            end,
            x,
            y,
            paint,
            ..
        } => {
            log_draw_cmd(snap, "drawTextRun");
            let full = snap.text(*text_id);
            let chars: Vec<char> = full.chars().collect();
            let s = (*start).max(0) as usize;
            let e = if *end < 0 {
                chars.len()
            } else {
                (*end as usize).min(chars.len())
            };
            if s < e {
                let slice: String = chars[s..e]
                    .iter()
                    .map(|&ch| if ch == '\n' { ' ' } else { ch })
                    .collect();
                let glyph_count = slice.chars().count();
                let font_size_doc = snap.float(paint.text_size).max(6.0);
                let font_size = (font_size_doc * scale * ctx.matrix.avg_scale()).max(6.0);
                let color = resolve_paint_color(paint, snap);
                let run = TextRun {
                    len: slice.len(),
                    font: Font {
                        family: canvas_font_family(snap),
                        weight: FontWeight::NORMAL,
                        ..Default::default()
                    },
                    color,
                    background_color: None,
                    underline: None,
                    strikethrough: None,
                };
                let shaped = window.text_system().shape_line(
                    SharedString::from(slice.clone()),
                    px(font_size),
                    &[run],
                    None,
                );
                let ax = snap.float(*x);
                let ay = snap.float(*y);
                let pt = ctx.to_pt(scale, ax, ay);
                let origin = point(pt.x, pt.y - shaped.ascent);
                let ahem_m = measure_ahem_single_line(&slice, font_size_doc);
                let (w_doc, h_doc, asc_doc, desc_doc) = if snap.ahem_text_metrics {
                    (ahem_m.width, ahem_m.height, ahem_m.ascent, ahem_m.descent)
                } else {
                    (
                        f32::from(shaped.width) / scale,
                        f32::from(shaped.ascent + shaped.descent) / scale,
                        f32::from(shaped.ascent) / scale,
                        f32::from(shaped.descent) / scale,
                    )
                };
                snap.runtime.borrow_mut().text_runs.push(RcTextRunRecord {
                    kind: "text",
                    text: slice,
                    glyph_count,
                    anchor_x: ax,
                    anchor_y: ay,
                    draw_x: ax,
                    draw_y: ay,
                    width: w_doc,
                    height: h_doc,
                    ascent: asc_doc,
                    descent: desc_doc,
                    font_size: font_size_doc,
                    pan_x: 0.0,
                    pan_y: 0.0,
                    glyphs: Vec::new(),
                });
                let line_height = unleaded_line_height(&shaped);
                ctx.ops.push(PreparedOp::Text {
                    line: Box::new(shaped),
                    origin,
                    line_height,
                });
            }
        }

        RcDrawCommand::DrawTextAnchored {
            text_id,
            x,
            y,
            pan_x,
            pan_y,
            paint,
            ..
        } => {
            log_draw_cmd(snap, "drawTextAnchored");
            let raw = snap.text(*text_id);
            if !raw.is_empty() {
                let single_line = raw.replace('\n', " ");
                let glyph_count = single_line.chars().count();
                let font_size_doc = snap.float(paint.text_size).max(6.0);
                let font_size = (font_size_doc * scale * ctx.matrix.avg_scale()).max(6.0);
                let color = resolve_paint_color(paint, snap);
                let run = TextRun {
                    len: single_line.len(),
                    font: Font {
                        family: canvas_font_family(snap),
                        weight: FontWeight::NORMAL,
                        ..Default::default()
                    },
                    color,
                    background_color: None,
                    underline: None,
                    strikethrough: None,
                };
                let shaped = window.text_system().shape_line(
                    SharedString::from(single_line.clone()),
                    px(font_size),
                    &[run],
                    None,
                );
                let ax = snap.float(*x);
                let ay = snap.float(*y);
                let px_f = snap.float(*pan_x);
                let raw_pan_y = if pan_y.0 == 0x7fc0_0000 {
                    f32::NAN
                } else if pan_y.reference_id().is_some() {
                    snap.float(*pan_y)
                } else {
                    f32::from_bits(pan_y.0)
                };
                let pan_y_is_nan = raw_pan_y.is_nan();
                let py_f = if pan_y_is_nan { 0.0 } else { raw_pan_y };
                let anchor = ctx.to_pt(scale, ax, ay);
                let ahem_m = measure_ahem_single_line(&single_line, font_size_doc);
                let (w_doc, h_doc, asc_doc, desc_doc) = if snap.ahem_text_metrics {
                    (ahem_m.width, ahem_m.height, ahem_m.ascent, ahem_m.descent)
                } else {
                    (
                        f32::from(shaped.width) / scale,
                        f32::from(shaped.ascent + shaped.descent) / scale,
                        f32::from(shaped.ascent) / scale,
                        f32::from(shaped.descent) / scale,
                    )
                };
                let dx_doc = -(px_f + 1.0) * 0.5 * w_doc;
                let dy_top_doc = -(1.0 - py_f) * 0.5 * h_doc;
                let draw_x = ax + dx_doc;
                let draw_y = if pan_y_is_nan {
                    ay
                } else {
                    ay + dy_top_doc + asc_doc
                };
                let text_w = f32::from(shaped.width);
                let text_h = f32::from(shaped.ascent + shaped.descent);
                let dx = -(px_f + 1.0) * 0.5 * text_w;
                let dy = if pan_y_is_nan {
                    -f32::from(shaped.ascent)
                } else {
                    -(1.0 - py_f) * 0.5 * text_h
                };
                let origin = point(anchor.x + px(dx), anchor.y + px(dy));
                if !snap.runtime.borrow().freeze_simulation {
                    snap.runtime.borrow_mut().text_runs.push(RcTextRunRecord {
                        kind: "anchored",
                        text: single_line,
                        glyph_count,
                        anchor_x: ax,
                        anchor_y: ay,
                        draw_x,
                        draw_y,
                        width: w_doc,
                        height: h_doc,
                        ascent: asc_doc,
                        descent: desc_doc,
                        font_size: font_size_doc,
                        pan_x: px_f,
                        pan_y: py_f,
                        glyphs: Vec::new(),
                    });
                }
                let line_height = unleaded_line_height(&shaped);
                ctx.ops.push(PreparedOp::Text {
                    line: Box::new(shaped),
                    origin,
                    line_height,
                });
            }
        }

        RcDrawCommand::DrawTextOnPath {
            text_id,
            path_id,
            h_offset,
            v_offset,
            paint,
        } => {
            log_draw_cmd(snap, "drawTextOnPath");
            let text = snap.text(*text_id).to_string();
            if !text.is_empty()
                && let Some(path) = snap.path(*path_id)
            {
                let resolve = |w: FloatWord| snap.float(w);
                let pts = flatten_path_points(&path, &resolve);
                let font_size_doc = snap.float(paint.text_size).max(6.0);
                let font_size = (font_size_doc * scale * ctx.matrix.avg_scale()).max(6.0);
                let color = resolve_paint_color(paint, snap);
                let mut dist = snap.float(*h_offset);
                let v_off = snap.float(*v_offset);
                let mut total_w = 0.0f32;
                let mut first_pos = (0.0f32, 0.0f32);
                let mut have_first = false;
                let mut glyphs = Vec::new();
                let family = canvas_font_family(snap);
                let outlines = crate::outline_fonts::has_font_outlines(&family);
                for ch in text.chars() {
                    let s = ch.to_string();
                    let run = TextRun {
                        len: s.len(),
                        font: Font {
                            family: family.clone(),
                            weight: FontWeight::NORMAL,
                            ..Default::default()
                        },
                        color,
                        background_color: None,
                        underline: None,
                        strikethrough: None,
                    };
                    let shaped = window.text_system().shape_line(
                        SharedString::from(s),
                        px(font_size),
                        &[run],
                        None,
                    );
                    let adv_doc = if snap.ahem_text_metrics {
                        font_size_doc
                    } else {
                        f32::from(shaped.width) / scale
                    };
                    if let Some(sample) = sample_path_at_distance(&pts, dist) {
                        let gx = sample.x - sample.ty * v_off;
                        let gy = sample.y + sample.tx * v_off;
                        let rot_deg = sample.ty.atan2(sample.tx).to_degrees();
                        glyphs.push((gx, gy, rot_deg));
                        if !have_first {
                            first_pos = (gx, gy);
                            have_first = true;
                        }
                        let pt = ctx.to_pt(scale, gx, gy);
                        // GPUI paints glyphs upright; a glyph turned off the horizontal is drawn
                        // from its outline when the host registered the font's. One the outlines
                        // cannot draw (missing, or a bitmap or colour glyph) stays upright rather
                        // than leaving a gap.
                        let rotation = sample.ty.atan2(sample.tx);
                        let turned = rotation.sin().abs() > 1e-4 || rotation.cos() < 0.0;
                        let outline = if turned && outlines {
                            crate::outline_fonts::glyph_outline(
                                &family,
                                ch,
                                crate::outline_fonts::GlyphPlacement {
                                    origin: pt,
                                    rotation,
                                    font_size,
                                },
                            )
                        } else {
                            crate::outline_fonts::GlyphOutline::Unsupported
                        };
                        match outline {
                            crate::outline_fonts::GlyphOutline::Path(path) => {
                                ctx.ops.push(PreparedOp::Path {
                                    path: Some(path),
                                    bg: Background::from(color),
                                });
                            }
                            crate::outline_fonts::GlyphOutline::Empty => {}
                            crate::outline_fonts::GlyphOutline::Unsupported => {
                                let origin = point(pt.x, pt.y - shaped.ascent);
                                let line_height = unleaded_line_height(&shaped);
                                ctx.ops.push(PreparedOp::Text {
                                    line: Box::new(shaped),
                                    origin,
                                    line_height,
                                });
                            }
                        }
                    }
                    dist += adv_doc;
                    total_w += adv_doc;
                }
                if !snap.runtime.borrow().freeze_simulation {
                    snap.runtime.borrow_mut().text_runs.push(RcTextRunRecord {
                        kind: "path",
                        glyph_count: text.chars().count(),
                        text,
                        anchor_x: first_pos.0,
                        anchor_y: first_pos.1,
                        draw_x: first_pos.0,
                        draw_y: first_pos.1,
                        width: total_w,
                        height: font_size_doc,
                        ascent: font_size_doc * 0.8,
                        descent: font_size_doc * 0.2,
                        font_size: font_size_doc,
                        pan_x: 0.0,
                        pan_y: 0.0,
                        glyphs,
                    });
                }
            }
        }

        RcDrawCommand::DrawTextOnCircle {
            text_id,
            cx: cx_w,
            cy: cy_w,
            radius,
            start_angle,
            warp_radius_offset,
            paint,
            ..
        } => {
            log_draw_cmd(snap, "drawTextOnCircle");
            let text = snap.text(*text_id).to_string();
            if !text.is_empty() {
                let cx_v = snap.float(*cx_w);
                let cy_v = snap.float(*cy_w);
                let r_v = (snap.float(*radius) + snap.float(*warp_radius_offset)).max(1.0);
                let start_rad = snap.float(*start_angle) * PI / 180.0;
                let font_size_doc = snap.float(paint.text_size).max(6.0);
                let font_size = (font_size_doc * scale * ctx.matrix.avg_scale()).max(6.0);
                let color = resolve_paint_color(paint, snap);
                let mut angle = start_rad;
                let mut total_w = 0.0f32;
                let mut glyphs = Vec::new();
                for ch in text.chars() {
                    let s = ch.to_string();
                    let run = TextRun {
                        len: s.len(),
                        font: Font {
                            family: canvas_font_family(snap),
                            weight: FontWeight::NORMAL,
                            ..Default::default()
                        },
                        color,
                        background_color: None,
                        underline: None,
                        strikethrough: None,
                    };
                    let shaped = window.text_system().shape_line(
                        SharedString::from(s),
                        px(font_size),
                        &[run],
                        None,
                    );
                    let adv_doc = if snap.ahem_text_metrics {
                        font_size_doc
                    } else {
                        f32::from(shaped.width) / scale
                    };
                    let half_dtheta = (adv_doc * 0.5) / r_v;
                    let mid = angle + half_dtheta;
                    let cx_g = cx_v + r_v * mid.cos();
                    let cy_g = cy_v + r_v * mid.sin();
                    let gx = cx_g - adv_doc * 0.5;
                    let gy = cy_g;
                    // GPUI paints these glyphs upright, so the trace reports them at 0°: what is
                    // drawn, not the tangent a rotating player would turn them to.
                    glyphs.push((gx, gy, 0.0));
                    let pt = ctx.to_pt(scale, gx, gy);
                    let origin = point(pt.x, pt.y - shaped.ascent);
                    let line_height = unleaded_line_height(&shaped);
                    ctx.ops.push(PreparedOp::Text {
                        line: Box::new(shaped),
                        origin,
                        line_height,
                    });
                    angle += adv_doc / r_v;
                    total_w += adv_doc;
                }
                // Every glyph drawn above is reported, as the other text operations report theirs,
                // so `total_glyphs` and `glyph_runs` describe the frame rather than under-count it.
                if !snap.runtime.borrow().freeze_simulation {
                    let (first_x, first_y, _) = glyphs[0];
                    snap.runtime.borrow_mut().text_runs.push(RcTextRunRecord {
                        kind: "circle",
                        glyph_count: glyphs.len(),
                        text,
                        anchor_x: first_x,
                        anchor_y: first_y,
                        draw_x: first_x,
                        draw_y: first_y,
                        width: total_w,
                        height: font_size_doc,
                        ascent: font_size_doc * 0.8,
                        descent: font_size_doc * 0.2,
                        font_size: font_size_doc,
                        pan_x: 0.0,
                        pan_y: 0.0,
                        glyphs,
                    });
                }
            }
        }

        RcDrawCommand::DrawBitmapFontText {
            text_id,
            bitmap_font_id,
            start,
            end,
            x,
            y,
            glyph_spacing,
            ..
        } => {
            log_draw_cmd(snap, "drawBitmapFontTextRun");
            draw_bitmap_font_run(
                snap,
                ctx,
                *text_id,
                *bitmap_font_id,
                *start,
                *end,
                snap.float(*x),
                snap.float(*y),
                snap.float(*glyph_spacing),
                scale,
            );
        }

        RcDrawCommand::DrawBitmapFontTextOnPath {
            text_id,
            bitmap_font_id,
            path_id,
            start,
            end,
            y_adj,
            glyph_spacing,
            ..
        } => {
            log_draw_cmd(snap, "drawBitmapFontTextRunOnPath");
            if let Some(path) = snap.path(*path_id) {
                let resolve = |w: FloatWord| snap.float(w);
                let pts = flatten_path_points(&path, &resolve);
                if let Some(sample) = sample_path_at_distance(&pts, 0.0) {
                    draw_bitmap_font_run(
                        snap,
                        ctx,
                        *text_id,
                        *bitmap_font_id,
                        *start,
                        *end,
                        sample.x,
                        sample.y + snap.float(*y_adj),
                        snap.float(*glyph_spacing),
                        scale,
                    );
                }
            }
        }

        RcDrawCommand::DrawBitmapTextAnchored {
            text_id,
            bitmap_font_id,
            start,
            end,
            x,
            y,
            pan_x,
            pan_y,
            glyph_spacing,
            ..
        } => {
            log_draw_cmd(snap, "drawBitmapTextAnchored");
            let s = snap.float(*start) as i32;
            let e = snap.float(*end) as i32;
            let spacing = snap.float(*glyph_spacing);
            let mut draw_x = snap.float(*x);
            let mut draw_y = snap.float(*y);
            if let Some(font) = snap.doc.bitmap_fonts.get(bitmap_font_id) {
                let text = slice_text_range(snap.text(*text_id), s, e);
                let b = crate::runtime::measure_bitmap_text(font, &text, spacing);
                let px_f = snap.float(*pan_x);
                let py_f = snap.float(*pan_y);
                draw_x -= (px_f + 1.0) * 0.5 * b.width;
                draw_y -= (1.0 - py_f) * 0.5 * b.height;
            }
            draw_bitmap_font_run(
                snap,
                ctx,
                *text_id,
                *bitmap_font_id,
                s,
                e,
                draw_x,
                draw_y,
                spacing,
                scale,
            );
        }

        RcDrawCommand::DrawBitmap {
            image_id,
            left,
            top,
            right,
            bottom,
            ..
        } => {
            log_draw_cmd(snap, "drawBitmap");
            if let Some(image) = snap.images.get(image_id) {
                let rect = bounds_from_corners(
                    ctx.to_pt(scale, snap.float(*left), snap.float(*top)),
                    ctx.to_pt(scale, snap.float(*right), snap.float(*bottom)),
                );
                let resampled = snap.textures_3d.get(image_id).and_then(|tex| {
                    resample_bitmap_clamped(
                        *image_id,
                        tex,
                        (0.0, 0.0, tex.width as f32, tex.height as f32),
                        rect,
                        &mut ctx.image_cache,
                    )
                });
                if let Some((b, resampled_img)) = resampled {
                    ctx.ops.push(PreparedOp::Image {
                        bounds: b,
                        image_bounds: b,
                        image: resampled_img,
                    });
                } else {
                    ctx.ops.push(PreparedOp::Image {
                        bounds: rect,
                        image_bounds: rect,
                        image: image.clone(),
                    });
                }
            }
        }

        RcDrawCommand::DrawBitmapScaled {
            image_id,
            src_left,
            src_top,
            src_right,
            src_bottom,
            dst_left,
            dst_top,
            dst_right,
            dst_bottom,
            scale_type,
            scale_factor,
            ..
        } => {
            log_draw_cmd(snap, "drawBitmapScaled");
            if let Some(image) = snap.images.get(image_id) {
                let dst = bounds_from_corners(
                    ctx.to_pt(scale, snap.float(*dst_left), snap.float(*dst_top)),
                    ctx.to_pt(scale, snap.float(*dst_right), snap.float(*dst_bottom)),
                );
                let img_size = image.size(0);
                let img_w = (img_size.width.0 as f32).max(1.0);
                let img_h = (img_size.height.0 as f32).max(1.0);
                let sl = snap.float(*src_left);
                let st = snap.float(*src_top);
                let sr = snap.float(*src_right);
                let sb = snap.float(*src_bottom);
                let (paint_dst, image_bounds) = compute_scaled_image_bounds(
                    dst,
                    (sl, st, sr, sb),
                    (img_w, img_h),
                    *scale_type,
                    snap.float(*scale_factor),
                    scale,
                );
                let visible_src =
                    visible_source_rect(paint_dst, image_bounds, (sl, st, sr, sb), (img_w, img_h));
                let resampled = snap.textures_3d.get(image_id).and_then(|tex| {
                    resample_bitmap_clamped(
                        *image_id,
                        tex,
                        visible_src,
                        paint_dst,
                        &mut ctx.image_cache,
                    )
                });
                if let Some((b, resampled_img)) = resampled {
                    ctx.ops.push(PreparedOp::Image {
                        bounds: b,
                        image_bounds: b,
                        image: resampled_img,
                    });
                } else {
                    ctx.ops.push(PreparedOp::Image {
                        bounds: paint_dst,
                        image_bounds,
                        image: image.clone(),
                    });
                }
            }
        }

        RcDrawCommand::AddMesh2D(op) => {
            log_draw_cmd(snap, "addMesh2D");
            snap.runtime.borrow_mut().expand_mesh2d(op, &snap.doc);
        }

        RcDrawCommand::DrawMesh2D { mesh_id, paint, .. } => {
            log_draw_cmd(snap, "drawMesh2D");
            let geom_opt = snap
                .runtime
                .borrow()
                .computed_meshes_2d
                .get(mesh_id)
                .cloned();
            if let Some(geom) = geom_opt {
                let mut t = 0usize;
                let default_bg = resolve_paint_background(paint, snap, ctx.bounds);
                while t + 2 < geom.indices.len() {
                    let i0 = geom.indices[t];
                    let i1 = geom.indices[t + 1];
                    let i2 = geom.indices[t + 2];
                    let pts = [
                        ctx.to_pt(scale, geom.positions[i0 * 2], geom.positions[i0 * 2 + 1]),
                        ctx.to_pt(scale, geom.positions[i1 * 2], geom.positions[i1 * 2 + 1]),
                        ctx.to_pt(scale, geom.positions[i2 * 2], geom.positions[i2 * 2 + 1]),
                    ];
                    let bg = if i0 < geom.colors.len() {
                        Background::from(argb_to_hsla(geom.colors[i0]))
                    } else {
                        default_bg
                    };
                    let mut pb = PathBuilder::fill();
                    pb.move_to(pts[0]);
                    pb.line_to(pts[1]);
                    pb.line_to(pts[2]);
                    pb.close();
                    if let Ok(path) = pb.build() {
                        ctx.ops.push(PreparedOp::Path {
                            path: Some(path),
                            bg,
                        });
                    }
                    t += 3;
                }
            }
        }

        RcDrawCommand::DrawToBitmap { .. } => {
            log_draw_cmd(snap, "drawToBitmap");
        }

        RcDrawCommand::DrawContent => {
            log_draw_cmd(snap, "drawContent");
        }

        RcDrawCommand::ThreeD(cmd3d) => {
            if matches!(cmd3d, Rc3DCommand::DrawMesh { .. }) {
                if let Some(Some(composite)) = ctx
                    .composites_3d
                    .get_mut(ctx.draw3d_cursor)
                    .map(Option::take)
                {
                    let (l, t, r, b) = composite.pixel_rect;
                    let (bw, bh) = composite.buffer_size;
                    if bw > 0 && bh > 0 && r > l && b > t {
                        let sx = f32::from(ctx.bounds.size.width) / (bw as f32);
                        let sy = f32::from(ctx.bounds.size.height) / (bh as f32);
                        let dst = Bounds {
                            origin: point(
                                px(ctx.ox + (l as f32) * sx),
                                px(ctx.oy + (t as f32) * sy),
                            ),
                            size: size(px(((r - l) as f32) * sx), px(((b - t) as f32) * sy)),
                        };
                        ctx.ops.push(PreparedOp::Image {
                            bounds: dst,
                            image_bounds: dst,
                            image: composite.image,
                        });
                    }
                }
                ctx.draw3d_cursor += 1;
            }
        }

        RcDrawCommand::EvalOp(_)
        | RcDrawCommand::Conditional { .. }
        | RcDrawCommand::Loop { .. }
        | RcDrawCommand::Impulse { .. }
        | RcDrawCommand::ParticleReseed { .. }
        | RcDrawCommand::ParticleLoop { .. }
        | RcDrawCommand::ParticleCompare { .. }
        | RcDrawCommand::FunctionCall { .. }
        | RcDrawCommand::RunAction { .. } => {}
    }
}

fn slice_text_range(full: &str, start: i32, end: i32) -> String {
    let chars: Vec<char> = full.chars().collect();
    let s = start.max(0) as usize;
    let e = if end < 0 {
        chars.len()
    } else {
        (end as usize).min(chars.len())
    };
    if s < e {
        chars[s..e].iter().collect()
    } else {
        String::new()
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_bitmap_font_run(
    snap: &RcFrameSnapshot,
    ctx: &mut CanvasExecCtx<'_>,
    text_id: i32,
    bitmap_font_id: i32,
    start: i32,
    end: i32,
    x_start: f32,
    y_start: f32,
    glyph_spacing: f32,
    scale: f32,
) {
    let Some(font) = snap.doc.bitmap_fonts.get(&bitmap_font_id) else {
        return;
    };
    let text = slice_text_range(snap.text(text_id), start, end);
    let mut x = x_start;
    let mut pos = 0usize;
    let mut prev: Option<&str> = None;
    let mut first = true;
    while pos < text.len() {
        if let Some(glyph) = font.lookup_glyph(&text, pos) {
            if !first {
                x += glyph_spacing;
            }
            if let Some(p) = prev {
                let pair = format!("{p}{}", glyph.chars);
                if let Some(&kern) = font.kerning.get(&pair) {
                    x += kern as f32;
                }
            }
            let gx = x + glyph.margin_left as f32;
            let gy = y_start + glyph.margin_top as f32;
            let gw = glyph.bitmap_width as f32;
            let gh = glyph.bitmap_height as f32;
            if let Some(img) = snap.images.get(&glyph.bitmap_id) {
                let rect = bounds_from_corners(
                    ctx.to_pt(scale, gx, gy),
                    ctx.to_pt(scale, gx + gw, gy + gh),
                );
                ctx.ops.push(PreparedOp::Image {
                    bounds: rect,
                    image_bounds: rect,
                    image: img.clone(),
                });
            }
            x += (glyph.margin_left as f32) + gw + (glyph.margin_right as f32);
            prev = Some(glyph.chars.as_str());
            pos += glyph.chars.len().max(1);
            first = false;
        } else {
            pos += text[pos..].chars().next().map(char::len_utf8).unwrap_or(1);
        }
    }
}

/// Computes `(paint_dst_bounds, full_image_bounds)` for `Window::paint_image` so GPUI natively
/// crops a bitmap source sub-rectangle `(src_l, src_t, src_r, src_b)` and honors AndroidX
/// `DrawBitmapScaled` `scale_type`.
pub fn compute_scaled_image_bounds(
    dst: Bounds<Pixels>,
    src_rect: (f32, f32, f32, f32),
    img_size: (f32, f32),
    scale_type: i32,
    scale_factor: f32,
    unit_scale: f32,
) -> (Bounds<Pixels>, Bounds<Pixels>) {
    let (img_w, img_h) = (img_size.0.max(1.0), img_size.1.max(1.0));
    let (mut sl, mut st, mut sr, mut sb) = src_rect;
    if sr <= sl || sb <= st {
        sl = 0.0;
        st = 0.0;
        sr = img_w;
        sb = img_h;
    }
    let src_w = (sr - sl).max(1e-4);
    let src_h = (sb - st).max(1e-4);
    let dst_x = f32::from(dst.origin.x);
    let dst_y = f32::from(dst.origin.y);
    let dst_w = f32::from(dst.size.width).max(0.0);
    let dst_h = f32::from(dst.size.height).max(0.0);
    if dst_w <= 0.0 || dst_h <= 0.0 {
        return (dst, dst);
    }

    let (sx, sy, out_w, out_h) = match scale_type {
        bitmap_scale::NONE => {
            let s = unit_scale;
            (s, s, src_w * s, src_h * s)
        }
        bitmap_scale::INSIDE => {
            let s = (dst_w / src_w).min(dst_h / src_h).min(unit_scale);
            (s, s, src_w * s, src_h * s)
        }
        bitmap_scale::FILL_WIDTH => {
            let s = dst_w / src_w;
            (s, s, dst_w, src_h * s)
        }
        bitmap_scale::FILL_HEIGHT => {
            let s = dst_h / src_h;
            (s, s, src_w * s, dst_h)
        }
        bitmap_scale::FIT => {
            let s = (dst_w / src_w).min(dst_h / src_h);
            (s, s, src_w * s, src_h * s)
        }
        bitmap_scale::CROP => {
            let s = (dst_w / src_w).max(dst_h / src_h);
            (s, s, src_w * s, src_h * s)
        }
        bitmap_scale::FIXED_SCALE => {
            let s = (if scale_factor.is_finite() && scale_factor > 0.0 {
                scale_factor
            } else {
                1.0
            }) * unit_scale;
            (s, s, src_w * s, src_h * s)
        }
        // FIT_BOUNDS (6) or default: fill destination rect directly.
        _ => (dst_w / src_w, dst_h / src_h, dst_w, dst_h),
    };

    let content_x = dst_x + (dst_w - out_w) * 0.5;
    let content_y = dst_y + (dst_h - out_h) * 0.5;

    let image_bounds = Bounds {
        origin: point(px(content_x - sl * sx), px(content_y - st * sy)),
        size: size(px(img_w * sx), px(img_h * sy)),
    };
    let content_bounds = Bounds {
        origin: point(px(content_x), px(content_y)),
        size: size(px(out_w), px(out_h)),
    };
    let paint_dst = dst.intersect(&content_bounds);
    (paint_dst, image_bounds)
}

fn paint_ops_range(
    ops: &mut [PreparedOp],
    cursor: &mut usize,
    clip_bounds: Bounds<Pixels>,
    window: &mut Window,
    cx: &mut App,
) {
    window.with_content_mask(
        Some(ContentMask {
            bounds: clip_bounds,
        }),
        |window| {
            while *cursor < ops.len() {
                let idx = *cursor;
                *cursor += 1;
                match &mut ops[idx] {
                    PreparedOp::PushClip(inner_clip) => {
                        let next_clip = clip_bounds.intersect(inner_clip);
                        paint_ops_range(ops, cursor, next_clip, window, cx);
                    }
                    PreparedOp::PopClip => {
                        return;
                    }
                    PreparedOp::QuadFill { bounds, bg, radii } => {
                        window.paint_quad(fill(*bounds, *bg).corner_radii(*radii));
                    }
                    PreparedOp::QuadStroke {
                        bounds,
                        color,
                        width,
                        radii,
                    } => {
                        let mut quad = outline(*bounds, *color, gpui::BorderStyle::Solid);
                        quad.border_widths = gpui::Edges::all(*width);
                        quad.corner_radii = *radii;
                        window.paint_quad(quad);
                    }
                    PreparedOp::Path { path, bg } => {
                        if let Some(p) = path.take() {
                            window.paint_path(p, *bg);
                        }
                    }
                    PreparedOp::Text {
                        line,
                        origin,
                        line_height,
                    } => {
                        let _ =
                            line.paint(*origin, *line_height, TextAlign::Left, None, window, cx);
                    }
                    PreparedOp::Image {
                        bounds,
                        image_bounds,
                        image,
                    } => {
                        let _ = window.paint_image(
                            *bounds,
                            *image_bounds,
                            Corners::default(),
                            image.clone(),
                            0,
                            false,
                        );
                    }
                }
            }
        },
    );
}

fn bounds_from_corners(p0: Point<Pixels>, p1: Point<Pixels>) -> Bounds<Pixels> {
    let min_x = p0.x.min(p1.x);
    let min_y = p0.y.min(p1.y);
    let max_x = p0.x.max(p1.x);
    let max_y = p0.y.max(p1.y);
    Bounds {
        origin: point(min_x, min_y),
        size: size(max_x - min_x, max_y - min_y),
    }
}

/// A stroke `width` pixels wide with the paint's cap, join and miter limit, as Android's `Paint`
/// strokes it (`Paint.Cap` / `Paint.Join` ordinals, miter limit 4 unless set).
fn stroke_builder(paint: &RcPaint, width: f32, snap: &RcFrameSnapshot) -> PathBuilder {
    let line_cap = match paint.stroke_cap {
        stroke_cap::ROUND => LineCap::Round,
        stroke_cap::SQUARE => LineCap::Square,
        _ => LineCap::Butt,
    };
    let line_join = match paint.stroke_join {
        stroke_join::ROUND => LineJoin::Round,
        stroke_join::BEVEL => LineJoin::Bevel,
        _ => LineJoin::Miter,
    };
    let miter_limit = snap.float(paint.stroke_miter);
    PathBuilder::stroke(px(width)).with_style(PathStyle::Stroke(StrokeOptions {
        line_width: width,
        line_cap,
        line_join,
        miter_limit: if miter_limit.is_finite() && miter_limit >= 1.0 {
            miter_limit
        } else {
            4.0
        },
    }))
}

fn resolve_paint_color(paint: &RcPaint, snap: &RcFrameSnapshot) -> Hsla {
    let argb = match paint.color_id {
        Some(id) => snap.color_argb(id),
        None => paint.color_argb,
    };
    let alpha = snap.float(paint.alpha);
    argb_with_alpha(argb, alpha)
}

fn resolve_paint_argb(paint: &RcPaint, snap: &RcFrameSnapshot) -> u32 {
    let base = match paint.color_id {
        Some(id) => snap.color_argb(id),
        None => paint.color_argb,
    };
    let alpha = snap.float(paint.alpha);
    if !alpha.is_finite() || (alpha - 1.0).abs() < 1e-4 {
        return base;
    }
    let a = ((((base >> 24) & 0xff) as f32) * alpha.clamp(0.0, 1.0)).round() as u32;
    (a.min(255) << 24) | (base & 0x00ff_ffff)
}

enum Resolved3DStep<'a> {
    DefineMesh {
        cmd_idx: usize,
        id: i32,
        indices: &'a [i32],
        verts: &'a [f32],
        normals: &'a [f32],
        uv: &'a [f32],
    },
    SetCamera {
        projection: i32,
        proj: Vec<f32>,
        view: Vec<f32>,
    },
    MatrixOp {
        sub: i32,
        args: Vec<f32>,
    },
    DrawMesh {
        mesh_id: i32,
        mode: i32,
        color_argb: u32,
    },
    PaintState {
        sub: i32,
        params: Vec<f32>,
    },
    SetLights {
        types: &'a [i32],
        colors: &'a [u32],
        params: Vec<f32>,
    },
    SetTexture {
        bitmap_id: i32,
    },
    MeshPrimitive {
        cmd_idx: usize,
        id: i32,
        prim_type: i32,
        segments: f32,
        flags: i32,
        channels: Vec<Vec<f32>>,
        cache_key: Vec<u32>,
    },
    MeshExpression {
        cmd_idx: usize,
        id: i32,
        surface_type: i32,
        flags: i32,
        params: Vec<f32>,
        position: &'a [Vec<FloatWord>],
        normal: &'a [Vec<FloatWord>],
        uv: &'a [Vec<FloatWord>],
        cache_key: Vec<u32>,
    },
}

fn hash_f32_slice(h: &mut DefaultHasher, values: &[f32]) {
    values.len().hash(h);
    for &v in values {
        v.to_bits().hash(h);
    }
}

fn prepare_3d_pass_ref<'a>(
    commands: &'a [RcDrawCommand],
    snap: &RcFrameSnapshot,
    buf_w: usize,
    buf_h: usize,
) -> (u64, Vec<Resolved3DStep<'a>>) {
    prepare_3d_pass_inner(commands, snap, None, buf_w, buf_h)
}

fn prepare_3d_pass_mut<'a>(
    commands: &'a [RcDrawCommand],
    snap: &mut RcFrameSnapshot,
    buf_w: usize,
    buf_h: usize,
) -> (u64, Vec<Resolved3DStep<'a>>) {
    let mut h = DefaultHasher::new();
    (Arc::as_ptr(&snap.doc) as usize).hash(&mut h);
    buf_w.hash(&mut h);
    buf_h.hash(&mut h);
    snap.orbit_3d.to_bits_key().hash(&mut h);
    snap.wireframe_3d.hash(&mut h);

    let mut steps = Vec::new();
    for (cmd_idx, cmd) in commands.iter().enumerate() {
        let RcDrawCommand::ThreeD(cmd3d) = cmd else {
            continue;
        };
        if let Rc3DCommand::VectorExpression {
            id,
            dimension,
            program,
            ..
        } = cmd3d
        {
            crate::three_d::vector_rpn::apply_vector_expression(
                *id,
                *dimension,
                program,
                &mut snap.floats,
            );
            continue;
        }
        resolve_one_3d_cmd(cmd_idx, cmd3d, snap, &mut h, &mut steps);
    }
    (h.finish(), steps)
}

fn prepare_3d_pass_inner<'a>(
    commands: &'a [RcDrawCommand],
    snap: &RcFrameSnapshot,
    _unused: Option<()>,
    buf_w: usize,
    buf_h: usize,
) -> (u64, Vec<Resolved3DStep<'a>>) {
    let mut h = DefaultHasher::new();
    (Arc::as_ptr(&snap.doc) as usize).hash(&mut h);
    buf_w.hash(&mut h);
    buf_h.hash(&mut h);
    snap.orbit_3d.to_bits_key().hash(&mut h);
    snap.wireframe_3d.hash(&mut h);

    let mut steps = Vec::new();
    for (cmd_idx, cmd) in commands.iter().enumerate() {
        let RcDrawCommand::ThreeD(cmd3d) = cmd else {
            continue;
        };
        resolve_one_3d_cmd(cmd_idx, cmd3d, snap, &mut h, &mut steps);
    }
    (h.finish(), steps)
}

fn resolve_one_3d_cmd<'a>(
    cmd_idx: usize,
    cmd3d: &'a Rc3DCommand,
    snap: &RcFrameSnapshot,
    h: &mut DefaultHasher,
    steps: &mut Vec<Resolved3DStep<'a>>,
) {
    match cmd3d {
        Rc3DCommand::DefineMesh {
            id,
            indices,
            verts,
            normals,
            uv,
        } => {
            0u8.hash(h);
            id.hash(h);
            cmd_idx.hash(h);
            steps.push(Resolved3DStep::DefineMesh {
                cmd_idx,
                id: *id,
                indices,
                verts,
                normals,
                uv,
            });
        }
        Rc3DCommand::SetCamera {
            projection,
            proj_params,
            view_params,
        } => {
            let proj: Vec<f32> = proj_params.iter().map(|&w| snap.float(w)).collect();
            let view: Vec<f32> = view_params.iter().map(|&w| snap.float(w)).collect();
            1u8.hash(h);
            projection.hash(h);
            hash_f32_slice(h, &proj);
            hash_f32_slice(h, &view);
            steps.push(Resolved3DStep::SetCamera {
                projection: *projection,
                proj,
                view,
            });
        }
        Rc3DCommand::MatrixOp { sub, args } => {
            let resolved: Vec<f32> = args.iter().map(|&w| snap.float(w)).collect();
            2u8.hash(h);
            sub.hash(h);
            hash_f32_slice(h, &resolved);
            steps.push(Resolved3DStep::MatrixOp {
                sub: *sub,
                args: resolved,
            });
        }
        Rc3DCommand::DrawMesh {
            mesh_id,
            mode,
            paint,
        } => {
            let color_argb = resolve_paint_argb(paint, snap);
            3u8.hash(h);
            mesh_id.hash(h);
            mode.hash(h);
            color_argb.hash(h);
            steps.push(Resolved3DStep::DrawMesh {
                mesh_id: *mesh_id,
                mode: *mode,
                color_argb,
            });
        }
        Rc3DCommand::PaintState { sub, params } => {
            let resolved: Vec<f32> = params.iter().map(|&w| snap.float(w)).collect();
            4u8.hash(h);
            sub.hash(h);
            hash_f32_slice(h, &resolved);
            steps.push(Resolved3DStep::PaintState {
                sub: *sub,
                params: resolved,
            });
        }
        Rc3DCommand::SetLights {
            types,
            colors,
            params,
        } => {
            let resolved: Vec<f32> = params.iter().map(|&w| snap.float(w)).collect();
            5u8.hash(h);
            types.hash(h);
            colors.hash(h);
            hash_f32_slice(h, &resolved);
            steps.push(Resolved3DStep::SetLights {
                types,
                colors,
                params: resolved,
            });
        }
        Rc3DCommand::VectorExpression { .. } => {}
        Rc3DCommand::SetTexture { bitmap_id } => {
            6u8.hash(h);
            bitmap_id.hash(h);
            steps.push(Resolved3DStep::SetTexture {
                bitmap_id: *bitmap_id,
            });
        }
        Rc3DCommand::MeshPrimitive {
            id,
            prim_type,
            segments,
            flags,
            channels,
        } => {
            let seg = snap.float(*segments);
            let resolved_channels: Vec<Vec<f32>> = channels
                .iter()
                .map(|ch| ch.iter().map(|&w| snap.float(w)).collect())
                .collect();
            let mut cache_key = Vec::new();
            cache_key.push(seg.to_bits());
            for ch in &resolved_channels {
                cache_key.push(ch.len() as u32);
                for &v in ch {
                    cache_key.push(v.to_bits());
                }
            }
            7u8.hash(h);
            id.hash(h);
            prim_type.hash(h);
            flags.hash(h);
            cache_key.hash(h);
            steps.push(Resolved3DStep::MeshPrimitive {
                cmd_idx,
                id: *id,
                prim_type: *prim_type,
                segments: seg,
                flags: *flags,
                channels: resolved_channels,
                cache_key,
            });
        }
        Rc3DCommand::MeshExpression {
            id,
            surface_type,
            flags,
            params,
            position,
            normal,
            uv,
        } => {
            let resolved_params: Vec<f32> = params.iter().map(|&w| snap.float(w)).collect();
            let mut cache_key = Vec::new();
            for &v in &resolved_params {
                cache_key.push(v.to_bits());
            }
            // Capture every referenced float variable and float array into the cache key so
            // time-varying surfaces rebuild while static surfaces stay cached.
            for group in [position, normal, uv] {
                for expr in group {
                    for &word in expr {
                        if word.is_array_reference() {
                            if let Some(arr_id) = word.reference_id() {
                                if let Some(arr) = snap.float_arrays.get(&arr_id) {
                                    cache_key.push(arr.len() as u32);
                                    for &v in arr {
                                        cache_key.push(v.to_bits());
                                    }
                                } else {
                                    cache_key.push(u32::MAX);
                                }
                            }
                        } else if crate::three_d::vector_rpn::is_resolvable_token(word) {
                            cache_key.push(snap.float(word).to_bits());
                        }
                    }
                }
            }
            8u8.hash(h);
            id.hash(h);
            surface_type.hash(h);
            flags.hash(h);
            cache_key.hash(h);
            steps.push(Resolved3DStep::MeshExpression {
                cmd_idx,
                id: *id,
                surface_type: *surface_type,
                flags: *flags,
                params: resolved_params,
                position,
                normal,
                uv,
                cache_key,
            });
        }
    }
}

fn execute_3d_pass(
    engine: &mut Rc3DEngine,
    mesh_cache: &mut HashMap<usize, (Vec<u32>, Option<Arc<Rc3DMeshData>>)>,
    steps: &[Resolved3DStep<'_>],
    snap: &RcFrameSnapshot,
    buf_w: usize,
    buf_h: usize,
) -> Vec<Option<Rc3DComposite>> {
    engine.begin_pass(buf_w, buf_h, snap.orbit_3d, snap.wireframe_3d);
    let mut composites = Vec::new();

    for step in steps {
        match step {
            Resolved3DStep::DefineMesh {
                cmd_idx,
                id,
                indices,
                verts,
                normals,
                uv,
            } => {
                let mesh = mesh_cache
                    .entry(*cmd_idx)
                    .or_insert_with(|| {
                        (
                            Vec::new(),
                            Some(Arc::new(Rc3DMeshData {
                                verts: verts.to_vec(),
                                normals: normals.to_vec(),
                                indices: indices.to_vec(),
                                uv: if uv.is_empty() {
                                    None
                                } else {
                                    Some(uv.to_vec())
                                },
                            })),
                        )
                    })
                    .1
                    .clone();
                if let Some(m) = mesh {
                    engine.define_mesh(*id, m);
                }
            }
            Resolved3DStep::SetCamera {
                projection,
                proj,
                view,
            } => {
                engine.set_camera(*projection, proj, view);
            }
            Resolved3DStep::MatrixOp { sub, args } => {
                engine.matrix_op(*sub, args);
            }
            Resolved3DStep::PaintState { sub, params } => match *sub {
                three_d::P3_CLEAR_DEPTH => engine.clear_depth(),
                three_d::P3_MATERIAL if params.len() >= 2 => {
                    engine.set_material(params[0], params[1]);
                }
                three_d::P3_DEPTH_BIAS if params.len() >= 2 => {
                    engine.set_depth_bias(params[0], params[1]);
                }
                _ => {}
            },
            Resolved3DStep::SetLights {
                types,
                colors,
                params,
            } => {
                engine.set_lights(types, colors, params);
            }
            Resolved3DStep::SetTexture { bitmap_id } => {
                let resolved_id = if *bitmap_id == 0 {
                    0
                } else if (*bitmap_id & 0x4000_0000) != 0 {
                    snap.int_value(*bitmap_id & 0xffff)
                } else {
                    *bitmap_id & 0xffff
                };
                let tex = if resolved_id == 0 {
                    None
                } else {
                    snap.textures_3d.get(&resolved_id).cloned()
                };
                engine.set_texture(tex);
            }
            Resolved3DStep::MeshPrimitive {
                cmd_idx,
                id,
                prim_type,
                segments,
                flags,
                channels,
                cache_key,
            } => {
                let mesh = match mesh_cache.get(cmd_idx) {
                    Some((k, m)) if k == cache_key => m.clone(),
                    _ => {
                        let built = crate::three_d::primitives::build_primitive(
                            *prim_type, *segments, *flags, channels,
                        )
                        .map(Arc::new);
                        mesh_cache.insert(*cmd_idx, (cache_key.clone(), built.clone()));
                        built
                    }
                };
                if let Some(m) = mesh {
                    engine.define_mesh(*id, m);
                }
            }
            Resolved3DStep::MeshExpression {
                cmd_idx,
                id,
                surface_type,
                flags,
                params,
                position,
                normal,
                uv,
                cache_key,
            } => {
                let mesh = match mesh_cache.get(cmd_idx) {
                    Some((k, m)) if k == cache_key => m.clone(),
                    _ => {
                        let built = crate::three_d::mesh_expr::generate_mesh_expression(
                            *surface_type,
                            *flags,
                            params,
                            position,
                            normal,
                            uv,
                            &snap.floats,
                            &snap.float_arrays,
                        )
                        .map(Arc::new);
                        mesh_cache.insert(*cmd_idx, (cache_key.clone(), built.clone()));
                        built
                    }
                };
                if let Some(m) = mesh {
                    engine.define_mesh(*id, m);
                }
            }
            Resolved3DStep::DrawMesh {
                mesh_id,
                mode,
                color_argb,
            } => {
                engine.set_base_color(*color_argb);
                composites.push(
                    engine
                        .draw_mesh_to_bgra(*mesh_id, *mode)
                        .and_then(Rc3DComposite::from_bgra),
                );
            }
        }
    }

    composites
}

fn resolve_paint_background(
    paint: &RcPaint,
    snap: &RcFrameSnapshot,
    bounds: Bounds<Pixels>,
) -> Background {
    if let Some(grad) = &paint.gradient {
        return resolve_gradient_background(grad, paint, snap, bounds);
    }
    Background::from(resolve_paint_color(paint, snap))
}

fn resolve_gradient_background(
    grad: &RcGradient,
    paint: &RcPaint,
    snap: &RcFrameSnapshot,
    _bounds: Bounds<Pixels>,
) -> Background {
    let alpha = snap.float(paint.alpha);
    let resolve_stop_color = |idx: usize| -> Hsla {
        let word = grad.color_words.get(idx).copied().unwrap_or(0);
        let argb = if (grad.color_register & (1u32 << idx.min(15))) != 0 {
            snap.color_argb(word)
        } else {
            word as u32
        };
        argb_with_alpha(argb, alpha)
    };

    if grad.color_words.len() >= 2 && grad.kind == 0 && grad.coord_words.len() >= 4 {
        let x0 = snap.float(grad.coord_words[0]);
        let y0 = snap.float(grad.coord_words[1]);
        let x1 = snap.float(grad.coord_words[2]);
        let y1 = snap.float(grad.coord_words[3]);
        // CSS linear-gradient angle: 0 deg = bottom->top, 90 deg = left->right, 180 deg = top->bottom.
        let angle = (x1 - x0).atan2(-(y1 - y0)).to_degrees().rem_euclid(360.0);
        let c0 = resolve_stop_color(0);
        let c1 = resolve_stop_color(grad.color_words.len() - 1);
        let s0 = grad
            .stop_words
            .first()
            .map(|w| snap.float(*w))
            .unwrap_or(0.0);
        let s1 = grad
            .stop_words
            .last()
            .map(|w| snap.float(*w))
            .unwrap_or(1.0);
        linear_gradient(angle, linear_color_stop(c0, s0), linear_color_stop(c1, s1))
            .color_space(ColorSpace::Srgb)
    } else if !grad.color_words.is_empty() {
        Background::from(resolve_stop_color(0))
    } else {
        Background::from(argb_to_hsla(paint.color_argb))
    }
}

fn apply_tile_mode(t: f32, tile_mode: i32) -> f32 {
    match tile_mode {
        1 => t.rem_euclid(1.0),
        2 => {
            let m = t.rem_euclid(2.0);
            if m > 1.0 { 2.0 - m } else { m }
        }
        _ => t.clamp(0.0, 1.0),
    }
}

fn sample_gradient_srgb(stops: &[(f32, [f32; 4])], t: f32) -> [f32; 4] {
    if stops.is_empty() {
        return [0.0; 4];
    }
    if t <= stops[0].0 || stops.len() == 1 {
        return stops[0].1;
    }
    for win in stops.windows(2) {
        let (p0, c0) = win[0];
        let (p1, c1) = win[1];
        if t <= p1 {
            let span = (p1 - p0).max(1e-6);
            let u = ((t - p0) / span).clamp(0.0, 1.0);
            return [
                c0[0] + (c1[0] - c0[0]) * u,
                c0[1] + (c1[1] - c0[1]) * u,
                c0[2] + (c1[2] - c0[2]) * u,
                c0[3] + (c1[3] - c0[3]) * u,
            ];
        }
    }
    stops[stops.len() - 1].1
}

#[inline]
fn hash_f32(hasher: &mut DefaultHasher, v: f32) {
    let bits = if v == 0.0 { 0u32 } else { v.to_bits() };
    bits.hash(hasher);
}

#[allow(clippy::too_many_arguments)]
fn rasterize_gradient_quad(
    grad: &RcGradient,
    paint: &RcPaint,
    snap: &RcFrameSnapshot,
    rect: Bounds<Pixels>,
    radii: Corners<Pixels>,
    ox: f32,
    oy: f32,
    scale: f32,
    matrix: Affine2D,
    image_cache: &mut ImageCache2D,
) -> Option<(Bounds<Pixels>, Arc<RenderImage>)> {
    if grad.color_words.len() < 2 {
        return None;
    }
    let rx0 = f32::from(rect.origin.x);
    let ry0 = f32::from(rect.origin.y);
    let rw = f32::from(rect.size.width);
    let rh = f32::from(rect.size.height);
    if rw < 1.0 || rh < 1.0 || rw > 1024.0 || rh > 1024.0 {
        return None;
    }
    let px_x0 = rx0.floor();
    let px_y0 = ry0.floor();
    let px_x1 = (rx0 + rw).ceil();
    let px_y1 = (ry0 + rh).ceil();
    let w = (px_x1 - px_x0) as u32;
    let h = (px_y1 - px_y0) as u32;
    if w == 0 || h == 0 || w > 1024 || h > 1024 {
        return None;
    }

    let paint_alpha = snap.float(paint.alpha).clamp(0.0, 1.0);
    let n = grad.color_words.len();
    let mut stops: Vec<(f32, [f32; 4])> = Vec::with_capacity(n);
    for idx in 0..n {
        let word = grad.color_words[idx];
        let argb = if (grad.color_register & (1u32 << idx.min(15))) != 0 {
            snap.color_argb(word)
        } else {
            word as u32
        };
        let a = (((argb >> 24) & 0xff) as f32) * paint_alpha;
        let r = ((argb >> 16) & 0xff) as f32;
        let g = ((argb >> 8) & 0xff) as f32;
        let b = (argb & 0xff) as f32;
        let pos = if grad.stop_words.len() == n {
            snap.float(grad.stop_words[idx])
        } else if n > 1 {
            idx as f32 / (n - 1) as f32
        } else {
            0.0
        };
        stops.push((pos, [r, g, b, a]));
    }

    let half_w = rw * 0.5;
    let half_h = rh * 0.5;
    let corner_r = f32::from(radii.top_left).min(half_w).min(half_h).max(0.0);

    let (x0, y0, x1, y1) = if grad.kind == 0 && grad.coord_words.len() >= 4 {
        (
            snap.float(grad.coord_words[0]),
            snap.float(grad.coord_words[1]),
            snap.float(grad.coord_words[2]),
            snap.float(grad.coord_words[3]),
        )
    } else {
        (0.0, 0.0, 1.0, 0.0)
    };
    let (rcx, rcy, rrad) = if grad.kind == 1 && grad.coord_words.len() >= 3 {
        (
            snap.float(grad.coord_words[0]),
            snap.float(grad.coord_words[1]),
            snap.float(grad.coord_words[2]).max(1e-6),
        )
    } else {
        (0.0, 0.0, 1.0)
    };
    let (scx, scy) = if grad.kind == 2 && grad.coord_words.len() >= 2 {
        (
            snap.float(grad.coord_words[0]),
            snap.float(grad.coord_words[1]),
        )
    } else {
        (0.0, 0.0)
    };

    let mut hasher = DefaultHasher::new();
    1u8.hash(&mut hasher);
    grad.kind.hash(&mut hasher);
    grad.tile_mode.hash(&mut hasher);
    w.hash(&mut hasher);
    h.hash(&mut hasher);
    hash_f32(&mut hasher, rx0 - px_x0);
    hash_f32(&mut hasher, ry0 - px_y0);
    hash_f32(&mut hasher, rw);
    hash_f32(&mut hasher, rh);
    hash_f32(&mut hasher, corner_r);
    hash_f32(&mut hasher, px_x0 - ox);
    hash_f32(&mut hasher, px_y0 - oy);
    hash_f32(&mut hasher, scale);
    hash_f32(&mut hasher, matrix.a);
    hash_f32(&mut hasher, matrix.d);
    hash_f32(&mut hasher, matrix.tx);
    hash_f32(&mut hasher, matrix.ty);
    match grad.kind {
        0 => {
            hash_f32(&mut hasher, x0);
            hash_f32(&mut hasher, y0);
            hash_f32(&mut hasher, x1);
            hash_f32(&mut hasher, y1);
        }
        1 => {
            hash_f32(&mut hasher, rcx);
            hash_f32(&mut hasher, rcy);
            hash_f32(&mut hasher, rrad);
        }
        _ => {
            hash_f32(&mut hasher, scx);
            hash_f32(&mut hasher, scy);
        }
    }
    stops.len().hash(&mut hasher);
    for (pos, rgba) in &stops {
        hash_f32(&mut hasher, *pos);
        for &c in rgba {
            hash_f32(&mut hasher, c);
        }
    }
    let fingerprint = hasher.finish();

    let render_img = image_cache.get_or_build(fingerprint, || {
        let inv_scale = 1.0 / scale.max(1e-6);
        let inv_a = if matrix.a.abs() > 1e-6 {
            1.0 / matrix.a
        } else {
            1.0
        };
        let inv_d = if matrix.d.abs() > 1e-6 {
            1.0 / matrix.d
        } else {
            1.0
        };
        let cx_rect = rx0 + half_w;
        let cy_rect = ry0 + half_h;
        let dx_lin = x1 - x0;
        let dy_lin = y1 - y0;
        let len_sq_lin = (dx_lin * dx_lin + dy_lin * dy_lin).max(1e-6);

        let mut raw = vec![0u8; (w * h * 4) as usize];
        for py in 0..h {
            let sy = px_y0 + py as f32 + 0.5;
            let doc_y = ((sy - oy) * inv_scale - matrix.ty) * inv_d;
            for px_i in 0..w {
                let sx = px_x0 + px_i as f32 + 0.5;
                // Signed distance to rounded rectangle (0.5px AA feather).
                let qx = (sx - cx_rect).abs() - (half_w - corner_r);
                let qy = (sy - cy_rect).abs() - (half_h - corner_r);
                let sdf = qx.max(0.0).hypot(qy.max(0.0)) + qx.max(qy).min(0.0) - corner_r;
                let cov = (0.5 - sdf).clamp(0.0, 1.0);
                if cov <= 0.0 {
                    continue;
                }

                let doc_x = ((sx - ox) * inv_scale - matrix.tx) * inv_a;
                let t_raw = match grad.kind {
                    0 => ((doc_x - x0) * dx_lin + (doc_y - y0) * dy_lin) / len_sq_lin,
                    1 => (doc_x - rcx).hypot(doc_y - rcy) / rrad,
                    _ => {
                        let ang = (doc_y - scy).atan2(doc_x - scx).rem_euclid(2.0 * PI);
                        ang / (2.0 * PI)
                    }
                };
                let t = if grad.kind == 2 {
                    t_raw.clamp(0.0, 1.0)
                } else {
                    apply_tile_mode(t_raw, grad.tile_mode)
                };
                let c = sample_gradient_srgb(&stops, t);
                let off = ((py * w + px_i) * 4) as usize;
                // GPUI RenderImage expects straight BGRA.
                raw[off] = c[2].round().clamp(0.0, 255.0) as u8;
                raw[off + 1] = c[1].round().clamp(0.0, 255.0) as u8;
                raw[off + 2] = c[0].round().clamp(0.0, 255.0) as u8;
                raw[off + 3] = (c[3] * cov).round().clamp(0.0, 255.0) as u8;
            }
        }
        let img = RgbaImage::from_raw(w, h, raw)?;
        Some(Arc::new(RenderImage::new(smallvec![Frame::new(img)])))
    })?;

    let paint_bounds = Bounds {
        origin: point(px(px_x0), px(px_y0)),
        size: size(px(w as f32), px(h as f32)),
    };
    Some((paint_bounds, render_img))
}

/// Projects the clipped destination rectangle `paint_dst` back through `image_bounds` into source
/// texture coordinates, preserving uniform scale and center-crop transforms (e.g. `CROP`, `FIT`,
/// `FIXED_SCALE`) before resampling.
fn visible_source_rect(
    paint_dst: Bounds<Pixels>,
    image_bounds: Bounds<Pixels>,
    src_rect: (f32, f32, f32, f32),
    img_size: (f32, f32),
) -> (f32, f32, f32, f32) {
    let (sl, st, sr, sb) = src_rect;
    let (img_w, img_h) = img_size;
    let ib_w = f32::from(image_bounds.size.width);
    let ib_h = f32::from(image_bounds.size.height);
    if ib_w <= 1e-6 || ib_h <= 1e-6 {
        return src_rect;
    }
    let dl = f32::from(paint_dst.origin.x - image_bounds.origin.x);
    let dt = f32::from(paint_dst.origin.y - image_bounds.origin.y);
    let dr = dl + f32::from(paint_dst.size.width);
    let db = dt + f32::from(paint_dst.size.height);

    let min_x = sl.min(sr);
    let max_x = sl.max(sr);
    let min_y = st.min(sb);
    let max_y = st.max(sb);

    let vis_l = ((dl / ib_w) * img_w).clamp(min_x, max_x);
    let vis_r = ((dr / ib_w) * img_w).clamp(min_x, max_x);
    let vis_t = ((dt / ib_h) * img_h).clamp(min_y, max_y);
    let vis_b = ((db / ib_h) * img_h).clamp(min_y, max_y);
    (vis_l, vis_t, vis_r, vis_b)
}

/// Resamples an upscaled `DrawBitmapScaled` region with clamped bilinear filtering so GPUI's
/// texture-atlas transparent border never bleeds into the edges of upscaled bitmaps.
fn resample_bitmap_clamped(
    image_id: i32,
    tex: &crate::three_d::Rc3DTexture,
    src_rect: (f32, f32, f32, f32),
    dst: Bounds<Pixels>,
    image_cache: &mut ImageCache2D,
) -> Option<(Bounds<Pixels>, Arc<RenderImage>)> {
    if tex.width == 0 || tex.height == 0 || tex.pixels_argb.len() < tex.width * tex.height {
        return None;
    }
    let (sl, st, sr, sb) = src_rect;
    let sw = (sr - sl).max(1.0);
    let sh = (sb - st).max(1.0);
    let dw_f = f32::from(dst.size.width);
    let dh_f = f32::from(dst.size.height);
    if dw_f <= sw * 1.1 && dh_f <= sh * 1.1 {
        return None;
    }
    let dw = dw_f.round() as u32;
    let dh = dh_f.round() as u32;
    if dw == 0 || dh == 0 || dw > 1024 || dh > 1024 {
        return None;
    }

    let mut hasher = DefaultHasher::new();
    2u8.hash(&mut hasher);
    image_id.hash(&mut hasher);
    tex.width.hash(&mut hasher);
    tex.height.hash(&mut hasher);
    hash_f32(&mut hasher, sl);
    hash_f32(&mut hasher, st);
    hash_f32(&mut hasher, sr);
    hash_f32(&mut hasher, sb);
    dw.hash(&mut hasher);
    dh.hash(&mut hasher);
    let fingerprint = hasher.finish();

    let render_img = image_cache.get_or_build(fingerprint, || {
        let max_x = (tex.width - 1) as i32;
        let max_y = (tex.height - 1) as i32;
        let sample_px = |ix: i32, iy: i32| -> [f32; 4] {
            let x = ix.clamp(0, max_x) as usize;
            let y = iy.clamp(0, max_y) as usize;
            let argb = tex.pixels_argb[y * tex.width + x];
            [
                (argb & 0xff) as f32,         // B
                ((argb >> 8) & 0xff) as f32,  // G
                ((argb >> 16) & 0xff) as f32, // R
                ((argb >> 24) & 0xff) as f32, // A
            ]
        };
        let mut raw = vec![0u8; (dw * dh * 4) as usize];
        for py in 0..dh {
            let v = (py as f32 + 0.5) / (dh as f32);
            let sy = (st + v * sh - 0.5).clamp(st, (sb - 1.0).max(st));
            let y0 = sy.floor() as i32;
            let y1 = (y0 + 1).min((sb.ceil() as i32 - 1).max(y0));
            let fy = (sy - y0 as f32).clamp(0.0, 1.0);
            for px_i in 0..dw {
                let u = (px_i as f32 + 0.5) / (dw as f32);
                let sx = (sl + u * sw - 0.5).clamp(sl, (sr - 1.0).max(sl));
                let x0 = sx.floor() as i32;
                let x1 = (x0 + 1).min((sr.ceil() as i32 - 1).max(x0));
                let fx = (sx - x0 as f32).clamp(0.0, 1.0);
                let c00 = sample_px(x0, y0);
                let c10 = sample_px(x1, y0);
                let c01 = sample_px(x0, y1);
                let c11 = sample_px(x1, y1);
                let off = ((py * dw + px_i) * 4) as usize;
                for ch in 0..4 {
                    let top = c00[ch] + (c10[ch] - c00[ch]) * fx;
                    let bot = c01[ch] + (c11[ch] - c01[ch]) * fx;
                    let val = top + (bot - top) * fy;
                    raw[off + ch] = val.round().clamp(0.0, 255.0) as u8;
                }
            }
        }
        let img = RgbaImage::from_raw(dw, dh, raw)?;
        Some(Arc::new(RenderImage::new(smallvec![Frame::new(img)])))
    })?;

    let paint_bounds = Bounds {
        origin: point(
            px(f32::from(dst.origin.x).round()),
            px(f32::from(dst.origin.y).round()),
        ),
        size: size(px(dw as f32), px(dh as f32)),
    };
    Some((paint_bounds, render_img))
}

#[allow(clippy::too_many_arguments)]
fn emit_quad_shape(
    ops: &mut Vec<PreparedOp>,
    image_cache: &mut ImageCache2D,
    rect: Bounds<Pixels>,
    radii: Corners<Pixels>,
    paint: &RcPaint,
    snap: &RcFrameSnapshot,
    matrix: Affine2D,
    ox: f32,
    oy: f32,
    scale: f32,
) {
    let do_fill = paint.style == 0 || paint.style == 2;
    let do_stroke = paint.style == 1 || paint.style == 2;
    if do_fill {
        if let Some(grad) = &paint.gradient
            && let Some((paint_bounds, image)) = rasterize_gradient_quad(
                grad,
                paint,
                snap,
                rect,
                radii,
                ox,
                oy,
                scale,
                matrix,
                image_cache,
            )
        {
            ops.push(PreparedOp::Image {
                bounds: paint_bounds,
                image_bounds: paint_bounds,
                image,
            });
        } else {
            ops.push(PreparedOp::QuadFill {
                bounds: rect,
                bg: resolve_paint_background(paint, snap, rect),
                radii,
            });
        }
    }
    if do_stroke {
        let w = (snap.coord(paint.stroke_width) * matrix.avg_scale()).max(1.0);
        // Android/Skia Canvas strokes are centered on the shape boundary, whereas GPUI's
        // `outline()` paints an inset border. Expand bounds and non-zero corner radii by `w / 2`.
        let half = px(w * 0.5);
        let stroke_bounds = Bounds {
            origin: point(rect.origin.x - half, rect.origin.y - half),
            size: size(rect.size.width + px(w), rect.size.height + px(w)),
        };
        let expand_r = |r: Pixels| if r > px(0.0) { r + half } else { px(0.0) };
        let stroke_radii = Corners {
            top_left: expand_r(radii.top_left),
            top_right: expand_r(radii.top_right),
            bottom_right: expand_r(radii.bottom_right),
            bottom_left: expand_r(radii.bottom_left),
        };
        ops.push(PreparedOp::QuadStroke {
            bounds: stroke_bounds,
            color: resolve_paint_color(paint, snap),
            width: px(w),
            radii: stroke_radii,
        });
    }
}

fn emit_polygon(
    ops: &mut Vec<PreparedOp>,
    pts: &[Point<Pixels>],
    closed: bool,
    paint: &RcPaint,
    snap: &RcFrameSnapshot,
    matrix: Affine2D,
) {
    if pts.len() < 2 {
        return;
    }
    let do_fill = (paint.style == 0 || paint.style == 2) && closed;
    let do_stroke = paint.style == 1 || paint.style == 2 || !closed;

    if do_fill {
        let mut pb = PathBuilder::fill();
        pb.move_to(pts[0]);
        for &p in &pts[1..] {
            pb.line_to(p);
        }
        pb.close();
        if let Ok(path) = pb.build() {
            ops.push(PreparedOp::Path {
                path: Some(path),
                bg: resolve_paint_background(paint, snap, Bounds::default()),
            });
        }
    }
    if do_stroke {
        let w = (snap.coord(paint.stroke_width) * matrix.avg_scale()).max(1.0);
        let mut pb = stroke_builder(paint, w, snap);
        pb.move_to(pts[0]);
        for &p in &pts[1..] {
            pb.line_to(p);
        }
        if closed {
            pb.close();
        }
        if let Ok(path) = pb.build() {
            ops.push(PreparedOp::Path {
                path: Some(path),
                bg: Background::from(resolve_paint_color(paint, snap)),
            });
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn emit_rc_path(
    ops: &mut Vec<PreparedOp>,
    words: &[crate::wire::FloatWord],
    paint: &RcPaint,
    snap: &RcFrameSnapshot,
    matrix: Affine2D,
    ox: f32,
    oy: f32,
    scale: f32,
    bounds: Bounds<Pixels>,
) {
    let to_pt = |x: f32, y: f32| -> Point<Pixels> {
        let (tx, ty) = matrix.apply(x * scale, y * scale);
        point(px(ox + tx), px(oy + ty))
    };

    let build = |mut pb: PathBuilder| -> Option<Path> {
        let mut i = 0;
        let mut has_verb = false;
        while i < words.len() {
            let Some(verb) = words[i].reference_id() else {
                break;
            };
            i += 1;
            match verb {
                path_cmd::MOVE => {
                    if i + 2 > words.len() {
                        break;
                    }
                    let x = snap.float(words[i]);
                    let y = snap.float(words[i + 1]);
                    pb.move_to(to_pt(x, y));
                    has_verb = true;
                    i += 2;
                }
                path_cmd::LINE => {
                    if i + 4 > words.len() {
                        break;
                    }
                    // Skip 2 legacy padding words after verb.
                    let x = snap.float(words[i + 2]);
                    let y = snap.float(words[i + 3]);
                    pb.line_to(to_pt(x, y));
                    has_verb = true;
                    i += 4;
                }
                path_cmd::QUADRATIC => {
                    if i + 6 > words.len() {
                        break;
                    }
                    let cx = snap.float(words[i + 2]);
                    let cy = snap.float(words[i + 3]);
                    let x = snap.float(words[i + 4]);
                    let y = snap.float(words[i + 5]);
                    pb.curve_to(to_pt(x, y), to_pt(cx, cy));
                    has_verb = true;
                    i += 6;
                }
                path_cmd::CONIC => {
                    if i + 7 > words.len() {
                        break;
                    }
                    let cx = snap.float(words[i + 2]);
                    let cy = snap.float(words[i + 3]);
                    let x = snap.float(words[i + 4]);
                    let y = snap.float(words[i + 5]);
                    pb.curve_to(to_pt(x, y), to_pt(cx, cy));
                    has_verb = true;
                    i += 7;
                }
                path_cmd::CUBIC => {
                    if i + 8 > words.len() {
                        break;
                    }
                    let c1x = snap.float(words[i + 2]);
                    let c1y = snap.float(words[i + 3]);
                    let c2x = snap.float(words[i + 4]);
                    let c2y = snap.float(words[i + 5]);
                    let x = snap.float(words[i + 6]);
                    let y = snap.float(words[i + 7]);
                    pb.cubic_bezier_to(to_pt(x, y), to_pt(c1x, c1y), to_pt(c2x, c2y));
                    has_verb = true;
                    i += 8;
                }
                path_cmd::CLOSE => {
                    pb.close();
                    has_verb = true;
                }
                path_cmd::DONE => break,
                _ => break,
            }
        }
        if has_verb { pb.build().ok() } else { None }
    };

    let do_fill = paint.style == 0 || paint.style == 2;
    let do_stroke = paint.style == 1 || paint.style == 2;
    if do_fill && let Some(path) = build(PathBuilder::fill()) {
        ops.push(PreparedOp::Path {
            path: Some(path),
            bg: resolve_paint_background(paint, snap, bounds),
        });
    }
    if do_stroke {
        let w = (snap.coord(paint.stroke_width) * matrix.avg_scale()).max(1.0);
        if let Some(path) = build(stroke_builder(paint, w, snap)) {
            ops.push(PreparedOp::Path {
                path: Some(path),
                bg: Background::from(resolve_paint_color(paint, snap)),
            });
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn sample_ellipse_arc<F>(
    cx: f32,
    cy: f32,
    rx: f32,
    ry: f32,
    start_deg: f32,
    sweep_deg: f32,
    steps: usize,
    to_pt: F,
) -> Vec<Point<Pixels>>
where
    F: Fn(f32, f32) -> Point<Pixels>,
{
    let mut pts = Vec::with_capacity(steps + 1);
    for i in 0..=steps {
        let t = i as f32 / steps as f32;
        let deg = start_deg + sweep_deg * t;
        let rad = deg * PI / 180.0;
        let x = cx + rx * rad.cos();
        let y = cy + ry * rad.sin();
        pts.push(to_pt(x, y));
    }
    pts
}

fn sample_round_rect<F>(
    left: f32,
    top: f32,
    right: f32,
    bottom: f32,
    rx: f32,
    ry: f32,
    to_pt: F,
) -> Vec<Point<Pixels>>
where
    F: Fn(f32, f32) -> Point<Pixels>,
{
    let l = left.min(right);
    let r = left.max(right);
    let t = top.min(bottom);
    let b = top.max(bottom);
    let rx = rx.min((r - l) * 0.5).max(0.0);
    let ry = ry.min((b - t) * 0.5).max(0.0);
    if rx < 1e-3 && ry < 1e-3 {
        return vec![to_pt(l, t), to_pt(r, t), to_pt(r, b), to_pt(l, b)];
    }
    let mut pts = Vec::with_capacity(36);
    let corners = [
        (r - rx, t + ry, -90.0, 90.0),
        (r - rx, b - ry, 0.0, 90.0),
        (l + rx, b - ry, 90.0, 90.0),
        (l + rx, t + ry, 180.0, 90.0),
    ];
    for (cx, cy, start, sweep) in corners {
        pts.extend(sample_ellipse_arc(cx, cy, rx, ry, start, sweep, 8, &to_pt));
    }
    pts
}

/// The line height that paints `line` with no leading: `ShapedLine::paint` puts the baseline at
/// `origin.y + (line_height - ascent - descent) / 2 + ascent`, so only this height keeps it at
/// `origin.y + ascent`. A `1.2x` line dropped every canvas glyph by `0.1x` the font size.
fn unleaded_line_height(line: &ShapedLine) -> Pixels {
    line.ascent + line.descent
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rotated_circle_at_45_degrees_retains_full_diameter() {
        let m = Affine2D::IDENTITY.rotate_around(45.0, 50.0, 50.0);
        let pts = sample_ellipse_arc(50.0, 50.0, 20.0, 20.0, 0.0, 360.0, 48, |x, y| {
            let (tx, ty) = m.apply(x, y);
            point(px(tx), px(ty))
        });
        let min_x = pts
            .iter()
            .map(|p| f32::from(p.x))
            .fold(f32::INFINITY, f32::min);
        let max_x = pts
            .iter()
            .map(|p| f32::from(p.x))
            .fold(f32::NEG_INFINITY, f32::max);
        let min_y = pts
            .iter()
            .map(|p| f32::from(p.y))
            .fold(f32::INFINITY, f32::min);
        let max_y = pts
            .iter()
            .map(|p| f32::from(p.y))
            .fold(f32::NEG_INFINITY, f32::max);
        assert!(
            (max_x - min_x - 40.0).abs() < 0.2,
            "width={}",
            max_x - min_x
        );
        assert!(
            (max_y - min_y - 40.0).abs() < 0.2,
            "height={}",
            max_y - min_y
        );
    }

    #[test]
    fn crop_visible_source_rect_preserves_center_crop_aspect_ratio() {
        // 100x50 source drawn into a 200x200 destination with CROP (scale_type = 4):
        // uniform scale = 4x (200/50), so the 400x200 scaled image is center-cropped to the
        // middle 50x50 source region [25..75, 0..50].
        let dst = Bounds {
            origin: point(px(0.0), px(0.0)),
            size: size(px(200.0), px(200.0)),
        };
        let (paint_dst, image_bounds) = compute_scaled_image_bounds(
            dst,
            (0.0, 0.0, 100.0, 50.0),
            (100.0, 50.0),
            bitmap_scale::CROP,
            1.0,
            1.0,
        );
        let (vl, vt, vr, vb) = visible_source_rect(
            paint_dst,
            image_bounds,
            (0.0, 0.0, 100.0, 50.0),
            (100.0, 50.0),
        );
        assert!((vl - 25.0).abs() < 0.1, "vl={vl}");
        assert!((vr - 75.0).abs() < 0.1, "vr={vr}");
        assert!(vt.abs() < 0.1, "vt={vt}");
        assert!((vb - 50.0).abs() < 0.1, "vb={vb}");
    }

    #[test]
    fn image_cache_2d_reuses_matching_fingerprint_and_tracks_stale_entries() {
        let make_img = || {
            let img = RgbaImage::from_raw(2, 2, vec![255u8; 16]).unwrap();
            Some(Arc::new(RenderImage::new(smallvec![Frame::new(img)])))
        };

        // Frame 1: builds image for fingerprint 10.
        let mut build_count = 0usize;
        let mut frame1 = ImageCache2D::from_prev(HashMap::new());
        let img1 = frame1
            .get_or_build(10, || {
                build_count += 1;
                make_img()
            })
            .unwrap();
        assert_eq!(build_count, 1);

        // Same fingerprint again in frame 1 hits intra-frame cache.
        let img1_dup = frame1
            .get_or_build(10, || {
                build_count += 1;
                make_img()
            })
            .unwrap();
        assert_eq!(build_count, 1);
        assert!(Arc::ptr_eq(&img1, &img1_dup));

        // Frame 2: same fingerprint reuses previous frame's RenderImage without rebuilding.
        let mut frame2 = ImageCache2D::from_prev(frame1.next);
        let img2 = frame2
            .get_or_build(10, || {
                build_count += 1;
                make_img()
            })
            .unwrap();
        assert_eq!(build_count, 1);
        assert!(Arc::ptr_eq(&img1, &img2));
        assert!(frame2.prev.is_empty(), "reused entry should not be stale");

        // Frame 3: fingerprint changes to 20 -> builds new image and leaves 10 in `prev` to evict.
        let mut frame3 = ImageCache2D::from_prev(frame2.next);
        let img3 = frame3
            .get_or_build(20, || {
                build_count += 1;
                make_img()
            })
            .unwrap();
        assert_eq!(build_count, 2);
        assert!(!Arc::ptr_eq(&img1, &img3));
        assert!(
            frame3.prev.contains_key(&10),
            "unused entry must remain in prev for GPU eviction"
        );
    }
}
