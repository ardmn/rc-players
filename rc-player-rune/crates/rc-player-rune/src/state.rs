//! Rune-native Remote Compose document state (`RcPlayerState`), bitmap cache, and sRGB-to-linear
//! color helpers.
//!
//! All UI-agnostic runtime state ([`RcRuntimeStore`], [`RcThemeMode`], [`RcHostEvent`],
//! [`RcVisibility`], [`logical_unit_scale`], [`logical_doc_size`]) is shared with `rc-player-gpui`
//! via [`rc_player_core::state`].

use std::collections::HashMap;
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};

pub use rc_player_core::state::{
    Affine2D, RcActiveScrollDrag, RcFrameParams, RcHostActionRecord, RcHostActionValue,
    RcHostEvent, RcLaidOutComponent, RcLayoutBoundsAnim, RcLayoutTracker, RcRuntimeStore,
    RcScrollFling, RcTextRunRecord, RcThemeMode, RcVisibility, eval_layout_easing, find_named_var,
    logical_doc_size, logical_unit_scale, rgba_to_3d_texture,
};

use rc_player_core::model::{RcAction, RcBitmap, RcDocument, RcNamedVar, RcNode, RcNodeKind};
use rc_player_core::three_d::{Rc3DOrbit, Rc3DTexture};
use rc_player_core::wire::WireError;
use rune::{Color, Pixels};

/// Converts a 32-bit sRGB ARGB color (`0xAARRGGBB`) into a Rune linear-sRGB [`Color`].
pub fn argb_to_color(argb: u32) -> Color {
    let a = ((argb >> 24) & 0xff) as f32 / 255.0;
    let r = rune::color::srgb_decode(((argb >> 16) & 0xff) as f32 / 255.0);
    let g = rune::color::srgb_decode(((argb >> 8) & 0xff) as f32 / 255.0);
    let b = rune::color::srgb_decode((argb & 0xff) as f32 / 255.0);
    Color { r, g, b, a }
}

/// Converts normalized sRGB RGBA floats into a Rune linear-sRGB [`Color`].
pub fn rgba_floats_to_color(r: f32, g: f32, b: f32, a: f32) -> Color {
    Color {
        r: rune::color::srgb_decode(r.clamp(0.0, 1.0)),
        g: rune::color::srgb_decode(g.clamp(0.0, 1.0)),
        b: rune::color::srgb_decode(b.clamp(0.0, 1.0)),
        a: a.clamp(0.0, 1.0),
    }
}

/// Complete Rune application state for a Remote Compose document.
pub struct RcPlayerState {
    pub doc: Arc<RcDocument>,
    pub store: RcRuntimeStore,
    pub theme: RcThemeMode,
    pub density: f32,
    pub viewport: (f32, f32),
    pub bitmaps: HashMap<i32, Pixels>,
    pub textures_3d: HashMap<i32, Rc3DTexture>,
    pub orbit_3d: Rc3DOrbit,
    pub wireframe_3d: bool,
    pub events: Vec<RcHostEvent>,
    pub frame_count: u64,
    pub start_wall_millis: i64,
    last_anim_secs: Option<f32>,
}

impl RcPlayerState {
    pub fn new(doc: Arc<RcDocument>) -> Self {
        let now_millis = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        let (bitmaps, textures_3d) = decode_doc_bitmaps(&doc);
        let store = RcRuntimeStore::from_doc(&doc, now_millis);
        let viewport = logical_doc_size(&doc.header);
        let mut state = Self {
            doc,
            store,
            theme: RcThemeMode::Light,
            density: 1.0,
            viewport,
            bitmaps,
            textures_3d,
            orbit_3d: Rc3DOrbit::default(),
            wireframe_3d: false,
            events: Vec::new(),
            frame_count: 0,
            start_wall_millis: now_millis,
            last_anim_secs: None,
        };
        state.evaluate_frame(0.0);
        state
    }

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, WireError> {
        let doc = Arc::new(rc_player_core::decode_document(bytes)?);
        Ok(Self::new(doc))
    }

    pub fn logical_size(&self) -> (f32, f32) {
        logical_doc_size(&self.doc.header)
    }

    /// Scale factor converting wire units into Rune logical points (`1.0` for DP documents,
    /// `1.0 / density_at_generation` for pixel-space documents).
    pub fn unit_scale(&self) -> f32 {
        logical_unit_scale(&self.doc.header)
    }

    pub fn is_animated(&self) -> bool {
        self.doc.uses_moving_system_vars || self.store.has_active_animations
    }

    pub fn find_named_var(&self, name: &str) -> Option<&RcNamedVar> {
        find_named_var(&self.doc, name)
    }

    pub fn set_theme(&mut self, theme: RcThemeMode) {
        if self.theme != theme {
            self.theme = theme;
            let t = self.store.frame_anim_secs;
            self.evaluate_frame(t);
        }
    }

    pub fn toggle_theme(&mut self) {
        self.set_theme(self.theme.toggle());
    }

    pub fn set_viewport(&mut self, width: f32, height: f32, density: f32) {
        let density = if density.is_finite() && density > 0.0 {
            density
        } else {
            1.0
        };
        self.viewport = (width.max(1.0), height.max(1.0));
        self.density = density;
    }

    pub fn reset(&mut self) {
        self.store = RcRuntimeStore::from_doc(&self.doc, self.start_wall_millis);
        self.orbit_3d = Rc3DOrbit::default();
        self.events.clear();
        self.frame_count = 0;
        self.last_anim_secs = None;
        self.evaluate_frame(0.0);
    }

    pub fn set_float_override(&mut self, id: i32, value: f32) {
        self.store.overridden_floats.insert(id);
        self.store.set_float_var(id, value);
        let t = self.store.frame_anim_secs;
        self.evaluate_frame(t);
    }

    pub fn set_int_override(&mut self, id: i32, value: i32) {
        self.store.overridden_integers.insert(id);
        self.store.set_int_var(id, value);
        let t = self.store.frame_anim_secs;
        self.evaluate_frame(t);
    }

    pub fn set_text_override(&mut self, id: i32, value: impl Into<String>) {
        self.store.overridden_texts.insert(id);
        self.store.texts.insert(id, value.into());
        let t = self.store.frame_anim_secs;
        self.evaluate_frame(t);
    }

    pub fn set_color_override(&mut self, id: i32, argb: u32) {
        self.store.overridden_colors.insert(id);
        self.store.colors.insert(id, argb);
        let t = self.store.frame_anim_secs;
        self.evaluate_frame(t);
    }

    fn frame_params(
        &self,
        elapsed_secs: f32,
        delta_secs: f32,
        begin_new_frame: bool,
    ) -> RcFrameParams {
        RcFrameParams {
            viewport_width: self.viewport.0,
            viewport_height: self.viewport.1,
            host_density: self.density,
            host_font_scale: 1.0,
            anim_secs: elapsed_secs,
            delta_secs,
            wall_millis: self.start_wall_millis + (elapsed_secs as f64 * 1000.0) as i64,
            theme: self.theme,
            animations_enabled: true,
            begin_new_frame,
        }
    }

    /// Evaluates all document and node expressions for the given animation time `elapsed_secs`.
    pub fn evaluate_frame(&mut self, elapsed_secs: f32) {
        self.frame_count += 1;
        let delta_secs = match self.last_anim_secs {
            Some(prev) => (elapsed_secs - prev).max(0.0),
            None => 0.0,
        };
        self.last_anim_secs = Some(elapsed_secs);

        let params = self.frame_params(elapsed_secs, delta_secs, true);
        let doc = Arc::clone(&self.doc);
        self.store.refresh_frame(&doc, params);

        // Also evaluate node-local eval_ops recursively.
        self.eval_node_ops(&doc.root, &doc, self.theme, false);
    }

    fn eval_node_ops(
        &mut self,
        node: &RcNode,
        doc: &RcDocument,
        theme: RcThemeMode,
        contains_stack_children: bool,
    ) {
        if !theme.matches_filter(node.theme_filter) {
            return;
        }
        if let Some((uid, cond_type, left, right)) = node.conditional_guard
            && !self.store.evaluate_conditional(uid, cond_type, left, right)
        {
            return;
        }
        let mut filter = node.theme_filter;
        for op in &node.eval_ops {
            self.store
                .execute_eval_op(op, doc, theme, &mut filter, true, 0);
        }
        let is_stack = matches!(
            node.kind,
            RcNodeKind::Row { .. } | RcNodeKind::Column { .. } | RcNodeKind::Flow { .. }
        );
        for child in &node.children {
            // Match the stack's one level of structural Content. Its own operations still run.
            let is_stack_content =
                is_stack && matches!(child.kind, RcNodeKind::Content) && child.modifiers.is_empty();
            if !is_stack_content
                && (is_stack || contains_stack_children)
                && child.conditional_guard.is_some()
            {
                continue;
            }
            self.eval_node_ops(child, doc, theme, is_stack_content);
        }
    }

    /// Dispatches a slice of Remote Compose actions sequentially, refreshing derived state
    /// after each mutation so subsequent actions observe earlier writes.
    pub fn dispatch_actions(&mut self, actions: &[RcAction]) {
        if actions.is_empty() {
            return;
        }
        let doc = Arc::clone(&self.doc);
        let t = self.store.frame_anim_secs;
        let params = self.frame_params(t, 0.0, false);
        self.store.refresh_frame(&doc, params);
        for action in actions {
            let emitted = self
                .store
                .execute_actions_in_place(std::slice::from_ref(action), &doc);
            for ev in emitted {
                self.push_event(ev);
            }
            self.store.refresh_frame(&doc, params);
        }
    }

    pub fn update_scroll(&mut self, component_id: i32, offset: f32, var_id: Option<i32>) {
        self.store.scroll_offsets.insert(component_id, offset);
        if let Some(vid) = var_id {
            self.store.set_float_var(vid, offset);
            self.store.overridden_floats.insert(vid);
            let t = self.store.frame_anim_secs;
            self.evaluate_frame(t);
        }
    }

    fn push_event(&mut self, ev: RcHostEvent) {
        self.events.push(ev);
        if self.events.len() > 64 {
            let drop_n = self.events.len() - 64;
            self.events.drain(0..drop_n);
        }
    }
}

fn decode_doc_bitmaps(doc: &RcDocument) -> (HashMap<i32, Pixels>, HashMap<i32, Rc3DTexture>) {
    let mut pixels_map = HashMap::new();
    let mut textures_3d = HashMap::new();

    for (&id, bm) in &doc.bitmaps {
        if let Some((w, h, rgba)) = decode_rc_bitmap_to_rgba(bm) {
            textures_3d.insert(id, rgba_to_3d_texture(w as usize, h as usize, &rgba));
            pixels_map.insert(id, Pixels::from_rgba(w, h, rgba));
        }
    }
    (pixels_map, textures_3d)
}

fn decode_rc_bitmap_to_rgba(bm: &RcBitmap) -> Option<(u32, u32, Vec<u8>)> {
    if bm.data.is_empty() {
        return None;
    }
    if let Ok(dyn_img) = image::load_from_memory(&bm.data) {
        let rgba = dyn_img.to_rgba8();
        let (w, h) = rgba.dimensions();
        return Some((w, h, rgba.into_raw()));
    }
    let expected = (bm.width as usize).saturating_mul(bm.height as usize) * 4;
    if expected > 0 && bm.data.len() == expected {
        return Some((bm.width, bm.height, bm.data.clone()));
    }
    let expected_a8 = (bm.width as usize).saturating_mul(bm.height as usize);
    if expected_a8 > 0 && bm.data.len() == expected_a8 {
        let mut rgba = Vec::with_capacity(expected_a8 * 4);
        for &a in &bm.data {
            rgba.extend_from_slice(&[255, 255, 255, a]);
        }
        return Some((bm.width, bm.height, rgba));
    }
    None
}
