use super::{FLOW_OFFER_VIEWPORT, RcPlayerState, Runtime, argb_to_color, lay_out_at_size};

const RED: u32 = 0xffff_0000;
const BLUE: u32 = 0xff00_00ff;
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
