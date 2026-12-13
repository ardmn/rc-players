use rc_player_core::model::{RcModifier, RcNode, RcNodeKind};
use rc_player_core::wire::{dim_type, positioning};
use rune::{El, col, row};

use super::{apply_col_alignment, apply_row_alignment, grow_by_weight};
use crate::state::RcPlayerState;

pub(super) fn flow_limit(wire_limit: i32) -> usize {
    if (1..i32::MAX).contains(&wire_limit) {
        wire_limit as usize
    } else {
        usize::MAX
    }
}

/// Returns the contribution a wire-sized item makes when deciding whether a Flow row wraps.
/// Leave intrinsic sizes to Rune rather than guessing based on the parent's width.
pub(super) fn flow_width_hint(
    player: &RcPlayerState,
    node: &RcNode,
    allow_weight: bool,
) -> Option<f32> {
    let unit_scale = player.unit_scale();
    let (kind, value) = node.modifiers.iter().find_map(|modifier| match modifier {
        RcModifier::Width { dim_type, value } => Some((*dim_type, *value)),
        _ => None,
    })?;
    let mut width = match kind {
        dim_type::EXACT => player.store.resolve_word_finite(value) * unit_scale,
        dim_type::EXACT_DP => player.store.resolve_word_finite(value),
        dim_type::WEIGHT
            if allow_weight
                && matches!(node.kind, RcNodeKind::Box { .. })
                && node.stack_children().next().is_none()
                && node.draw_commands.is_empty() =>
        {
            0.0
        }
        _ => return None,
    };
    for modifier in &node.modifiers {
        match modifier {
            RcModifier::WidthIn { min, max }
            | RcModifier::DimensionConstraints {
                constraint_type: 0 | 2,
                min,
                max,
            } => {
                let min = player.store.resolve_word(*min) * unit_scale;
                let max = player.store.resolve_word(*max) * unit_scale;
                if min.is_finite() && min > 0.0 {
                    width = width.max(min);
                }
                if kind != dim_type::WEIGHT && max.is_finite() && max > 0.0 && max < 1e7 {
                    width = width.min(max);
                }
            }
            RcModifier::Padding { left, right, .. } if !allow_weight => {
                width -= (player.store.resolve_word_finite(*left)
                    + player.store.resolve_word_finite(*right))
                    * unit_scale;
            }
            _ => {}
        }
    }
    Some(width.max(0.0))
}

pub(super) struct FlowLines {
    pub(super) max_width: f32,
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
            max_items,
            max_lines,
            gap,
            horizontal,
            vertical,
        } = self;
        let mut container = apply_col_alignment(col(), positioning::START, vertical);
        let mut children = children.into_iter();
        let mut first = 0;
        for _ in 0..max_lines {
            let Some(&first_width) = widths.get(first) else {
                break;
            };
            let mut used = first_width;
            let mut end = first + 1;
            while let Some(&width) = widths.get(end) {
                if end - first == max_items || used + gap + width > max_width {
                    break;
                }
                used += gap + width;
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
                    player,
                    child,
                    view,
                    true,
                    vertical,
                    Some(weight_sum),
                ))
            }));
            first = end;
        }
        container
    }
}
