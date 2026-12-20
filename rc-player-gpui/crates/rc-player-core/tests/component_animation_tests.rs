//! Measure version 5 `ComponentAnimation`: the geometry track, the presence (visibility) track
//! with its `BEFORE` / `AFTER` sequencing and `CUSTOM` functions, and the `FloatAnimation` easing
//! curves they use.

use rc_player_core::layout::vis;
use rc_player_core::model::{RcDocument, RcFunctionDef};
use rc_player_core::state::{
    ANIMATION_CUSTOM, RcAnimParams, RcRuntimeStore, anim_sequence, eval_layout_easing,
};

const LINEAR: i32 = 4;
const BOX: [f32; 4] = [0.0, 0.0, 10.0, 10.0];

fn at(rt: &mut RcRuntimeStore, ms: f32) {
    rt.frame_anim_secs = ms / 1000.0;
}

fn linear(ms: f32) -> RcAnimParams {
    RcAnimParams {
        motion_ms: ms,
        motion_easing: LINEAR,
        visibility_ms: ms,
        visibility_easing: LINEAR,
        ..RcAnimParams::DEFAULT
    }
}

fn store() -> RcRuntimeStore {
    RcRuntimeStore::from_doc(&RcDocument::default(), 0)
}

/// Lays component 7 out at `b`, visible.
fn place(rt: &mut RcRuntimeStore, b: [f32; 4], p: &RcAnimParams) -> [f32; 4] {
    rt.apply_component_layout(7, Some(b), vis::VISIBLE, vis::VISIBLE, p)
        .bounds
}

#[test]
fn retargeting_starts_from_the_presented_box() {
    let mut rt = store();
    let p = linear(100.0);
    at(&mut rt, 0.0);
    // The first layout is shown as is.
    assert_eq!(place(&mut rt, BOX, &p), BOX);
    // A new box starts a 100ms track.
    assert_eq!(place(&mut rt, [100.0, 0.0, 10.0, 10.0], &p)[0], 0.0);
    at(&mut rt, 50.0);
    assert!((place(&mut rt, [100.0, 0.0, 10.0, 10.0], &p)[0] - 50.0).abs() < 0.01);
    // Retarget mid-flight: the new track starts at the presented 50, not at 0 or 100.
    assert!((place(&mut rt, BOX, &p)[0] - 50.0).abs() < 0.01);
    at(&mut rt, 100.0);
    assert!((place(&mut rt, BOX, &p)[0] - 25.0).abs() < 0.01);
    at(&mut rt, 150.0);
    assert_eq!(place(&mut rt, BOX, &p)[0], 0.0);
}

#[test]
fn entering_from_gone_snaps_to_the_new_box() {
    let mut rt = store();
    let p = linear(100.0);
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    rt.apply_component_layout(7, None, vis::GONE, vis::GONE, &p);
    at(&mut rt, 500.0);
    assert!(vis::is_gone(
        rt.tick_component_animation(7).unwrap().visibility
    ));
    let shown = rt.apply_component_layout(
        7,
        Some([80.0, 0.0, 10.0, 10.0]),
        vis::VISIBLE,
        vis::VISIBLE,
        &p,
    );
    assert_eq!(shown.bounds, [80.0, 0.0, 10.0, 10.0]);
    // ...but it fades in.
    assert_eq!(shown.alpha, 0.0);
}

#[test]
fn an_exit_keeps_the_component_visible_until_its_fade_ends() {
    let mut rt = store();
    let p = linear(200.0);
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    let shown = rt.apply_component_layout(7, None, vis::GONE, vis::GONE, &p);
    assert_eq!(shown.visibility, vis::VISIBLE);
    assert_eq!(shown.bounds, BOX, "the exit fades in the box it left");
    at(&mut rt, 100.0);
    let shown = rt.tick_component_animation(7).unwrap();
    assert_eq!(shown.visibility, vis::VISIBLE);
    assert!((shown.alpha - 0.5).abs() < 1e-4);
    at(&mut rt, 200.0);
    let shown = rt.tick_component_animation(7).unwrap();
    assert!(vis::is_gone(shown.visibility));
}

#[test]
fn animations_disabled_by_the_spec_snap() {
    let mut rt = store();
    let p = RcAnimParams {
        enabled: false,
        ..linear(200.0)
    };
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    let shown = rt.apply_component_layout(7, None, vis::GONE, vis::GONE, &p);
    assert!(vis::is_gone(shown.visibility));
    assert_eq!(place(&mut rt, [50.0, 0.0, 10.0, 10.0], &p)[0], 50.0);
}

#[test]
fn state_layout_panes_switch_visibility_without_a_fade() {
    let mut rt = store();
    let p = RcAnimParams {
        presence: false,
        ..linear(200.0)
    };
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    let shown = rt.apply_component_layout(7, None, vis::GONE, vis::GONE, &p);
    assert!(vis::is_gone(shown.visibility));
}

#[test]
fn a_before_exit_holds_the_layout_until_it_ends() {
    let mut rt = store();
    let p = RcAnimParams {
        exit_sequence: anim_sequence::BEFORE,
        ..linear(200.0)
    };
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    // Scheduled GONE: measured with the old visibility while the exit plays.
    assert_eq!(rt.measure_visibility(7, vis::GONE, &p), vis::VISIBLE);
    let shown = rt.apply_component_layout(7, Some(BOX), vis::VISIBLE, vis::GONE, &p);
    assert_eq!(shown.visibility, vis::VISIBLE);
    at(&mut rt, 100.0);
    assert_eq!(rt.measure_visibility(7, vis::GONE, &p), vis::VISIBLE);
    rt.apply_component_layout(7, Some(BOX), vis::VISIBLE, vis::GONE, &p);
    // The frame the exit ends lays out without the hold (AndroidX relayouts after the snap).
    at(&mut rt, 200.0);
    assert_eq!(rt.measure_visibility(7, vis::GONE, &p), vis::GONE);
    let shown = rt.apply_component_layout(7, None, vis::GONE, vis::GONE, &p);
    assert!(vis::is_gone(shown.visibility));
    // A concurrent exit never holds.
    let mut rt = store();
    let p = linear(200.0);
    place(&mut rt, BOX, &p);
    assert_eq!(rt.measure_visibility(7, vis::GONE, &p), vis::GONE);
}

#[test]
fn an_after_enter_waits_for_the_motion_before_fading() {
    let mut rt = store();
    let p = RcAnimParams {
        enter_sequence: anim_sequence::AFTER,
        motion_ms: 100.0,
        ..linear(200.0)
    };
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    rt.apply_component_layout(7, Some(BOX), vis::INVISIBLE, vis::INVISIBLE, &p);
    at(&mut rt, 1000.0);
    rt.tick_component_animation(7);
    let shown = place(&mut rt, BOX, &p);
    assert_eq!(shown, BOX);
    at(&mut rt, 1050.0);
    assert_eq!(rt.tick_component_animation(7).unwrap().alpha, 0.0);
    at(&mut rt, 1200.0);
    let a = rt.tick_component_animation(7).unwrap().alpha;
    assert!((a - 0.5).abs() < 1e-4, "{a}");
}

#[test]
fn custom_visibility_functions_get_progress_and_the_presented_box() {
    let mut doc = RcDocument::default();
    doc.functions.insert(
        50,
        RcFunctionDef {
            id: 50,
            arg_ids: vec![51, 52, 53, 54, 55, 56],
            body: Vec::new(),
            draw_body: Vec::new(),
        },
    );
    let mut rt = RcRuntimeStore::from_doc(&doc, 0);
    let p = RcAnimParams {
        exit_preset: ANIMATION_CUSTOM,
        exit_fn: 50,
        ..linear(200.0)
    };
    at(&mut rt, 0.0);
    rt.apply_component_layout(7, Some([0.5, 2.0, 10.0, 10.0]), 1, 1, &p);
    rt.apply_component_layout(7, None, vis::GONE, vis::GONE, &p);
    at(&mut rt, 50.0);
    let shown = rt.tick_component_animation(7).unwrap();
    let (fn_id, progress) = shown.custom.expect("a custom exit is running");
    assert_eq!(fn_id, 50);
    assert!((progress - 0.25).abs() < 1e-4);
    rt.load_custom_animation_args(&doc, fn_id, progress, shown.bounds, 7);
    let f = |id| rt.floats[&id];
    // progress, w = ceil(frac(x) + w), h, floor(x), floor(y), component id.
    assert_eq!(
        [f(51), f(52), f(53), f(54), f(55)],
        [0.25, 11.0, 10.0, 0.0, 2.0]
    );
    assert_eq!(rt.integers[&56], 7);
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
fn frozen_redraws_reuse_the_last_presentation() {
    let mut rt = store();
    let p = linear(100.0);
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    place(&mut rt, [100.0, 0.0, 10.0, 10.0], &p);
    at(&mut rt, 50.0);
    place(&mut rt, [100.0, 0.0, 10.0, 10.0], &p);
    // Reading does not advance the track, even if the clock has moved on.
    at(&mut rt, 90.0);
    let shown = rt.last_presentation(7).unwrap();
    assert!((shown.bounds[0] - 50.0).abs() < 0.01);
    assert_eq!(rt.last_presentation(8), None);
}

#[test]
fn disabling_animations_snaps_a_track_in_flight() {
    let mut rt = store();
    let p = linear(100.0);
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    place(&mut rt, [100.0, 0.0, 10.0, 10.0], &p);
    at(&mut rt, 50.0);
    assert!((place(&mut rt, [100.0, 0.0, 10.0, 10.0], &p)[0] - 50.0).abs() < 0.01);
    // Same destination, animations now off: the track ends at the layout box at once.
    let off = RcAnimParams {
        enabled: false,
        ..p
    };
    assert_eq!(place(&mut rt, [100.0, 0.0, 10.0, 10.0], &off)[0], 100.0);
    at(&mut rt, 60.0);
    assert_eq!(rt.tick_component_animation(7).unwrap().bounds[0], 100.0);
}

#[test]
fn a_shared_element_animates_from_its_previous_slot() {
    let mut rt = store();
    let p = linear(100.0);
    at(&mut rt, 0.0);
    // Slot 7 (old pane) shows at the origin; slot 8 (new pane) was laid out at the end before.
    place(&mut rt, BOX, &p);
    rt.apply_component_layout(8, Some([200.0, 0.0, 20.0, 10.0]), 1, 1, &p);
    at(&mut rt, 1000.0);
    rt.seed_component_transition(8, 7);
    // The switch frame predicts the new box starts a track.
    assert!(rt.component_animating(8, Some([200.0, 0.0, 20.0, 10.0]), false));
    let shown = rt.apply_component_layout(8, Some([200.0, 0.0, 20.0, 10.0]), 1, 1, &p);
    assert_eq!(shown.bounds, BOX);
    at(&mut rt, 1050.0);
    let shown = rt.tick_component_animation(8).unwrap();
    assert!((shown.bounds[0] - 100.0).abs() < 0.01 && (shown.bounds[2] - 15.0).abs() < 0.01);
    at(&mut rt, 1100.0);
    assert!(!rt.component_animating(8, Some([200.0, 0.0, 20.0, 10.0]), false));
    // A visible component about to be laid out GONE starts an exit.
    assert!(rt.component_animating(7, None, true));
}

#[test]
fn a_seeded_shared_element_shows_even_after_it_had_exited() {
    let mut rt = store();
    let p = linear(100.0);
    let off = RcAnimParams {
        enabled: false,
        ..p
    };
    at(&mut rt, 0.0);
    place(&mut rt, BOX, &p);
    // Slot 8 was shown, then left (GONE) when its pane was switched away.
    place_id(&mut rt, 8, BOX, &p);
    rt.apply_component_layout(8, None, vis::GONE, vis::GONE, &off);
    // Switching back seeds it from the visible slot 7 at the same box: no track starts, and
    // it must show.
    rt.seed_component_transition(8, 7);
    let shown = rt.apply_component_layout(8, Some(BOX), vis::VISIBLE, vis::VISIBLE, &p);
    assert_eq!(shown.visibility, vis::VISIBLE);
}

fn place_id(rt: &mut RcRuntimeStore, id: i32, b: [f32; 4], p: &RcAnimParams) {
    rt.apply_component_layout(id, Some(b), vis::VISIBLE, vis::VISIBLE, p);
}
