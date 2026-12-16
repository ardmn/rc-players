use gpui::{Pixels, px};

use super::stack_slots::{WeightedSlotAxis, horizontal_minimum};
use crate::model::{RcModifier, RcNode, RcNodeKind};
use crate::state::RcFrameSnapshot;
use crate::wire::dim_type;

#[derive(Clone, Copy, Default)]
pub(super) struct LayoutOffer {
    pub(super) width: Option<Pixels>,
    pub(super) height: Option<Pixels>,
    pub(super) slot: Option<WeightedSlotAxis>,
}

impl LayoutOffer {
    pub(super) fn unweighted(width: Option<Pixels>, height: Option<Pixels>) -> Self {
        Self {
            width,
            height,
            slot: None,
        }
    }
}

pub(super) fn content_height_limit(
    node: &RcNode,
    snap: &RcFrameSnapshot,
    offer: Option<Pixels>,
) -> Option<Pixels> {
    let mut limit = offer;
    for modifier in &node.modifiers {
        match modifier {
            RcModifier::Height { dim_type, value } => {
                let height = match *dim_type {
                    dim_type::EXACT => px(snap.coord(*value).max(0.0)),
                    dim_type::EXACT_DP => px(snap.float(*value).max(0.0)),
                    dim_type::WRAP => continue,
                    _ => return None,
                };
                limit = Some(limit.map_or(height, |limit| limit.min(height)));
            }
            RcModifier::Padding { top, bottom, .. } => {
                let padding = px(snap.coord(*top).max(0.0) + snap.coord(*bottom).max(0.0));
                limit = limit.map(|limit| (limit - padding).max(px(0.0)));
            }
            RcModifier::Scroll { direction: 0, .. } => return None,
            _ => {}
        }
    }
    limit
}

pub(super) struct DefiniteWidth {
    pub(super) content: Pixels,
    pub(super) fill_after_padding: Option<Pixels>,
}

pub(super) fn definite_content_width(
    node: &RcNode,
    snap: &RcFrameSnapshot,
    offer: LayoutOffer,
) -> Option<DefiniteWidth> {
    let in_flow = matches!(offer.slot, Some(WeightedSlotAxis::Flow { .. }));
    let mut width = None;
    let mut fill_after_padding = None;
    let mut outer_padding = 0.0;
    for modifier in &node.modifiers {
        match modifier {
            RcModifier::Width { dim_type, value } if width.is_none() => {
                let authored = match *dim_type {
                    dim_type::EXACT => snap.coord(*value),
                    dim_type::EXACT_DP => snap.float(*value),
                    dim_type::FILL if matches!(node.kind, RcNodeKind::Flow { .. }) => {
                        let available = (f32::from(offer.width?) - outer_padding).max(0.0);
                        let filled = available * dim_type::fill_fraction(snap.float(*value));
                        if outer_padding > 0.0 {
                            fill_after_padding = Some(px(filled));
                        }
                        filled
                    }
                    dim_type::FILL | dim_type::FILL_PARENT_MAX_WIDTH if outer_padding == 0.0 => {
                        f32::from(offer.width?) * dim_type::fill_fraction(snap.float(*value))
                    }
                    _ => return None,
                };
                width = Some(if in_flow {
                    authored.min(f32::from(offer.width?) - outer_padding)
                } else {
                    authored
                });
            }
            RcModifier::Padding { left, right, .. } => {
                let padding = snap.coord(*left).max(0.0) + snap.coord(*right).max(0.0);
                if let Some(width) = &mut width {
                    *width -= padding;
                } else {
                    outer_padding += padding;
                }
            }
            RcModifier::Width { .. } | RcModifier::Scroll { .. } => return None,
            _ if horizontal_minimum(modifier).is_some() => return None,
            _ => {}
        }
    }
    Some(DefiniteWidth {
        content: px(width?.max(0.0)),
        fill_after_padding,
    })
}
