use rc_player_core::model::{RcNode, RcNodeKind};
use rc_player_core::stack_weights::effective_stack_gap;
use rc_player_core::wire::FloatWord;
use rune::{El, col, memo};

use super::flow::{authored_height, flow_child_fills_height};
use super::{
    HasRcPlayer, LayoutOffer, ViewLayout, WeightPlacement, apply_col_alignment, child_path,
    grow_by_weight, node_key, render_node, weights_sum,
};

pub(super) fn render<S: HasRcPlayer>(
    layout: &mut ViewLayout<'_>,
    node: &RcNode,
    h_pos: i32,
    v_pos: i32,
    spaced_by: FloatWord,
    child_offer: LayoutOffer,
    path_key: &str,
) -> El {
    let player = layout.player;
    let gap = effective_stack_gap(v_pos, player.store.resolve_word_finite(spaced_by))
        * player.unit_scale();
    let mut container = apply_col_alignment(col().gap(gap), h_pos, v_pos);
    let weights_sum = weights_sum(player, node, false);
    let child_offer = LayoutOffer {
        placement: WeightPlacement::Column,
        ..child_offer
    };
    let last_flow = node
        .stack_children()
        .enumerate()
        .filter(|(_, child)| flow_child_fills_height(child))
        .map(|(index, _)| index)
        .last();
    let mut remaining_height = child_offer.available.1;
    for (i, child) in node.stack_children().enumerate() {
        if !child.is_laid_out_in_stack() {
            continue;
        }
        let path = child_path(path_key, i);
        let offer = if matches!(child.kind, RcNodeKind::Flow { .. }) {
            LayoutOffer {
                available: (child_offer.available.0, remaining_height),
                ..child_offer
            }
        } else {
            child_offer
        };
        let Some(element) = render_node::<S>(layout, child, offer, &path) else {
            continue;
        };
        if last_flow.is_some_and(|last| i < last)
            && child
                .weight_share(false, weights_sum, |weight| {
                    player.store.resolve_word_finite(weight)
                })
                .is_none()
        {
            // A Flow can fill only the height left after preceding fixed siblings.
            let height = authored_height(player, child)
                .or_else(|| memo::layout_with(&node_key(child, &path), |rect| rect[3]));
            remaining_height = (remaining_height - height.unwrap_or(0.0) - gap).max(0.0);
        }
        container = container.child(grow_by_weight(
            player,
            child,
            element,
            false,
            h_pos,
            weights_sum,
        ));
    }
    container
}
