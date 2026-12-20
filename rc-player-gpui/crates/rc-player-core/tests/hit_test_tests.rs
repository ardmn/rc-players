//! Compositional (measure version 5) click dispatch: `Component.onClick` with
//! `FIX_TOUCH_EVENT` walks the tree topmost-first and tests modifier frames, not just boxes.

use rc_player_core::model::RcAction;
use rc_player_core::state::{
    RcHitFrame, RcHitKind, RcHitNode, RcLayoutTracker, hit_test_compositional,
};

fn node(parent: Option<usize>, rect: (f32, f32, f32, f32), frames: Vec<RcHitFrame>) -> RcHitNode {
    RcHitNode {
        parent,
        x: rect.0,
        y: rect.1,
        w: rect.2,
        h: rect.3,
        visible: true,
        z_index: None,
        frames,
    }
}

fn click(rect: (f32, f32, f32, f32), value: i32) -> RcHitFrame {
    RcHitFrame {
        x: rect.0,
        y: rect.1,
        w: rect.2,
        h: rect.3,
        kind: RcHitKind::Click,
        actions: vec![RcAction::ValueIntChange {
            target_id: 100,
            value,
        }],
    }
}

fn hit(nodes: &[RcHitNode], x: f32, y: f32) -> Option<i32> {
    match hit_test_compositional(nodes, x, y, RcHitKind::Click).first() {
        Some(RcAction::ValueIntChange { value, .. }) => Some(*value),
        _ => None,
    }
}

#[test]
fn click_frame_follows_a_preceding_offset() {
    // Root with a full-size background click (0) and a 40x80 box whose click comes after
    // `offset(0, 25)`: the box itself stays put, its click frame moves down.
    let nodes = vec![
        node(None, (0.0, 0.0, 400.0, 400.0), vec![]),
        node(
            Some(0),
            (0.0, 0.0, 400.0, 400.0),
            vec![click((0.0, 0.0, 400.0, 400.0), 0)],
        ),
        node(
            Some(0),
            (100.0, 100.0, 40.0, 80.0),
            vec![click((100.0, 125.0, 40.0, 80.0), 1)],
        ),
    ];
    // Inside the box but above the shifted frame: falls through to the background.
    assert_eq!(hit(&nodes, 100.0, 100.0), Some(0));
    assert_eq!(hit(&nodes, 120.0, 140.0), Some(1));
    // Below the box, inside the shifted frame: the frame widens the hit area.
    assert_eq!(hit(&nodes, 120.0, 195.0), Some(1));
}

#[test]
fn siblings_are_tried_in_reverse_z_order() {
    let mut nodes = vec![
        node(None, (0.0, 0.0, 400.0, 400.0), vec![]),
        node(
            Some(0),
            (0.0, 0.0, 100.0, 100.0),
            vec![click((0.0, 0.0, 100.0, 100.0), 1)],
        ),
        node(
            Some(0),
            (0.0, 0.0, 100.0, 100.0),
            vec![click((0.0, 0.0, 100.0, 100.0), 2)],
        ),
    ];
    // Without zIndex the later sibling is on top.
    assert_eq!(hit(&nodes, 50.0, 50.0), Some(2));
    nodes[1].z_index = Some(1.0);
    assert_eq!(hit(&nodes, 50.0, 50.0), Some(1));
    // Equal z keeps declaration order.
    nodes[2].z_index = Some(1.0);
    assert_eq!(hit(&nodes, 50.0, 50.0), Some(2));
}

#[test]
fn invisible_components_let_the_click_fall_through() {
    let mut nodes = vec![
        node(
            None,
            (0.0, 0.0, 400.0, 400.0),
            vec![click((0.0, 0.0, 400.0, 400.0), 0)],
        ),
        node(
            Some(0),
            (0.0, 0.0, 100.0, 100.0),
            vec![click((0.0, 0.0, 100.0, 100.0), 1)],
        ),
    ];
    nodes[1].visible = false;
    assert_eq!(hit(&nodes, 50.0, 50.0), Some(0));
    // A child outside its parent's box and frames is never reached.
    let nodes = vec![
        node(None, (0.0, 0.0, 50.0, 50.0), vec![]),
        node(
            Some(0),
            (60.0, 60.0, 10.0, 10.0),
            vec![click((60.0, 60.0, 10.0, 10.0), 1)],
        ),
    ];
    assert_eq!(hit(&nodes, 65.0, 65.0), None);
}

#[test]
fn hit_origins_follow_the_painted_layout_while_values_follow_the_animation() {
    // A parent mid-animation: presented at x = 10, laid out (and painted) at x = 50.
    let mut tracker = RcLayoutTracker::default();
    tracker.push_exact((10.0, 0.0), (50.0, 0.0));
    assert_eq!(tracker.exact_origin(), (10.0, 0.0));
    assert_eq!(tracker.layout_origin(), (50.0, 0.0));
    tracker.pop_exact();
    assert_eq!(tracker.layout_origin(), (0.0, 0.0));
}
