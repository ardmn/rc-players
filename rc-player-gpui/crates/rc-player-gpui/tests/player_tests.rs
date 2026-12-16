use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use rc_player_gpui::canvas::compute_scaled_image_bounds;
use rc_player_gpui::decoder::decode_document;
use rc_player_gpui::dump::dump_document;
use rc_player_gpui::gpui::{Bounds, point, px, size};
use rc_player_gpui::model::{RcAction, RcDocument, RcHeader, RcIntExpr, RcTouchExpr};
use rc_player_gpui::state::{RcDocumentState, RcHostEvent};
use rc_player_gpui::wire::{FloatWord, bitmap_scale, int_op, system_var};

fn collect_rc_files(dir: &Path, out: &mut Vec<PathBuf>) {
    if let Ok(entries) = std::fs::read_dir(dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if p.is_dir() {
                collect_rc_files(&p, out);
            } else if p.extension().and_then(|e| e.to_str()) == Some("rc") {
                out.push(p);
            }
        }
    }
}

#[test]
fn decodes_all_committed_render_fixtures() {
    let renders_dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../renders");
    if !renders_dir.is_dir() {
        return;
    }
    let mut files = Vec::new();
    collect_rc_files(&renders_dir, &mut files);
    files.sort();
    assert!(
        files.len() >= 20,
        "expected committed .rc fixtures under renders/, found {}",
        files.len()
    );

    for path in &files {
        let bytes = std::fs::read(path).expect("read .rc fixture");
        let doc = decode_document(&bytes)
            .unwrap_or_else(|e| panic!("failed to decode {}: {e}", path.display()));
        assert!(doc.header.width > 0 && doc.header.height > 0);
        assert!(doc.operation_count > 1);

        let state = RcDocumentState::new(Arc::new(doc.clone()));
        let snap = state.evaluate_snapshot();
        assert!(snap.viewport_width > 0.0 && snap.viewport_height > 0.0);

        let dumped = dump_document(&doc);
        assert!(dumped.contains("Header v"));
    }
}

#[test]
fn card_fixture_evaluates_progress_label_and_component_values() {
    let card_path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../renders/swift-creation/card.rc");
    if !card_path.is_file() {
        return;
    }
    let bytes = std::fs::read(&card_path).expect("read card.rc");
    let doc = Arc::new(decode_document(&bytes).expect("decode card.rc"));

    assert_eq!(doc.header.width, 720);
    assert_eq!(doc.header.height, 336);
    assert!(!doc.component_values.is_empty());

    let state = RcDocumentState::new(doc);
    let snap = state.evaluate_snapshot();
    assert!(
        snap.texts.values().any(|t| t == "Upload 62%"),
        "expected evaluated TextMerge output 'Upload 62%', got {:?}",
        snap.texts
    );
}

#[test]
fn sequential_actions_observe_earlier_mutations() {
    let mut texts = HashMap::new();
    texts.insert(10, "count_changed".to_string());
    let mut integers = HashMap::new();
    integers.insert(50, 1);

    // expr 60 = int[50] + 10
    let int_expressions = vec![RcIntExpr {
        out_id: 60,
        mask: 0b101,
        values: vec![50, 10, int_op::OFFSET + int_op::ADD],
    }];

    let doc = Arc::new(RcDocument {
        header: RcHeader {
            width: 100,
            height: 100,
            ..RcHeader::default()
        },
        texts,
        integers,
        int_expressions,
        operation_count: 1,
        ..RcDocument::default()
    });

    let mut state = RcDocumentState::new(doc);
    let events = state.apply_actions(&[
        RcAction::ValueIntChange {
            target_id: 50,
            value: 5,
        },
        RcAction::ValueIntExprChange {
            target_id: 50,
            expr_id: 60,
        },
        RcAction::HostNamedAction {
            name_text_id: 10,
            value_type: 1,
            value_id: 50,
        },
    ]);

    assert_eq!(state.evaluate_snapshot().int_value(50), 15);
    match events.last() {
        Some(RcHostEvent::HostNamedAction { name, value }) => {
            assert_eq!(name, "count_changed");
            assert_eq!(value.as_deref(), Some("15"));
        }
        other => panic!("expected HostNamedAction with updated value 15, got {other:?}"),
    }
}

#[test]
fn draw_bitmap_scaled_maps_source_subrect_into_image_bounds() {
    let dst = Bounds {
        origin: point(px(10.0), px(20.0)),
        size: size(px(100.0), px(100.0)),
    };
    let (paint_dst, image_bounds) = compute_scaled_image_bounds(
        dst,
        (20.0, 10.0, 70.0, 60.0),
        (100.0, 100.0),
        bitmap_scale::FILL_BOUNDS,
        1.0,
        1.0,
    );
    assert!((f32::from(paint_dst.origin.x) - 10.0).abs() < 1e-3);
    assert!((f32::from(paint_dst.origin.y) - 20.0).abs() < 1e-3);
    assert!((f32::from(paint_dst.size.width) - 100.0).abs() < 1e-3);
    assert!((f32::from(paint_dst.size.height) - 100.0).abs() < 1e-3);
    assert!((f32::from(image_bounds.origin.x) - (-30.0)).abs() < 1e-3);
    assert!((f32::from(image_bounds.origin.y) - 0.0).abs() < 1e-3);
    assert!((f32::from(image_bounds.size.width) - 200.0).abs() < 1e-3);
    assert!((f32::from(image_bounds.size.height) - 200.0).abs() < 1e-3);
}

#[test]
fn scroll_modifier_publishes_offset_back_to_bound_float_variable() {
    let mut doc = RcDocument::default();
    doc.floats.insert(42, 0.0);
    let mut state = RcDocumentState::new(Arc::new(doc));
    state.set_scroll_offset_direct(100, Some(42), 75.5);
    let snap = state.evaluate_snapshot();
    assert!(
        (snap.float(FloatWord::reference(42)) - 75.5).abs() < 1e-3,
        "bound scroll float var #42 must reflect updated scroll offset 75.5"
    );
}

#[test]
fn pointer_drag_updates_touch_pos_and_touch_expression_slider() {
    let mut doc = RcDocument {
        header: RcHeader {
            width: 200,
            height: 100,
            ..RcHeader::default()
        },
        ..RcDocument::default()
    };
    doc.floats.insert(50, 0.0);
    doc.touch_expressions.push(RcTouchExpr {
        id: 50,
        default_value: FloatWord::literal(0.0),
        min: FloatWord::literal(0.0),
        max: FloatWord::literal(100.0),
        velocity_id: FloatWord::literal(0.0),
        touch_effects: 0,
        expression: vec![FloatWord::reference(system_var::TOUCH_POS_X)],
        stop_mode: 0,
        stop_spec: Vec::new(),
        easing_spec: Vec::new(),
    });
    let mut state = RcDocumentState::new(Arc::new(doc));
    assert!(state.dispatch_touch_down(10.0, 20.0));
    assert!(state.dispatch_touch_drag(65.0, 20.0, 100.0, 0.0));
    let snap = state.evaluate_snapshot();
    assert!(
        (snap.float(FloatWord::reference(system_var::TOUCH_POS_X)) - 65.0).abs() < 1e-3,
        "TOUCH_POS_X must track drag x"
    );
    assert!(
        (snap.float(FloatWord::reference(50)) - 55.0).abs() < 1e-2,
        "TouchExpression slider #50 must advance by delta +55.0, got {}",
        snap.float(FloatWord::reference(50))
    );
}

#[test]
fn touch_modifiers_handle_hits_and_leave_empty_3d_canvas_free_for_orbit() {
    use rc_player_gpui::state::{RcLaidOutComponent, RcVisibility};

    let mut doc = RcDocument {
        header: RcHeader {
            width: 200,
            height: 200,
            ..RcHeader::default()
        },
        has_3d: true,
        ..RcDocument::default()
    };
    doc.integers.insert(10, 0);
    doc.integers.insert(11, 0);

    let mut state = RcDocumentState::new(Arc::new(doc));
    let snap = state.evaluate_snapshot();
    snap.layout_tracker
        .borrow_mut()
        .components
        .push(RcLaidOutComponent {
            id: 7,
            kind: "Box",
            x: 10.0,
            y: 10.0,
            width: 50.0,
            height: 50.0,
            // Mid-animation: the reported (animated) box differs from the painted one, and
            // pointer hit-testing must follow what is painted.
            root_x: 120.0,
            root_y: 120.0,
            hit_box: [10.0, 10.0, 50.0, 50.0],
            visibility: RcVisibility::Visible,
            depth: 1,
            click_actions: Vec::new(),
            long_click_actions: Vec::new(),
            double_click_actions: Vec::new(),
            touch_down_actions: vec![RcAction::ValueIntChange {
                target_id: 10,
                value: 1,
            }],
            touch_up_actions: vec![RcAction::ValueIntChange {
                target_id: 11,
                value: 2,
            }],
            touch_cancel_actions: Vec::new(),
            scroll_axis: None,
            scroll_x: 0.0,
            scroll_y: 0.0,
            scroll_max: 0.0,
            scroll_var_id: None,
        });

    // Pressing outside the touch target returns false so interactive 3D orbit can claim the drag.
    assert!(!state.dispatch_touch_down(150.0, 150.0));
    assert_eq!(state.read_current_snapshot().int_value(10), 0);
    // Inside the animated box but outside the painted one: no hit.
    assert!(!state.dispatch_touch_down(130.0, 130.0));
    assert_eq!(state.read_current_snapshot().int_value(10), 0);

    // Pressing inside the touch target returns true and runs TouchDown; releasing runs TouchUp.
    assert!(state.dispatch_touch_down(25.0, 25.0));
    assert_eq!(state.read_current_snapshot().int_value(10), 1);
    assert!(state.dispatch_touch_up(25.0, 25.0, 0.0, 0.0));
    assert_eq!(state.read_current_snapshot().int_value(11), 2);
}

#[test]
fn named_color_override_survives_color_eval_ops_and_font_scale_updates_system_var() {
    use rc_player_gpui::model::{RcColorExpr, RcEvalOp, RcNamedVar};

    let mut doc = RcDocument {
        header: RcHeader {
            width: 200,
            height: 200,
            ..RcHeader::default()
        },
        named_variables: vec![
            RcNamedVar {
                id: 50,
                var_type: 2,
                name: "USER:const_color".to_string(),
            },
            RcNamedVar {
                id: 51,
                var_type: 2,
                name: "USER:theme_color".to_string(),
            },
            RcNamedVar {
                id: 52,
                var_type: 2,
                name: "USER:expr_color".to_string(),
            },
        ],
        eval_ops: vec![
            RcEvalOp::ColorConst {
                id: 50,
                argb: 0xff11_2233,
            },
            RcEvalOp::ColorTheme {
                out_id: 51,
                light_fallback: 0xff44_5566,
                dark_fallback: 0xff77_8899,
            },
            RcEvalOp::ColorExpr(RcColorExpr {
                out_id: 52,
                mode_and_alpha: 0,
                first: 0xff00_0000_u32 as i32,
                second: 0xffff_ffff_u32 as i32,
                third: 0.5_f32.to_bits() as i32,
            }),
        ],
        ..RcDocument::default()
    };
    doc.colors.insert(50, 0xff11_2233);
    doc.colors.insert(51, 0xff44_5566);

    let mut state = RcDocumentState::new(Arc::new(doc));
    assert!(state.set_named_color_direct("const_color", 0xffaa_0001));
    assert!(state.set_named_color_direct("theme_color", 0xffbb_0002));
    assert!(state.set_named_color_direct("expr_color", 0xffcc_0003));
    state.set_host_density(2.0);
    state.set_host_font_scale(1.5);

    let snap = state.evaluate_snapshot();
    assert_eq!(snap.color_argb(50), 0xffaa_0001);
    assert_eq!(snap.color_argb(51), 0xffbb_0002);
    assert_eq!(snap.color_argb(52), 0xffcc_0003);
    assert!(
        (snap.float(FloatWord::reference(system_var::FONT_SIZE)) - 42.0).abs() < 1e-3,
        "FONT_SIZE must equal 14 * density(2) * font_scale(1.5) = 42.0"
    );
}
