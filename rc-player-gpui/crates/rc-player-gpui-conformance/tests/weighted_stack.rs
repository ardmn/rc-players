use std::fs;
use std::path::Path;
use std::process::{self, Command};
use std::sync::atomic::{AtomicUsize, Ordering};

use image::RgbaImage;

/// Long side of every fixture viewport: 300 px along the stack.
const STACK_LENGTH: u32 = 300;
/// Side of each square mark, and the fixture's cross-axis size.
const MARK_SIZE: u32 = 50;

const RED: [u8; 4] = [255, 0, 0, 255];
const BLUE: [u8; 4] = [0, 0, 255, 255];
const GREEN: [u8; 4] = [0, 255, 0, 255];
const MAGENTA: [u8; 4] = [255, 0, 255, 255];
const YELLOW: [u8; 4] = [255, 255, 0, 255];
const CYAN: [u8; 4] = [0, 255, 255, 255];

/// Where each mark starts along the stack on the AndroidX View player
/// (`renders/rust-weighted-spacer-layout/androidx`): the weighted child takes the remaining space.
const FILLED: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 200), (GREEN, 250)];
/// The 150 px of marks stay packed and centred.
const PACKED: &[([u8; 4], u32)] = &[(RED, 75), (BLUE, 125), (GREEN, 175)];
/// The stack's 5 px padding sits inside the space it fills.
const FILLED_INSIDE_PADDING: &[([u8; 4], u32)] = &[(RED, 5), (BLUE, 195), (GREEN, 245)];
/// Two 5 px paddings around the Row's background sit inside the space it fills.
const FILLED_INSIDE_TWO_PADDINGS: &[([u8; 4], u32)] = &[(RED, 10), (BLUE, 190), (GREEN, 240)];
/// A Row 250 px wide keeps its own width, centred: the weighted child takes the rest of it.
const FILLED_EXACT_ROW: &[([u8; 4], u32)] = &[(RED, 25), (BLUE, 175), (GREEN, 225)];
/// The weighted child before the magenta mark takes 75 px, so the mark starts at 50 + 75.
const FIRST_WEIGHTED_CHILD_75: &[([u8; 4], u32)] =
    &[(RED, 0), (MAGENTA, 125), (BLUE, 200), (GREEN, 250)];
/// Two weighted children around the blue mark get 75 px each: blue starts at 50 + 75.
const TWO_EQUAL_SHARES: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 125), (GREEN, 250)];
/// One weight with 4 px gaps takes 300 - 150 - 3 gaps = 138: blue at 196.
const SPACED_FILLED: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 196), (GREEN, 250)];
/// With 4 px gaps, a gone weighted child takes neither space nor a gap: blue at 54.
const SPACED_AFTER_GONE_WEIGHT: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 54), (GREEN, 250)];
/// A weight after an exact width 30 is ignored: the 192 px Row stays centred with 4 px gaps.
const SPACED_PACKED_AFTER_EXACT_WIDTH: &[([u8; 4], u32)] = &[(RED, 54), (BLUE, 142), (GREEN, 196)];
/// A Content wrapper is not laid out: blue follows red, and the other weight takes 150 px.
const FILLED_AFTER_CONTENT_WRAPPER: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 50), (GREEN, 250)];
/// A gone weighted child before blue takes nothing: blue follows red, and the weighted child after
/// it takes the 150 px before green.
const FILLED_AFTER_GONE_WEIGHT: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 50), (GREEN, 250)];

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
        // row-min-width-*: GPUI keeps a weighted child's minimum width; AndroidX does not
        // (tracked separately).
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
    // A Column child with width weight 1 and height weight 3 shares 100 px with a height weight 1.
    // A Row child with width weight 1 takes all 75 px next to a 25 px child with a height weight.
    // AndroidX leaves the child with only a cross-axis weight empty: yellow and cyan are not drawn.
    for (fixture, color_not_drawn) in [
        ("column-both-weights", YELLOW),
        ("row-cross-axis-weight", CYAN),
    ] {
        assert_marks(fixture, FIRST_WEIGHTED_CHILD_75);

        let horizontal = !fixture.starts_with("column");
        let pixels = render(fixture, horizontal);

        assert_eq!(
            covered(&pixels, color_not_drawn, horizontal),
            Vec::<u32>::new(),
            "{fixture}"
        );
    }
}

#[test]
fn a_weight_takes_its_part_of_the_weights_sum() {
    // AndroidX gives a child weight * free / sum of weights (RowLayout.java:484-511), so one weight
    // 0.5 takes all 150 px and two weights 0.25 take 75 each.
    assert_marks("row-half-weight", FILLED);
    assert_marks("row-two-quarter-weights", TWO_EQUAL_SHARES);
}

#[test]
fn a_gone_or_conditional_weight_takes_no_share() {
    // Gone children and children inside ConditionalOperations do not share the space
    // (RowLayout.java:487-488, LayoutComponent.java:465): the plain weight 1 takes all 150 px.
    assert_marks("row-conditional-and-plain-weights", FILLED);
    assert_marks("row-gone-and-plain-weights", FILLED_AFTER_GONE_WEIGHT);
}

#[test]
fn a_weighted_childs_padding_sits_inside_its_share() {
    // AndroidX sizes the whole item by its share; padding 10 on the first does not move the second,
    // visible or invisible.
    for fixture in [
        "row-two-weights-first-padded",
        "row-two-weights-first-padded-invisible",
    ] {
        assert_marks(fixture, TWO_EQUAL_SHARES);
    }
}

#[test]
fn a_weighted_child_draws_across_its_share_inside_its_padding() {
    // AndroidX remote-core draws yellow over 50..200 for one weight, and over 60..115 and 175..250
    // for two weights of 75 px with padding 10 on the first.
    const TWO_WEIGHTS_SHARE: u32 = 75;
    const FIRST_WEIGHT_PADDING: u32 = 10;
    let first_share_start = MARK_SIZE;
    let second_share_start = first_share_start + TWO_WEIGHTS_SHARE + MARK_SIZE;
    let lone_share: Vec<u32> = (MARK_SIZE..STACK_LENGTH - 2 * MARK_SIZE).collect();
    let padded_shares: Vec<u32> = (first_share_start + FIRST_WEIGHT_PADDING
        ..first_share_start + TWO_WEIGHTS_SHARE - FIRST_WEIGHT_PADDING)
        .chain(second_share_start..second_share_start + TWO_WEIGHTS_SHARE)
        .collect();

    let lone = render("row-weight", true);
    let padded = render("row-two-weights-first-padded", true);

    assert_eq!(covered(&lone, YELLOW, true), lone_share);
    assert_eq!(covered(&padded, YELLOW, true), padded_shares);
}

#[test]
fn a_weighted_child_that_fills_the_row_height_spans_it() {
    // AndroidX remote-core draws the weight 1, fillMaxHeight child over its whole share.
    let pixels = render("row-weight-fill-height", true);

    let share: Vec<u32> = (MARK_SIZE..STACK_LENGTH - 2 * MARK_SIZE).collect();
    assert_eq!(covered(&pixels, YELLOW, true), share);
}

#[test]
fn a_weighted_child_keeps_the_rows_vertical_alignment() {
    // AndroidX remote-core centres the 20 px tall weighted child in the 50 px Row: rows 15..35.
    const CHILD_HEIGHT: u32 = 20;
    let share_middle = MARK_SIZE + (STACK_LENGTH - 3 * MARK_SIZE) / 2;
    let top = (MARK_SIZE - CHILD_HEIGHT) / 2;

    let pixels = render("row-centered-short-weight", true);

    let rows: Vec<u32> = (0..MARK_SIZE)
        .filter(|&y| pixels.get_pixel(share_middle, y).0 == YELLOW)
        .collect();
    assert_eq!(rows, (top..top + CHILD_HEIGHT).collect::<Vec<u32>>());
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
    assert_marks("row-nested-bare-content-weight", PACKED);
    assert_marks("row-nested-bare-content-exact", PACKED);
    assert_marks("row-content-wrapper-exact", PACKED);
}

#[test]
fn a_weighted_text_takes_its_share_whatever_its_text() {
    // AndroidX remote-core gives weighted Text its 150 px share for a long word and a sentence.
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
    // AndroidX paints the 50 px cyan child when visible. Each laid-out child adds a 4 px gap
    // before the next one. GONE removes the cyan child and its gap.
    let after_red = MARK_SIZE + 4;
    let after_cyan = after_red + MARK_SIZE + 4;
    let weight_end = STACK_LENGTH - 2 * (MARK_SIZE + 4);
    for axis in ["row", "column"] {
        for stack in ["", "-collapsible"] {
            let horizontal = axis == "row";
            let visible = render(&format!("{axis}-dark-visible{stack}"), horizontal);
            assert_eq!(
                covered(&visible, CYAN, horizontal),
                (after_red..after_red + MARK_SIZE).collect::<Vec<_>>(),
                "{axis}{stack} visible cyan"
            );
            assert_eq!(
                covered(&visible, YELLOW, horizontal),
                (after_cyan..weight_end).collect::<Vec<_>>(),
                "{axis}{stack} visible share"
            );
            let gone = render(&format!("{axis}-dark-gone{stack}"), horizontal);
            assert!(covered(&gone, CYAN, horizontal).is_empty());
            assert_eq!(
                covered(&gone, YELLOW, horizontal),
                (after_red..weight_end).collect::<Vec<_>>(),
                "{axis}{stack} gone share"
            );
        }
    }
}

#[test]
fn conditional_components_take_no_space_in_a_stack() {
    // AndroidX omits the cyan box inside ConditionalOperations, including its gap.
    let gap = 4;
    let yellow = (MARK_SIZE + gap..STACK_LENGTH - 2 * (MARK_SIZE + gap)).collect::<Vec<_>>();
    for axis in ["row", "column"] {
        let horizontal = axis == "row";
        for stack in ["", "-collapsible"] {
            for condition_variant in [
                "dark-conditional",
                "dark-conditional-false",
                "conditional-visible",
            ] {
                let fixture = format!("{axis}-{condition_variant}{stack}");
                let pixels = render(&fixture, horizontal);
                assert!(covered(&pixels, CYAN, horizontal).is_empty(), "{fixture}");
                assert_eq!(covered(&pixels, YELLOW, horizontal), yellow, "{fixture}");
            }
        }
    }
}

#[test]
fn conditional_components_take_no_space_in_flow() {
    // The AndroidX Flow fits four 50 px marks with three 4 px gaps.
    let gap = 4;
    let left = (STACK_LENGTH - (4 * MARK_SIZE + 3 * gap)) / 2;
    let pixels = render("flow-dark-conditional", true);
    assert!(covered(&pixels, CYAN, true).is_empty());
    for (color, start) in [(RED, left), (YELLOW, left + MARK_SIZE + gap)] {
        assert_eq!(
            covered(&pixels, color, true),
            (start..start + MARK_SIZE).collect::<Vec<_>>()
        );
    }
}

#[test]
fn only_structural_content_changes_sibling_visibility() {
    // AndroidX keeps the yellow sibling at [54, 192) when the action belongs to guarded Content.
    // In ordinary structural Content, the action changes the sibling to GONE.
    let visible_yellow: Vec<_> = (54..192).collect();
    for placement in ["direct", "nested"] {
        for condition in ["false", "true"] {
            let fixture = format!("row-guarded-content-action-{placement}-{condition}");
            let pixels = render(&fixture, true);
            assert_eq!(covered(&pixels, YELLOW, true), visible_yellow, "{fixture}");
            assert!(covered(&pixels, CYAN, true).is_empty(), "{fixture}");
        }
    }
    let control = render("row-content-action", true);
    assert!(covered(&control, YELLOW, true).is_empty());
    assert_eq!(
        covered(&control, BLUE, true),
        (125..175).collect::<Vec<_>>()
    );
}

#[test]
fn content_inside_a_condition_does_not_supply_stack_children() {
    for axis in ["row", "column"] {
        let horizontal = axis == "row";
        for condition in [0, 1] {
            let fixture = format!("{axis}-guarded-wrapper-{condition}");
            let pixels = render(&fixture, horizontal);
            for (color, start) in [(RED, 0), (BLUE, MARK_SIZE), (GREEN, 2 * MARK_SIZE)] {
                assert_eq!(
                    covered(&pixels, color, horizontal),
                    (start..start + MARK_SIZE).collect::<Vec<_>>(),
                    "{fixture} mark {color:?}"
                );
            }
            assert!(covered(&pixels, YELLOW, horizontal).is_empty(), "{fixture}");
        }
    }
}

#[test]
fn flow_gives_its_weighted_child_the_space_left_in_its_line() {
    let pixels = render("flow-weight", true);
    for (color, span) in [
        (RED, 0..50),
        (YELLOW, 50..200),
        (BLUE, 200..250),
        (GREEN, 250..300),
    ] {
        assert_eq!(
            covered(&pixels, color, true),
            span.collect::<Vec<_>>(),
            "mark {color:?}"
        );
    }
}

#[test]
fn unweighted_flow_distributes_space_between_fixed_children() {
    assert_fixed_flow_marks("flow-fixed-space-between");
}

#[test]
fn unweighted_flow_start_keeps_the_authored_gap() {
    assert_fixed_flow_marks("flow-fixed-space-start");
}

#[test]
fn wrap_width_flow_distributes_space_within_the_widest_line() {
    // AndroidX remote-core 1d133428c1c7 wraps this Flow to 100 px inside the 200 px parent.
    let fixture = "flow-wrap-width-two-lines-space-between";
    let pixels = render_at_size(fixture, 200, 2 * MARK_SIZE);

    for (y, color, span) in [
        (25, RED, 0..50),
        (25, YELLOW, 50..100),
        (75, BLUE, 0..50),
        (75, GREEN, 50..100),
    ] {
        assert_flow_span(&pixels, y, color, span, fixture);
    }
}

fn assert_fixed_flow_marks(fixture: &str) {
    // AndroidX remote-core 1d133428c1c7 renders the four 50 px marks with 30 px gaps
    // for both arrangements in this 290 px viewport.
    let width = 290;
    let input = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures")
        .join(format!("{fixture}.rc"));
    let pixels = render_path(&input, fixture, width, MARK_SIZE);
    assert_eq!(pixels.dimensions(), (width, MARK_SIZE), "{fixture}");

    for y in [0, MARK_SIZE / 2, MARK_SIZE - 1] {
        for (color, start) in [(RED, 0), (YELLOW, 80), (BLUE, 160), (GREEN, 240)] {
            assert_flow_span(&pixels, y, color, start..start + MARK_SIZE, fixture);
        }
    }
}

#[test]
fn weighted_flow_uses_arrangement_spacing_for_its_lines() {
    for arrangement in ["start", "between", "evenly", "around"] {
        let fixture = format!("flow-weight-space-{arrangement}");
        let pixels = render(&fixture, true);
        let (yellow, blue) = if arrangement == "start" {
            // The authored 8 px gap takes three slots from the weighted share.
            (58..184, 192..242)
        } else {
            // Distributed arrangements ignore the authored gap, so the weight fills the remainder.
            (50..200, 200..250)
        };
        for (color, span) in [
            (RED, 0..50),
            (YELLOW, yellow),
            (BLUE, blue),
            (GREEN, 250..300),
        ] {
            assert_flow_span(&pixels, MARK_SIZE / 2, color, span, &fixture);
        }
    }
}

#[test]
fn flow_shares_each_lines_remaining_width_separately() {
    for fixture in [
        "flow-weight-two-lines",
        "flow-weight-min-within-line",
        "flow-weight-max",
        "flow-weight-gone",
    ] {
        let pixels = render_at_size(fixture, STACK_LENGTH, 2 * MARK_SIZE);
        for (y, color, span) in [
            (25, RED, 0..50),
            (25, YELLOW, 55..135),
            (25, CYAN, 140..300),
            (75, BLUE, 0..50),
            (75, MAGENTA, 55..245),
            (75, GREEN, 250..300),
        ] {
            assert_flow_span(&pixels, y, color, span, fixture);
        }
    }
}

#[test]
fn a_weighted_minimum_can_move_a_flow_child_to_the_next_line() {
    for fixture in ["flow-weight-min-wrap", "flow-weight-constraint-wrap"] {
        let pixels = render_at_size(fixture, STACK_LENGTH, 2 * MARK_SIZE);
        assert_flow_span(&pixels, 25, RED, 0..50, fixture);
        assert_flow_span(&pixels, 25, YELLOW, 0..0, fixture);
        assert_flow_span(&pixels, 75, YELLOW, 0..98, fixture);
        assert_flow_span(&pixels, 75, CYAN, 103..299, fixture);
        assert_flow_span(&pixels, 75, BLUE, 0..0, fixture);
    }
}

#[test]
fn flow_shares_all_remaining_width_with_unlimited_lines() {
    for fixture in ["flow-weight-unlimited-lines", "flow-weight-fill-width"] {
        let pixels = render_at_size(fixture, 100, 120);

        assert_flow_span(&pixels, 9, YELLOW, 10..55, fixture);
        assert_flow_span(&pixels, 9, BLUE, 55..100, fixture);
    }
}

#[test]
fn flow_wraps_a_child_using_its_outer_padding() {
    let fixture = "flow-child-leading-padding";
    let pixels = render_at_size(fixture, 100, 120);

    assert_flow_span(&pixels, 9, RED, 13..63, fixture);
    assert_flow_span(&pixels, 9, YELLOW, 0..0, fixture);
    assert_flow_span(&pixels, 27, YELLOW, 0..50, fixture);
}

#[test]
fn flow_wraps_using_the_padding_inside_its_width() {
    for (fixture, y, span) in [
        ("flow-leading-padding", 9, 63..113),
        ("flow-trailing-padding", 27, 13..63),
    ] {
        let pixels = render_at_size(fixture, 120, 120);

        assert_flow_span(&pixels, y, YELLOW, span, fixture);
    }
}

#[test]
fn flow_omits_a_line_that_cannot_fit_its_height() {
    let fixture = "flow-height-cap";
    let pixels = render_at_size(fixture, 100, 120);

    assert_flow_span(&pixels, 9, YELLOW, 50..100, fixture);
    assert_flow_span(&pixels, 27, BLUE, 0..0, fixture);
    assert_flow_span(&pixels, 27, GREEN, 0..0, fixture);
}

#[test]
fn flow_respects_the_height_fraction_of_a_weighted_child() {
    const FLOW_WIDTH: u32 = 100;
    const FLOW_HEIGHT: u32 = 60;
    const FIXED_CHILD_WIDTH: u32 = 30;
    const FIXED_CHILD_HEIGHT: u32 = 20;
    const GAP: u32 = 7;

    for (fixture, exact_height) in [
        ("flow-weight-zero-height-fill", true),
        ("flow-wrap-weight-zero-height-fill", false),
    ] {
        let pixels = render_at_size(fixture, STACK_LENGTH, MARK_SIZE * 4);
        let sibling_start = FLOW_WIDTH - FIXED_CHILD_WIDTH;
        assert_flow_span(
            &pixels,
            FIXED_CHILD_HEIGHT / 2,
            BLUE,
            sibling_start..FLOW_WIDTH,
            fixture,
        );
        assert_flow_span(
            &pixels,
            FIXED_CHILD_HEIGHT / 2,
            CYAN,
            0..sibling_start,
            fixture,
        );
        let lower_cyan = if exact_height { 0..FLOW_WIDTH } else { 0..0 };
        assert_flow_span(&pixels, FLOW_HEIGHT / 2, CYAN, lower_cyan, fixture);
        assert!(
            pixels.pixels().all(|pixel| pixel.0 != RED),
            "{fixture} a zero height fraction must not paint"
        );
    }

    for (fixture, filled_rows) in [
        ("flow-weight-half-height-fill", FLOW_HEIGHT / 2),
        ("flow-weight-default-height-fill", FLOW_HEIGHT),
    ] {
        let pixels = render_at_size(fixture, STACK_LENGTH, MARK_SIZE * 4);
        let allocated_share = FLOW_WIDTH - FIXED_CHILD_WIDTH - GAP;
        assert_flow_span(&pixels, filled_rows - 1, RED, 0..allocated_share, fixture);
        assert_flow_span(&pixels, filled_rows, RED, 0..0, fixture);
    }
}

#[test]
fn a_wrapping_flow_uses_the_parent_height_for_a_filling_child() {
    const VIEWPORT_HEIGHT: u32 = MARK_SIZE * 4;
    const BOX_HEIGHT: u32 = 160;
    const FLOW_WIDTH: u32 = 100;
    const RED_WIDTH: u32 = 40;
    const BLUE_START: u32 = 47;
    const BLUE_END: u32 = 77;
    const BLUE_HEIGHT: u32 = 20;

    for (fixture, filled_rows) in [
        ("flow-wrap-unweighted-zero-height-fill", 0),
        ("flow-wrap-unweighted-half-height-fill", BOX_HEIGHT / 2),
        ("flow-wrap-unweighted-default-height-fill", BOX_HEIGHT),
    ] {
        let pixels = render_at_size(fixture, STACK_LENGTH, VIEWPORT_HEIGHT);
        assert_flow_span(
            &pixels,
            BLUE_HEIGHT - 1,
            BLUE,
            BLUE_START..BLUE_END,
            fixture,
        );
        assert_flow_span(&pixels, BLUE_HEIGHT, BLUE, 0..0, fixture);
        if filled_rows > 0 {
            assert_flow_span(&pixels, filled_rows - 1, RED, 0..RED_WIDTH, fixture);
            assert_flow_span(
                &pixels,
                filled_rows - 1,
                CYAN,
                RED_WIDTH..FLOW_WIDTH,
                fixture,
            );
        }
        assert_flow_span(&pixels, filled_rows, RED, 0..0, fixture);
        assert_flow_span(&pixels, filled_rows.max(BLUE_HEIGHT), CYAN, 0..0, fixture);
    }
}

#[test]
fn flow_constrains_fixed_children_to_the_available_height() {
    // AndroidX remote-core 1d133428c1c7 clamps the first child from 35 to 25.
    let fixture = "flow-fixed-child-taller-than-height";
    let pixels = render_at_size(fixture, 100, 120);

    assert_flow_span(&pixels, 9, RED, 0..50, fixture);
    assert_flow_span(&pixels, 9, YELLOW, 50..100, fixture);
    assert_flow_span(&pixels, 24, RED, 0..50, fixture);
    assert_flow_span(&pixels, 25, RED, 0..0, fixture);
    assert_flow_span(&pixels, 27, BLUE, 0..0, fixture);
    assert_flow_span(&pixels, 27, GREEN, 0..0, fixture);
}

#[test]
fn bottom_aligned_flow_wraps_its_height_around_width_wrapped_lines() {
    // AndroidX remote-core 1d133428c1c7 measures both 18-unit lines.
    let fixture = "flow-width-wrap-auto-height-bottom";
    let pixels = render_at_size(fixture, 100, 120);

    assert_flow_span(&pixels, 9, RED, 0..50, fixture);
    assert_flow_span(&pixels, 9, YELLOW, 50..100, fixture);
    assert_flow_span(&pixels, 27, BLUE, 0..50, fixture);
    assert_flow_span(&pixels, 27, GREEN, 50..100, fixture);
}

#[test]
fn bottom_aligned_flow_measures_nested_rows_at_its_content_width() {
    const VIEWPORT_HEIGHT: u32 = 120;
    const ROW_HEIGHT: u32 = 18;
    const NESTED_MARK_WIDTH: u32 = 60;
    const TRAILING_MARK_WIDTH: u32 = 50;
    const FIRST_ROW_CENTER: u32 = ROW_HEIGHT / 2;
    // AndroidX remote-core 1d133428c1c7 retains two rows of the inner Flow.
    for (fixture, width, left) in [
        ("flow-nested-width-wrap-auto-height-bottom", 100, 0),
        ("flow-nested-width-wrap-auto-height-bottom-padded", 140, 20),
        ("flow-nested-fill-width-auto-height-bottom", 140, 0),
        ("flow-nested-root-fill-width-auto-height-bottom", 100, 0),
        (
            "flow-nested-intermediate-fill-width-auto-height-bottom",
            100,
            0,
        ),
    ] {
        let pixels = render_at_size(fixture, width, VIEWPORT_HEIGHT);
        for (index, color, mark_width) in [
            (0, RED, NESTED_MARK_WIDTH),
            (1, YELLOW, NESTED_MARK_WIDTH),
            (2, GREEN, TRAILING_MARK_WIDTH),
        ] {
            assert_flow_span(
                &pixels,
                FIRST_ROW_CENTER + index * ROW_HEIGHT,
                color,
                left..left + mark_width,
                fixture,
            );
        }
        assert!(pixels.pixels().all(|pixel| pixel.0 != BLUE), "{fixture}");
    }
}

#[test]
fn flow_resolves_fractional_width_after_leading_padding() {
    const VIEWPORT_WIDTH: u32 = 160;
    const VIEWPORT_HEIGHT: u32 = 120;
    const INSET: u32 = 10;
    const NESTED_MARK_WIDTH: u32 = 52;
    const TRAILING_MARK_WIDTH: u32 = 50;
    const FIRST_ROW_CENTER: u32 = 9;
    const SECOND_ROW_CENTER: u32 = 27;
    const THIRD_ROW_CENTER: u32 = 45;
    for fixture in [
        "flow-nested-fraction-after-leading-padding",
        "flow-nested-fraction-after-leading-padding-and-background",
    ] {
        let pixels = render_at_size(fixture, VIEWPORT_WIDTH, VIEWPORT_HEIGHT);
        let first_mark_end = INSET + NESTED_MARK_WIDTH;
        assert_flow_span(
            &pixels,
            FIRST_ROW_CENTER,
            RED,
            INSET..first_mark_end,
            fixture,
        );
        assert_flow_span(
            &pixels,
            FIRST_ROW_CENTER,
            YELLOW,
            first_mark_end..first_mark_end + NESTED_MARK_WIDTH,
            fixture,
        );
        assert_flow_span(
            &pixels,
            SECOND_ROW_CENTER,
            BLUE,
            INSET..first_mark_end,
            fixture,
        );
        assert_flow_span(
            &pixels,
            THIRD_ROW_CENTER,
            GREEN,
            INSET..INSET + TRAILING_MARK_WIDTH,
            fixture,
        );
    }
}

#[test]
fn flow_hides_its_children_when_a_limit_is_nonpositive() {
    const WIDTH: u32 = 100;
    const HEIGHT: u32 = 120;
    const FIRST_ROW: u32 = 9;
    for fixture in [
        "flow-zero-items",
        "flow-zero-lines",
        "flow-negative-line-limit",
    ] {
        let pixels = render_at_size(fixture, WIDTH, HEIGHT);
        // AndroidX keeps the Flow's own green background in the absence of layout children.
        assert_flow_span(&pixels, FIRST_ROW, GREEN, 0..WIDTH, fixture);
        assert!(
            pixels
                .pixels()
                .all(|pixel| ![RED, YELLOW, BLUE].contains(&pixel.0)),
            "{fixture} drew an overflow child"
        );
    }
}

#[test]
fn flow_keeps_a_gone_marker_layout_safe_at_a_zero_line_limit() {
    let fixture = "flow-zero-lines-with-gone";
    let pixels = render_at_size(fixture, STACK_LENGTH, 2 * MARK_SIZE);
    assert!(
        pixels
            .pixels()
            .all(|pixel| ![RED, YELLOW, BLUE, GREEN, CYAN].contains(&pixel.0)),
        "a zero-line Flow drew a child"
    );
}

#[test]
fn flow_counts_only_inner_padding_against_the_height_limit() {
    for (fixture, blue) in [
        ("flow-top-padding-before-height", 0..50),
        ("flow-top-padding-after-height", 0..0),
    ] {
        let pixels = render_at_size(fixture, 100, 120);

        assert_flow_span(&pixels, 16, RED, 0..50, fixture);
        assert_flow_span(&pixels, 34, BLUE, blue, fixture);
    }
}

fn assert_flow_span(
    pixels: &RgbaImage,
    y: u32,
    color: [u8; 4],
    span: std::ops::Range<u32>,
    fixture: &str,
) {
    let covered: Vec<_> = (0..pixels.width())
        .filter(|&x| pixels.get_pixel(x, y).0 == color)
        .collect();
    assert_eq!(
        covered,
        span.collect::<Vec<_>>(),
        "{fixture} row y={y} mark {color:?}"
    );
}

#[test]
fn a_collapsible_row_stretches_its_weighted_child_over_its_share() {
    // AndroidX draws the yellow weighted child from 50 to 200 (`collapsible-row-weight.png`).
    let pixels = render("collapsible-row-weight", true);

    let share: Vec<u32> = (MARK_SIZE..STACK_LENGTH - 2 * MARK_SIZE).collect();
    assert_eq!(covered(&pixels, YELLOW, true), share);
}

#[test]
fn a_zero_weight_preserves_natural_padding_in_rows_and_columns() {
    const PACKED_WITH_PADDING: &[([u8; 4], u32)] = &[(RED, 65), (BLUE, 135), (GREEN, 185)]; // lint-ok: R13 values measured on AndroidX
    const PACKED_WITH_PADDING_AND_GAPS: &[([u8; 4], u32)] = &[(RED, 59), (BLUE, 137), (GREEN, 191)]; // lint-ok: R13 values measured on AndroidX
    const FILLED_WITH_PADDING: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 70), (GREEN, 250)]; // lint-ok: R13 values measured on AndroidX
    const FILLED_WITH_PADDING_AND_GAPS: &[([u8; 4], u32)] = &[(RED, 0), (BLUE, 78), (GREEN, 250)]; // lint-ok: R13 values measured on AndroidX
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
fn a_dimension_after_weight_does_not_clip_it() {
    const UNGAPPED_SHARE: std::ops::Range<u32> = 50..200;
    const GAPPED_SHARE: std::ops::Range<u32> = 54..192;
    for axis in ["row", "column"] {
        let horizontal = axis == "row";
        for (gap, share) in [(0, UNGAPPED_SHARE), (4, GAPPED_SHARE)] {
            let fixture = format!("{axis}-exact-after-weight-{gap}");
            let pixels = render(&fixture, horizontal);
            assert_eq!(
                covered(&pixels, YELLOW, horizontal),
                share.collect::<Vec<_>>(),
                "{fixture}"
            );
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

#[test]
fn collapsible_space_arrangements_distribute_the_remaining_space() {
    const BETWEEN: &[([u8; 4], u32)] = &[(RED, 40), (BLUE, 210)]; // lint-ok: R13 values measured on AndroidX
    const EVENLY: &[([u8; 4], u32)] = &[(RED, 80), (BLUE, 170)]; // lint-ok: R13 values measured on AndroidX
    const AROUND: &[([u8; 4], u32)] = &[(RED, 70), (BLUE, 180)]; // lint-ok: R13 values measured on AndroidX
    for axis in ["row", "column"] {
        for (arrangement, marks) in [("between", BETWEEN), ("evenly", EVENLY), ("around", AROUND)] {
            assert_marks(&format!("{axis}-collapsible-space-{arrangement}"), marks);
        }
    }
}

#[test]
fn a_gone_child_does_not_cost_a_gap_in_a_collapsible_stack() {
    // A centered 104 px stack holds exactly two marks and one gap, whether exact or wrapped.
    const MARKS: &[([u8; 4], u32)] = &[(RED, 98), (BLUE, 152)]; // lint-ok: R13 values measured on AndroidX
    for axis in ["row", "column"] {
        for fixture_suffix in ["gone-4", "gone-wrap-4"] {
            assert_marks(&format!("{axis}-collapsible-{fixture_suffix}"), MARKS);
        }
    }
}

/// Renders `fixture` and checks that each mark covers exactly `MARK_SIZE` px from its start, along
/// the stack's centre line.
fn assert_marks(fixture: &str, marks: &[([u8; 4], u32)]) {
    let horizontal = !fixture.starts_with("column");

    let pixels = render(fixture, horizontal);

    for &(color, start) in marks {
        let expected: Vec<u32> = (start..start + MARK_SIZE).collect();
        assert_eq!(
            covered(&pixels, color, horizontal),
            expected,
            "{fixture} mark {color:?}"
        );
    }
}

/// The positions along the stack's centre line where `color` is drawn.
fn covered(pixels: &RgbaImage, color: [u8; 4], horizontal: bool) -> Vec<u32> {
    (0..STACK_LENGTH)
        .filter(|&along| {
            let (x, y) = if horizontal {
                (along, MARK_SIZE / 2)
            } else {
                (MARK_SIZE / 2, along)
            };
            pixels.get_pixel(x, y).0 == color
        })
        .collect()
}

/// The number of renders this test process has started.
static NEXT_RENDER: AtomicUsize = AtomicUsize::new(0);

/// Renders an AndroidX-written fixture at its own viewport size.
fn render(fixture: &str, horizontal: bool) -> RgbaImage {
    let (width, height) = if horizontal {
        (STACK_LENGTH, MARK_SIZE)
    } else {
        (MARK_SIZE, STACK_LENGTH)
    };
    render_at_size(fixture, width, height)
}

fn render_at_size(fixture: &str, width: u32, height: u32) -> RgbaImage {
    let input = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../renders/rust-weighted-spacer-layout/androidx")
        .join(format!("{fixture}.rc"));
    render_path(&input, fixture, width, height)
}

fn render_path(input: &Path, fixture: &str, width: u32, height: u32) -> RgbaImage {
    // Tests run in parallel and may render the same fixture, so each render gets its own file.
    let render_index = NEXT_RENDER.fetch_add(1, Ordering::Relaxed);
    let png = std::env::temp_dir().join(format!(
        "rc-gpui-{fixture}-{}-{render_index}.png",
        process::id()
    ));
    let mut renderer = Command::new(env!("CARGO_BIN_EXE_rc-gpui-render"));
    if cfg!(target_os = "linux") && std::env::var_os("VK_ICD_FILENAMES").is_none() {
        for driver in [
            "lvp_icd.json",
            "lvp_icd.x86_64.json",
            "lvp_icd.aarch64.json",
        ] {
            let path = Path::new("/usr/share/vulkan/icd.d").join(driver);
            if path.is_file() {
                renderer.env("VK_ICD_FILENAMES", path);
                break;
            }
        }
    }
    let result = renderer
        .arg("--input")
        .arg(input)
        .arg("--output")
        .arg(&png)
        .args([
            "--width",
            &width.to_string(),
            "--height",
            &height.to_string(),
        ])
        .output()
        .expect("start the headless GPUI renderer");
    assert!(
        result.status.success(),
        "{fixture}: {}",
        String::from_utf8_lossy(&result.stderr)
    );
    let image = image::open(&png);
    fs::remove_file(png).expect("remove the temporary render");
    image.expect("read the rendered PNG").to_rgba8()
}
