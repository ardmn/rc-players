use std::path::Path;
use std::sync::Arc;

use rc_player_rune::rune::{Env, Runtime};
use rc_player_rune::{RcPlayerState, decode_document, rc_player_view};

/// Long side of every fixture viewport: 300 points along the stack.
const STACK_LENGTH: f32 = 300.0;
/// Side of each square mark, and the fixture's cross-axis size.
const MARK_SIZE: f32 = 50.0;
/// Mark centres along the stack when the weighted child takes the remaining space. The AndroidX
/// View player draws the marks at 0, 200 and 250 (`renders/rust-weighted-spacer-layout`).
const FILLED_CENTERS: [f32; 3] = [25.0, 225.0, 275.0];
/// Mark centres when the 150-point stack stays packed and centred: AndroidX draws 75, 125 and 175.
const PACKED_CENTERS: [f32; 3] = [100.0, 150.0, 200.0];
/// Positions of the red, blue and green marks among the stack's children; the weighted child is 1.
const MARK_INDICES: [usize; 3] = [0, 2, 3];

#[test]
fn a_stack_fills_when_a_child_that_is_laid_out_has_a_weight() {
    for (fixture, centers) in [
        ("row-weight", FILLED_CENTERS),
        ("column-weight", FILLED_CENTERS),
        ("collapsible-row-weight", FILLED_CENTERS),
        ("row-state-layout-weight", FILLED_CENTERS),
        ("row-padding-before-weight", FILLED_CENTERS),
        ("row-weight-before-padding", FILLED_CENTERS),
        ("row-padding-clip-before-weight", FILLED_CENTERS),
        ("row-scroll-before-weight", FILLED_CENTERS),
        ("row-invisible-weight", FILLED_CENTERS),
        ("column-invisible-weight", FILLED_CENTERS),
        ("row-gone-weight", PACKED_CENTERS),
        ("row-conditional-weight-on", PACKED_CENTERS),
        ("row-conditional-weight-off", PACKED_CENTERS),
    ] {
        let horizontal = !fixture.starts_with("column");

        let marks = mark_centers(fixture, horizontal);

        let along_stack = marks.map(|center| center.map(|(x, y)| if horizontal { x } else { y }));
        assert_eq!(along_stack, centers.map(Some), "{fixture}");
    }
}

/// Lays out an AndroidX-written fixture at its own viewport size and returns the centres of its
/// red, blue and green marks. Only the stack axis is compared: Rune puts padding outside an item's
/// size, so a padded item grows the cross axis (tracked separately).
fn mark_centers(fixture: &str, horizontal: bool) -> [Option<(f32, f32)>; 3] {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../renders/rust-weighted-spacer-layout/androidx")
        .join(format!("{fixture}.rc"));
    let bytes = std::fs::read(&path).expect("read the AndroidX fixture");
    let document = decode_document(&bytes).expect("decode the AndroidX fixture");
    let viewport = if horizontal {
        (STACK_LENGTH, MARK_SIZE)
    } else {
        (MARK_SIZE, STACK_LENGTH)
    };
    let env = Env {
        system_dark: false,
        scale: 1.0,
    };
    let mut runtime = Runtime::new(
        RcPlayerState::new(Arc::new(document)),
        rc_player_view,
        viewport,
        env,
    );
    runtime.frame(0.0);

    let keys: Vec<String> = runtime
        .elements()
        .into_iter()
        .filter_map(|element| element.key)
        .collect();
    MARK_INDICES.map(|index| {
        let suffix = format!("-r0.0.0.{index}");
        keys.iter()
            .find(|key| key.ends_with(&suffix))
            .and_then(|key| runtime.find(key))
    })
}
