//! Rendering for documents laid out by the compositional measure engine (`FEATURE_MEASURE_VERSION`
//! 5, the AndroidX default). [`rc_player_core::layout`] computes every component's size, position
//! and modifier frames; this module turns that geometry into absolutely positioned GPUI elements,
//! so Taffy never sizes anything on this path.

use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap, HashSet};

use rc_player_core::expr::resolve_float;
use rc_player_core::layout::{self, Frame, LayoutHost, LayoutResult, NodeLayout, vis};

use super::*;
use rc_player_core::state::{RcRuntimeStore, RcStateLayoutState};

fn key(node: &RcNode) -> usize {
    node as *const RcNode as usize
}

/// Per-frame facts gathered before layout, in the order the legacy renderer evaluated them:
/// theme filters, conditional guards, node-level eval ops and each node's own visibility.
#[derive(Default)]
pub(super) struct Prepass {
    visibility: HashMap<usize, i32>,
    themed_out: HashSet<usize>,
    /// Direct children of a `StateLayout`, whose visibility it switches without a presence track.
    panes: HashSet<usize>,
    /// Shared elements outside their `StateLayout`'s active pane, by component id, filled in as
    /// the `StateLayout`s render (before their panes).
    shared: RefCell<HashMap<i32, SharedReport>>,
}

/// Walks the tree once, executing node-level eval ops and resolving visibility, so layout sees the
/// same variable values the components will be drawn with.
pub(super) fn prepass(root: &RcNode, snap: &RcFrameSnapshot) -> Prepass {
    let mut out = Prepass::default();
    walk(root, snap, &mut out, false);
    out
}

fn walk(node: &RcNode, snap: &RcFrameSnapshot, out: &mut Prepass, keep_children: bool) {
    if !snap.theme_matches(node.theme_filter) {
        out.themed_out.insert(key(node));
        out.visibility.insert(key(node), vis::GONE);
        return;
    }
    if let Some((uid, cond_type, left, right)) = node.conditional_guard {
        let ok = snap
            .runtime
            .borrow_mut()
            .evaluate_conditional(uid, cond_type, left, right);
        if !ok {
            out.visibility.insert(key(node), vis::GONE);
            return;
        }
    }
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
    let own = resolve_visibility(node, snap);
    out.visibility.insert(key(node), own);
    if vis::is_gone(own) && !keep_children && !held_visible(node, own, snap) {
        return;
    }
    // `StateLayout` and `FitBox` decide themselves which children are shown.
    let keep = matches!(
        node.kind,
        RcNodeKind::State { .. } | RcNodeKind::FitBox { .. }
    );
    if matches!(node.kind, RcNodeKind::State { .. }) {
        for pane in layout::layout_children(node) {
            out.panes.insert(key(pane));
        }
    }
    for child in &node.children {
        walk(child, snap, out, keep);
    }
}

/// [`LayoutHost`] backed by a frame snapshot and GPUI's text system. Layout units are GPUI
/// logical pixels.
pub(super) struct GpuiLayoutHost<'a> {
    pub snap: &'a RcFrameSnapshot,
    pub window: &'a mut Window,
    pub prepass: &'a Prepass,
    /// Font size each autosized text settled on in its last measure, so it paints at the size
    /// the layout was computed with.
    pub autosize: HashMap<usize, f32>,
}

/// Resolves a word the way AndroidX layout does: a NaN without an id is a plain `NaN` (an unset
/// value), not a reference to variable 0.
fn resolve_layout_float(word: FloatWord, snap: &RcFrameSnapshot) -> f32 {
    if word.reference_id() == Some(0) {
        f32::NAN
    } else {
        resolve_float(word, &snap.floats)
    }
}

/// Whether a `BEFORE` exit still lays the component out with its old visibility
/// (`getMeasureVisibility`), so its subtree is measured as it was.
fn held_visible(node: &RcNode, scheduled: i32, snap: &RcFrameSnapshot) -> bool {
    if node.component_id == 0 {
        return false;
    }
    let params =
        RcAnimParams::from_spec(node.animation_spec.as_ref(), snap.animations_enabled, |w| {
            snap.float(w)
        });
    let measured = snap
        .runtime
        .borrow()
        .measure_visibility(node.component_id, scheduled, &params);
    !vis::is_gone(measured)
}

fn scheduled_visibility(node: &RcNode, prepass: &Prepass) -> i32 {
    prepass
        .visibility
        .get(&key(node))
        .copied()
        .unwrap_or(vis::GONE)
}

/// The `AnimationSpec` the node's `ComponentAnimation` runs with this frame.
fn anim_params(node: &RcNode, snap: &RcFrameSnapshot, prepass: &Prepass) -> RcAnimParams {
    let mut params =
        RcAnimParams::from_spec(node.animation_spec.as_ref(), snap.animations_enabled, |w| {
            snap.float(w)
        });
    params.presence = !prepass.panes.contains(&key(node));
    params
}

fn bounded(max: f32) -> Option<f32> {
    (max.is_finite() && max < f32::MAX * 0.5).then_some(max)
}

impl LayoutHost for GpuiLayoutHost<'_> {
    fn dimension(&self, word: FloatWord) -> f32 {
        resolve_layout_float(word, self.snap) * self.snap.unit_scale
    }

    fn dp_dimension(&self, word: FloatWord) -> f32 {
        resolve_layout_float(word, self.snap) * self.snap.dp_scale
    }

    fn exact_dp(&self, word: FloatWord) -> f32 {
        resolve_layout_float(word, self.snap) * self.snap.exact_dp_scale()
    }

    fn value(&self, word: FloatWord) -> f32 {
        resolve_layout_float(word, self.snap)
    }

    fn int_value(&self, id: i32) -> i32 {
        self.snap.int_value(id)
    }

    fn visibility(&self, node: &RcNode) -> i32 {
        let scheduled = scheduled_visibility(node, self.prepass);
        if node.component_id == 0 {
            return scheduled;
        }
        // `Component.getMeasureVisibility`: a `BEFORE` animation holds the old visibility.
        self.snap.runtime.borrow().measure_visibility(
            node.component_id,
            scheduled,
            &anim_params(node, self.snap, self.prepass),
        )
    }

    fn text_size(
        &mut self,
        node: &RcNode,
        props: &RcTextProps,
        max_w: f32,
        max_h: f32,
    ) -> (f32, f32) {
        let el = text_element_for(props, None, self.snap);
        let (w, h, layout) = el.measure(bounded(max_w), bounded(max_h), self.window);
        if props.autosize {
            self.autosize.insert(key(node), layout.chosen_size);
        }
        (w, h)
    }

    fn text_max_word_width(&mut self, _node: &RcNode, props: &RcTextProps) -> f32 {
        text_element_for(props, None, self.snap).max_word_width(self.window)
    }

    /// The first line's baseline as the text element paints it. `ShapedLine::paint` centres the
    /// glyph box in the line, so the baseline sits at `(line_height - ascent - descent) / 2 +
    /// ascent`; autosized text uses the size its last measure settled on.
    fn text_baseline(&mut self, node: &RcNode, props: &RcTextProps) -> f32 {
        let el = text_element_for(props, None, self.snap);
        let size = self
            .autosize
            .get(&key(node))
            .copied()
            .unwrap_or(el.font_size);
        let (ascent, descent) = if el.ahem_metrics {
            // Ahem's ascent is 0.8 em and its descent 0.2 em.
            (size * 0.8, size * 0.2)
        } else {
            el.line_metrics(size, self.window)
        };
        painted_baseline(el.line_height(size), ascent, descent)
    }

    fn bitmap_size(&self, bitmap_id: i32) -> Option<(f32, f32)> {
        let scale = self.snap.unit_scale;
        self.snap
            .doc
            .bitmaps
            .get(&bitmap_id)
            .map(|bm| (bm.width as f32 * scale, bm.height as f32 * scale))
    }
}

/// Where `ShapedLine::paint` puts the baseline inside a line box of `line_height`.
fn painted_baseline(line_height: f32, ascent: f32, descent: f32) -> f32 {
    (line_height - ascent - descent) * 0.5 + ascent
}

pub(super) struct V5Context<'a> {
    pub snap: &'a Arc<RcFrameSnapshot>,
    pub state: &'a Entity<RcDocumentState>,
    pub layout: &'a LayoutResult,
    pub prepass: &'a Prepass,
    pub autosize: &'a HashMap<usize, f32>,
}

fn positioned(div: Div, f: Frame, dx: f32, dy: f32) -> Div {
    div.absolute()
        .left(px(f.x + dx))
        .top(px(f.y + dy))
        .w(px(f.w.max(0.0)))
        .h(px(f.h.max(0.0)))
}

fn gone_marker(node: &RcNode, cx: &V5Context) -> AnyElement {
    let mut entries = Vec::new();
    collect_subtree_ids(node, 0, &mut entries);
    let v5_top = (node.component_id != 0).then(|| {
        (
            anim_params(node, cx.snap, cx.prepass),
            scheduled_visibility(node, cx.prepass),
        )
    });
    let shared = {
        let reports = cx.prepass.shared.borrow();
        entries.iter().map(|e| reports.get(&e.0).copied()).collect()
    };
    RcGoneMarker {
        entries,
        snap: cx.snap.clone(),
        v5_top,
        shared,
    }
    .into_any_element()
}

/// Renders the document root into a `width` x `height` box.
pub(super) fn render_root(
    cx: &V5Context,
    handles: &mut ViewHandles,
    counter: &mut usize,
) -> AnyElement {
    render_node_v5(
        &cx.snap.doc.root,
        cx,
        handles,
        counter,
        RcVisibility::Visible,
        true,
    )
}

/// `StateLayout.findAnimatedComponents`: per `animationId`, the component carrying it in each
/// pane (the shared element's slots).
fn shared_slots<'n>(panes: &[&'n RcNode]) -> BTreeMap<i32, Vec<Option<&'n RcNode>>> {
    fn collect<'n>(node: &'n RcNode, out: &mut Vec<&'n RcNode>) {
        if node.animation_id() != -1 && node.component_id != 0 {
            out.push(node);
        }
        for child in &node.children {
            collect(child, out);
        }
    }
    let mut slots: BTreeMap<i32, Vec<Option<&'n RcNode>>> = BTreeMap::new();
    for (i, pane) in panes.iter().enumerate() {
        let mut animated = Vec::new();
        collect(pane, &mut animated);
        for c in animated {
            slots
                .entry(c.animation_id())
                .or_insert_with(|| vec![None; panes.len()])[i] = Some(c);
        }
    }
    slots
}

/// `StateLayout.isLayoutAnimating`: whether a component of the pane animates this frame.
///
/// The previous pane's components are about to be laid out GONE (`exiting`), which starts their
/// exits.
fn pane_animating(
    node: &RcNode,
    cx: &V5Context,
    rt: &RcRuntimeStore,
    exiting: bool,
    kept: &HashSet<i32>,
) -> bool {
    let scale = cx.snap.unit_scale;
    let layout = cx
        .layout
        .get(node)
        .filter(|l| l.measured && !l.is_gone())
        .map(|l| [l.x / scale, l.y / scale, l.w / scale, l.h / scale]);
    (node.component_id != 0 && rt.component_animating(node.component_id, layout, false))
        || node
            .children
            .iter()
            .any(|c| subtree_animating(c, cx, rt, exiting, kept))
}

fn subtree_animating(
    node: &RcNode,
    cx: &V5Context,
    rt: &RcRuntimeStore,
    exiting: bool,
    kept: &HashSet<i32>,
) -> bool {
    let scale = cx.snap.unit_scale;
    let layout = cx
        .layout
        .get(node)
        .filter(|l| l.measured && !l.is_gone())
        .map(|l| [l.x / scale, l.y / scale, l.w / scale, l.h / scale]);
    let exits = exiting && !kept.contains(&node.component_id);
    (node.component_id != 0 && rt.component_animating(node.component_id, layout, exits))
        || node
            .children
            .iter()
            .any(|c| subtree_animating(c, cx, rt, exiting, kept))
}

/// `StateLayout.measure` / `layout` for its shared elements: a switch seeds the new pane's
/// elements from the old ones (`seedCompositionalTransitionOrigin`), the old pane's elements are
/// laid out at the new box while the transition runs (`layoutPreviousTreeCompositional`), and
/// once the state has switched they take their visibility from the `StateLayout`.
fn state_layout_transition(node: &RcNode, index_id: i32, cx: &V5Context) {
    let snap = cx.snap;
    let panes = layout::layout_children(node);
    if panes.is_empty() || node.component_id == 0 {
        return;
    }
    let raw = if index_id != 0 {
        snap.int_value(index_id)
    } else {
        0
    };
    let current = if raw < 0 || raw as usize >= panes.len() {
        0
    } else {
        raw as usize
    };
    let slots = shared_slots(&panes);
    let mut rt = snap.runtime.borrow_mut();
    let live = !rt.freeze_simulation;
    let mut state =
        rt.state_layouts
            .get(&node.component_id)
            .copied()
            .unwrap_or(RcStateLayoutState {
                measured: current,
                ..Default::default()
            });
    if live && state.measured != current {
        for group in slots.values() {
            if let (Some(Some(cur)), Some(Some(prev))) =
                (group.get(current), group.get(state.measured))
                && cur.component_id != prev.component_id
            {
                rt.seed_component_transition(cur.component_id, prev.component_id);
            }
        }
        state.transition_from = Some(state.measured);
        state.measured = current;
        state.switched = true;
    }
    // Shared elements with a slot in the active pane are laid out there, not exited.
    let kept: HashSet<i32> = slots
        .values()
        .filter(|g| matches!(g.get(current), Some(Some(_))))
        .flat_map(|g| g.iter().flatten().map(|c| c.component_id))
        .collect();
    // `checkEndOfTransition`: the transition ends once neither pane animates
    // (`isLayoutAnimating`), judged after this frame's layout and tick.
    if live
        && let Some(from) = state.transition_from
        && ![current, from].into_iter().any(|i| {
            panes
                .get(i)
                .is_some_and(|p| pane_animating(p, cx, &rt, i != current, &kept))
        })
    {
        state.transition_from = None;
    }
    rt.state_layouts.insert(node.component_id, state);
    drop(rt);
    if !state.switched {
        return;
    }
    let scale = snap.unit_scale;
    let mut shared = cx.prepass.shared.borrow_mut();
    // The previous pane stays VISIBLE at its last box until the transition ends
    // (`checkEndOfTransition`).
    if let Some(pane) = state.transition_from.and_then(|from| panes.get(from))
        && pane.component_id != 0
        && state.transition_from != Some(current)
    {
        shared.insert(
            pane.component_id,
            SharedReport {
                drive: None,
                exit: None,
            },
        );
    }
    for group in slots.values() {
        let Some(Some(cur)) = group.get(current) else {
            continue;
        };
        let target = cx
            .layout
            .get(cur)
            .filter(|l| l.measured && !l.is_gone())
            .map(|l| [l.x / scale, l.y / scale, l.w / scale, l.h / scale]);
        // `layoutPreviousTreeCompositional` lays out every slot of a group the previous pane
        // holds, not only the previous pane's own element: each takes the measure the recopy gave
        // it, the active element's box.
        let laid_out = state
            .transition_from
            .is_some_and(|from| matches!(group.get(from), Some(Some(_))));
        for (i, c) in group.iter().enumerate() {
            let Some(c) = c else { continue };
            if i == current || c.component_id == cur.component_id {
                continue;
            }
            let drive = match target {
                Some(t) if laid_out => Some((t, anim_params(c, snap, cx.prepass))),
                _ => None,
            };
            shared.insert(c.component_id, SharedReport { drive, exit: None });
        }
    }
    // `markExitingComponentsCompositional`: the previous pane's components without a shared
    // element in the new pane are laid out GONE, so they play their exits.
    if let Some(pane) = state.transition_from.and_then(|from| panes.get(from))
        && state.transition_from != Some(current)
    {
        fn mark(node: &RcNode, cx: &V5Context, shared: &mut HashMap<i32, SharedReport>) {
            for child in &node.children {
                if child.component_id != 0 && !shared.contains_key(&child.component_id) {
                    shared.insert(
                        child.component_id,
                        SharedReport {
                            drive: None,
                            exit: Some(anim_params(child, cx.snap, cx.prepass)),
                        },
                    );
                }
                mark(child, cx, shared);
            }
        }
        mark(pane, cx, &mut shared);
    }
}

/// `ScrollModifierOperation.layout`: a scroll modifier whose `max` / `notchMax` are variables
/// receives the scroll range and the content dimension along its axis (`setVerticalScrollDimension`
/// / `setHorizontalScrollDimension`), in document units.
fn publish_scroll_dimensions(
    node: &RcNode,
    extent: layout::ScrollExtent,
    scale: f32,
    snap: &RcFrameSnapshot,
) {
    for m in &node.modifiers {
        let RcModifier::Scroll {
            direction,
            max,
            notch_max,
            ..
        } = m
        else {
            continue;
        };
        let (host, content) = if *direction == 0 {
            (extent.host_h, extent.content_h)
        } else {
            (extent.host_w, extent.content_w)
        };
        let mut rt = snap.runtime.borrow_mut();
        if let Some(id) = max.reference_id() {
            rt.floats.insert(id, (content - host).max(0.0) / scale);
        }
        if let Some(id) = notch_max.reference_id() {
            rt.floats.insert(id, content / scale);
        }
    }
}

fn render_node_v5(
    node: &RcNode,
    cx: &V5Context,
    handles: &mut ViewHandles,
    counter: &mut usize,
    inherited_vis: RcVisibility,
    is_root: bool,
) -> AnyElement {
    let snap = cx.snap;
    if cx.prepass.themed_out.contains(&key(node)) {
        return div().into_any_element();
    }
    let l: &NodeLayout = match cx.layout.get(node) {
        Some(l) if l.measured && !l.is_gone() => l,
        _ => return gone_marker(node, cx),
    };
    if let RcNodeKind::State { index_id, .. } = node.kind {
        state_layout_transition(node, index_id, cx);
    }
    if node.component_id != 0 && !snap.runtime.borrow().freeze_simulation {
        // `LayoutManager.layout`: a container coming back from GONE lays its children out afresh
        // (`prepareChildrenForAncestorEnterFromGone`) instead of animating from stale boxes.
        // `StateLayout` panes are switched, not laid out GONE.
        let mut rt = snap.runtime.borrow_mut();
        if !cx.prepass.panes.contains(&key(node)) && rt.layout_was_gone(node.component_id) {
            let mut entries = Vec::new();
            collect_subtree_ids(node, 0, &mut entries);
            let ids: Vec<i32> = entries.iter().skip(1).map(|e| e.0).collect();
            rt.reset_component_layouts(&ids);
        }
    }
    let own_vis = if vis::is_invisible(l.visibility) {
        RcVisibility::Invisible
    } else {
        RcVisibility::Visible
    };
    let effective_vis = if inherited_vis == RcVisibility::Invisible {
        RcVisibility::Invisible
    } else {
        own_vis
    };

    let content = positioned(div().flex().flex_col(), l.content, 0.0, 0.0);
    let content = fill_content(node, l, content, cx, handles, counter, effective_vis);
    let (layers, summary) = apply_modifier_frames(node, l, content, cx, handles, counter);

    let mut outer = if is_root {
        div().relative().w(px(l.w)).h(px(l.h))
    } else {
        positioned(
            div(),
            Frame {
                x: l.x,
                y: l.y,
                w: l.w,
                h: l.h,
            },
            0.0,
            0.0,
        )
    };
    if effective_vis == RcVisibility::Invisible {
        outer = outer.opacity(0.0);
    }
    let outer = outer.child(layers).into_any_element();

    if !is_root && node.component_id == 0 {
        return outer;
    }
    let scale = snap.unit_scale;
    let scroll_max = l
        .scroll
        .map(|s| {
            if s.vertical {
                s.content_h - s.host_h
            } else {
                s.content_w - s.host_w
            }
        })
        .unwrap_or(0.0)
        .max(0.0);
    if let Some(extent) = l.scroll
        && !snap.runtime.borrow().freeze_simulation
    {
        publish_scroll_dimensions(node, extent, scale, snap);
    }
    let (anim_enabled, anim_duration_ms, anim_easing) = match &node.animation_spec {
        Some(spec) => (
            spec.is_enabled(),
            snap.float(spec.motion_duration).max(0.0),
            spec.motion_easing_type,
        ),
        None => (true, 300.0, 1),
    };
    let offsets = node.modifiers.iter().fold((0.0, 0.0), |(x, y), m| match m {
        RcModifier::Offset { x: ox, y: oy } => (x + snap.dp_doc(*ox), y + snap.dp_doc(*oy)),
        _ => (x, y),
    });
    RcTrackedComponent {
        meta: RcTrackedComponentMeta {
            component_id: node.component_id,
            kind: node.androidx_kind(),
            is_root,
            visibility: effective_vis,
            content_inset_x: l.content.x / scale,
            content_inset_y: l.content.y / scale,
            // The node's own box is never shifted by its offset on this path.
            offset_x: 0.0,
            offset_y: 0.0,
            scroll_x: summary.scroll_x_doc,
            scroll_y: summary.scroll_y_doc,
            scroll_axis: summary.scroll_axis,
            scroll_var_id: summary.scroll_var_id,
            marquee: summary.marquee,
            anim_enabled,
            anim_duration_ms,
            anim_easing,
            click_actions: summary.click_actions,
            long_click_actions: summary.long_click_actions,
            double_click_actions: summary.double_click_actions,
            touch_down_actions: summary.touch_down_actions,
            touch_up_actions: summary.touch_up_actions,
            touch_cancel_actions: summary.touch_cancel_actions,
            layout_computes: node.layout_computes.clone(),
            v5: Some(V5Geometry {
                x: l.x / scale,
                y: l.y / scale,
                w: l.w / scale,
                h: l.h / scale,
                content_w: l.content.w / scale,
                content_h: l.content.h / scale,
                scroll_max: scroll_max / scale,
                content_x: l.content.x / scale,
                content_y: l.content.y / scale,
                shift_x: offsets.0 - summary.scroll_x_doc,
                shift_y: offsets.1 - summary.scroll_y_doc,
            }),
            v5_hit: Some(hit_info(node, l, snap)),
            v5_anim: Some(V5Anim {
                params: anim_params(node, snap, cx.prepass),
                measured: if vis::is_invisible(l.visibility) {
                    vis::INVISIBLE
                } else {
                    vis::VISIBLE
                },
                scheduled: scheduled_visibility(node, cx.prepass),
                inherited_invisible: inherited_vis == RcVisibility::Invisible,
            }),
        },
        snap: snap.clone(),
        child: outer,
    }
    .into_any_element()
}

/// `zIndex` and the live frames of the interactive modifiers, in document units relative to the
/// component's origin. As in `ComponentModifiers.getModifierLiveOrigin`, each frame is moved by
/// every `offset` declared before it.
fn hit_info(node: &RcNode, l: &NodeLayout, snap: &RcFrameSnapshot) -> V5Hit {
    let scale = snap.unit_scale;
    let mut hit = V5Hit {
        z_index: z_index(node, snap),
        frames: Vec::new(),
    };
    let (mut off_x, mut off_y) = (0.0, 0.0);
    for (i, m) in node.modifiers.iter().enumerate() {
        let (kind, actions) = match m {
            RcModifier::Offset { x, y } => {
                off_x += snap.dp_doc(*x);
                off_y += snap.dp_doc(*y);
                continue;
            }
            RcModifier::Click { actions } => (RcHitKind::Click, actions.clone()),
            RcModifier::MultiClick {
                click_type: ctype,
                actions,
            } => match *ctype {
                click_type::LONG_PRESS => (RcHitKind::LongPress, actions.clone()),
                click_type::DOUBLE_CLICK => (RcHitKind::DoubleClick, actions.clone()),
                _ => (RcHitKind::Click, actions.clone()),
            },
            RcModifier::TouchDown { .. }
            | RcModifier::TouchUp { .. }
            | RcModifier::TouchCancel { .. } => (RcHitKind::Touch, Vec::new()),
            _ => continue,
        };
        let Some(f) = l.frames.get(i) else {
            continue;
        };
        hit.frames.push(RcHitFrame {
            x: f.x / scale + off_x,
            y: f.y / scale + off_y,
            w: f.w / scale,
            h: f.h / scale,
            kind,
            actions,
        });
    }
    hit
}

/// The value of the first `zIndex` modifier, if any.
fn z_index(node: &RcNode, snap: &RcFrameSnapshot) -> Option<f32> {
    node.modifiers.iter().find_map(|m| match m {
        RcModifier::ZIndex { value } => Some(snap.float(*value)),
        _ => None,
    })
}

/// Draw commands painted behind a container's children: its own and those of the transparent
/// `LayoutContent` / `CanvasContent` wrappers under it.
fn collect_draws(node: &RcNode, draws: &mut Vec<RcDrawCommand>, owners: &mut Vec<i32>) {
    owners.push(node.component_id);
    draws.extend(node.draw_commands.iter().cloned());
    for child in &node.children {
        if matches!(child.kind, RcNodeKind::Content | RcNodeKind::CanvasContent) {
            collect_draws(child, draws, owners);
        }
    }
}

fn fill_content(
    node: &RcNode,
    l: &NodeLayout,
    mut content: Div,
    cx: &V5Context,
    handles: &mut ViewHandles,
    counter: &mut usize,
    effective_vis: RcVisibility,
) -> Div {
    let snap = cx.snap;
    match &node.kind {
        RcNodeKind::Text(props) => {
            let mut el = text_element_for(props, None, snap);
            el.fill = Some((l.content.w, l.content.h));
            if let Some(&size) = cx.autosize.get(&key(node)) {
                el.font_size = size;
                el.autosize = false;
            }
            return content.child(el);
        }
        RcNodeKind::Image {
            bitmap_id,
            scale_type,
            alpha,
        } => {
            let opacity = snap.float(*alpha).clamp(0.0, 1.0);
            if let Some(render_image) = snap.images.get(bitmap_id) {
                let fit = match scale_type {
                    0 => ObjectFit::None,
                    1 => ObjectFit::ScaleDown,
                    2..=4 => ObjectFit::Contain,
                    5 => ObjectFit::Cover,
                    6 => ObjectFit::Fill,
                    _ => ObjectFit::Contain,
                };
                // Explicit pixel sizes: with relative sizes Taffy resolves the image's height
                // from its aspect ratio instead of the content box.
                return content.overflow_hidden().flex().flex_col().child(
                    img(render_image.clone())
                        .object_fit(fit)
                        .opacity(opacity)
                        .w(px(l.content.w.max(0.0)))
                        .h(px(l.content.h.max(0.0))),
                );
            }
            return content.child(
                div()
                    .size_full()
                    .bg(argb_to_hsla(0x2264_748b))
                    .flex()
                    .items_center()
                    .justify_center()
                    .text_xs()
                    .text_color(argb_to_hsla(0xff64_748b))
                    .child(format!("[Img #{bitmap_id}]")),
            );
        }
        RcNodeKind::RcDoc { url_id } => {
            return content.child(render_embedded_rc_doc(
                *url_id, snap, cx.state, handles, counter,
            ));
        }
        RcNodeKind::Custom { config_id } => {
            return content.child(
                div()
                    .px_2()
                    .py_1()
                    .rounded_sm()
                    .border_1()
                    .border_color(argb_to_hsla(0x88f5_9e0b))
                    .bg(argb_to_hsla(0x22f5_9e0b))
                    .text_xs()
                    .text_color(argb_to_hsla(0xffb4_5309))
                    .child(format!("[Custom #{config_id}]")),
            );
        }
        _ => {}
    }

    let mut draws = Vec::new();
    let mut owners = Vec::new();
    collect_draws(node, &mut draws, &mut owners);
    let is_canvas = matches!(node.kind, RcNodeKind::Canvas | RcNodeKind::CanvasContent);
    if is_canvas {
        let canvas_id = next_id("rc-canvas", node.component_id, counter);
        let mut style = Style::default();
        style.size.width = Length::Definite(relative(1.0));
        style.size.height = Length::Definite(relative(1.0));
        content = content
            .child(RcCanvasElement::new(canvas_id, owners, draws, snap.clone(), style).unclipped());
    } else if !draws.is_empty() {
        content = content.child(
            make_overlay_canvas(node.component_id, owners, draws, snap, counter).unclipped(),
        );
    }
    let mut children: Vec<&RcNode> = layout::layout_children(node)
        .into_iter()
        .filter(|c| !matches!(c.kind, RcNodeKind::CanvasContent))
        .collect();
    // `LayoutComponent.getSortedZIndexChildren`: once any child has a `zIndex`, children paint in
    // ascending z order, ties keeping declaration order.
    let z: Vec<Option<f32>> = children.iter().map(|c| z_index(c, snap)).collect();
    if z.iter().any(Option::is_some) {
        let mut order: Vec<usize> = (0..children.len()).collect();
        order.sort_by(|&a, &b| {
            let za = z[a].unwrap_or(0.0);
            let zb = z[b].unwrap_or(0.0);
            za.partial_cmp(&zb).unwrap_or(std::cmp::Ordering::Equal)
        });
        children = order.into_iter().map(|i| children[i]).collect();
    }
    for child in children {
        content = content.child(render_node_v5(
            child,
            cx,
            handles,
            counter,
            effective_vis,
            false,
        ));
    }
    content
}

/// One element wrapping everything after a modifier, at that modifier's frame.
enum Level {
    Modifier(usize),
    /// The scrolled content of the preceding scroll modifier.
    ScrollContent,
}

fn is_layered(m: &RcModifier) -> bool {
    matches!(
        m,
        RcModifier::Background { .. }
            | RcModifier::Border { .. }
            | RcModifier::ClipRect
            | RcModifier::ClipPath { .. }
            | RcModifier::RoundedClipRect { .. }
            | RcModifier::Offset { .. }
            | RcModifier::GraphicsLayer { .. }
            | RcModifier::Scroll { .. }
            | RcModifier::Click { .. }
            | RcModifier::MultiClick { .. }
            | RcModifier::Marquee { .. }
    )
}

/// Wraps `content` in one absolutely positioned layer per drawing / clipping / interactive
/// modifier, each at the frame the engine bound for it.
fn apply_modifier_frames(
    node: &RcNode,
    l: &NodeLayout,
    content: Div,
    cx: &V5Context,
    handles: &mut ViewHandles,
    counter: &mut usize,
) -> (AnyElement, ModifierSummary) {
    let snap = cx.snap;
    let summary = summarize(node, snap);
    let mut levels: Vec<(Level, Frame)> = Vec::new();
    for (i, m) in node.modifiers.iter().enumerate() {
        if !is_layered(m) {
            continue;
        }
        let Some(&f) = l.frames.get(i) else { continue };
        levels.push((Level::Modifier(i), f));
        if let (RcModifier::Scroll { .. }, Some(s)) = (m, l.scroll) {
            levels.push((
                Level::ScrollContent,
                Frame {
                    x: f.x,
                    y: f.y,
                    w: s.content_w,
                    h: s.content_h,
                },
            ));
        }
    }

    // Origins of each level's parent, outermost first.
    let parents: Vec<Frame> = std::iter::once(Frame::default())
        .chain(levels.iter().map(|(_, f)| *f))
        .collect();
    let innermost = parents[levels.len()];

    // `content` is positioned relative to the node; re-base it onto the innermost level.
    let mut current = content
        .left(px(l.content.x - innermost.x))
        .top(px(l.content.y - innermost.y))
        .into_any_element();

    // The rounded clip enclosing each level: GPUI clips children to a rectangle only, so a
    // background or border drawn at the clip's frame takes the clip's corner radii instead.
    let mut rounding: Vec<Option<[f32; 4]>> = Vec::with_capacity(levels.len());
    let mut active: Option<(Frame, [f32; 4])> = None;
    for (level, frame) in &levels {
        rounding.push(active.filter(|(f, _)| f == frame).map(|(_, r)| r));
        if let Level::Modifier(i) = level
            && let Some(r) = clip_radii(&node.modifiers[*i], *frame, snap)
        {
            active = Some((*frame, r));
        }
    }

    for (idx, (level, frame)) in levels.iter().enumerate().rev() {
        let parent = parents[idx];
        let rel = Frame {
            x: frame.x - parent.x,
            y: frame.y - parent.y,
            w: frame.w,
            h: frame.h,
        };
        current = match *level {
            Level::ScrollContent => positioned(
                div(),
                Frame {
                    x: 0.0,
                    y: 0.0,
                    ..rel
                },
                0.0,
                0.0,
            )
            .child(current)
            .into_any_element(),
            Level::Modifier(i) => build_layer(
                node,
                i,
                rel,
                rounding[idx],
                current,
                snap,
                cx.state,
                handles,
                counter,
            ),
        };
    }
    (current, summary)
}

#[allow(clippy::too_many_arguments)]
fn build_layer(
    node: &RcNode,
    index: usize,
    rel: Frame,
    rounding: Option<[f32; 4]>,
    inner: AnyElement,
    snap: &Arc<RcFrameSnapshot>,
    state: &Entity<RcDocumentState>,
    handles: &mut ViewHandles,
    counter: &mut usize,
) -> AnyElement {
    let m = &node.modifiers[index];
    let us = snap.unit_scale;
    let mut dx = 0.0;
    let mut dy = 0.0;
    match m {
        RcModifier::Offset { x, y } => {
            dx = snap.dp_coord(*x);
            dy = snap.dp_coord(*y);
        }
        RcModifier::GraphicsLayer {
            translation_x,
            translation_y,
            ..
        } => {
            dx = translation_x.map(|w| snap.float(w)).unwrap_or(0.0) * us;
            dy = translation_y.map(|w| snap.float(w)).unwrap_or(0.0) * us;
        }
        _ => {}
    }
    let mut layer = positioned(div(), rel, dx, dy);
    let mut border: Option<Div> = None;
    match m {
        RcModifier::Background {
            flags,
            color_id,
            red,
            green,
            blue,
            alpha,
            shape_type,
        } => {
            let color =
                resolve_modifier_color(*flags, *color_id, *red, *green, *blue, *alpha, snap);
            layer = layer.bg(color);
            if *shape_type == 1 {
                layer = layer.rounded_full();
            } else if let Some(r) = rounding {
                layer = round(layer, r);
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
            let color =
                resolve_modifier_color(*flags, *color_id, *red, *green, *blue, *alpha, snap);
            let bw = snap.dp_coord(*width).max(0.5);
            let rad = snap.dp_coord(*rounded_corner).max(0.0);
            let mut b = div()
                .absolute()
                .inset_0()
                .border(px(bw))
                .border_color(color);
            if *shape_type == 1 {
                b = b.rounded_full();
            } else if rad > 0.0 {
                b = b.rounded(px(rad));
            } else if let Some(r) = rounding {
                b = round(b, r);
            }
            border = Some(b);
        }
        RcModifier::ClipRect | RcModifier::ClipPath { .. } | RcModifier::Marquee { .. } => {
            layer = layer.overflow_hidden();
        }
        RcModifier::RoundedClipRect {
            top_start,
            top_end,
            bottom_start,
            bottom_end,
        } => {
            layer = layer
                .overflow_hidden()
                .rounded_tl(px(snap.dp_coord(*top_start).max(0.0)))
                .rounded_tr(px(snap.dp_coord(*top_end).max(0.0)))
                .rounded_bl(px(snap.dp_coord(*bottom_start).max(0.0)))
                .rounded_br(px(snap.dp_coord(*bottom_end).max(0.0)));
        }
        RcModifier::GraphicsLayer {
            alpha,
            shadow_elevation,
            shape,
            shape_radius,
            ..
        } => {
            if let Some(a) = alpha {
                layer = layer.opacity(snap.float(*a).clamp(0.0, 1.0));
            }
            if let Some(elev) = shadow_elevation {
                let e = snap.coord(*elev);
                if e > 0.5 {
                    layer = layer.shadow(vec![BoxShadow {
                        color: argb_with_alpha(0x3300_0000, 1.0),
                        offset: point(px(0.0), px(e * 0.4)),
                        blur_radius: px(e * 1.4),
                        spread_radius: px(0.0),
                        inset: false,
                    }]);
                }
            }
            if *shape == Some(1) {
                layer = layer.rounded_full().overflow_hidden();
            } else if let Some(r) = shape_radius {
                let rv = snap.coord(*r);
                if rv > 0.0 {
                    layer = layer.rounded(px(rv)).overflow_hidden();
                }
            }
        }
        RcModifier::Scroll {
            direction,
            position,
            ..
        } => {
            let pos_doc = scroll_position(node, *position, snap);
            let stateful = make_interactive(
                layer,
                node,
                index,
                Some((*direction, pos_doc * us, position.reference_id())),
                Vec::new(),
                Vec::new(),
                Vec::new(),
                false,
                snap,
                state,
                handles,
                counter,
            );
            return stateful.child(inner).into_any_element();
        }
        RcModifier::Click { actions } => {
            return make_interactive(
                layer,
                node,
                index,
                None,
                actions.clone(),
                Vec::new(),
                Vec::new(),
                false,
                snap,
                state,
                handles,
                counter,
            )
            .child(inner)
            .into_any_element();
        }
        RcModifier::MultiClick {
            click_type: ctype,
            actions,
        } => {
            let (click, long, double) = match *ctype {
                click_type::LONG_PRESS => (Vec::new(), actions.clone(), Vec::new()),
                click_type::DOUBLE_CLICK => (Vec::new(), Vec::new(), actions.clone()),
                _ => (actions.clone(), Vec::new(), Vec::new()),
            };
            return make_interactive(
                layer, node, index, None, click, long, double, false, snap, state, handles, counter,
            )
            .child(inner)
            .into_any_element();
        }
        _ => {}
    }
    layer = layer.child(inner);
    if let Some(b) = border {
        layer = layer.child(b);
    }
    layer.into_any_element()
}

fn round(div: Div, r: [f32; 4]) -> Div {
    div.rounded_tl(px(r[0]))
        .rounded_tr(px(r[1]))
        .rounded_bl(px(r[2]))
        .rounded_br(px(r[3]))
}

/// Corner radii (top-left, top-right, bottom-left, bottom-right) of a rounded clip modifier.
fn clip_radii(m: &RcModifier, frame: Frame, snap: &RcFrameSnapshot) -> Option<[f32; 4]> {
    match m {
        RcModifier::RoundedClipRect {
            top_start,
            top_end,
            bottom_start,
            bottom_end,
        } => Some([
            snap.dp_coord(*top_start).max(0.0),
            snap.dp_coord(*top_end).max(0.0),
            snap.dp_coord(*bottom_start).max(0.0),
            snap.dp_coord(*bottom_end).max(0.0),
        ]),
        RcModifier::GraphicsLayer { shape: Some(1), .. } => Some([frame.w.min(frame.h) * 0.5; 4]),
        RcModifier::GraphicsLayer {
            shape_radius: Some(r),
            ..
        } => {
            let rv = snap.coord(*r);
            (rv > 0.0).then_some([rv; 4])
        }
        _ => None,
    }
}

fn scroll_position(node: &RcNode, position: FloatWord, snap: &RcFrameSnapshot) -> f32 {
    let live = snap
        .runtime
        .borrow()
        .scroll_offsets
        .get(&node.component_id)
        .copied();
    live.unwrap_or_else(|| snap.float(position))
}

/// The tracker-facing facts of a modifier chain: scroll, marquee and click handlers.
fn summarize(node: &RcNode, snap: &RcFrameSnapshot) -> ModifierSummary {
    let mut s = ModifierSummary::default();
    for m in &node.modifiers {
        match m {
            RcModifier::Scroll {
                direction,
                position,
                ..
            } => {
                let pos = scroll_position(node, *position, snap);
                if *direction == 0 {
                    s.scroll_y_doc = pos;
                } else {
                    s.scroll_x_doc = pos;
                }
                s.scroll_axis = Some(*direction);
                s.scroll_var_id = position.reference_id();
            }
            RcModifier::Click { actions } => s.click_actions.extend(actions.iter().cloned()),
            RcModifier::MultiClick {
                click_type: ctype,
                actions,
            } => match *ctype {
                click_type::LONG_PRESS => s.long_click_actions.extend(actions.iter().cloned()),
                click_type::DOUBLE_CLICK => s.double_click_actions.extend(actions.iter().cloned()),
                _ => s.click_actions.extend(actions.iter().cloned()),
            },
            RcModifier::TouchDown { actions } => {
                s.touch_down_actions.extend(actions.iter().cloned())
            }
            RcModifier::TouchUp { actions } => s.touch_up_actions.extend(actions.iter().cloned()),
            RcModifier::TouchCancel { actions } => {
                s.touch_cancel_actions.extend(actions.iter().cloned())
            }
            RcModifier::Marquee {
                initial_delay_ms,
                velocity,
                ..
            } => {
                s.marquee = Some((snap.float(*initial_delay_ms), snap.float(*velocity)));
            }
            _ => {}
        }
    }
    s
}

#[cfg(test)]
mod tests {
    use super::{RcFrameSnapshot, key, painted_baseline, prepass};
    use crate::state::RcDocumentState;
    use rc_player_core::layout::vis;
    use rc_player_core::model::{RcAnimationSpec, RcDocument, RcModifier, RcNode, RcNodeKind};
    use rc_player_core::state::{RcAnimParams, anim_sequence};
    use rc_player_core::wire::FloatWord;
    use std::sync::Arc;

    /// `Box(-3, visibility from integer 100, BEFORE exit) { Box(-4) }`.
    fn held_doc() -> (RcDocumentState, RcAnimationSpec) {
        let spec = RcAnimationSpec {
            animation_id: 1,
            motion_duration: FloatWord::literal(300.0),
            motion_easing_type: 4,
            visibility_duration: FloatWord::literal(300.0),
            visibility_easing_type: 4,
            enter_animation: 0,
            exit_animation: 1 | (anim_sequence::BEFORE << 8),
            enter_function_id: -1,
            exit_function_id: -1,
        };
        let mut parent = RcNode::new(-3, RcNodeKind::Box { h_pos: 1, v_pos: 4 });
        parent
            .modifiers
            .push(RcModifier::Visibility { visibility_id: 100 });
        parent.animation_spec = Some(spec.clone());
        parent
            .children
            .push(RcNode::new(-4, RcNodeKind::Box { h_pos: 1, v_pos: 4 }));
        let mut doc = RcDocument::default();
        doc.root.children.push(parent);
        (RcDocumentState::new(Arc::new(doc)), spec)
    }

    fn snapshot(state: &RcDocumentState, visibility: i32) -> RcFrameSnapshot {
        state
            .runtime()
            .borrow_mut()
            .integers
            .insert(100, visibility);
        state.read_current_snapshot()
    }

    #[test]
    fn a_before_exit_keeps_the_held_subtree_visible() {
        let (state, spec) = held_doc();
        let params = RcAnimParams::from_spec(Some(&spec), true, |w| w.as_f32());
        let child_of = |snap: &RcFrameSnapshot| {
            let root = &snap.doc.root;
            let pass = prepass(root, snap);
            let child = &root.children[0].children[0];
            pass.visibility.get(&key(child)).copied()
        };
        // Laid out visible, then scheduled GONE: the BEFORE exit holds the parent's layout, so
        // its child is still measured with its own visibility.
        state.runtime().borrow_mut().apply_component_layout(
            -3,
            Some([0.0, 0.0, 10.0, 10.0]),
            vis::VISIBLE,
            vis::VISIBLE,
            &params,
        );
        assert_eq!(child_of(&snapshot(&state, vis::GONE)), Some(vis::VISIBLE));
        // Without a hold the GONE subtree is not visited.
        state.runtime().borrow_mut().component_anims.clear();
        assert_eq!(child_of(&snapshot(&state, vis::GONE)), None);
    }

    #[test]
    fn baseline_follows_the_painted_line_box() {
        // Ahem at 20px with no leading: the baseline is the 0.8 em ascent.
        assert_eq!(painted_baseline(20.0, 16.0, 4.0), 16.0);
        // Extra leading is split above and below the glyph box.
        assert_eq!(painted_baseline(30.0, 16.0, 4.0), 21.0);
    }
}
