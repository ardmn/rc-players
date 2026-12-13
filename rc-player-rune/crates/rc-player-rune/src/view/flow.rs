use rc_player_core::model::{RcModifier, RcNode, RcNodeKind};
use rc_player_core::wire::{FloatWord, dim_type, positioning};
use rune::{El, col, row};

use super::{apply_col_alignment, apply_row_alignment, grow_by_weight, weighted_slot};
use crate::state::RcPlayerState;

pub(super) fn flow_limit(wire_limit: i32) -> usize {
    if (1..i32::MAX).contains(&wire_limit) {
        wire_limit as usize
    } else {
        usize::MAX
    }
}

/// The outer measured size and the space its contents receive, when the wire gives an exact size.
pub(super) struct FlowDimension {
    pub(super) outer: f32,
    pub(super) inner: f32,
}

pub(super) fn exact_flow_dimension(
    player: &RcPlayerState,
    node: &RcNode,
    horizontal: bool,
) -> Option<FlowDimension> {
    let scale = player.unit_scale();
    let mut size = None;
    let (mut outer_padding, mut inner_padding) = (0.0, 0.0);
    let mut min = 0.0f32;
    let mut max = f32::INFINITY;
    for modifier in &node.modifiers {
        match modifier {
            RcModifier::Width { dim_type, value } | RcModifier::Height { dim_type, value }
                if size.is_none() && matches!(modifier, RcModifier::Width { .. }) == horizontal =>
            {
                let authored_size = player.store.resolve_word_finite(*value);
                size = Some(match *dim_type {
                    dim_type::EXACT => (authored_size * scale).max(0.0),
                    dim_type::EXACT_DP => authored_size.max(0.0),
                    _ => return None,
                });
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
                if size.is_some() {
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
    let size = size?.max(min).min(max);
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
pub(super) fn flow_item_width(player: &RcPlayerState, node: &RcNode) -> Option<f32> {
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
    exact_flow_dimension(player, node, true).map(|size| size.outer)
}

pub(super) struct FlowLines {
    pub(super) max_width: f32,
    pub(super) height_limit: Option<(f32, Vec<f32>)>,
    pub(super) max_items: usize,
    pub(super) max_lines: usize,
    pub(super) gap: f32,
    pub(super) horizontal: i32,
    pub(super) vertical: i32,
}

impl FlowLines {
    pub(super) fn render(
        self,
        player: &RcPlayerState,
        children: Vec<(&RcNode, El)>,
        widths: &[f32],
    ) -> El {
        let Self {
            max_width,
            height_limit,
            max_items,
            max_lines,
            gap,
            horizontal,
            vertical,
        } = self;
        let mut container = apply_col_alignment(col(), positioning::START, vertical);
        let mut children = children.into_iter();
        let (max_height, heights) = height_limit.unwrap_or((f32::INFINITY, Vec::new()));
        let height_at = |index| heights.get(index).copied().unwrap_or(0.0);
        let mut previous_height = 0.0;
        let mut first = 0;
        for _ in 0..max_lines {
            let Some(&first_width) = widths.get(first) else {
                break;
            };
            let mut row_height = height_at(first);
            if previous_height + row_height > max_height {
                break;
            }
            let mut used = first_width;
            let mut end = first + 1;
            while let Some(&width) = widths.get(end) {
                if end - first == max_items || used + gap + width > max_width {
                    break;
                }
                used += gap + width;
                row_height = row_height.max(height_at(end));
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
