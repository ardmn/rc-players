//! Measure version 5 geometry animation (`ComponentAnimation`'s geometry track) and the
//! `FloatAnimation` easing curves it uses.

use rc_player_core::model::RcDocument;
use rc_player_core::state::{RcRuntimeStore, eval_layout_easing};

const LINEAR: i32 = 4;

fn at(rt: &mut RcRuntimeStore, ms: f32) {
    rt.frame_anim_secs = ms / 1000.0;
}

#[test]
fn retargeting_starts_from_the_presented_box() {
    let mut rt = RcRuntimeStore::from_doc(&RcDocument::default(), 0);
    let step = |rt: &mut RcRuntimeStore, b: [f32; 4]| {
        rt.step_component_animation(7, Some(b), true, 100.0, LINEAR)
            .unwrap()
    };
    at(&mut rt, 0.0);
    // The first layout is shown as is.
    assert_eq!(
        step(&mut rt, [0.0, 0.0, 10.0, 10.0]),
        [0.0, 0.0, 10.0, 10.0]
    );
    // A new box starts a 100ms track.
    assert_eq!(step(&mut rt, [100.0, 0.0, 10.0, 10.0])[0], 0.0);
    at(&mut rt, 50.0);
    assert!((step(&mut rt, [100.0, 0.0, 10.0, 10.0])[0] - 50.0).abs() < 0.01);
    // Retarget mid-flight: the new track starts at the presented 50, not at 0 or 100.
    assert!((step(&mut rt, [0.0, 0.0, 10.0, 10.0])[0] - 50.0).abs() < 0.01);
    at(&mut rt, 100.0);
    assert!((step(&mut rt, [0.0, 0.0, 10.0, 10.0])[0] - 25.0).abs() < 0.01);
    at(&mut rt, 150.0);
    assert_eq!(step(&mut rt, [0.0, 0.0, 10.0, 10.0])[0], 0.0);
}

#[test]
fn entering_from_gone_snaps_to_the_new_box() {
    let mut rt = RcRuntimeStore::from_doc(&RcDocument::default(), 0);
    at(&mut rt, 0.0);
    rt.step_component_animation(7, Some([0.0, 0.0, 10.0, 10.0]), true, 100.0, LINEAR);
    assert_eq!(
        rt.step_component_animation(7, None, true, 100.0, LINEAR),
        None
    );
    at(&mut rt, 10.0);
    let shown = rt.step_component_animation(7, Some([80.0, 0.0, 10.0, 10.0]), true, 100.0, LINEAR);
    assert_eq!(shown, Some([80.0, 0.0, 10.0, 10.0]));
}

#[test]
fn easing_curves_match_float_animation() {
    // EASE_OUT_BOUNCE / EASE_OUT_ELASTIC end points and a known bounce sample.
    for e in [13, 14] {
        assert_eq!(eval_layout_easing(e, 0.0), 0.0);
        assert_eq!(eval_layout_easing(e, 1.0), 1.0);
    }
    assert!((eval_layout_easing(13, 0.5) - 0.765625).abs() < 1e-4);
    // CUBIC_LINEAR is the identity; CUBIC_OVERSHOOT passes 1 before the end.
    assert!((eval_layout_easing(LINEAR, 0.3) - 0.3).abs() < 1e-3);
    assert!(eval_layout_easing(6, 0.6) > 1.0);
}

#[test]
fn frozen_redraws_reuse_the_last_presented_box() {
    let mut rt = RcRuntimeStore::from_doc(&RcDocument::default(), 0);
    at(&mut rt, 0.0);
    rt.step_component_animation(7, Some([0.0, 0.0, 10.0, 10.0]), true, 100.0, LINEAR);
    rt.step_component_animation(7, Some([100.0, 0.0, 10.0, 10.0]), true, 100.0, LINEAR);
    at(&mut rt, 50.0);
    rt.step_component_animation(7, Some([100.0, 0.0, 10.0, 10.0]), true, 100.0, LINEAR);
    // Reading does not advance the track, even if the clock has moved on.
    at(&mut rt, 90.0);
    let shown = rt.last_presented(7).unwrap();
    assert!((shown[0] - 50.0).abs() < 0.01);
    assert_eq!(rt.last_presented(8), None);
}
