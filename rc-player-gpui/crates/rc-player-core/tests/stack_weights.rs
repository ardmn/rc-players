//! Model-level cases of `children_have_*_weights` that the AndroidX writer cannot produce; the
//! writer-produced cases are rendered against AndroidX in the backends' `weighted_stack` tests.

use rc_player_core::model::{RcModifier, RcNode, RcNodeKind};
use rc_player_core::wire::{FloatWord, dim_type, positioning};

/// A Box child with the given modifiers.
fn box_with(modifiers: Vec<RcModifier>) -> RcNode {
    let mut node = RcNode::new(
        2,
        RcNodeKind::Box {
            h_pos: positioning::START,
            v_pos: positioning::START,
        },
    );
    node.modifiers = modifiers;
    node
}

fn width(dim_type: i32) -> RcModifier {
    RcModifier::Width {
        dim_type,
        value: FloatWord::literal(1.0),
    }
}

fn height(dim_type: i32) -> RcModifier {
    RcModifier::Height {
        dim_type,
        value: FloatWord::literal(1.0),
    }
}

/// A Row whose layout content holds `child`, as the decoder builds it.
fn row_holding(child: RcNode) -> RcNode {
    let mut content = RcNode::new(1, RcNodeKind::Content);
    content.children.push(child);
    let mut row = RcNode::new(
        0,
        RcNodeKind::Row {
            h_pos: positioning::START,
            v_pos: positioning::START,
            spaced_by: FloatWord::literal(0.0),
            collapsible: false,
        },
    );
    row.children.push(content);
    row
}

fn never_gone(_: &RcNode) -> bool {
    false
}

#[test]
fn only_the_first_width_modifier_decides_the_weight() {
    // AndroidX keeps the first Width operation as the component's width (LayoutComponent.java:552).
    let weight_after_exact = row_holding(box_with(vec![
        width(dim_type::EXACT),
        width(dim_type::WEIGHT),
    ]));
    let weight_after_height = row_holding(box_with(vec![
        height(dim_type::EXACT),
        width(dim_type::WEIGHT),
    ]));

    assert!(!weight_after_exact.children_have_horizontal_weights(never_gone));
    assert!(weight_after_height.children_have_horizontal_weights(never_gone));
}

#[test]
fn a_weight_counts_only_on_its_own_axis() {
    let height_weight = row_holding(box_with(vec![height(dim_type::WEIGHT)]));

    assert!(!height_weight.children_have_horizontal_weights(never_gone));
    assert!(height_weight.children_have_vertical_weights(never_gone));
}

#[test]
fn a_content_wrapper_with_modifiers_is_not_a_layout_child() {
    // A stack counts LayoutComponent children only; LayoutComponentContent is a plain Component.
    let mut wrapper = RcNode::new(3, RcNodeKind::Content);
    wrapper.modifiers.push(width(dim_type::WEIGHT));
    let row = row_holding(wrapper);

    assert!(!row.children_have_horizontal_weights(never_gone));
}

#[test]
fn a_row_fills_through_a_wrap_width_but_not_through_its_own_size() {
    // RowLayout.isInHorizontalFill: a WRAP width is not a fill, so the weights decide
    // (RowLayout.java:133-134); an exact width keeps the Row at that width.
    let mut wrapped_row = row_holding(box_with(vec![width(dim_type::WEIGHT)]));
    wrapped_row.modifiers.push(width(dim_type::WRAP));
    let mut sized_row = row_holding(box_with(vec![width(dim_type::WEIGHT)]));
    sized_row.modifiers.push(width(dim_type::EXACT));

    assert!(wrapped_row.weights_fill_width(never_gone));
    assert!(!sized_row.weights_fill_width(never_gone));
    assert!(!wrapped_row.weights_fill_height(never_gone));
}
