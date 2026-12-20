//! UI-framework-agnostic Remote Compose runtime state (`RcRuntimeStore`), theme/visibility/event
//! types, layout tracker, 2D affine matrix, and per-frame evaluation shared by all Rust players
//! (GPUI, Rune, etc.).

use std::collections::{HashMap, HashSet};

use crate::expr::{
    JavaRandom, apply_text_subtext, apply_text_transform, eval_color_attr, eval_color_expr,
    eval_float_expr_with_resolver, eval_int_expr, format_text_from_float, resolve_float,
};
use crate::model::*;
use crate::runtime::{
    CalendarSnapshot, FloatAnimEngine, ImpulsePhase, ImpulseTimeline, Mesh2DGeometry,
    ParticleRuntime, TouchExprState, bitmap_text_measure_value, combine_paths,
    eval_matrix_vector_math, eval_text_attribute, eval_text_measure, eval_time_attribute,
    evaluate_matrix_expr, expand_mesh2d, generate_path_expr, matrix_constant_to_4x4,
    measure_bitmap_text, tween_paths,
};
use crate::three_d::Rc3DTexture;
use crate::wire::{FloatWord, conditional, density_behavior, id_map_type, system_var};

/// Light / Dark theme selection for `ColorTheme` and `Theme` sections.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum RcThemeMode {
    #[default]
    Light,
    Dark,
}

impl RcThemeMode {
    pub fn toggle(self) -> Self {
        match self {
            Self::Light => Self::Dark,
            Self::Dark => Self::Light,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Light => "Light",
            Self::Dark => "Dark",
        }
    }

    pub fn matches_filter(self, filter: i32) -> bool {
        match filter {
            -1 => true,
            -2 => self == Self::Dark,
            -3 => self == Self::Light,
            _ => true,
        }
    }
}

/// Typed value carried by a host action for conformance `trace:host_actions`.
#[derive(Debug, Clone)]
pub enum RcHostActionValue {
    None,
    Float(f32),
    Int(i32),
    Text(String),
    FloatList(Vec<f32>),
}

/// Structured host action record captured in invocation order.
#[derive(Debug, Clone)]
pub struct RcHostActionRecord {
    pub name: String,
    pub value: RcHostActionValue,
}

/// Host-visible events emitted by a Remote Compose document.
#[derive(Debug, Clone)]
pub enum RcHostEvent {
    HostAction { action_id: i32 },
    HostNamedAction { name: String, value: Option<String> },
    HostMetadataAction { action_id: i32, metadata: String },
    StateMutated { summary: String },
}

impl RcHostEvent {
    pub fn describe(&self) -> String {
        match self {
            Self::HostAction { action_id } => format!("HostAction(#{action_id})"),
            Self::HostNamedAction { name, value } => match value {
                Some(v) => format!("HostNamedAction({name} = {v})"),
                None => format!("HostNamedAction({name})"),
            },
            Self::HostMetadataAction {
                action_id,
                metadata,
            } => format!("HostMetadataAction(#{action_id}, {metadata:?})"),
            Self::StateMutated { summary } => summary.clone(),
        }
    }
}

/// Visibility state reported in layout tracking and conformance `tree` probes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum RcVisibility {
    Gone,
    #[default]
    Visible,
    Invisible,
}

impl RcVisibility {
    pub fn from_int(v: i32) -> Self {
        match v {
            0 => Self::Gone,
            2 => Self::Invisible,
            _ => Self::Visible,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Gone => "GONE",
            Self::Visible => "VISIBLE",
            Self::Invisible => "INVISIBLE",
        }
    }

    pub fn is_gone(self) -> bool {
        self == Self::Gone
    }
}

/// One laid-out component recorded during layout/prepaint.
#[derive(Debug, Clone)]
pub struct RcLaidOutComponent {
    pub id: i32,
    pub kind: &'static str,
    pub depth: usize,
    /// Parent-relative coordinates (excluding parent padding & scroll translation).
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
    /// Root-relative coordinates in document units (for hit-testing & `ComponentValue` ROOT_X/Y).
    pub root_x: f32,
    pub root_y: f32,
    /// The box as painted, root-relative, for pointer hit-testing. Under measure version 5 the
    /// view paints the layout box while `root_x/root_y`, `width/height` follow the animation.
    pub hit_box: [f32; 4],
    pub visibility: RcVisibility,
    pub scroll_x: f32,
    pub scroll_y: f32,
    pub scroll_axis: Option<i32>,
    pub scroll_max: f32,
    pub scroll_var_id: Option<i32>,
    pub click_actions: Vec<RcAction>,
    pub long_click_actions: Vec<RcAction>,
    pub double_click_actions: Vec<RcAction>,
    pub touch_down_actions: Vec<RcAction>,
    pub touch_up_actions: Vec<RcAction>,
    pub touch_cancel_actions: Vec<RcAction>,
}

impl RcLaidOutComponent {
    /// Whether the root-relative point falls inside the painted box.
    pub fn hit_contains(&self, x: f32, y: f32) -> bool {
        let [bx, by, bw, bh] = self.hit_box;
        x >= bx && x < bx + bw && y >= by && y < by + bh
    }
}

/// One text draw record captured during canvas prepaint for conformance `records:*_runs` probes.
#[derive(Debug, Clone)]
pub struct RcTextRunRecord {
    pub kind: &'static str, // "text", "anchored", "path", "circle", "bitmap"
    pub text: String,
    pub glyph_count: usize,
    pub anchor_x: f32,
    pub anchor_y: f32,
    pub draw_x: f32,
    pub draw_y: f32,
    pub width: f32,
    pub height: f32,
    pub ascent: f32,
    pub descent: f32,
    pub font_size: f32,
    pub pan_x: f32,
    pub pan_y: f32,
    /// Per-glyph `(device_x, device_y, rotation_degrees)` for path/circle glyph runs.
    pub glyphs: Vec<(f32, f32, f32)>,
}

/// Per-component animated layout bounds transition (`AnimationSpec`).
#[derive(Debug, Clone)]
pub struct RcLayoutBoundsAnim {
    pub start: [f32; 4],
    pub target: [f32; 4],
    pub current: [f32; 4],
    pub start_time: f32,
    pub duration_secs: f32,
    pub easing_type: i32,
}

/// `AnimationSpec.SEQUENCE`: when a visibility change plays relative to the layout change.
pub mod anim_sequence {
    pub const CONCURRENT: i32 = 0;
    /// The visibility animation plays first, holding the old layout until it completes.
    pub const BEFORE: i32 = 1;
    /// The visibility animation waits for the motion to complete.
    pub const AFTER: i32 = 2;
}

/// `AnimationSpec.ANIMATION.CUSTOM`: a `FloatFunctionDefine` paints the transition.
pub const ANIMATION_CUSTOM: i32 = 8;

/// The `AnimationSpec` a component animates with, resolved for one frame.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RcAnimParams {
    /// `context.isAnimationEnabled() && spec.isAnimationEnabled()`.
    pub enabled: bool,
    pub motion_ms: f32,
    pub motion_easing: i32,
    pub visibility_ms: f32,
    pub visibility_easing: i32,
    pub enter_preset: i32,
    pub exit_preset: i32,
    pub enter_sequence: i32,
    pub exit_sequence: i32,
    pub enter_fn: i32,
    pub exit_fn: i32,
    /// Whether visibility changes run the presence track. `false` for `StateLayout` panes, whose
    /// visibility `StateLayout` sets directly (`setCurrentVisibility`) rather than through a
    /// layout pass.
    pub presence: bool,
}

impl RcAnimParams {
    /// `AnimationSpec.DEFAULT`: what a component without an `AnimationSpec` animates with.
    pub const DEFAULT: Self = Self {
        enabled: true,
        motion_ms: 300.0,
        motion_easing: 1,
        visibility_ms: 300.0,
        visibility_easing: 1,
        enter_preset: 0,
        exit_preset: 1,
        enter_sequence: anim_sequence::CONCURRENT,
        exit_sequence: anim_sequence::CONCURRENT,
        enter_fn: -1,
        exit_fn: -1,
        presence: true,
    };

    /// Resolves `spec` (or [`Self::DEFAULT`]) with `resolve` for its duration words.
    pub fn from_spec(
        spec: Option<&RcAnimationSpec>,
        animations_enabled: bool,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> Self {
        let mut p = match spec {
            None => Self::DEFAULT,
            Some(s) => Self {
                enabled: s.is_enabled(),
                motion_ms: resolve(s.motion_duration),
                motion_easing: s.motion_easing_type,
                visibility_ms: resolve(s.visibility_duration),
                visibility_easing: s.visibility_easing_type,
                enter_preset: s.enter_animation & 0xff,
                exit_preset: s.exit_animation & 0xff,
                enter_sequence: sequence_from_int(s.enter_animation >> 8),
                exit_sequence: sequence_from_int(s.exit_animation >> 8),
                enter_fn: s.enter_function_id,
                exit_fn: s.exit_function_id,
                presence: true,
            },
        };
        p.enabled &= animations_enabled;
        p
    }
}

/// `AnimationSpec.intToSequence`.
fn sequence_from_int(v: i32) -> i32 {
    match v & 0xff {
        1 => anim_sequence::BEFORE,
        2 => anim_sequence::AFTER,
        _ => anim_sequence::CONCURRENT,
    }
}

fn vis_is_gone(v: i32) -> bool {
    crate::layout::vis::is_gone(v)
}

fn vis_is_visible(v: i32) -> bool {
    !crate::layout::vis::is_gone(v) && !crate::layout::vis::is_invisible(v)
}

/// `ComponentAnimation.visTargetAlpha`.
fn vis_target_alpha(v: i32) -> f32 {
    if vis_is_visible(v) { 1.0 } else { 0.0 }
}

/// `ComponentAnimation.hasAnimatableChange`.
fn has_animatable_change(old: [f32; 4], old_vis: i32, new: [f32; 4], new_vis: i32) -> bool {
    if vis_target_alpha(old_vis) != vis_target_alpha(new_vis) {
        return true;
    }
    !vis_is_gone(old_vis) && !vis_is_gone(new_vis) && old != new
}

fn sanitize_duration(v: f32) -> f64 {
    if v > 0.0 && v.is_finite() {
        v as f64
    } else {
        0.0
    }
}

/// What a component shows this frame: its presented box, its own visibility (`mVisibility`,
/// which stays visible while an exit plays) and opacity.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RcPresentation {
    pub bounds: [f32; 4],
    pub visibility: i32,
    pub alpha: f32,
    /// A `CUSTOM` visibility animation's `(function id, progress)` to run this frame.
    pub custom: Option<(i32, f32)>,
}

/// A measure version 5 `StateLayout`'s pane bookkeeping.
#[derive(Debug, Clone, Copy, Default)]
pub struct RcStateLayoutState {
    /// `measuredLayoutIndex`.
    pub measured: usize,
    /// `previousLayoutIndex` while `inTransition`.
    pub transition_from: Option<usize>,
    /// Whether the state has switched at least once, so its shared elements take their
    /// visibility from the `StateLayout` (`refreshSharedVisibility`).
    pub switched: bool,
}

/// A component's dual-box layout state (`Component.mLayout*` / `mVisibility`) and its
/// `ComponentAnimation`, which is only present while a track runs.
#[derive(Debug, Clone)]
pub struct RcComponentAnim {
    /// The authoritative layout box (`mLayoutX/Y/Width/Height`).
    layout: [f32; 4],
    /// `mLayoutVisibility`.
    layout_vis: i32,
    /// `mVisibility`: the visibility the component currently shows.
    current_vis: i32,
    track: Option<RcAnimTracks>,
    /// `mX/Y/Width/Height`.
    presented: [f32; 4],
    /// Root position the component was last reported at.
    pub last_root: (f32, f32),
}

/// `ComponentAnimation`: an independent geometry track and an orthogonal presence (opacity) track.
#[derive(Debug, Clone)]
struct RcAnimTracks {
    geom: Option<RcGeomTrack>,
    exit_box: Option<[f32; 4]>,
    presented: [f32; 4],
    presence: Option<RcPresenceTrack>,
    start_alpha: f32,
    target_alpha: f32,
    presented_alpha: f32,
    presence_progress: f32,
    in_frozen_delay: bool,
    holding_layout: bool,
    enter_preset: i32,
    exit_preset: i32,
    enter_fn: i32,
    exit_fn: i32,
}

#[derive(Debug, Clone)]
struct RcGeomTrack {
    start: [f32; 4],
    target: [f32; 4],
    start_ms: f64,
    duration_ms: f64,
    easing: Option<i32>,
}

#[derive(Debug, Clone)]
struct RcPresenceTrack {
    start_ms: f64,
    frozen_delay_ms: f64,
    duration_ms: f64,
    easing: Option<i32>,
}

impl RcAnimTracks {
    /// `ComponentAnimation.resetFromComponent`, against the component's current layout.
    fn reset(layout: [f32; 4], layout_vis: i32) -> Self {
        let alpha = vis_target_alpha(layout_vis);
        Self {
            geom: None,
            exit_box: None,
            presented: layout,
            presence: None,
            start_alpha: alpha,
            target_alpha: alpha,
            presented_alpha: alpha,
            presence_progress: 0.0,
            in_frozen_delay: false,
            holding_layout: false,
            enter_preset: 0,
            exit_preset: 1,
            enter_fn: -1,
            exit_fn: -1,
        }
    }

    /// `ComponentAnimation.evaluate`.
    fn evaluate(&mut self, now: f64, layout: [f32; 4]) {
        self.presented = if let Some(g) = &self.geom {
            let p = track_progress(g.easing, g.duration_ms, now - g.start_ms);
            std::array::from_fn(|i| g.start[i] + (g.target[i] - g.start[i]) * p)
        } else if let Some(b) = self.exit_box {
            b
        } else {
            layout
        };
        if let Some(t) = &self.presence {
            let el = now - t.start_ms;
            if t.frozen_delay_ms > 0.0 && el < t.frozen_delay_ms {
                self.in_frozen_delay = true;
                self.presence_progress = 0.0;
                self.presented_alpha = self.start_alpha.clamp(0.0, 1.0);
            } else {
                self.in_frozen_delay = false;
                // AndroidX truncates the fade's elapsed time to whole milliseconds.
                let fade_elapsed = (el - t.frozen_delay_ms).max(0.0).trunc();
                let vp = track_progress(t.easing, t.duration_ms, fade_elapsed);
                self.presence_progress = vp;
                self.presented_alpha = (self.start_alpha
                    + (self.target_alpha - self.start_alpha) * vp)
                    .clamp(0.0, 1.0);
            }
        } else {
            self.in_frozen_delay = false;
            self.presence_progress = 1.0;
            self.presented_alpha = self.target_alpha.clamp(0.0, 1.0);
        }
    }

    fn geom_done(&self, now: f64) -> bool {
        self.geom
            .as_ref()
            .is_none_or(|g| now - g.start_ms >= g.duration_ms)
    }

    fn presence_done(&self, now: f64) -> bool {
        self.presence
            .as_ref()
            .is_none_or(|t| now - t.start_ms >= t.frozen_delay_ms + t.duration_ms)
    }

    fn is_done(&self, now: f64) -> bool {
        self.geom_done(now) && self.presence_done(now)
    }

    /// `ComponentAnimation.isExiting`.
    fn is_exiting(&self) -> bool {
        self.presence.is_some() && self.target_alpha == 0.0
    }

    /// `ComponentAnimation.onLayoutChanged`; returns whether a track is active.
    #[allow(clippy::too_many_arguments)]
    fn on_layout_changed(
        &mut self,
        old: [f32; 4],
        old_vis: i32,
        new: [f32; 4],
        new_vis: i32,
        params: &RcAnimParams,
        holding_layout: bool,
        now: f64,
    ) -> bool {
        self.evaluate(now, new);
        self.enter_preset = params.enter_preset;
        self.exit_preset = params.exit_preset;
        self.enter_fn = params.enter_fn;
        self.exit_fn = params.exit_fn;

        let old_gone = vis_is_gone(old_vis);
        let new_gone = vis_is_gone(new_vis);
        let geom_changed = !old_gone && !new_gone && old != new;
        let vis_changed = vis_target_alpha(old_vis) != vis_target_alpha(new_vis);

        if new_gone {
            // Keep the live presented box (or the prior layout box when idle) for the exit fade.
            if self.presence.is_some() || vis_changed {
                self.exit_box = Some(if self.geom.is_some() {
                    self.presented
                } else {
                    self.exit_box.unwrap_or(old)
                });
            }
            self.geom = None;
        } else {
            self.exit_box = None;
            if old_gone {
                // Entering from GONE snaps to the new box (no fly-in from 0).
                self.geom = None;
                self.presented = new;
            } else if geom_changed {
                let dur = sanitize_duration(params.motion_ms);
                self.geom = Some(RcGeomTrack {
                    start: if self.geom.is_some() {
                        self.presented
                    } else {
                        old
                    },
                    target: new,
                    start_ms: now,
                    duration_ms: dur,
                    easing: (dur > 0.0).then_some(params.motion_easing),
                });
            }
        }

        // The presence track only changes when the target opacity does, so unrelated relayouts
        // keep in-flight exits and frozen `AFTER` delays.
        if vis_changed {
            let cur = if self.presence.is_some() {
                self.presented_alpha
            } else {
                vis_target_alpha(old_vis)
            };
            let tgt = vis_target_alpha(new_vis);
            if cur == tgt {
                // GONE <-> INVISIBLE: silent.
                self.presence = None;
                self.start_alpha = tgt;
                self.target_alpha = tgt;
                self.presented_alpha = tgt;
                self.holding_layout = false;
            } else {
                let entering = tgt > cur;
                let seq = if entering {
                    params.enter_sequence
                } else {
                    params.exit_sequence
                };
                let frozen_delay = if seq == anim_sequence::AFTER {
                    match &self.geom {
                        Some(g) if !self.geom_done(now) => {
                            let elapsed = (now - g.start_ms).max(0.0);
                            sanitize_duration((g.duration_ms - elapsed) as f32)
                        }
                        _ => sanitize_duration(params.motion_ms),
                    }
                } else {
                    0.0
                };
                let dur = sanitize_duration(params.visibility_ms);
                self.start_alpha = cur;
                self.target_alpha = tgt;
                self.presence = Some(RcPresenceTrack {
                    start_ms: now,
                    frozen_delay_ms: frozen_delay,
                    duration_ms: dur,
                    easing: (dur > 0.0).then_some(params.visibility_easing),
                });
                self.holding_layout = holding_layout;
            }
        } else if self.presence.is_none() {
            let tgt = vis_target_alpha(new_vis);
            self.start_alpha = tgt;
            self.target_alpha = tgt;
            self.presented_alpha = tgt;
            self.holding_layout = false;
        }

        self.evaluate(now, new);
        !self.is_done(now)
    }

    /// The `CUSTOM` function `paintPresented` runs this frame, if any.
    fn custom(&self) -> Option<(i32, f32)> {
        if self.presence.is_none() || self.in_frozen_delay {
            return None;
        }
        let entering = self.target_alpha > self.start_alpha;
        let (preset, f) = if entering {
            (self.enter_preset, self.enter_fn)
        } else {
            (self.exit_preset, self.exit_fn)
        };
        (preset == ANIMATION_CUSTOM && f != -1).then_some((f, self.presence_progress))
    }
}

impl RcComponentAnim {
    fn new(layout: [f32; 4], layout_vis: i32) -> Self {
        Self {
            layout,
            layout_vis,
            current_vis: layout_vis,
            track: None,
            presented: layout,
            last_root: (0.0, 0.0),
        }
    }

    /// `Component.snapToAuthoritativeLayout`.
    fn snap(&mut self) {
        self.track = None;
        self.presented = self.layout;
        self.current_vis = self.layout_vis;
    }

    /// `Component.isHoldingLayoutForBeforeAnimation`: the visibility the component is measured
    /// with while a `BEFORE` animation holds its pre-change layout, if one does.
    ///
    /// A track that finishes at `now` has already released its hold: AndroidX ticks it after the
    /// frame's layout, snaps, and lays out again in the same frame (`CoreDocument.paint`).
    fn holding_visibility(&self, scheduled: i32, params: &RcAnimParams, now: f64) -> Option<i32> {
        let cur = match &self.track {
            Some(t) if t.is_done(now) => self.layout_vis,
            _ => self.current_vis,
        };
        if !params.enabled || !params.presence || cur == scheduled {
            return None;
        }
        let holds = if vis_is_visible(cur) && !vis_is_visible(scheduled) {
            params.exit_sequence == anim_sequence::BEFORE
        } else if crate::layout::vis::is_invisible(cur) && vis_is_visible(scheduled) {
            params.enter_sequence == anim_sequence::BEFORE
        } else {
            false
        };
        holds.then_some(cur)
    }

    fn presentation(&self) -> RcPresentation {
        RcPresentation {
            bounds: self.presented,
            visibility: self.current_vis,
            alpha: self
                .track
                .as_ref()
                .map_or(vis_target_alpha(self.current_vis), |t| t.presented_alpha),
            custom: self.track.as_ref().and_then(RcAnimTracks::custom),
        }
    }
}

/// `Component.tickAnimationsCompositional` for one component: evaluates its track and snaps to
/// the layout once every track is done. Returns whether a track is still running.
fn tick(st: &mut RcComponentAnim, now: f64) -> bool {
    let Some(track) = &mut st.track else {
        return false;
    };
    track.evaluate(now, st.layout);
    st.presented = track.presented;
    if track.is_done(now) {
        st.snap();
        false
    } else {
        true
    }
}

/// `ComponentAnimation.evalTrackProgress`.
fn track_progress(easing: Option<i32>, duration_ms: f64, elapsed_ms: f64) -> f32 {
    if duration_ms <= 0.0 {
        return if elapsed_ms < 0.0 { 0.0 } else { 1.0 };
    }
    if elapsed_ms <= 0.0 {
        return 0.0;
    }
    if elapsed_ms >= duration_ms {
        return 1.0;
    }
    let t = (elapsed_ms / duration_ms) as f32;
    match easing {
        Some(e) => {
            let v = eval_layout_easing(e, t);
            if v.is_nan() { t } else { v }
        }
        None => t,
    }
}

/// Active inertial fling decay on a scrollable container.
#[derive(Debug, Clone)]
pub struct RcScrollFling {
    pub start_pos: f32,
    pub velocity: f32,
    pub start_time: f32,
    pub max_scroll: f32,
    pub var_id: Option<i32>,
}

/// Active pointer drag session on a scrollable container.
#[derive(Debug, Clone)]
pub struct RcActiveScrollDrag {
    pub component_id: i32,
    pub axis: i32, // 0 = vertical, 1 = horizontal
    pub last_x: f32,
    pub last_y: f32,
    pub max_scroll: f32,
    pub var_id: Option<i32>,
}

/// Which pointer gesture an interactive modifier answers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RcHitKind {
    Click,
    LongPress,
    DoubleClick,
    /// Touch handlers: they widen the component's hit area but never consume a click.
    Touch,
}

/// One interactive modifier's live frame, in root document units.
#[derive(Debug, Clone)]
pub struct RcHitFrame {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    pub kind: RcHitKind,
    pub actions: Vec<RcAction>,
}

impl RcHitFrame {
    fn contains(&self, x: f32, y: f32) -> bool {
        x >= self.x && x < self.x + self.w && y >= self.y && y < self.y + self.h
    }
}

/// A component in the compositional (measure version 5) hit-test tree.
#[derive(Debug, Clone)]
pub struct RcHitNode {
    pub parent: Option<usize>,
    /// Box in root document units; the component's own `offset` does not move it.
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    /// `Component.isVisible()`: invisible components are hit but do not run their clicks.
    pub visible: bool,
    /// The `zIndex` modifier value, if the component has one.
    pub z_index: Option<f32>,
    /// Interactive modifiers in declaration order.
    pub frames: Vec<RcHitFrame>,
}

/// Compositional click dispatch (`Component.onClick` with `FIX_TOUCH_EVENT`): a component
/// that contains the point offers it to its children topmost-first (reverse z-index order when
/// any sibling has a `zIndex`, else reverse declaration order), then runs every one of its own
/// handlers of `kind` whose frame contains the point, last modifier first. The first component
/// that handles the click stops the walk. Returns the actions to run, in firing order.
pub fn hit_test_compositional(
    nodes: &[RcHitNode],
    x: f32,
    y: f32,
    kind: RcHitKind,
) -> Vec<RcAction> {
    let mut children: Vec<Vec<usize>> = vec![Vec::new(); nodes.len()];
    let mut roots = Vec::new();
    for (i, n) in nodes.iter().enumerate() {
        match n.parent {
            Some(p) if p < nodes.len() => children[p].push(i),
            _ => roots.push(i),
        }
    }
    let mut out = Vec::new();
    for &r in roots.iter().rev() {
        if hit_node(nodes, &children, r, x, y, kind, &mut out) {
            break;
        }
    }
    out
}

fn hit_node(
    nodes: &[RcHitNode],
    children: &[Vec<usize>],
    i: usize,
    x: f32,
    y: f32,
    kind: RcHitKind,
    out: &mut Vec<RcAction>,
) -> bool {
    let n = &nodes[i];
    // `LayoutComponent.contains`: the box, or any interactive modifier's live frame.
    let inside_box = x >= n.x && x < n.x + n.w && y >= n.y && y < n.y + n.h;
    if !inside_box && !n.frames.iter().any(|f| f.contains(x, y)) {
        return false;
    }
    let mut order = children[i].clone();
    if order.iter().any(|&c| nodes[c].z_index.is_some()) {
        // `LayoutComponent.stableSortByZIndex`: ascending paint order, ties keep declaration.
        order.sort_by(|&a, &b| {
            let za = nodes[a].z_index.unwrap_or(0.0);
            let zb = nodes[b].z_index.unwrap_or(0.0);
            za.partial_cmp(&zb).unwrap_or(std::cmp::Ordering::Equal)
        });
    }
    for &c in order.iter().rev() {
        if hit_node(nodes, children, c, x, y, kind, out) {
            return true;
        }
    }
    let mut handled = false;
    if n.visible {
        for f in n.frames.iter().rev() {
            if f.kind == kind && f.contains(x, y) {
                out.extend(f.actions.iter().cloned());
                handled = true;
            }
        }
    }
    handled
}

/// Per-frame layout tree tracker populated top-down during layout/prepaint.
#[derive(Debug, Default)]
pub struct RcLayoutTracker {
    pub root_origin: Option<(f32, f32)>,
    pub components: Vec<RcLaidOutComponent>,
    parent_stack: Vec<(f32, f32, usize)>,
    /// Compositional hit-test tree; empty unless the document lays out with measure version 5.
    pub hit_nodes: Vec<RcHitNode>,
    hit_stack: Vec<usize>,
    /// Unsnapped root-relative content origins of the open measure version 5 components: the
    /// presented (animated) chain `ComponentValue`s report, and the layout chain painted and
    /// hit-tested.
    exact_stack: Vec<[f32; 4]>,
    /// Whether each open component presents as invisible, itself or through an ancestor
    /// (`computeEffectiveVisibility` over presented visibilities: an exiting ancestor still
    /// counts as visible).
    invisible_stack: Vec<bool>,
}

impl RcLayoutTracker {
    pub fn reset(&mut self) {
        self.root_origin = None;
        self.components.clear();
        self.parent_stack.clear();
        self.hit_nodes.clear();
        self.hit_stack.clear();
        self.exact_stack.clear();
        self.invisible_stack.clear();
    }

    /// Whether an open ancestor presents as invisible.
    pub fn ancestor_invisible(&self) -> bool {
        self.invisible_stack.last().copied().unwrap_or(false)
    }

    /// The unsnapped root-relative content origin children of the innermost open measure
    /// version 5 component are placed against (`getLocationInWindow`, without pixel snapping),
    /// through the presented (animated) boxes.
    pub fn exact_origin(&self) -> (f32, f32) {
        self.exact_stack
            .last()
            .map(|o| (o[0], o[1]))
            .unwrap_or((0.0, 0.0))
    }

    /// As [`Self::exact_origin`], through the layout boxes the view paints.
    pub fn layout_origin(&self) -> (f32, f32) {
        self.exact_stack
            .last()
            .map(|o| (o[2], o[3]))
            .unwrap_or((0.0, 0.0))
    }

    /// Opens a component's content origin: `presented` for `ComponentValue`s, `layout` for
    /// painting and hit-testing.
    pub fn push_exact(&mut self, presented: (f32, f32), layout: (f32, f32)) {
        self.exact_stack
            .push([presented.0, presented.1, layout.0, layout.1]);
    }

    pub fn pop_exact(&mut self) {
        self.exact_stack.pop();
    }

    /// Records a compositional hit node under the innermost open one and opens it.
    /// A node opened with nothing else open is the root and starts a fresh tree, so repeated
    /// prepaints of one frame do not accumulate.
    pub fn push_hit(&mut self, mut node: RcHitNode) {
        if self.hit_stack.is_empty() {
            self.hit_nodes.clear();
        }
        node.parent = self.hit_stack.last().copied();
        self.hit_stack.push(self.hit_nodes.len());
        self.hit_nodes.push(node);
    }

    pub fn pop_hit(&mut self) {
        self.hit_stack.pop();
    }

    pub fn current_parent(&self) -> ((f32, f32), usize) {
        self.parent_stack
            .last()
            .map(|&(px, py, d)| ((px, py), d))
            .unwrap_or_else(|| (self.root_origin.unwrap_or((0.0, 0.0)), 0))
    }

    pub fn push_parent(&mut self, content_origin: (f32, f32), child_depth: usize) {
        self.push_parent_presenting(content_origin, child_depth, self.ancestor_invisible());
    }

    /// Opens a component whose children inherit `invisible` as their presented ancestor
    /// visibility.
    pub fn push_parent_presenting(
        &mut self,
        content_origin: (f32, f32),
        child_depth: usize,
        invisible: bool,
    ) {
        self.parent_stack
            .push((content_origin.0, content_origin.1, child_depth));
        self.invisible_stack.push(invisible);
    }

    pub fn pop_parent(&mut self) {
        self.parent_stack.pop();
        self.invisible_stack.pop();
    }

    pub fn record(&mut self, comp: RcLaidOutComponent) {
        if let Some(existing) = self.components.iter_mut().find(|c| c.id == comp.id) {
            // Keep placed/visible component over an unplaced duplicate.
            if existing.visibility.is_gone() && !comp.visibility.is_gone() {
                *existing = comp;
            }
        } else {
            self.components.push(comp);
        }
    }

    pub fn set_visibility(&mut self, id: i32, vis: RcVisibility) {
        if let Some(existing) = self.components.iter_mut().find(|c| c.id == id) {
            existing.visibility = vis;
        }
    }
}

/// 2D affine transform matrix `[a, b, c, d, tx, ty]`:
/// `x' = a*x + c*y + tx`, `y' = b*x + d*y + ty`.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Affine2D(pub [f32; 6]);

impl Affine2D {
    pub const IDENTITY: Self = Self([1.0, 0.0, 0.0, 1.0, 0.0, 0.0]);

    pub fn multiply(self, rhs: Self) -> Self {
        let [a1, b1, c1, d1, tx1, ty1] = self.0;
        let [a2, b2, c2, d2, tx2, ty2] = rhs.0;
        Self([
            a1 * a2 + c1 * b2,
            b1 * a2 + d1 * b2,
            a1 * c2 + c1 * d2,
            b1 * c2 + d1 * d2,
            a1 * tx2 + c1 * ty2 + tx1,
            b1 * tx2 + d1 * ty2 + ty1,
        ])
    }

    pub fn translate(self, dx: f32, dy: f32) -> Self {
        self.multiply(Self([1.0, 0.0, 0.0, 1.0, dx, dy]))
    }

    pub fn scale(self, sx: f32, sy: f32, px: f32, py: f32) -> Self {
        self.translate(px, py)
            .multiply(Self([sx, 0.0, 0.0, sy, 0.0, 0.0]))
            .translate(-px, -py)
    }

    pub fn rotate_deg(self, deg: f32, px: f32, py: f32) -> Self {
        let rad = deg.to_radians();
        let (s, c) = rad.sin_cos();
        self.translate(px, py)
            .multiply(Self([c, s, -s, c, 0.0, 0.0]))
            .translate(-px, -py)
    }

    pub fn skew(self, kx: f32, ky: f32) -> Self {
        self.multiply(Self([1.0, ky, kx, 1.0, 0.0, 0.0]))
    }

    pub fn map_point(self, x: f32, y: f32) -> [f32; 2] {
        let [a, b, c, d, tx, ty] = self.0;
        [a * x + c * y + tx, b * x + d * y + ty]
    }

    pub fn approx_scale(self) -> f32 {
        let [a, b, c, d, _, _] = self.0;
        let sx = (a * a + b * b).sqrt();
        let sy = (c * c + d * d).sqrt();
        ((sx + sy) * 0.5).max(1e-3)
    }
}

/// Host-supplied parameters for evaluating one Remote Compose frame in [`RcRuntimeStore::refresh_frame`].
#[derive(Debug, Clone, Copy)]
pub struct RcFrameParams {
    pub viewport_width: f32,
    pub viewport_height: f32,
    pub host_density: f32,
    pub host_font_scale: f32,
    pub anim_secs: f32,
    pub delta_secs: f32,
    pub wall_millis: i64,
    pub theme: RcThemeMode,
    pub animations_enabled: bool,
    pub begin_new_frame: bool,
}

/// Mutable runtime values shared between frame evaluation and host UI rendering.
#[derive(Debug, Clone)]
pub struct RcRuntimeStore {
    pub floats: HashMap<i32, f32>,
    pub integers: HashMap<i32, i32>,
    pub property_bundles: HashMap<i32, HashMap<i32, i32>>,
    pub booleans: HashMap<i32, bool>,
    pub longs: HashMap<i32, i64>,
    pub texts: HashMap<i32, String>,
    pub colors: HashMap<i32, u32>,
    pub float_arrays: HashMap<i32, Vec<f32>>,
    pub dynamic_float_lists: HashMap<i32, Vec<f32>>,
    pub computed_matrices: HashMap<i32, [f32; 16]>,
    pub computed_paths: HashMap<i32, RcPath>,
    pub computed_meshes_2d: HashMap<i32, Mesh2DGeometry>,
    pub overridden_floats: HashSet<i32>,
    pub overridden_integers: HashSet<i32>,
    pub overridden_texts: HashSet<i32>,
    pub overridden_colors: HashSet<i32>,
    pub scroll_offsets: HashMap<i32, f32>,
    pub scroll_flings: HashMap<i32, RcScrollFling>,
    pub active_scroll_drag: Option<RcActiveScrollDrag>,
    pub layout_anims: HashMap<i32, RcLayoutBoundsAnim>,
    /// Measure version 5 geometry tracks (`ComponentAnimation`), by component id.
    pub component_anims: HashMap<i32, RcComponentAnim>,
    /// Measure version 5 `StateLayout`s by component id: the pane index last measured
    /// (`measuredLayoutIndex`) and the previous one while a transition runs.
    pub state_layouts: HashMap<i32, RcStateLayoutState>,
    pub particle_runtime: ParticleRuntime,
    pub float_anims: HashMap<i32, FloatAnimEngine>,
    pub impulse_timelines: HashMap<usize, ImpulseTimeline>,
    pub conditional_prev: HashMap<usize, (f32, f32)>,
    pub branch_evaluations: HashMap<usize, bool>,
    pub touch_states: HashMap<i32, TouchExprState>,
    pub touch_pos: Option<(f32, f32)>,
    pub touch_vel: (f32, f32),
    pub rng: JavaRandom,
    pub host_actions: Vec<RcHostActionRecord>,
    pub text_runs: Vec<RcTextRunRecord>,
    pub draw_commands_log: Vec<String>,
    pub has_active_animations: bool,
    pub frame_anim_secs: f32,
    pub frame_wall_millis: i64,
    pub doc_load_millis: i64,
    pub freeze_simulation: bool,
}

impl RcRuntimeStore {
    pub fn from_doc(doc: &RcDocument, load_millis: i64) -> Self {
        let mut floats = doc.floats.clone();
        for te in &doc.touch_expressions {
            let def = resolve_float(te.default_value, &floats);
            floats
                .entry(te.id)
                .or_insert(if def.is_finite() { def } else { 0.0 });
        }
        let mut float_anims = HashMap::new();
        for fe in &doc.float_expressions {
            if let Some(words) = &fe.animation_words
                && let Some(engine) = FloatAnimEngine::from_words(words)
            {
                float_anims.insert(fe.id, engine);
            }
        }
        let mut touch_states = HashMap::new();
        for te in &doc.touch_expressions {
            touch_states.insert(te.id, TouchExprState::default());
        }
        Self {
            floats,
            integers: doc.integers.clone(),
            booleans: doc.booleans.clone(),
            longs: doc.longs.clone(),
            texts: doc.texts.clone(),
            colors: doc.colors.clone(),
            float_arrays: HashMap::new(),
            dynamic_float_lists: HashMap::new(),
            computed_matrices: HashMap::new(),
            computed_paths: doc.paths.clone(),
            computed_meshes_2d: HashMap::new(),
            overridden_floats: HashSet::new(),
            overridden_integers: HashSet::new(),
            overridden_texts: HashSet::new(),
            overridden_colors: HashSet::new(),
            scroll_offsets: HashMap::new(),
            scroll_flings: HashMap::new(),
            active_scroll_drag: None,
            layout_anims: HashMap::new(),
            component_anims: HashMap::new(),
            state_layouts: HashMap::new(),
            particle_runtime: ParticleRuntime::default(),
            float_anims,
            impulse_timelines: HashMap::new(),
            conditional_prev: HashMap::new(),
            branch_evaluations: HashMap::new(),
            touch_states,
            touch_pos: None,
            touch_vel: (0.0, 0.0),
            rng: JavaRandom::default(),
            host_actions: Vec::new(),
            text_runs: Vec::new(),
            draw_commands_log: Vec::new(),
            has_active_animations: false,
            frame_anim_secs: 0.0,
            frame_wall_millis: load_millis,
            doc_load_millis: load_millis,
            freeze_simulation: false,
            property_bundles: doc.property_bundles.clone(),
        }
    }

    /// Reads an integer property from `component_id`'s property bundle, returning `default_value`
    /// when the component has no bundle or does not define `property_id`.
    pub fn component_property(
        &self,
        doc: &RcDocument,
        component_id: i32,
        property_id: i32,
        default_value: i32,
    ) -> i32 {
        let resolved_id = doc
            .content_parent_ids
            .get(&component_id)
            .copied()
            .unwrap_or(component_id);
        self.property_bundles
            .get(&resolved_id)
            .and_then(|b| b.get(&property_id).copied())
            .unwrap_or(default_value)
    }

    /// Sets `property_id` to `value` in `component_id`'s property bundle, creating a bundle if
    /// absent. Returns `false` without mutating when the bundle already holds
    /// `MAX_PROPERTY_BUNDLE_ENTRIES` (256) distinct keys and `property_id` is not present.
    pub fn set_component_property(
        &mut self,
        doc: &RcDocument,
        component_id: i32,
        property_id: i32,
        value: i32,
    ) -> bool {
        let resolved_id = doc
            .content_parent_ids
            .get(&component_id)
            .copied()
            .unwrap_or(component_id);
        let bundle = self.property_bundles.entry(resolved_id).or_default();
        if !bundle.contains_key(&property_id)
            && bundle.len() >= crate::wire::property_key::MAX_ENTRIES
        {
            return false;
        }
        bundle.insert(property_id, value);
        true
    }

    /// Evaluates one frame: applies Light/Dark `ColorTheme` fallbacks, seeds system variables,
    /// advances active inertial scroll flings, initializes particles, and executes `doc.eval_ops`.
    pub fn refresh_frame(&mut self, doc: &RcDocument, params: RcFrameParams) {
        if self.freeze_simulation {
            return;
        }
        let unit_scale = logical_unit_scale(&doc.header, params.host_density);
        let cal = CalendarSnapshot::from_epoch_millis_utc(params.wall_millis);
        let doc_w = params.viewport_width / unit_scale;
        let doc_h = params.viewport_height / unit_scale;

        self.frame_anim_secs = params.anim_secs;
        self.frame_wall_millis = params.wall_millis;
        if params.begin_new_frame {
            self.text_runs.clear();
            self.draw_commands_log.clear();
            self.has_active_animations = false;
        }

        // Apply Dark/Light theme fallbacks from `ColorTheme`.
        for (&id, &light_argb) in &doc.colors {
            if !self.overridden_colors.contains(&id) {
                self.colors.entry(id).or_insert(light_argb);
            }
        }
        if params.theme == RcThemeMode::Dark {
            for (&id, &dark_argb) in &doc.dark_colors {
                if !self.overridden_colors.contains(&id) {
                    self.colors.insert(id, dark_argb);
                }
            }
        } else {
            for (&id, &light_argb) in &doc.colors {
                if !self.overridden_colors.contains(&id) {
                    self.colors.insert(id, light_argb);
                }
            }
        }

        // Seed system variables (as floats only, matching AndroidX so low IDs don't shadow
        // integer constants like Visibility.VISIBLE = 1).
        let sec_f = cal.second as f32 + cal.subsec_millis as f32 * 0.001;
        let cont_sec = cal.minute as f32 * 60.0 + sec_f;
        let time_in_sec = (cal.minute * 60 + cal.second) as f32;
        let time_in_min = (cal.hour * 60 + cal.minute) as f32;
        let time_in_hr = cal.hour as f32;

        let mut load_sys = |id: i32, val: f32| {
            if !self.overridden_floats.contains(&id) {
                self.floats.insert(id, val);
            }
        };
        load_sys(system_var::CONTINUOUS_SEC, cont_sec);
        load_sys(system_var::TIME_IN_SEC, time_in_sec);
        load_sys(system_var::TIME_IN_MIN, time_in_min);
        load_sys(system_var::TIME_IN_HR, time_in_hr);
        load_sys(
            system_var::CALENDAR_MONTH,
            (cal.month.saturating_sub(1)) as f32,
        );
        load_sys(system_var::DAY_OF_MONTH, cal.day_of_month as f32);
        load_sys(system_var::WEEK_DAY, cal.iso_day_of_week as f32);
        load_sys(system_var::DAY_OF_YEAR, cal.day_of_year as f32);
        load_sys(system_var::YEAR, cal.year as f32);
        load_sys(system_var::WINDOW_WIDTH, doc_w);
        load_sys(system_var::WINDOW_HEIGHT, doc_h);
        load_sys(system_var::DENSITY, params.host_density);
        load_sys(system_var::ANIMATION_TIME, params.anim_secs);
        load_sys(system_var::ANIMATION_DELTA_TIME, params.delta_secs);
        load_sys(
            system_var::FONT_SIZE,
            14.0 * params.host_density * params.host_font_scale,
        );
        let epoch_sec = params.wall_millis.div_euclid(1000);
        load_sys(system_var::EPOCH_SECOND, epoch_sec as f32);
        if !self.overridden_integers.contains(&system_var::EPOCH_SECOND) {
            self.integers
                .insert(system_var::EPOCH_SECOND, epoch_sec as i32);
        }

        self.refresh_float_arrays(doc);

        // Advance active inertial scroll flings (constant deceleration matching AndroidX ScrollModifier).
        if !self.scroll_flings.is_empty() {
            let mut finished = Vec::new();
            let mut updates = Vec::new();
            let mut any_active = false;
            for (&cid, fling) in &self.scroll_flings {
                let dt = (params.anim_secs - fling.start_time).max(0.0);
                let decel = 1200.0f32;
                let t_stop = fling.velocity.abs() / decel;
                let t = dt.min(t_stop);
                let sign = fling.velocity.signum();
                let pos = fling.start_pos + fling.velocity * t - sign * 0.5 * decel * t * t;
                let clamped = if fling.max_scroll > 0.0 {
                    pos.clamp(-fling.max_scroll, 0.0)
                } else {
                    pos.min(0.0)
                };
                updates.push((cid, clamped, fling.var_id));
                if dt >= t_stop
                    || (fling.max_scroll > 0.0 && clamped <= -fling.max_scroll)
                    || clamped >= 0.0
                {
                    finished.push(cid);
                } else {
                    any_active = true;
                }
            }
            if any_active {
                self.has_active_animations = true;
            }
            for (cid, clamped, var_id) in updates {
                self.scroll_offsets.insert(cid, clamped);
                if let Some(vid) = var_id {
                    self.floats.insert(vid, -clamped);
                    self.overridden_floats.insert(vid);
                }
            }
            for cid in finished {
                self.scroll_flings.remove(&cid);
            }
        }

        // Initialize particle systems once on first frame.
        if params.begin_new_frame && !doc.particle_defines.is_empty() {
            let mut pr = std::mem::take(&mut self.particle_runtime);
            pr.begin_frame(&doc.particle_defines, &self.floats, &self.float_arrays);
            self.particle_runtime = pr;
        }

        // Execute top-level and content-scope eval_ops in wire order.
        let mut theme_filter = -1;
        for op in &doc.eval_ops {
            if !params.begin_new_frame
                && matches!(
                    op,
                    RcEvalOp::ParticleLoop { .. }
                        | RcEvalOp::ParticleCompare { .. }
                        | RcEvalOp::ParticleReseed { .. }
                        | RcEvalOp::Impulse { .. }
                )
            {
                continue;
            }
            self.execute_eval_op(
                op,
                doc,
                params.theme,
                &mut theme_filter,
                params.animations_enabled,
                0,
            );
        }
        self.refresh_float_arrays(doc);
    }

    /// Evaluates or starts a per-component layout bounds transition (`AnimationSpec`).
    pub fn step_layout_anim(
        &mut self,
        comp_id: i32,
        target: [f32; 4],
        enabled: bool,
        duration_ms: f32,
        easing_type: i32,
    ) -> [f32; 4] {
        if !enabled || duration_ms <= 0.0 {
            self.layout_anims.insert(
                comp_id,
                RcLayoutBoundsAnim {
                    start: target,
                    target,
                    current: target,
                    start_time: self.frame_anim_secs,
                    duration_secs: 0.0,
                    easing_type,
                },
            );
            return target;
        }
        let now = self.frame_anim_secs;
        let entry = self
            .layout_anims
            .entry(comp_id)
            .or_insert(RcLayoutBoundsAnim {
                start: target,
                target,
                current: target,
                start_time: now,
                duration_secs: 0.0,
                easing_type,
            });
        let changed = (0..4).any(|i| (entry.target[i] - target[i]).abs() > 0.01);
        if changed {
            entry.start = entry.current;
            entry.target = target;
            entry.start_time = now;
            entry.duration_secs = (duration_ms / 1000.0).max(1e-4);
            entry.easing_type = easing_type;
        }
        if entry.duration_secs <= 0.0 {
            entry.current = target;
            return target;
        }
        let raw_t = ((now - entry.start_time) / entry.duration_secs).clamp(0.0, 1.0);
        if raw_t >= 1.0 {
            entry.current = entry.target;
            entry.start = entry.target;
            entry.duration_secs = 0.0;
            return entry.current;
        }
        self.has_active_animations = true;
        let p = eval_layout_easing(entry.easing_type, raw_t);
        for i in 0..4 {
            entry.current[i] = entry.start[i] + (entry.target[i] - entry.start[i]) * p;
        }
        entry.current
    }

    /// The visibility a measure version 5 component is measured with: its current visibility while
    /// a `BEFORE` animation holds the old layout (`Component.getMeasureVisibility`), else
    /// `scheduled`.
    pub fn measure_visibility(&self, comp_id: i32, scheduled: i32, params: &RcAnimParams) -> i32 {
        let now = (self.frame_anim_secs as f64 * 1000.0).round();
        self.component_anims
            .get(&comp_id)
            .and_then(|a| a.holding_visibility(scheduled, params, now))
            .unwrap_or(scheduled)
    }

    /// Whether the component's last applied layout was GONE.
    pub fn layout_was_gone(&self, comp_id: i32) -> bool {
        self.component_anims
            .get(&comp_id)
            .is_some_and(|a| vis_is_gone(a.layout_vis))
    }

    /// Forgets the layout state of components so their next layout is a first layout
    /// (`Component.prepareSubtreeForAncestorEnterFromGone`).
    pub fn reset_component_layouts(&mut self, ids: &[i32]) {
        for id in ids {
            self.component_anims.remove(id);
        }
    }

    /// Applies a measure version 5 layout to a component and advances its `ComponentAnimation`
    /// to the current frame (`Component.applyCompositionalLayout` followed by
    /// `tickAnimationsCompositional`).
    ///
    /// `layout` is the engine's box (ignored while GONE), `measured` the visibility the engine laid
    /// the component out with and `scheduled` its own scheduled visibility.
    pub fn apply_component_layout(
        &mut self,
        comp_id: i32,
        layout: Option<[f32; 4]>,
        measured: i32,
        scheduled: i32,
        params: &RcAnimParams,
    ) -> RcPresentation {
        let now = (self.frame_anim_secs as f64 * 1000.0).round();
        let st = match self.component_anims.entry(comp_id) {
            std::collections::hash_map::Entry::Vacant(v) => {
                // First layout: nothing to animate from.
                let vis = if layout.is_some() { measured } else { 0 };
                return v
                    .insert(RcComponentAnim::new(layout.unwrap_or_default(), vis))
                    .presentation();
            }
            std::collections::hash_map::Entry::Occupied(o) => o.into_mut(),
        };
        let holding = st.holding_visibility(scheduled, params, now).is_some();
        let target_vis = if holding {
            scheduled
        } else if layout.is_some() {
            measured
        } else {
            0
        };
        let new_box = layout.unwrap_or(st.layout);
        if !params.enabled {
            // `applyCompositionalLayout` without `canAnimate` snaps on every layout, so disabling
            // animations ends a track already in flight.
            st.layout = new_box;
            st.layout_vis = target_vis;
            st.snap();
        } else if new_box != st.layout || target_vis != st.layout_vis {
            let (old, old_vis) = (st.layout, st.layout_vis);
            st.layout = new_box;
            st.layout_vis = target_vis;
            if (!params.presence && target_vis != old_vis)
                || (st.track.is_none() && !has_animatable_change(old, old_vis, new_box, target_vis))
            {
                st.snap();
            } else {
                let track = st
                    .track
                    .get_or_insert_with(|| RcAnimTracks::reset(new_box, target_vis));
                let active = track
                    .on_layout_changed(old, old_vis, new_box, target_vis, params, holding, now);
                if active {
                    st.presented = track.presented;
                    if !track.is_exiting() {
                        st.current_vis = target_vis;
                    }
                } else {
                    st.snap();
                }
            }
        }
        // `tickAnimationsCompositional`.
        let active = tick(st, now);
        let shown = st.presentation();
        self.has_active_animations |= active;
        shown
    }

    /// Advances the `ComponentAnimation` of a component its parent did not lay out (inside a GONE
    /// container) without applying a layout.
    pub fn tick_component_animation(&mut self, comp_id: i32) -> Option<RcPresentation> {
        let now = (self.frame_anim_secs as f64 * 1000.0).round();
        let st = self.component_anims.get_mut(&comp_id)?;
        let active = tick(st, now);
        let shown = st.presentation();
        self.has_active_animations |= active;
        Some(shown)
    }

    /// `Component.seedCompositionalTransitionOrigin`: the shared element `comp_id` of a newly
    /// selected `StateLayout` pane starts from what `source` (the same element in the previous
    /// pane) presents now, so its next layout animates from there.
    pub fn seed_component_transition(&mut self, comp_id: i32, source: i32) {
        let now = (self.frame_anim_secs as f64 * 1000.0).round();
        let Some(src) = self.component_anims.get_mut(&source) else {
            return;
        };
        let bounds = match &mut src.track {
            Some(t) => {
                t.evaluate(now, src.layout);
                t.presented
            }
            None => src.layout,
        };
        let vis = src.layout_vis;
        // `mVisibility` follows the seeded layout: AndroidX snaps to it on the next layout even
        // when the box does not change.
        let mut seeded = RcComponentAnim::new(bounds, vis);
        if let Some(old) = self.component_anims.get(&comp_id) {
            seeded.last_root = old.last_root;
        }
        self.component_anims.insert(comp_id, seeded);
    }

    /// Whether the component's `ComponentAnimation` still runs this frame once laid out at
    /// `layout` (`None`: not laid out): a track that has not finished, or a new box that will
    /// start one.
    ///
    /// `exiting`: the component is about to be laid out GONE, which starts an exit unless it
    /// already left.
    pub fn component_animating(
        &self,
        comp_id: i32,
        layout: Option<[f32; 4]>,
        exiting: bool,
    ) -> bool {
        let now = (self.frame_anim_secs as f64 * 1000.0).round();
        let Some(a) = self.component_anims.get(&comp_id) else {
            return false;
        };
        if a.track.as_ref().is_some_and(|t| !t.is_done(now)) {
            return true;
        }
        if exiting {
            return vis_is_visible(a.current_vis) && !vis_is_gone(a.layout_vis);
        }
        layout.is_some_and(|b| b != a.layout && !vis_is_gone(a.layout_vis))
    }

    /// What a measure version 5 component presented at its last step, without advancing it
    /// (frozen redraws reuse it so they publish what the live frame did).
    pub fn last_presentation(&self, comp_id: i32) -> Option<RcPresentation> {
        self.component_anims
            .get(&comp_id)
            .map(RcComponentAnim::presentation)
    }

    /// Records the root position a component was reported at.
    pub fn set_component_root(&mut self, comp_id: i32, root: (f32, f32)) {
        if let Some(st) = self.component_anims.get_mut(&comp_id) {
            st.last_root = root;
        }
    }

    /// The root position a component was last reported at.
    pub fn component_root(&self, comp_id: i32) -> Option<(f32, f32)> {
        self.component_anims.get(&comp_id).map(|a| a.last_root)
    }

    /// Loads a `CUSTOM` visibility function's arguments (`ComponentAnimation
    /// .executeCustomAnimation`): progress, then the presented box snapped outwards to whole
    /// pixels, then the component id.
    pub fn load_custom_animation_args(
        &mut self,
        doc: &RcDocument,
        fn_id: i32,
        progress: f32,
        bounds: [f32; 4],
        comp_id: i32,
    ) {
        let Some(f) = doc.functions.get(&fn_id) else {
            return;
        };
        let [px, py, pw, ph] = bounds;
        let x = px.floor();
        let y = py.floor();
        let w = ((px - x) + pw).ceil();
        let h = ((py - y) + ph).ceil();
        for (&id, v) in f.arg_ids.iter().zip([progress, w, h, x, y, comp_id as f32]) {
            self.floats.insert(id, v);
        }
        if let Some(&id) = f.arg_ids.get(5) {
            self.integers.insert(id, comp_id);
        }
    }

    pub fn resolve_word(&self, word: FloatWord) -> f32 {
        resolve_float(word, &self.floats)
    }

    pub fn resolve_word_finite(&self, word: FloatWord) -> f32 {
        let v = resolve_float(word, &self.floats);
        if v.is_finite() { v } else { 0.0 }
    }

    pub fn resolve_color(&self, color_id: Option<i32>, fallback_argb: u32) -> u32 {
        if let Some(id) = color_id
            && let Some(&c) = self.colors.get(&id)
        {
            return c;
        }
        fallback_argb
    }

    pub fn set_float_var(&mut self, id: i32, value: f32) {
        self.floats.insert(id, value);
    }

    pub fn set_int_var(&mut self, id: i32, value: i32) {
        self.integers.insert(id, value);
        self.floats.insert(id, value as f32);
    }

    pub fn matrix_4x4(&self, doc: &RcDocument, id: i32) -> [f32; 16] {
        if let Some(&m) = self.computed_matrices.get(&id) {
            return m;
        }
        if let Some(mc) = doc.matrices.get(&id) {
            let resolve = |w: FloatWord| resolve_float(w, &self.floats);
            return matrix_constant_to_4x4(mc, &resolve);
        }
        crate::runtime::identity_4x4()
    }

    pub fn float_array_values(&self, doc: &RcDocument, id: i32) -> Option<Vec<f32>> {
        if let Some(dyn_list) = self.dynamic_float_lists.get(&id) {
            return Some(dyn_list.clone());
        }
        if let Some(arr) = self.float_arrays.get(&id) {
            return Some(arr.clone());
        }
        doc.float_lists.get(&id).map(|words| {
            words
                .iter()
                .map(|&w| resolve_float(w, &self.floats))
                .collect()
        })
    }

    pub fn refresh_float_arrays(&mut self, doc: &RcDocument) {
        for (&id, words) in &doc.float_lists {
            let resolved: Vec<f32> = words
                .iter()
                .map(|&w| resolve_float(w, &self.floats))
                .collect();
            self.float_arrays.insert(id, resolved);
        }
        for (&id, vals) in &self.dynamic_float_lists {
            self.float_arrays.insert(id, vals.clone());
        }
    }

    pub fn evaluate_conditional(
        &mut self,
        uid: usize,
        cond_type: u8,
        left_w: FloatWord,
        right_w: FloatWord,
    ) -> bool {
        let left = self.resolve_word(left_w);
        let right = self.resolve_word(right_w);
        let result = match cond_type {
            conditional::EQUAL => left == right,
            conditional::NOT_EQUAL => left != right,
            conditional::LESS_THAN => left < right,
            conditional::LESS_THAN_OR_EQUAL => left <= right,
            conditional::GREATER_THAN => left > right,
            conditional::GREATER_THAN_OR_EQUAL => left >= right,
            conditional::CHANGED => {
                let changed = match self.conditional_prev.get(&uid) {
                    None => left != 0.0 || right != 0.0,
                    Some(&(pl, pr)) => pl != left || pr != right,
                };
                self.conditional_prev.insert(uid, (left, right));
                changed
            }
            _ => false,
        };
        self.branch_evaluations.insert(uid, result);
        result
    }

    pub fn eval_conditional_readonly(
        &self,
        uid: usize,
        cond_type: u8,
        left_w: FloatWord,
        right_w: FloatWord,
    ) -> bool {
        if let Some(&v) = self.branch_evaluations.get(&uid) {
            return v;
        }
        let left = self.resolve_word(left_w);
        let right = self.resolve_word(right_w);
        match cond_type {
            conditional::EQUAL => left == right,
            conditional::NOT_EQUAL => left != right,
            conditional::LESS_THAN => left < right,
            conditional::LESS_THAN_OR_EQUAL => left <= right,
            conditional::GREATER_THAN => left > right,
            conditional::GREATER_THAN_OR_EQUAL => left >= right,
            _ => false,
        }
    }

    /// Executes a single `RcEvalOp` against live runtime state.
    pub fn execute_eval_op(
        &mut self,
        op: &RcEvalOp,
        doc: &RcDocument,
        theme: RcThemeMode,
        current_theme_filter: &mut i32,
        animations_enabled: bool,
        depth: usize,
    ) {
        if depth > 16 {
            return;
        }
        if let RcEvalOp::Theme(t) = op {
            *current_theme_filter = *t;
            return;
        }
        if !theme.matches_filter(*current_theme_filter) {
            return;
        }
        match op {
            RcEvalOp::Theme(_) => {}
            RcEvalOp::FloatConst { id, word } => {
                if !self.overridden_floats.contains(id) {
                    let v = resolve_float(*word, &self.floats);
                    self.floats.insert(*id, v);
                }
            }
            RcEvalOp::IntConst { id, value } => {
                if !self.overridden_integers.contains(id) {
                    self.integers.insert(*id, *value);
                }
            }
            RcEvalOp::ColorConst { id, argb } => {
                if !self.overridden_colors.contains(id) {
                    self.colors.insert(*id, *argb);
                }
            }
            RcEvalOp::ColorTheme {
                out_id,
                light_fallback,
                dark_fallback,
            } => {
                if !self.overridden_colors.contains(out_id) {
                    let c = match theme {
                        RcThemeMode::Light => *light_fallback,
                        RcThemeMode::Dark => *dark_fallback,
                    };
                    self.colors.insert(*out_id, c);
                }
            }
            RcEvalOp::FloatExpr(expr) => {
                if self.overridden_floats.contains(&expr.id) {
                    return;
                }
                self.refresh_float_arrays(doc);
                let floats_ref = &self.floats;
                let resolve = |w: FloatWord| resolve_float(w, floats_ref);
                let target = eval_float_expr_with_resolver(
                    &expr.words,
                    &resolve,
                    &self.float_arrays,
                    &[],
                    &mut self.rng,
                );
                let val = if animations_enabled {
                    if let Some(anim) = self.float_anims.get_mut(&expr.id) {
                        let out = anim.evaluate(target, self.frame_anim_secs);
                        if anim.is_animating(self.frame_anim_secs) {
                            self.has_active_animations = true;
                        }
                        out
                    } else {
                        target
                    }
                } else {
                    target
                };
                if val.is_finite() {
                    self.floats.insert(expr.id, val);
                }
            }
            RcEvalOp::IntExpr(expr) => {
                if self.overridden_integers.contains(&expr.out_id) {
                    return;
                }
                let v = eval_int_expr(expr.mask, &expr.values, &self.integers);
                self.integers.insert(expr.out_id, v);
                self.floats.insert(expr.out_id, v as f32);
            }
            RcEvalOp::ColorExpr(expr) => {
                if !self.overridden_colors.contains(&expr.out_id) {
                    let c = eval_color_expr(expr, &self.colors, &self.floats);
                    self.colors.insert(expr.out_id, c);
                }
            }
            RcEvalOp::ColorAttr(attr) => {
                let argb = self.colors.get(&attr.color_id).copied().unwrap_or(0);
                self.floats
                    .insert(attr.out_id, eval_color_attr(attr.attr_type, argb));
            }
            RcEvalOp::TextOp(top) => self.execute_text_op(top, doc),
            RcEvalOp::TextMeasure {
                out_id,
                text_id,
                measure_type,
                text_size,
            } => {
                let text = self.texts.get(text_id).map(String::as_str).unwrap_or("");
                let size = self.resolve_word_finite(*text_size);
                let size = if size > 0.0 { size } else { 16.0 };
                self.floats
                    .insert(*out_id, eval_text_measure(text, size, *measure_type));
            }
            RcEvalOp::BitmapTextMeasure {
                out_id,
                text_id,
                bitmap_font_id,
                measure_type,
                glyph_spacing,
            } => {
                if let Some(font) = doc.bitmap_fonts.get(bitmap_font_id) {
                    let text = self.texts.get(text_id).map(String::as_str).unwrap_or("");
                    let spacing = self.resolve_word_finite(*glyph_spacing);
                    let bounds = measure_bitmap_text(font, text, spacing);
                    self.floats
                        .insert(*out_id, bitmap_text_measure_value(bounds, *measure_type));
                }
            }
            RcEvalOp::TextAttr {
                out_id,
                text_id,
                attr_type,
                text_size,
            } => {
                let text = self.texts.get(text_id).map(String::as_str).unwrap_or("");
                let size = self.resolve_word_finite(*text_size);
                let size = if size > 0.0 { size } else { 16.0 };
                self.floats
                    .insert(*out_id, eval_text_attribute(text, size, *attr_type));
            }
            RcEvalOp::ImageAttr {
                out_id,
                image_id,
                attr_type,
            } => {
                if let Some(bm) = doc.bitmaps.get(image_id) {
                    let v = match *attr_type {
                        0 => bm.width as f32,
                        1 => bm.height as f32,
                        _ => 0.0,
                    };
                    self.floats.insert(*out_id, v);
                }
            }
            RcEvalOp::TimeAttr {
                out_id,
                time_id,
                attr_type,
                arg_ids,
            } => {
                if let Some(v) = eval_time_attribute(
                    *attr_type,
                    *time_id,
                    arg_ids,
                    &self.longs,
                    self.frame_wall_millis,
                    self.doc_load_millis,
                ) {
                    self.floats.insert(*out_id, v);
                }
            }
            RcEvalOp::IdLookup {
                out_id,
                list_id,
                index,
            } => {
                let idx = self.resolve_word_finite(*index).max(0.0) as usize;
                if let Some(list) = doc.id_lists.get(list_id)
                    && let Some(&val) = list.get(idx)
                {
                    self.set_int_var(*out_id, val);
                }
            }
            RcEvalOp::PropertyBundleLookup {
                value_id,
                component_id,
                property_id,
                default_value,
            } => {
                let val = self.component_property(doc, *component_id, *property_id, *default_value);
                self.set_int_var(*value_id, val);
            }
            RcEvalOp::DataMapLookup {
                out_id,
                map_id,
                key_text_id,
            } => {
                let key = self.texts.get(key_text_id).cloned().unwrap_or_default();
                if let Some(map) = doc.id_maps.get(map_id)
                    && let Some(entry) = map.entries.iter().find(|e| e.name == key)
                {
                    match entry.value_type {
                        id_map_type::STRING => {
                            if let Some(s) = self.texts.get(&entry.value_id).cloned() {
                                self.texts.insert(*out_id, s);
                            }
                        }
                        id_map_type::INT => {
                            let v = self.integers.get(&entry.value_id).copied().unwrap_or(0);
                            self.set_int_var(*out_id, v);
                        }
                        id_map_type::FLOAT => {
                            let v = self.floats.get(&entry.value_id).copied().unwrap_or(0.0);
                            self.floats.insert(*out_id, v);
                        }
                        id_map_type::LONG => {
                            let v = self.longs.get(&entry.value_id).copied().unwrap_or(0) as i32;
                            self.set_int_var(*out_id, v);
                        }
                        id_map_type::BOOLEAN => {
                            let v = i32::from(
                                self.booleans.get(&entry.value_id).copied().unwrap_or(false),
                            );
                            self.set_int_var(*out_id, v);
                        }
                        _ => {}
                    }
                }
            }
            RcEvalOp::DynamicFloatList { id, length } => {
                let len = (self.resolve_word_finite(*length) as i32).clamp(0, 65_536) as usize;
                let needs_alloc = self
                    .dynamic_float_lists
                    .get(id)
                    .is_none_or(|v| v.len() != len);
                if needs_alloc {
                    self.dynamic_float_lists.insert(*id, vec![0.0; len]);
                }
                if let Some(v) = self.dynamic_float_lists.get(id) {
                    self.float_arrays.insert(*id, v.clone());
                }
            }
            RcEvalOp::UpdateDynamicFloatList {
                list_id,
                index,
                value,
            } => {
                let idx = self.resolve_word_finite(*index) as i32;
                let val = self.resolve_word(*value);
                if idx >= 0
                    && let Some(arr) = self.dynamic_float_lists.get_mut(list_id)
                    && let Some(slot) = arr.get_mut(idx as usize)
                {
                    *slot = val;
                    let cloned = arr.clone();
                    self.float_arrays.insert(*list_id, cloned);
                }
            }
            RcEvalOp::MatrixExpr { id, words, .. } => {
                let floats_ref = &self.floats;
                let resolve = |w: FloatWord| resolve_float(w, floats_ref);
                let mat = evaluate_matrix_expr(words, &resolve);
                self.computed_matrices.insert(*id, mat);
            }
            RcEvalOp::MatrixVectorMath {
                math_type,
                matrix_id,
                outputs,
                inputs,
            } => {
                let mat = self.matrix_4x4(doc, *matrix_id);
                let resolved_in: Vec<f32> = inputs
                    .iter()
                    .map(|&w| resolve_float(w, &self.floats))
                    .collect();
                let out = eval_matrix_vector_math(*math_type, &mat, &resolved_in, outputs.len());
                for (&out_id, &val) in outputs.iter().zip(out.iter()) {
                    self.floats.insert(out_id, val);
                }
            }
            RcEvalOp::PathCreate { id, sx, sy } => {
                let x = self.resolve_word_finite(*sx);
                let y = self.resolve_word_finite(*sy);
                let even_odd = ((*id >> 24) & 0xff) == 1;
                let words = vec![
                    FloatWord::path_command_word(crate::wire::path_cmd::MOVE),
                    FloatWord::literal(x),
                    FloatWord::literal(y),
                ];
                self.computed_paths.insert(
                    *id,
                    RcPath {
                        id: *id,
                        even_odd,
                        words,
                    },
                );
            }
            RcEvalOp::PathAppend { id, words } => {
                let entry = self.computed_paths.entry(*id).or_insert_with(|| RcPath {
                    id: *id,
                    even_odd: false,
                    words: Vec::new(),
                });
                for &w in words {
                    if w.path_command().is_some() {
                        entry.words.push(w);
                    } else {
                        entry
                            .words
                            .push(FloatWord::literal(resolve_float(w, &self.floats)));
                    }
                }
            }
            RcEvalOp::PathTween {
                out_id,
                p1,
                p2,
                tween,
            } => {
                let t = self.resolve_word_finite(*tween);
                if let (Some(a), Some(b)) = (
                    self.computed_paths.get(p1).cloned(),
                    self.computed_paths.get(p2).cloned(),
                ) {
                    let floats_ref = &self.floats;
                    let resolve = |w: FloatWord| resolve_float(w, floats_ref);
                    let res = tween_paths(*out_id, &a, &b, t, &resolve);
                    self.computed_paths.insert(*out_id, res);
                }
            }
            RcEvalOp::PathCombine { out_id, p1, p2, op } => {
                if let (Some(a), Some(b)) = (
                    self.computed_paths.get(p1).cloned(),
                    self.computed_paths.get(p2).cloned(),
                ) {
                    let res = combine_paths(*out_id, &a, &b, *op);
                    self.computed_paths.insert(*out_id, res);
                }
            }
            RcEvalOp::PathExpr {
                id,
                flags,
                min,
                max,
                count,
                expr_x,
                expr_y,
            } => {
                self.refresh_float_arrays(doc);
                let min_v = self.resolve_word_finite(*min);
                let max_v = self.resolve_word_finite(*max);
                let count_v = self.resolve_word_finite(*count);
                let floats_ref = &self.floats;
                let resolve = |w: FloatWord| resolve_float(w, floats_ref);
                let path = generate_path_expr(
                    *id,
                    *flags,
                    min_v,
                    max_v,
                    count_v,
                    expr_x,
                    expr_y,
                    &resolve,
                    &self.float_arrays,
                    &mut self.rng,
                );
                self.computed_paths.insert(*id, path);
            }
            RcEvalOp::VectorExpr(vexpr) => {
                crate::three_d::vector_rpn::apply_vector_expression(
                    vexpr.id,
                    vexpr.dimension,
                    &vexpr.program,
                    &mut self.floats,
                );
            }
            RcEvalOp::ParticleReseed { id } => {
                self.refresh_float_arrays(doc);
                self.particle_runtime
                    .reseed(*id, &self.floats, &self.float_arrays);
            }
            RcEvalOp::ParticleLoop { spec, body } => {
                self.refresh_float_arrays(doc);
                let var_ids: &[i32] = doc
                    .particle_defines
                    .iter()
                    .find(|p| p.id == spec.id)
                    .map(|p| p.variable_ids.as_slice())
                    .unwrap_or(&[]);
                let mut pr = std::mem::take(&mut self.particle_runtime);
                let arrays = std::mem::take(&mut self.float_arrays);
                let mut rows: Vec<Vec<f32>> = Vec::new();
                pr.for_each(spec, &mut self.floats, &arrays, |fl| {
                    if !body.is_empty() {
                        rows.push(
                            var_ids
                                .iter()
                                .map(|vid| fl.get(vid).copied().unwrap_or(0.0))
                                .collect(),
                        );
                    }
                });
                self.float_arrays = arrays;
                self.particle_runtime = pr;
                for row in rows {
                    for (&vid, &val) in var_ids.iter().zip(row.iter()) {
                        self.floats.insert(vid, val);
                    }
                    let mut inner_theme = *current_theme_filter;
                    for child in body {
                        self.execute_eval_op(
                            child,
                            doc,
                            theme,
                            &mut inner_theme,
                            animations_enabled,
                            depth + 1,
                        );
                    }
                }
            }
            RcEvalOp::ParticleCompare { spec, body } => {
                self.refresh_float_arrays(doc);
                let var_ids: &[i32] = doc
                    .particle_defines
                    .iter()
                    .find(|p| p.id == spec.id)
                    .map(|p| p.variable_ids.as_slice())
                    .unwrap_or(&[]);
                let mut pr = std::mem::take(&mut self.particle_runtime);
                let arrays = std::mem::take(&mut self.float_arrays);
                let mut rows: Vec<Vec<f32>> = Vec::new();
                pr.compare(spec, &mut self.floats, &arrays, |fl| {
                    if !body.is_empty() {
                        rows.push(
                            var_ids
                                .iter()
                                .map(|vid| fl.get(vid).copied().unwrap_or(0.0))
                                .collect(),
                        );
                    }
                });
                self.float_arrays = arrays;
                self.particle_runtime = pr;
                for row in rows {
                    for (&vid, &val) in var_ids.iter().zip(row.iter()) {
                        self.floats.insert(vid, val);
                    }
                    let mut inner_theme = *current_theme_filter;
                    for child in body {
                        self.execute_eval_op(
                            child,
                            doc,
                            theme,
                            &mut inner_theme,
                            animations_enabled,
                            depth + 1,
                        );
                    }
                }
            }
            RcEvalOp::Conditional {
                uid,
                cond_type,
                left,
                right,
                body,
            } => {
                if self.evaluate_conditional(*uid, *cond_type, *left, *right) {
                    let mut inner_theme = *current_theme_filter;
                    for child in body {
                        self.execute_eval_op(
                            child,
                            doc,
                            theme,
                            &mut inner_theme,
                            animations_enabled,
                            depth + 1,
                        );
                    }
                }
            }
            RcEvalOp::Loop {
                index_id,
                from,
                step,
                until,
                body,
            } => {
                let f = self.resolve_word(*from);
                let s = self.resolve_word(*step);
                let u = self.resolve_word(*until);
                if f.is_finite() && s.is_finite() && u.is_finite() && f < u && s > 0.0 {
                    let mut val = f;
                    let mut iters = 0usize;
                    while val < u && iters < 10_000 {
                        iters += 1;
                        if *index_id != 0 {
                            self.floats.insert(*index_id, val);
                        }
                        let mut inner_theme = *current_theme_filter;
                        for child in body {
                            self.execute_eval_op(
                                child,
                                doc,
                                theme,
                                &mut inner_theme,
                                animations_enabled,
                                depth + 1,
                            );
                        }
                        let next = val + s;
                        if next <= val {
                            break;
                        }
                        val = next;
                    }
                }
            }
            RcEvalOp::Impulse {
                uid,
                duration,
                start_at,
                init_ops,
                process_ops,
            } => {
                let start = self.resolve_word_finite(*start_at);
                let dur = self.resolve_word_finite(*duration);
                let timeline = self.impulse_timelines.entry(*uid).or_default();
                let phase = timeline.evaluate(self.frame_anim_secs, start, dur);
                let ops_to_run = match phase {
                    ImpulsePhase::Initialize => {
                        self.has_active_animations = true;
                        init_ops
                    }
                    ImpulsePhase::Process => {
                        self.has_active_animations = true;
                        process_ops
                    }
                    ImpulsePhase::Waiting | ImpulsePhase::Idle => return,
                };
                let mut inner_theme = *current_theme_filter;
                for child in ops_to_run {
                    self.execute_eval_op(
                        child,
                        doc,
                        theme,
                        &mut inner_theme,
                        animations_enabled,
                        depth + 1,
                    );
                }
            }
            RcEvalOp::FunctionCall { id, args } => {
                if let Some(func) = doc.functions.get(id) {
                    let resolved: Vec<f32> = args
                        .iter()
                        .map(|&w| resolve_float(w, &self.floats))
                        .collect();
                    for (&arg_id, &val) in func.arg_ids.iter().zip(resolved.iter()) {
                        self.floats.insert(arg_id, val);
                    }
                    let mut inner_theme = *current_theme_filter;
                    for child in &func.body {
                        self.execute_eval_op(
                            child,
                            doc,
                            theme,
                            &mut inner_theme,
                            animations_enabled,
                            depth + 1,
                        );
                    }
                }
            }
            RcEvalOp::RunAction { actions } => {
                self.execute_actions_in_place(actions, doc);
            }
            RcEvalOp::WakeIn { .. }
            | RcEvalOp::DebugMessage { .. }
            | RcEvalOp::HapticFeedback { .. }
            | RcEvalOp::PlaySound { .. } => {}
        }
    }

    pub fn execute_text_op(&mut self, op: &RcTextOp, doc: &RcDocument) {
        match op {
            RcTextOp::FromFloat {
                out_id,
                value,
                digits_before,
                digits_after,
                flags,
            } => {
                let v = resolve_float(*value, &self.floats);
                self.texts.insert(
                    *out_id,
                    format_text_from_float(v, *digits_before, *digits_after, *flags),
                );
            }
            RcTextOp::Merge {
                out_id,
                left_id,
                right_id,
            } => {
                let l = self.texts.get(left_id).cloned().unwrap_or_default();
                let r = self.texts.get(right_id).cloned().unwrap_or_default();
                self.texts.insert(*out_id, format!("{l}{r}"));
            }
            RcTextOp::Lookup {
                out_id,
                list_id,
                index,
            } => {
                let idx = resolve_float(*index, &self.floats).max(0.0) as usize;
                if let Some(list) = doc.id_lists.get(list_id)
                    && let Some(&tid) = list.get(idx)
                    && let Some(s) = self.texts.get(&tid).cloned()
                {
                    self.texts.insert(*out_id, s);
                }
            }
            RcTextOp::LookupInt {
                out_id,
                list_id,
                index_id,
            } => {
                let idx = self.integers.get(index_id).copied().unwrap_or(0).max(0) as usize;
                if let Some(list) = doc.id_lists.get(list_id)
                    && let Some(&tid) = list.get(idx)
                    && let Some(s) = self.texts.get(&tid).cloned()
                {
                    self.texts.insert(*out_id, s);
                }
            }
            RcTextOp::Transform {
                out_id,
                text_id,
                start,
                length,
                op,
            } => {
                let src = self.texts.get(text_id).cloned().unwrap_or_default();
                let s = resolve_float(*start, &self.floats) as i32;
                let len = resolve_float(*length, &self.floats) as i32;
                self.texts
                    .insert(*out_id, apply_text_transform(&src, s, len, *op));
            }
            RcTextOp::Subtext {
                out_id,
                text_id,
                start,
                length,
            } => {
                let src = self.texts.get(text_id).cloned().unwrap_or_default();
                let s = resolve_float(*start, &self.floats) as i32;
                let len = resolve_float(*length, &self.floats) as i32;
                self.texts.insert(*out_id, apply_text_subtext(&src, s, len));
            }
            RcTextOp::Length { out_id, text_id } => {
                let len = self
                    .texts
                    .get(text_id)
                    .map(|s| s.chars().count() as f32)
                    .unwrap_or(0.0);
                self.floats.insert(*out_id, len);
            }
        }
    }

    pub fn expand_mesh2d(&mut self, op: &RcAddMesh2D, doc: &RcDocument) {
        self.refresh_float_arrays(doc);
        let floats_ref = &self.floats;
        let resolve = |w: FloatWord| resolve_float(w, floats_ref);
        let geom = expand_mesh2d(op, &resolve, &self.float_arrays, &mut self.rng);
        self.computed_meshes_2d.insert(op.mesh_id, geom);
    }

    pub fn execute_actions_in_place(
        &mut self,
        actions: &[RcAction],
        doc: &RcDocument,
    ) -> Vec<RcHostEvent> {
        let mut emitted = Vec::new();
        for action in actions {
            let event = match action {
                RcAction::HostAction { action_id } => {
                    self.host_actions.push(RcHostActionRecord {
                        name: action_id.to_string(),
                        value: RcHostActionValue::None,
                    });
                    RcHostEvent::HostAction {
                        action_id: *action_id,
                    }
                }
                RcAction::HostNamedAction {
                    name_text_id,
                    value_type,
                    value_id,
                } => {
                    let name = self.texts.get(name_text_id).cloned().unwrap_or_default();
                    let (typed, desc) = match *value_type {
                        0 => {
                            let v = self.floats.get(value_id).copied().unwrap_or(0.0);
                            (RcHostActionValue::Float(v), Some(format!("{v}")))
                        }
                        1 => {
                            let v = self
                                .integers
                                .get(value_id)
                                .copied()
                                .or_else(|| self.floats.get(value_id).map(|f| *f as i32))
                                .unwrap_or(0);
                            (RcHostActionValue::Int(v), Some(format!("{v}")))
                        }
                        2 => {
                            let s = self.texts.get(value_id).cloned().unwrap_or_default();
                            (RcHostActionValue::Text(s.clone()), Some(s))
                        }
                        3 => {
                            let arr = self.float_array_values(doc, *value_id).unwrap_or_default();
                            let d = format!("{arr:?}");
                            (RcHostActionValue::FloatList(arr), Some(d))
                        }
                        _ => (RcHostActionValue::None, None),
                    };
                    self.host_actions.push(RcHostActionRecord {
                        name: name.clone(),
                        value: typed,
                    });
                    RcHostEvent::HostNamedAction { name, value: desc }
                }
                RcAction::HostMetadataAction {
                    action_id,
                    metadata_text_id,
                } => {
                    let metadata = self
                        .texts
                        .get(metadata_text_id)
                        .cloned()
                        .unwrap_or_default();
                    self.host_actions.push(RcHostActionRecord {
                        name: action_id.to_string(),
                        value: RcHostActionValue::Text(metadata.clone()),
                    });
                    RcHostEvent::HostMetadataAction {
                        action_id: *action_id,
                        metadata,
                    }
                }
                RcAction::ValueIntChange { target_id, value } => {
                    self.integers.insert(*target_id, *value);
                    self.floats.insert(*target_id, *value as f32);
                    self.overridden_integers.insert(*target_id);
                    self.overridden_floats.insert(*target_id);
                    RcHostEvent::StateMutated {
                        summary: format!("int[{target_id}] = {value}"),
                    }
                }
                RcAction::ValueIntExprChange { target_id, expr_id } => {
                    let v = if let Some(expr) =
                        doc.int_expressions.iter().find(|e| e.out_id == *expr_id)
                    {
                        eval_int_expr(expr.mask, &expr.values, &self.integers)
                    } else {
                        self.integers.get(expr_id).copied().unwrap_or(0)
                    };
                    self.integers.insert(*target_id, v);
                    self.floats.insert(*target_id, v as f32);
                    self.overridden_integers.insert(*target_id);
                    self.overridden_floats.insert(*target_id);
                    RcHostEvent::StateMutated {
                        summary: format!("int[{target_id}] = {v} (expr #{expr_id})"),
                    }
                }
                RcAction::ValueFloatChange { target_id, value } => {
                    let v = resolve_float(*value, &self.floats);
                    self.floats.insert(*target_id, v);
                    self.integers.insert(*target_id, v as i32);
                    self.overridden_floats.insert(*target_id);
                    RcHostEvent::StateMutated {
                        summary: format!("float[{target_id}] = {v:.2}"),
                    }
                }
                RcAction::ValueFloatExprChange { target_id, expr_id } => {
                    self.refresh_float_arrays(doc);
                    let v = if let Some(expr) =
                        doc.float_expressions.iter().find(|e| e.id == *expr_id)
                    {
                        let floats_ref = &self.floats;
                        let resolve = |w: FloatWord| resolve_float(w, floats_ref);
                        eval_float_expr_with_resolver(
                            &expr.words,
                            &resolve,
                            &self.float_arrays,
                            &[],
                            &mut self.rng,
                        )
                    } else {
                        self.floats.get(expr_id).copied().unwrap_or(0.0)
                    };
                    self.floats.insert(*target_id, v);
                    self.integers.insert(*target_id, v as i32);
                    self.overridden_floats.insert(*target_id);
                    RcHostEvent::StateMutated {
                        summary: format!("float[{target_id}] = {v:.2} (expr #{expr_id})"),
                    }
                }
                RcAction::ValueStringChange {
                    target_id,
                    value_id,
                } => {
                    if let Some(s) = self.texts.get(value_id).cloned() {
                        self.texts.insert(*target_id, s.clone());
                        self.overridden_texts.insert(*target_id);
                        RcHostEvent::StateMutated {
                            summary: format!("text[{target_id}] = {s:?}"),
                        }
                    } else {
                        RcHostEvent::StateMutated {
                            summary: format!("text[{target_id}] unchanged (missing #{value_id})"),
                        }
                    }
                }
                RcAction::HapticFeedback { haptic_type } => RcHostEvent::StateMutated {
                    summary: format!("haptic({haptic_type})"),
                },
                RcAction::PlaySound { sound_id } => RcHostEvent::StateMutated {
                    summary: format!("play_sound(#{sound_id})"),
                },
            };
            emitted.push(event);
        }
        emitted
    }
}

/// Resolves a named variable matching AndroidX's `USER:` prefix fallback rule.
pub fn find_named_var<'a>(doc: &'a RcDocument, name: &str) -> Option<&'a RcNamedVar> {
    if name.contains(':') {
        return doc.named_variables.iter().find(|v| v.name == name);
    }
    let user_key = format!("USER:{name}");
    doc.named_variables
        .iter()
        .find(|v| v.name == user_key)
        .or_else(|| doc.named_variables.iter().find(|v| v.name == name))
}

/// Evaluates AndroidX `AnimationSpec` easing curves (`CUBIC_STANDARD`, etc.) at `t in [0, 1]`.
pub fn eval_layout_easing(easing_type: i32, t: f32) -> f32 {
    // `FloatAnimation`'s easing curves for the layout animation types.
    let (x1, y1, x2, y2) = match easing_type {
        2 => (0.4f32, 0.05, 0.8, 0.7), // CUBIC_ACCELERATE
        3 => (0.0, 0.0, 0.2, 0.95),    // CUBIC_DECELERATE
        4 => (1.0, 1.0, 0.0, 0.0),     // CUBIC_LINEAR
        5 => (0.36, 0.0, 0.66, -0.56), // CUBIC_ANTICIPATE
        6 => (0.34, 1.56, 0.64, 1.0),  // CUBIC_OVERSHOOT
        13 => return ease_out_bounce(t),
        14 => return ease_out_elastic(t),
        _ => (0.4, 0.0, 0.2, 1.0), // CUBIC_STANDARD
    };
    cubic_easing(x1, y1, x2, y2, t)
}

/// `CubicEasing.get`: a coarse bisection on x (to 0.01), then a linear interpolation between
/// the bracketing curve points.
fn cubic_easing(x1: f32, y1: f32, x2: f32, y2: f32, x: f32) -> f32 {
    if x <= 0.0 {
        return 0.0;
    }
    if x >= 1.0 {
        return 1.0;
    }
    let bez = |a: f32, b: f32, t: f32| {
        let t1 = 1.0 - t;
        a * 3.0 * t1 * t1 * t + b * 3.0 * t1 * t * t + t * t * t
    };
    let mut t = 0.5f32;
    let mut range = 0.5f32;
    while range > 0.01 {
        let tx = bez(x1, x2, t);
        range *= 0.5;
        if tx < x {
            t += range;
        } else {
            t -= range;
        }
    }
    let xa = bez(x1, x2, t - range);
    let xb = bez(x1, x2, t + range);
    let ya = bez(y1, y2, t - range);
    let yb = bez(y1, y2, t + range);
    (yb - ya) * (x - xa) / (xb - xa) + ya
}

/// `BounceCurve.get` (`EASE_OUT_BOUNCE`).
fn ease_out_bounce(x: f32) -> f32 {
    const N1: f32 = 7.5625;
    const D1: f32 = 2.75;
    let mut t = x;
    if t < 0.0 {
        0.0
    } else if t < 1.0 / D1 {
        1.0 / (1.0 + 1.0 / D1) * (N1 * t * t + t)
    } else if t < 2.0 / D1 {
        t -= 1.5 / D1;
        N1 * t * t + 0.75
    } else if t < 2.5 / D1 {
        t -= 2.25 / D1;
        N1 * t * t + 0.9375
    } else if t <= 1.0 {
        t -= 2.625 / D1;
        N1 * t * t + 0.984375
    } else {
        1.0
    }
}

/// `ElasticOutCurve.get` (`EASE_OUT_ELASTIC`).
fn ease_out_elastic(x: f32) -> f32 {
    if x <= 0.0 {
        0.0
    } else if x >= 1.0 {
        1.0
    } else {
        let c4 = 2.0 * std::f64::consts::PI / 3.0;
        (2f64.powf(-10.0 * x as f64) * ((x as f64 * 10.0 - 0.75) * c4).sin() + 1.0) as f32
    }
}

/// Converts document units into logical dp/points.
///
/// - `DP` (`density_behavior == 2`): AndroidX lays a DP document out in device pixels, so a
///   document unit is one device pixel and a logical point is `host_density` of them
///   (`1.0 / host_density`). The dp-typed fields are converted separately by [`dp_unit_scale`].
/// - `LEGACY` / `PIXELS`: coordinates were captured at `density_at_generation` (`1.0 / density`).
pub fn logical_unit_scale(header: &RcHeader, host_density: f32) -> f32 {
    if header.density_behavior == density_behavior::DP {
        if host_density.is_finite() && host_density > 0.0 {
            1.0 / host_density
        } else {
            1.0
        }
    } else if header.density_at_generation.is_finite() && header.density_at_generation > 0.0 {
        1.0 / header.density_at_generation
    } else {
        1.0
    }
}

/// Converts a dp-typed length (a size, padding, offset, `spacedBy`, border, clip radius or literal
/// font size) into logical points.
///
/// Under `DP`, AndroidX multiplies those fields by the density (`DimensionModifierOperation`,
/// `PaddingModifierOperation`, `OffsetModifierOperation`, …), giving device pixels, which
/// [`logical_unit_scale`] then turns into points. Other behaviors keep their fields in document
/// units.
pub fn dp_unit_scale(header: &RcHeader, host_density: f32) -> f32 {
    let unit = logical_unit_scale(header, host_density);
    if header.density_behavior == density_behavior::DP
        && host_density.is_finite()
        && host_density > 0.0
    {
        host_density * unit
    } else {
        unit
    }
}

/// Returns the document's logical `(width, height)` in dp/points.
///
/// A DP document's header size is in dp, like any other dp-typed field.
pub fn logical_doc_size(header: &RcHeader, host_density: f32) -> (f32, f32) {
    let scale = dp_unit_scale(header, host_density);
    (
        (header.width as f32 * scale).max(1.0),
        (header.height as f32 * scale).max(1.0),
    )
}

/// Converts tightly packed RGBA8888 bytes into an [`Rc3DTexture`] (unpremultiplied ARGB `u32`s).
pub fn rgba_to_3d_texture(width: usize, height: usize, rgba: &[u8]) -> Rc3DTexture {
    let mut pixels_argb = Vec::with_capacity(width * height);
    for px in rgba.as_chunks::<4>().0 {
        let argb = ((px[3] as u32) << 24)
            | ((px[0] as u32) << 16)
            | ((px[1] as u32) << 8)
            | (px[2] as u32);
        pixels_argb.push(argb);
    }
    Rc3DTexture {
        width,
        height,
        pixels_argb,
    }
}
