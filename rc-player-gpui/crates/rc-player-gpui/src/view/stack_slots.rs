//! How GPUI sizes the children of a Row, Column or Flow by their weights. The rule itself lives
//! in `rc_player_core::stack_weights`; this module turns it into GPUI slots.

use gpui::{AnyElement, Div, IntoElement, ParentElement, Pixels, Styled, div, px};

use super::{apply_main_axis_alignment, resolve_visibility};
use crate::model::{RcModifier, RcNode};
use crate::state::RcFrameSnapshot;
use crate::wire::{FloatWord, visibility};
use rc_player_core::stack_weights::WeightsFill;

/// The axis of a slot explicitly sized by its parent (a collapsible stack or Flow).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum WeightedSlotAxis {
    Row,
    Column,
    Flow,
}

/// The children of a Row, Column or Flow that it lays out and draws, as AndroidX does.
pub(super) fn stack_children(stack: &RcNode) -> Vec<&RcNode> {
    stack
        .stack_children()
        .filter(|child| child.is_laid_out_in_stack())
        .collect()
}

fn is_gone(node: &RcNode, snap: &RcFrameSnapshot) -> bool {
    resolve_visibility(node, snap) == visibility::GONE
}

/// The axes `node` fills because of its children's weights in this frame.
pub(super) fn weights_fill(node: &RcNode, snap: &RcFrameSnapshot) -> WeightsFill {
    node.weights_fill(|child| is_gone(child, snap), |weight| snap.float(weight))
}

/// The sum of the weights along `stack` of its children that share its free space.
pub(super) fn weights_sum(stack: &RcNode, horizontal: bool, snap: &RcFrameSnapshot) -> f32 {
    stack.weights_sum(
        horizontal,
        |child| is_gone(child, snap),
        |weight| snap.float(weight),
    )
}

/// A child's positive weight in a Flow. Flow normalizes weights only within the child's line.
pub(super) fn flow_weight(child: &RcNode, snap: &RcFrameSnapshot) -> Option<f32> {
    child
        .weight(true)
        .map(|weight| snap.float(weight))
        .filter(|weight| *weight > 0.0 && !is_gone(child, snap))
}

/// Flow uses the last horizontal minimum to form lines before assigning actual weighted widths.
pub(super) fn flow_min_width(child: &RcNode, snap: &RcFrameSnapshot) -> Pixels {
    let min = child.modifiers.iter().rev().find_map(horizontal_minimum);
    px(min.map(|word| snap.coord(word).max(0.0)).unwrap_or(0.0))
}

pub(super) fn horizontal_minimum(modifier: &RcModifier) -> Option<FloatWord> {
    match modifier {
        RcModifier::WidthIn { min, .. }
        | RcModifier::DimensionConstraints {
            constraint_type: 0 | 2,
            min,
            ..
        } => Some(*min),
        _ => None,
    }
}

/// The part of the free space `child` takes in this frame; `None` when it takes none of it
/// because it has no weight along the stack, does not share the space, or is gone.
pub(super) fn weight_share(
    child: &RcNode,
    horizontal: bool,
    weights_sum: f32,
    snap: &RcFrameSnapshot,
) -> Option<f32> {
    child
        .weight_share(horizontal, weights_sum, |weight| snap.float(weight))
        .filter(|_| !is_gone(child, snap))
}

/// Puts a weighted child of a Row (Column) in a slot that takes its share of the free space
/// (RowLayout.java:511) and spans the stack's cross axis. The child stretches along the slot, so
/// its padding and invisible wrapper sit inside the share, and keeps the stack's `cross_pos`.
pub(super) fn in_weighted_slot(
    item: AnyElement,
    child: &RcNode,
    horizontal: bool,
    cross_pos: i32,
    weights_sum: f32,
    snap: &RcFrameSnapshot,
) -> AnyElement {
    let Some(share) = weight_share(child, horizontal, weights_sum, snap) else {
        return item;
    };

    // The slot's own axis is the stack's cross axis: it aligns the child there and stretches it
    // along the stack. A zero minimum lets the share win over the child's content, as in AndroidX.
    let slot = if horizontal {
        div().flex().flex_col().min_w(px(0.0))
    } else {
        div().flex().flex_row().min_h(px(0.0))
    };
    apply_main_axis_alignment(slot, cross_pos)
        .self_stretch()
        .flex_grow(share)
        .flex_basis(px(0.0))
        .child(item)
        .into_any_element()
}

/// Stretches an item along the slot that its parent explicitly sizes for it.
pub(super) fn fill_weighted_slot(
    item: Div,
    node: &RcNode,
    weighted_slot_axis: Option<WeightedSlotAxis>,
) -> Div {
    match weighted_slot_axis {
        Some(WeightedSlotAxis::Row | WeightedSlotAxis::Flow) if node.weight(true).is_some() => {
            item.w_full()
        }
        Some(WeightedSlotAxis::Column) if node.weight(false).is_some() => item.h_full(),
        _ => item,
    }
}
