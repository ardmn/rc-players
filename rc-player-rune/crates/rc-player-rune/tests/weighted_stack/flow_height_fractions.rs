use super::{
    Env, FLOW_OFFER_VIEWPORT, RcPlayerState, Runtime, argb_to_color, fixture_state,
    lay_out_at_size, rc_player_view,
};

const RED: u32 = 0xffff_0000;
const BLUE: u32 = 0xff00_00ff;
const FLOW_WIDTH: f32 = 100.0;
const FLOW_HEIGHT: f32 = 60.0;
const BLUE_WIDTH: f32 = 30.0;
const BLUE_HEIGHT: f32 = 20.0;

#[test]
fn a_weighted_flow_child_uses_its_height_fraction() {
    const RED_SHARE: f32 = 63.0;
    const BLUE_START: f32 = 70.0;
    const BLUE_RECT: [f32; 4] = [BLUE_START, 0.0, BLUE_WIDTH, BLUE_HEIGHT];

    for (fixture, height) in [
        ("flow-weight-zero-height-fill", 0.0),
        ("flow-wrap-weight-zero-height-fill", 0.0),
        ("flow-weight-half-height-fill", FLOW_HEIGHT / 2.0),
        ("flow-weight-default-height-fill", FLOW_HEIGHT),
    ] {
        let runtime = lay_out_at_size(fixture, FLOW_OFFER_VIEWPORT);
        assert_eq!(drawn_rect(&runtime, BLUE), Some(BLUE_RECT), "{fixture}");
        assert_eq!(
            drawn_rect(&runtime, RED),
            (height > 0.0).then_some([0.0, 0.0, RED_SHARE, height]),
            "{fixture}",
        );
    }
}

#[test]
fn a_weighted_fill_height_does_not_leave_less_room_for_breaking_lines() {
    let runtime = lay_out_at_size("flow-weight-full-height-wrap", FLOW_OFFER_VIEWPORT);
    assert_eq!(
        drawn_rect(&runtime, RED),
        Some([0.0, 0.0, FLOW_WIDTH, FLOW_HEIGHT])
    );
    assert_eq!(
        drawn_rect(&runtime, BLUE),
        Some([0.0, FLOW_HEIGHT, BLUE_WIDTH, BLUE_HEIGHT])
    );
}

#[test]
fn flow_counts_the_height_of_intrinsic_and_unweighted_children() {
    for (fixture, red_height) in [
        ("flow-weight-half-height-intrinsic-wrap", FLOW_HEIGHT / 2.0),
        ("flow-fixed-full-height-wrap", FLOW_HEIGHT),
    ] {
        let runtime = lay_out_at_size(fixture, FLOW_OFFER_VIEWPORT);
        assert_eq!(
            drawn_rect(&runtime, RED),
            Some([0.0, 0.0, FLOW_WIDTH, red_height])
        );
        assert_eq!(drawn_rect(&runtime, BLUE), None, "{fixture}");
    }
}

#[test]
fn weighted_fill_uses_the_intrinsic_height_of_nested_layouts() {
    let half_height = FLOW_HEIGHT / 2.0;
    for (fixture, red_height, blue) in [
        ("flow-weight-fill-column-gap", FLOW_HEIGHT, true),
        ("flow-weight-fill-column-no-gap", half_height, true),
        ("flow-weight-fill-column-tall", half_height, false),
        ("flow-weight-fill-column-text-gap", half_height, true),
        ("flow-weight-fill-column-exact-text", half_height, true),
        ("flow-weight-fill-column-text-tall", half_height, false),
        ("flow-weight-fill-nested-flow", half_height, true),
    ] {
        let runtime = lay_out_at_size(fixture, FLOW_OFFER_VIEWPORT);
        assert_eq!(
            drawn_rect(&runtime, RED),
            Some([0.0, 0.0, FLOW_WIDTH, red_height]),
            "{fixture}"
        );
        assert_eq!(
            drawn_rect(&runtime, BLUE),
            blue.then_some([0.0, red_height, BLUE_WIDTH, BLUE_HEIGHT]),
            "{fixture}"
        );
    }
}

#[test]
fn only_padding_before_weighted_height_fill_affects_line_breaks() {
    const TOP_PADDING: f32 = 50.0;

    for (fixture, top, blue) in [
        ("flow-weight-leading-height-padding-wrap", TOP_PADDING, None),
        (
            "flow-weight-trailing-height-padding-wrap",
            0.0,
            Some([0.0, FLOW_HEIGHT, BLUE_WIDTH, BLUE_HEIGHT]),
        ),
    ] {
        let runtime = lay_out_at_size(fixture, FLOW_OFFER_VIEWPORT);
        assert_eq!(
            drawn_rect(&runtime, RED),
            Some([0.0, top, FLOW_WIDTH, FLOW_HEIGHT - top]),
            "{fixture}"
        );
        assert_eq!(drawn_rect(&runtime, BLUE), blue, "{fixture}");
    }
}

#[test]
fn a_flow_child_uses_the_viewport_for_parent_max_height() {
    const WIDTH_SHARE: f32 = 63.0;
    const SHORT_VIEWPORT: f32 = 100.0;
    const BLUE_START: f32 = 70.0;
    const FRAME_RATE: f64 = 60.0;
    const FIXTURE: &str = "flow-weight-half-viewport-height-fill";

    let mut runtime = Runtime::new(
        fixture_state(FIXTURE),
        rc_player_view,
        FLOW_OFFER_VIEWPORT,
        Env::new(false, 1.0),
    );
    for (frame, viewport_height) in [FLOW_OFFER_VIEWPORT.1, SHORT_VIEWPORT, FLOW_OFFER_VIEWPORT.1]
        .into_iter()
        .enumerate()
    {
        runtime.set_viewport((FLOW_OFFER_VIEWPORT.0, viewport_height), 1.0);
        runtime.frame(frame as f64 / FRAME_RATE);

        let expected_height = (viewport_height / 2.0).min(FLOW_HEIGHT);
        assert_eq!(
            drawn_rect(&runtime, RED),
            Some([0.0, 0.0, WIDTH_SHARE, expected_height]),
            "viewport height {viewport_height}"
        );
        assert_eq!(
            drawn_rect(&runtime, BLUE),
            Some([BLUE_START, 0.0, BLUE_WIDTH, BLUE_HEIGHT]),
            "viewport height {viewport_height}"
        );
    }
}

#[test]
fn a_wrapping_flow_uses_the_measured_viewport_height() {
    const VIEWPORT_HEIGHT: f32 = 100.0;
    const RED_WIDTH: f32 = 40.0;
    const EXPECTED_HEIGHT: f32 = 20.0;
    const GAP: f32 = 7.0;

    for fixture in [
        "flow-wrap-legacy-fractional-viewport-height",
        "flow-wrap-fractional-constrained-height",
    ] {
        let runtime = lay_out_at_size(fixture, (FLOW_OFFER_VIEWPORT.0, VIEWPORT_HEIGHT));
        assert_eq!(
            drawn_rect(&runtime, RED),
            Some([0.0, 0.0, RED_WIDTH, EXPECTED_HEIGHT]),
            "{fixture}"
        );
        assert_eq!(
            drawn_rect(&runtime, BLUE),
            Some([RED_WIDTH + GAP, 0.0, BLUE_WIDTH, BLUE_HEIGHT]),
            "{fixture}"
        );
    }
}

#[test]
fn flow_height_fill_keeps_the_documents_measure_version() {
    const RED_WIDTH: f32 = 40.0;
    const GAP: f32 = 7.0;

    for (fixture, expected_red) in [
        ("flow-zero-height-fill-legacy-measure", Some(FLOW_HEIGHT)),
        ("flow-zero-height-fill-default-measure", None),
    ] {
        let runtime = lay_out_at_size(fixture, FLOW_OFFER_VIEWPORT);
        assert_eq!(
            drawn_rect(&runtime, RED),
            expected_red.map(|height| [0.0, 0.0, RED_WIDTH, height]),
            "{fixture}"
        );
        assert_eq!(
            drawn_rect(&runtime, BLUE),
            Some([RED_WIDTH + GAP, 0.0, BLUE_WIDTH, BLUE_HEIGHT]),
            "{fixture}"
        );
    }
}

fn drawn_rect(runtime: &Runtime<RcPlayerState>, color: u32) -> Option<[f32; 4]> {
    runtime
        .elements()
        .iter()
        .find(|element| {
            element.opacity > 0.0
                && element.rect[2] > 0.0
                && element.rect[3] > 0.0
                && element.fill == argb_to_color(color)
        })
        .map(|element| element.rect)
}
