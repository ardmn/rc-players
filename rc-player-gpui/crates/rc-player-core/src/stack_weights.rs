//! How a Row or Column shares its length among weighted children, as the AndroidX View player
//! does (`renders/rust-weighted-spacer-layout` holds its renders of every case).

use crate::model::{RcModifier, RcNode, RcNodeKind};
use crate::wire::{FloatWord, dim_type, positioning};

/// A distributed arrangement supplies its own gap (CompositionalLinearMeasure.java).
pub fn effective_stack_gap(main_pos: i32, spaced_by: f32) -> f32 {
    match main_pos {
        positioning::SPACE_BETWEEN | positioning::SPACE_EVENLY | positioning::SPACE_AROUND => 0.0,
        _ => spaced_by.max(0.0),
    }
}

/// The axes a Row or Column fills because of its children's weights (`RcNode::weights_fill`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct WeightsFill {
    pub width: bool,
    pub height: bool,
}

impl RcNode {
    /// The axes this Row or Column fills: it sets no size of its own along the stack, and a
    /// laid-out child that is not gone has a positive weight there (RowLayout.java:133-134; the
    /// View player packs the `row-gone-weight` and `row-zero-weight` renders).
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
            .filter(|child| child.is_laid_out_in_stack() && !is_gone(child))
            .filter_map(|child| child.weight(horizontal))
            .map(|weight| resolve(weight).max(0.0))
            .sum()
    }

    /// The part of its stack's free space this child takes, `weight * free / weights_sum`
    /// (RowLayout.java:511); `None` when the child is measured at its natural size.
    pub fn weight_share(
        &self,
        horizontal: bool,
        weights_sum: f32,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> Option<f32> {
        if !self.is_laid_out_in_stack() {
            return None;
        }

        let weight = resolve(self.weight(horizontal)?);
        (weight > 0.0 && weights_sum > 0.0).then(|| weight / weights_sum)
    }

    /// The children of a Row, Column or Flow, in wire order, as the decoder nests them: the bare
    /// structural `Content` is looked through. In a stack, a conditional wrapper remains a child
    /// so the `is_laid_out_in_stack` check can exclude its entire subtree. Other containers can
    /// use this iterator for their regular Content traversal.
    pub fn stack_children(&self) -> impl Iterator<Item = &RcNode> {
        let is_stack = matches!(
            self.kind,
            RcNodeKind::Row { .. } | RcNodeKind::Column { .. } | RcNodeKind::Flow { .. }
        );
        self.children.iter().flat_map(move |child| {
            if matches!(child.kind, RcNodeKind::Content)
                && child.modifiers.is_empty()
                && (!is_stack || child.conditional_guard.is_none())
            {
                child.children.iter()
            } else {
                std::slice::from_ref(child).iter()
            }
        })
    }

    /// Whether a stack child is a layout component AndroidX measures and draws. AndroidX
    /// extracts direct components from the content, leaving out nested `Content` wrappers
    /// and the body of `ConditionalOperations` (LayoutComponent.inflate, Component.getComponents).
    pub fn is_laid_out_in_stack(&self) -> bool {
        self.conditional_guard.is_none()
            && !matches!(
                self.kind,
                RcNodeKind::Root | RcNodeKind::Content | RcNodeKind::CanvasContent
            )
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
