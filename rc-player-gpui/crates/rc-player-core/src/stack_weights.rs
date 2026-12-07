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
            self.wraps(horizontal) && self.children_have_weights(horizontal, &is_gone, &resolve)
        };
        WeightsFill {
            width: matches!(self.kind, RcNodeKind::Row { .. }) && fills(true),
            height: matches!(self.kind, RcNodeKind::Column { .. }) && fills(false),
        }
    }

    /// Whether a laid-out child that is not gone has a positive width (or height) weight: the
    /// weights AndroidX `RowLayout.computeWrapSize` sums (RowLayout.java:178-190).
    fn children_have_weights(
        &self,
        horizontal: bool,
        is_gone: impl Fn(&RcNode) -> bool,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> bool {
        self.layout_children().any(|child| {
            child
                .weight(horizontal)
                .is_some_and(|weight| resolve(weight) > 0.0)
                && !is_gone(child)
        })
    }

    /// Children AndroidX lays out: a bare `Content` wrapper is looked through, and only layout
    /// kinds outside `ConditionalOperations` are components of the stack (LayoutComponent.java:465).
    fn layout_children(&self) -> impl Iterator<Item = &RcNode> {
        self.children
            .iter()
            .flat_map(|child| {
                if matches!(child.kind, RcNodeKind::Content) && child.modifiers.is_empty() {
                    child.children.iter()
                } else {
                    std::slice::from_ref(child).iter()
                }
            })
            .filter(|child| {
                child.conditional_guard.is_none()
                    && !matches!(
                        child.kind,
                        RcNodeKind::Root | RcNodeKind::Content | RcNodeKind::CanvasContent
                    )
            })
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
