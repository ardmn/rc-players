//! Rune-native view tree builder for Remote Compose documents.
//!
//! Translates `RcDocument` / `RcNode` trees and ordered `RcModifier` chains directly into
//! Rune `El` elements laid out natively by Rune's Taffy engine.

use rc_player_core::model::*;
use rc_player_core::stack_weights::effective_stack_gap;
use rc_player_core::wire::{bitmap_scale, click_type, dim_type, positioning};
use rune::tok::{Family, TextStyle};
use rune::{Align, Color, Cx, El, ScrollSpec, SurfaceFit, col, el, memo, row, text};

mod column;
mod flow;

use flow::{
    FlowLayout, FlowMeasurement, child_offer_for_flow, content_space, filled_height, flow_limit,
    flow_weight, fractional_flow_width, intrinsic_height_uses_children, needs_weighted_fill_height,
};

use crate::canvas::render_canvas_commands;
use crate::state::{RcPlayerState, RcVisibility, argb_to_color, rgba_floats_to_color};

/// Trait implemented by any Rune window state that owns an [`RcPlayerState`].
///
/// Implementing this trait lets host Rune applications embed [`render_rc_player`] directly
/// inside their own view hierarchy while preserving full click/interaction routing.
pub trait HasRcPlayer: 'static {
    fn rc_player(&self) -> &RcPlayerState;
    fn rc_player_mut(&mut self) -> &mut RcPlayerState;
}

impl HasRcPlayer for RcPlayerState {
    fn rc_player(&self) -> &RcPlayerState {
        self
    }

    fn rc_player_mut(&mut self) -> &mut RcPlayerState {
        self
    }
}

/// Top-level Rune view function for a standalone [`RcPlayerState`] application.
pub fn rc_player_view(state: &RcPlayerState, cx: &mut Cx<RcPlayerState>) -> El {
    render_rc_player_with_height(state, cx.window_size().1)
}

/// Renders the Remote Compose document owned by `state` as a Rune [`El`] subtree.
pub fn render_rc_player<S: HasRcPlayer>(state: &S) -> El {
    render_rc_player_with_height(state, state.rc_player().viewport.1)
}

fn render_rc_player_with_height<S: HasRcPlayer>(state: &S, viewport_height: f32) -> El {
    let player = state.rc_player();
    let (doc_w, doc_h) = player.logical_size();
    let unit_scale = player.unit_scale();

    let mut root = el()
        .key("rc-document-root")
        .size(doc_w, doc_h)
        .clip_rounded(0.0);

    // Component layout tree root (also hosts top-level draw_commands).
    let mut layout = ViewLayout {
        player,
        viewport_height,
        flow: FlowMeasurement::default(),
    };
    let viewport = LayoutOffer {
        estimated: (doc_w, doc_h),
        available: (doc_w, doc_h),
        measure_intrinsic_height: false,
        placement: WeightPlacement::Natural,
    };
    if let Some(child) = render_node::<S>(&mut layout, &player.doc.root, viewport, "r0") {
        root = root.child(child);
    }
    root.extend_children(layout.flow.probes);

    // Legacy click areas (pre-modifier click regions).
    for (idx, area) in player.doc.click_areas.iter().enumerate() {
        let l = player.store.resolve_word_finite(area.left) * unit_scale;
        let t = player.store.resolve_word_finite(area.top) * unit_scale;
        let r = player.store.resolve_word_finite(area.right) * unit_scale;
        let b = player.store.resolve_word_finite(area.bottom) * unit_scale;
        let w = (r - l).max(0.0);
        let h = (b - t).max(0.0);
        if w <= 0.0 || h <= 0.0 {
            continue;
        }
        let action_id = area.id;
        let metadata_id = area.metadata_id;
        let mut hit = el()
            .key(format!("rc-click-area-{idx}-{action_id}"))
            .absolute(l, t)
            .size(w, h)
            .on_press(move |s: &mut S| {
                let actions = if metadata_id >= 0 {
                    vec![RcAction::HostMetadataAction {
                        action_id,
                        metadata_text_id: metadata_id,
                    }]
                } else {
                    vec![RcAction::HostAction { action_id }]
                };
                s.rc_player_mut().dispatch_actions(&actions);
            });
        if area.content_description_id >= 0
            && let Some(desc) = player.store.texts.get(&area.content_description_id)
        {
            hit = hit.label(desc.clone());
        }
        root = root.child(hit);
    }

    root
}

/// Unwraps transparent `RcNodeKind::Content` wrapper children that Remote Compose inserts
/// between layout containers (`Column`, `Row`, `Box`, `Canvas`) and their actual children, as
/// `RcNode::stack_children` does; a Canvas also looks through its `CanvasContent`.
/// Returns `(flattened_children, collected_draw_commands, collected_component_ids)`.
fn unwrap_content_children<'a>(
    node: &'a RcNode,
) -> (Vec<&'a RcNode>, Vec<&'a RcDrawCommand>, Vec<i32>) {
    let is_canvas = matches!(node.kind, RcNodeKind::Canvas);
    let is_stack = matches!(
        node.kind,
        RcNodeKind::Row { .. } | RcNodeKind::Column { .. } | RcNodeKind::Flow { .. }
    );
    let is_bare_content = |child: &RcNode| {
        matches!(child.kind, RcNodeKind::Content)
            && child.modifiers.is_empty()
            && (!is_stack || child.conditional_guard.is_none())
    };
    let mut draws: Vec<&'a RcDrawCommand> = node.draw_commands.iter().collect();
    let mut comp_ids = vec![node.component_id];
    for child in node.children.iter().filter(|child| is_bare_content(child)) {
        comp_ids.push(child.component_id);
        draws.extend(child.draw_commands.iter());
    }

    let mut children = Vec::new();
    for child in node.stack_children() {
        if is_canvas && matches!(child.kind, RcNodeKind::CanvasContent) {
            comp_ids.push(child.component_id);
            draws.extend(child.draw_commands.iter());
            children.extend(child.children.iter());
        } else {
            children.push(child);
        }
    }

    (children, draws, comp_ids)
}

/// The visibility the node's last Visibility modifier resolves to.
fn node_visibility(player: &RcPlayerState, node: &RcNode) -> RcVisibility {
    node.modifiers
        .iter()
        .rev()
        .find_map(|modifier| match modifier {
            RcModifier::Visibility { visibility_id } => Some(RcVisibility::from_int(
                player
                    .store
                    .integers
                    .get(visibility_id)
                    .copied()
                    .unwrap_or(1),
            )),
            _ => None,
        })
        .unwrap_or(RcVisibility::Visible)
}

/// The sum of the weights along `stack` of its children that share its free space.
fn weights_sum(player: &RcPlayerState, stack: &RcNode, horizontal: bool) -> f32 {
    stack.weights_sum(
        horizontal,
        |child| node_visibility(player, child).is_gone(),
        |weight| player.store.resolve_word_finite(weight),
    )
}

/// Puts a weighted stack item in a slot that takes its share of the free space along the stack
/// (RowLayout.java:511) and spans the stack's cross axis. The item fills the slot along the stack,
/// so its padding and scroll sit inside the share, and keeps the stack's `cross_pos`.
fn grow_by_weight(
    player: &RcPlayerState,
    child: &RcNode,
    item: El,
    horizontal: bool,
    cross_pos: i32,
    weights_sum: f32,
) -> El {
    let share = child.weight_share(horizontal, weights_sum, |weight| {
        player.store.resolve_word_finite(weight)
    });
    match share {
        Some(share) => weighted_slot(item, horizontal, cross_pos, share),
        None => item,
    }
}

fn weighted_slot(item: El, horizontal: bool, cross_pos: i32, share: f32) -> El {
    // The slot's own axis is the stack's cross axis, where it aligns the item like the stack does.
    let slot = if horizontal {
        apply_col_alignment(col(), positioning::START, cross_pos)
            .min_w(0.0)
            .child(item.w_full())
    } else {
        apply_row_alignment(row(), cross_pos, positioning::TOP)
            .min_h(0.0)
            .child(item.h_full())
    };
    slot.grow(share).self_stretch()
}

struct ViewLayout<'a> {
    player: &'a RcPlayerState,
    viewport_height: f32,
    flow: FlowMeasurement,
}

#[derive(Clone, Copy)]
struct LayoutOffer {
    estimated: (f32, f32),
    available: (f32, f32),
    measure_intrinsic_height: bool,
    placement: WeightPlacement,
}

#[derive(Clone, Copy)]
enum WeightPlacement {
    Natural,
    Row,
    Column,
    Flow,
}

fn child_path(parent: &str, index: usize) -> String {
    format!("{parent}.{index}")
}

fn node_key(node: &RcNode, path: &str) -> String {
    format!("rc-{}-{path}", node.component_id)
}

fn render_node<S: HasRcPlayer>(
    layout: &mut ViewLayout<'_>,
    node: &RcNode,
    offer: LayoutOffer,
    path_key: &str,
) -> Option<El> {
    let player = layout.player;
    if !player.theme.matches_filter(node.theme_filter) {
        return None;
    }
    if let Some((uid, cond_type, left, right)) = node.conditional_guard
        && !player
            .store
            .eval_conditional_readonly(uid, cond_type, left, right)
    {
        return None;
    }

    // Check visibility modifier early so GONE nodes are omitted from layout.
    let visibility = node_visibility(player, node);
    if visibility.is_gone() {
        return None;
    }

    let unit_scale = player.unit_scale();
    let node_key = node_key(node, path_key);
    let (parent_w, parent_h) = offer.estimated;
    let (est_w, est_h) = estimate_node_size(player, node, parent_w, parent_h, unit_scale);
    let mut available = offer.available;
    if matches!(node.kind, RcNodeKind::Flow { .. })
        && matches!(
            offer.placement,
            WeightPlacement::Row | WeightPlacement::Flow
        )
        && flow_weight(player, node) > 0.0
        && let Some(width) = memo::layout_with(&node_key, |rect| rect[2])
    {
        // The resolved slot width determines which Flow lines fit beside its siblings.
        available.0 = width;
    }
    let measure_intrinsic_height =
        offer.measure_intrinsic_height || needs_weighted_fill_height(player, node, offer.placement);
    let child_offer = LayoutOffer {
        estimated: (est_w, est_h),
        measure_intrinsic_height: measure_intrinsic_height
            && intrinsic_height_uses_children(player, node),
        available: content_space(player, node, available, layout.viewport_height),
        placement: WeightPlacement::Natural,
    };
    let (flat_children, flat_draws, comp_ids) = unwrap_content_children(node);
    let owned_draws: Vec<RcDrawCommand> = flat_draws.into_iter().cloned().collect();

    let mut content = match &node.kind {
        RcNodeKind::Root | RcNodeKind::Content => {
            let mut container = el().w_full().h_full();
            let is_root = matches!(node.kind, RcNodeKind::Root);
            for (i, child) in flat_children.iter().enumerate() {
                if let Some(c) =
                    render_node::<S>(layout, child, child_offer, &child_path(path_key, i))
                {
                    // The document root offers its height to a Flow that fills. An auto-height
                    // Flow keeps the height of its rows instead of stretching on the cross axis.
                    let c = if is_root && matches!(child.kind, RcNodeKind::Flow { .. }) {
                        c.self_start()
                    } else {
                        c
                    };
                    container = container.child(c);
                }
            }
            container
        }
        RcNodeKind::Box { h_pos, v_pos } => render_box::<S>(
            layout,
            &flat_children,
            (*h_pos, *v_pos),
            child_offer,
            path_key,
        ),
        RcNodeKind::Row {
            h_pos,
            v_pos,
            spaced_by,
            ..
        } => {
            let gap = effective_stack_gap(*h_pos, player.store.resolve_word_finite(*spaced_by))
                * unit_scale;
            let mut container = row().gap(gap);
            container = apply_row_alignment(container, *h_pos, *v_pos);
            let weights_sum = weights_sum(player, node, true);
            let child_offer = LayoutOffer {
                placement: WeightPlacement::Row,
                ..child_offer
            };
            for (i, child) in node.stack_children().enumerate() {
                if !child.is_laid_out_in_stack() {
                    continue;
                }
                if let Some(c) =
                    render_node::<S>(layout, child, child_offer, &child_path(path_key, i))
                {
                    container = container.child(grow_by_weight(
                        player,
                        child,
                        c,
                        true,
                        *v_pos,
                        weights_sum,
                    ));
                }
            }
            container
        }
        RcNodeKind::Column {
            h_pos,
            v_pos,
            spaced_by,
            ..
        } => column::render::<S>(
            layout,
            node,
            *h_pos,
            *v_pos,
            *spaced_by,
            child_offer,
            path_key,
        ),
        RcNodeKind::Flow {
            h_pos,
            v_pos,
            spaced_by,
            max_items_per_row,
            max_lines,
        } => {
            let gap = effective_stack_gap(*h_pos, player.store.resolve_word_finite(*spaced_by))
                * unit_scale;
            let child_offer = child_offer_for_flow(layout, node, child_offer);
            let children: Vec<_> = node
                .stack_children()
                .enumerate()
                .filter(|(_, child)| child.is_laid_out_in_stack())
                .filter_map(|(i, child)| {
                    render_node::<S>(layout, child, child_offer, &child_path(path_key, i))
                        .map(|view| (child, view))
                })
                .collect();
            FlowLayout {
                max_items: flow_limit(*max_items_per_row),
                max_lines: flow_limit(*max_lines),
                gap,
                horizontal: *h_pos,
                vertical: *v_pos,
            }
            .render(layout, node, &node_key, children, child_offer.available)
        }
        RcNodeKind::State {
            h_pos,
            v_pos,
            index_id,
        } => {
            let idx = player
                .store
                .integers
                .get(index_id)
                .copied()
                .unwrap_or_else(|| player.store.floats.get(index_id).copied().unwrap_or(0.0) as i32)
                .max(0) as usize;
            let mut container = el();
            container = apply_box_alignment(container, *h_pos, *v_pos);
            if let Some(child) = flat_children.get(idx).or_else(|| flat_children.first())
                && let Some(c) =
                    render_node::<S>(layout, child, child_offer, &format!("{path_key}.s{idx}"))
            {
                container = container.child(c);
            }
            container
        }
        RcNodeKind::FitBox { h_pos, v_pos } => {
            let mut container = el();
            container = apply_box_alignment(container, *h_pos, *v_pos);
            if let Some(child) = flat_children.first()
                && let Some(c) =
                    render_node::<S>(layout, child, child_offer, &format!("{path_key}.f0"))
            {
                container = container.child(c);
            }
            container
        }
        RcNodeKind::Canvas | RcNodeKind::CanvasContent => {
            let mut child_els = Vec::new();
            for (i, child) in flat_children.iter().enumerate() {
                if let Some(c) =
                    render_node::<S>(layout, child, child_offer, &child_path(path_key, i))
                {
                    child_els.push(c);
                }
            }
            render_canvas_commands(player, &owned_draws, est_w, est_h, &comp_ids, child_els)
        }
        RcNodeKind::Text(props) => render_text(player, props, unit_scale),
        RcNodeKind::Image {
            bitmap_id,
            scale_type,
            alpha,
        } => render_image(player, *bitmap_id, *scale_type, *alpha),
        RcNodeKind::Custom { .. } | RcNodeKind::RcDoc { .. } => el(),
    };

    if owned_draws.is_empty()
        && matches!(node.kind, RcNodeKind::Box { .. })
        && let [child] = flat_children.as_slice()
        && let Some(width) = layout.flow.width(child)
    {
        layout.flow.record_width(player, node, width);
    }

    // If a non-Canvas container also carries draw commands (e.g. Box with Content draw ops),
    // layer them behind/with its content.
    if !matches!(node.kind, RcNodeKind::Canvas | RcNodeKind::CanvasContent)
        && !owned_draws.is_empty()
    {
        content =
            render_canvas_commands(player, &owned_draws, est_w, est_h, &comp_ids, vec![content]);
    }

    // Apply semantics (accessibility label / role).
    if let Some(sem) = &node.semantics {
        if sem.content_description_id >= 0
            && let Some(desc) = player.store.texts.get(&sem.content_description_id)
        {
            content = content.label(desc.clone());
        } else if sem.text_id >= 0
            && let Some(txt) = player.store.texts.get(&sem.text_id)
        {
            content = content.label(txt.clone());
        }
        let role = match sem.role {
            0 => Some("button"),
            1 => Some("checkbox"),
            2 => Some("switch"),
            3 => Some("radiobutton"),
            4 => Some("tab"),
            5 => Some("img"),
            _ => None,
        };
        if let Some(r) = role {
            content = content.role(r);
        }
        if sem.clickable {
            content = content.focusable(true);
        }
    }

    // Apply visibility INVISIBLE (takes layout space, opacity 0).
    if visibility == RcVisibility::Invisible {
        content = content.opacity(0.0);
    }

    if measure_intrinsic_height {
        layout
            .flow
            .probe_intrinsic_height(player, node, &node_key, &content, offer.available);
    }
    // Apply ordered modifier chain from innermost to outermost.
    let wrapped = apply_modifiers::<S>(layout, node, content, &node_key, unit_scale, offer);
    Some(wrapped)
}

fn render_box<S: HasRcPlayer>(
    layout: &mut ViewLayout<'_>,
    children: &[&RcNode],
    (h_pos, v_pos): (i32, i32),
    offer: LayoutOffer,
    path_key: &str,
) -> El {
    let mut rendered = Vec::new();
    for (i, child) in children.iter().enumerate() {
        if let Some(c) = render_node::<S>(layout, child, offer, &child_path(path_key, i)) {
            rendered.push(c);
        }
    }

    if rendered.len() <= 1 {
        let mut container = apply_box_alignment(el(), h_pos, v_pos);
        if let Some(only) = rendered.into_iter().next() {
            container = container.child(only);
        }
        return container;
    }

    // Multiple children in a Compose Box stack on top of each other.
    // The first child participates in normal flow for wrap-content sizing;
    // subsequent children overlay the Box bounds with the same alignment.
    let mut container = apply_box_alignment(el(), h_pos, v_pos);
    let mut iter = rendered.into_iter();
    if let Some(first) = iter.next() {
        container = container.child(first);
    }
    for overlay_child in iter {
        let overlay = apply_box_alignment(
            el().pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0)),
            h_pos,
            v_pos,
        )
        .child(overlay_child);
        container = container.child(overlay);
    }
    container
}

fn render_text(player: &RcPlayerState, props: &RcTextProps, unit_scale: f32) -> El {
    let content = player
        .store
        .texts
        .get(&props.text_id)
        .cloned()
        .unwrap_or_default();

    let raw_size = player.store.resolve_word_finite(props.font_size);
    let font_size = if raw_size > 0.0 {
        raw_size * unit_scale
    } else {
        14.0
    };
    let font_weight = player.store.resolve_word_finite(props.font_weight);
    let font_weight = if font_weight > 0.0 {
        font_weight.clamp(100.0, 900.0)
    } else {
        400.0
    };

    let mut style = TextStyle::new(font_size, font_weight);
    if props.font_style == 1 {
        style = style.italic();
    }
    if props.font_family_id >= 0
        && let Some(fam) = player.store.texts.get(&props.font_family_id)
        && (fam.eq_ignore_ascii_case("monospace") || fam.eq_ignore_ascii_case("mono"))
    {
        style.family = Family::Mono;
    }
    if let Some(ls) = props.letter_spacing {
        let v = player.store.resolve_word_finite(ls) * unit_scale;
        if v.is_finite() {
            style.tracking = v;
        }
    }
    if let Some(mult) = props.line_height_mult {
        let m = player.store.resolve_word_finite(mult);
        if m > 0.0 {
            style.line_height = font_size * m;
        }
    } else if let Some(add) = props.line_height_add {
        let a = player.store.resolve_word_finite(add) * unit_scale;
        if a > 0.0 {
            style.line_height = font_size + a;
        }
    }

    let argb = player.store.resolve_color(props.color_id, props.color_argb);
    let color = argb_to_color(argb);

    let align = match props.text_align {
        3 => Align::Center,
        2 | 6 => Align::End,
        _ => Align::Start,
    };

    let mut el = text(content).font(style).color(color).align(align);

    if props.max_lines == 1 {
        if props.overflow == 2 {
            el = el.truncate();
        } else {
            el = el.max_lines(1);
        }
    } else if props.max_lines > 1 && props.max_lines < i32::MAX {
        el = el.wrap().max_lines(props.max_lines as usize);
    } else {
        el = el.wrap();
    }

    el
}

fn render_image(
    player: &RcPlayerState,
    bitmap_id: i32,
    scale_type: i32,
    alpha: rc_player_core::wire::FloatWord,
) -> El {
    let alpha_v = player.store.resolve_word_finite(alpha).clamp(0.0, 1.0);
    let fit = match scale_type {
        bitmap_scale::CROP | bitmap_scale::FILL_BOUNDS => SurfaceFit::Fill,
        _ => SurfaceFit::Fit,
    };
    if let Some(pixels) = player.bitmaps.get(&bitmap_id) {
        el().pixels_fit(pixels, fit).opacity(alpha_v)
    } else {
        el().opacity(alpha_v)
    }
}

fn apply_modifiers<S: HasRcPlayer>(
    layout: &ViewLayout<'_>,
    node: &RcNode,
    mut current: El,
    node_key: &str,
    unit_scale: f32,
    offer: LayoutOffer,
) -> El {
    let player = layout.player;
    // A stack filled by weights fills through every wrapper its padding or scroll adds.
    let weights_fill = node.weights_fill(
        |child| node_visibility(player, child).is_gone(),
        |weight| player.store.resolve_word_finite(weight),
    );
    let weighted_width = node.weight(true).is_some();
    let weighted_height = node.weight(false).is_some();
    let fill_width = matches!(
        offer.placement,
        WeightPlacement::Row | WeightPlacement::Flow
    ) && flow_weight(player, node) > 0.0;
    let fill_height = matches!(offer.placement, WeightPlacement::Column)
        && node
            .weight(false)
            .is_some_and(|word| player.store.resolve_word_finite(word) > 0.0);
    let flow_weighted = fill_width && matches!(offer.placement, WeightPlacement::Flow);
    let fill = |mut element: El| {
        if weights_fill.width || fill_width {
            element = element.w_full();
        }
        if weights_fill.height || fill_height {
            element = element.h_full();
        }
        element
    };
    current = fill(current);
    // Process modifiers in reverse order so earlier (outer) modifiers wrap later (inner) ones,
    // matching Compose's Modifier chain semantics.
    for (idx, modifier) in node.modifiers.iter().enumerate().rev() {
        match modifier {
            RcModifier::Width { .. } if weighted_width => {}
            RcModifier::Width {
                dim_type: dt,
                value,
            } => {
                let v = player.store.resolve_word_finite(*value);
                current = match *dt {
                    dim_type::EXACT => current.w((v * unit_scale).max(0.0)),
                    dim_type::EXACT_DP => current.w(v.max(0.0)),
                    dim_type::FILL | dim_type::FILL_PARENT_MAX_WIDTH => {
                        if matches!(node.kind, RcNodeKind::Flow { .. })
                            && dim_type::fill_fraction(v) < 1.0
                            && let Some(width) =
                                fractional_flow_width(player, node, offer.available.0)
                        {
                            current.w(width)
                        } else {
                            current.w_full()
                        }
                    }
                    // The stack gives the whole item its share (`grow_by_weight`).
                    dim_type::WEIGHT => current,
                    dim_type::WRAP | dim_type::INTRINSIC_MIN | dim_type::INTRINSIC_MAX => {
                        current.w_fit()
                    }
                    _ => current,
                };
            }
            RcModifier::Height { .. } if weighted_height => {}
            RcModifier::Height {
                dim_type: dt,
                value,
            } => {
                let v = player.store.resolve_word_finite(*value);
                current = match *dt {
                    dim_type::EXACT => current.h((v * unit_scale).max(0.0)),
                    dim_type::EXACT_DP => current.h(v.max(0.0)),
                    dim_type::FILL | dim_type::FILL_PARENT_MAX_HEIGHT => {
                        if matches!(offer.placement, WeightPlacement::Flow)
                            && let Some(height) = filled_height(
                                player,
                                node,
                                offer.available.1,
                                layout.viewport_height,
                            )
                        {
                            current.h(height)
                        } else {
                            current.h_full()
                        }
                    }
                    dim_type::WEIGHT => current,
                    dim_type::WRAP | dim_type::INTRINSIC_MIN | dim_type::INTRINSIC_MAX => {
                        current.h_fit()
                    }
                    _ => current,
                };
            }
            RcModifier::WidthIn { .. } if flow_weighted => {}
            RcModifier::WidthIn { min, max } => {
                let min_v = player.store.resolve_word(*min) * unit_scale;
                let max_v = player.store.resolve_word(*max) * unit_scale;
                if min_v.is_finite() && min_v > 0.0 {
                    current = current.min_w(min_v);
                }
                if max_v.is_finite() && max_v > 0.0 && max_v < 1e7 {
                    current = current.max_w(max_v);
                }
            }
            RcModifier::HeightIn { min, max } => {
                let min_v = player.store.resolve_word(*min) * unit_scale;
                let max_v = player.store.resolve_word(*max) * unit_scale;
                if min_v.is_finite() && min_v > 0.0 {
                    current = current.min_h(min_v);
                }
                if max_v.is_finite() && max_v > 0.0 && max_v < 1e7 {
                    current = current.max_h(max_v);
                }
            }
            RcModifier::DimensionConstraints {
                constraint_type: 0 | 2,
                ..
            } if flow_weighted => {}
            RcModifier::DimensionConstraints {
                constraint_type,
                min,
                max,
            } => {
                let min_v = player.store.resolve_word(*min) * unit_scale;
                let max_v = player.store.resolve_word(*max) * unit_scale;
                if *constraint_type == 0 {
                    if min_v.is_finite() && min_v > 0.0 {
                        current = current.min_w(min_v);
                    }
                    if max_v.is_finite() && max_v > 0.0 && max_v < 1e7 {
                        current = current.max_w(max_v);
                    }
                } else {
                    if min_v.is_finite() && min_v > 0.0 {
                        current = current.min_h(min_v);
                    }
                    if max_v.is_finite() && max_v > 0.0 && max_v < 1e7 {
                        current = current.max_h(max_v);
                    }
                }
            }
            RcModifier::Padding {
                left,
                top,
                right,
                bottom,
            } => {
                let l = player.store.resolve_word_finite(*left).max(0.0) * unit_scale;
                let t = player.store.resolve_word_finite(*top).max(0.0) * unit_scale;
                let r = player.store.resolve_word_finite(*right).max(0.0) * unit_scale;
                let b = player.store.resolve_word_finite(*bottom).max(0.0) * unit_scale;
                current = el().pl(l).pt(t).pr(r).pb(b).child(current);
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
                let color =
                    resolve_modifier_color(player, *flags, *color_id, *red, *green, *blue, *alpha);
                current = current.fill(color);
                if *shape_type == 1 {
                    current = current.radius(9999.0);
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
                    resolve_modifier_color(player, *flags, *color_id, *red, *green, *blue, *alpha);
                let bw = player.store.resolve_word_finite(*width).max(0.0) * unit_scale;
                let rc = player.store.resolve_word_finite(*rounded_corner).max(0.0) * unit_scale;
                current = current.border(bw, color);
                if *shape_type == 1 {
                    current = current.radius(9999.0);
                } else if rc > 0.0 {
                    current = current.radius(rc);
                }
            }
            RcModifier::ClipRect => {
                current = current.clip_rounded(0.0);
            }
            RcModifier::RoundedClipRect {
                top_start,
                top_end,
                bottom_start,
                bottom_end,
            } => {
                let tl = player.store.resolve_word_finite(*top_start).max(0.0) * unit_scale;
                let tr = player.store.resolve_word_finite(*top_end).max(0.0) * unit_scale;
                let br = player.store.resolve_word_finite(*bottom_end).max(0.0) * unit_scale;
                let bl = player.store.resolve_word_finite(*bottom_start).max(0.0) * unit_scale;
                current = current
                    .corners([tl, tr, br, bl])
                    .clip_corners([tl, tr, br, bl]);
            }
            RcModifier::ClipPath { .. } => {
                current = current.clip_rounded(0.0);
            }
            RcModifier::Offset { x, y } => {
                let ox = player.store.resolve_word_finite(*x) * unit_scale;
                let oy = player.store.resolve_word_finite(*y) * unit_scale;
                current = current.offset(ox, oy);
            }
            RcModifier::ZIndex { value } => {
                let z = player.store.resolve_word_finite(*value);
                let order = z.round().clamp(i16::MIN as f32, i16::MAX as f32) as i16;
                current = current.paint_order(order);
            }
            RcModifier::GraphicsLayer {
                alpha,
                scale_x,
                scale_y,
                rotation_z,
                translation_x,
                translation_y,
                shadow_elevation,
                shape,
                shape_radius,
            } => {
                if let Some(a) = alpha {
                    current = current.opacity(player.store.resolve_word_finite(*a).clamp(0.0, 1.0));
                }
                if let (Some(sx), Some(sy)) = (scale_x, scale_y) {
                    let s = (player.store.resolve_word_finite(*sx)
                        + player.store.resolve_word_finite(*sy))
                        * 0.5;
                    if (s - 1.0).abs() > 1e-4 {
                        current = current.scale(s);
                    }
                } else if let Some(sx) = scale_x {
                    let s = player.store.resolve_word_finite(*sx);
                    if (s - 1.0).abs() > 1e-4 {
                        current = current.scale(s);
                    }
                }
                if let Some(rz) = rotation_z {
                    let deg = player.store.resolve_word_finite(*rz);
                    if deg.abs() > 1e-4 {
                        current = current.rotate(deg.to_radians());
                    }
                }
                if translation_x.is_some() || translation_y.is_some() {
                    let tx = translation_x
                        .map(|w| player.store.resolve_word_finite(w) * unit_scale)
                        .unwrap_or(0.0);
                    let ty = translation_y
                        .map(|w| player.store.resolve_word_finite(w) * unit_scale)
                        .unwrap_or(0.0);
                    current = current.offset(tx, ty);
                }
                if let Some(elev) = shadow_elevation {
                    let e = player.store.resolve_word_finite(*elev) * unit_scale;
                    if e > 0.0 {
                        current = current.shadow(
                            e * 0.5,
                            e * 1.5,
                            Color {
                                r: 0.0,
                                g: 0.0,
                                b: 0.0,
                                a: 0.25,
                            },
                        );
                    }
                }
                if let Some(r) = shape_radius {
                    let rv = player.store.resolve_word_finite(*r).max(0.0) * unit_scale;
                    if rv > 0.0 {
                        current = current.radius(rv).clip_rounded(rv);
                    }
                } else if *shape == Some(1) {
                    current = current.radius(9999.0).clip_rounded(9999.0);
                }
            }
            RcModifier::Scroll {
                direction,
                position,
                ..
            } => {
                let scroll_key = format!("{node_key}-scroll-{idx}");
                let mut scroller = el().key(scroll_key).min_h(0.0).min_w(0.0).clip_rounded(0.0);
                if *direction == 1 {
                    scroller = scroller.scroll_x();
                } else {
                    scroller = scroller.scroll(ScrollSpec::default());
                }
                let _pos_var = position.reference_id();
                current = scroller.child(current);
            }
            RcModifier::Click { actions } => {
                let actions = actions.clone();
                current = current.on_press(move |s: &mut S| {
                    s.rc_player_mut().dispatch_actions(&actions);
                });
            }
            RcModifier::MultiClick {
                click_type: ct,
                actions,
            } => {
                let actions = actions.clone();
                match *ct {
                    click_type::DOUBLE_CLICK => {
                        current = current.on_double_press(move |s: &mut S| {
                            s.rc_player_mut().dispatch_actions(&actions);
                        });
                    }
                    _ => {
                        current = current.on_press(move |s: &mut S| {
                            s.rc_player_mut().dispatch_actions(&actions);
                        });
                    }
                }
            }
            RcModifier::TouchDown { actions } => {
                let actions = actions.clone();
                current = current.press_on_down().on_press(move |s: &mut S| {
                    s.rc_player_mut().dispatch_actions(&actions);
                });
            }
            RcModifier::TouchUp { actions } => {
                let actions = actions.clone();
                current = current.on_press(move |s: &mut S| {
                    s.rc_player_mut().dispatch_actions(&actions);
                });
            }
            RcModifier::Visibility { .. }
            | RcModifier::TouchCancel { .. }
            | RcModifier::Marquee { .. }
            | RcModifier::Ripple
            | RcModifier::AlignBy { .. }
            | RcModifier::CollapsiblePriority { .. } => {}
        }
        current = fill(current);
    }

    current.key(node_key.to_string())
}

fn resolve_modifier_color(
    player: &RcPlayerState,
    flags: i32,
    color_id: i32,
    red: rc_player_core::wire::FloatWord,
    green: rc_player_core::wire::FloatWord,
    blue: rc_player_core::wire::FloatWord,
    alpha: rc_player_core::wire::FloatWord,
) -> Color {
    if (flags & 2) != 0
        && color_id >= 0
        && let Some(&argb) = player.store.colors.get(&color_id)
    {
        return argb_to_color(argb);
    }
    let r = player.store.resolve_word_finite(red);
    let g = player.store.resolve_word_finite(green);
    let b = player.store.resolve_word_finite(blue);
    let a = player.store.resolve_word_finite(alpha);
    rgba_floats_to_color(r, g, b, a)
}

fn apply_row_alignment(mut el: El, h_pos: i32, v_pos: i32) -> El {
    el = match h_pos {
        positioning::CENTER => el.justify_center(),
        positioning::END => el.justify_end(),
        positioning::SPACE_BETWEEN => el.justify_between(),
        positioning::SPACE_EVENLY => el.justify_evenly(),
        positioning::SPACE_AROUND => el.justify_around(),
        _ => el.justify_start(),
    };
    match v_pos {
        positioning::CENTER => el.items_center(),
        positioning::BOTTOM | positioning::END => el.items_end(),
        _ => el.items_start(),
    }
}

fn apply_col_alignment(mut el: El, h_pos: i32, v_pos: i32) -> El {
    el = match v_pos {
        positioning::CENTER => el.justify_center(),
        positioning::BOTTOM | positioning::END => el.justify_end(),
        positioning::SPACE_BETWEEN => el.justify_between(),
        positioning::SPACE_EVENLY => el.justify_evenly(),
        positioning::SPACE_AROUND => el.justify_around(),
        _ => el.justify_start(),
    };
    match h_pos {
        positioning::CENTER => el.items_center(),
        positioning::END => el.items_end(),
        _ => el.items_start(),
    }
}

fn apply_box_alignment(mut el: El, h_pos: i32, v_pos: i32) -> El {
    el = match h_pos {
        positioning::CENTER => el.justify_center(),
        positioning::END => el.justify_end(),
        _ => el.justify_start(),
    };
    match v_pos {
        positioning::CENTER => el.items_center(),
        positioning::BOTTOM | positioning::END => el.items_end(),
        _ => el.items_start(),
    }
}

fn estimate_node_size(
    player: &RcPlayerState,
    node: &RcNode,
    parent_w: f32,
    parent_h: f32,
    unit_scale: f32,
) -> (f32, f32) {
    let mut w = parent_w;
    let mut h = parent_h;
    for m in &node.modifiers {
        match m {
            RcModifier::Width {
                dim_type: dim_type::EXACT,
                value,
            } => {
                let v = player.store.resolve_word_finite(*value) * unit_scale;
                if v > 0.0 {
                    w = v;
                }
            }
            RcModifier::Width {
                dim_type: dim_type::EXACT_DP,
                value,
            } => {
                let v = player.store.resolve_word_finite(*value);
                if v > 0.0 {
                    w = v;
                }
            }
            RcModifier::Height {
                dim_type: dim_type::EXACT,
                value,
            } => {
                let v = player.store.resolve_word_finite(*value) * unit_scale;
                if v > 0.0 {
                    h = v;
                }
            }
            RcModifier::Height {
                dim_type: dim_type::EXACT_DP,
                value,
            } => {
                let v = player.store.resolve_word_finite(*value);
                if v > 0.0 {
                    h = v;
                }
            }
            _ => {}
        }
    }
    (w, h)
}
