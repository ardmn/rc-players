//! How a Row or Column shares its length among weighted children, as the AndroidX View player
//! does (`renders/rust-weighted-spacer-layout` holds its renders of every case).

use crate::model::{RcModifier, RcNode, RcNodeKind};
use crate::wire::{FloatWord, dim_type};

/// The axes a Row or Column fills because of its children's weights (`RcNode::weights_fill`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct WeightsFill {
    pub width: bool,
    pub height: bool,
}

impl RcNode {
    /// The axes this Row or Column fills, padding included: it sets no size of its own along the
    /// stack, and a laid-out child that is not gone has a positive weight there.
    ///
    /// AndroidX `RowLayout.isInHorizontalFill` (RowLayout.java:133-134) and
    /// `ColumnLayout.isInVerticalFill` (ColumnLayout.java:135-136) only ask whether a child has a
    /// weight; the View player still packs a stack whose weighted child is gone or weighs 0 (the
    /// `row-gone-weight` and `row-zero-weight` renders), so those children do not count here.
    /// `is_gone` reports a child's resolved visibility and `resolve` a weight's current value.
    pub fn weights_fill(
        &self,
        is_gone: impl Fn(&RcNode) -> bool,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> WeightsFill {
        let fills = |horizontal| {
            self.wraps(horizontal) && self.weights_sum(horizontal, &is_gone, &resolve) > 0.0
        };
        WeightsFill {
            width: matches!(self.kind, RcNodeKind::Row { .. }) && fills(true),
            height: matches!(self.kind, RcNodeKind::Column { .. }) && fills(false),
        }
    }

    /// The sum of the width (or height) weights of the laid-out children that are not gone: the
    /// `totalWeights` AndroidX `RowLayout` divides the free space by (RowLayout.java:484-493).
    pub fn weights_sum(
        &self,
        horizontal: bool,
        is_gone: impl Fn(&RcNode) -> bool,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> f32 {
        self.stack_children()
            .filter(|child| child.shares_free_space() && !is_gone(child))
            .filter_map(|child| child.weight(horizontal))
            .map(|weight| resolve(weight).max(0.0))
            .sum()
    }

    /// The part of its stack's free space this child takes, `weight * free / weights_sum`
    /// (RowLayout.java:511); `None` when it has no weight along the stack or does not share the
    /// space.
    pub fn weight_share(
        &self,
        horizontal: bool,
        weights_sum: f32,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> Option<f32> {
        if !self.shares_free_space() {
            return None;
        }

        let weight = resolve(self.weight(horizontal)?).max(0.0);
        // Only zero weights: the `row-zero-weight` render gives the child nothing.
        Some(if weights_sum > 0.0 {
            weight / weights_sum
        } else {
            0.0
        })
    }

    /// The children of a Row, Column or Flow, in wire order, as the decoder nests them: the bare
    /// `Content` that holds them is looked through. Players draw only those `is_laid_out_in_stack`.
    pub fn stack_children(&self) -> impl Iterator<Item = &RcNode> {
        self.children.iter().flat_map(|child| {
            if matches!(child.kind, RcNodeKind::Content) && child.modifiers.is_empty() {
                child.children.iter()
            } else {
                std::slice::from_ref(child).iter()
            }
        })
    }

    /// Whether a stack child is a layout component AndroidX measures and draws; a `Content`
    /// wrapper, with or without modifiers, is not (LayoutComponent.java:465).
    pub fn is_laid_out_in_stack(&self) -> bool {
        !matches!(
            self.kind,
            RcNodeKind::Root | RcNodeKind::Content | RcNodeKind::CanvasContent
        )
    }

    /// Whether a stack child shares its stack's free space: a laid-out child outside
    /// `ConditionalOperations`, which AndroidX does not make a stack component.
    fn shares_free_space(&self) -> bool {
        self.is_laid_out_in_stack() && self.conditional_guard.is_none()
    }

    /// The node's first width (or height) modifier; AndroidX keeps only that one
    /// (LayoutComponent.java:552).
    fn size_modifier(&self, horizontal: bool) -> Option<&RcModifier> {
        self.modifiers.iter().find(|modifier| match modifier {
            RcModifier::Width { .. } => horizontal,
            RcModifier::Height { .. } => !horizontal,
            _ => false,
        })
    }

    /// The value of the node's width (or height) weight; a weight after another size does not count.
    pub fn weight(&self, horizontal: bool) -> Option<FloatWord> {
        match self.size_modifier(horizontal)? {
            RcModifier::Width {
                dim_type: dim_type::WEIGHT,
                value,
            }
            | RcModifier::Height {
                dim_type: dim_type::WEIGHT,
                value,
            } => Some(*value),
            _ => None,
        }
    }

    /// Whether the node's width (or height) wraps its content: no size, or a WRAP one.
    fn wraps(&self, horizontal: bool) -> bool {
        !matches!(
            self.size_modifier(horizontal),
            Some(RcModifier::Width { dim_type, .. } | RcModifier::Height { dim_type, .. })
                if *dim_type != dim_type::WRAP
        )
    }
}
