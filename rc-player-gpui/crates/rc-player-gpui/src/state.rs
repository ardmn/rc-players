//! GPUI reactive state entity (`RcDocumentState`) and per-frame evaluated snapshot.
//!
//! All UI-agnostic runtime state ([`RcRuntimeStore`], [`RcLayoutTracker`], [`RcThemeMode`],
//! [`RcHostEvent`], [`RcVisibility`]) lives in [`rc_player_core::state`] and is re-exported here
//! so GPUI and Rune players share one runtime engine.

use std::cell::RefCell;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use gpui::{Context, EventEmitter, Hsla, RenderImage, rgba};
use image::{Frame, RgbaImage};
use smallvec::smallvec;

pub use rc_player_core::state::{
    Affine2D, RcActiveScrollDrag, RcFrameParams, RcHitFrame, RcHitKind, RcHitNode,
    RcHostActionRecord, RcHostActionValue, RcHostEvent, RcLaidOutComponent, RcLayoutBoundsAnim,
    RcLayoutTracker, RcRuntimeStore, RcScrollFling, RcTextRunRecord, RcThemeMode, RcVisibility,
    dp_unit_scale, eval_layout_easing, find_named_var, hit_test_compositional, logical_doc_size,
    logical_unit_scale, rgba_to_3d_texture,
};

use crate::expr::resolve_float;
use crate::model::*;
use crate::three_d::{Rc3DOrbit, Rc3DTexture};
use crate::wire::{FloatWord, system_var};

/// Read-only evaluated values for one frame, shared with GPUI elements during render/prepaint/paint.
#[derive(Clone)]
pub struct RcFrameSnapshot {
    pub doc: Arc<RcDocument>,
    pub floats: HashMap<i32, f32>,
    pub integers: HashMap<i32, i32>,
    pub texts: HashMap<i32, String>,
    pub colors: HashMap<i32, u32>,
    pub float_arrays: HashMap<i32, Vec<f32>>,
    pub images: Arc<HashMap<i32, Arc<RenderImage>>>,
    pub textures_3d: Arc<HashMap<i32, Arc<Rc3DTexture>>>,
    pub runtime: Arc<RefCell<RcRuntimeStore>>,
    pub layout_tracker: Arc<RefCell<RcLayoutTracker>>,
    pub theme: RcThemeMode,
    /// Factor converting document wire coordinates into GPUI logical `Pixels`.
    pub unit_scale: f32,
    /// Factor converting a dp-typed field (size, padding, offset, `spacedBy`, border, clip radius,
    /// literal font size) into GPUI logical `Pixels`; see [`dp_unit_scale`].
    pub dp_scale: f32,
    /// Whether the document declares `DENSITY_BEHAVIOR_DP`.
    pub dp_behavior: bool,
    pub viewport_width: f32,
    pub viewport_height: f32,
    pub font_scale: f32,
    pub orbit_3d: Rc3DOrbit,
    pub wireframe_3d: bool,
    pub ahem_text_metrics: bool,
    pub forced_font_family: Option<String>,
    pub animations_enabled: bool,
}

impl RcFrameSnapshot {
    pub fn float(&self, word: FloatWord) -> f32 {
        let v = resolve_float(word, &self.floats);
        if v.is_finite() { v } else { 0.0 }
    }

    /// Resolves a wire coordinate/dimension into GPUI logical pixels.
    pub fn coord(&self, word: FloatWord) -> f32 {
        self.float(word) * self.unit_scale
    }

    /// Resolves a dp-typed field into GPUI logical pixels.
    pub fn dp_coord(&self, word: FloatWord) -> f32 {
        self.float(word) * self.dp_scale
    }

    /// Resolves a dp-typed field into document units (device pixels for a DP document).
    pub fn dp_doc(&self, word: FloatWord) -> f32 {
        self.float(word) * self.dp_scale / self.unit_scale.max(1e-6)
    }

    /// Scale of an `EXACT_DP` size: AndroidX multiplies it by the density whatever the document's
    /// behavior, but only a DP document's layout units are device pixels.
    pub fn exact_dp_scale(&self) -> f32 {
        if self.dp_behavior { self.dp_scale } else { 1.0 }
    }

    pub fn text(&self, id: i32) -> &str {
        self.texts.get(&id).map(String::as_str).unwrap_or("")
    }

    pub fn color_argb(&self, id: i32) -> u32 {
        self.colors.get(&id).copied().unwrap_or(0)
    }

    pub fn int_value(&self, id: i32) -> i32 {
        self.integers
            .get(&id)
            .copied()
            .or_else(|| self.floats.get(&id).map(|v| *v as i32))
            .unwrap_or(0)
    }

    pub fn theme_matches(&self, filter: i32) -> bool {
        self.theme.matches_filter(filter)
    }

    pub fn path(&self, id: i32) -> Option<RcPath> {
        self.runtime
            .borrow()
            .computed_paths
            .get(&id)
            .cloned()
            .or_else(|| self.doc.paths.get(&id).cloned())
    }
}

/// Converts an AndroidX ARGB `u32` (`0xAARRGGBB`) into a GPUI [`Hsla`] color.
pub fn argb_to_hsla(argb: u32) -> Hsla {
    let a = (argb >> 24) & 0xff;
    let r = (argb >> 16) & 0xff;
    let g = (argb >> 8) & 0xff;
    let b = argb & 0xff;
    // GPUI's `rgba` takes `0xRRGGBBAA`.
    rgba((r << 24) | (g << 16) | (b << 8) | a).into()
}

/// Converts an AndroidX ARGB `u32` with an additional opacity multiplier into a GPUI [`Hsla`].
pub fn argb_with_alpha(argb: u32, alpha: f32) -> Hsla {
    let base = argb_to_hsla(argb);
    let clamped = if alpha.is_finite() {
        alpha.clamp(0.0, 1.0)
    } else {
        1.0
    };
    base.opacity(clamped)
}

/// GPUI-managed reactive entity owning a decoded Remote Compose document's live runtime state.
pub struct RcDocumentState {
    doc: Arc<RcDocument>,
    theme: RcThemeMode,
    runtime: Arc<RefCell<RcRuntimeStore>>,
    layout_tracker: Arc<RefCell<RcLayoutTracker>>,
    images: Arc<HashMap<i32, Arc<RenderImage>>>,
    textures_3d: Arc<HashMap<i32, Arc<Rc3DTexture>>>,
    started_at: Instant,
    last_tick_at: Instant,
    override_anim_secs: Option<f32>,
    last_anim_secs: RefCell<Option<f32>>,
    override_wall_clock_millis: Option<i64>,
    viewport_width: f32,
    viewport_height: f32,
    host_density: f32,
    host_font_scale: f32,
    orbit_3d: Rc3DOrbit,
    wireframe_3d: bool,
    ahem_text_metrics: bool,
    forced_font_family: Option<String>,
    animations_enabled: bool,
    event_log: Vec<String>,
}

impl EventEmitter<RcHostEvent> for RcDocumentState {}

impl RcDocumentState {
    pub fn new(doc: Arc<RcDocument>) -> Self {
        let (images, textures_3d) = decode_document_bitmaps(&doc);
        let images = Arc::new(images);
        let textures_3d = Arc::new(textures_3d);
        let (viewport_width, viewport_height) = logical_doc_size(&doc.header, 1.0);
        let now = Instant::now();
        let wall_millis = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        #[allow(clippy::arc_with_non_send_sync)]
        let runtime = Arc::new(RefCell::new(RcRuntimeStore::from_doc(&doc, wall_millis)));
        #[allow(clippy::arc_with_non_send_sync)]
        let layout_tracker = Arc::new(RefCell::new(RcLayoutTracker::default()));
        Self {
            doc,
            theme: RcThemeMode::Light,
            runtime,
            layout_tracker,
            images,
            textures_3d,
            started_at: now,
            last_tick_at: now,
            override_anim_secs: None,
            last_anim_secs: RefCell::new(None),
            override_wall_clock_millis: None,
            viewport_width,
            viewport_height,
            host_density: 1.0,
            host_font_scale: 1.0,
            orbit_3d: Rc3DOrbit::default(),
            wireframe_3d: false,
            ahem_text_metrics: false,
            forced_font_family: None,
            animations_enabled: true,
            event_log: Vec::new(),
        }
    }

    pub fn document(&self) -> &Arc<RcDocument> {
        &self.doc
    }

    pub fn theme(&self) -> RcThemeMode {
        self.theme
    }

    pub fn runtime(&self) -> &Arc<RefCell<RcRuntimeStore>> {
        &self.runtime
    }

    pub fn layout_tracker(&self) -> &Arc<RefCell<RcLayoutTracker>> {
        &self.layout_tracker
    }

    /// Evicts every document-decoded [`RenderImage`] from `window`'s GPU sprite atlas.
    ///
    /// Headless render workers reuse one window across many documents and call this before
    /// unmounting a document so embedded bitmaps never accumulate in GPU memory.
    pub fn drop_gpu_images(&self, window: &mut gpui::Window) {
        for img in self.images.values() {
            let _ = window.drop_image(img.clone());
        }
    }

    pub fn logical_size(&self) -> (f32, f32) {
        logical_doc_size(&self.doc.header, self.host_density)
    }

    pub fn event_log(&self) -> &[String] {
        &self.event_log
    }

    pub fn set_viewport(&mut self, width: f32, height: f32) {
        if width.is_finite() && width > 0.0 {
            self.viewport_width = width;
        }
        if height.is_finite() && height > 0.0 {
            self.viewport_height = height;
        }
    }

    pub fn set_host_density(&mut self, density: f32) {
        if density.is_finite() && density > 0.0 {
            self.host_density = density;
        }
    }

    pub fn set_host_font_scale(&mut self, font_scale: f32) {
        if font_scale.is_finite() && font_scale > 0.0 {
            self.host_font_scale = font_scale;
        }
    }

    pub fn set_conformance_options(
        &mut self,
        ahem_text_metrics: bool,
        forced_font_family: Option<String>,
        animations_enabled: bool,
    ) {
        self.ahem_text_metrics = ahem_text_metrics;
        self.forced_font_family = forced_font_family;
        self.animations_enabled = animations_enabled;
    }

    pub fn set_animations_enabled(&mut self, animations_enabled: bool) {
        self.animations_enabled = animations_enabled;
    }

    pub fn set_deterministic_clock(&mut self, anim_secs: f32, wall_clock_millis: i64) {
        self.override_anim_secs = Some(anim_secs);
        self.override_wall_clock_millis = Some(wall_clock_millis);
        let mut rt = self.runtime.borrow_mut();
        rt.doc_load_millis = wall_clock_millis;
    }

    pub fn set_anim_secs(&mut self, anim_secs: f32) {
        self.override_anim_secs = Some(anim_secs);
    }

    pub fn anim_secs(&self) -> f32 {
        self.override_anim_secs
            .unwrap_or_else(|| self.started_at.elapsed().as_secs_f32())
    }

    pub fn set_wall_clock_millis(&mut self, millis: i64) {
        self.override_wall_clock_millis = Some(millis);
    }

    pub fn set_theme_direct(&mut self, theme: RcThemeMode) {
        self.theme = theme;
    }

    pub fn set_theme(&mut self, theme: RcThemeMode, cx: &mut Context<Self>) {
        if self.theme != theme {
            self.theme = theme;
            cx.notify();
        }
    }

    pub fn toggle_theme(&mut self, cx: &mut Context<Self>) {
        self.theme = self.theme.toggle();
        cx.notify();
    }

    pub fn reset(&mut self, cx: &mut Context<Self>) {
        let wall_millis = self.override_wall_clock_millis.unwrap_or_else(|| {
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_millis() as i64)
                .unwrap_or(0)
        });
        *self.runtime.borrow_mut() = RcRuntimeStore::from_doc(&self.doc, wall_millis);
        self.layout_tracker.borrow_mut().reset();
        self.started_at = Instant::now();
        self.last_tick_at = self.started_at;
        *self.last_anim_secs.borrow_mut() = None;
        self.orbit_3d = Rc3DOrbit::default();
        self.event_log.clear();
        cx.notify();
    }

    pub fn orbit_3d(&self) -> Rc3DOrbit {
        self.orbit_3d
    }

    pub fn wireframe_3d(&self) -> bool {
        self.wireframe_3d
    }

    pub fn set_wireframe_3d(&mut self, enabled: bool) {
        self.wireframe_3d = enabled;
    }

    pub fn toggle_wireframe_3d(&mut self, cx: &mut Context<Self>) {
        self.wireframe_3d = !self.wireframe_3d;
        cx.notify();
    }

    pub fn orbit_by(&mut self, dyaw: f32, dpitch: f32, cx: &mut Context<Self>) {
        self.orbit_3d.yaw_rad += dyaw;
        self.orbit_3d.pitch_rad = (self.orbit_3d.pitch_rad + dpitch).clamp(-1.45, 1.45);
        cx.notify();
    }

    pub fn zoom_by(&mut self, factor: f32, cx: &mut Context<Self>) {
        if factor.is_finite() && factor > 0.0 {
            self.orbit_3d.zoom = (self.orbit_3d.zoom * factor).clamp(0.35, 3.5);
            cx.notify();
        }
    }

    pub fn reset_camera_3d(&mut self, cx: &mut Context<Self>) {
        if !self.orbit_3d.is_identity() {
            self.orbit_3d = Rc3DOrbit::default();
            cx.notify();
        }
    }

    pub fn tick_animation(&mut self, cx: &mut Context<Self>) {
        self.last_tick_at = Instant::now();
        cx.notify();
    }

    /// Resolves a named variable matching AndroidX's `USER:` prefix fallback rule.
    pub fn find_named_var(&self, name: &str) -> Option<&RcNamedVar> {
        find_named_var(&self.doc, name)
    }

    /// Sets a document-declared named float without notifying GPUI observers.
    pub fn set_named_float_direct(&mut self, name: &str, value: f32) -> bool {
        if let Some(id) = self.find_named_var(name).map(|v| v.id) {
            let mut rt = self.runtime.borrow_mut();
            rt.floats.insert(id, value);
            rt.overridden_floats.insert(id);
            true
        } else {
            false
        }
    }

    /// Sets a document-declared named integer without notifying GPUI observers.
    pub fn set_named_int_direct(&mut self, name: &str, value: i32) -> bool {
        if let Some(id) = self.find_named_var(name).map(|v| v.id) {
            let mut rt = self.runtime.borrow_mut();
            rt.set_int_var(id, value);
            rt.overridden_integers.insert(id);
            true
        } else {
            false
        }
    }

    /// Sets a document-declared named text string without notifying GPUI observers.
    pub fn set_named_text_direct(&mut self, name: &str, value: String) -> bool {
        if let Some(id) = self.find_named_var(name).map(|v| v.id) {
            let mut rt = self.runtime.borrow_mut();
            rt.texts.insert(id, value);
            rt.overridden_texts.insert(id);
            true
        } else {
            false
        }
    }

    /// Sets a document-declared named ARGB color without notifying GPUI observers.
    pub fn set_named_color_direct(&mut self, name: &str, argb: u32) -> bool {
        if let Some(id) = self.find_named_var(name).map(|v| v.id) {
            let mut rt = self.runtime.borrow_mut();
            rt.colors.insert(id, argb);
            rt.overridden_colors.insert(id);
            true
        } else {
            false
        }
    }

    /// Sets a document-declared named variable (float, int, string, or color) from the host.
    pub fn set_named_float(&mut self, name: &str, value: f32, cx: &mut Context<Self>) {
        if self.set_named_float_direct(name, value) {
            cx.notify();
        }
    }

    pub fn set_named_int(&mut self, name: &str, value: i32, cx: &mut Context<Self>) {
        if self.set_named_int_direct(name, value) {
            cx.notify();
        }
    }

    pub fn set_named_text(&mut self, name: &str, value: String, cx: &mut Context<Self>) {
        if self.set_named_text_direct(name, value) {
            cx.notify();
        }
    }

    pub fn set_named_color(&mut self, name: &str, argb: u32, cx: &mut Context<Self>) {
        if self.set_named_color_direct(name, argb) {
            cx.notify();
        }
    }

    /// Updates a scroll container's offset and publishes it back to its bound float variable
    /// (`MODIFIER_SCROLL` position ID), triggering a GPUI redraw when changed.
    pub fn set_scroll_offset(
        &mut self,
        component_id: i32,
        position_var_id: Option<i32>,
        offset_doc_units: f32,
        cx: &mut Context<Self>,
    ) {
        let mut rt = self.runtime.borrow_mut();
        let prev = rt.scroll_offsets.get(&component_id).copied().unwrap_or(0.0);
        if (prev - offset_doc_units).abs() < 0.01 {
            return;
        }
        rt.scroll_offsets.insert(component_id, offset_doc_units);
        if let Some(var_id) = position_var_id {
            rt.floats.insert(var_id, offset_doc_units);
            rt.overridden_floats.insert(var_id);
        }
        drop(rt);
        cx.notify();
    }

    /// Direct non-context scroll offset setter (used by tests and conformance driver).
    pub fn set_scroll_offset_direct(
        &mut self,
        component_id: i32,
        position_var_id: Option<i32>,
        offset_doc_units: f32,
    ) {
        let mut rt = self.runtime.borrow_mut();
        rt.scroll_offsets.insert(component_id, offset_doc_units);
        if let Some(var_id) = position_var_id {
            rt.floats.insert(var_id, offset_doc_units);
            rt.overridden_floats.insert(var_id);
        }
    }

    /// Publishes pointer position and dispatches `TouchExpression` down.
    pub fn dispatch_touch_down(&mut self, x: f32, y: f32) -> bool {
        self.dispatch_touch_down_with_events(x, y).0
    }

    fn dispatch_touch_down_with_events(&mut self, x: f32, y: f32) -> (bool, Vec<RcHostEvent>) {
        let mut handled = false;
        let mut events = Vec::new();
        {
            let mut rt = self.runtime.borrow_mut();
            rt.touch_pos = Some((x, y));
            rt.touch_vel = (0.0, 0.0);
            rt.floats.insert(system_var::TOUCH_POS_X, x);
            rt.floats.insert(system_var::TOUCH_POS_Y, y);
            rt.floats.insert(system_var::TOUCH_VEL_X, 0.0);
            rt.floats.insert(system_var::TOUCH_VEL_Y, 0.0);
            rt.refresh_float_arrays(&self.doc);
            let arrays = rt.float_arrays.clone();
            let floats_copy = rt.floats.clone();
            for te in &self.doc.touch_expressions {
                let cur = floats_copy.get(&te.id).copied().unwrap_or(0.0);
                let mut rng = rt.rng.clone();
                if let Some(st) = rt.touch_states.get_mut(&te.id) {
                    st.on_down(te, cur, x, y, &floats_copy, &arrays, &mut rng);
                    handled = true;
                }
                rt.rng = rng;
            }
        }
        // Capture scrollable container drag if pointer lands inside one (deepest first).
        {
            let tracker = self.layout_tracker.borrow();
            let mut scroll_hits: Vec<&RcLaidOutComponent> = tracker
                .components
                .iter()
                .filter(|c| {
                    !c.visibility.is_gone() && c.scroll_axis.is_some() && c.hit_contains(x, y)
                })
                .collect();
            scroll_hits.sort_by_key(|c| std::cmp::Reverse(c.depth));
            let mut rt = self.runtime.borrow_mut();
            if let Some(sc) = scroll_hits.first() {
                rt.scroll_flings.remove(&sc.id);
                rt.active_scroll_drag = Some(RcActiveScrollDrag {
                    component_id: sc.id,
                    axis: sc.scroll_axis.unwrap_or(0),
                    last_x: x,
                    last_y: y,
                    max_scroll: sc.scroll_max,
                    var_id: sc.scroll_var_id,
                });
                handled = true;
            } else {
                rt.active_scroll_drag = None;
            }
        }
        // Hit-test component TouchDown modifiers (deepest first).
        let actions: Vec<RcAction> = {
            let tracker = self.layout_tracker.borrow();
            let mut hits: Vec<&RcLaidOutComponent> = tracker
                .components
                .iter()
                .filter(|c| {
                    !c.visibility.is_gone()
                        && !c.touch_down_actions.is_empty()
                        && c.hit_contains(x, y)
                })
                .collect();
            hits.sort_by_key(|c| std::cmp::Reverse(c.depth));
            hits.first()
                .map(|c| c.touch_down_actions.clone())
                .unwrap_or_default()
        };
        if !actions.is_empty() {
            events.extend(self.apply_actions(&actions));
            handled = true;
        }
        (handled, events)
    }

    /// Publishes pointer drag position and evaluates `TouchExpression` drag and scroll drag.
    pub fn dispatch_touch_drag(&mut self, x: f32, y: f32, vx: f32, vy: f32) -> bool {
        let mut handled = false;
        let mut rt = self.runtime.borrow_mut();
        rt.touch_pos = Some((x, y));
        rt.touch_vel = (vx, vy);
        rt.floats.insert(system_var::TOUCH_POS_X, x);
        rt.floats.insert(system_var::TOUCH_POS_Y, y);
        rt.floats.insert(system_var::TOUCH_VEL_X, vx);
        rt.floats.insert(system_var::TOUCH_VEL_Y, vy);
        if let Some(mut drag) = rt.active_scroll_drag.take() {
            let delta = if drag.axis == 0 {
                y - drag.last_y
            } else {
                x - drag.last_x
            };
            drag.last_x = x;
            drag.last_y = y;
            let cur = rt
                .scroll_offsets
                .get(&drag.component_id)
                .copied()
                .unwrap_or(0.0);
            let next = if drag.max_scroll > 0.0 {
                (cur + delta).clamp(-drag.max_scroll, 0.0)
            } else {
                (cur + delta).min(0.0)
            };
            rt.scroll_offsets.insert(drag.component_id, next);
            if let Some(vid) = drag.var_id {
                rt.floats.insert(vid, -next);
                rt.overridden_floats.insert(vid);
            }
            rt.active_scroll_drag = Some(drag);
            handled = true;
        }
        rt.refresh_float_arrays(&self.doc);
        let arrays = rt.float_arrays.clone();
        let floats_copy = rt.floats.clone();
        for te in &self.doc.touch_expressions {
            let mut rng = rt.rng.clone();
            let next = rt
                .touch_states
                .get_mut(&te.id)
                .map(|st| st.on_drag(te, x, y, vx, vy, &floats_copy, &arrays, &mut rng));
            rt.rng = rng;
            if let Some(val) = next {
                rt.floats.insert(te.id, val);
                rt.overridden_floats.insert(te.id);
                handled = true;
            }
        }
        handled
    }

    /// Publishes pointer release, resolves `TouchExpression` stop targets, starts scroll flings, and fires `TouchUp`.
    pub fn dispatch_touch_up(&mut self, x: f32, y: f32, vx: f32, vy: f32) -> bool {
        self.dispatch_touch_up_with_events(x, y, vx, vy).0
    }

    fn dispatch_touch_up_with_events(
        &mut self,
        x: f32,
        y: f32,
        vx: f32,
        vy: f32,
    ) -> (bool, Vec<RcHostEvent>) {
        let mut handled = false;
        let mut events = Vec::new();
        {
            let mut rt = self.runtime.borrow_mut();
            rt.touch_pos = Some((x, y));
            rt.touch_vel = (vx, vy);
            rt.floats.insert(system_var::TOUCH_POS_X, x);
            rt.floats.insert(system_var::TOUCH_POS_Y, y);
            rt.floats.insert(system_var::TOUCH_VEL_X, vx);
            rt.floats.insert(system_var::TOUCH_VEL_Y, vy);
            if let Some(drag) = rt.active_scroll_drag.take() {
                let vel = if drag.axis == 0 { vy } else { vx };
                if vel.abs() > 1.0 {
                    let start_pos = rt
                        .scroll_offsets
                        .get(&drag.component_id)
                        .copied()
                        .unwrap_or(0.0);
                    let start_time = self.override_anim_secs.unwrap_or(rt.frame_anim_secs);
                    rt.scroll_flings.insert(
                        drag.component_id,
                        RcScrollFling {
                            start_pos,
                            velocity: vel,
                            start_time,
                            max_scroll: drag.max_scroll,
                            var_id: drag.var_id,
                        },
                    );
                }
                handled = true;
            }
            let floats_copy = rt.floats.clone();
            for te in &self.doc.touch_expressions {
                let cur = floats_copy.get(&te.id).copied().unwrap_or(0.0);
                let target = rt
                    .touch_states
                    .get(&te.id)
                    .map(|st| st.stop_target(te, cur, &floats_copy));
                if let Some(val) = target {
                    rt.floats.insert(te.id, val);
                    rt.overridden_floats.insert(te.id);
                    handled = true;
                }
            }
        }
        let actions: Vec<RcAction> = {
            let tracker = self.layout_tracker.borrow();
            let mut hits: Vec<&RcLaidOutComponent> = tracker
                .components
                .iter()
                .filter(|c| {
                    !c.visibility.is_gone()
                        && !c.touch_up_actions.is_empty()
                        && c.hit_contains(x, y)
                })
                .collect();
            hits.sort_by_key(|c| std::cmp::Reverse(c.depth));
            hits.first()
                .map(|c| c.touch_up_actions.clone())
                .unwrap_or_default()
        };
        if !actions.is_empty() {
            events.extend(self.apply_actions(&actions));
            handled = true;
        }
        (handled, events)
    }

    /// Converts a GPUI window-space pointer position (in logical pixels) into document coordinates.
    pub fn window_point_to_doc(&self, win_x: f32, win_y: f32) -> (f32, f32) {
        let unit_scale = logical_unit_scale(&self.doc.header, self.host_density).max(1e-6);
        let (ox, oy) = self
            .layout_tracker
            .borrow()
            .root_origin
            .unwrap_or((0.0, 0.0));
        (win_x / unit_scale - ox, win_y / unit_scale - oy)
    }

    /// Native GPUI pointer-down entry point: updates `TOUCH_POS_X/Y`, drives `TouchExpression`
    /// and scroll drags, fires matching `TouchDown` modifiers, and notifies observers.
    /// Returns `true` if a touch modifier, `TouchExpression`, or scroll drag handled the press.
    pub fn handle_native_touch_down(&mut self, x: f32, y: f32, cx: &mut Context<Self>) -> bool {
        let (handled, events) = self.dispatch_touch_down_with_events(x, y);
        for ev in events {
            cx.emit(ev);
        }
        if handled || !self.doc.touch_expressions.is_empty() {
            cx.notify();
        }
        handled
    }

    /// Native GPUI pointer-move entry point while pressed: updates `TOUCH_POS_X/Y`, velocity,
    /// `TouchExpression` drag state, and active scroll drags, notifying observers.
    pub fn handle_native_touch_drag(
        &mut self,
        x: f32,
        y: f32,
        vx: f32,
        vy: f32,
        cx: &mut Context<Self>,
    ) {
        let handled = self.dispatch_touch_drag(x, y, vx, vy);
        if handled || !self.doc.touch_expressions.is_empty() {
            cx.notify();
        }
    }

    /// Native GPUI pointer-up entry point: releases active `TouchExpression` / scroll drags,
    /// fires matching `TouchUp` modifiers, and notifies observers.
    pub fn handle_native_touch_up(
        &mut self,
        x: f32,
        y: f32,
        vx: f32,
        vy: f32,
        cx: &mut Context<Self>,
    ) {
        let (handled, events) = self.dispatch_touch_up_with_events(x, y, vx, vy);
        for ev in events {
            cx.emit(ev);
        }
        if handled || !self.doc.touch_expressions.is_empty() {
            cx.notify();
        }
    }

    /// Dispatches a click, long-press, or double-click at document coordinates `(x, y)`.
    /// Returns whether any component modifier or legacy `ClickArea` handled the gesture.
    pub fn dispatch_click_at(&mut self, x: f32, y: f32, click_kind: i32) -> bool {
        let mut handled = false;
        let actions: Vec<RcAction> = {
            let tracker = self.layout_tracker.borrow();
            if !tracker.hit_nodes.is_empty() {
                let kind = match click_kind {
                    1 => RcHitKind::LongPress,
                    2 => RcHitKind::DoubleClick,
                    _ => RcHitKind::Click,
                };
                hit_test_compositional(&tracker.hit_nodes, x, y, kind)
            } else {
                let mut hits: Vec<&RcLaidOutComponent> = tracker
                    .components
                    .iter()
                    .filter(|c| {
                        if c.visibility.is_gone() {
                            return false;
                        }
                        let has = match click_kind {
                            1 => !c.long_click_actions.is_empty(),
                            2 => !c.double_click_actions.is_empty(),
                            _ => !c.click_actions.is_empty(),
                        };
                        has && c.hit_contains(x, y)
                    })
                    .collect();
                hits.sort_by_key(|c| std::cmp::Reverse(c.depth));
                hits.first()
                    .map(|c| match click_kind {
                        1 => c.long_click_actions.clone(),
                        2 => c.double_click_actions.clone(),
                        _ => c.click_actions.clone(),
                    })
                    .unwrap_or_default()
            }
        };
        if !actions.is_empty() {
            self.apply_actions(&actions);
            handled = true;
        }
        // Legacy ClickArea hit-test (for normal clicks).
        if click_kind == 0 {
            let area_events: Vec<RcHostEvent> = {
                let mut rt = self.runtime.borrow_mut();
                let mut evs = Vec::new();
                for area in &self.doc.click_areas {
                    let l = rt.resolve_word_finite(area.left);
                    let t = rt.resolve_word_finite(area.top);
                    let r = rt.resolve_word_finite(area.right);
                    let b = rt.resolve_word_finite(area.bottom);
                    if x >= l && x < r && y >= t && y < b {
                        let metadata = rt.texts.get(&area.metadata_id).cloned().unwrap_or_default();
                        rt.host_actions.push(RcHostActionRecord {
                            name: area.id.to_string(),
                            value: RcHostActionValue::Text(metadata.clone()),
                        });
                        evs.push(RcHostEvent::HostMetadataAction {
                            action_id: area.id,
                            metadata,
                        });
                        handled = true;
                    }
                }
                evs
            };
            for ev in area_events {
                self.record_event(&ev);
            }
        }
        handled
    }

    /// Executes a list of Remote Compose actions sequentially against live state, refreshing the
    /// evaluated runtime state after each mutation so subsequent actions observe earlier writes.
    pub fn apply_actions(&mut self, actions: &[RcAction]) -> Vec<RcHostEvent> {
        let mut emitted = Vec::new();
        if actions.is_empty() {
            return emitted;
        }
        // Ensure derived values are up to date before actions read them without cloning a snapshot.
        self.refresh_runtime_state(false);
        for action in actions {
            let evs = self
                .runtime
                .borrow_mut()
                .execute_actions_in_place(std::slice::from_ref(action), &self.doc);
            for ev in evs {
                self.record_event(&ev);
                emitted.push(ev);
            }
            self.refresh_runtime_state(false);
        }
        emitted
    }

    /// Executes a list of Remote Compose actions triggered by a GPUI click/touch listener.
    pub fn dispatch_actions(&mut self, actions: &[RcAction], cx: &mut Context<Self>) {
        if actions.is_empty() {
            return;
        }
        for event in self.apply_actions(actions) {
            cx.emit(event);
        }
        cx.notify();
    }

    /// Evaluates one full frame (advancing stateful ops & clearing per-frame tracking) and returns
    /// an [`RcFrameSnapshot`] for GPUI `render` / `prepaint` / `paint`.
    pub fn evaluate_snapshot(&self) -> RcFrameSnapshot {
        self.refresh_runtime_state(true);
        self.read_current_snapshot()
    }

    /// Builds a snapshot reflecting the current live runtime values without advancing stateful ops.
    pub fn read_current_snapshot(&self) -> RcFrameSnapshot {
        let unit_scale = logical_unit_scale(&self.doc.header, self.host_density);
        let dp_scale = dp_unit_scale(&self.doc.header, self.host_density);
        let rt = self.runtime.borrow();
        RcFrameSnapshot {
            doc: self.doc.clone(),
            floats: rt.floats.clone(),
            integers: rt.integers.clone(),
            texts: rt.texts.clone(),
            colors: rt.colors.clone(),
            float_arrays: rt.float_arrays.clone(),
            images: self.images.clone(),
            textures_3d: self.textures_3d.clone(),
            runtime: self.runtime.clone(),
            layout_tracker: self.layout_tracker.clone(),
            theme: self.theme,
            unit_scale,
            dp_scale,
            dp_behavior: self.doc.header.density_behavior
                == rc_player_core::wire::density_behavior::DP,
            viewport_width: self.viewport_width,
            viewport_height: self.viewport_height,
            font_scale: self.host_font_scale,
            orbit_3d: self.orbit_3d,
            wireframe_3d: self.wireframe_3d,
            ahem_text_metrics: self.ahem_text_metrics,
            forced_font_family: self.forced_font_family.clone(),
            animations_enabled: self.animations_enabled,
        }
    }

    fn refresh_runtime_state(&self, begin_new_frame: bool) {
        let anim_secs = self
            .override_anim_secs
            .unwrap_or_else(|| self.started_at.elapsed().as_secs_f32());
        let delta_secs = {
            let mut last = self.last_anim_secs.borrow_mut();
            let dt = match *last {
                Some(prev) => (anim_secs - prev).max(0.0),
                None => 0.0,
            };
            if begin_new_frame {
                *last = Some(anim_secs);
            }
            dt
        };
        let wall_millis = self.override_wall_clock_millis.unwrap_or_else(|| {
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_millis() as i64)
                .unwrap_or(0)
        });
        let mut rt = self.runtime.borrow_mut();
        if rt.freeze_simulation {
            return;
        }
        if begin_new_frame {
            self.layout_tracker.borrow_mut().reset();
        }
        rt.refresh_frame(
            &self.doc,
            RcFrameParams {
                viewport_width: self.viewport_width,
                viewport_height: self.viewport_height,
                host_density: self.host_density,
                host_font_scale: self.host_font_scale,
                anim_secs,
                delta_secs,
                wall_millis,
                theme: self.theme,
                animations_enabled: self.animations_enabled,
                begin_new_frame,
            },
        );
    }

    fn record_event(&mut self, event: &RcHostEvent) {
        self.event_log.push(event.describe());
        if self.event_log.len() > 64 {
            self.event_log.remove(0);
        }
    }
}

/// Decodes embedded `.rc` bitmaps once into both GPUI's BGRA [`RenderImage`] format and
/// unpremultiplied ARGB [`Rc3DTexture`] buffers for `SET_TEXTURE_3D`.
fn decode_document_bitmaps(
    doc: &RcDocument,
) -> (
    HashMap<i32, Arc<RenderImage>>,
    HashMap<i32, Arc<Rc3DTexture>>,
) {
    let mut images = HashMap::new();
    let mut textures_3d = HashMap::new();
    for (&id, bm) in &doc.bitmaps {
        if bm.encoding != 0 || bm.data.is_empty() {
            continue;
        }
        let rgba_img: Option<RgbaImage> = match bm.pixel_type {
            // PNG / encoded image bytes
            0 | 1 | 4 => image::load_from_memory(&bm.data).ok().map(|i| i.to_rgba8()),
            // Raw RGBA8888
            3 => RgbaImage::from_raw(bm.width, bm.height, bm.data.clone()),
            // Raw alpha8
            2 => {
                let mut rgba = Vec::with_capacity(bm.data.len() * 4);
                for &a in &bm.data {
                    rgba.extend_from_slice(&[255, 255, 255, a]);
                }
                RgbaImage::from_raw(bm.width, bm.height, rgba)
            }
            _ => None,
        };
        if let Some(mut img) = rgba_img {
            let (w, h) = (img.width() as usize, img.height() as usize);
            if w > 0 && h > 0 && (doc.has_3d || (w <= 512 && h <= 512)) {
                textures_3d.insert(id, Arc::new(rgba_to_3d_texture(w, h, img.as_raw())));
            }
            // GPUI's `RenderImage` expects BGRA channel order.
            for pixel in img.as_chunks_mut::<4>().0 {
                pixel.swap(0, 2);
            }
            let frame = Frame::new(img);
            images.insert(id, Arc::new(RenderImage::new(smallvec![frame])));
        }
    }
    (images, textures_3d)
}
