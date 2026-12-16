use std::path::Path;
use std::sync::Arc;

use rc_player_rune::rune::{Env, Runtime, text::TextSystem};
use rc_player_rune::wire::visibility;
use rc_player_rune::{RcPlayerState, argb_to_color, decode_document, rc_player_view};

#[path = "weighted_stack/flow_height_fractions.rs"]
mod flow_height_fractions;

/// Long side of every fixture viewport: 300 points along the stack.
const STACK_LENGTH: f32 = 300.0;
/// Side of each square mark, and the fixture's cross-axis size.
const MARK_SIZE: f32 = 50.0;
/// Where the red, blue and green marks (children 0, 2 and 3) start along the stack on the AndroidX
/// View player (`renders/rust-weighted-spacer-layout/androidx`): the weighted child takes the
/// remaining space.
const FILLED: &[(usize, f32)] = &[(0, 0.0), (2, 200.0), (3, 250.0)];
/// The 150 points of marks stay packed and centred.
const PACKED: &[(usize, f32)] = &[(0, 75.0), (2, 125.0), (3, 175.0)];
/// The stack's 5-point padding sits inside the space it fills.
const FILLED_INSIDE_PADDING: &[(usize, f32)] = &[(0, 5.0), (2, 195.0), (3, 245.0)];
/// Two 5-point paddings around the Row's background sit inside the space it fills.
const FILLED_INSIDE_TWO_PADDINGS: &[(usize, f32)] = &[(0, 10.0), (2, 190.0), (3, 240.0)];
/// A Row 250 points wide keeps its own width, centred: the weighted child takes the rest of it.
const FILLED_EXACT_ROW: &[(usize, f32)] = &[(0, 25.0), (2, 175.0), (3, 225.0)];
/// The weighted child 1 takes 75 points, so the magenta mark (child 2) starts at 50 + 75; blue and
/// green are children 4 and 5.
const FIRST_WEIGHTED_CHILD_75: &[(usize, f32)] = &[(0, 0.0), (2, 125.0), (4, 200.0), (5, 250.0)];
/// Two weighted children (1 and 3) get 75 points each, so the blue mark (child 2) starts at 50 + 75
/// and green (child 4) at 250.
const TWO_EQUAL_SHARES: &[(usize, f32)] = &[(0, 0.0), (2, 125.0), (4, 250.0)];
/// The weighted child of the one-weight fixtures, after the red mark.
const WEIGHTED_CHILD: usize = 1;
/// What three marks leave of the stack: the share of a lone weighted child.
const LONE_WEIGHT_SHARE: f32 = STACK_LENGTH - 3.0 * MARK_SIZE;
/// A weighted child inside `ConditionalOperations` (child 2) takes nothing, so blue and green are
/// children 3 and 4 at the filled positions.
const FILLED_AFTER_CONDITIONAL_WEIGHT: &[(usize, f32)] = &[(0, 0.0), (3, 200.0), (4, 250.0)];
/// A gone weighted child 1 takes nothing: blue (child 2) follows red, and the weighted child 3
/// takes the 150 points before green (child 4).
const FILLED_AFTER_GONE_WEIGHT: &[(usize, f32)] = &[(0, 0.0), (2, 50.0), (4, 250.0)];
/// With 4-point gaps, a gone weighted child 1 takes neither space nor a gap: blue (child 2) starts
/// at 54, and the weighted child 3 takes 300 - 150 - 3 gaps before green (child 4) at 250.
const SPACED_AFTER_GONE_WEIGHT: &[(usize, f32)] = &[(0, 0.0), (2, 54.0), (4, 250.0)];
/// One weight with 4-point gaps takes 300 - 150 - 3 gaps = 138: blue (child 2) at 196.
const SPACED_FILLED: &[(usize, f32)] = &[(0, 0.0), (2, 196.0), (3, 250.0)];
/// A weight after an exact width 30 is ignored: the 192-point Row stays centred with 4-point gaps.
const SPACED_PACKED_AFTER_EXACT_WIDTH: &[(usize, f32)] = &[(0, 54.0), (2, 142.0), (3, 196.0)];
/// A Content wrapper (child 1) is not laid out: blue (child 2) follows red, and the weighted child 3
/// takes the 150 points before green (child 4).
const FILLED_AFTER_CONTENT_WRAPPER: &[(usize, f32)] = &[(0, 0.0), (2, 50.0), (4, 250.0)];
/// A child inside a Content wrapper is not laid out: the marks stay packed.
const PACKED_AROUND_NESTED_CONTENT: &[(usize, f32)] = &[(0, 75.0), (2, 125.0), (3, 175.0)];

#[test]
fn a_stack_fills_when_a_child_that_is_laid_out_has_a_weight() {
    for (fixture, marks) in [
        ("row-weight", FILLED),
        ("column-weight", FILLED),
        ("collapsible-row-weight", FILLED),
        ("row-state-layout-weight", FILLED),
        ("row-padding-before-weight", FILLED),
        ("row-weight-before-padding", FILLED),
        ("row-padding-clip-before-weight", FILLED),
        ("row-scroll-before-weight", FILLED),
        ("row-background-weight", FILLED),
        ("row-padded-weight", FILLED_INSIDE_PADDING),
        ("column-padded-weight", FILLED_INSIDE_PADDING),
        ("row-double-padding-weight", FILLED_INSIDE_TWO_PADDINGS),
        ("row-min-width-before-weight", FILLED),
        ("row-weight-before-min-width", FILLED),
        ("row-invisible-weight", FILLED),
        ("column-invisible-weight", FILLED),
        ("row-exact-width-weight", FILLED_EXACT_ROW),
    ] {
        assert_marks(fixture, marks);
    }
}

#[test]
fn a_stack_stays_packed_without_a_positive_weight_on_a_laid_out_child() {
    for fixture in [
        "row-gone-weight",
        "row-conditional-weight-on",
        "row-conditional-weight-off",
        "row-zero-weight",
    ] {
        assert_marks(fixture, PACKED);
    }
}

#[test]
fn only_the_weight_along_the_stack_shares_the_space() {
    // A Column child with width weight 1 and height weight 3 shares 100 points with a height
    // weight 1. A Row child with width weight 1 takes all 75 points next to a 25-point child with a
    // height weight.
    for fixture in ["column-both-weights", "row-cross-axis-weight"] {
        assert_marks(fixture, FIRST_WEIGHTED_CHILD_75);
    }
}

#[test]
fn a_weight_takes_its_part_of_the_weights_sum() {
    // AndroidX gives a child weight * free / sum of weights (RowLayout.java:484-511), so one weight
    // 0.5 takes all 150 points and two weights 0.25 take 75 each.
    assert_marks("row-half-weight", FILLED);
    assert_marks("row-two-quarter-weights", TWO_EQUAL_SHARES);
}

#[test]
fn a_gone_or_conditional_weight_takes_no_share() {
    // Gone children and children inside ConditionalOperations do not share the space
    // (RowLayout.java:487-488, LayoutComponent.java:465): the plain weight 1 takes all 150 points.
    assert_marks(
        "row-conditional-and-plain-weights",
        FILLED_AFTER_CONDITIONAL_WEIGHT,
    );
    assert_marks("row-gone-and-plain-weights", FILLED_AFTER_GONE_WEIGHT);
}

#[test]
fn a_weighted_childs_padding_sits_inside_its_share() {
    // AndroidX sizes the whole item by its share; padding 10 on the first does not move the second.
    for fixture in [
        "row-two-weights-first-padded",
        "row-two-weights-first-padded-invisible",
    ] {
        assert_marks(fixture, TWO_EQUAL_SHARES);
    }
}

#[test]
fn padding_after_a_weight_stays_inside_its_share_when_a_later_width_is_present() {
    const YELLOW: u32 = 0xffff_ff00;
    let runtime = lay_out("row-weight-padding-later-exact", true);
    let painted = runtime
        .elements()
        .into_iter()
        .find(|element| element.fill == argb_to_color(YELLOW))
        .expect("weighted child paints yellow");
    // The child gets 150 points from x=50; the modifier chain leaves 10 unpainted on each side.
    assert_eq!(painted.rect, [60.0, 0.0, 130.0, MARK_SIZE]);
}

#[test]
fn a_weighted_child_that_fills_the_row_height_spans_it() {
    // AndroidX remote-core sizes the weight 1, fillMaxHeight child to the Row's 50 points.
    let runtime = lay_out("row-weight-fill-height", true);

    let rect = child_rect(&runtime, WEIGHTED_CHILD);

    assert_eq!(rect, Some([MARK_SIZE, 0.0, LONE_WEIGHT_SHARE, MARK_SIZE]));
}

#[test]
fn a_weighted_child_keeps_the_rows_vertical_alignment() {
    // AndroidX remote-core centres the 20-point tall weighted child in the 50-point Row.
    const CHILD_HEIGHT: f32 = 20.0;
    let runtime = lay_out("row-centered-short-weight", true);

    let rect = child_rect(&runtime, WEIGHTED_CHILD);

    let top = (MARK_SIZE - CHILD_HEIGHT) / 2.0;
    assert_eq!(
        rect,
        Some([MARK_SIZE, top, LONE_WEIGHT_SHARE, CHILD_HEIGHT])
    );
}

#[test]
fn gaps_and_gone_children_leave_the_weights_what_androidx_gives_them() {
    // AndroidX remote-core 1d133428c1c7 plays these 300 x 50 documents with these marks: the share
    // is the Row minus its other children and the gaps between the children that are not gone.
    assert_marks("row-spaced-weight", SPACED_FILLED);
    assert_marks(
        "row-spaced-gone-and-plain-weights",
        SPACED_AFTER_GONE_WEIGHT,
    );
    assert_marks(
        "row-spaced-weight-after-exact-width",
        SPACED_PACKED_AFTER_EXACT_WIDTH,
    );
}

#[test]
fn only_layout_components_of_the_row_take_part() {
    // AndroidX remote-core neither lays out nor draws a Content wrapper inside the Row's content,
    // with or without modifiers (LayoutComponent.java:465).
    assert_marks(
        "row-content-wrapper-with-weight",
        FILLED_AFTER_CONTENT_WRAPPER,
    );
    assert_marks(
        "row-nested-bare-content-weight",
        PACKED_AROUND_NESTED_CONTENT,
    );
    assert_marks(
        "row-nested-bare-content-exact",
        PACKED_AROUND_NESTED_CONTENT,
    );
    assert_marks("row-content-wrapper-exact", PACKED_AROUND_NESTED_CONTENT);
}

#[test]
fn a_weighted_text_takes_its_share_whatever_its_text() {
    // AndroidX remote-core gives weighted Text its 150-point share for a long word and a sentence.
    assert_marks("row-weighted-long-word", FILLED);
    assert_marks("row-weighted-sentence", FILLED);
}

#[test]
fn a_child_of_the_other_theme_keeps_its_share() {
    // AndroidX filters only the document's top-level operations by theme (CoreDocument.java:2488-
    // 2499), so a dark-theme child of the Row is laid out in light theme: blue at 125 on remote-core.
    assert_marks("row-dark-theme-weight", TWO_EQUAL_SHARES);
}

#[test]
fn a_nested_theme_does_not_hide_a_stack_child_or_override_its_visibility() {
    // The AndroidX main-axis geometry of these fixtures is derived from two 50-point marks
    // and their 4-point gaps on either side of the weighted child.
    let after_red = MARK_SIZE + 4.0;
    let after_cyan = after_red + MARK_SIZE + 4.0;
    let weight_end = STACK_LENGTH - 2.0 * (MARK_SIZE + 4.0);
    for axis in ["row", "column"] {
        for stack in ["", "-collapsible"] {
            let horizontal = axis == "row";
            let along = |rect: [f32; 4]| {
                if horizontal {
                    (rect[0], rect[2])
                } else {
                    (rect[1], rect[3])
                }
            };
            let visible = lay_out(&format!("{axis}-dark-visible{stack}"), horizontal);
            assert_eq!(
                child_rect(&visible, 1).map(along),
                Some((after_red, MARK_SIZE)),
                "{axis}{stack} visible cyan"
            );
            assert_eq!(
                child_rect(&visible, 2).map(along),
                Some((after_cyan, weight_end - after_cyan)),
                "{axis}{stack} visible share"
            );
            let gone = lay_out(&format!("{axis}-dark-gone{stack}"), horizontal);
            assert!(child_rect(&gone, 1).is_none(), "{axis}{stack} gone cyan");
            assert_eq!(
                child_rect(&gone, 2).map(along),
                Some((after_red, weight_end - after_red)),
                "{axis}{stack} gone share"
            );
        }
    }
}

#[test]
fn conditional_components_take_no_space_in_a_stack() {
    // AndroidX omits the cyan box inside ConditionalOperations, including its gap.
    let gap = 4.0;
    let start = MARK_SIZE + gap;
    let length = STACK_LENGTH - 2.0 * (MARK_SIZE + gap) - start;
    for axis in ["row", "column"] {
        let horizontal = axis == "row";
        for stack in ["", "-collapsible"] {
            for condition_variant in [
                "dark-conditional",
                "dark-conditional-false",
                "conditional-visible",
            ] {
                let fixture = format!("{axis}-{condition_variant}{stack}");
                let runtime = lay_out(&fixture, horizontal);
                assert!(child_rect(&runtime, 1).is_none(), "{fixture} cyan");
                let yellow =
                    child_rect(&runtime, 2).map(
                        |[x, y, width, height]| {
                            if horizontal { (x, width) } else { (y, height) }
                        },
                    );
                assert_eq!(yellow, Some((start, length)), "{fixture} yellow");
            }
        }
    }
}

#[test]
fn conditional_components_take_no_space_in_flow() {
    // The AndroidX Flow fits four 50 px marks with three 4 px gaps.
    let gap = 4.0;
    let left = (STACK_LENGTH - (4.0 * MARK_SIZE + 3.0 * gap)) / 2.0;
    let runtime = lay_out("flow-dark-conditional", true);
    assert!(child_rect(&runtime, 1).is_none());
    for (index, start) in [(0, left), (2, left + MARK_SIZE + gap)] {
        let along = child_rect(&runtime, index).map(|[x, _, width, _]| (x, width));
        assert_eq!(along, Some((start, MARK_SIZE)));
    }
}

#[test]
fn weighted_flow_limits_items_and_shares_remaining_width_per_line() {
    // AndroidX remote-core 1d133428c1c7: three marks per line in a 300 × 100 Flow.
    let fixture = "flow-weight-two-lines";
    let runtime = lay_out_at_size(fixture, (STACK_LENGTH, 2.0 * MARK_SIZE));
    // Blue and green bracket the 190-point magenta share on line two.
    for (index, rect) in [
        (3, [0.0, 50.0, 50.0, 50.0]),
        (4, [55.0, 50.0, 190.0, 50.0]),
        (5, [250.0, 50.0, 50.0, 50.0]),
        (0, [0.0, 0.0, 50.0, 50.0]),
        (1, [55.0, 0.0, 80.0, 50.0]),
        (2, [140.0, 0.0, 160.0, 50.0]),
    ] {
        assert_eq!(
            child_rect(&runtime, index),
            Some(rect),
            "{fixture} child {index}"
        );
    }
}

#[test]
fn weighted_flow_space_between_uses_the_distributed_gap() {
    assert_weighted_flow_spacing("flow-weight-space-between", 50.0, 150.0, 200.0);
}

#[test]
fn a_weighted_minimum_affects_the_flow_break_but_not_the_share() {
    for fixture in [
        "flow-weight-min-wrap",
        "flow-weight-constraint-wrap",
        "flow-weight-min-unlimited-wrap-height",
    ] {
        // AndroidX uses the yellow child's 250-point minimum to move it off the first row,
        // then gives yellow and cyan 1/3 and 2/3 of the 294 points left after the gap.
        let runtime = lay_out_at_size(fixture, (299.0, 2.0 * MARK_SIZE));
        assert_eq!(
            child_rect(&runtime, 0),
            Some([0.0, 0.0, MARK_SIZE, MARK_SIZE])
        );
        assert_eq!(
            child_rect(&runtime, 1),
            Some([0.0, MARK_SIZE, 98.0, MARK_SIZE])
        );
        assert_eq!(
            child_rect(&runtime, 2),
            Some([103.0, MARK_SIZE, 196.0, MARK_SIZE])
        );
    }
}

#[test]
fn a_weighted_flow_child_wraps_using_its_intrinsic_content_width() {
    let runtime = lay_out_at_size("flow-weight-intrinsic-child", (100.0, 120.0));
    // The weighted child needs 20 points to join the row and receives the 30 left after the
    // red 50-point and blue 20-point siblings have been placed.
    assert_eq!(child_rect(&runtime, 1), Some([50.0, 0.0, 30.0, 18.0]));
    assert_eq!(child_rect(&runtime, 2), Some([80.0, 0.0, 20.0, 18.0]));
}

#[test]
fn flow_wraps_by_width_before_applying_the_line_limit() {
    // AndroidX remote-core 1d133428c1c7 wraps the second child by width, then excludes the
    // fourth child at the two-line limit even though a third row would fit vertically.
    let fixture = "flow-width-wrap-two-line-limit";
    let runtime = lay_out_at_size(fixture, (100.0, 3.0 * MARK_SIZE));

    for (index, rect) in [
        (0, [0.0, 0.0, 60.0, MARK_SIZE]),
        (1, [0.0, MARK_SIZE, 60.0, MARK_SIZE]),
        (2, [60.0, MARK_SIZE, 20.0, MARK_SIZE]),
    ] {
        assert_eq!(
            child_rect(&runtime, index),
            Some(rect),
            "{fixture} child {index}"
        );
    }
    assert!(child_rect(&runtime, 3).is_none(), "{fixture} child 3");
}

#[test]
fn flow_shares_all_remaining_width_with_unlimited_lines() {
    for fixture in ["flow-weight-unlimited-lines", "flow-weight-fill-width"] {
        let runtime = lay_out_at_size(fixture, (100.0, 120.0));

        assert_eq!(
            child_rect(&runtime, 1),
            Some([10.0, 0.0, 45.0, 18.0]),
            "{fixture}"
        );
        assert_eq!(
            child_rect(&runtime, 2),
            Some([55.0, 0.0, 45.0, 18.0]),
            "{fixture}"
        );
    }
}

#[test]
fn fill_width_flow_flexes_and_packs_each_line() {
    let runtime = lay_out_at_size("flow-weight-fill-width-two-lines", (100.0, 120.0));

    assert_eq!(child_rect(&runtime, 1), Some([65.0, 0.0, 10.0, 18.0]));
    assert_eq!(child_rect(&runtime, 2), Some([80.0, 0.0, 20.0, 18.0]));
    assert_eq!(child_rect(&runtime, 4), Some([65.0, 18.0, 35.0, 18.0]));
}

#[test]
fn flow_wraps_a_child_using_its_outer_padding() {
    let runtime = lay_out_at_size("flow-child-leading-padding", (100.0, 120.0));

    assert_eq!(child_rect(&runtime, 1), Some([0.0, 18.0, 50.0, 18.0]));
}

#[test]
fn flow_wraps_using_the_padding_inside_its_width() {
    for (fixture, x, y) in [
        ("flow-leading-padding", 63.0, 0.0),
        ("flow-trailing-padding", 13.0, 18.0),
    ] {
        let runtime = lay_out_at_size(fixture, (120.0, 120.0));

        assert_eq!(
            child_rect(&runtime, 1),
            Some([x, y, 50.0, 18.0]),
            "{fixture}"
        );
    }
}

#[test]
fn flow_omits_a_line_that_cannot_fit_its_height() {
    let runtime = lay_out_at_size("flow-height-cap", (100.0, 120.0));

    assert!(child_rect(&runtime, 1).is_some());
    assert!(child_rect(&runtime, 2).is_none());
    assert!(child_rect(&runtime, 3).is_none());
}

#[test]
fn flow_measures_a_fixed_child_within_the_available_height() {
    let runtime = lay_out_at_size("flow-fixed-child-taller-than-height", (100.0, 120.0));
    // AndroidX constrains the 35-point red box to 25; red and yellow still share the first line.
    assert_eq!(child_rect(&runtime, 0), Some([0.0, 0.0, 50.0, 25.0]));
    assert_eq!(child_rect(&runtime, 1), Some([50.0, 0.0, 50.0, 18.0]));
    assert_eq!(child_rect(&runtime, 2), None);
}

const FLOW_OFFER_VIEWPORT_HEIGHT: f32 = 200.0;
const FLOW_OFFER_VIEWPORT: (f32, f32) = (STACK_LENGTH, FLOW_OFFER_VIEWPORT_HEIGHT);

#[test]
fn a_flow_child_fills_the_height_offered_to_its_line() {
    const RED: u32 = 0xffff_0000;
    const BLUE: u32 = 0xff00_00ff;
    const EXACT_MARK_WIDTH: f32 = 70.0;
    const MARK_WIDTH: f32 = 60.0;
    const EXACT_FLOW_HEIGHT: f32 = 45.0;
    const HEIGHT_CAP: f32 = 50.0;
    const PARENT_HEIGHT: f32 = 80.0;
    const COLUMN_SIBLING_HEIGHT: f32 = 40.0;
    const REMAINING_HEIGHT: f32 = PARENT_HEIGHT - COLUMN_SIBLING_HEIGHT;
    for (fixture, y, width, height) in [
        (
            "flow-child-fill-exact-height",
            0.0,
            EXACT_MARK_WIDTH,
            EXACT_FLOW_HEIGHT,
        ),
        ("flow-child-fill-capped-height", 0.0, MARK_WIDTH, HEIGHT_CAP),
        (
            "flow-child-fill-parent-height",
            0.0,
            MARK_WIDTH,
            PARENT_HEIGHT,
        ),
        (
            "flow-child-fill-remaining-height",
            COLUMN_SIBLING_HEIGHT,
            MARK_WIDTH,
            REMAINING_HEIGHT,
        ),
        (
            "flow-child-fill-remaining-intrinsic-height",
            COLUMN_SIBLING_HEIGHT,
            MARK_WIDTH,
            REMAINING_HEIGHT,
        ),
    ] {
        let runtime = lay_out_at_size(fixture, FLOW_OFFER_VIEWPORT);
        let elements = runtime.elements();
        let red = elements
            .iter()
            .find(|element| element.opacity > 0.0 && element.fill == argb_to_color(RED));
        assert_eq!(
            red.map(|element| element.rect),
            Some([0.0, y, width, height]),
            "{fixture}"
        );
        assert!(
            elements
                .iter()
                .all(|element| { element.opacity == 0.0 || element.fill != argb_to_color(BLUE) }),
            "{fixture}: the second line cannot fit"
        );
    }
}

#[test]
fn a_weighted_flow_forms_lines_at_its_slot_width() {
    const ROW_WIDTH_ID: i32 = 401;
    const RED: u32 = 0xffff_0000;
    const BLUE: u32 = 0xff00_00ff;
    const GREEN: u32 = 0xff00_ff00;
    const NARROW_ROW: f32 = 100.0;
    const WIDE_ROW: f32 = 160.0;
    const ROW_HEIGHT: f32 = 100.0;
    const SIBLING_WIDTH: f32 = 60.0;
    const MARK_WIDTH: f32 = 40.0;
    const GREEN_WIDTH: f32 = 20.0;
    const MARK_HEIGHT: f32 = 15.0;
    const LAST_LINE: f32 = ROW_HEIGHT - MARK_HEIGHT;
    const PREVIOUS_LINE: f32 = LAST_LINE - MARK_HEIGHT;

    let mark = |runtime: &Runtime<RcPlayerState>, color| {
        runtime.elements().into_iter().find_map(|element| {
            (element.opacity > 0.0 && element.fill == argb_to_color(color)).then_some(element.rect)
        })
    };
    let mut runtime = lay_out_at_size("flow-row-weight-one-line", FLOW_OFFER_VIEWPORT);
    // AndroidX retains the first line at 40 points, all three markers at 100 points, then
    // only the first line when the Row shrinks again.
    for (row_width, blue, green) in [
        (NARROW_ROW, None, None),
        (
            WIDE_ROW,
            Some([
                SIBLING_WIDTH + MARK_WIDTH,
                LAST_LINE,
                MARK_WIDTH,
                MARK_HEIGHT,
            ]),
            Some([
                SIBLING_WIDTH + MARK_WIDTH + MARK_WIDTH,
                LAST_LINE,
                GREEN_WIDTH,
                MARK_HEIGHT,
            ]),
        ),
        (NARROW_ROW, None, None),
    ] {
        runtime.update(|state, _| state.set_float_override(ROW_WIDTH_ID, row_width));
        runtime.frame(0.0);
        assert_eq!(
            mark(&runtime, RED),
            Some([SIBLING_WIDTH, LAST_LINE, MARK_WIDTH, MARK_HEIGHT]),
            "Row width: {row_width}"
        );
        assert_eq!(mark(&runtime, BLUE), blue, "Row width: {row_width}");
        assert_eq!(mark(&runtime, GREEN), green, "Row width: {row_width}");
    }

    let runtime = lay_out_at_size("flow-row-weight-two-lines", FLOW_OFFER_VIEWPORT);
    assert_eq!(
        mark(&runtime, RED),
        Some([SIBLING_WIDTH, PREVIOUS_LINE, MARK_WIDTH, MARK_HEIGHT])
    );
    assert_eq!(
        mark(&runtime, BLUE),
        Some([SIBLING_WIDTH, LAST_LINE, MARK_WIDTH, MARK_HEIGHT])
    );
    assert_eq!(mark(&runtime, GREEN), None);
}

#[test]
fn flow_counts_only_inner_padding_against_the_height_limit() {
    let outer = lay_out_at_size("flow-top-padding-before-height", (100.0, 120.0));
    let inner = lay_out_at_size("flow-top-padding-after-height", (100.0, 120.0));

    assert_eq!(child_rect(&outer, 2), Some([0.0, 25.0, 50.0, 18.0]));
    assert_eq!(child_rect(&inner, 0), Some([0.0, 7.0, 50.0, 18.0]));
    assert!(child_rect(&inner, 2).is_none());
}

#[test]
fn an_intrinsic_flow_respects_the_item_and_line_limits() {
    // AndroidX 1d133428c1c7 sizes the three wrapping boxes to their 20-point children.
    // With at most two boxes per row and one row, only the first two are laid out.
    let runtime = lay_out_at_size("flow-intrinsic-line-cap", (100.0, 120.0));
    assert_eq!(child_rect(&runtime, 0), Some([0.0, 0.0, 20.0, 18.0]));
    assert_eq!(child_rect(&runtime, 1), Some([20.0, 0.0, 20.0, 18.0]));
    assert_eq!(child_rect(&runtime, 2), None);
}

#[test]
fn an_intrinsic_flow_wraps_by_width_before_the_item_limit() {
    // The 60- and 50-point boxes do not fit together in the 100-point fill-width Flow.
    let viewport = (100.0, 120.0);
    let runtime = lay_out_at_size("flow-intrinsic-overflow-width", viewport);
    assert_eq!(child_rect(&runtime, 0), Some([0.0, 0.0, 60.0, 18.0]));
    assert_eq!(child_rect(&runtime, 1), None);
    assert_eq!(child_rect(&runtime, 2), None);
}

#[test]
fn an_intrinsic_flow_omits_a_row_that_would_overflow_the_height() {
    // The 25-point Flow fits just one 18-point row, even though it allows five rows.
    let viewport = (100.0, 120.0);
    let runtime = lay_out_at_size("flow-intrinsic-overflow-height", viewport);
    assert_eq!(child_rect(&runtime, 0), Some([0.0, 0.0, 50.0, 18.0]));
    assert_eq!(child_rect(&runtime, 1), Some([50.0, 0.0, 50.0, 18.0]));
    assert_eq!(child_rect(&runtime, 2), None);
}

#[test]
fn an_intrinsic_flow_remeasures_text_when_its_value_changes() {
    const TEXT_ID: i32 = 401;
    let viewport = (100.0, 120.0);
    let mut runtime = lay_out_at_size("flow-intrinsic-text", viewport);
    let short_text_marker = child_rect(&runtime, 1).expect("marker fits after the short text");

    runtime.update(|state, _| state.set_text_override(TEXT_ID, "WWWWWWWW"));
    runtime.frame(0.0);
    assert!(
        runtime
            .elements()
            .iter()
            .any(|element| element.text.as_deref() == Some("WWWWWWWW")),
        "the document rendered the override"
    );
    assert_eq!(
        child_rect(&runtime, 1),
        None,
        "marker would need a second row"
    );

    runtime.update(|state, _| state.set_text_override(TEXT_ID, "I"));
    runtime.frame(0.0);
    assert_eq!(child_rect(&runtime, 1), Some(short_text_marker));
}

#[test]
fn an_intrinsic_flow_measures_the_visible_rows_of_a_nested_flow() {
    // Only two of the 25-point boxes fit the inner Flow's limit. Its measured width is 50,
    // so the following 50-point green marker still fits the outer Flow's single row.
    let viewport = (100.0, 120.0);
    let runtime = lay_out_at_size("flow-intrinsic-nested", viewport);
    assert_eq!(child_rect(&runtime, 0), Some([0.0, 0.0, 50.0, 18.0]));
    assert_eq!(child_rect(&runtime, 1), Some([50.0, 0.0, 50.0, 18.0]));
}

#[test]
fn deep_intrinsic_flows_use_the_current_retained_width_on_the_first_frame() {
    let viewport = (100.0, 120.0);
    let fits = lay_out_at_size("flow-intrinsic-deep-fit", viewport);
    assert_eq!(child_rect(&fits, 1), Some([60.0, 0.0, 40.0, 18.0]));

    let overflows = lay_out_at_size("flow-intrinsic-deep-overflow", viewport);
    assert_eq!(child_rect(&overflows, 0), Some([0.0, 0.0, 60.0, 18.0]));
    assert_eq!(child_rect(&overflows, 1), None);
}

#[test]
fn an_intrinsic_flow_respects_its_parents_inner_padding() {
    // A 100-point parent with 10-point padding on both sides offers 80 to the Flow.
    // The first 50-point child fits, but adding the next 40-point child would wrap.
    let runtime = lay_out_at_size("flow-intrinsic-parent-padding", (100.0, 120.0));
    assert_eq!(child_rect(&runtime, 0), Some([10.0, 0.0, 50.0, 18.0]));
    assert_eq!(child_rect(&runtime, 1), None);
}

#[test]
fn fractional_flow_fill_wraps_after_its_leading_padding() {
    const BLUE: u32 = 0xff00_00ff;
    const GREEN: u32 = 0xff00_ff00;
    for fixture in [
        "flow-fractional-fill-padding-single-tight",
        "flow-fractional-fill-padding-split-tight",
    ] {
        // AndroidX offers (160 - 20) * .75 = 105 points, enough for two 44-point boxes.
        let runtime = lay_out_at_size(fixture, (160.0, 120.0));
        let elements = runtime.elements();
        let mark = |color| {
            elements
                .iter()
                .find(|element| element.opacity > 0.0 && element.fill == argb_to_color(color))
                .map(|element| element.rect)
        };
        assert_eq!(mark(BLUE), Some([10.0, 18.0, 44.0, 18.0]), "{fixture}");
        assert_eq!(mark(GREEN), Some([10.0, 36.0, 50.0, 18.0]), "{fixture}");
    }
}

#[test]
fn a_root_flow_wraps_its_height_unless_it_asks_to_fill() {
    const GREEN: u32 = 0xff00_ff00;
    const VIEWPORT: (f32, f32) = (100.0, 120.0);
    const LINE_HEIGHT: f32 = 18.0;
    for (fixture, green_start) in [
        (
            "flow-nested-root-fill-width-auto-height-bottom",
            2.0 * LINE_HEIGHT,
        ),
        (
            "flow-nested-root-fill-height-bottom",
            VIEWPORT.1 - LINE_HEIGHT,
        ),
    ] {
        let runtime = lay_out_at_size(fixture, VIEWPORT);
        let green = runtime
            .elements()
            .into_iter()
            .find(|element| element.opacity > 0.0 && element.fill == argb_to_color(GREEN));
        assert_eq!(
            green.map(|element| element.rect),
            Some([0.0, green_start, MARK_SIZE, LINE_HEIGHT]),
            "{fixture}"
        );
    }
}

#[test]
fn an_intrinsic_flow_uses_the_host_text_metrics() {
    const FIXTURE: &str = "flow-intrinsic-host-font";
    const VIEWPORT: (f32, f32) = (100.0, 120.0);
    // Only six points are left beside a 94-point marker. The default font's "I" fits there,
    // but the monospace "I" is wider and pushes the marker beyond the one-line limit.
    let defaults = lay_out_at_size(FIXTURE, VIEWPORT);
    assert!(child_rect(&defaults, 1).is_some());

    let font =
        include_bytes!("../../../../rc-player/wasm/dist-assets/fonts/NotoSansMono-Variable.ttf");
    let text = TextSystem::new(&[font], ("Noto Sans Mono", "Noto Sans Mono"));
    let mut runtime = Runtime::with_text(
        fixture_state(FIXTURE),
        rc_player_view,
        VIEWPORT,
        Env::new(false, 1.0),
        text,
    );
    runtime.frame(0.0);
    let [_, _, label_width, _] = child_rect(&runtime, 0).expect("label remains on the first row");
    let marker_width = 94.0;
    assert!(label_width + marker_width > VIEWPORT.0);
    assert_eq!(child_rect(&runtime, 1), None);
}

#[test]
fn flow_hides_its_children_when_a_limit_is_nonpositive() {
    let viewport = (100.0, 120.0);
    for fixture in [
        "flow-zero-items",
        "flow-zero-lines",
        "flow-negative-line-limit",
    ] {
        let runtime = lay_out_at_size(fixture, viewport);
        assert!(runtime.find("rc-3-r0.0.0").is_some(), "{fixture} Flow");
        for child in 0..3 {
            assert_eq!(child_rect(&runtime, child), None, "{fixture} child {child}");
        }
    }
}

#[test]
fn weighted_flow_start_keeps_the_authored_gap() {
    assert_weighted_flow_spacing("flow-weight-space-start", 58.0, 126.0, 192.0);
}

fn assert_weighted_flow_spacing(fixture: &str, yellow_x: f32, yellow_width: f32, blue_x: f32) {
    // AndroidX remote-core 1d133428c1c7: START reserves three 8-point gaps. With SPACE_BETWEEN
    // the weighted child absorbs all surplus width and the distributed gaps are zero.
    let runtime = lay_out(fixture, true);
    for (index, rect) in [
        (1, [yellow_x, 0.0, yellow_width, MARK_SIZE]),
        (2, [blue_x, 0.0, MARK_SIZE, MARK_SIZE]),
        (0, [0.0, 0.0, MARK_SIZE, MARK_SIZE]),
        (3, [250.0, 0.0, MARK_SIZE, MARK_SIZE]),
    ] {
        assert_eq!(
            child_rect(&runtime, index),
            Some(rect),
            "{fixture} child {index}"
        );
    }
}

#[test]
fn content_inside_a_condition_does_not_supply_stack_children() {
    for axis in ["row", "column"] {
        let horizontal = axis == "row";
        for condition in [0, 1] {
            let fixture = format!("{axis}-guarded-wrapper-{condition}");
            let runtime = lay_out(&fixture, horizontal);
            let elements = runtime.elements();
            let rect = |component_id| {
                let prefix = format!("rc-{component_id}-");
                elements
                    .iter()
                    .find(|element| {
                        element
                            .key
                            .as_ref()
                            .is_some_and(|key| key.starts_with(&prefix))
                    })
                    .map(|element| element.rect)
            };
            assert!(rect(5).is_none(), "{fixture} yellow");
            let stack_rect = rect(3).expect("stack");
            let (origin, length) = if horizontal {
                (stack_rect[0], stack_rect[2])
            } else {
                (stack_rect[1], stack_rect[3])
            };
            assert_eq!((origin, length), (0.0, 3.0 * MARK_SIZE), "{fixture} wrap");

            for (component_id, start) in [(4, 0.0), (6, MARK_SIZE), (7, 2.0 * MARK_SIZE)] {
                let along =
                    rect(component_id).map(
                        |[x, y, width, height]| {
                            if horizontal { (x, width) } else { (y, height) }
                        },
                    );
                assert_eq!(
                    along,
                    Some((start, MARK_SIZE)),
                    "{fixture} child {component_id}"
                );
            }
        }
    }
}

#[test]
fn only_included_stack_operations_change_sibling_visibility() {
    // Each action sets the visibility of the yellow mark to GONE. In AndroidX the action
    // in the conditional Box never runs, whether the Row has a Content wrapper or uses
    // direct children. A Content inside either conditional outcome is also excluded.
    // The same action in a direct Box or in the structural Content runs.
    let visibility_id = 314;
    let shown_blue_start = 196.0;
    let packed_blue_start = 125.0;
    let packed_blue_after_cyan = 152.0;
    for (fixture, expected_visibility, blue_start) in [
        (
            "row-dark-conditional-action",
            visibility::VISIBLE,
            shown_blue_start,
        ),
        (
            "row-dark-conditional-action-unwrapped",
            visibility::VISIBLE,
            shown_blue_start,
        ),
        (
            "row-guarded-content-action-direct-true",
            visibility::VISIBLE,
            shown_blue_start,
        ),
        (
            "row-guarded-content-action-direct-false",
            visibility::VISIBLE,
            shown_blue_start,
        ),
        (
            "row-guarded-content-action-nested-true",
            visibility::VISIBLE,
            shown_blue_start,
        ),
        (
            "row-guarded-content-action-nested-false",
            visibility::VISIBLE,
            shown_blue_start,
        ),
        ("row-content-action", visibility::GONE, packed_blue_start),
        (
            "row-direct-action",
            visibility::GONE,
            packed_blue_after_cyan,
        ),
    ] {
        let runtime = lay_out(fixture, true);
        assert_eq!(
            runtime.state.store.integers.get(&visibility_id),
            Some(&expected_visibility),
            "{fixture}"
        );
        assert_eq!(
            child_rect(&runtime, 2).is_some(),
            expected_visibility == visibility::VISIBLE,
            "{fixture} yellow"
        );
        assert_eq!(
            child_rect(&runtime, 3).map(|rect| rect[0]),
            Some(blue_start),
            "{fixture} blue"
        );
    }
}

#[test]
fn a_zero_weight_preserves_natural_padding_in_rows_and_columns() {
    const PACKED_WITH_PADDING: &[(usize, f32)] = &[(0, 65.0), (2, 135.0), (3, 185.0)]; // lint-ok: R13 values measured on AndroidX
    const PACKED_WITH_PADDING_AND_GAPS: &[(usize, f32)] = &[(0, 59.0), (2, 137.0), (3, 191.0)]; // lint-ok: R13 values measured on AndroidX
    const FILLED_WITH_PADDING: &[(usize, f32)] = &[(0, 0.0), (2, 70.0), (4, 250.0)]; // lint-ok: R13 values measured on AndroidX
    const FILLED_WITH_PADDING_AND_GAPS: &[(usize, f32)] = &[(0, 0.0), (2, 78.0), (4, 250.0)]; // lint-ok: R13 values measured on AndroidX
    for axis in ["row", "column"] {
        for (fixture_suffix, marks) in [
            ("only-0", PACKED_WITH_PADDING),
            ("only-4", PACKED_WITH_PADDING_AND_GAPS),
            ("mixed-0", FILLED_WITH_PADDING),
            ("mixed-4", FILLED_WITH_PADDING_AND_GAPS),
        ] {
            assert_marks(&format!("{axis}-zero-padded-{fixture_suffix}"), marks);
        }
    }
}

#[test]
fn space_arrangements_ignore_the_explicit_gap() {
    for axis in ["row", "column"] {
        for arrangement in ["between", "evenly", "around"] {
            assert_marks(&format!("{axis}-spaced-weight-space-{arrangement}"), FILLED);
        }
    }
}

/// Lays out `fixture` and checks where each mark's centre sits along the stack. Only the stack axis
/// is compared: Rune puts padding outside an item's size, so a padded item grows the cross axis
/// (tracked separately).
fn assert_marks(fixture: &str, marks: &[(usize, f32)]) {
    let horizontal = !fixture.starts_with("column");

    let runtime = lay_out(fixture, horizontal);

    for &(index, start) in marks {
        let center = mark_center(&runtime, index).map(|(x, y)| if horizontal { x } else { y });
        assert_eq!(
            center,
            Some(start + MARK_SIZE / 2.0),
            "{fixture} child {index}"
        );
    }
}

/// Lays out an AndroidX-written fixture at its own viewport size.
fn lay_out(fixture: &str, horizontal: bool) -> Runtime<RcPlayerState> {
    let viewport = if horizontal {
        (STACK_LENGTH, MARK_SIZE)
    } else {
        (MARK_SIZE, STACK_LENGTH)
    };
    lay_out_at_size(fixture, viewport)
}

fn lay_out_at_size(fixture: &str, viewport: (f32, f32)) -> Runtime<RcPlayerState> {
    let mut runtime = Runtime::new(
        fixture_state(fixture),
        rc_player_view,
        viewport,
        Env::new(false, 1.0),
    );
    runtime.frame(0.0);
    runtime
}

fn fixture_state(fixture: &str) -> RcPlayerState {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../renders/rust-weighted-spacer-layout/androidx")
        .join(format!("{fixture}.rc"));
    let bytes = std::fs::read(&path).expect("read the AndroidX fixture");
    let document = decode_document(&bytes).expect("decode the AndroidX fixture");
    RcPlayerState::new(Arc::new(document))
}

/// The layout key of the stack's child `index`, the one Rune gives `rc-<id>-r0.0.0.<index>`.
fn child_key(runtime: &Runtime<RcPlayerState>, index: usize) -> Option<String> {
    let suffix = format!("-r0.0.0.{index}");
    runtime
        .elements()
        .into_iter()
        .filter_map(|element| element.key)
        .find(|key| key.ends_with(&suffix))
}

/// The laid-out rectangle of the stack's child `index`.
fn child_rect(runtime: &Runtime<RcPlayerState>, index: usize) -> Option<[f32; 4]> {
    let key = child_key(runtime, index)?;
    runtime
        .elements()
        .into_iter()
        .find(|element| element.key.as_ref() == Some(&key))
        .map(|element| element.rect)
}

/// The centre of the stack's child `index`.
fn mark_center(runtime: &Runtime<RcPlayerState>, index: usize) -> Option<(f32, f32)> {
    runtime.find(&child_key(runtime, index)?)
}
