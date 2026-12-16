//! Model-level cases of `RcNode::weights_fill`, `weights_sum` and `weight_share` that the AndroidX
//! writer cannot produce; the writer-produced cases are rendered against AndroidX in the backends'
//! `weighted_stack` tests.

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

/// A width weight of `value`.
fn width_weight(value: f32) -> RcModifier {
    RcModifier::Width {
        dim_type: dim_type::WEIGHT,
        value: FloatWord::literal(value),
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

#[test]
fn a_child_takes_its_weight_over_the_weights_of_the_children_not_gone() {
    // RowLayout.java:484-511: the sum skips gone children, and each child takes weight / sum.
    const GONE_ID: i32 = 9;
    const GONE_WEIGHT: f32 = 1.0;
    const SMALL_WEIGHT: f32 = 0.5;
    const LARGE_WEIGHT: f32 = 1.5;
    const SHOWN_WEIGHTS_SUM: f32 = SMALL_WEIGHT + LARGE_WEIGHT;
    let mut gone = box_with(vec![width_weight(GONE_WEIGHT)]);
    gone.component_id = GONE_ID;
    let small = box_with(vec![width_weight(SMALL_WEIGHT)]);
    let large = box_with(vec![width_weight(LARGE_WEIGHT)]);
    let mut row = row_holding(gone);
    row.children[0]
        .children
        .extend([small.clone(), large.clone()]);

    let sum = row.weights_sum(
        true,
        |child| child.component_id == GONE_ID,
        FloatWord::as_f32,
    );

    assert_eq!(sum, SHOWN_WEIGHTS_SUM);
    assert_eq!(
        small.weight_share(true, sum, FloatWord::as_f32),
        Some(SMALL_WEIGHT / SHOWN_WEIGHTS_SUM)
    );
    assert_eq!(
        large.weight_share(true, sum, FloatWord::as_f32),
        Some(LARGE_WEIGHT / SHOWN_WEIGHTS_SUM)
    );
}

#[test]
fn a_conditional_child_a_content_wrapper_or_a_cross_axis_weight_takes_no_share() {
    // Neither a child inside ConditionalOperations nor a Content wrapper is a stack component
    // (LayoutComponent.java:465).
    let mut conditional = box_with(vec![width_weight(1.0)]);
    conditional.conditional_guard = Some((0, 0, FloatWord::literal(0.0), FloatWord::literal(0.0)));
    let mut content_wrapper = RcNode::new(3, RcNodeKind::Content);
    content_wrapper.modifiers.push(width_weight(1.0));
    let height_weighted = box_with(vec![height(dim_type::WEIGHT)]);

    assert_eq!(conditional.weight_share(true, 1.0, FloatWord::as_f32), None);
    assert_eq!(
        content_wrapper.weight_share(true, 1.0, FloatWord::as_f32),
        None
    );
    assert_eq!(
        height_weighted.weight_share(true, 1.0, FloatWord::as_f32),
        None
    );
}

#[test]
fn the_stack_children_look_through_one_bare_content_only() {
    // The decoder nests a stack's children in one bare Content; a second one is a child of its own,
    // which AndroidX does not lay out (`row-nested-bare-content-weight`).
    let inner = RcNode::new(3, RcNodeKind::Content);
    let row = row_holding(inner);

    let children: Vec<&RcNode> = row.stack_children().collect();

    assert_eq!(children.len(), 1);
    assert!(!children[0].is_laid_out_in_stack());
}

#[test]
fn a_guarded_wrapper_is_opaque_only_to_stack_layout() {
    let mut guarded = RcNode::new(3, RcNodeKind::Content);
    guarded.conditional_guard = Some((0, 0, FloatWord::literal(0.0), FloatWord::literal(0.0)));
    guarded
        .children
        .push(box_with(vec![width(dim_type::WEIGHT)]));

    // Rune also uses this traversal when collecting the content of a non-stack container.
    let mut container = box_with(vec![]);
    container.children.push(guarded.clone());
    assert_eq!(container.stack_children().next().unwrap().component_id, 2);

    let mut row = row_holding(box_with(vec![]));
    row.children = vec![guarded];
    assert_eq!(row.stack_children().next().unwrap().component_id, 3);
    assert_eq!(fill_of(&row), FILLS_NOTHING);
}
