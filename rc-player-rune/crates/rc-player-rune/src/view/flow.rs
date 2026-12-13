use rc_player_core::model::{RcModifier, RcNode, RcNodeKind};
use rc_player_core::wire::{FloatWord, dim_type, positioning};
use rune::{El, Env, Runtime, col, el, row};

use super::{ViewLayout, apply_col_alignment, apply_row_alignment, grow_by_weight, weighted_slot};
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
    inner: f32,
}

fn flow_dimension(
    player: &RcPlayerState,
    node: &RcNode,
    horizontal: bool,
    available: Option<f32>,
) -> Option<FlowDimension> {
    let scale = player.unit_scale();
    let mut exact_size = None;
    let mut has_dimension = false;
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
    let size = exact_size
        .or_else(|| available.map(|limit| limit - outer_padding))?
        .max(min)
        .min(max);
    Some(FlowDimension {
        outer: size + outer_padding,
        inner: (size - inner_padding).max(0.0),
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
    if node.weight(true).is_some() {
        if !matches!(node.kind, RcNodeKind::Box { .. })
            || node.stack_children().next().is_some()
            || !node.draw_commands.is_empty()
        {
            return None;
        }
        let min = node
            .modifiers
            .iter()
            .rev()
            .find_map(|modifier| flow_constraints(modifier, true));
        return Some(min.map_or(0.0, |(min, _)| {
            (player.store.resolve_word_finite(min) * player.unit_scale()).max(0.0)
        }));
    }
    flow_dimension(player, node, true, None).map(|size| size.outer)
}

/// Uses Rune's own layout for the children with dimensions that the wire does not settle.
/// The detached tree never mounts in the live player and cannot take input.
#[derive(Default)]
pub(super) struct FlowMeasurement {
    runtime: Option<Box<Runtime<El>>>,
}

impl FlowMeasurement {
    fn resolve(
        &mut self,
        children: &[(&RcNode, El)],
        available: (f32, f32),
        sizes: &mut [[Option<f32>; 2]],
    ) {
        let mut root = el()
            .size(available.0, available.1)
            .inert()
            .opacity(0.0)
            .instant_changes();
        let mut needs_measurement = false;
        for (index, ((_, view), size)) in children.iter().zip(sizes.iter()).enumerate() {
            if size.iter().all(Option::is_some) {
                continue;
            }
            needs_measurement = true;
            let child = view
                .clone()
                .key(format!("rc-flow-measure-{index}"))
                .shrink();
            root = root.child(
                row()
                    .absolute(0.0, 0.0)
                    .size(available.0, available.1)
                    .items_start()
                    .child(child),
            );
        }
        if !needs_measurement {
            return;
        }

        let viewport = (available.0.max(1.0), available.1.max(1.0));
        let runtime = self.runtime.get_or_insert_with(|| {
            Box::new(Runtime::new(
                el(),
                |root, _| root.clone(),
                viewport,
                Env::new(false, 1.0),
            ))
        });
        runtime.state = root;
        runtime.set_viewport(viewport, 1.0);
        runtime.invalidate();
        runtime.frame(0.0);
        for element in runtime
            .elements()
            .into_iter()
            .filter(|element| !element.exiting)
        {
            if let Some(size) = element
                .key
                .as_deref()
                .and_then(|key| key.strip_prefix("rc-flow-measure-"))
                .and_then(|index| index.parse::<usize>().ok())
                .and_then(|index| sizes.get_mut(index))
            {
                let [_, _, width, height] = element.target;
                size[0].get_or_insert(width);
                size[1].get_or_insert(height);
            }
        }
    }
}

pub(super) struct FlowLayout {
    pub(super) max_items: usize,
    pub(super) max_lines: usize,
    pub(super) gap: f32,
    pub(super) horizontal: i32,
    pub(super) vertical: i32,
}

impl FlowLayout {
    pub(super) fn render(
        self,
        layout: &mut ViewLayout<'_>,
        node: &RcNode,
        children: Vec<(&RcNode, El)>,
        (parent_width, parent_height): (f32, f32),
    ) -> El {
        let player = layout.player;
        if self.max_items == 0 || self.max_lines == 0 {
            return col();
        }
        let exact_height = flow_dimension(player, node, false, None);
        if self.max_items == usize::MAX && self.max_lines == usize::MAX && exact_height.is_none() {
            return render_flex_flow(player, children, self.gap, self.horizontal, self.vertical);
        }

        let max_width = flow_dimension(player, node, true, Some(parent_width))
            .map_or(parent_width, |size| size.inner);
        let max_height = exact_height.map_or(f32::INFINITY, |size| size.inner);
        let mut sizes: Vec<_> = children
            .iter()
            .map(|(child, _)| {
                let width = if self.max_items == 1 {
                    Some(0.0)
                } else {
                    flow_item_width(player, child)
                };
                let height = if max_height.is_finite() {
                    flow_dimension(player, child, false, None).map(|size| size.outer)
                } else {
                    Some(0.0)
                };
                [width, height]
            })
            .collect();
        layout.flow.resolve(
            &children,
            (max_width, max_height.min(parent_height)),
            &mut sizes,
        );
        let dimensions = sizes
            .into_iter()
            .map(|[width, height]| Some([width?, height?]))
            .collect::<Option<Vec<_>>>();
        match dimensions {
            Some(dimensions) => {
                self.render_lines(player, children, (max_width, max_height), &dimensions)
            }
            None => render_flex_flow(player, children, self.gap, self.horizontal, self.vertical),
        }
    }

    fn render_lines(
        self,
        player: &RcPlayerState,
        children: Vec<(&RcNode, El)>,
        (max_width, max_height): (f32, f32),
        sizes: &[[f32; 2]],
    ) -> El {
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
        let mut first = 0;
        for _ in 0..max_lines {
            let Some(&[first_width, mut row_height]) = sizes.get(first) else {
                break;
            };
            if previous_height + row_height > max_height {
                break;
            }
            let mut used = first_width;
            let mut end = first + 1;
            while let Some(&[width, height]) = sizes.get(end) {
                if end - first == max_items || used + gap + width > max_width {
                    break;
                }
                used += gap + width;
                row_height = row_height.max(height);
                end += 1;
            }
            let line: Vec<_> = children.by_ref().take(end - first).collect();
            let weight_sum = line
                .iter()
                .filter_map(|(child, _)| child.weight(true))
                .map(|weight| player.store.resolve_word_finite(weight).max(0.0))
                .sum();
            let row = apply_row_alignment(row().w_full().gap(gap), horizontal, vertical);
            container = container.child(line.into_iter().fold(row, |row, (child, view)| {
                row.child(grow_by_weight(
                    player, child, view, true, vertical, weight_sum,
                ))
            }));
            first = end;
            previous_height += row_height;
        }
        container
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
    let weight = |child: &RcNode| {
        child.weight(true).map_or(0.0, |word| {
            f64::from(player.store.resolve_word_finite(word).max(0.0))
        })
    };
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
