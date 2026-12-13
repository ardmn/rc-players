use super::{FLOW_OFFER_VIEWPORT, argb_to_color, lay_out_at_size};

#[test]
fn a_weighted_flow_child_uses_its_height_fraction() {
    const RED: u32 = 0xffff_0000;
    const BLUE: u32 = 0xff00_00ff;
    const FLOW_HEIGHT: f32 = 60.0;
    const RED_SHARE: f32 = 63.0;
    const BLUE_START: f32 = 70.0;
    const BLUE_WIDTH: f32 = 30.0;
    const BLUE_HEIGHT: f32 = 20.0;
    const BLUE_RECT: [f32; 4] = [BLUE_START, 0.0, BLUE_WIDTH, BLUE_HEIGHT];

    for (fixture, height) in [
        ("flow-weight-zero-height-fill", 0.0),
        ("flow-wrap-weight-zero-height-fill", 0.0),
        ("flow-weight-half-height-fill", FLOW_HEIGHT / 2.0),
        ("flow-weight-default-height-fill", FLOW_HEIGHT),
    ] {
        let runtime = lay_out_at_size(fixture, FLOW_OFFER_VIEWPORT);
        let elements = runtime.elements();
        let drawn = |color| {
            elements
                .iter()
                .find(|element| {
                    element.opacity > 0.0
                        && element.rect[2] > 0.0
                        && element.rect[3] > 0.0
                        && element.fill == argb_to_color(color)
                })
                .map(|element| element.rect)
        };
        assert_eq!(drawn(BLUE), Some(BLUE_RECT), "{fixture}");
        assert_eq!(
            drawn(RED),
            (height > 0.0).then_some([0.0, 0.0, RED_SHARE, height]),
            "{fixture}",
        );
    }
}
