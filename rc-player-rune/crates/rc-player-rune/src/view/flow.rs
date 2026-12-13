use rc_player_core::model::{RcModifier, RcNode, RcNodeKind};
use rc_player_core::wire::{FloatWord, dim_type, positioning};
use rune::{El, col, el, memo, row};
use std::collections::HashMap;

use super::{
    LayoutOffer, ViewLayout, WeightPlacement, apply_col_alignment, apply_row_alignment,
    weighted_slot,
};
use crate::state::RcPlayerState;

pub(super) fn flow_limit(wire_limit: i32) -> usize {
    if wire_limit == i32::MAX {
        usize::MAX
    } else {
        wire_limit.max(0) as usize
    }
}

/// The outer measured size and the space its contents receive, when the wire gives an exact size.
struct FlowDimension {
    outer: f32,
    body: f32,
    inner: f32,
    intrinsic: f32,
    exact: bool,
}

pub(super) fn fractional_flow_width(
    player: &RcPlayerState,
    node: &RcNode,
    available: f32,
) -> Option<f32> {
    flow_dimension(player, node, true, Some(available), None).map(|size| size.body)
}

pub(super) fn authored_height(player: &RcPlayerState, node: &RcNode) -> Option<f32> {
    flow_dimension(player, node, false, None, None).map(|size| size.outer)
}

pub(super) fn flow_child_fills_height(node: &RcNode) -> bool {
    matches!(node.kind, RcNodeKind::Flow { .. })
        && node
            .stack_children()
            .any(|child| child.is_laid_out_in_stack() && fills_height(child))
}

pub(super) fn child_offer_for_flow(
    layout: &ViewLayout<'_>,
    node: &RcNode,
    offer: LayoutOffer,
) -> LayoutOffer {
    let available_height = if layout.player.doc.header.uses_fractional_fill()
        && authored_height(layout.player, node).is_none()
    {
        offer.available.1.min(layout.viewport_height)
    } else {
        offer.available.1
    };
    LayoutOffer {
        available: (offer.available.0, available_height),
        placement: WeightPlacement::Flow,
        ..offer
    }
}

pub(super) fn filled_height(
    player: &RcPlayerState,
    node: &RcNode,
    available: f32,
    viewport_height: f32,
) -> Option<f32> {
    if !fills_height(node) {
        return None;
    }
    flow_dimension(player, node, false, Some(available), Some(viewport_height))
        .map(|size| size.body)
}

fn fills_height(node: &RcNode) -> bool {
    node.modifiers
        .iter()
        .find_map(|modifier| match modifier {
            RcModifier::Height { dim_type, .. } => Some(*dim_type),
            _ => None,
        })
        .is_some_and(|height| matches!(height, dim_type::FILL | dim_type::FILL_PARENT_MAX_HEIGHT))
}

pub(super) fn content_space(
    player: &RcPlayerState,
    node: &RcNode,
    (width, height): (f32, f32),
    viewport_height: f32,
) -> (f32, f32) {
    (
        flow_dimension(player, node, true, Some(width), None).map_or(width, |size| size.inner),
        flow_dimension(player, node, false, Some(height), Some(viewport_height))
            .map_or(height, |size| size.inner),
    )
}

fn flow_dimension(
    player: &RcPlayerState,
    node: &RcNode,
    horizontal: bool,
    available: Option<f32>,
    viewport_height: Option<f32>,
) -> Option<FlowDimension> {
    let scale = player.unit_scale();
    let mut exact_size = None;
    let mut has_dimension = false;
    let mut fraction = 1.0;
    let mut fill_viewport_height = false;
    let (mut outer_padding, mut inner_padding) = (0.0, 0.0);
    let mut min = 0.0f32;
    let mut max = f32::INFINITY;
    for modifier in &node.modifiers {
        match modifier {
            RcModifier::Width { dim_type, value } | RcModifier::Height { dim_type, value }
                if !has_dimension && matches!(modifier, RcModifier::Width { .. }) == horizontal =>
            {
                let authored_size = player.store.resolve_word_finite(*value);
                has_dimension = true;
                exact_size = match *dim_type {
                    dim_type::EXACT => Some((authored_size * scale).max(0.0)),
                    dim_type::EXACT_DP => Some(authored_size.max(0.0)),
                    _ => None,
                };
                if horizontal
                    && matches!(node.kind, RcNodeKind::Flow { .. })
                    && matches!(*dim_type, dim_type::FILL | dim_type::FILL_PARENT_MAX_WIDTH)
                {
                    fraction = dim_type::fill_fraction(authored_size);
                }
                if !horizontal
                    && matches!(*dim_type, dim_type::FILL | dim_type::FILL_PARENT_MAX_HEIGHT)
                    && player.doc.header.uses_fractional_fill()
                {
                    fraction =
                        dim_type::flow_fill_fraction(*value, player.store.resolve_word(*value));
                    fill_viewport_height = *dim_type == dim_type::FILL_PARENT_MAX_HEIGHT;
                }
            }
            RcModifier::Padding {
                left,
                top,
                right,
                bottom,
            } => {
                let (first, last) = if horizontal {
                    (left, right)
                } else {
                    (top, bottom)
                };
                let padding = (player.store.resolve_word_finite(*first).max(0.0)
                    + player.store.resolve_word_finite(*last).max(0.0))
                    * scale;
                if has_dimension {
                    inner_padding += padding;
                } else {
                    outer_padding += padding;
                }
            }
            _ => {
                if let Some((min_word, max_word)) = flow_constraints(modifier, horizontal) {
                    let lower = player.store.resolve_word(min_word) * scale;
                    let upper = player.store.resolve_word(max_word) * scale;
                    if lower.is_finite() && lower > 0.0 {
                        min = min.max(lower);
                    }
                    if upper.is_finite() && upper > 0.0 && upper < 1e7 {
                        max = max.min(upper);
                    }
                }
            }
        }
    }
    let size = exact_size.or_else(|| {
        available.map(|available| {
            let limit = (available - outer_padding).max(0.0);
            let basis = if fill_viewport_height {
                viewport_height.map_or(limit, |height| (height - outer_padding).max(0.0))
            } else {
                limit
            };
            (basis * fraction).min(limit)
        })
    })?;
    let size = size.max(min).min(max);
    let intrinsic = exact_size.unwrap_or(0.0);
    let intrinsic = if player.doc.header.uses_compositional_measure() {
        intrinsic
    } else {
        intrinsic.max(min)
    };
    Some(FlowDimension {
        outer: size + outer_padding,
        body: size,
        inner: (size - inner_padding).max(0.0),
        intrinsic: intrinsic + outer_padding,
        exact: exact_size.is_some(),
    })
}

fn wraps_width(node: &RcNode) -> bool {
    node.modifiers
        .iter()
        .find_map(|modifier| match modifier {
            RcModifier::Width { dim_type, .. } => Some(*dim_type),
            _ => None,
        })
        .is_none_or(|kind| {
            matches!(
                kind,
                dim_type::WRAP | dim_type::INTRINSIC_MIN | dim_type::INTRINSIC_MAX
            )
        })
}

fn flow_constraints(modifier: &RcModifier, horizontal: bool) -> Option<(FloatWord, FloatWord)> {
    match modifier {
        RcModifier::WidthIn { min, max }
        | RcModifier::DimensionConstraints {
            constraint_type: 0 | 2,
            min,
            max,
        } if horizontal => Some((*min, *max)),
        RcModifier::HeightIn { min, max }
        | RcModifier::DimensionConstraints {
            constraint_type: 1 | 3,
            min,
            max,
        } if !horizontal => Some((*min, *max)),
        _ => None,
    }
}

/// Empty weighted boxes contribute their minimum until the line gets its free space.
fn flow_item_width(player: &RcPlayerState, node: &RcNode) -> Option<f32> {
    if flow_weight(player, node) > 0.0 {
        return empty_box(node).then(|| flow_minimum_width(player, node));
    }
    flow_dimension(player, node, true, None, None).map(|size| size.outer)
}

fn empty_box(node: &RcNode) -> bool {
    matches!(node.kind, RcNodeKind::Box { .. })
        && node.stack_children().next().is_none()
        && node.draw_commands.is_empty()
}

fn intrinsic_column(node: &RcNode) -> Option<bool> {
    match node.kind {
        RcNodeKind::Column {
            collapsible: false, ..
        } => Some(true),
        RcNodeKind::Box { .. }
        | RcNodeKind::Row {
            collapsible: false, ..
        }
        | RcNodeKind::Flow { .. } => Some(false),
        _ => None,
    }
}

fn has_exact_intrinsic_height(player: &RcPlayerState, height: &FlowDimension) -> bool {
    height.exact && player.doc.header.uses_compositional_measure()
}

pub(super) fn intrinsic_height_uses_children(player: &RcPlayerState, node: &RcNode) -> bool {
    intrinsic_column(node).is_some()
        && flow_dimension(player, node, false, Some(0.0), None)
            .is_some_and(|height| !has_exact_intrinsic_height(player, &height))
}

pub(super) fn needs_weighted_fill_height(
    player: &RcPlayerState,
    node: &RcNode,
    placement: WeightPlacement,
) -> bool {
    matches!(placement, WeightPlacement::Flow)
        && fills_height(node)
        && flow_weight(player, node) > 0.0
}

fn intrinsic_height_key(player: &RcPlayerState, node_key: &str) -> String {
    format!("rc-flow-height-{player:p}-{node_key}")
}

pub(super) fn flow_weight(player: &RcPlayerState, node: &RcNode) -> f64 {
    node.weight(true).map_or(0.0, |weight| {
        f64::from(player.store.resolve_word_finite(weight).max(0.0))
    })
}

fn flow_minimum_width(player: &RcPlayerState, node: &RcNode) -> f32 {
    node.modifiers
        .iter()
        .filter_map(|modifier| flow_constraints(modifier, true))
        .map(|(min, _)| player.store.resolve_word_finite(min) * player.unit_scale())
        .fold(0.0, f32::max)
}

/// Probes lay out beside the document content so Rune supplies the host's text and scale.
/// Keeping them together also keeps cloned descendants free of nested probes.
#[derive(Default)]
pub(super) struct FlowMeasurement {
    pub(super) probes: Vec<El>,
    widths: HashMap<*const RcNode, f32>,
    measured_heights: HashMap<*const RcNode, Option<f32>>,
}

impl FlowMeasurement {
    pub(super) fn width(&self, node: &RcNode) -> Option<f32> {
        self.widths.get(&std::ptr::from_ref(node)).copied()
    }

    pub(super) fn probe_intrinsic_height(
        &mut self,
        player: &RcPlayerState,
        node: &RcNode,
        node_key: &str,
        content: &El,
        available: (f32, f32),
    ) {
        if intrinsic_column(node).is_some() {
            return;
        }
        let key = intrinsic_height_key(player, node_key);
        self.measured_heights.insert(
            std::ptr::from_ref(node),
            memo::layout_size(&key).map(|[_, height]| height),
        );
        self.probes.push(
            flow_probe(available)
                .items_start()
                .child(content.clone().key(key).w_fit().h_fit()),
        );
    }

    fn intrinsic_height(&self, player: &RcPlayerState, node: &RcNode) -> Option<f32> {
        let height = flow_dimension(player, node, false, Some(0.0), None)?;
        let Some(column) = intrinsic_column(node) else {
            // A hidden child had no host measurement. A pending probe requests another layout.
            let measured = self
                .measured_heights
                .get(&std::ptr::from_ref(node))
                .copied()
                .unwrap_or(Some(0.0))?;
            // TextLayout exposes its measured text height regardless of its modifiers.
            return Some(if matches!(node.kind, RcNodeKind::Text(_)) {
                measured
            } else {
                measured.max(height.intrinsic)
            });
        };
        if has_exact_intrinsic_height(player, &height) {
            return Some(height.intrinsic);
        }
        // A Column sums intrinsic child heights without gaps. Row and Flow use the tallest child.
        let content = node
            .stack_children()
            .filter(|child| child.is_laid_out_in_stack())
            .try_fold(0.0f32, |total, child| {
                let height = self.intrinsic_height(player, child)?;
                Some(if column {
                    total + height
                } else {
                    total.max(height)
                })
            })?;
        Some(height.intrinsic.max(content))
    }

    // Retained rows give their parent an intrinsic width in this build, without
    // requiring one Rune layout retry for each nested Flow.
    pub(super) fn record_width(&mut self, player: &RcPlayerState, node: &RcNode, width: f32) {
        if !wraps_width(node) {
            return;
        }
        let padding: f32 = node
            .modifiers
            .iter()
            .filter_map(|modifier| match modifier {
                RcModifier::Padding { left, right, .. } => Some(
                    player.store.resolve_word_finite(*left).max(0.0)
                        + player.store.resolve_word_finite(*right).max(0.0),
                ),
                _ => None,
            })
            .sum();
        let intrinsic_width = width + padding * player.unit_scale();
        if let Some(size) = flow_dimension(player, node, true, Some(intrinsic_width), None) {
            self.widths.insert(std::ptr::from_ref(node), size.outer);
        }
    }

    fn resolve(
        &mut self,
        player: &RcPlayerState,
        scope: &str,
        children: &[(&RcNode, El)],
        available: (f32, f32),
        sizes: &mut [[Option<f32>; 2]],
    ) {
        let mut probe = flow_probe(available);
        let mut needs_measurement = false;
        for (index, ((node, view), size)) in children.iter().zip(sizes.iter_mut()).enumerate() {
            if size.iter().all(Option::is_some) {
                continue;
            }
            needs_measurement = true;
            let key = format!("{scope}-{index}");
            if let Some([width, height]) = memo::layout_size(&key) {
                size[0].get_or_insert(width);
                size[1].get_or_insert(height);
            }
            let mut view = view.clone().key(key).shrink();
            if flow_weight(player, node) > 0.0 {
                // The probe measures what the child needs before it is given a share.
                view = view.w_fit();
            }
            probe = probe.child(
                row()
                    .absolute(0.0, 0.0)
                    .size(available.0, available.1)
                    .items_start()
                    .child(view),
            );
        }
        if needs_measurement {
            self.probes.push(probe.key(scope));
        }
    }
}

fn flow_probe((width, height): (f32, f32)) -> El {
    el().absolute(0.0, 0.0)
        .size(width, height)
        .inert()
        .opacity(0.0)
        .instant_changes()
        .a11y_hidden()
}

pub(super) struct FlowLayout {
    pub(super) max_items: usize,
    pub(super) max_lines: usize,
    pub(super) gap: f32,
    pub(super) horizontal: i32,
    pub(super) vertical: i32,
}

struct FlowItem {
    weight: f64,
    width: f32,
    height: f32,
    clamp_width: bool,
    clamp_height: bool,
}

impl FlowLayout {
    pub(super) fn render(
        self,
        layout: &mut ViewLayout<'_>,
        node: &RcNode,
        node_key: &str,
        children: Vec<(&RcNode, El)>,
        (max_width, offered_height): (f32, f32),
    ) -> El {
        let player = layout.player;
        if self.max_items == 0 || self.max_lines == 0 {
            layout.flow.record_width(player, node, 0.0);
            return col();
        }
        let exact_height = flow_dimension(player, node, false, None, None);
        let filled_child = children.iter().any(|(child, _)| fills_height(child));
        if self.max_items == usize::MAX
            && self.max_lines == usize::MAX
            && exact_height.is_none()
            && !filled_child
            && children
                .iter()
                .all(|(child, _)| flow_weight(player, child) == 0.0)
        {
            return render_flex_flow(player, children, self.gap, self.horizontal, self.vertical);
        }

        let max_height = if exact_height.is_some() || filled_child {
            offered_height
        } else {
            f32::INFINITY
        };
        let mut sizes: Vec<_> = children
            .iter()
            .map(|(child, _)| {
                let width = if self.max_items == 1 && !wraps_width(node) {
                    Some(0.0)
                } else {
                    flow_item_width(player, child).or_else(|| layout.flow.width(child))
                };
                let height = if max_height.is_finite() {
                    let fill = fills_height(child).then_some(max_height);
                    flow_dimension(player, child, false, fill, Some(layout.viewport_height))
                        .map(|size| size.outer)
                } else {
                    Some(0.0)
                };
                [width, height]
            })
            .collect();
        layout.flow.resolve(
            player,
            &format!("rc-flow-measure-{player:p}-{node_key}"),
            &children,
            (max_width, offered_height),
            &mut sizes,
        );
        let dimensions = sizes
            .into_iter()
            .zip(&children)
            .map(|([width, height], (child, _))| {
                let width = width?;
                let height = height?;
                let weight = flow_weight(player, child);
                if weight > 0.0 {
                    // Break lines at the intrinsic height before measuring the weighted fill.
                    let height = if fills_height(child) {
                        layout.flow.intrinsic_height(player, child)?
                    } else {
                        height
                    };
                    Some(FlowItem {
                        weight,
                        width: width.max(flow_minimum_width(player, child)),
                        height,
                        clamp_width: false,
                        clamp_height: false,
                    })
                } else {
                    Some(FlowItem {
                        weight,
                        width: width.min(max_width),
                        height: height.min(max_height),
                        clamp_width: width > max_width,
                        clamp_height: height > max_height,
                    })
                }
            })
            .collect::<Option<Vec<_>>>();
        match dimensions {
            Some(dimensions) => {
                let (view, actual_width) =
                    self.render_lines(children, (max_width, max_height), &dimensions);
                if dimensions.iter().all(|item| item.weight == 0.0) {
                    layout.flow.record_width(player, node, actual_width);
                }
                view
            }
            None => render_flex_flow(player, children, self.gap, self.horizontal, self.vertical),
        }
    }

    fn render_lines(
        self,
        children: Vec<(&RcNode, El)>,
        (max_width, max_height): (f32, f32),
        items: &[FlowItem],
    ) -> (El, f32) {
        let Self {
            max_items,
            max_lines,
            gap,
            horizontal,
            vertical,
        } = self;
        // A line limit hides overflow in the frame that changed the measure.
        let mut container =
            apply_col_alignment(col().instant_changes(), positioning::START, vertical);
        let mut children = children.into_iter();
        let mut previous_height = 0.0;
        let mut actual_width = 0.0f32;
        let mut first = 0;
        for _ in 0..max_lines {
            let Some(first_item) = items.get(first) else {
                break;
            };
            let mut row_height = first_item.height;
            if previous_height + row_height > max_height {
                break;
            }
            let mut used = first_item.width;
            let mut end = first + 1;
            while let Some(item) = items.get(end) {
                if end - first == max_items || used + gap + item.width > max_width {
                    break;
                }
                used += gap + item.width;
                row_height = row_height.max(item.height);
                end += 1;
            }
            actual_width = actual_width.max(used);
            let line = &items[first..end];
            let weight_sum: f64 = line.iter().map(|item| item.weight).sum();
            let row = apply_row_alignment(row().w_full().gap(gap), horizontal, vertical);
            container = container.child(children.by_ref().zip(line).fold(
                row,
                |row, ((_, mut view), item)| {
                    if item.clamp_width {
                        view = view.max_w(item.width);
                    }
                    if item.clamp_height {
                        view = view.max_h(item.height);
                    }
                    if item.weight > 0.0 {
                        view =
                            weighted_slot(view, true, vertical, (item.weight / weight_sum) as f32);
                    }
                    row.child(view)
                },
            ));
            first = end;
            previous_height += row_height;
        }
        (container, actual_width)
    }
}

/// When a width is intrinsic, Rune owns line breaking and flexes each row independently.
pub(super) fn render_flex_flow(
    player: &RcPlayerState,
    children: Vec<(&RcNode, El)>,
    gap: f32,
    horizontal: i32,
    vertical: i32,
) -> El {
    let weight = |child: &RcNode| flow_weight(player, child);
    let (smallest, total) = children
        .iter()
        .map(|(child, _)| weight(child))
        .filter(|weight| *weight > 0.0)
        .fold((1.0f64, 0.0), |(smallest, total), weight| {
            (smallest.min(weight), total + weight)
        });
    // Taffy spends only a fraction of the free space when a line's grow factors sum to less than
    // one. Scale them all by the same factor, keeping their sum safely representable in f32.
    let scale = (1.0 / smallest).min(f64::from(f32::MAX) / 2.0 / total);
    let row = apply_row_alignment(
        row().w_full().flex_wrap().gaps(0.0, gap),
        horizontal,
        vertical,
    );
    let lines = children.into_iter().fold(row, |row, (child, view)| {
        let grow = (weight(child) * scale) as f32;
        row.child(if grow > 0.0 {
            weighted_slot(view, true, vertical, grow)
        } else {
            view
        })
    });
    // Keep the wrapped row at its content height, so Taffy does not stretch the space between lines.
    apply_col_alignment(col(), positioning::START, vertical).child(lines)
}
