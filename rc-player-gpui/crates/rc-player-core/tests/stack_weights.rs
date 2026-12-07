//! Model-level cases of `RcNode::weights_fill` that the AndroidX writer cannot produce; the
//! writer-produced cases are rendered against AndroidX in the backends' `weighted_stack` tests.

use rc_player_core::model::{RcModifier, RcNode, RcNodeKind};
use rc_player_core::stack_weights::WeightsFill;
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
    stack_holding(
        RcNodeKind::Row {
            h_pos: positioning::START,
            v_pos: positioning::START,
            spaced_by: FloatWord::literal(0.0),
            collapsible: false,
        },
        child,
    )
}

/// A Column whose layout content holds `child`.
fn column_holding(child: RcNode) -> RcNode {
    stack_holding(
        RcNodeKind::Column {
            h_pos: positioning::START,
            v_pos: positioning::START,
            spaced_by: FloatWord::literal(0.0),
            collapsible: false,
        },
        child,
    )
}

fn stack_holding(kind: RcNodeKind, child: RcNode) -> RcNode {
    let mut content = RcNode::new(1, RcNodeKind::Content);
    content.children.push(child);
    let mut stack = RcNode::new(0, kind);
    stack.children.push(content);
    stack
}

/// `RcNode::weights_fill` with every child visible and every weight a literal.
fn fill_of(stack: &RcNode) -> WeightsFill {
    stack.weights_fill(|_| false, FloatWord::as_f32)
}

const FILLS_WIDTH: WeightsFill = WeightsFill {
    width: true,
    height: false,
};
const FILLS_HEIGHT: WeightsFill = WeightsFill {
    width: false,
    height: true,
};
const FILLS_NOTHING: WeightsFill = WeightsFill {
    width: false,
    height: false,
};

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

    assert_eq!(fill_of(&weight_after_exact), FILLS_NOTHING);
    assert_eq!(fill_of(&weight_after_height), FILLS_WIDTH);
}

#[test]
fn a_stack_fills_only_for_a_weight_along_it() {
    let row_with_height_weight = row_holding(box_with(vec![height(dim_type::WEIGHT)]));
    let column_with_height_weight = column_holding(box_with(vec![height(dim_type::WEIGHT)]));

    assert_eq!(fill_of(&row_with_height_weight), FILLS_NOTHING);
    assert_eq!(fill_of(&column_with_height_weight), FILLS_HEIGHT);
}

#[test]
fn a_content_wrapper_with_modifiers_is_not_a_layout_child() {
    // A stack counts LayoutComponent children only; LayoutComponentContent is a plain Component.
    let mut wrapper = RcNode::new(3, RcNodeKind::Content);
    wrapper.modifiers.push(width(dim_type::WEIGHT));

    assert_eq!(fill_of(&row_holding(wrapper)), FILLS_NOTHING);
}

#[test]
fn a_row_fills_through_a_wrap_width_but_not_through_its_own_size() {
    // RowLayout.isInHorizontalFill: a WRAP width is not a fill, so the weights decide
    // (RowLayout.java:133-134); an exact width keeps the Row at that width.
    let mut wrapped_row = row_holding(box_with(vec![width(dim_type::WEIGHT)]));
    wrapped_row.modifiers.push(width(dim_type::WRAP));
    let mut sized_row = row_holding(box_with(vec![width(dim_type::WEIGHT)]));
    sized_row.modifiers.push(width(dim_type::EXACT));

    assert_eq!(fill_of(&wrapped_row), FILLS_WIDTH);
    assert_eq!(fill_of(&sized_row), FILLS_NOTHING);
}
