//! GPUI [`Render`] view (`RcPlayerView`) that lowers a Remote Compose document tree directly into
//! idiomatic GPUI declarative elements (`div`, `img`), custom layout elements (`RcBoxElement`,
//! `RcFitBoxElement`, `RcCollapsibleElement`, `RcTrackedComponent`), and [`RcCanvasElement`].
//!
//! Layout is delegated to GPUI's Taffy engine, hit-testing and event dispatch to GPUI's
//! interactive element listeners, scrolling to retained GPUI [`ScrollHandle`] containers, and
//! frame scheduling for animated documents to `window.on_next_frame`.

use std::cell::RefCell;
use std::collections::HashMap;
use std::panic::Location;
use std::rc::Rc;
use std::sync::Arc;
use std::time::Instant;

use gpui::{
    AnyElement, App, AvailableSpace, Bounds, BoxShadow, ClickEvent, Context, Div, Element,
    ElementId, Entity, Font, FontStyle, FontWeight, GlobalElementId, Hsla, InspectorElementId,
    InteractiveElement, IntoElement, LayoutId, Length, MouseButton, MouseDownEvent, MouseMoveEvent,
    MouseUpEvent, ObjectFit, ParentElement, Pixels, Point, Position, Render, ScrollDelta,
    ScrollEvent, ScrollHandle, ShapedLine, SharedString, Size, Stateful,
    StatefulInteractiveElement, StrikethroughStyle, Style, Styled, StyledImage, Subscription,
    TextRun, UnderlineStyle, Window, div, img, point, px, relative, size,
};

use crate::canvas::RcCanvasElement;
use crate::decoder::decode_document;
use crate::expr::pack_argb;
use crate::model::*;
use crate::runtime::wrap_ahem_text;
use crate::state::{
    RcDocumentState, RcFrameSnapshot, RcHitFrame, RcHitKind, RcHitNode, RcLaidOutComponent,
    RcVisibility, argb_to_hsla, argb_with_alpha,
};
use crate::wire::{FloatWord, click_type, dim_type, positioning, visibility};
use rc_player_core::layout::{COMPOSITIONAL_MEASURE, LayoutMemory, layout_document};
use rc_player_core::state::{RcAnimParams, RcPresentation};

#[path = "view_v5.rs"]
mod v5;

#[derive(Debug, Default)]
struct LongPressTracker {
    pressed_at: Option<Instant>,
    triggered: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum LongPressKey {
    Component(i32, usize),
    Anonymous(usize, usize),
}

#[derive(Default)]
struct ViewHandles {
    scroll: HashMap<i32, ScrollHandle>,
    long_press: HashMap<LongPressKey, Rc<RefCell<LongPressTracker>>>,
}

/// Stateful GPUI view observing an [`Entity<RcDocumentState>`] and rendering it into GPUI elements.
pub struct RcPlayerView {
    state: Entity<RcDocumentState>,
    interactive_3d: bool,
    drag_anchor: Option<Point<Pixels>>,
    /// Active native pointer press `(doc_x, doc_y, timestamp)` for touch expressions and drags.
    pointer_touch: Option<(f32, f32, Instant)>,
    handles: ViewHandles,
    last_doc_ptr: usize,
    conformance_mode: bool,
    /// State the compositional measure engine keeps between frames.
    layout_memory: LayoutMemory,
    _subscription: Subscription,
}

impl RcPlayerView {
    pub fn new(state: Entity<RcDocumentState>, cx: &mut Context<Self>) -> Self {
        let subscription = cx.observe(&state, |_this, _entity, cx| {
            cx.notify();
        });
        Self {
            state,
            interactive_3d: false,
            drag_anchor: None,
            pointer_touch: None,
            handles: ViewHandles::default(),
            last_doc_ptr: 0,
            conformance_mode: false,
            layout_memory: LayoutMemory::default(),
            _subscription: subscription,
        }
    }

    /// Enables GPUI mouse-drag orbit and scroll-wheel zoom when the document contains 3D ops.
    pub fn with_interactive_3d(mut self, enabled: bool) -> Self {
        self.interactive_3d = enabled;
        self
    }

    /// Disables automatic `window.on_next_frame` animation ticks so conformance steps drive time
    /// deterministically.
    pub fn with_conformance_mode(mut self, enabled: bool) -> Self {
        self.conformance_mode = enabled;
        self
    }

    pub fn state(&self) -> &Entity<RcDocumentState> {
        &self.state
    }

    pub fn scroll_handle(&mut self, component_id: i32) -> ScrollHandle {
        self.handles.scroll.entry(component_id).or_default().clone()
    }
}

impl Render for RcPlayerView {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        #[allow(clippy::arc_with_non_send_sync)]
        let snap = Arc::new(self.state.read(cx).evaluate_snapshot());

        let doc_ptr = Arc::as_ptr(&snap.doc) as usize;
        if self.last_doc_ptr != doc_ptr {
            self.last_doc_ptr = doc_ptr;
            self.handles.long_press.clear();
            self.layout_memory = LayoutMemory::default();
        }

        // Vsync-aligned frame scheduling only when the document references moving system variables
        // or active animations; static documents and deterministic conformance runs use zero idle CPU.
        let needs_next_frame = !self.conformance_mode
            && (snap.doc.uses_moving_system_vars || snap.runtime.borrow().has_active_animations);
        if needs_next_frame {
            let state = self.state.clone();
            window.on_next_frame(move |_window, cx| {
                state.update(cx, |s, cx| s.tick_animation(cx));
            });
        }

        let (w, h) = if self.conformance_mode {
            (snap.viewport_width.max(1.0), snap.viewport_height.max(1.0))
        } else {
            self.state.read(cx).logical_size()
        };

        let mut id_counter = 0usize;
        let root_el = if snap.doc.header.measure_version >= COMPOSITIONAL_MEASURE {
            let prepass = v5::prepass(&snap.doc.root, &snap);
            let mut host = v5::GpuiLayoutHost {
                snap: &snap,
                window,
                prepass: &prepass,
                autosize: HashMap::new(),
            };
            let layout = layout_document(&snap.doc.root, w, h, &mut host, &mut self.layout_memory);
            let autosize = host.autosize;
            let v5_cx = v5::V5Context {
                snap: &snap,
                state: &self.state,
                layout: &layout,
                prepass: &prepass,
                autosize: &autosize,
            };
            v5::render_root(&v5_cx, &mut self.handles, &mut id_counter)
        } else {
            render_node(
                &snap.doc.root,
                &snap,
                &self.state,
                &mut self.handles,
                &mut id_counter,
                ParentAxis::None,
                RcVisibility::Visible,
                true,
                false,
            )
        };
        let use_3d_controls = self.interactive_3d && snap.doc.has_3d;
        let mut viewport = div()
            .id("rc-player-viewport")
            .relative()
            .overflow_hidden()
            .w(px(w))
            .h(px(h))
            .flex()
            .flex_col()
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(move |this, ev: &MouseDownEvent, _window, cx| {
                    let (dx, dy) = this
                        .state
                        .read(cx)
                        .window_point_to_doc(f32::from(ev.position.x), f32::from(ev.position.y));
                    let touch_handled = this
                        .state
                        .update(cx, |s, cx| s.handle_native_touch_down(dx, dy, cx));
                    if use_3d_controls && !touch_handled {
                        this.drag_anchor = Some(ev.position);
                        this.pointer_touch = None;
                    } else {
                        this.drag_anchor = None;
                        this.pointer_touch = Some((dx, dy, Instant::now()));
                    }
                }),
            )
            .on_mouse_move(cx.listener(|this, ev: &MouseMoveEvent, _window, cx| {
                if let Some(prev) = this.drag_anchor {
                    let dx = f32::from(ev.position.x - prev.x);
                    let dy = f32::from(ev.position.y - prev.y);
                    this.drag_anchor = Some(ev.position);
                    this.state
                        .update(cx, |s, cx| s.orbit_by(dx * 0.01, dy * 0.01, cx));
                } else if let Some((prev_x, prev_y, prev_t)) = this.pointer_touch {
                    let (dx, dy) = this
                        .state
                        .read(cx)
                        .window_point_to_doc(f32::from(ev.position.x), f32::from(ev.position.y));
                    let now = Instant::now();
                    let dt = now.duration_since(prev_t).as_secs_f32().max(1e-3);
                    let vx = (dx - prev_x) / dt;
                    let vy = (dy - prev_y) / dt;
                    this.pointer_touch = Some((dx, dy, now));
                    this.state.update(cx, |s, cx| {
                        s.handle_native_touch_drag(dx, dy, vx, vy, cx);
                    });
                }
            }))
            .on_mouse_up(
                MouseButton::Left,
                cx.listener(|this, ev: &MouseUpEvent, _window, cx| {
                    this.drag_anchor = None;
                    let (dx, dy) = this
                        .state
                        .read(cx)
                        .window_point_to_doc(f32::from(ev.position.x), f32::from(ev.position.y));
                    let (vx, vy) = if let Some((prev_x, prev_y, prev_t)) = this.pointer_touch.take()
                    {
                        let dt = Instant::now()
                            .duration_since(prev_t)
                            .as_secs_f32()
                            .max(1e-3);
                        ((dx - prev_x) / dt, (dy - prev_y) / dt)
                    } else {
                        (0.0, 0.0)
                    };
                    this.state.update(cx, |s, cx| {
                        s.handle_native_touch_up(dx, dy, vx, vy, cx);
                    });
                }),
            );

        if use_3d_controls {
            viewport = viewport.cursor_grab().on_scroll(cx.listener(
                |this, ev: &ScrollEvent, _window, cx| {
                    let delta_y = match ev.delta {
                        ScrollDelta::Lines(p) => p.y * 16.0,
                        ScrollDelta::Pixels(p) => f32::from(p.y),
                    };
                    if delta_y.abs() > 0.01 {
                        let factor = (1.0 + delta_y * 0.0025).clamp(0.75, 1.35);
                        this.state.update(cx, |s, cx| s.zoom_by(factor, cx));
                    }
                },
            ));
        }

        viewport.child(root_el)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ParentAxis {
    None,
    Row,
    Column,
    CollapsibleRow,
    CollapsibleColumn,
    BoxOverlay,
}

fn next_id(prefix: &'static str, component_id: i32, counter: &mut usize) -> ElementId {
    let idx = *counter;
    *counter += 1;
    let combined = ((idx as u64) << 32) | ((component_id as u32) as u64);
    ElementId::NamedInteger(prefix.into(), combined)
}

// ---------------------------------------------------------------------------
// Custom GPUI Element: Component Layout Tracker (tree probe + ComponentValue)
// ---------------------------------------------------------------------------

struct RcTrackedComponentMeta {
    component_id: i32,
    kind: &'static str,
    is_root: bool,
    visibility: RcVisibility,
    content_inset_x: f32,
    content_inset_y: f32,
    offset_x: f32,
    offset_y: f32,
    scroll_x: f32,
    scroll_y: f32,
    scroll_axis: Option<i32>,
    scroll_var_id: Option<i32>,
    /// `(initial_delay_ms, velocity_px_per_sec)` when a `Marquee` modifier is attached.
    marquee: Option<(f32, f32)>,
    anim_enabled: bool,
    anim_duration_ms: f32,
    anim_easing: i32,
    click_actions: Vec<RcAction>,
    long_click_actions: Vec<RcAction>,
    double_click_actions: Vec<RcAction>,
    touch_down_actions: Vec<RcAction>,
    touch_up_actions: Vec<RcAction>,
    touch_cancel_actions: Vec<RcAction>,
    layout_computes: Vec<RcLayoutCompute>,
    /// Geometry from the compositional measure engine (document units), when it laid the node out.
    v5: Option<V5Geometry>,
    /// Hit-test data from the compositional measure engine (document units, component-local).
    v5_hit: Option<V5Hit>,
    /// Measure version 5 `ComponentAnimation` inputs, when the engine laid the node out.
    v5_anim: Option<V5Anim>,
}

/// What a measure version 5 component's `ComponentAnimation` is driven with.
#[derive(Clone, Copy, Debug)]
struct V5Anim {
    params: RcAnimParams,
    /// The visibility the engine laid the component out with.
    measured: i32,
    /// The component's own scheduled visibility.
    scheduled: i32,
    /// Whether an ancestor is invisible.
    inherited_invisible: bool,
}

/// A component's `zIndex` and interactive modifier frames, relative to its own origin.
#[derive(Clone, Debug, Default)]
struct V5Hit {
    z_index: Option<f32>,
    frames: Vec<RcHitFrame>,
}

/// A component's measured geometry in document units, relative to its parent's content box.
#[derive(Clone, Copy, Debug, Default)]
struct V5Geometry {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    content_w: f32,
    content_h: f32,
    scroll_max: f32,
    /// Content origin inside the box (padding and alignment).
    content_x: f32,
    content_y: f32,
    /// Live shift of the content: every `offset`, minus the scroll position.
    shift_x: f32,
    shift_y: f32,
}

struct RcTrackedComponent {
    meta: RcTrackedComponentMeta,
    snap: Arc<RcFrameSnapshot>,
    child: AnyElement,
}

impl Element for RcTrackedComponent {
    type RequestLayoutState = ();
    type PrepaintState = ();

    fn id(&self) -> Option<ElementId> {
        None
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
        let layout_id = self.child.request_layout(window, cx);
        (layout_id, ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let scale = self.snap.unit_scale;
        let bx = f32::from(bounds.origin.x) / scale;
        let by = f32::from(bounds.origin.y) / scale;
        let bw = f32::from(bounds.size.width) / scale;
        let bh = f32::from(bounds.size.height) / scale;
        let v5 = self.meta.v5;
        let (bw, bh) = v5.map(|g| (g.w, g.h)).unwrap_or((bw, bh));

        let (frozen, anim_secs) = {
            let rt = self.snap.runtime.borrow();
            (rt.freeze_simulation, rt.frame_anim_secs)
        };
        let (local_x, local_y, root_x, root_y, depth, recorded_len_before, cv_w, cv_h) = {
            let mut tracker = self.snap.layout_tracker.borrow_mut();
            if self.meta.is_root && tracker.root_origin.is_none() {
                tracker.root_origin = Some((bx, by));
            }
            let root_o = tracker.root_origin.unwrap_or((bx, by));
            let ((px, py), depth) = tracker.current_parent();
            let (lx, ly) = match v5 {
                Some(g) => (g.x, g.y),
                None => (bx - px - self.meta.offset_x, by - py - self.meta.offset_y),
            };
            let animate = !frozen
                && !self.meta.visibility.is_gone()
                && (self.meta.is_root || self.meta.component_id != 0);
            let mut presentation: Option<RcPresentation> = None;
            let (rep_x, rep_y, rep_w, rep_h) = if let (Some(anim), true) = (
                self.meta.v5_anim,
                self.meta.is_root || self.meta.component_id != 0,
            ) {
                // `ComponentAnimation`: geometry and visibility the engine laid out, presented
                // through its tracks.
                let mut rt = self.snap.runtime.borrow_mut();
                let shown = if frozen {
                    // A frozen redraw (e.g. the white-backdrop raster pass) shows the frame the
                    // live pass presented instead of jumping to the destination.
                    rt.last_presentation(self.meta.component_id)
                } else {
                    Some(rt.apply_component_layout(
                        self.meta.component_id,
                        Some([lx, ly, bw, bh]),
                        anim.measured,
                        anim.scheduled,
                        &anim.params,
                    ))
                };
                presentation = shown;
                let [ax, ay, aw, ah] = shown.map_or([lx, ly, bw, bh], |p| p.bounds);
                (ax, ay, aw, ah)
            } else if animate {
                let mut rt = self.snap.runtime.borrow_mut();
                let [ax, ay, aw, ah] = rt.step_layout_anim(
                    self.meta.component_id,
                    [lx, ly, bw, bh],
                    self.snap.animations_enabled && self.meta.anim_enabled,
                    self.meta.anim_duration_ms,
                    self.meta.anim_easing,
                );
                (ax, ay, aw, ah)
            } else {
                (lx, ly, bw, bh)
            };
            // `mVisibility` stays visible while an exit plays, for the component and for the
            // components inside it. `StateLayout` sets its panes' visibility itself, even while
            // the outgoing pane is still laid out for the transition.
            let reported_vis = match (self.meta.v5_anim, presentation) {
                (Some(_), Some(_)) if tracker.ancestor_invisible() => RcVisibility::Invisible,
                (Some(a), Some(p)) if a.params.presence => RcVisibility::from_int(p.visibility),
                (Some(a), Some(_)) if !a.inherited_invisible => self.meta.visibility,
                (Some(_), Some(_)) => RcVisibility::Visible,
                _ => self.meta.visibility,
            };

            // Measure version 5 positions come from the engine (through the animation track), not
            // GPUI's pixel-snapped bounds, so half-pixel layouts report what AndroidX reports.
            let (rx, ry) = match v5 {
                Some(_) if self.meta.is_root => (0.0, 0.0),
                Some(_) => {
                    let (ox, oy) = tracker.exact_origin();
                    (ox + rep_x, oy + rep_y)
                }
                None => (
                    bx - root_o.0 - self.meta.offset_x,
                    by - root_o.1 - self.meta.offset_y,
                ),
            };
            // The view paints the layout box (the presented box is published, not drawn), so
            // hit-testing follows the layout chain to stay where the component is drawn.
            let (hx, hy) = match v5 {
                Some(_) if self.meta.is_root => (0.0, 0.0),
                Some(g) => {
                    let (ox, oy) = tracker.layout_origin();
                    (ox + g.x, oy + g.y)
                }
                None => (rx, ry),
            };
            if let Some(g) = v5 {
                let (sx, sy) = (g.content_x + g.shift_x, g.content_y + g.shift_y);
                tracker.push_exact((rx + sx, ry + sy), (hx + sx, hy + sy));
            }

            let mut scroll_x = self.meta.scroll_x;
            let scroll_y = self.meta.scroll_y;
            if let Some((initial_delay_ms, velocity)) = self.meta.marquee
                && bw > 0.0
                && velocity > 0.0
            {
                let dt = anim_secs - (initial_delay_ms / 1000.0);
                let period = bw / velocity;
                if dt >= 0.0 && period > 0.0 {
                    scroll_x =
                        -(bw * 0.5) * (1.0 + (2.0 * std::f32::consts::PI * dt / period).sin());
                }
            }

            let len_before = tracker.components.len();
            if !frozen && (self.meta.is_root || self.meta.component_id != 0) {
                tracker.record(RcLaidOutComponent {
                    id: self.meta.component_id,
                    kind: self.meta.kind,
                    depth,
                    x: rep_x,
                    y: rep_y,
                    width: rep_w,
                    height: rep_h,
                    root_x: rx,
                    root_y: ry,
                    hit_box: if v5.is_some() {
                        [hx, hy, bw, bh]
                    } else {
                        [rx, ry, rep_w, rep_h]
                    },
                    visibility: reported_vis,
                    scroll_x,
                    scroll_y,
                    scroll_axis: self.meta.scroll_axis,
                    scroll_max: 0.0,
                    scroll_var_id: self.meta.scroll_var_id,
                    click_actions: self.meta.click_actions.clone(),
                    long_click_actions: self.meta.long_click_actions.clone(),
                    double_click_actions: self.meta.double_click_actions.clone(),
                    touch_down_actions: self.meta.touch_down_actions.clone(),
                    touch_up_actions: self.meta.touch_up_actions.clone(),
                    touch_cancel_actions: self.meta.touch_cancel_actions.clone(),
                });
            }

            // Children are measured relative to parent content origin (padding inset only).
            let child_origin_x = bx + self.meta.content_inset_x;
            let child_origin_y = by + self.meta.content_inset_y;
            let next_depth = if self.meta.is_root || self.meta.component_id != 0 {
                depth + 1
            } else {
                depth
            };
            let presents_invisible = if presentation.is_some() {
                reported_vis == RcVisibility::Invisible
            } else {
                tracker.ancestor_invisible() || self.meta.visibility == RcVisibility::Invisible
            };
            tracker.push_parent_presenting(
                (child_origin_x, child_origin_y),
                next_depth,
                presents_invisible,
            );
            if let Some(hit) = &self.meta.v5_hit {
                tracker.push_hit(RcHitNode {
                    parent: None,
                    x: hx,
                    y: hy,
                    w: bw,
                    h: bh,
                    visible: self.meta.visibility == RcVisibility::Visible,
                    z_index: hit.z_index,
                    frames: hit
                        .frames
                        .iter()
                        .map(|f| RcHitFrame {
                            x: f.x + hx,
                            y: f.y + hy,
                            ..f.clone()
                        })
                        .collect(),
                });
            }
            if !frozen && let Some(p) = presentation {
                let mut rt = self.snap.runtime.borrow_mut();
                rt.set_component_root(self.meta.component_id, (rx, ry));
                // `ComponentAnimation.paintPresented` runs a `CUSTOM` visibility function.
                if let Some((fn_id, progress)) = p.custom {
                    rt.load_custom_animation_args(
                        &self.snap.doc,
                        fn_id,
                        progress,
                        p.bounds,
                        self.meta.component_id,
                    );
                }
            }
            // `tickAnimationsCompositional` publishes the presented geometry.
            let (cv_x, cv_y, cv_w, cv_h) = if v5.is_some() {
                (rep_x, rep_y, rep_w, rep_h)
            } else {
                (lx, ly, bw, bh)
            };
            (cv_x, cv_y, rx, ry, depth, len_before, cv_w, cv_h)
        };

        // Publish exact Taffy-computed ComponentValue slots (including distinct LOCAL_X/Y vs ROOT_X/Y).
        if !self.snap.doc.component_values.is_empty() {
            let mut rt = self.snap.runtime.borrow_mut();
            let mut updated = false;
            for cv in &self.snap.doc.component_values {
                if cv.component_id == self.meta.component_id {
                    let val = match cv.value_type {
                        0 => cv_w,
                        1 => cv_h,
                        2 => local_x,
                        3 => local_y,
                        4 => root_x,
                        5 => root_y,
                        6 => match v5 {
                            Some(g) => g.content_w,
                            None => (bw - self.meta.content_inset_x * 2.0).max(0.0),
                        },
                        7 => match v5 {
                            Some(g) => g.content_h,
                            None => (bh - self.meta.content_inset_y * 2.0).max(0.0),
                        },
                        _ => bw,
                    };
                    rt.floats.insert(cv.value_id, val);
                    updated = true;
                }
            }
            if updated {
                let mut tf = -1;
                for op in &self.snap.doc.eval_ops {
                    if matches!(op, RcEvalOp::FloatExpr(_) | RcEvalOp::ColorExpr(_)) {
                        rt.execute_eval_op(
                            op,
                            &self.snap.doc,
                            self.snap.theme,
                            &mut tf,
                            self.snap.animations_enabled,
                            0,
                        );
                    }
                }
            }
        }

        // Execute any attached `LayoutCompute` ops with the resolved bounds written into `bounds_id`.
        if !self.meta.layout_computes.is_empty() {
            let mut rt = self.snap.runtime.borrow_mut();
            for lc in &self.meta.layout_computes {
                if lc.bounds_id != 0 {
                    let arr = vec![local_x, local_y, bw, bh];
                    rt.dynamic_float_lists.insert(lc.bounds_id, arr.clone());
                    rt.float_arrays.insert(lc.bounds_id, arr);
                }
                let mut tf = -1;
                for op in &lc.ops {
                    rt.execute_eval_op(
                        op,
                        &self.snap.doc,
                        self.snap.theme,
                        &mut tf,
                        self.snap.animations_enabled,
                        0,
                    );
                }
            }
        }

        self.child.prepaint(window, cx);
        {
            let mut tracker = self.snap.layout_tracker.borrow_mut();
            if !frozen && let Some(axis) = self.meta.scroll_axis {
                let child_depth = depth + 1;
                let mut extent = 0.0f32;
                for c in tracker.components.iter().skip(recorded_len_before + 1) {
                    if c.depth == child_depth && !c.visibility.is_gone() {
                        let edge = if axis == 0 {
                            c.y + c.height
                        } else {
                            c.x + c.width
                        };
                        extent = extent.max(edge);
                    }
                }
                let viewport_axis = if axis == 0 { bh } else { bw };
                let max_scroll = match v5 {
                    Some(g) => g.scroll_max,
                    None => (extent - viewport_axis).max(0.0),
                };
                if let Some(me) = tracker
                    .components
                    .iter_mut()
                    .find(|c| c.id == self.meta.component_id)
                {
                    me.scroll_max = max_scroll;
                }
            }
            tracker.pop_parent();
            if self.meta.v5_hit.is_some() {
                tracker.pop_hit();
            }
            if v5.is_some() {
                tracker.pop_exact();
            }
        }
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        _prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        self.child.paint(window, cx);
    }
}

/// Zero-size GPUI marker element that records a `GONE` component (and its descendants) into
/// `RcLayoutTracker` without emitting any visible pixels or taking layout space.
struct RcGoneMarker {
    entries: Vec<(i32, &'static str, usize)>,
    snap: Arc<RcFrameSnapshot>,
    /// Measure version 5: the top component's animation parameters and scheduled visibility. Its
    /// parent laid it out GONE; the components inside it were not laid out.
    v5_top: Option<(RcAnimParams, i32)>,
    /// Per entry: a `StateLayout` shared element shown through the `StateLayout` rather than its
    /// GONE pane.
    shared: Vec<Option<SharedReport>>,
}

/// A `StateLayout` shared element outside the active pane: its visibility follows the
/// `StateLayout` (`getEffectiveVisibilityParent`), and while the transition runs it is laid out
/// at the active element's box.
#[derive(Clone, Copy, Debug)]
struct SharedReport {
    drive: Option<([f32; 4], RcAnimParams)>,
    /// A component of the previous pane without a shared element in the new one: laid out GONE
    /// so it plays its exit (`markExitingComponentsCompositional`).
    exit: Option<RcAnimParams>,
}

impl Element for RcGoneMarker {
    type RequestLayoutState = ();
    type PrepaintState = ();

    fn id(&self) -> Option<ElementId> {
        None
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
        let mut style = Style::default();
        style.size.width = px(0.0).into();
        style.size.height = px(0.0).into();
        (window.request_layout(style, [], cx), ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        _window: &mut Window,
        _cx: &mut App,
    ) -> Self::PrepaintState {
        if self.snap.runtime.borrow().freeze_simulation {
            return;
        }
        // Measure version 5: the top component's layout is applied GONE (an exit may keep it
        // showing), and the components inside it only advance their running tracks.
        let shown: Vec<Option<RcPresentation>> = {
            let mut rt = self.snap.runtime.borrow_mut();
            self.entries
                .iter()
                .enumerate()
                .map(|(i, &(id, _, _))| match self.v5_top {
                    _ if self.shared.get(i).copied().flatten().is_some() => {
                        let report = self.shared[i].expect("checked above");
                        match (report.drive, report.exit) {
                            (Some((target, params)), _) => Some(rt.apply_component_layout(
                                id,
                                Some(target),
                                rc_player_core::layout::vis::VISIBLE,
                                rc_player_core::layout::vis::VISIBLE,
                                &params,
                            )),
                            (None, Some(params)) => Some(rt.apply_component_layout(
                                id,
                                None,
                                rc_player_core::layout::vis::GONE,
                                rc_player_core::layout::vis::GONE,
                                &params,
                            )),
                            (None, None) => rt
                                .tick_component_animation(id)
                                .or_else(|| rt.last_presentation(id)),
                        }
                    }
                    Some((params, scheduled)) if i == 0 => {
                        Some(rt.apply_component_layout(id, None, 0, scheduled, &params))
                    }
                    Some(_) => rt.tick_component_animation(id),
                    None => None,
                })
                .collect()
        };
        let exiting = shown
            .first()
            .copied()
            .flatten()
            .filter(|p| !rc_player_core::layout::vis::is_gone(p.visibility));
        let tops: Vec<Option<(f32, f32)>> = {
            let rt = self.snap.runtime.borrow();
            self.entries
                .iter()
                .map(|&(id, _, _)| rt.component_root(id))
                .collect()
        };
        let mut tracker = self.snap.layout_tracker.borrow_mut();
        let ((_, _), base_depth) = tracker.current_parent();
        let (ox, oy) = tracker.exact_origin();
        let mut roots: Vec<(f32, f32)> = Vec::with_capacity(self.entries.len());
        for (i, &(id, kind, rel_depth)) in self.entries.iter().enumerate() {
            // An exiting component keeps showing its presented box, and the components inside it
            // the boxes they last showed.
            let report = self.shared.get(i).copied().flatten();
            let is_shared = report.is_some_and(|r| r.exit.is_none());
            let live = if report.is_some_and(|r| r.exit.is_some()) {
                // An exiting component shows its exit box while the fade plays.
                shown[i].filter(|p| !rc_player_core::layout::vis::is_gone(p.visibility))
            } else if is_shared {
                // A shared element shows through the `StateLayout`, whatever its pane does.
                Some(shown[i].unwrap_or(RcPresentation {
                    bounds: [0.0; 4],
                    visibility: rc_player_core::layout::vis::VISIBLE,
                    alpha: 1.0,
                    custom: None,
                }))
            } else {
                exiting
                    .and(shown[i])
                    .filter(|p| !rc_player_core::layout::vis::is_gone(p.visibility))
            };
            let (x, y, width, height, root, visibility) = match live {
                Some(p) if is_shared => {
                    let [bx, by, bw, bh] = p.bounds;
                    let root = nested_root(&self.entries, &roots, i, (ox, oy), p.bounds);
                    (bx, by, bw, bh, root, RcVisibility::Visible)
                }
                Some(p) if report.is_some() => {
                    let [bx, by, bw, bh] = p.bounds;
                    let root = tops[i].unwrap_or((ox + bx, oy + by));
                    (bx, by, bw, bh, root, RcVisibility::from_int(p.visibility))
                }
                Some(p) => {
                    let [bx, by, bw, bh] = p.bounds;
                    let root = if i == 0 {
                        (ox + bx, oy + by)
                    } else {
                        tops[i].unwrap_or((bx, by))
                    };
                    (bx, by, bw, bh, root, RcVisibility::from_int(p.visibility))
                }
                None => (0.0, 0.0, 0.0, 0.0, (0.0, 0.0), RcVisibility::Gone),
            };
            roots.push(if visibility.is_gone() {
                tops[i].unwrap_or((ox, oy))
            } else {
                root
            });
            tracker.record(RcLaidOutComponent {
                id,
                kind,
                depth: base_depth + rel_depth,
                x,
                y,
                width,
                height,
                root_x: root.0,
                root_y: root.1,
                hit_box: [0.0; 4],
                visibility,
                scroll_x: 0.0,
                scroll_y: 0.0,
                scroll_axis: None,
                scroll_max: 0.0,
                scroll_var_id: None,
                click_actions: Vec::new(),
                long_click_actions: Vec::new(),
                double_click_actions: Vec::new(),
                touch_down_actions: Vec::new(),
                touch_up_actions: Vec::new(),
                touch_cancel_actions: Vec::new(),
            });
        }
        drop(tracker);
        if let (Some(p), Some(&(id, _, _))) = (exiting, self.entries.first())
            && let Some((fn_id, progress)) = p.custom
        {
            self.snap.runtime.borrow_mut().load_custom_animation_args(
                &self.snap.doc,
                fn_id,
                progress,
                p.bounds,
                id,
            );
        }
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        _prepaint: &mut Self::PrepaintState,
        _window: &mut Window,
        _cx: &mut App,
    ) {
    }
}

/// The root position of gone-marker entry `i` shown at `bounds` (relative to its parent): its
/// parent entry's root (`roots`, for the entries before it) plus its box, or `origin` plus its box
/// for a top entry.
fn nested_root(
    entries: &[(i32, &'static str, usize)],
    roots: &[(f32, f32)],
    i: usize,
    origin: (f32, f32),
    bounds: [f32; 4],
) -> (f32, f32) {
    let depth = entries[i].2;
    let parent = (0..i).rev().find(|&j| entries[j].2 + 1 == depth);
    let (px, py) = parent.and_then(|j| roots.get(j).copied()).unwrap_or(origin);
    (px + bounds[0], py + bounds[1])
}

fn collect_subtree_ids(node: &RcNode, rel_depth: usize, out: &mut Vec<(i32, &'static str, usize)>) {
    if node.component_id != 0 {
        out.push((node.component_id, node.androidx_kind(), rel_depth));
    }
    let next = if node.component_id != 0 {
        rel_depth + 1
    } else {
        rel_depth
    };
    for child in flattened_children(node) {
        collect_subtree_ids(child, next, out);
    }
}

fn record_gone_subtree_now(node: &RcNode, snap: &RcFrameSnapshot) {
    let mut entries = Vec::new();
    collect_subtree_ids(node, 0, &mut entries);
    record_gone_entries_now(&entries, None, snap);
}

/// Records `entries` (from [`collect_subtree_ids`]) as `GONE` under the current tracker parent.
/// `top_size` is the measured `(width, height)` in document units to report for the subtree's
/// top component (rel depth 0); everything else is recorded zero-sized at the origin.
fn record_gone_entries_now(
    entries: &[(i32, &'static str, usize)],
    top_size: Option<(f32, f32)>,
    snap: &RcFrameSnapshot,
) {
    if snap.runtime.borrow().freeze_simulation {
        return;
    }
    let mut tracker = snap.layout_tracker.borrow_mut();
    let (_, base_depth) = tracker.current_parent();
    for &(id, kind, rel_depth) in entries {
        let (width, height) = if rel_depth == 0 {
            top_size.unwrap_or((0.0, 0.0))
        } else {
            (0.0, 0.0)
        };
        tracker.record(RcLaidOutComponent {
            id,
            kind,
            depth: base_depth + rel_depth,
            x: 0.0,
            y: 0.0,
            width,
            height,
            root_x: 0.0,
            root_y: 0.0,
            hit_box: [0.0; 4],
            visibility: RcVisibility::Gone,
            scroll_x: 0.0,
            scroll_y: 0.0,
            scroll_axis: None,
            scroll_max: 0.0,
            scroll_var_id: None,
            click_actions: Vec::new(),
            long_click_actions: Vec::new(),
            double_click_actions: Vec::new(),
            touch_down_actions: Vec::new(),
            touch_up_actions: Vec::new(),
            touch_cancel_actions: Vec::new(),
        });
    }
}

// ---------------------------------------------------------------------------
// Custom GPUI Element: Wrapping Multi-Child BoxLayout (ZStack)
// ---------------------------------------------------------------------------

/// Custom GPUI [`Element`] implementing Compose `Box` semantics: measures EVERY child and wraps
/// to `(max_width, max_height)` when unconstrained, then overlays all children aligned by
/// `(h_pos, v_pos)`.
struct RcBoxElement {
    style: Style,
    h_pos: i32,
    v_pos: i32,
    bg_overlay: Option<AnyElement>,
    children: Rc<RefCell<Vec<AnyElement>>>,
}

impl Element for RcBoxElement {
    type RequestLayoutState = ();
    type PrepaintState = ();

    fn id(&self) -> Option<ElementId> {
        None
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
        let mut style = self.style.clone();
        if style.size.width == Length::Auto || style.size.height == Length::Auto {
            let mut max_w = px(0.0);
            let mut max_h = px(0.0);
            let avail = Size {
                width: AvailableSpace::MaxContent,
                height: AvailableSpace::MaxContent,
            };
            for child in self.children.borrow_mut().iter_mut() {
                let s = child.layout_as_root(avail, window, cx);
                max_w = max_w.max(s.width);
                max_h = max_h.max(s.height);
            }
            if style.size.width == Length::Auto {
                style.size.width = max_w.into();
            }
            if style.size.height == Length::Auto {
                style.size.height = max_h.into();
            }
        }
        let layout_id = window.request_layout(style, [], cx);
        (layout_id, ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let avail = Size {
            width: AvailableSpace::Definite(bounds.size.width),
            height: AvailableSpace::Definite(bounds.size.height),
        };
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.layout_as_root(avail, window, cx);
            bg.prepaint_at(bounds.origin, window, cx);
        }
        for child in self.children.borrow_mut().iter_mut() {
            let cs = child.layout_as_root(avail, window, cx);
            let dx = align_offset(bounds.size.width, cs.width, self.h_pos);
            let dy = align_offset(bounds.size.height, cs.height, self.v_pos);
            child.prepaint_at(
                point(bounds.origin.x + dx, bounds.origin.y + dy),
                window,
                cx,
            );
        }
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        _prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.paint(window, cx);
        }
        for child in self.children.borrow_mut().iter_mut() {
            child.paint(window, cx);
        }
    }
}

// ---------------------------------------------------------------------------
// Custom GPUI Element: FitBoxLayout (picks first child that fits)
// ---------------------------------------------------------------------------

struct RcFitBoxElement {
    component_id: i32,
    style: Style,
    h_pos: i32,
    v_pos: i32,
    bg_overlay: Option<AnyElement>,
    children: Rc<RefCell<Vec<(AnyElement, RcNode)>>>,
    snap: Arc<RcFrameSnapshot>,
}

impl Element for RcFitBoxElement {
    type RequestLayoutState = ();
    type PrepaintState = Option<usize>;

    fn id(&self) -> Option<ElementId> {
        None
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
        let mut style = self.style.clone();
        if style.size.width == Length::Auto || style.size.height == Length::Auto {
            let mut chosen = size(px(0.0), px(0.0));
            if let Some((first, _)) = self.children.borrow_mut().first_mut() {
                chosen = first.layout_as_root(
                    Size {
                        width: AvailableSpace::MaxContent,
                        height: AvailableSpace::MaxContent,
                    },
                    window,
                    cx,
                );
            }
            if style.size.width == Length::Auto {
                style.size.width = chosen.width.into();
            }
            if style.size.height == Length::Auto {
                style.size.height = chosen.height.into();
            }
        }
        let layout_id = window.request_layout(style, [], cx);
        (layout_id, ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let box_avail = Size {
            width: AvailableSpace::Definite(bounds.size.width),
            height: AvailableSpace::Definite(bounds.size.height),
        };
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.layout_as_root(box_avail, window, cx);
            bg.prepaint_at(bounds.origin, window, cx);
        }
        let mut list = self.children.borrow_mut();
        if list.is_empty() {
            return None;
        }
        let mut chosen_idx: Option<usize> = None;
        let mut sizes = Vec::with_capacity(list.len());
        for (idx, (el, _)) in list.iter_mut().enumerate() {
            let s = el.layout_as_root(
                Size {
                    width: AvailableSpace::MaxContent,
                    height: AvailableSpace::MaxContent,
                },
                window,
                cx,
            );
            sizes.push(s);
            if chosen_idx.is_none()
                && s.width <= bounds.size.width + px(0.5)
                && s.height <= bounds.size.height + px(0.5)
            {
                chosen_idx = Some(idx);
            }
        }
        let frozen = self.snap.runtime.borrow().freeze_simulation;
        if chosen_idx.is_none() && !frozen {
            self.snap
                .layout_tracker
                .borrow_mut()
                .set_visibility(self.component_id, RcVisibility::Gone);
        }
        for (idx, (el, node)) in list.iter_mut().enumerate() {
            let s = sizes[idx];
            let dx = align_offset(bounds.size.width, s.width, self.h_pos);
            let dy = align_offset(bounds.size.height, s.height, self.v_pos);
            el.prepaint_at(
                point(bounds.origin.x + dx, bounds.origin.y + dy),
                window,
                cx,
            );
            if chosen_idx != Some(idx) && !frozen && node.component_id != 0 {
                self.snap
                    .layout_tracker
                    .borrow_mut()
                    .set_visibility(node.component_id, RcVisibility::Gone);
            }
        }
        chosen_idx
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        if prepaint.is_none() {
            return;
        }
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.paint(window, cx);
        }
        if let Some(idx) = *prepaint
            && let Some((el, _)) = self.children.borrow_mut().get_mut(idx)
        {
            el.paint(window, cx);
        }
    }
}

// ---------------------------------------------------------------------------
// Custom GPUI Element: CollapsibleRowLayout / CollapsibleColumnLayout
// ---------------------------------------------------------------------------

type RcCollapsibleChild = (AnyElement, f32, f32, RcNode);

struct RcCollapsibleElement {
    component_id: i32,
    collapsible: bool,
    style: Style,
    is_row: bool,
    h_pos: i32,
    v_pos: i32,
    gap: Pixels,
    bg_overlay: Option<AnyElement>,
    /// `(element, priority, weight, source_node)`
    children: Rc<RefCell<Vec<RcCollapsibleChild>>>,
    snap: Arc<RcFrameSnapshot>,
}

impl Element for RcCollapsibleElement {
    type RequestLayoutState = ();
    type PrepaintState = Vec<usize>;

    fn id(&self) -> Option<ElementId> {
        None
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
        let mut style = self.style.clone();
        if style.size.width == Length::Auto || style.size.height == Length::Auto {
            let mut total_main = px(0.0);
            let mut max_cross = px(0.0);
            let avail = Size {
                width: AvailableSpace::MaxContent,
                height: AvailableSpace::MaxContent,
            };
            for (k, (el, _, _, _)) in self.children.borrow_mut().iter_mut().enumerate() {
                let s = el.layout_as_root(avail, window, cx);
                if k > 0 {
                    total_main += self.gap;
                }
                if self.is_row {
                    total_main += s.width;
                    max_cross = max_cross.max(s.height);
                } else {
                    total_main += s.height;
                    max_cross = max_cross.max(s.width);
                }
            }
            let (nat_w, nat_h) = if self.is_row {
                (total_main, max_cross)
            } else {
                (max_cross, total_main)
            };
            if style.size.width == Length::Auto {
                style.size.width = nat_w.into();
            }
            if style.size.height == Length::Auto {
                style.size.height = nat_h.into();
            }
        }
        let layout_id = window.request_layout(style, [], cx);
        (layout_id, ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let box_avail = Size {
            width: AvailableSpace::Definite(bounds.size.width),
            height: AvailableSpace::Definite(bounds.size.height),
        };
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.layout_as_root(box_avail, window, cx);
            bg.prepaint_at(bounds.origin, window, cx);
        }
        let mut list = self.children.borrow_mut();
        let mut sizes = Vec::with_capacity(list.len());
        let mut prios = Vec::with_capacity(list.len());
        let mut weights = Vec::with_capacity(list.len());
        for (el, prio, weight, _) in list.iter_mut() {
            let s = if *weight > 0.0 {
                // Weighted children contribute 0 unweighted main-axis size during selection,
                // then receive their proportional share of remaining space below.
                let cross_avail = if self.is_row {
                    Size {
                        width: AvailableSpace::MinContent,
                        height: AvailableSpace::Definite(bounds.size.height),
                    }
                } else {
                    Size {
                        width: AvailableSpace::Definite(bounds.size.width),
                        height: AvailableSpace::MinContent,
                    }
                };
                let raw = el.layout_as_root(cross_avail, window, cx);
                if self.is_row {
                    size(px(0.0), raw.height)
                } else {
                    size(raw.width, px(0.0))
                }
            } else {
                el.layout_as_root(
                    Size {
                        width: AvailableSpace::MaxContent,
                        height: AvailableSpace::MaxContent,
                    },
                    window,
                    cx,
                )
            };
            sizes.push(s);
            prios.push(*prio);
            weights.push(*weight);
        }
        let main_bound = if self.is_row {
            bounds.size.width
        } else {
            bounds.size.height
        };
        let kept = if self.collapsible {
            select_collapsible_indices(&sizes, &prios, self.is_row, self.gap, Some(main_bound))
        } else {
            (0..list.len()).collect()
        };

        // Distribute remaining main-axis space across retained weighted children.
        // AndroidX non-collapsible RowLayout/ColumnLayout divides remaining space without
        // subtracting `spacedBy` gaps first, then adds gaps when placing children.
        let total_weight: f32 = kept.iter().map(|&idx| weights[idx].max(0.0)).sum();
        if total_weight > 0.0 {
            let mut used_unweighted = if self.collapsible {
                self.gap * (kept.len().saturating_sub(1) as f32)
            } else {
                px(0.0)
            };
            for &idx in &kept {
                if weights[idx] <= 0.0 {
                    used_unweighted += if self.is_row {
                        sizes[idx].width
                    } else {
                        sizes[idx].height
                    };
                }
            }
            let remaining = (main_bound - used_unweighted).max(px(0.0));
            for &idx in &kept {
                if weights[idx] > 0.0 {
                    let share = remaining * (weights[idx] / total_weight);
                    let w_avail = if self.is_row {
                        Size {
                            width: AvailableSpace::Definite(share),
                            height: AvailableSpace::Definite(bounds.size.height),
                        }
                    } else {
                        Size {
                            width: AvailableSpace::Definite(bounds.size.width),
                            height: AvailableSpace::Definite(share),
                        }
                    };
                    let measured = list[idx].0.layout_as_root(w_avail, window, cx);
                    sizes[idx] = if self.is_row {
                        size(share, measured.height)
                    } else {
                        size(measured.width, share)
                    };
                }
            }
        }

        // Collapse container itself to GONE when no visible child survives.
        if self.collapsible {
            let has_visible_kept = kept
                .iter()
                .any(|&idx| resolve_visibility(&list[idx].3, &self.snap) != visibility::GONE);
            let frozen = self.snap.runtime.borrow().freeze_simulation;
            if !has_visible_kept && !frozen {
                self.snap
                    .layout_tracker
                    .borrow_mut()
                    .set_visibility(self.component_id, RcVisibility::Gone);
            }
        }

        let mut total_main = px(0.0);
        for (k, &idx) in kept.iter().enumerate() {
            if k > 0 {
                total_main += self.gap;
            }
            total_main += if self.is_row {
                sizes[idx].width
            } else {
                sizes[idx].height
            };
        }
        let main_pos = if self.is_row { self.h_pos } else { self.v_pos };
        let cross_pos = if self.is_row { self.v_pos } else { self.h_pos };
        let mut cursor = align_offset(main_bound, total_main, main_pos);

        for (idx, (el, _, _, node)) in list.iter_mut().enumerate() {
            if kept.contains(&idx) {
                let s = sizes[idx];
                let (dx, dy) = if self.is_row {
                    let cy = align_offset(bounds.size.height, s.height, cross_pos);
                    let x = cursor;
                    cursor += s.width + self.gap;
                    (x, cy)
                } else {
                    let cx_off = align_offset(bounds.size.width, s.width, cross_pos);
                    let y = cursor;
                    cursor += s.height + self.gap;
                    (cx_off, y)
                };
                el.prepaint_at(
                    point(bounds.origin.x + dx, bounds.origin.y + dy),
                    window,
                    cx,
                );
            } else {
                record_gone_subtree_now(node, &self.snap);
            }
        }
        kept
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        if prepaint.is_empty() {
            return;
        }
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.paint(window, cx);
        }
        let mut list = self.children.borrow_mut();
        for &idx in prepaint.iter() {
            if let Some((el, _, _, _)) = list.get_mut(idx) {
                el.paint(window, cx);
            }
        }
    }
}

fn select_collapsible_indices(
    sizes: &[Size<Pixels>],
    priorities: &[f32],
    is_row: bool,
    gap: Pixels,
    max_main: Option<Pixels>,
) -> Vec<usize> {
    let mut order: Vec<usize> = (0..sizes.len()).collect();
    // Higher priority kept first; ties preserve original wire order.
    order.sort_by(|&a, &b| {
        priorities[b]
            .total_cmp(&priorities[a])
            .then_with(|| a.cmp(&b))
    });
    let mut kept = Vec::new();
    let mut used = px(0.0);
    for idx in order {
        let item_main = if is_row {
            sizes[idx].width
        } else {
            sizes[idx].height
        };
        let extra = if kept.is_empty() {
            item_main
        } else {
            item_main + gap
        };
        if let Some(limit) = max_main
            && used + extra > limit + px(0.5)
        {
            continue;
        }
        used += extra;
        kept.push(idx);
    }
    // Restore original wire order for placement.
    kept.sort_unstable();
    kept
}

// ---------------------------------------------------------------------------
// Custom GPUI Element: FlowLayout (row-wrapping without CSS align-content stretch)
// ---------------------------------------------------------------------------

struct RcFlowElement {
    style: Style,
    h_pos: i32,
    v_pos: i32,
    gap: Pixels,
    max_items: usize,
    max_lines: usize,
    bg_overlay: Option<AnyElement>,
    children: Rc<RefCell<Vec<AnyElement>>>,
    /// Per child, its component subtree (see [`collect_subtree_ids`]): a child past `max_lines`
    /// is not placed, and AndroidX reports it `GONE` at its measured size.
    child_subtrees: Vec<Vec<(i32, &'static str, usize)>>,
    snap: Arc<RcFrameSnapshot>,
}

impl Element for RcFlowElement {
    type RequestLayoutState = ();
    type PrepaintState = usize;

    fn id(&self) -> Option<ElementId> {
        None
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
        let mut style = self.style.clone();
        if style.size.width == Length::Auto || style.size.height == Length::Auto {
            let mut total_w = px(0.0);
            let mut max_h = px(0.0);
            let avail = Size {
                width: AvailableSpace::MaxContent,
                height: AvailableSpace::MaxContent,
            };
            for (k, child) in self.children.borrow_mut().iter_mut().enumerate() {
                let s = child.layout_as_root(avail, window, cx);
                if k > 0 {
                    total_w += self.gap;
                }
                total_w += s.width;
                max_h = max_h.max(s.height);
            }
            if style.size.width == Length::Auto {
                style.size.width = total_w.into();
            }
            if style.size.height == Length::Auto {
                style.size.height = max_h.into();
            }
        }
        let layout_id = window.request_layout(style, [], cx);
        (layout_id, ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let box_avail = Size {
            width: AvailableSpace::Definite(bounds.size.width),
            height: AvailableSpace::Definite(bounds.size.height),
        };
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.layout_as_root(box_avail, window, cx);
            bg.prepaint_at(bounds.origin, window, cx);
        }
        let mut list = self.children.borrow_mut();
        let mut sizes = Vec::with_capacity(list.len());
        for el in list.iter_mut() {
            let s = el.layout_as_root(
                Size {
                    width: AvailableSpace::MaxContent,
                    height: AvailableSpace::MaxContent,
                },
                window,
                cx,
            );
            sizes.push(s);
        }

        // Partition children into wrapped rows respecting container width, gap, max_items, and max_lines.
        let mut rows: Vec<Vec<usize>> = Vec::new();
        let mut cur_row: Vec<usize> = Vec::new();
        let mut cur_w = px(0.0);
        for (idx, s) in sizes.iter().enumerate() {
            let needed = if cur_row.is_empty() {
                s.width
            } else {
                cur_w + self.gap + s.width
            };
            let exceeds_width = !cur_row.is_empty() && needed > bounds.size.width + px(0.5);
            let exceeds_items = !cur_row.is_empty() && cur_row.len() >= self.max_items;
            if exceeds_width || exceeds_items {
                rows.push(std::mem::take(&mut cur_row));
                if rows.len() >= self.max_lines {
                    break;
                }
                cur_w = s.width;
                cur_row.push(idx);
            } else {
                cur_w = needed;
                cur_row.push(idx);
            }
        }
        if !cur_row.is_empty() && rows.len() < self.max_lines {
            rows.push(cur_row);
        }

        let mut row_heights = Vec::with_capacity(rows.len());
        let mut row_widths = Vec::with_capacity(rows.len());
        let mut total_h = px(0.0);
        for row in &rows {
            let mut rw = px(0.0);
            let mut rh = px(0.0);
            for (k, &idx) in row.iter().enumerate() {
                if k > 0 {
                    rw += self.gap;
                }
                rw += sizes[idx].width;
                rh = rh.max(sizes[idx].height);
            }
            total_h += rh;
            row_widths.push(rw);
            row_heights.push(rh);
        }

        let mut y_cursor = align_offset(bounds.size.height, total_h, self.v_pos);
        let mut placed = 0usize;
        for (r_idx, row) in rows.iter().enumerate() {
            let rw = row_widths[r_idx];
            let rh = row_heights[r_idx];
            let mut x_cursor = align_offset(bounds.size.width, rw, self.h_pos);
            for &idx in row {
                let s = sizes[idx];
                let dy = align_offset(rh, s.height, self.v_pos);
                list[idx].prepaint_at(
                    point(bounds.origin.x + x_cursor, bounds.origin.y + y_cursor + dy),
                    window,
                    cx,
                );
                x_cursor += s.width + self.gap;
                placed += 1;
            }
            y_cursor += rh;
        }
        // Rows are filled in wire order, so the placed children are a prefix of the list.
        let scale = self.snap.unit_scale;
        for (idx, subtree) in self.child_subtrees.iter().enumerate().skip(placed) {
            let s = sizes[idx];
            let top = (f32::from(s.width) / scale, f32::from(s.height) / scale);
            record_gone_entries_now(subtree, Some(top), &self.snap);
        }
        placed
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        if let Some(bg) = self.bg_overlay.as_mut() {
            bg.paint(window, cx);
        }
        let mut list = self.children.borrow_mut();
        for el in list.iter_mut().take(*prepaint) {
            el.paint(window, cx);
        }
    }
}

// ---------------------------------------------------------------------------
// Custom GPUI Element: StateLayout (measures all branches, paints only active)
// ---------------------------------------------------------------------------

struct RcStateElement {
    h_pos: i32,
    v_pos: i32,
    active_idx: Option<usize>,
    /// `(element, root_component_id)`
    branches: Rc<RefCell<Vec<(AnyElement, i32)>>>,
    snap: Arc<RcFrameSnapshot>,
}

impl Element for RcStateElement {
    type RequestLayoutState = ();
    type PrepaintState = Option<usize>;

    fn id(&self) -> Option<ElementId> {
        None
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
        let mut style = Style::default();
        if let Some(idx) = self.active_idx
            && let Some((el, _)) = self.branches.borrow_mut().get_mut(idx)
        {
            let s = el.layout_as_root(
                Size {
                    width: AvailableSpace::MaxContent,
                    height: AvailableSpace::MaxContent,
                },
                window,
                cx,
            );
            style.size.width = s.width.into();
            style.size.height = s.height.into();
        }
        let layout_id = window.request_layout(style, [], cx);
        (layout_id, ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let mut list = self.branches.borrow_mut();
        let frozen = self.snap.runtime.borrow().freeze_simulation;
        let branch_avail = Size {
            width: if f32::from(bounds.size.width) > 0.0 {
                AvailableSpace::Definite(bounds.size.width)
            } else {
                AvailableSpace::MaxContent
            },
            height: if f32::from(bounds.size.height) > 0.0 {
                AvailableSpace::Definite(bounds.size.height)
            } else {
                AvailableSpace::MaxContent
            },
        };
        for (idx, (el, root_id)) in list.iter_mut().enumerate() {
            let s = el.layout_as_root(branch_avail, window, cx);
            if Some(idx) == self.active_idx {
                let dx = align_offset(bounds.size.width, s.width, self.h_pos);
                let dy = align_offset(bounds.size.height, s.height, self.v_pos);
                el.prepaint_at(
                    point(bounds.origin.x + dx, bounds.origin.y + dy),
                    window,
                    cx,
                );
            } else {
                // Measure & record inactive branch subtree with its real dimensions so grandchildren
                // preserve their geometry & VISIBLE status, while marking ONLY the branch root GONE.
                el.prepaint_at(bounds.origin, window, cx);
                if !frozen && *root_id != 0 {
                    self.snap
                        .layout_tracker
                        .borrow_mut()
                        .set_visibility(*root_id, RcVisibility::Gone);
                }
            }
        }
        self.active_idx
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        if let Some(idx) = *prepaint
            && let Some((el, _)) = self.branches.borrow_mut().get_mut(idx)
        {
            el.paint(window, cx);
        }
    }
}

// ---------------------------------------------------------------------------
// Custom Leaf GPUI Element: CoreText / TextLayout (constrained wrapping + autosize)
// ---------------------------------------------------------------------------

#[derive(Clone)]
struct RcTextElement {
    text: String,
    color: Hsla,
    background: Option<(Hsla, bool)>,
    font_size: f32,
    font_weight: f32,
    font_family: SharedString,
    italic: bool,
    underline: bool,
    strikethrough: bool,
    text_align: i32,
    max_lines: usize,
    overflow: i32,
    autosize: bool,
    min_font_size: f32,
    max_font_size: f32,
    line_height_mult: f32,
    line_height_add: f32,
    ahem_metrics: bool,
    /// Fill the parent box and wrap within these exact bounds: the compositional measure path
    /// sizes text through the layout engine, and GPUI's pixel-snapped box can be a fraction
    /// narrower than the width the text was measured at.
    fill: Option<(f32, f32)>,
}

#[derive(Clone)]
struct RcTextLayoutCache {
    chosen_size: f32,
    line_height: f32,
    lines: Vec<String>,
}

fn ahem_wrap_with_ellipsis(
    text: &str,
    font_size: f32,
    max_width: Option<f32>,
    max_lines: usize,
    overflow: i32,
    lh_add: f32,
    lh_mult: f32,
) -> (f32, f32, Vec<String>) {
    let (_, _, all_lines) = wrap_ahem_text(text, font_size, max_width, usize::MAX, lh_add, lh_mult);
    let truncated = all_lines.len() > max_lines;
    let mut lines: Vec<String> = all_lines.into_iter().take(max_lines.max(1)).collect();
    if truncated
        && overflow == 3
        && let Some(last) = lines.last_mut()
    {
        let cap = max_width
            .filter(|mw| mw.is_finite() && *mw > 0.0)
            .map(|mw| ((mw / font_size).floor() as usize).max(1));
        if let Some(cap) = cap {
            let chars: Vec<char> = last.chars().collect();
            if chars.len() + 3 <= cap {
                last.push_str("...");
            } else if cap >= 3 {
                let keep = cap - 3;
                let prefix: String = chars.into_iter().take(keep).collect();
                *last = format!("{prefix}...");
            } else {
                *last = ".".repeat(cap);
            }
        } else {
            last.push_str("...");
        }
    }
    let line_h = (font_size * lh_mult + lh_add).max(1.0);
    let max_chars = lines.iter().map(|l| l.chars().count()).max().unwrap_or(0);
    let w = max_chars as f32 * font_size;
    let h = lines.len().max(1) as f32 * line_h;
    (w, h, lines)
}

#[allow(clippy::too_many_arguments)]
fn solve_ahem_autosize(
    text: &str,
    avail_w: f32,
    avail_h: f32,
    min_px: f32,
    max_px: f32,
    max_lines: usize,
    lh_add: f32,
    lh_mult: f32,
) -> f32 {
    let step = 0.5f32;
    let min_px = min_px.max(1.0);
    let max_px = max_px.max(min_px);
    let fits = |sz: f32| -> bool {
        let (_, _, wrapped) = wrap_ahem_text(text, sz, Some(avail_w), usize::MAX, lh_add, lh_mult);
        let used_lines = wrapped.len().min(max_lines.max(1));
        let line_h = sz * lh_mult + lh_add;
        (used_lines as f32) * line_h < avail_h
    };
    let mut low = min_px;
    let mut high = max_px;
    while high - low >= step {
        let mid = (low + high) * 0.5;
        if fits(mid) {
            low = mid;
        } else {
            high = mid;
        }
    }
    let mut sz = ((low - min_px) / step).floor() * step + min_px;
    if sz + step < max_px && fits(sz + step) {
        sz += step;
    }
    sz.max(min_px)
}

impl RcTextElement {
    fn font(&self) -> Font {
        Font {
            family: self.font_family.clone(),
            weight: FontWeight(self.font_weight),
            style: if self.italic {
                FontStyle::Italic
            } else {
                FontStyle::Normal
            },
            ..Default::default()
        }
    }

    fn shaped_width(&self, text: &str, font_size: f32, window: &mut Window) -> f32 {
        f32::from(self.shape(text, font_size, window).width)
    }

    /// `(ascent, descent)` of the first line as `ShapedLine::paint` uses them.
    fn line_metrics(&self, font_size: f32, window: &mut Window) -> (f32, f32) {
        let first = self
            .text
            .lines()
            .next()
            .filter(|l| !l.is_empty())
            .unwrap_or("x");
        let shaped = self.shape(first, font_size, window);
        (f32::from(shaped.ascent), f32::from(shaped.descent))
    }

    fn shape(&self, text: &str, font_size: f32, window: &mut Window) -> ShapedLine {
        let run = TextRun {
            len: text.len(),
            font: self.font(),
            color: self.color,
            background_color: None,
            underline: None,
            strikethrough: None,
        };
        window.text_system().shape_line(
            SharedString::from(text.to_string()),
            px(font_size),
            &[run],
            None,
        )
    }

    /// Height of one line at `font_size`, as `measure` lays lines out.
    fn line_height(&self, font_size: f32) -> f32 {
        let h = font_size * self.line_height_mult + self.line_height_add;
        if self.ahem_metrics {
            h.max(1.0)
        } else {
            h.max(4.0)
        }
    }

    /// Natural `(width, height)` of the text laid out within `avail_w` x `avail_h`, plus the
    /// lines to paint.
    fn measure(
        &self,
        avail_w: Option<f32>,
        avail_h: Option<f32>,
        window: &mut Window,
    ) -> (f32, f32, RcTextLayoutCache) {
        let (font_size, lh_mult, lh_add) =
            (self.font_size, self.line_height_mult, self.line_height_add);
        if self.ahem_metrics {
            let chosen = if self.autosize
                && let (Some(aw), Some(ah)) = (avail_w, avail_h)
                && aw > 0.0
                && ah > 0.0
            {
                solve_ahem_autosize(
                    &self.text,
                    aw,
                    ah,
                    self.min_font_size,
                    self.max_font_size,
                    self.max_lines,
                    lh_add,
                    lh_mult,
                )
            } else {
                font_size
            };
            let (w, h, lines) = ahem_wrap_with_ellipsis(
                &self.text,
                chosen,
                avail_w,
                self.max_lines,
                self.overflow,
                lh_add,
                lh_mult,
            );
            let line_h = (chosen * lh_mult + lh_add).max(1.0);
            return (
                w,
                h,
                RcTextLayoutCache {
                    chosen_size: chosen,
                    line_height: line_h,
                    lines,
                },
            );
        }

        // Non-Ahem path: measure using GPUI's native text system.
        let line_h = (font_size * lh_mult + lh_add).max(4.0);
        let nat_w = self.shaped_width(&self.text, font_size, window);
        let w = avail_w.map(|aw| nat_w.min(aw)).unwrap_or(nat_w);
        (
            w,
            line_h,
            RcTextLayoutCache {
                chosen_size: font_size,
                line_height: line_h,
                lines: vec![self.text.clone()],
            },
        )
    }

    /// Width of the widest whitespace-delimited word.
    fn max_word_width(&self, window: &mut Window) -> f32 {
        let mut widest = 0.0f32;
        for word in self.text.split_whitespace() {
            let w = if self.ahem_metrics {
                word.chars().count() as f32 * self.font_size
            } else {
                self.shaped_width(word, self.font_size, window)
            };
            widest = widest.max(w);
        }
        widest
    }
}

impl Element for RcTextElement {
    type RequestLayoutState = Rc<RefCell<RcTextLayoutCache>>;
    type PrepaintState = Vec<(ShapedLine, Point<Pixels>, Pixels)>;

    fn id(&self) -> Option<ElementId> {
        None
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
        let cache = Rc::new(RefCell::new(RcTextLayoutCache {
            chosen_size: self.font_size,
            line_height: (self.font_size * self.line_height_mult + self.line_height_add).max(1.0),
            lines: vec![self.text.clone()],
        }));
        let cache_for_measure = cache.clone();
        let spec = self.clone();
        let mut style = Style {
            display: gpui::Display::Flex,
            ..Style::default()
        };
        if self.fill.is_some() {
            style.size.width = Length::Definite(relative(1.0));
            style.size.height = Length::Definite(relative(1.0));
        }

        // Safe leaf element (zero children) so `request_measured_layout` never re-enters Taffy!
        let layout_id =
            window.request_measured_layout(style, move |known_dims, avail_space, window, _cx| {
                let avail_w = known_dims
                    .width
                    .map(f32::from)
                    .or_else(|| match avail_space.width {
                        AvailableSpace::Definite(w) => Some(f32::from(w)),
                        _ => None,
                    });
                let avail_h =
                    known_dims
                        .height
                        .map(f32::from)
                        .or_else(|| match avail_space.height {
                            AvailableSpace::Definite(h) => Some(f32::from(h)),
                            _ => None,
                        });
                let (avail_w, avail_h) = match spec.fill {
                    Some((w, h)) => (Some(w), Some(h)),
                    None => (avail_w, avail_h),
                };
                let (w, h, layout) = spec.measure(avail_w, avail_h, window);
                *cache_for_measure.borrow_mut() = layout;
                if spec.ahem_metrics {
                    size(px(w), px(h))
                } else {
                    size(
                        px(known_dims.width.map(f32::from).unwrap_or(w)),
                        px(known_dims.height.map(f32::from).unwrap_or(h)),
                    )
                }
            });
        let _ = cx;
        (layout_id, cache)
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        _cx: &mut App,
    ) -> Self::PrepaintState {
        let cached = request_layout.borrow().clone();
        let mut out = Vec::with_capacity(cached.lines.len());
        let underline = self.underline.then_some(UnderlineStyle {
            thickness: px(1.0),
            color: Some(self.color),
            wavy: false,
        });
        let strikethrough = self.strikethrough.then_some(StrikethroughStyle {
            thickness: px(1.0),
            color: Some(self.color),
        });
        let style_enum = if self.italic {
            FontStyle::Italic
        } else {
            FontStyle::Normal
        };
        let mut y = bounds.origin.y;
        for line_str in cached.lines {
            let run = TextRun {
                len: line_str.len(),
                font: Font {
                    family: self.font_family.clone(),
                    weight: FontWeight(self.font_weight),
                    style: style_enum,
                    ..Default::default()
                },
                color: self.color,
                background_color: None,
                underline,
                strikethrough,
            };
            let shaped = window.text_system().shape_line(
                SharedString::from(line_str),
                px(cached.chosen_size),
                &[run],
                None,
            );
            let x_off = match self.text_align {
                2 | 6 => (bounds.size.width - shaped.width).max(px(0.0)),
                3 => ((bounds.size.width - shaped.width) * 0.5).max(px(0.0)),
                _ => px(0.0),
            };
            out.push((
                shaped,
                point(bounds.origin.x + x_off, y),
                px(cached.line_height),
            ));
            y += px(cached.line_height);
        }
        out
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
        if let Some((bg, is_circle)) = self.background {
            let mut quad = gpui::fill(bounds, bg);
            if is_circle {
                let r = bounds.size.width.min(bounds.size.height) * 0.5;
                quad = quad.corner_radii(gpui::Corners::all(r));
            }
            window.paint_quad(quad);
        }
        for (shaped, origin, lh) in prepaint.iter() {
            let _ = shaped.paint(*origin, *lh, gpui::TextAlign::Left, None, window, cx);
        }
    }
}

fn align_offset(container: Pixels, child: Pixels, pos: i32) -> Pixels {
    let rem = container - child;
    match pos {
        positioning::CENTER => rem * 0.5,
        positioning::END | positioning::BOTTOM => rem,
        _ => px(0.0),
    }
}

// ---------------------------------------------------------------------------
// Node rendering
// ---------------------------------------------------------------------------

#[allow(clippy::too_many_arguments)]
fn render_node(
    node: &RcNode,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
    parent_axis: ParentAxis,
    inherited_vis: RcVisibility,
    is_root: bool,
    ignore_own_visibility: bool,
) -> AnyElement {
    if !snap.theme_matches(node.theme_filter) {
        return div().into_any_element();
    }

    if let Some((uid, cond_type, left, right)) = node.conditional_guard {
        let ok = snap
            .runtime
            .borrow_mut()
            .evaluate_conditional(uid, cond_type, left, right);
        if !ok {
            let mut entries = Vec::new();
            collect_subtree_ids(node, 0, &mut entries);
            return RcGoneMarker {
                entries,
                snap: snap.clone(),
                v5_top: None,
                shared: Vec::new(),
            }
            .into_any_element();
        }
    }

    // Execute any node-level eval_ops (state ops nested directly inside a layout component).
    if !node.eval_ops.is_empty() && !snap.runtime.borrow().freeze_simulation {
        let mut rt = snap.runtime.borrow_mut();
        let mut tf = -1;
        for op in &node.eval_ops {
            rt.execute_eval_op(
                op,
                &snap.doc,
                snap.theme,
                &mut tf,
                snap.animations_enabled,
                0,
            );
        }
    }

    let own_vis = if ignore_own_visibility {
        RcVisibility::Visible
    } else {
        RcVisibility::from_int(resolve_visibility(node, snap))
    };
    let effective_vis = match (inherited_vis, own_vis) {
        (RcVisibility::Gone, _) | (_, RcVisibility::Gone) => RcVisibility::Gone,
        (RcVisibility::Invisible, _) | (_, RcVisibility::Invisible) => RcVisibility::Invisible,
        _ => RcVisibility::Visible,
    };

    if effective_vis == RcVisibility::Gone {
        let mut entries = Vec::new();
        collect_subtree_ids(node, 0, &mut entries);
        return RcGoneMarker {
            entries,
            snap: snap.clone(),
            v5_top: None,
            shared: Vec::new(),
        }
        .into_any_element();
    }

    // Flatten bare `LayoutContent` wrappers that have no visual/layout modifiers or draw commands.
    if !is_root
        && matches!(node.kind, RcNodeKind::Content)
        && node.modifiers.is_empty()
        && node.draw_commands.is_empty()
        && node.children.len() == 1
    {
        return render_node(
            &node.children[0],
            snap,
            state,
            handles,
            counter,
            parent_axis,
            effective_vis,
            false,
            ignore_own_visibility,
        );
    }

    let has_explicit_w = node.modifiers.iter().any(|m| {
        matches!(
            m,
            RcModifier::Width { dim_type, .. } if *dim_type != dim_type::WRAP
        )
    });
    let has_explicit_h = node.modifiers.iter().any(|m| {
        matches!(
            m,
            RcModifier::Height { dim_type, .. } if *dim_type != dim_type::WRAP
        )
    });
    let needs_fill_w = has_explicit_w || (!has_explicit_w && children_request_fill_width(node));
    let needs_fill_h = has_explicit_h || (!has_explicit_h && children_request_fill_height(node));

    let (bg_draws, owner_ids) = collect_container_draws(node);

    let inner = match &node.kind {
        RcNodeKind::Root => {
            let mut el = div()
                .relative()
                .flex()
                .flex_col()
                .items_start()
                .justify_start()
                .size_full();
            if !bg_draws.is_empty() {
                el = el.child(make_overlay_canvas(
                    node.component_id,
                    owner_ids,
                    bg_draws,
                    snap,
                    counter,
                ));
            }
            for child in flattened_children(node) {
                el = el.child(render_node(
                    child,
                    snap,
                    state,
                    handles,
                    counter,
                    ParentAxis::Column,
                    effective_vis,
                    false,
                    false,
                ));
            }
            el.into_any_element()
        }

        RcNodeKind::Content => {
            let mut el = div().relative().flex().flex_col();
            if needs_fill_w {
                el = el.w_full();
            }
            if needs_fill_h {
                el = el.h_full();
            }
            if !bg_draws.is_empty() {
                el = el.child(make_overlay_canvas(
                    node.component_id,
                    owner_ids,
                    bg_draws,
                    snap,
                    counter,
                ));
            }
            for child in flattened_children(node) {
                el = el.child(render_node(
                    child,
                    snap,
                    state,
                    handles,
                    counter,
                    ParentAxis::Column,
                    effective_vis,
                    false,
                    false,
                ));
            }
            el.into_any_element()
        }

        RcNodeKind::Box { h_pos, v_pos } => render_box_container(
            node,
            *h_pos,
            *v_pos,
            needs_fill_w,
            needs_fill_h,
            bg_draws,
            owner_ids,
            snap,
            state,
            handles,
            counter,
            effective_vis,
        ),

        RcNodeKind::FitBox { h_pos, v_pos } => {
            let children = flattened_children(node);
            let mut style = Style::default();
            if needs_fill_w {
                style.size.width = Length::Definite(relative(1.0));
            }
            if needs_fill_h {
                style.size.height = Length::Definite(relative(1.0));
            }
            let bg_overlay = if !bg_draws.is_empty() {
                Some(
                    make_overlay_canvas(node.component_id, owner_ids, bg_draws, snap, counter)
                        .into_any_element(),
                )
            } else {
                None
            };
            let pairs: Vec<(AnyElement, RcNode)> = children
                .into_iter()
                .map(|c| {
                    let el = render_node(
                        c,
                        snap,
                        state,
                        handles,
                        counter,
                        ParentAxis::BoxOverlay,
                        effective_vis,
                        false,
                        true,
                    );
                    (el, c.clone())
                })
                .collect();
            RcFitBoxElement {
                component_id: node.component_id,
                style,
                h_pos: *h_pos,
                v_pos: *v_pos,
                bg_overlay,
                children: Rc::new(RefCell::new(pairs)),
                snap: snap.clone(),
            }
            .into_any_element()
        }

        RcNodeKind::Row {
            h_pos,
            v_pos,
            spaced_by,
            collapsible: true,
        } => render_collapsible_container(
            node,
            true,
            true,
            *h_pos,
            *v_pos,
            *spaced_by,
            needs_fill_w,
            needs_fill_h,
            bg_draws,
            owner_ids,
            snap,
            state,
            handles,
            counter,
            effective_vis,
        ),

        RcNodeKind::Column {
            h_pos,
            v_pos,
            spaced_by,
            collapsible: true,
        } => render_collapsible_container(
            node,
            false,
            true,
            *h_pos,
            *v_pos,
            *spaced_by,
            needs_fill_w,
            needs_fill_h,
            bg_draws,
            owner_ids,
            snap,
            state,
            handles,
            counter,
            effective_vis,
        ),

        RcNodeKind::Row {
            h_pos,
            v_pos,
            spaced_by,
            collapsible: false,
        } => {
            let gap = snap.dp_coord(*spaced_by).max(0.0);
            let has_weighted_child = gap > 0.0
                && flattened_children(node).iter().any(|c| {
                    c.modifiers.iter().any(|m| {
                        matches!(
                            m,
                            RcModifier::Width {
                                dim_type: dim_type::WEIGHT,
                                ..
                            }
                        )
                    })
                });
            if has_weighted_child {
                render_collapsible_container(
                    node,
                    true,
                    false,
                    *h_pos,
                    *v_pos,
                    *spaced_by,
                    needs_fill_w,
                    needs_fill_h,
                    bg_draws,
                    owner_ids,
                    snap,
                    state,
                    handles,
                    counter,
                    effective_vis,
                )
            } else {
                let mut el = div().relative().flex().flex_row().gap(px(gap));
                if needs_fill_w {
                    el = el.w_full();
                }
                if needs_fill_h {
                    el = el.h_full();
                }
                el = apply_main_axis_alignment(el, *h_pos);
                el = apply_cross_axis_alignment(el, *v_pos);
                if !bg_draws.is_empty() {
                    el = el.child(make_overlay_canvas(
                        node.component_id,
                        owner_ids,
                        bg_draws,
                        snap,
                        counter,
                    ));
                }
                for child in flattened_children(node) {
                    el = el.child(render_node(
                        child,
                        snap,
                        state,
                        handles,
                        counter,
                        ParentAxis::Row,
                        effective_vis,
                        false,
                        false,
                    ));
                }
                el.into_any_element()
            }
        }

        RcNodeKind::Column {
            h_pos,
            v_pos,
            spaced_by,
            collapsible: false,
        } => {
            let gap = snap.dp_coord(*spaced_by).max(0.0);
            let has_weighted_child = gap > 0.0
                && flattened_children(node).iter().any(|c| {
                    c.modifiers.iter().any(|m| {
                        matches!(
                            m,
                            RcModifier::Height {
                                dim_type: dim_type::WEIGHT,
                                ..
                            }
                        )
                    })
                });
            if has_weighted_child {
                render_collapsible_container(
                    node,
                    false,
                    false,
                    *h_pos,
                    *v_pos,
                    *spaced_by,
                    needs_fill_w,
                    needs_fill_h,
                    bg_draws,
                    owner_ids,
                    snap,
                    state,
                    handles,
                    counter,
                    effective_vis,
                )
            } else {
                let mut el = div().relative().flex().flex_col().gap(px(gap));
                if needs_fill_w {
                    el = el.w_full();
                }
                if needs_fill_h {
                    el = el.h_full();
                }
                el = apply_main_axis_alignment(el, *v_pos);
                el = apply_cross_axis_alignment(el, *h_pos);
                if !bg_draws.is_empty() {
                    el = el.child(make_overlay_canvas(
                        node.component_id,
                        owner_ids,
                        bg_draws,
                        snap,
                        counter,
                    ));
                }
                for child in flattened_children(node) {
                    el = el.child(render_node(
                        child,
                        snap,
                        state,
                        handles,
                        counter,
                        ParentAxis::Column,
                        effective_vis,
                        false,
                        false,
                    ));
                }
                el.into_any_element()
            }
        }

        RcNodeKind::Flow {
            h_pos,
            v_pos,
            spaced_by,
            max_items_per_row,
            max_lines,
        } => {
            let gap = px(snap.dp_coord(*spaced_by).max(0.0));
            let mut style = Style::default();
            if needs_fill_w {
                style.size.width = Length::Definite(relative(1.0));
            }
            if needs_fill_h {
                style.size.height = Length::Definite(relative(1.0));
            }
            let bg_overlay = if !bg_draws.is_empty() {
                Some(
                    make_overlay_canvas(node.component_id, owner_ids, bg_draws, snap, counter)
                        .into_any_element(),
                )
            } else {
                None
            };
            let child_subtrees: Vec<Vec<(i32, &'static str, usize)>> = flattened_children(node)
                .into_iter()
                .map(|child| {
                    let mut entries = Vec::new();
                    collect_subtree_ids(child, 0, &mut entries);
                    entries
                })
                .collect();
            let rendered_children: Vec<AnyElement> = flattened_children(node)
                .into_iter()
                .map(|child| {
                    render_node(
                        child,
                        snap,
                        state,
                        handles,
                        counter,
                        ParentAxis::Row,
                        effective_vis,
                        false,
                        false,
                    )
                })
                .collect();
            RcFlowElement {
                style,
                h_pos: *h_pos,
                v_pos: *v_pos,
                gap,
                max_items: if *max_items_per_row > 0 {
                    *max_items_per_row as usize
                } else {
                    usize::MAX
                },
                max_lines: if *max_lines > 0 {
                    *max_lines as usize
                } else {
                    usize::MAX
                },
                bg_overlay,
                children: Rc::new(RefCell::new(rendered_children)),
                child_subtrees,
                snap: snap.clone(),
            }
            .into_any_element()
        }

        RcNodeKind::State {
            h_pos,
            v_pos,
            index_id,
        } => {
            let children = flattened_children(node);
            let raw_idx = snap.int_value(*index_id);
            let active_idx = if children.is_empty() {
                None
            } else {
                Some((raw_idx.max(0) as usize).min(children.len() - 1))
            };
            let branches: Vec<(AnyElement, i32)> = children
                .into_iter()
                .map(|child| {
                    let el = render_node(
                        child,
                        snap,
                        state,
                        handles,
                        counter,
                        ParentAxis::Column,
                        effective_vis,
                        false,
                        true,
                    );
                    (el, child.component_id)
                })
                .collect();
            RcStateElement {
                h_pos: *h_pos,
                v_pos: *v_pos,
                active_idx,
                branches: Rc::new(RefCell::new(branches)),
                snap: snap.clone(),
            }
            .into_any_element()
        }

        RcNodeKind::Canvas | RcNodeKind::CanvasContent => {
            render_canvas_node(node, snap, state, handles, counter, effective_vis)
        }

        RcNodeKind::Text(props) => {
            let inline_bg = extract_inline_text_bg(node, snap);
            render_text_node(props, inline_bg, snap)
        }

        RcNodeKind::Image {
            bitmap_id,
            scale_type,
            alpha,
        } => render_image_node(
            *bitmap_id,
            *scale_type,
            *alpha,
            has_explicit_w,
            has_explicit_h,
            snap,
        ),

        RcNodeKind::RcDoc { url_id } => {
            render_embedded_rc_doc(*url_id, snap, state, handles, counter)
        }

        RcNodeKind::Custom { config_id } => div()
            .px_2()
            .py_1()
            .rounded_sm()
            .border_1()
            .border_color(argb_to_hsla(0x88f5_9e0b))
            .bg(argb_to_hsla(0x22f5_9e0b))
            .text_xs()
            .text_color(argb_to_hsla(0xffb4_5309))
            .child(format!("[Custom #{config_id}]"))
            .into_any_element(),
    };

    let skip_mod_wrapper = matches!(node.kind, RcNodeKind::Text(_))
        && !node.modifiers.is_empty()
        && is_inline_text_modifiers_only(&node.modifiers);
    let (wrapped, meta_summary) = if skip_mod_wrapper {
        (inner, ModifierSummary::default())
    } else {
        apply_modifier_chain(inner, node, snap, state, handles, counter, parent_axis)
    };
    let visible_el = if effective_vis == RcVisibility::Invisible {
        div().opacity(0.0).child(wrapped).into_any_element()
    } else {
        wrapped
    };

    if is_root || node.component_id != 0 {
        let (anim_enabled, anim_duration_ms, anim_easing) = match &node.animation_spec {
            Some(spec) => (
                spec.is_enabled(),
                snap.float(spec.motion_duration).max(0.0),
                spec.motion_easing_type,
            ),
            None => (true, 300.0, 1),
        };
        RcTrackedComponent {
            meta: RcTrackedComponentMeta {
                component_id: node.component_id,
                kind: node.androidx_kind(),
                is_root,
                visibility: effective_vis,
                content_inset_x: meta_summary.pad_left_doc,
                content_inset_y: meta_summary.pad_top_doc,
                offset_x: meta_summary.offset_x_doc,
                offset_y: meta_summary.offset_y_doc,
                scroll_x: meta_summary.scroll_x_doc,
                scroll_y: meta_summary.scroll_y_doc,
                scroll_axis: meta_summary.scroll_axis,
                scroll_var_id: meta_summary.scroll_var_id,
                marquee: meta_summary.marquee,
                anim_enabled,
                anim_duration_ms,
                anim_easing,
                click_actions: meta_summary.click_actions,
                long_click_actions: meta_summary.long_click_actions,
                double_click_actions: meta_summary.double_click_actions,
                touch_down_actions: meta_summary.touch_down_actions,
                touch_up_actions: meta_summary.touch_up_actions,
                touch_cancel_actions: meta_summary.touch_cancel_actions,
                layout_computes: node.layout_computes.clone(),
                v5: None,
                v5_hit: None,
                v5_anim: None,
            },
            snap: snap.clone(),
            child: visible_el,
        }
        .into_any_element()
    } else {
        visible_el
    }
}

fn render_embedded_rc_doc(
    url_id: i32,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
) -> AnyElement {
    if let Some(bin) = snap.doc.binary_data.get(&url_id)
        && let Ok(sub_doc) = decode_document(&bin.data)
    {
        let sub_state = RcDocumentState::new(Arc::new(sub_doc));
        #[allow(clippy::arc_with_non_send_sync)]
        let sub_snap = Arc::new(sub_state.evaluate_snapshot());
        return render_node(
            &sub_snap.doc.root,
            &sub_snap,
            state,
            handles,
            counter,
            ParentAxis::Column,
            RcVisibility::Visible,
            false,
            false,
        );
    }
    div().into_any_element()
}

/// Collects direct canvas draw commands and owning component IDs from a container and its
/// immediate `Content` child (excluding `Canvas`/`CanvasContent`, which render via `render_canvas_node`).
fn collect_container_draws(node: &RcNode) -> (Vec<RcDrawCommand>, Vec<i32>) {
    if matches!(node.kind, RcNodeKind::Canvas | RcNodeKind::CanvasContent) {
        return (Vec::new(), Vec::new());
    }
    let mut draws = node.draw_commands.clone();
    let mut owners = vec![node.component_id];
    for child in &node.children {
        if matches!(child.kind, RcNodeKind::Content) && child.modifiers.is_empty() {
            owners.push(child.component_id);
            draws.extend(child.draw_commands.iter().cloned());
        }
    }
    (draws, owners)
}

fn make_overlay_canvas(
    component_id: i32,
    owner_ids: Vec<i32>,
    commands: Vec<RcDrawCommand>,
    snap: &Arc<RcFrameSnapshot>,
    counter: &mut usize,
) -> RcCanvasElement {
    let id = next_id("rc-bg-canvas", component_id, counter);
    let mut style = Style {
        position: Position::Absolute,
        inset: gpui::Edges::all(px(0.0).into()),
        ..Default::default()
    };
    style.size.width = Length::Definite(relative(1.0));
    style.size.height = Length::Definite(relative(1.0));
    RcCanvasElement::new(id, owner_ids, commands, snap.clone(), style)
}

#[allow(clippy::too_many_arguments)]
fn render_box_container(
    node: &RcNode,
    h_pos: i32,
    v_pos: i32,
    has_explicit_w: bool,
    has_explicit_h: bool,
    bg_draws: Vec<RcDrawCommand>,
    owner_ids: Vec<i32>,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
    effective_vis: RcVisibility,
) -> AnyElement {
    let children = flattened_children(node);
    let has_autosize_child = children
        .iter()
        .any(|c| matches!(&c.kind, RcNodeKind::Text(p) if p.autosize));
    if children.len() <= 1 && !has_autosize_child {
        let mut el = div().relative().flex().flex_col();
        if has_explicit_w {
            el = el.w_full();
        }
        if has_explicit_h {
            el = el.h_full();
        }
        el = apply_cross_axis_alignment(el, h_pos);
        el = apply_main_axis_alignment(el, v_pos);
        if !bg_draws.is_empty() {
            el = el.child(make_overlay_canvas(
                node.component_id,
                owner_ids,
                bg_draws,
                snap,
                counter,
            ));
        }
        if let Some(child) = children.first() {
            el = el.child(render_node(
                child,
                snap,
                state,
                handles,
                counter,
                ParentAxis::Column,
                effective_vis,
                false,
                false,
            ));
        }
        return el.into_any_element();
    }

    // Multi-child `BoxLayout` (ZStack): use `RcBoxElement` so wrapping boxes measure ALL children
    // and wrap to `(max_w, max_h)`, while aligning every overlay child by `(h_pos, v_pos)`.
    let mut style = Style::default();
    if has_explicit_w {
        style.size.width = Length::Definite(relative(1.0));
    }
    if has_explicit_h {
        style.size.height = Length::Definite(relative(1.0));
    }
    let bg_overlay = if !bg_draws.is_empty() {
        Some(
            make_overlay_canvas(node.component_id, owner_ids, bg_draws, snap, counter)
                .into_any_element(),
        )
    } else {
        None
    };
    let rendered_children: Vec<AnyElement> = children
        .into_iter()
        .map(|child| {
            render_node(
                child,
                snap,
                state,
                handles,
                counter,
                ParentAxis::BoxOverlay,
                effective_vis,
                false,
                false,
            )
        })
        .collect();
    RcBoxElement {
        style,
        h_pos,
        v_pos,
        bg_overlay,
        children: Rc::new(RefCell::new(rendered_children)),
    }
    .into_any_element()
}

#[allow(clippy::too_many_arguments)]
fn render_collapsible_container(
    node: &RcNode,
    is_row: bool,
    collapsible: bool,
    h_pos: i32,
    v_pos: i32,
    spaced_by: crate::wire::FloatWord,
    has_explicit_w: bool,
    has_explicit_h: bool,
    bg_draws: Vec<RcDrawCommand>,
    owner_ids: Vec<i32>,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
    effective_vis: RcVisibility,
) -> AnyElement {
    let gap = px(snap.dp_coord(spaced_by).max(0.0));
    let mut style = Style::default();
    if has_explicit_w {
        style.size.width = Length::Definite(relative(1.0));
    }
    if has_explicit_h {
        style.size.height = Length::Definite(relative(1.0));
    }
    let bg_overlay = if !bg_draws.is_empty() {
        Some(
            make_overlay_canvas(node.component_id, owner_ids, bg_draws, snap, counter)
                .into_any_element(),
        )
    } else {
        None
    };
    let axis = if is_row {
        ParentAxis::CollapsibleRow
    } else {
        ParentAxis::CollapsibleColumn
    };
    let children: Vec<(AnyElement, f32, f32, RcNode)> = flattened_children(node)
        .into_iter()
        .map(|child| {
            let prio = child
                .modifiers
                .iter()
                .find_map(|m| match m {
                    RcModifier::CollapsiblePriority { priority, .. } => Some(snap.float(*priority)),
                    _ => None,
                })
                .unwrap_or(0.0);
            let weight = child
                .modifiers
                .iter()
                .find_map(|m| match (is_row, m) {
                    (
                        true,
                        RcModifier::Width {
                            dim_type: dim_type::WEIGHT,
                            value,
                        },
                    )
                    | (
                        false,
                        RcModifier::Height {
                            dim_type: dim_type::WEIGHT,
                            value,
                        },
                    ) => Some(snap.float(*value).max(0.0)),
                    _ => None,
                })
                .unwrap_or(0.0);
            let el = render_node(
                child,
                snap,
                state,
                handles,
                counter,
                axis,
                effective_vis,
                false,
                false,
            );
            (el, prio, weight, child.clone())
        })
        .collect();
    RcCollapsibleElement {
        component_id: node.component_id,
        collapsible,
        style,
        is_row,
        h_pos,
        v_pos,
        gap,
        bg_overlay,
        children: Rc::new(RefCell::new(children)),
        snap: snap.clone(),
    }
    .into_any_element()
}

fn render_canvas_node(
    node: &RcNode,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
    effective_vis: RcVisibility,
) -> AnyElement {
    let mut commands = node.draw_commands.clone();
    let mut owner_ids = vec![node.component_id];
    let mut non_canvas_children: Vec<&RcNode> = Vec::new();
    for child in &node.children {
        if matches!(child.kind, RcNodeKind::CanvasContent | RcNodeKind::Content) {
            owner_ids.push(child.component_id);
            commands.extend(child.draw_commands.iter().cloned());
            for grand in &child.children {
                if matches!(grand.kind, RcNodeKind::CanvasContent) {
                    owner_ids.push(grand.component_id);
                    commands.extend(grand.draw_commands.iter().cloned());
                } else {
                    non_canvas_children.push(grand);
                }
            }
        } else {
            non_canvas_children.push(child);
        }
    }

    let canvas_id = next_id("rc-canvas", node.component_id, counter);
    let mut style = Style::default();
    style.size.width = Length::Definite(relative(1.0));
    style.size.height = Length::Definite(relative(1.0));

    let canvas_el = RcCanvasElement::new(canvas_id, owner_ids, commands, snap.clone(), style);

    if non_canvas_children.is_empty() {
        div()
            .relative()
            .size_full()
            .child(canvas_el)
            .into_any_element()
    } else {
        let mut container = div().relative().size_full().child(canvas_el);
        for child in non_canvas_children {
            let overlay = div()
                .absolute()
                .inset_0()
                .flex()
                .flex_col()
                .child(render_node(
                    child,
                    snap,
                    state,
                    handles,
                    counter,
                    ParentAxis::Column,
                    effective_vis,
                    false,
                    false,
                ));
            container = container.child(overlay);
        }
        container.into_any_element()
    }
}

fn is_inline_text_modifiers_only(modifiers: &[RcModifier]) -> bool {
    modifiers.iter().all(|m| {
        matches!(
            m,
            RcModifier::Background { .. }
                | RcModifier::Visibility { .. }
                | RcModifier::ZIndex { .. }
                | RcModifier::CollapsiblePriority { .. }
                | RcModifier::AlignBy { .. }
                | RcModifier::Ripple
        )
    })
}

fn extract_inline_text_bg(node: &RcNode, snap: &RcFrameSnapshot) -> Option<(Hsla, bool)> {
    if node.modifiers.is_empty() || !is_inline_text_modifiers_only(&node.modifiers) {
        return None;
    }
    let mut bg = None;
    for m in &node.modifiers {
        if let RcModifier::Background {
            flags,
            color_id,
            red,
            green,
            blue,
            alpha,
            shape_type,
        } = m
        {
            let color =
                resolve_modifier_color(*flags, *color_id, *red, *green, *blue, *alpha, snap);
            bg = Some((color, *shape_type == 1));
        }
    }
    bg
}

fn render_text_node(
    props: &RcTextProps,
    background: Option<(Hsla, bool)>,
    snap: &RcFrameSnapshot,
) -> AnyElement {
    text_element_for(props, background, snap).into_any_element()
}

fn text_element_for(
    props: &RcTextProps,
    background: Option<(Hsla, bool)>,
    snap: &RcFrameSnapshot,
) -> RcTextElement {
    let text = snap.text(props.text_id).to_string();
    let argb = match props.color_id {
        Some(id) => snap.color_argb(id),
        None => props.color_argb,
    };
    // `CoreText` / `TextLayout` type a DP document's literal font size in dp; a variable size is
    // the pixels it evaluates to.
    let font_size = if props.font_size.reference_id().is_some() {
        snap.coord(props.font_size)
    } else {
        snap.dp_coord(props.font_size)
    }
    .max(4.0);
    let weight_val = snap.float(props.font_weight).clamp(100.0, 900.0);

    // In conformance mode (forced Ahem font), override all font families so metrics match Ahem.
    let font_family: SharedString = if let Some(forced) = &snap.forced_font_family {
        forced.clone().into()
    } else if props.font_family_id >= 0 {
        let fam = snap.text(props.font_family_id);
        match fam {
            "monospace" => "DejaVu Sans Mono".into(),
            "serif" => "DejaVu Serif".into(),
            "sans-serif" | "default" | "" => "DejaVu Sans".into(),
            other if !other.starts_with("apple:") && !other.starts_with("google:") => {
                other.to_string().into()
            }
            _ => "DejaVu Sans".into(),
        }
    } else {
        "DejaVu Sans".into()
    };

    let lh_mult = props
        .line_height_mult
        .map(|w| snap.float(w))
        .filter(|&m| m > 0.1)
        .unwrap_or(if snap.ahem_text_metrics { 1.0 } else { 1.25 });
    let lh_add = props.line_height_add.map(|w| snap.coord(w)).unwrap_or(0.0);
    let max_lines = if props.max_lines > 0 {
        props.max_lines as usize
    } else {
        usize::MAX
    };
    let max_font_size = props
        .max_font_size
        .map(|w| snap.coord(w))
        .filter(|&v| v > 0.0)
        .unwrap_or(400.0);
    let min_font_size = props
        .min_font_size
        .map(|w| snap.coord(w))
        .filter(|&v| v > 0.0)
        .unwrap_or(4.0)
        .min(max_font_size);

    RcTextElement {
        text,
        color: argb_to_hsla(argb),
        background,
        font_size,
        font_weight: weight_val,
        font_family,
        italic: props.font_style == 1,
        underline: props.underline,
        strikethrough: props.strikethrough,
        text_align: props.text_align,
        max_lines,
        overflow: props.overflow,
        autosize: props.autosize,
        min_font_size,
        max_font_size,
        line_height_mult: lh_mult,
        line_height_add: lh_add,
        ahem_metrics: snap.ahem_text_metrics,
        fill: None,
    }
}

fn render_image_node(
    bitmap_id: i32,
    scale_type: i32,
    alpha: crate::wire::FloatWord,
    has_explicit_w: bool,
    has_explicit_h: bool,
    snap: &RcFrameSnapshot,
) -> AnyElement {
    let opacity = snap.float(alpha).clamp(0.0, 1.0);
    let intrinsic = snap
        .doc
        .bitmaps
        .get(&bitmap_id)
        .map(|bm| (bm.width as f32, bm.height as f32));
    if let Some(render_image) = snap.images.get(&bitmap_id) {
        let fit = match scale_type {
            0 => ObjectFit::None,
            1 => ObjectFit::ScaleDown,
            2..=4 => ObjectFit::Contain,
            5 => ObjectFit::Cover,
            6 => ObjectFit::Fill,
            _ => ObjectFit::Contain,
        };
        let (nat_w, nat_h) = intrinsic.unwrap_or_else(|| {
            let sz = render_image.size(0);
            (sz.width.0 as f32, sz.height.0 as f32)
        });
        let mut el = img(render_image.clone()).object_fit(fit).opacity(opacity);
        if has_explicit_w {
            el = el.w_full();
        } else {
            el = el.w(px(nat_w * snap.unit_scale));
        }
        if has_explicit_h {
            el = el.h_full();
        } else {
            el = el.h(px(nat_h * snap.unit_scale));
        }
        el.into_any_element()
    } else {
        let mut el = div()
            .bg(argb_to_hsla(0x2264_748b))
            .flex()
            .items_center()
            .justify_center()
            .text_xs()
            .text_color(argb_to_hsla(0xff64_748b))
            .child(format!("[Img #{bitmap_id}]"));
        if let Some((nat_w, nat_h)) = intrinsic {
            el = if has_explicit_w {
                el.w_full()
            } else {
                el.w(px(nat_w * snap.unit_scale))
            };
            el = if has_explicit_h {
                el.h_full()
            } else {
                el.h(px(nat_h * snap.unit_scale))
            };
        } else {
            el = el.size_full();
        }
        el.into_any_element()
    }
}

#[derive(Default)]
struct ModifierSummary {
    pad_left_doc: f32,
    pad_top_doc: f32,
    offset_x_doc: f32,
    offset_y_doc: f32,
    scroll_x_doc: f32,
    scroll_y_doc: f32,
    scroll_axis: Option<i32>,
    scroll_var_id: Option<i32>,
    marquee: Option<(f32, f32)>,
    click_actions: Vec<RcAction>,
    long_click_actions: Vec<RcAction>,
    double_click_actions: Vec<RcAction>,
    touch_down_actions: Vec<RcAction>,
    touch_up_actions: Vec<RcAction>,
    touch_cancel_actions: Vec<RcAction>,
}

/// Applies Remote Compose's ordered modifier chain around `inner` using composable GPUI `div()`
/// layers so padding/background/clip/border ordering matches Jetpack Compose semantics.
fn apply_modifier_chain(
    inner: AnyElement,
    node: &RcNode,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
    parent_axis: ParentAxis,
) -> (AnyElement, ModifierSummary) {
    let mut summary = ModifierSummary::default();
    if node.modifiers.is_empty() {
        return (inner, summary);
    }

    let is_state_layout = matches!(node.kind, RcNodeKind::State { .. });
    let has_explicit_w = node
        .modifiers
        .iter()
        .any(|m| matches!(m, RcModifier::Width { .. }));
    let has_explicit_h = node
        .modifiers
        .iter()
        .any(|m| matches!(m, RcModifier::Height { .. }));

    let mut layers: Vec<Vec<&RcModifier>> = vec![Vec::new()];
    let mut current_has_padding = false;

    for m in &node.modifiers {
        // AndroidX `StateLayout.measure` ignores its own Width/Height/Padding modifiers and wraps
        // its active branch directly.
        if is_state_layout
            && matches!(
                m,
                RcModifier::Width { .. } | RcModifier::Height { .. } | RcModifier::Padding { .. }
            )
        {
            continue;
        }
        let is_visual = matches!(
            m,
            RcModifier::Background { .. }
                | RcModifier::Border { .. }
                | RcModifier::ClipRect
                | RcModifier::ClipPath { .. }
                | RcModifier::RoundedClipRect { .. }
                | RcModifier::Scroll { .. }
        );
        if is_visual && current_has_padding {
            layers.push(Vec::new());
            current_has_padding = false;
        }
        if matches!(m, RcModifier::Padding { .. }) {
            current_has_padding = true;
        }
        layers.last_mut().unwrap().push(m);
    }

    let mut current = inner;
    let total_layers = layers.len();

    for (layer_idx, mods) in layers.into_iter().enumerate().rev() {
        let is_outermost = layer_idx == 0;
        let is_innermost = layer_idx + 1 == total_layers;

        let mut layer_div = div().flex().flex_col().items_start();
        if !is_outermost {
            layer_div = layer_div.size_full();
        } else if let RcNodeKind::Text(props) = &node.kind {
            if !has_explicit_w {
                layer_div = layer_div.max_w_full();
            }
            if props.autosize && !has_explicit_h {
                layer_div = layer_div.max_h_full();
            }
        }

        let mut pad_l = 0.0f32;
        let mut pad_t = 0.0f32;
        let mut pad_r = 0.0f32;
        let mut pad_b = 0.0f32;
        let mut has_pad = false;
        let mut border_overlays: Vec<Div> = Vec::new();

        let mut click_actions: Vec<RcAction> = Vec::new();
        let mut long_click_actions: Vec<RcAction> = Vec::new();
        let mut double_click_actions: Vec<RcAction> = Vec::new();
        let mut has_touch_actions = false;
        let mut scroll_spec: Option<(i32, f32, Option<i32>)> = None;

        for m in mods {
            match m {
                RcModifier::Width { dim_type, value } => {
                    let v = snap.float(*value);
                    match *dim_type {
                        dim_type::EXACT => {
                            layer_div = layer_div
                                .w(px((v * snap.dp_scale).max(0.0)))
                                .flex_shrink_0();
                        }
                        dim_type::EXACT_DP => {
                            layer_div = layer_div
                                .w(px((v * snap.exact_dp_scale()).max(0.0)))
                                .flex_shrink_0();
                        }
                        dim_type::FILL | dim_type::FILL_PARENT_MAX_WIDTH => {
                            let frac = if v > 0.0 && v <= 1.0 { v } else { 1.0 };
                            layer_div = layer_div.w(relative(frac));
                        }
                        dim_type::WEIGHT => {
                            if parent_axis == ParentAxis::Row {
                                layer_div = layer_div.flex_grow(v.max(0.0)).flex_basis(px(0.0));
                            } else {
                                layer_div = layer_div.w_full();
                            }
                        }
                        _ => {}
                    }
                }
                RcModifier::Height { dim_type, value } => {
                    let v = snap.float(*value);
                    match *dim_type {
                        dim_type::EXACT => {
                            layer_div = layer_div
                                .h(px((v * snap.dp_scale).max(0.0)))
                                .flex_shrink_0();
                        }
                        dim_type::EXACT_DP => {
                            layer_div = layer_div
                                .h(px((v * snap.exact_dp_scale()).max(0.0)))
                                .flex_shrink_0();
                        }
                        dim_type::FILL | dim_type::FILL_PARENT_MAX_HEIGHT => {
                            let frac = if v > 0.0 && v <= 1.0 { v } else { 1.0 };
                            layer_div = layer_div.h(relative(frac));
                        }
                        dim_type::WEIGHT => {
                            if parent_axis == ParentAxis::Column {
                                layer_div = layer_div.flex_grow(v.max(0.0)).flex_basis(px(0.0));
                            } else {
                                layer_div = layer_div.h_full();
                            }
                        }
                        _ => {}
                    }
                }
                RcModifier::WidthIn { min, max } => {
                    let min_v = snap.dp_coord(*min);
                    let max_v = snap.dp_coord(*max);
                    if min_v > 0.0 {
                        layer_div = layer_div.min_w(px(min_v));
                    }
                    if max_v > 0.0 && max_v < 100_000.0 {
                        layer_div = layer_div.max_w(px(max_v));
                    }
                }
                RcModifier::HeightIn { min, max } => {
                    let min_v = snap.dp_coord(*min);
                    let max_v = snap.dp_coord(*max);
                    if min_v > 0.0 {
                        layer_div = layer_div.min_h(px(min_v));
                    }
                    if max_v > 0.0 && max_v < 100_000.0 {
                        layer_div = layer_div.max_h(px(max_v));
                    }
                }
                RcModifier::DimensionConstraints {
                    constraint_type,
                    min,
                    max,
                } => {
                    let min_v = snap.dp_coord(*min);
                    let max_v = snap.dp_coord(*max);
                    match *constraint_type {
                        0 | 2 => {
                            if min_v > 0.0 {
                                layer_div = layer_div.min_w(px(min_v));
                            }
                            if max_v > 0.0 && max_v < 100_000.0 {
                                layer_div = layer_div.max_w(px(max_v));
                            }
                        }
                        1 | 3 => {
                            if min_v > 0.0 {
                                layer_div = layer_div.min_h(px(min_v));
                            }
                            if max_v > 0.0 && max_v < 100_000.0 {
                                layer_div = layer_div.max_h(px(max_v));
                            }
                        }
                        _ => {}
                    }
                }
                RcModifier::Padding {
                    left,
                    top,
                    right,
                    bottom,
                } => {
                    let l_doc = snap.dp_doc(*left).max(0.0);
                    let t_doc = snap.dp_doc(*top).max(0.0);
                    summary.pad_left_doc += l_doc;
                    summary.pad_top_doc += t_doc;
                    pad_l += l_doc * snap.unit_scale;
                    pad_t += t_doc * snap.unit_scale;
                    pad_r += snap.dp_coord(*right).max(0.0);
                    pad_b += snap.dp_coord(*bottom).max(0.0);
                    has_pad = true;
                }
                RcModifier::Background {
                    flags,
                    color_id,
                    red,
                    green,
                    blue,
                    alpha,
                    shape_type,
                } => {
                    let color = resolve_modifier_color(
                        *flags, *color_id, *red, *green, *blue, *alpha, snap,
                    );
                    layer_div = layer_div.bg(color);
                    if *shape_type == 1 {
                        layer_div = layer_div.rounded_full();
                    }
                }
                RcModifier::Border {
                    flags,
                    color_id,
                    width,
                    rounded_corner,
                    red,
                    green,
                    blue,
                    alpha,
                    shape_type,
                } => {
                    // Paint Compose borders as an absolute perimeter overlay so they never consume
                    // Taffy content inset or shift child (x, y) positions.
                    let color = resolve_modifier_color(
                        *flags, *color_id, *red, *green, *blue, *alpha, snap,
                    );
                    let bw = snap.dp_coord(*width).max(0.5);
                    let rad = snap.dp_coord(*rounded_corner).max(0.0);
                    let mut border_el = div()
                        .absolute()
                        .inset_0()
                        .border(px(bw))
                        .border_color(color);
                    if *shape_type == 1 {
                        border_el = border_el.rounded_full();
                    } else if rad > 0.0 {
                        border_el = border_el.rounded(px(rad));
                    }
                    border_overlays.push(border_el);
                }
                RcModifier::ClipRect | RcModifier::ClipPath { .. } => {
                    layer_div = layer_div.overflow_hidden();
                }
                RcModifier::RoundedClipRect {
                    top_start,
                    top_end,
                    bottom_start,
                    bottom_end,
                } => {
                    layer_div = layer_div
                        .overflow_hidden()
                        .rounded_tl(px(snap.dp_coord(*top_start).max(0.0)))
                        .rounded_tr(px(snap.dp_coord(*top_end).max(0.0)))
                        .rounded_bl(px(snap.dp_coord(*bottom_start).max(0.0)))
                        .rounded_br(px(snap.dp_coord(*bottom_end).max(0.0)));
                }
                RcModifier::Offset { x, y } => {
                    let dx_doc = snap.dp_doc(*x);
                    let dy_doc = snap.dp_doc(*y);
                    summary.offset_x_doc += dx_doc;
                    summary.offset_y_doc += dy_doc;
                    let dx = dx_doc * snap.unit_scale;
                    let dy = dy_doc * snap.unit_scale;
                    if dx != 0.0 || dy != 0.0 {
                        layer_div = layer_div.relative().left(px(dx)).top(px(dy));
                    }
                }
                RcModifier::GraphicsLayer {
                    alpha,
                    translation_x,
                    translation_y,
                    shadow_elevation,
                    shape,
                    shape_radius,
                    ..
                } => {
                    if let Some(a) = alpha {
                        layer_div = layer_div.opacity(snap.float(*a).clamp(0.0, 1.0));
                    }
                    let tx_doc = translation_x.map(|w| snap.float(w)).unwrap_or(0.0);
                    let ty_doc = translation_y.map(|w| snap.float(w)).unwrap_or(0.0);
                    summary.offset_x_doc += tx_doc;
                    summary.offset_y_doc += ty_doc;
                    let tx = tx_doc * snap.unit_scale;
                    let ty = ty_doc * snap.unit_scale;
                    if tx != 0.0 || ty != 0.0 {
                        layer_div = layer_div.relative().left(px(tx)).top(px(ty));
                    }
                    if let Some(elev) = shadow_elevation {
                        let e = snap.coord(*elev);
                        if e > 0.5 {
                            layer_div = layer_div.shadow(vec![BoxShadow {
                                color: argb_with_alpha(0x3300_0000, 1.0),
                                offset: point(px(0.0), px(e * 0.4)),
                                blur_radius: px(e * 1.4),
                                spread_radius: px(0.0),
                                inset: false,
                            }]);
                        }
                    }
                    if *shape == Some(1) {
                        layer_div = layer_div.rounded_full().overflow_hidden();
                    } else if let Some(r) = shape_radius {
                        let rv = snap.coord(*r);
                        if rv > 0.0 {
                            layer_div = layer_div.rounded(px(rv)).overflow_hidden();
                        }
                    }
                }
                RcModifier::Scroll {
                    direction,
                    position,
                    ..
                } => {
                    let live_offset = snap
                        .runtime
                        .borrow()
                        .scroll_offsets
                        .get(&node.component_id)
                        .copied();
                    let pos_doc = live_offset.unwrap_or_else(|| snap.float(*position));
                    let pos_px = pos_doc * snap.unit_scale;
                    if *direction == 0 {
                        summary.scroll_y_doc = pos_doc;
                    } else {
                        summary.scroll_x_doc = pos_doc;
                    }
                    summary.scroll_axis = Some(*direction);
                    summary.scroll_var_id = position.reference_id();
                    scroll_spec = Some((*direction, pos_px, position.reference_id()));
                }
                RcModifier::Click { actions } => {
                    click_actions.extend(actions.iter().cloned());
                    summary.click_actions.extend(actions.iter().cloned());
                }
                RcModifier::MultiClick {
                    click_type: ctype,
                    actions,
                } => match *ctype {
                    click_type::LONG_PRESS => {
                        long_click_actions.extend(actions.iter().cloned());
                        summary.long_click_actions.extend(actions.iter().cloned());
                    }
                    click_type::DOUBLE_CLICK => {
                        double_click_actions.extend(actions.iter().cloned());
                        summary.double_click_actions.extend(actions.iter().cloned());
                    }
                    _ => {
                        click_actions.extend(actions.iter().cloned());
                        summary.click_actions.extend(actions.iter().cloned());
                    }
                },
                RcModifier::TouchDown { actions } => {
                    has_touch_actions = true;
                    summary.touch_down_actions.extend(actions.iter().cloned());
                }
                RcModifier::TouchUp { actions } => {
                    has_touch_actions = true;
                    summary.touch_up_actions.extend(actions.iter().cloned());
                }
                RcModifier::TouchCancel { actions } => {
                    summary.touch_cancel_actions.extend(actions.iter().cloned());
                }
                RcModifier::Marquee {
                    initial_delay_ms,
                    velocity,
                    ..
                } => {
                    layer_div = layer_div.overflow_hidden();
                    summary.marquee = Some((snap.float(*initial_delay_ms), snap.float(*velocity)));
                }
                RcModifier::Ripple
                | RcModifier::AlignBy { .. }
                | RcModifier::Visibility { .. }
                | RcModifier::ZIndex { .. }
                | RcModifier::CollapsiblePriority { .. } => {}
            }
        }

        if has_pad {
            layer_div = layer_div
                .pl(px(pad_l))
                .pt(px(pad_t))
                .pr(px(pad_r))
                .pb(px(pad_b));
        }

        if !border_overlays.is_empty() {
            layer_div = layer_div.relative();
        }

        let has_click_like = !click_actions.is_empty()
            || !double_click_actions.is_empty()
            || !long_click_actions.is_empty();
        let needs_stateful = scroll_spec.is_some() || has_click_like || has_touch_actions;

        if needs_stateful {
            let mut stateful = make_interactive(
                layer_div,
                node,
                layer_idx,
                scroll_spec,
                click_actions,
                long_click_actions,
                double_click_actions,
                has_touch_actions,
                snap,
                state,
                handles,
                counter,
            );
            stateful = stateful.child(current);
            for b in border_overlays {
                stateful = stateful.child(b);
            }
            current = stateful.into_any_element();
        } else {
            if is_innermost && matches!(node.kind, RcNodeKind::Canvas | RcNodeKind::Image { .. }) {
                layer_div = layer_div.overflow_hidden();
            }
            layer_div = layer_div.child(current);
            for b in border_overlays {
                layer_div = layer_div.child(b);
            }
            current = layer_div.into_any_element();
        }
    }

    (current, summary)
}

/// Makes a modifier layer interactive: scroll container, clicks, double clicks and long presses.
#[allow(clippy::too_many_arguments)]
fn make_interactive(
    layer_div: Div,
    node: &RcNode,
    layer_idx: usize,
    scroll_spec: Option<(i32, f32, Option<i32>)>,
    click_actions: Vec<RcAction>,
    long_click_actions: Vec<RcAction>,
    double_click_actions: Vec<RcAction>,
    has_touch_actions: bool,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
) -> Stateful<Div> {
    let has_click_like = !click_actions.is_empty()
        || !double_click_actions.is_empty()
        || !long_click_actions.is_empty();
    let el_id = next_id("rc-mod", node.component_id, counter);
    let mut stateful = layer_div.id(el_id);

    if let Some((dir, offset_px, pos_var_id)) = scroll_spec {
        let handle = handles.scroll.entry(node.component_id).or_default().clone();
        let desired = if dir == 0 {
            point(px(0.0), px(-offset_px))
        } else {
            point(px(-offset_px), px(0.0))
        };
        if (f32::from(handle.offset().x - desired.x)).abs() > 0.5
            || (f32::from(handle.offset().y - desired.y)).abs() > 0.5
        {
            handle.set_offset(desired);
        }
        stateful = if dir == 0 {
            stateful.overflow_y_scroll().track_scroll(&handle)
        } else {
            stateful.overflow_x_scroll().track_scroll(&handle)
        };
        let st = state.clone();
        let comp_id = node.component_id;
        let unit_scale = snap.unit_scale;
        let h_for_cb = handle.clone();
        stateful = stateful.on_scroll(move |ev: &ScrollEvent, _window, cx: &mut App| {
            let delta = match ev.delta {
                ScrollDelta::Lines(p) => point(px(p.x * 20.0), px(p.y * 20.0)),
                ScrollDelta::Pixels(p) => p,
            };
            let cur = h_for_cb.offset();
            let new_px = if dir == 0 {
                -(f32::from(cur.y) + f32::from(delta.y)).min(0.0)
            } else {
                -(f32::from(cur.x) + f32::from(delta.x)).min(0.0)
            };
            let new_doc = new_px / unit_scale;
            st.update(cx, |s, cx| {
                s.set_scroll_offset(comp_id, pos_var_id, new_doc, cx);
            });
        });
    }

    if has_click_like || has_touch_actions {
        stateful = stateful.cursor_pointer();
    }

    let long_press_state: Option<Rc<RefCell<LongPressTracker>>> = if !long_click_actions.is_empty()
    {
        let key = if node.component_id != 0 {
            LongPressKey::Component(node.component_id, layer_idx)
        } else {
            LongPressKey::Anonymous(node as *const RcNode as usize, layer_idx)
        };
        let tracker = handles.long_press.entry(key).or_default().clone();
        let down_tracker = tracker.clone();
        stateful = stateful.on_mouse_down(MouseButton::Left, move |_ev, _window, _cx: &mut App| {
            let mut slot = down_tracker.borrow_mut();
            slot.pressed_at = Some(Instant::now());
            slot.triggered = false;
        });
        let up_tracker = tracker.clone();
        let st = state.clone();
        stateful = stateful.on_mouse_up(MouseButton::Left, move |_ev, _window, cx: &mut App| {
            let triggered = {
                let mut slot = up_tracker.borrow_mut();
                if let Some(started) = slot.pressed_at.take()
                    && started.elapsed().as_millis() >= 400
                {
                    slot.triggered = true;
                    true
                } else {
                    false
                }
            };
            if triggered {
                st.update(cx, |s, cx| s.dispatch_actions(&long_click_actions, cx));
            }
        });
        Some(tracker)
    } else {
        None
    };

    if !click_actions.is_empty() || !double_click_actions.is_empty() {
        let st = state.clone();
        stateful = stateful.on_click(move |event: &ClickEvent, _window, cx: &mut App| {
            if let Some(ref lp) = long_press_state {
                let mut slot = lp.borrow_mut();
                if slot.triggered {
                    slot.triggered = false;
                    return;
                }
            }
            if event.click_count() >= 2 && !double_click_actions.is_empty() {
                st.update(cx, |s, cx| s.dispatch_actions(&double_click_actions, cx));
            } else if !click_actions.is_empty() {
                st.update(cx, |s, cx| s.dispatch_actions(&click_actions, cx));
            }
        });
    }
    stateful
}

fn children_request_fill_width(node: &RcNode) -> bool {
    flattened_children(node).iter().any(|child| {
        child.modifiers.iter().any(|m| {
            matches!(
                m,
                RcModifier::Width {
                    dim_type: dim_type::FILL | dim_type::FILL_PARENT_MAX_WIDTH,
                    ..
                }
            )
        }) || (!child
            .modifiers
            .iter()
            .any(|m| matches!(m, RcModifier::Width { .. }))
            && children_request_fill_width(child))
    })
}

fn children_request_fill_height(node: &RcNode) -> bool {
    flattened_children(node).iter().any(|child| {
        child.modifiers.iter().any(|m| {
            matches!(
                m,
                RcModifier::Height {
                    dim_type: dim_type::FILL | dim_type::FILL_PARENT_MAX_HEIGHT,
                    ..
                }
            )
        }) || (!child
            .modifiers
            .iter()
            .any(|m| matches!(m, RcModifier::Height { .. }))
            && children_request_fill_height(child))
    })
}

fn flattened_children(node: &RcNode) -> Vec<&RcNode> {
    let mut out = Vec::new();
    for child in &node.children {
        if matches!(child.kind, RcNodeKind::Content) && child.modifiers.is_empty() {
            out.extend(flattened_children(child));
        } else {
            out.push(child);
        }
    }
    out
}

fn resolve_visibility(node: &RcNode, snap: &RcFrameSnapshot) -> i32 {
    let mut result = visibility::VISIBLE;
    for m in &node.modifiers {
        if let RcModifier::Visibility { visibility_id } = m {
            let raw = snap.int_value(*visibility_id);
            result = if (raw & 32) == 32 {
                visibility::VISIBLE
            } else if (raw & 16) == 16 {
                visibility::GONE
            } else if (raw & 64) == 64 {
                visibility::INVISIBLE
            } else if raw == visibility::VISIBLE {
                visibility::VISIBLE
            } else if raw == visibility::INVISIBLE {
                visibility::INVISIBLE
            } else {
                visibility::GONE
            };
        }
    }
    result
}

fn resolve_modifier_color(
    flags: i32,
    color_id: i32,
    red: crate::wire::FloatWord,
    green: crate::wire::FloatWord,
    blue: crate::wire::FloatWord,
    alpha: crate::wire::FloatWord,
    snap: &RcFrameSnapshot,
) -> Hsla {
    if (flags & 2) != 0 {
        argb_to_hsla(snap.color_argb(color_id))
    } else {
        let argb = pack_argb(
            snap.float(alpha),
            snap.float(red),
            snap.float(green),
            snap.float(blue),
        );
        argb_to_hsla(argb)
    }
}

fn apply_main_axis_alignment(div: Div, pos: i32) -> Div {
    match pos {
        positioning::CENTER => div.justify_center(),
        positioning::END | positioning::BOTTOM => div.justify_end(),
        positioning::SPACE_BETWEEN => div.justify_between(),
        positioning::SPACE_AROUND => div.justify_around(),
        positioning::SPACE_EVENLY => div.justify_evenly(),
        _ => div.justify_start(),
    }
}

fn apply_cross_axis_alignment(div: Div, pos: i32) -> Div {
    match pos {
        positioning::CENTER => div.items_center(),
        positioning::END | positioning::BOTTOM => div.items_end(),
        _ => div.items_start(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn nested_shared_roots_add_their_ancestors_offsets() {
        // Pane at the marker origin, a container at x=50 inside it, and an element at x=10
        // inside the container.
        let entries = [
            (-1, "BoxLayout", 0),
            (-2, "BoxLayout", 1),
            (-3, "BoxLayout", 2),
        ];
        let origin = (5.0, 7.0);
        let pane = nested_root(&entries, &[], 0, origin, [0.0, 0.0, 100.0, 100.0]);
        let container = nested_root(&entries, &[pane], 1, origin, [50.0, 0.0, 40.0, 40.0]);
        let roots = [pane, container];
        let element = nested_root(&entries, &roots, 2, origin, [10.0, 2.0, 5.0, 5.0]);
        assert_eq!(element, (65.0, 9.0));
    }

    #[test]
    fn long_press_tracker_persists_across_rerender_lookups() {
        let mut handles = ViewHandles::default();
        let key = LongPressKey::Component(42, 0);

        // Render pass 1: mouse_down records press timestamp.
        let first_render_tracker = handles.long_press.entry(key).or_default().clone();
        let started = Instant::now() - Duration::from_millis(500);
        {
            let mut slot = first_render_tracker.borrow_mut();
            slot.pressed_at = Some(started);
            slot.triggered = false;
        }

        // Render pass 2 (e.g. animation tick or TouchDown re-render before mouse_up):
        // must retrieve the exact same tracker with `pressed_at` intact.
        let second_render_tracker = handles.long_press.entry(key).or_default().clone();
        assert!(Rc::ptr_eq(&first_render_tracker, &second_render_tracker));
        let mut slot = second_render_tracker.borrow_mut();
        let elapsed = slot
            .pressed_at
            .take()
            .expect("pressed_at must survive view re-render");
        assert!(elapsed.elapsed().as_millis() >= 400);
    }
}
