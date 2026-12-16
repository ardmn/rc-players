//! Remote Compose measure version 5 (`COMPOSITIONAL_MEASURE`): a pure-Rust port of AndroidX's
//! `CompositionalMeasurePolicy`, `CompositionalLinearMeasure` and the per-layout-manager
//! `measureInnerCompositional` / `placeChildrenCompositional` overrides.
//!
//! AndroidX tip-of-tree made version 5 the default: a document that does not declare
//! `FEATURE_MEASURE_VERSION` (header key 17) is measured compositionally, and only a document that
//! declares 0..4 keeps the earlier behaviour. Under version 5 every modifier wraps the inner
//! measurement in declaration order, the way Jetpack Compose's `NodeChain` does:
//!
//! - `padding` shrinks the incoming constraints and adds itself back on the way out;
//! - `width` / `height` / `widthIn` / `heightIn` narrow the constraints in order, so
//!   `width(50).widthIn(100, 200)` stays 50 while `widthIn(100, 200).width(50)` is 100;
//! - `fillMax*(f)` takes `max * f` of the current finite constraint;
//! - `scroll` lifts the scroll axis to unbounded;
//! - row / column weights share what is left after the fixed children *and* the spacing.
//!
//! The engine is UI-framework agnostic: the host resolves variables, visibility, text and bitmap
//! metrics through [`LayoutHost`], and reads the result per node from [`LayoutResult`].

use std::collections::{HashMap, HashSet};

use crate::model::{RcModifier, RcNode, RcNodeKind, RcTextProps};
use crate::wire::{FloatWord, dim_type, positioning};

/// `LayoutManager.COMPOSITIONAL_MEASURE`.
pub const COMPOSITIONAL_MEASURE: i32 = 5;
/// `LayoutManager.DEFAULT_MEASURE_TYPE`: what a document that does not declare
/// `FEATURE_MEASURE_VERSION` is measured with.
pub const DEFAULT_MEASURE_VERSION: i32 = COMPOSITIONAL_MEASURE;

/// `CompositionalMeasurePolicy.UNBOUNDED_THRESHOLD`.
const UNBOUNDED_THRESHOLD: f32 = f32::MAX * 0.5;
const INF: f32 = f32::MAX;
/// `AlignByModifierOperation.ID_FIRST_BASELINE` / `ID_LAST_BASELINE` (NaN-encoded ids).
const ALIGN_FIRST_BASELINE: i32 = 1;
const ALIGN_LAST_BASELINE: i32 = 2;

/// `Component.Visibility` values, including the measure-time overrides.
pub mod vis {
    pub const GONE: i32 = 0;
    pub const VISIBLE: i32 = 1;
    pub const INVISIBLE: i32 = 2;
    pub const OVERRIDE_GONE: i32 = 16;
    pub const OVERRIDE_VISIBLE: i32 = 32;
    pub const OVERRIDE_INVISIBLE: i32 = 64;
    pub const CLEAR_OVERRIDE: i32 = 128;

    pub fn is_gone(v: i32) -> bool {
        if (v >> 4) > 0 {
            return (v & OVERRIDE_GONE) == OVERRIDE_GONE;
        }
        v == GONE
    }

    pub fn is_invisible(v: i32) -> bool {
        if (v >> 4) > 0 {
            return (v & OVERRIDE_INVISIBLE) == OVERRIDE_INVISIBLE;
        }
        v == INVISIBLE
    }

    pub fn has_override(v: i32) -> bool {
        (v >> 4) > 0
    }

    pub fn clear_override(v: i32) -> i32 {
        v & 15
    }

    pub fn add(v: i32, visibility: i32) -> i32 {
        let base = v & 15;
        let over = visibility & !15;
        if (over & CLEAR_OVERRIDE) == CLEAR_OVERRIDE {
            return base;
        }
        base | over
    }
}

/// Everything the engine needs from the player that owns the document.
pub trait LayoutHost {
    /// Resolves a (possibly variable-backed) dimension word into layout units. Values are not
    /// sanitized: the engine treats negatives as "unspecified" and huge values as unbounded.
    fn dimension(&self, word: FloatWord) -> f32;
    /// Resolves a dp-typed length (sizes, padding, `spacedBy`, `widthIn` / `heightIn` bounds) into
    /// layout units. A `DENSITY_BEHAVIOR_DP` document multiplies these by the density in AndroidX;
    /// other documents keep them in document units, so the default is [`Self::dimension`].
    fn dp_dimension(&self, word: FloatWord) -> f32 {
        self.dimension(word)
    }
    /// Resolves an `EXACT_DP` size into layout units.
    fn exact_dp(&self, word: FloatWord) -> f32 {
        self.value(word)
    }
    /// Resolves a unitless word (fill fractions, weights, priorities).
    fn value(&self, word: FloatWord) -> f32;
    /// Resolves an integer variable (`StateLayout` index).
    fn int_value(&self, id: i32) -> i32;
    /// The component's own scheduled visibility (`GONE` / `VISIBLE` / `INVISIBLE`), with theme
    /// filters and failed conditional guards reported as `GONE`.
    fn visibility(&self, node: &RcNode) -> i32;
    /// Natural `(width, height)` of a text component laid out within `max_width` x `max_height`
    /// (`f32::MAX` when unbounded), before the engine clamps it into the constraints.
    fn text_size(
        &mut self,
        node: &RcNode,
        props: &RcTextProps,
        max_w: f32,
        max_h: f32,
    ) -> (f32, f32);
    /// Width of the widest whitespace-delimited word (`IntrinsicSize.Min` of wrapping text).
    fn text_max_word_width(&mut self, node: &RcNode, props: &RcTextProps) -> f32;
    /// Natural size of a bitmap in layout units.
    fn bitmap_size(&self, bitmap_id: i32) -> Option<(f32, f32)>;
    /// Distance from the top of a text component to its first baseline (`mBaseline`).
    fn text_baseline(&mut self, _node: &RcNode, _props: &RcTextProps) -> f32 {
        0.0
    }
}

/// A rectangle relative to the component's own origin.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Frame {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

/// Scroll host / content extents bound by a `scroll` modifier.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct ScrollExtent {
    pub horizontal: bool,
    pub vertical: bool,
    pub host_w: f32,
    pub content_w: f32,
    pub host_h: f32,
    pub content_h: f32,
}

/// The measured geometry of one component (`ComponentMeasure` plus the modifier frames).
#[derive(Debug, Clone, Default)]
pub struct NodeLayout {
    /// Position relative to the parent's content box.
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    /// Measure visibility, including `OVERRIDE_*` bits.
    pub visibility: i32,
    pub self_hidden: bool,
    /// The content box (where children are placed), relative to this component's origin.
    pub content: Frame,
    /// One frame per entry of `node.modifiers`, relative to this component's origin.
    pub frames: Vec<Frame>,
    /// Extents of the scroll modifier, if any.
    pub scroll: Option<ScrollExtent>,
    /// Whether this component went through `measure` in the last pass.
    pub measured: bool,
}

impl NodeLayout {
    pub fn is_gone(&self) -> bool {
        vis::is_gone(self.visibility)
    }
}

/// The result of one layout pass, addressed by node identity.
#[derive(Debug, Default)]
pub struct LayoutResult {
    nodes: HashMap<usize, NodeLayout>,
}

impl LayoutResult {
    pub fn get(&self, node: &RcNode) -> Option<&NodeLayout> {
        self.nodes.get(&key(node))
    }

    pub fn len(&self) -> usize {
        self.nodes.len()
    }

    pub fn is_empty(&self) -> bool {
        self.nodes.is_empty()
    }
}

/// State that survives between layout passes (AndroidX keeps it on the components).
#[derive(Debug, Default)]
pub struct LayoutMemory {
    /// `mTextW` / `mTextH` of each text component from its last measure.
    text: HashMap<usize, (f32, f32)>,
}

/// Lays out the document tree rooted at `root` (a `RootLayoutComponent`) into a viewport.
pub fn layout_document<H: LayoutHost>(
    root: &RcNode,
    width: f32,
    height: f32,
    host: &mut H,
    memory: &mut LayoutMemory,
) -> LayoutResult {
    let mut engine = Engine {
        host,
        memory,
        m: HashMap::new(),
        flow_rows: HashMap::new(),
        forced_visible: HashSet::new(),
        vp_w: width,
        vp_h: height,
    };
    engine.layout_root(root, width, height);
    LayoutResult { nodes: engine.m }
}

fn key(node: &RcNode) -> usize {
    node as *const RcNode as usize
}

/// `CompositionalMeasurePolicy.sanitizeNonNegative`.
fn sanitize(v: f32) -> f32 {
    if v > 0.0 && v <= f32::MAX { v } else { 0.0 }
}

fn is_unbounded(max: f32) -> bool {
    max >= UNBOUNDED_THRESHOLD
}

/// `CompositionalMeasurePolicy.clampAxis`.
pub fn clamp_axis(min: f32, max: f32, value: f32) -> f32 {
    let v = if value > min { value } else { min };
    if !is_unbounded(max) {
        return if v > max { max } else { v };
    }
    if v <= f32::MAX { v } else { min }
}

fn clamp_fill_fraction(v: f32) -> f32 {
    if v < 1.0 {
        if v > 0.0 { v } else { 0.0 }
    } else {
        1.0
    }
}

fn shrink_axis(lo: f32, hi: f32, delta: f32) -> (f32, f32) {
    let d = if delta > 0.0 { delta } else { 0.0 };
    let mut mn = lo - d;
    mn = if mn > 0.0 { mn } else { 0.0 };
    if is_unbounded(hi) {
        (mn, INF)
    } else {
        let mut mx = hi - d;
        mx = if mx > 0.0 { mx } else { 0.0 };
        (if mn < mx { mn } else { mx }, mx)
    }
}

fn apply_axis_constraint(lo: f32, hi: f32, c_min: f32, c_max: f32, required: bool) -> (f32, f32) {
    let has_min = (0.0..=f32::MAX).contains(&c_min);
    let has_max = c_max >= 0.0 && !is_unbounded(c_max);
    if required {
        if has_min && has_max {
            let eff_hi = c_max.max(0.0);
            (c_min.max(0.0).min(eff_hi), eff_hi)
        } else if has_min {
            let eff_lo = c_min.max(0.0);
            (
                eff_lo,
                if is_unbounded(hi) {
                    INF
                } else {
                    eff_lo.max(hi)
                },
            )
        } else if has_max {
            let eff_hi = c_max.max(0.0);
            (lo.min(eff_hi), eff_hi)
        } else {
            (lo, hi)
        }
    } else {
        let eff_lo = if has_min {
            clamp_axis(lo, hi, c_min)
        } else {
            lo
        };
        let eff_hi = if has_max {
            eff_lo.max(clamp_axis(lo, hi, c_max))
        } else {
            hi
        };
        (eff_lo, eff_hi)
    }
}

/// The axis a `widthIn` / `heightIn` / `DimensionConstraints` modifier constrains.
fn constraint_axis(m: &RcModifier) -> Option<(bool, bool)> {
    match m {
        RcModifier::WidthIn { .. } => Some((true, false)),
        RcModifier::HeightIn { .. } => Some((false, false)),
        RcModifier::DimensionConstraints {
            constraint_type, ..
        } => match *constraint_type {
            0 => Some((true, false)),
            1 => Some((false, false)),
            2 => Some((true, true)),
            3 => Some((false, true)),
            _ => None,
        },
        _ => None,
    }
}

fn constraint_bounds(m: &RcModifier) -> Option<(FloatWord, FloatWord)> {
    match m {
        RcModifier::WidthIn { min, max }
        | RcModifier::HeightIn { min, max }
        | RcModifier::DimensionConstraints { min, max, .. } => Some((*min, *max)),
        _ => None,
    }
}

/// `positioning` aliases shared by rows and columns (`RowLayout.START/TOP/...`).
fn is_space_arrangement(pos: i32) -> bool {
    pos == positioning::SPACE_BETWEEN
        || pos == positioning::SPACE_EVENLY
        || pos == positioning::SPACE_AROUND
}

/// The components a layout manager lays out: `LayoutComponentContent` wrappers are transparent.
pub fn layout_children(node: &RcNode) -> Vec<&RcNode> {
    let mut out = Vec::new();
    for child in &node.children {
        if matches!(child.kind, RcNodeKind::Content) {
            out.extend(layout_children(child));
        } else {
            out.push(child);
        }
    }
    out
}

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Pass,
    Padding,
    Dimension,
    Scroll,
}

struct Engine<'a, H: LayoutHost> {
    host: &'a mut H,
    memory: &'a mut LayoutMemory,
    m: HashMap<usize, NodeLayout>,
    /// `FlowLayout` rows (child indices and heights) and the size they were measured at.
    flow_rows: HashMap<usize, FlowRows>,
    /// Active `StateLayout` panes: `StateLayout.measure` forces them `VISIBLE`.
    forced_visible: HashSet<usize>,
    vp_w: f32,
    vp_h: f32,
}

type FlowRows = (Vec<(Vec<usize>, f32)>, f32, f32);

impl<H: LayoutHost> Engine<'_, H> {
    fn get(&mut self, node: &RcNode) -> &mut NodeLayout {
        let base = self.own_visibility(node);
        self.m.entry(key(node)).or_insert_with(|| NodeLayout {
            visibility: base,
            ..NodeLayout::default()
        })
    }

    fn contains(&self, node: &RcNode) -> bool {
        self.m.contains_key(&key(node))
    }

    fn own_visibility(&self, node: &RcNode) -> i32 {
        if self.forced_visible.contains(&key(node)) {
            vis::VISIBLE
        } else {
            self.host.visibility(node)
        }
    }

    fn measure_visibility(&self, node: &RcNode) -> i32 {
        self.own_visibility(node)
    }

    fn layout_root(&mut self, root: &RcNode, width: f32, height: f32) {
        for child in layout_children(root) {
            self.measure(child, 0.0, width, 0.0, height);
            let m = self.get(child);
            m.x = 0.0;
            m.y = 0.0;
        }
        let root_vis = self.own_visibility(root);
        let r = self.get(root);
        r.x = 0.0;
        r.y = 0.0;
        r.w = width;
        r.h = height;
        r.visibility = root_vis;
        r.measured = true;
        r.content = Frame {
            x: 0.0,
            y: 0.0,
            w: width,
            h: height,
        };
    }

    // ---------------------------------------------------------------------------------------
    // Component.measure dispatch
    // ---------------------------------------------------------------------------------------

    fn measure(&mut self, node: &RcNode, min_w: f32, max_w: f32, min_h: f32, max_h: f32) {
        match &node.kind {
            RcNodeKind::Content | RcNodeKind::CanvasContent => {
                // Plain `Component.measure`: a leaf keeps its own (zero) size.
                let m = self.get(node);
                m.measured = true;
            }
            RcNodeKind::State { index_id, .. } => {
                self.measure_state(node, *index_id, min_w, max_w, min_h, max_h)
            }
            _ => self.measure_policy(node, min_w, max_w, min_h, max_h),
        }
    }

    fn state_pane<'n>(&self, node: &'n RcNode, index_id: i32) -> Option<&'n RcNode> {
        let panes = layout_children(node);
        if panes.is_empty() {
            return None;
        }
        let raw = if index_id != 0 {
            self.host.int_value(index_id)
        } else {
            0
        };
        let idx = if raw < 0 || raw as usize >= panes.len() {
            0
        } else {
            raw as usize
        };
        Some(panes[idx])
    }

    /// `StateLayout.measure`: the active pane is measured with the incoming constraints and the
    /// state layout takes its size; its own modifiers do not take part.
    fn measure_state(
        &mut self,
        node: &RcNode,
        index_id: i32,
        min_w: f32,
        max_w: f32,
        min_h: f32,
        max_h: f32,
    ) {
        let panes = layout_children(node);
        let active = self.state_pane(node, index_id);
        for pane in &panes {
            if Some(*pane as *const RcNode) != active.map(|a| a as *const RcNode) {
                let p = self.get(pane);
                p.visibility = vis::GONE;
            }
        }
        let (w, h, v) = if let Some(pane) = active {
            // `layout.setVisibility(Visibility.VISIBLE)`: the active pane is always shown.
            self.forced_visible.insert(key(pane));
            if let Some(m) = self.m.get_mut(&key(pane)) {
                m.visibility = vis::VISIBLE;
            }
            self.measure(pane, min_w, max_w, min_h, max_h);
            let pm = self.get(pane);
            pm.x = 0.0;
            pm.y = 0.0;
            (pm.w, pm.h, pm.visibility)
        } else {
            (0.0, 0.0, self.measure_visibility(node))
        };
        let own_vis = self.measure_visibility(node);
        let frames = vec![
            Frame {
                x: 0.0,
                y: 0.0,
                w,
                h,
            };
            node.modifiers.len()
        ];
        let s = self.get(node);
        s.w = w;
        s.h = h;
        s.visibility = if vis::is_gone(own_vis) { own_vis } else { v };
        s.measured = true;
        s.content = Frame {
            x: 0.0,
            y: 0.0,
            w,
            h,
        };
        s.frames = frames;
    }

    // ---------------------------------------------------------------------------------------
    // CompositionalMeasurePolicy.measure / evalChain
    // ---------------------------------------------------------------------------------------

    fn measure_policy(&mut self, node: &RcNode, min_w: f32, max_w: f32, min_h: f32, max_h: f32) {
        let in_min_w = sanitize(min_w);
        let in_max_w = if is_unbounded(max_w) {
            INF
        } else {
            in_min_w.max(sanitize(max_w))
        };
        let in_min_h = sanitize(min_h);
        let in_max_h = if is_unbounded(max_h) {
            INF
        } else {
            in_min_h.max(sanitize(max_h))
        };

        let saved_vp = (self.vp_w, self.vp_h);
        {
            let s = self.get(node);
            s.self_hidden = false;
            s.visibility = vis::clear_override(s.visibility);
        }

        let n = node.modifiers.len();
        let mut kinds = vec![Kind::Pass; n];
        let mut incoming = vec![[0f32; 8]; n];
        let mut frames = vec![Frame::default(); n];
        let (mut min_w, mut max_w, mut min_h, mut max_h) = (in_min_w, in_max_w, in_min_h, in_max_h);
        let mut vp_w = if self.vp_w > 0.0 { self.vp_w } else { -1.0 };
        let mut vp_h = if self.vp_h > 0.0 { self.vp_h } else { -1.0 };

        // ---- forward: narrow constraints ----
        for (i, op) in node.modifiers.iter().enumerate() {
            incoming[i][0] = min_w;
            incoming[i][1] = max_w;
            incoming[i][2] = min_h;
            incoming[i][3] = max_h;
            incoming[i][4] = vp_w;
            incoming[i][5] = vp_h;
            match op {
                RcModifier::Padding {
                    left,
                    top,
                    right,
                    bottom,
                } => {
                    kinds[i] = Kind::Padding;
                    let pl = sanitize(self.host.dp_dimension(*left));
                    let pt = sanitize(self.host.dp_dimension(*top));
                    let pr = sanitize(self.host.dp_dimension(*right));
                    let pb = sanitize(self.host.dp_dimension(*bottom));
                    (min_w, max_w) = shrink_axis(min_w, max_w, pl + pr);
                    (min_h, max_h) = shrink_axis(min_h, max_h, pt + pb);
                    vp_w = if vp_w >= 0.0 {
                        (vp_w - (pl + pr)).max(0.0)
                    } else {
                        -1.0
                    };
                    vp_h = if vp_h >= 0.0 {
                        (vp_h - (pt + pb)).max(0.0)
                    } else {
                        -1.0
                    };
                }
                RcModifier::Width { dim_type: t, value }
                | RcModifier::Height { dim_type: t, value } => {
                    kinds[i] = Kind::Dimension;
                    let horiz = matches!(op, RcModifier::Width { .. });
                    let axis_min = if horiz { min_w } else { min_h };
                    let axis_max = if horiz { max_w } else { max_h };
                    let axis_vp = if horiz { vp_w } else { vp_h };
                    let mut next = (axis_min, axis_max);
                    match *t {
                        dim_type::EXACT | dim_type::EXACT_DP => {
                            let target =
                                clamp_axis(axis_min, axis_max, self.exact_value(*t, *value));
                            next = (target, target);
                        }
                        dim_type::FILL => {
                            if !is_unbounded(axis_max) {
                                let f = clamp_fill_fraction(self.fraction(*value));
                                let target = clamp_axis(axis_min, axis_max, axis_max * f);
                                next = (target, target);
                            }
                        }
                        dim_type::FILL_PARENT_MAX_WIDTH | dim_type::FILL_PARENT_MAX_HEIGHT
                            if (*t == dim_type::FILL_PARENT_MAX_WIDTH) == horiz =>
                        {
                            let f = clamp_fill_fraction(self.fraction(*value));
                            let basis = if axis_vp >= 0.0 {
                                axis_vp
                            } else if !is_unbounded(axis_max) {
                                axis_max
                            } else {
                                -1.0
                            };
                            if basis >= 0.0 {
                                let target = clamp_axis(axis_min, axis_max, basis * f);
                                next = (target, target);
                            }
                        }
                        dim_type::INTRINSIC_MIN | dim_type::INTRINSIC_MAX => {
                            let is_max = *t == dim_type::INTRINSIC_MAX;
                            let cross_max = if horiz { max_h } else { max_w };
                            let intr = self.eval_intrinsic_chain(
                                node,
                                &node.modifiers,
                                i + 1,
                                horiz,
                                is_max,
                                cross_max,
                            );
                            let target = clamp_axis(axis_min, axis_max, intr);
                            next = (target, target);
                        }
                        _ => {}
                    }
                    if horiz {
                        (min_w, max_w) = next;
                    } else {
                        (min_h, max_h) = next;
                    }
                }
                RcModifier::WidthIn { .. }
                | RcModifier::HeightIn { .. }
                | RcModifier::DimensionConstraints { .. } => {
                    kinds[i] = Kind::Dimension;
                    if let (Some((is_width, required)), Some((lo, hi))) =
                        (constraint_axis(op), constraint_bounds(op))
                    {
                        let c_min = self.constraint_value(lo);
                        let c_max = self.constraint_value(hi);
                        if is_width {
                            (min_w, max_w) =
                                apply_axis_constraint(min_w, max_w, c_min, c_max, required);
                        } else {
                            (min_h, max_h) =
                                apply_axis_constraint(min_h, max_h, c_min, c_max, required);
                        }
                    }
                }
                RcModifier::Scroll { direction, .. } => {
                    kinds[i] = Kind::Scroll;
                    let horiz = *direction != 0;
                    incoming[i][6] = self.vp_w;
                    incoming[i][7] = self.vp_h;
                    if horiz {
                        if !is_unbounded(max_w) {
                            vp_w = max_w;
                            self.vp_w = max_w;
                        }
                        max_w = INF;
                    } else {
                        if !is_unbounded(max_h) {
                            vp_h = max_h;
                            self.vp_h = max_h;
                        }
                        max_h = INF;
                    }
                }
                _ => {}
            }
        }

        // ---- inner content under the final constraints ----
        let (inner_w, inner_h) = self.measure_inner(node, min_w, max_w, min_h, max_h);
        let inner_w = inner_w.max(0.0);
        let inner_h = inner_h.max(0.0);
        let cw = clamp_axis(min_w, max_w, inner_w);
        let ch = clamp_axis(min_h, max_h, inner_h);
        let mut content = Frame {
            x: (cw - inner_w) * 0.5,
            y: (ch - inner_h) * 0.5,
            w: cw,
            h: ch,
        };
        let (mut w, mut h) = (cw, ch);
        let mut scroll = None;

        // ---- backward: coerce sizes and bind frames, innermost first ----
        for i in (0..n).rev() {
            let [
                i_min_w,
                i_max_w,
                i_min_h,
                i_max_h,
                _,
                _,
                saved_vp_w,
                saved_vp_h,
            ] = incoming[i];
            match kinds[i] {
                Kind::Padding => {
                    let RcModifier::Padding {
                        left,
                        top,
                        right,
                        bottom,
                    } = &node.modifiers[i]
                    else {
                        unreachable!()
                    };
                    let pl = sanitize(self.host.dp_dimension(*left));
                    let pt = sanitize(self.host.dp_dimension(*top));
                    let pr = sanitize(self.host.dp_dimension(*right));
                    let pb = sanitize(self.host.dp_dimension(*bottom));
                    let outer_w = clamp_axis(i_min_w, i_max_w, w + pl + pr);
                    let outer_h = clamp_axis(i_min_h, i_max_h, h + pt + pb);
                    frames[i] = Frame {
                        x: 0.0,
                        y: 0.0,
                        w: outer_w,
                        h: outer_h,
                    };
                    shift_frames_after(&mut frames, i, pl, pt);
                    content.x += pl;
                    content.y += pt;
                    w = outer_w;
                    h = outer_h;
                }
                Kind::Dimension => {
                    let vis_w = clamp_axis(i_min_w, i_max_w, w);
                    let vis_h = clamp_axis(i_min_h, i_max_h, h);
                    let ox = (vis_w - w) * 0.5;
                    let oy = (vis_h - h) * 0.5;
                    frames[i] = Frame {
                        x: 0.0,
                        y: 0.0,
                        w: vis_w,
                        h: vis_h,
                    };
                    if ox != 0.0 || oy != 0.0 {
                        shift_frames_after(&mut frames, i, ox, oy);
                        content.x += ox;
                        content.y += oy;
                    }
                    w = vis_w;
                    h = vis_h;
                }
                Kind::Scroll => {
                    let RcModifier::Scroll { direction, .. } = &node.modifiers[i] else {
                        unreachable!()
                    };
                    let horiz = *direction != 0;
                    self.vp_w = saved_vp_w;
                    self.vp_h = saved_vp_h;
                    let host_w = clamp_axis(i_min_w, i_max_w, w);
                    let host_h = clamp_axis(i_min_h, i_max_h, h);
                    scroll = Some(ScrollExtent {
                        horizontal: horiz,
                        vertical: !horiz,
                        host_w,
                        content_w: w,
                        host_h,
                        content_h: h,
                    });
                    frames[i] = Frame {
                        x: 0.0,
                        y: 0.0,
                        w: host_w,
                        h: host_h,
                    };
                    w = host_w;
                    h = host_h;
                }
                Kind::Pass => {
                    frames[i] = Frame {
                        x: 0.0,
                        y: 0.0,
                        w,
                        h,
                    };
                }
            }
        }
        (self.vp_w, self.vp_h) = saved_vp;

        let base_vis = vis::clear_override(self.measure_visibility(node));
        let s = self.get(node);
        s.w = w;
        s.h = h;
        s.content = content;
        s.frames = frames;
        s.scroll = scroll;
        s.measured = true;
        s.visibility = if s.self_hidden {
            vis::add(base_vis, vis::OVERRIDE_GONE)
        } else {
            base_vis
        };

        self.place_children(node, content.w, content.h);
    }

    fn exact_value(&self, t: i32, value: FloatWord) -> f32 {
        if t == dim_type::EXACT_DP {
            self.host.exact_dp(value)
        } else {
            self.host.dp_dimension(value)
        }
    }

    fn fraction(&self, value: FloatWord) -> f32 {
        let v = self.host.value(value);
        if v.is_nan() { 1.0 } else { v }
    }

    /// `widthIn` / `heightIn` bounds: a non-finite value is treated as unspecified (`-1`).
    fn constraint_value(&self, word: FloatWord) -> f32 {
        let v = self.host.dp_dimension(word);
        if v.is_nan() {
            -1.0
        } else if v.is_infinite() {
            if v > 0.0 { INF } else { -1.0 }
        } else {
            v
        }
    }

    // ---------------------------------------------------------------------------------------
    // Intrinsics (CompositionalMeasurePolicy.computeIntrinsic / evalIntrinsicChain)
    // ---------------------------------------------------------------------------------------

    fn compute_intrinsic(
        &mut self,
        node: &RcNode,
        horizontal: bool,
        is_max: bool,
        cross: f32,
    ) -> f32 {
        if vis::is_gone(self.measure_visibility(node)) {
            return 0.0;
        }
        match &node.kind {
            RcNodeKind::Content | RcNodeKind::CanvasContent => 0.0,
            _ => self.eval_intrinsic_chain(node, &node.modifiers, 0, horizontal, is_max, cross),
        }
    }

    fn eval_intrinsic_chain(
        &mut self,
        node: &RcNode,
        list: &[RcModifier],
        index: usize,
        horizontal: bool,
        is_max: bool,
        cross: f32,
    ) -> f32 {
        if index >= list.len() {
            let inner = self.inner_intrinsic(node, horizontal, is_max, cross);
            return sanitize(inner);
        }
        let op = &list[index];
        match op {
            RcModifier::Padding {
                left,
                top,
                right,
                bottom,
            } => {
                let pad_h = sanitize(self.host.dp_dimension(*left))
                    + sanitize(self.host.dp_dimension(*right));
                let pad_v = sanitize(self.host.dp_dimension(*top))
                    + sanitize(self.host.dp_dimension(*bottom));
                let (pad_main, pad_cross) = if horizontal {
                    (pad_h, pad_v)
                } else {
                    (pad_v, pad_h)
                };
                let next_cross = if is_unbounded(cross) {
                    INF
                } else {
                    (cross - pad_cross).max(0.0)
                };
                self.eval_intrinsic_chain(node, list, index + 1, horizontal, is_max, next_cross)
                    + pad_main
            }
            RcModifier::Width { dim_type: t, value }
            | RcModifier::Height { dim_type: t, value } => {
                let op_horiz = matches!(op, RcModifier::Width { .. });
                if op_horiz == horizontal {
                    if *t == dim_type::EXACT || *t == dim_type::EXACT_DP {
                        return sanitize(self.exact_value(*t, *value));
                    }
                    if *t == dim_type::INTRINSIC_MIN || *t == dim_type::INTRINSIC_MAX {
                        return self.eval_intrinsic_chain(
                            node,
                            list,
                            index + 1,
                            horizontal,
                            *t == dim_type::INTRINSIC_MAX,
                            cross,
                        );
                    }
                    self.eval_intrinsic_chain(node, list, index + 1, horizontal, is_max, cross)
                } else {
                    let mut next_cross = cross;
                    if *t == dim_type::EXACT || *t == dim_type::EXACT_DP {
                        let fixed = sanitize(self.exact_value(*t, *value));
                        next_cross = if is_unbounded(cross) {
                            fixed
                        } else {
                            cross.min(fixed)
                        };
                    }
                    self.eval_intrinsic_chain(node, list, index + 1, horizontal, is_max, next_cross)
                }
            }
            RcModifier::WidthIn { .. }
            | RcModifier::HeightIn { .. }
            | RcModifier::DimensionConstraints { .. } => {
                let (Some((is_width, required)), Some((lo, hi))) =
                    (constraint_axis(op), constraint_bounds(op))
                else {
                    return self.eval_intrinsic_chain(
                        node,
                        list,
                        index + 1,
                        horizontal,
                        is_max,
                        cross,
                    );
                };
                let c_min = self.constraint_value(lo);
                let c_max = self.constraint_value(hi);
                let has_min = (0.0..=f32::MAX).contains(&c_min);
                let has_max = c_max >= 0.0 && !is_unbounded(c_max);
                if horizontal == is_width {
                    let inner =
                        self.eval_intrinsic_chain(node, list, index + 1, horizontal, is_max, cross);
                    let mut res = if has_min { inner.max(c_min) } else { inner };
                    if has_max {
                        let hi = if has_min { c_min.max(c_max) } else { c_max };
                        res = res.min(hi);
                    }
                    sanitize(res)
                } else {
                    let mut next_cross = cross;
                    if has_max {
                        next_cross = if required || is_unbounded(next_cross) {
                            c_max.max(0.0)
                        } else {
                            next_cross.min(c_max.max(0.0))
                        };
                    }
                    self.eval_intrinsic_chain(node, list, index + 1, horizontal, is_max, next_cross)
                }
            }
            _ => self.eval_intrinsic_chain(node, list, index + 1, horizontal, is_max, cross),
        }
    }

    /// `LayoutManager.computeInnerIntrinsicCompositional` and its overrides.
    fn inner_intrinsic(
        &mut self,
        node: &RcNode,
        horizontal: bool,
        is_max: bool,
        cross: f32,
    ) -> f32 {
        match &node.kind {
            RcNodeKind::Row {
                h_pos, spaced_by, ..
            }
            | RcNodeKind::Flow {
                h_pos, spaced_by, ..
            } => {
                let children = layout_children(node);
                self.linear_intrinsic(
                    true, *h_pos, *spaced_by, &children, horizontal, is_max, cross,
                )
            }
            RcNodeKind::Column {
                v_pos, spaced_by, ..
            } => {
                let children = layout_children(node);
                self.linear_intrinsic(
                    false, *v_pos, *spaced_by, &children, horizontal, is_max, cross,
                )
            }
            RcNodeKind::Text(props) => self.text_intrinsic(node, props, horizontal, is_max, cross),
            RcNodeKind::Image { bitmap_id, .. } => match self.host.bitmap_size(*bitmap_id) {
                Some((w, h)) => {
                    if horizontal {
                        w
                    } else {
                        h
                    }
                }
                None => 0.0,
            },
            RcNodeKind::State { index_id, .. } => match self.state_pane(node, *index_id) {
                Some(pane) => self.compute_intrinsic(pane, horizontal, is_max, cross),
                None => 0.0,
            },
            _ => {
                let mut max = 0f32;
                for child in layout_children(node) {
                    max = max.max(self.compute_intrinsic(child, horizontal, is_max, cross));
                }
                max
            }
        }
    }

    fn text_intrinsic(
        &mut self,
        node: &RcNode,
        props: &RcTextProps,
        horizontal: bool,
        is_max: bool,
        cross: f32,
    ) -> f32 {
        if props.is_core_text && horizontal && !is_max && props.max_lines > 1 {
            return self.host.text_max_word_width(node, props);
        }
        let (max_w, max_h) = if horizontal {
            (INF, cross)
        } else {
            (cross, INF)
        };
        let (w, h) = self.host.text_size(node, props, max_w, max_h);
        let r = if horizontal { w } else { h };
        if r > 0.0 && r <= f32::MAX { r } else { 0.0 }
    }

    /// `CompositionalLinearMeasure.computeLinearIntrinsic`.
    #[allow(clippy::too_many_arguments)]
    fn linear_intrinsic(
        &mut self,
        linear_horiz: bool,
        main_pos: i32,
        spaced_by: FloatWord,
        children: &[&RcNode],
        query_horiz: bool,
        is_max: bool,
        cross: f32,
    ) -> f32 {
        let sp = self.effective_spacing(main_pos, spaced_by);
        if linear_horiz == query_horiz {
            let mut fixed_main = 0f32;
            let mut weight_unit = 0f32;
            let mut total_weight = 0f32;
            let mut active = 0usize;
            for c in children {
                if vis::is_gone(self.measure_visibility(c)) {
                    continue;
                }
                active += 1;
                let wt = self.main_weight(c, linear_horiz);
                let child_main = self.compute_intrinsic(c, query_horiz, is_max, cross);
                if wt > 0.0 {
                    total_weight += wt;
                    weight_unit = weight_unit.max(child_main / wt);
                } else {
                    fixed_main += child_main;
                }
            }
            let gaps = if active > 1 {
                sp * (active - 1) as f32
            } else {
                0.0
            };
            return fixed_main + weight_unit * total_weight + gaps;
        }

        let mut fixed_main = 0f32;
        let mut max_cross = 0f32;
        let mut total_weight = 0f32;
        let mut fixed_active = 0usize;
        let mut weighted = 0usize;
        for c in children {
            if vis::is_gone(self.measure_visibility(c)) {
                continue;
            }
            let wt = self.main_weight(c, linear_horiz);
            if wt > 0.0 {
                total_weight += wt;
                weighted += 1;
                continue;
            }
            let child_main = self.compute_intrinsic(c, linear_horiz, is_max, INF);
            fixed_main += child_main;
            fixed_active += 1;
            let child_cross = self.compute_intrinsic(c, query_horiz, is_max, child_main);
            max_cross = max_cross.max(child_cross);
        }
        if weighted > 0 {
            let total_active = fixed_active + weighted;
            let gaps = if total_active > 1 {
                sp * (total_active - 1) as f32
            } else {
                0.0
            };
            let unbounded = is_unbounded(cross);
            let rem = if unbounded {
                INF
            } else {
                (cross - fixed_main - gaps).max(0.0)
            };
            for c in children {
                if vis::is_gone(self.measure_visibility(c)) {
                    continue;
                }
                let wt = self.main_weight(c, linear_horiz);
                if wt <= 0.0 {
                    continue;
                }
                let alloc = if unbounded {
                    INF
                } else if total_weight > 0.0 {
                    (wt * rem) / total_weight
                } else {
                    0.0
                };
                let child_cross = self.compute_intrinsic(c, query_horiz, is_max, alloc);
                max_cross = max_cross.max(child_cross);
            }
        }
        max_cross
    }

    // ---------------------------------------------------------------------------------------
    // Legacy intrinsics (`minIntrinsicWidth/Height`) still consulted by FitBox and Flow weights.
    // ---------------------------------------------------------------------------------------

    /// `LayoutComponent.computeModifierDefinedWidth/Height(isMin = true)`: paddings before the
    /// first dimension modifier of the axis, plus that modifier's exact value.
    fn modifier_defined(&self, node: &RcNode, horizontal: bool) -> f32 {
        let mut pad = 0f32;
        let mut v = 0f32;
        for m in &node.modifiers {
            match m {
                RcModifier::Width { dim_type: t, value } if horizontal => {
                    if *t == dim_type::EXACT || *t == dim_type::EXACT_DP {
                        v = self.exact_value(*t, *value);
                    }
                    break;
                }
                RcModifier::Height { dim_type: t, value } if !horizontal => {
                    if *t == dim_type::EXACT || *t == dim_type::EXACT_DP {
                        v = self.exact_value(*t, *value);
                    }
                    break;
                }
                RcModifier::Padding {
                    left,
                    top,
                    right,
                    bottom,
                } => {
                    if horizontal {
                        pad += self.host.dp_dimension(*left) + self.host.dp_dimension(*right);
                    } else {
                        pad += self.host.dp_dimension(*top) + self.host.dp_dimension(*bottom);
                    }
                }
                _ => {}
            }
        }
        pad + v
    }

    fn first_dim_is_exact(node: &RcNode, horizontal: bool) -> bool {
        node.modifiers
            .iter()
            .find_map(|m| match m {
                RcModifier::Width { dim_type: t, .. } if horizontal => Some(*t),
                RcModifier::Height { dim_type: t, .. } if !horizontal => Some(*t),
                _ => None,
            })
            .is_some_and(|t| t == dim_type::EXACT || t == dim_type::EXACT_DP)
    }

    fn legacy_min_intrinsic(&mut self, node: &RcNode, horizontal: bool) -> f32 {
        match &node.kind {
            RcNodeKind::Content | RcNodeKind::CanvasContent => 0.0,
            RcNodeKind::Text(props) => {
                let cached = self.memory.text.get(&key(node)).copied();
                let _ = props;
                match cached {
                    Some((w, h)) => {
                        if horizontal {
                            w
                        } else {
                            h
                        }
                    }
                    None => 0.0,
                }
            }
            RcNodeKind::Row {
                collapsible: true, ..
            }
            | RcNodeKind::Column {
                collapsible: true, ..
            } => {
                let base = self.modifier_defined(node, horizontal);
                if Self::first_dim_is_exact(node, horizontal) {
                    return base;
                }
                match layout_children(node).first() {
                    Some(c) => base + self.legacy_min_intrinsic(c, horizontal),
                    None => base,
                }
            }
            RcNodeKind::Row { .. } | RcNodeKind::Flow { .. } | RcNodeKind::Column { .. } => {
                let along = matches!(node.kind, RcNodeKind::Column { .. }) != horizontal;
                let base = self.modifier_defined(node, horizontal);
                if Self::first_dim_is_exact(node, horizontal) {
                    return base;
                }
                let mut acc = 0f32;
                for c in layout_children(node) {
                    let v = self.legacy_min_intrinsic(c, horizontal);
                    acc = if along { acc + v } else { acc.max(v) };
                }
                base.max(acc)
            }
            _ => {
                let base = self.modifier_defined(node, horizontal);
                if Self::first_dim_is_exact(node, horizontal) {
                    return base;
                }
                let mut acc = base;
                for c in layout_children(node) {
                    acc = acc.max(self.legacy_min_intrinsic(c, horizontal));
                }
                acc
            }
        }
    }

    // ---------------------------------------------------------------------------------------
    // measureInnerCompositional
    // ---------------------------------------------------------------------------------------

    fn measure_inner(
        &mut self,
        node: &RcNode,
        min_w: f32,
        max_w: f32,
        min_h: f32,
        max_h: f32,
    ) -> (f32, f32) {
        match &node.kind {
            RcNodeKind::Row {
                h_pos,
                spaced_by,
                collapsible,
                ..
            } => {
                let children = layout_children(node);
                if *collapsible {
                    self.measure_collapsible(
                        node, true, *h_pos, *spaced_by, &children, min_w, max_w, min_h, max_h,
                    )
                } else {
                    self.measure_linear(
                        true, *h_pos, *spaced_by, &children, min_w, max_w, min_h, max_h, false,
                    )
                }
            }
            RcNodeKind::Column {
                v_pos,
                spaced_by,
                collapsible,
                ..
            } => {
                let children = layout_children(node);
                if *collapsible {
                    self.measure_collapsible(
                        node, false, *v_pos, *spaced_by, &children, min_w, max_w, min_h, max_h,
                    )
                } else {
                    self.measure_linear(
                        false, *v_pos, *spaced_by, &children, min_w, max_w, min_h, max_h, false,
                    )
                }
            }
            RcNodeKind::Flow {
                h_pos,
                spaced_by,
                max_items_per_row,
                max_lines,
                ..
            } => {
                let (rows, w, h) = self.measure_flow_rows(
                    node,
                    *h_pos,
                    *spaced_by,
                    *max_items_per_row,
                    *max_lines,
                    0.0,
                    max_w,
                    max_h,
                );
                let final_w = clamp_axis(min_w, max_w, w);
                let final_h = clamp_axis(min_h, max_h, h);
                let children = layout_children(node);
                let rows = rows
                    .into_iter()
                    .map(|(row, rh)| {
                        let idx = row
                            .iter()
                            .filter_map(|r| children.iter().position(|c| std::ptr::eq(*c, *r)))
                            .collect();
                        (idx, rh)
                    })
                    .collect();
                self.flow_rows.insert(key(node), (rows, final_w, final_h));
                (final_w, final_h)
            }
            RcNodeKind::FitBox { .. } => self.measure_fitbox(node, min_w, max_w, min_h, max_h),
            _ => {
                // LayoutManager.measureInnerCompositional
                let fixed_w = min_w == max_w && !is_unbounded(max_w);
                let fixed_h = min_h == max_h && !is_unbounded(max_h);
                if fixed_w && fixed_h {
                    self.compute_size(node, 0.0, max_w, 0.0, max_h);
                    (max_w, max_h)
                } else {
                    let (w, h) = self.compute_wrap_size(node, min_w, max_w, min_h, max_h);
                    (clamp_axis(min_w, max_w, w), clamp_axis(min_h, max_h, h))
                }
            }
        }
    }

    fn compute_size(&mut self, node: &RcNode, min_w: f32, max_w: f32, min_h: f32, max_h: f32) {
        match &node.kind {
            RcNodeKind::Text(_) | RcNodeKind::Image { .. } => {
                let _ = self.compute_wrap_size(node, min_w, max_w, min_h, max_h);
            }
            _ => self.measure_box_children(node, min_w, max_w, min_h, max_h),
        }
    }

    fn compute_wrap_size(
        &mut self,
        node: &RcNode,
        _min_w: f32,
        max_w: f32,
        _min_h: f32,
        max_h: f32,
    ) -> (f32, f32) {
        match &node.kind {
            RcNodeKind::Text(props) => {
                let (w, h) = self.host.text_size(node, props, max_w, max_h);
                self.memory.text.insert(key(node), (w, h));
                (max_w.min(w), max_h.min(h))
            }
            RcNodeKind::Image { bitmap_id, .. } => {
                self.host.bitmap_size(*bitmap_id).unwrap_or((0.0, 0.0))
            }
            _ => {
                self.measure_box_children(node, 0.0, max_w, 0.0, max_h);
                let mut size = (0f32, 0f32);
                for c in layout_children(node) {
                    let m = self.get(c);
                    if !m.is_gone() {
                        size.0 = size.0.max(m.w);
                        size.1 = size.1.max(m.h);
                    }
                }
                size
            }
        }
    }

    /// `BoxLayout.computeSize/computeWrapSize` child pass.
    fn measure_box_children(
        &mut self,
        node: &RcNode,
        min_w: f32,
        max_w: f32,
        min_h: f32,
        max_h: f32,
    ) {
        for c in layout_children(node) {
            let v = self.measure_visibility(c);
            if vis::is_gone(v) {
                let gm = self.get(c);
                gm.visibility = v;
                gm.w = 0.0;
                gm.h = 0.0;
                continue;
            }
            self.measure(c, min_w, max_w, min_h, max_h);
        }
    }

    // ---------------------------------------------------------------------------------------
    // CompositionalLinearMeasure
    // ---------------------------------------------------------------------------------------

    fn effective_spacing(&self, main_pos: i32, spaced_by: FloatWord) -> f32 {
        let raw = self.host.dp_dimension(spaced_by);
        if is_space_arrangement(main_pos) || raw.is_nan() || raw <= 0.0 {
            return 0.0;
        }
        if raw <= f32::MAX { raw } else { 0.0 }
    }

    /// Weight of the component's first width (row) / height (column) modifier.
    fn main_weight(&self, c: &RcNode, horizontal: bool) -> f32 {
        if matches!(c.kind, RcNodeKind::Content | RcNodeKind::CanvasContent) {
            return 0.0;
        }
        let first = c.modifiers.iter().find_map(|m| match m {
            RcModifier::Width { dim_type: t, value } if horizontal => Some((*t, *value)),
            RcModifier::Height { dim_type: t, value } if !horizontal => Some((*t, *value)),
            _ => None,
        });
        match first {
            Some((t, value)) if t == dim_type::WEIGHT => sanitize(self.host.value(value)),
            _ => 0.0,
        }
    }

    /// `AlignByModifierOperation.getValue`: the line a child aligns on, if it has `alignBy`.
    /// Only text resolves a line (`TextLayout` / `CoreText.getAlignValue`); every other
    /// component aligns on 0.
    fn align_by(&mut self, c: &RcNode) -> Option<f32> {
        let line = c.modifiers.iter().find_map(|m| match m {
            RcModifier::AlignBy { line, .. } => Some(*line),
            _ => None,
        })?;
        let RcNodeKind::Text(props) = &c.kind else {
            return Some(0.0);
        };
        Some(match line.reference_id() {
            // `FIRST_BASELINE` / `LAST_BASELINE` (last baseline is not supported upstream either).
            Some(ALIGN_FIRST_BASELINE) | Some(ALIGN_LAST_BASELINE) => {
                self.host.text_baseline(c, props)
            }
            Some(0) => 0.0,
            // An explicit line is a length: scale it into layout units like any dimension.
            _ => self.host.dimension(line),
        })
    }

    fn is_same_axis_collapsible(c: &RcNode, horizontal: bool) -> bool {
        match c.kind {
            RcNodeKind::Row { collapsible, .. } => horizontal && collapsible,
            RcNodeKind::Column { collapsible, .. } => !horizontal && collapsible,
            _ => false,
        }
    }

    /// `Component.hasMainFillInSubtree`.
    fn has_main_fill_in_subtree(c: &RcNode, horizontal: bool) -> bool {
        let fills = c.modifiers.iter().any(|m| match m {
            RcModifier::Width { dim_type: t, .. } if horizontal => {
                *t == dim_type::FILL
                    || *t == dim_type::WEIGHT
                    || *t == dim_type::FILL_PARENT_MAX_WIDTH
            }
            RcModifier::Height { dim_type: t, .. } if !horizontal => {
                *t == dim_type::FILL
                    || *t == dim_type::WEIGHT
                    || *t == dim_type::FILL_PARENT_MAX_HEIGHT
            }
            _ => false,
        });
        fills
            || layout_children(c)
                .iter()
                .any(|cc| Self::has_main_fill_in_subtree(cc, horizontal))
    }

    fn can_reuse_measured_fixed_child(&self, c: &RcNode, horizontal: bool) -> bool {
        if !self.m.get(&key(c)).is_some_and(|m| m.measured) {
            return false;
        }
        if Self::is_same_axis_collapsible(c, horizontal) {
            return true;
        }
        !Self::has_main_fill_in_subtree(c, horizontal)
    }

    fn is_child_gone(&mut self, c: &RcNode, honor_existing: bool) -> bool {
        if honor_existing && self.contains(c) {
            return self.get(c).is_gone();
        }
        vis::is_gone(self.measure_visibility(c))
    }

    #[allow(clippy::too_many_arguments)]
    fn measure_on_axis(
        &mut self,
        c: &RcNode,
        horizontal: bool,
        main_min: f32,
        main_max: f32,
        cross_min: f32,
        cross_max: f32,
    ) {
        if horizontal {
            self.measure(c, main_min, main_max, cross_min, cross_max);
        } else {
            self.measure(c, cross_min, cross_max, main_min, main_max);
        }
    }

    fn child_main_cross(&mut self, c: &RcNode, horizontal: bool) -> (f32, f32) {
        let m = self.get(c);
        if horizontal {
            (m.w.max(0.0), m.h.max(0.0))
        } else {
            (m.h.max(0.0), m.w.max(0.0))
        }
    }

    /// `CompositionalLinearMeasure.measureLinear`.
    #[allow(clippy::too_many_arguments)]
    fn measure_linear(
        &mut self,
        horizontal: bool,
        main_pos: i32,
        spaced_by: FloatWord,
        children: &[&RcNode],
        min_w: f32,
        max_w: f32,
        min_h: f32,
        max_h: f32,
        honor_existing: bool,
    ) -> (f32, f32) {
        let (main_min, main_max, cross_min, cross_max) = if horizontal {
            (min_w, max_w, min_h, max_h)
        } else {
            (min_h, max_h, min_w, max_w)
        };
        let sp = self.effective_spacing(main_pos, spaced_by);

        let mut total_weight = 0f32;
        let mut weighted = 0usize;
        let mut fixed_main = 0f32;
        let mut fixed_active = 0usize;
        let mut remaining = main_max;
        let unbounded_main = is_unbounded(main_max);

        for c in children {
            if self.is_child_gone(c, honor_existing) {
                if !honor_existing {
                    let v = self.measure_visibility(c);
                    self.get(c).visibility = v;
                }
                continue;
            }
            let wt = self.main_weight(c, horizontal);
            if wt > 0.0 {
                total_weight += wt;
                weighted += 1;
                continue;
            }
            let reuse = honor_existing && self.can_reuse_measured_fixed_child(c, horizontal);
            if !reuse {
                let child_max = if unbounded_main {
                    INF
                } else {
                    remaining.max(0.0)
                };
                self.measure_on_axis(c, horizontal, 0.0, child_max, 0.0, cross_max);
            }
            if !self.get(c).is_gone() {
                let (cm, _) = self.child_main_cross(c, horizontal);
                fixed_main += cm;
                fixed_active += 1;
                if !unbounded_main {
                    remaining = (remaining - cm - sp).max(0.0);
                }
            }
        }

        if weighted > 0 {
            let total_active = fixed_active + weighted;
            let gaps = if total_active > 1 {
                sp * (total_active - 1) as f32
            } else {
                0.0
            };
            let target = if unbounded_main { main_min } else { main_max };
            let rem = (target - fixed_main - gaps).max(0.0);
            for c in children {
                if self.is_child_gone(c, honor_existing) {
                    continue;
                }
                let wt = self.main_weight(c, horizontal);
                if wt <= 0.0 {
                    continue;
                }
                let alloc = if total_weight > 0.0 {
                    (wt * rem) / total_weight
                } else {
                    0.0
                };
                self.measure_on_axis(c, horizontal, alloc, alloc, 0.0, cross_max);
            }
        }

        let mut sum_main = 0f32;
        let mut active = 0usize;
        let mut max_unaligned = 0f32;
        let mut has_align = false;
        let mut before = 0f32;
        let mut after = 0f32;
        for c in children {
            if self.get(c).is_gone() {
                continue;
            }
            let (cm, cc) = self.child_main_cross(c, horizontal);
            sum_main += cm;
            active += 1;
            if let Some(b) = self.align_by(c) {
                if !has_align {
                    has_align = true;
                    before = b;
                    after = cc - b;
                } else {
                    before = before.max(b);
                    after = after.max(cc - b);
                }
            } else {
                max_unaligned = max_unaligned.max(cc);
            }
        }
        let gaps = if active > 1 {
            sp * (active - 1) as f32
        } else {
            0.0
        };
        let aligned_span = if has_align {
            (before + after).max(0.0)
        } else {
            0.0
        };
        let final_main = clamp_axis(main_min, main_max, sum_main + gaps);
        let final_cross = clamp_axis(cross_min, cross_max, max_unaligned.max(aligned_span));
        if horizontal {
            (final_main, final_cross)
        } else {
            (final_cross, final_main)
        }
    }

    /// `CompositionalLinearMeasure.placeLinear`.
    #[allow(clippy::too_many_arguments)]
    fn place_linear(
        &mut self,
        horizontal: bool,
        main_pos: i32,
        cross_pos: i32,
        spaced_by: FloatWord,
        children: &[&RcNode],
        self_w: f32,
        self_h: f32,
        offset_x: f32,
        offset_y: f32,
    ) {
        let (self_main, self_cross) = if horizontal {
            (self_w, self_h)
        } else {
            (self_h, self_w)
        };
        let sp = self.effective_spacing(main_pos, spaced_by);
        let mut sum_main = 0f32;
        let mut active = 0usize;
        let mut has_align = false;
        let mut before = 0f32;
        for c in children {
            if self.get(c).is_gone() {
                continue;
            }
            sum_main += self.child_main_cross(c, horizontal).0;
            active += 1;
            if let Some(b) = self.align_by(c) {
                if !has_align {
                    has_align = true;
                    before = b;
                } else {
                    before = before.max(b);
                }
            }
        }
        let free = (self_main - sum_main).max(0.0);
        let gaps = if active > 1 {
            sp * (active - 1) as f32
        } else {
            0.0
        };
        let (start, step) = match main_pos {
            positioning::CENTER => ((self_main - (sum_main + gaps)) * 0.5, sp),
            positioning::END | positioning::BOTTOM => (self_main - (sum_main + gaps), sp),
            positioning::SPACE_BETWEEN => (
                0.0,
                if active > 1 {
                    free / (active - 1) as f32
                } else {
                    0.0
                },
            ),
            positioning::SPACE_EVENLY => {
                let g = free / (active + 1) as f32;
                (g, g)
            }
            positioning::SPACE_AROUND => {
                if active > 0 {
                    let g = free / active as f32;
                    (g * 0.5, g)
                } else {
                    (0.0, 0.0)
                }
            }
            _ => (0.0, sp),
        };
        let mut cur = start;
        for c in children {
            if self.get(c).is_gone() {
                continue;
            }
            let (cm, cc) = self.child_main_cross(c, horizontal);
            let pos_c = if let Some(b) = has_align.then(|| self.align_by(c)).flatten() {
                before - b
            } else if cross_pos == positioning::CENTER {
                (self_cross - cc) * 0.5
            } else if cross_pos == positioning::END || cross_pos == positioning::BOTTOM {
                self_cross - cc
            } else {
                0.0
            };
            let m = self.get(c);
            if horizontal {
                m.x = offset_x + cur;
                m.y = offset_y + pos_c;
            } else {
                m.x = offset_x + pos_c;
                m.y = offset_y + cur;
            }
            cur += cm + step;
        }
    }

    /// Explicit `widthIn/heightIn/required*` minimum plus outer padding along an axis.
    fn explicit_min_cost(&self, c: &RcNode, horizontal: bool) -> f32 {
        let mut min_dim = 0f32;
        for op in c.modifiers.iter().rev() {
            match op {
                RcModifier::Padding {
                    left,
                    top,
                    right,
                    bottom,
                } => {
                    min_dim += if horizontal {
                        sanitize(self.host.dp_dimension(*left))
                            + sanitize(self.host.dp_dimension(*right))
                    } else {
                        sanitize(self.host.dp_dimension(*top))
                            + sanitize(self.host.dp_dimension(*bottom))
                    };
                }
                _ => {
                    if let (Some((is_width, _)), Some((lo, _))) =
                        (constraint_axis(op), constraint_bounds(op))
                        && is_width == horizontal
                    {
                        let v = self.constraint_value(lo);
                        if (0.0..=f32::MAX).contains(&v) {
                            min_dim = min_dim.max(v);
                        }
                    }
                }
            }
        }
        min_dim
    }

    fn priority(&self, c: &RcNode, orientation: i32) -> f32 {
        c.modifiers
            .iter()
            .find_map(|m| match m {
                RcModifier::CollapsiblePriority {
                    orientation: o,
                    priority,
                } if *o == orientation => Some(self.host.value(*priority)),
                _ => None,
            })
            .unwrap_or(f32::MAX)
    }

    /// `CompositionalLinearMeasure.measureCollapsible`.
    #[allow(clippy::too_many_arguments)]
    fn measure_collapsible(
        &mut self,
        parent: &RcNode,
        horizontal: bool,
        main_pos: i32,
        spaced_by: FloatWord,
        children: &[&RcNode],
        min_w: f32,
        max_w: f32,
        min_h: f32,
        max_h: f32,
    ) -> (f32, f32) {
        {
            let s = self.get(parent);
            s.visibility = vis::clear_override(s.visibility);
            s.self_hidden = false;
        }
        let main_max = if horizontal { max_w } else { max_h };
        let cross_max = if horizontal { max_h } else { max_w };
        let sp = self.effective_spacing(main_pos, spaced_by);
        let orientation = if horizontal { 0 } else { 1 };

        for c in children {
            let v = self.measure_visibility(c);
            let m = self.get(c);
            m.visibility = v;
        }

        // Stable insertion sort, decreasing priority (a missing priority sorts first).
        let mut ordered: Vec<&RcNode> = children.to_vec();
        for i in 1..ordered.len() {
            let k = ordered[i];
            let kp = self.priority(k, orientation);
            let mut j = i;
            while j > 0 {
                let cp = self.priority(ordered[j - 1], orientation);
                if kp.total_cmp(&cp) == std::cmp::Ordering::Greater {
                    ordered[j] = ordered[j - 1];
                    j -= 1;
                } else {
                    break;
                }
            }
            ordered[j] = k;
        }

        let mut used = 0f32;
        let mut kept = 0usize;
        let mut overflow = false;
        let unbounded_main = is_unbounded(main_max);
        for child in ordered {
            if self.get(child).is_gone() {
                continue;
            }
            if overflow {
                let m = self.get(child);
                m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
                continue;
            }
            let gap = if kept > 0 { sp } else { 0.0 };
            let remaining = if unbounded_main {
                INF
            } else {
                (main_max - used - gap).max(0.0)
            };
            let cost = if self.main_weight(child, horizontal) > 0.0 {
                self.explicit_min_cost(child, horizontal)
            } else if Self::is_same_axis_collapsible(child, horizontal) {
                self.measure_on_axis(child, horizontal, 0.0, remaining, 0.0, cross_max);
                let m = self.get(child);
                if m.self_hidden || m.is_gone() {
                    m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
                    overflow = true;
                    continue;
                }
                self.child_main_cross(child, horizontal).0
            } else {
                self.measure_on_axis(child, horizontal, 0.0, INF, 0.0, cross_max);
                let m = self.get(child);
                if m.is_gone() {
                    m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
                    continue;
                }
                self.child_main_cross(child, horizontal).0
            };
            let next = used + gap + cost;
            if !unbounded_main && next > main_max {
                let m = self.get(child);
                m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
                overflow = true;
            } else {
                used = next;
                kept += 1;
            }
        }

        if kept == 0 {
            let s = self.get(parent);
            s.self_hidden = true;
            s.visibility = vis::add(s.visibility, vis::OVERRIDE_GONE);
            return (0.0, 0.0);
        }
        self.get(parent).self_hidden = false;
        self.measure_linear(
            horizontal, main_pos, spaced_by, children, min_w, max_w, min_h, max_h, true,
        )
    }

    // ---------------------------------------------------------------------------------------
    // FlowLayout
    // ---------------------------------------------------------------------------------------

    #[allow(clippy::too_many_arguments)]
    fn segment_flow<'n>(
        &mut self,
        node: &'n RcNode,
        h_pos: i32,
        spaced_by: FloatWord,
        max_items: i32,
        max_lines: i32,
        max_w: f32,
        max_h: f32,
    ) -> Vec<Vec<&'n RcNode>> {
        let gap = self.effective_spacing(h_pos, spaced_by);
        let unbounded_w = is_unbounded(max_w);
        let unbounded_h = is_unbounded(max_h);
        let mut rows: Vec<Vec<&RcNode>> = vec![Vec::new()];
        let mut row_count = 1i32;
        let mut current_w = 0f32;
        let mut row_max_h = 0f32;
        let mut total_h = 0f32;
        let mut overflow = false;
        for c in layout_children(node) {
            let base = self.measure_visibility(c);
            self.get(c).visibility = base;
            if vis::is_gone(base) {
                continue;
            }
            if overflow {
                let m = self.get(c);
                m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
                continue;
            }
            let (cw, ch) = if Self::first_is_weight(c) {
                let min_w = c
                    .modifiers
                    .iter()
                    .rev()
                    .find_map(|m| match m {
                        RcModifier::WidthIn { min, .. } => {
                            Some(sanitize(self.host.dp_dimension(*min)))
                        }
                        RcModifier::DimensionConstraints {
                            constraint_type: 0 | 2,
                            min,
                            ..
                        } => Some(sanitize(self.host.dp_dimension(*min))),
                        _ => None,
                    })
                    .unwrap_or(0.0);
                let intr_w = sanitize(self.legacy_min_intrinsic(c, true));
                (
                    min_w.max(intr_w),
                    sanitize(self.legacy_min_intrinsic(c, false)),
                )
            } else {
                self.measure(c, 0.0, max_w, 0.0, max_h);
                let m = self.get(c);
                if m.is_gone() {
                    continue;
                }
                (m.w, m.h)
            };
            let row_len = rows.last().map_or(0, Vec::len);
            let candidate = if row_len == 0 {
                cw
            } else {
                current_w + gap + cw
            };
            let needs_wrap = row_len > 0
                && ((!unbounded_w && candidate > max_w) || row_len as i64 >= max_items as i64);
            if needs_wrap {
                let exceeds = !unbounded_h && (total_h + row_max_h + ch > max_h);
                if row_count >= max_lines || exceeds {
                    overflow = true;
                    let m = self.get(c);
                    m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
                    continue;
                }
                total_h += row_max_h;
                rows.push(Vec::new());
                row_count += 1;
                current_w = 0.0;
                row_max_h = 0.0;
            } else if row_len == 0
                && (max_lines <= 0 || max_items <= 0 || (!unbounded_h && total_h + ch > max_h))
            {
                overflow = true;
                let m = self.get(c);
                m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
                continue;
            }
            let row = rows.last_mut().expect("at least one row");
            current_w = if row.is_empty() {
                cw
            } else {
                current_w + gap + cw
            };
            row.push(c);
            row_max_h = row_max_h.max(ch);
        }
        rows
    }

    fn first_is_weight(c: &RcNode) -> bool {
        c.modifiers
            .iter()
            .find_map(|m| match m {
                RcModifier::Width { dim_type: t, .. } => Some(*t),
                _ => None,
            })
            .is_some_and(|t| t == dim_type::WEIGHT)
    }

    /// `FlowLayout.measureSegmentedRows`: returns rows, total width and total height.
    #[allow(clippy::too_many_arguments)]
    fn measure_flow_rows<'n>(
        &mut self,
        node: &'n RcNode,
        h_pos: i32,
        spaced_by: FloatWord,
        max_items: i32,
        max_lines: i32,
        min_row_w: f32,
        max_row_w: f32,
        max_row_h: f32,
    ) -> (Vec<(Vec<&'n RcNode>, f32)>, f32, f32) {
        let rows = self.segment_flow(
            node, h_pos, spaced_by, max_items, max_lines, max_row_w, max_row_h,
        );
        let mut out = Vec::with_capacity(rows.len());
        let mut total_w = 0f32;
        let mut total_h = 0f32;
        for row in rows {
            if row.is_empty() {
                out.push((row, 0.0));
                continue;
            }
            let (rw, rh) = self.measure_linear(
                true, h_pos, spaced_by, &row, min_row_w, max_row_w, 0.0, max_row_h, true,
            );
            total_w = total_w.max(rw);
            total_h += rh;
            out.push((row, rh));
        }
        (out, total_w, total_h)
    }

    // ---------------------------------------------------------------------------------------
    // FitBoxLayout
    // ---------------------------------------------------------------------------------------

    fn measure_fitbox(
        &mut self,
        node: &RcNode,
        min_w: f32,
        max_w: f32,
        min_h: f32,
        max_h: f32,
    ) -> (f32, f32) {
        {
            let s = self.get(node);
            s.visibility = vis::clear_override(s.visibility);
            s.self_hidden = false;
        }
        let unbounded_w = is_unbounded(max_w);
        let unbounded_h = is_unbounded(max_h);
        let mut found = false;
        let mut out = (0f32, 0f32);
        for c in layout_children(node) {
            let base = self.measure_visibility(c);
            self.get(c).visibility = base;
            if vis::is_gone(base) {
                continue;
            }
            if !found {
                let mut child_min_w = self.legacy_min_intrinsic(c, true).max(0.0);
                let mut child_min_h = self.legacy_min_intrinsic(c, false).max(0.0);
                if !matches!(c.kind, RcNodeKind::Content | RcNodeKind::CanvasContent) {
                    child_min_w = child_min_w.max(self.explicit_min_cost(c, true));
                    child_min_h = child_min_h.max(self.explicit_min_cost(c, false));
                }
                let min_fits =
                    (unbounded_w || child_min_w <= max_w) && (unbounded_h || child_min_h <= max_h);
                if min_fits {
                    self.measure(c, 0.0, max_w, 0.0, max_h);
                    let has_scroll_h = c.modifiers.iter().any(
                        |m| matches!(m, RcModifier::Scroll { direction, .. } if *direction != 0),
                    );
                    let has_scroll_v = c.modifiers.iter().any(
                        |m| matches!(m, RcModifier::Scroll { direction, .. } if *direction == 0),
                    );
                    let m = self.get(c);
                    let has_frames = !m.frames.is_empty();
                    let content_fits_w =
                        unbounded_w || !has_frames || has_scroll_h || m.content.w <= max_w;
                    let content_fits_h =
                        unbounded_h || !has_frames || has_scroll_v || m.content.h <= max_h;
                    let fits = !m.self_hidden
                        && !m.is_gone()
                        && (unbounded_w || m.w <= max_w)
                        && (unbounded_h || m.h <= max_h)
                        && content_fits_w
                        && content_fits_h;
                    if fits {
                        found = true;
                        out = (clamp_axis(min_w, max_w, m.w), clamp_axis(min_h, max_h, m.h));
                        continue;
                    }
                }
            }
            let m = self.get(c);
            m.visibility = vis::add(m.visibility, vis::OVERRIDE_GONE);
        }
        if !found {
            self.get(node).self_hidden = true;
            return (0.0, 0.0);
        }
        out
    }

    // ---------------------------------------------------------------------------------------
    // placeChildrenCompositional
    // ---------------------------------------------------------------------------------------

    fn place_children(&mut self, node: &RcNode, inner_w: f32, inner_h: f32) {
        match &node.kind {
            RcNodeKind::Row {
                h_pos,
                v_pos,
                spaced_by,
                ..
            } => {
                let children = layout_children(node);
                self.place_linear(
                    true, *h_pos, *v_pos, *spaced_by, &children, inner_w, inner_h, 0.0, 0.0,
                );
            }
            RcNodeKind::Column {
                h_pos,
                v_pos,
                spaced_by,
                ..
            } => {
                let children = layout_children(node);
                self.place_linear(
                    false, *v_pos, *h_pos, *spaced_by, &children, inner_w, inner_h, 0.0, 0.0,
                );
            }
            RcNodeKind::Flow {
                h_pos,
                v_pos,
                spaced_by,
                max_items_per_row,
                max_lines,
            } => {
                let children = layout_children(node);
                let rows: Vec<(Vec<&RcNode>, f32)> = match self.flow_rows.remove(&key(node)) {
                    Some((rows, cw, ch)) if !rows.is_empty() && cw == inner_w && ch == inner_h => {
                        rows.into_iter()
                            .map(|(idx, rh)| (idx.into_iter().map(|i| children[i]).collect(), rh))
                            .collect()
                    }
                    _ => {
                        self.measure_flow_rows(
                            node,
                            *h_pos,
                            *spaced_by,
                            *max_items_per_row,
                            *max_lines,
                            inner_w,
                            inner_w,
                            inner_h,
                        )
                        .0
                    }
                };
                let rows_h: f32 = rows.iter().map(|(_, h)| *h).sum();
                let mut pos_y = match *v_pos {
                    positioning::CENTER => (inner_h - rows_h) * 0.5,
                    positioning::BOTTOM => inner_h - rows_h,
                    _ => 0.0,
                };
                for (row, rh) in rows {
                    if row.is_empty() {
                        continue;
                    }
                    self.place_linear(
                        true, *h_pos, *v_pos, *spaced_by, &row, inner_w, rh, 0.0, pos_y,
                    );
                    pos_y += rh;
                }
            }
            RcNodeKind::Canvas
                if layout_children(node)
                    .iter()
                    .any(|c| matches!(c.kind, RcNodeKind::CanvasContent)) =>
            {
                for c in layout_children(node) {
                    let m = self.get(c);
                    m.x = 0.0;
                    m.y = 0.0;
                    m.w = inner_w;
                    m.h = inner_h;
                }
            }
            RcNodeKind::Text(_) | RcNodeKind::Image { .. } => {}
            _ => {
                let (h_pos, v_pos) = match node.kind {
                    RcNodeKind::Box { h_pos, v_pos } | RcNodeKind::FitBox { h_pos, v_pos } => {
                        (h_pos, v_pos)
                    }
                    _ => (positioning::START, positioning::TOP),
                };
                for c in layout_children(node) {
                    let m = self.get(c);
                    if m.is_gone() {
                        continue;
                    }
                    let ty = match v_pos {
                        positioning::CENTER => (inner_h - m.h) * 0.5,
                        positioning::BOTTOM => inner_h - m.h,
                        _ => 0.0,
                    };
                    let tx = match h_pos {
                        positioning::CENTER => (inner_w - m.w) * 0.5,
                        positioning::END => inner_w - m.w,
                        _ => 0.0,
                    };
                    m.x = tx;
                    m.y = ty;
                }
            }
        }
    }
}

/// `ComponentModifiers.shiftLayoutFramesAfter`.
fn shift_frames_after(frames: &mut [Frame], index: usize, dx: f32, dy: f32) {
    for f in frames.iter_mut().skip(index + 1) {
        f.x += dx;
        f.y += dy;
    }
}
