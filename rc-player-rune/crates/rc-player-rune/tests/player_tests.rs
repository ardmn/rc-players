use std::path::PathBuf;
use std::sync::Arc;

use rc_player_rune::model::{
    RcAction, RcDocument, RcDrawCommand, RcHeader, RcModifier, RcNode, RcNodeKind, RcPaint,
    RcTextProps,
};
use rc_player_rune::rune::{Env, Runtime};
use rc_player_rune::wire::{FloatWord, dim_type, positioning};
use rc_player_rune::{
    LoadedRcDoc, RcPlayerState, RcThemeMode, RcWorkbenchState, decode_document, rc_player_view,
    rc_workbench_view,
};

fn repo_root() -> PathBuf {
    // CARGO_MANIFEST_DIR is rc-player-rune/crates/rc-player-rune
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .to_path_buf()
}

fn load_sample(rel_path: &str) -> Arc<RcDocument> {
    let full = repo_root().join(rel_path);
    let bytes = std::fs::read(&full)
        .unwrap_or_else(|e| panic!("failed to read sample {}: {e}", full.display()));
    Arc::new(decode_document(&bytes).expect("valid sample .rc document"))
}

#[test]
fn renders_sample_card_document_headlessly() {
    let doc = load_sample("renders/swift-creation/card.rc");
    let state = RcPlayerState::new(doc);
    let size = state.logical_size();
    let env = Env {
        system_dark: false,
        scale: 2.0,
    };
    let mut rt = Runtime::new(state, rc_player_view, size, env);
    rt.frame(0.0);

    let root_rect = rt.find("rc-document-root");
    assert!(
        root_rect.is_some(),
        "expected rc-document-root in Rune tree"
    );
}

#[test]
fn renders_multiple_sample_rc_documents_without_panicking() {
    let samples = [
        "renders/swift-creation/background.rc",
        "renders/swift-creation/border.rc",
        "renders/swift-creation/state.rc",
        "renders/swift-creation/hierarchical.rc",
        "renders/ts-player-variable-spacing/quantity-stepper.rc",
    ];
    for sample in samples {
        let doc = load_sample(sample);
        let state = RcPlayerState::new(doc);
        let size = state.logical_size();
        let env = Env {
            system_dark: false,
            scale: 1.0,
        };
        let mut rt = Runtime::new(state, rc_player_view, size, env);
        rt.frame(0.0);
        assert!(
            rt.find("rc-document-root").is_some(),
            "missing root for {sample}"
        );
    }
}

/// Mark centres on the stack axis when the spacer takes the remaining space. The 10-point marks
/// start at 0, 42 and 52 in the 62-point frame, as on AppKit and AndroidX View.
const FILLED_CENTERS: [f32; 3] = [5.0, 47.0, 57.0];
/// Mark centres the inner-weight fixtures already had before weighted stacks filled.
const INNER_WEIGHT_CENTERS: [f32; 3] = [18.0, 34.0, 44.0];
/// Centre of every 10-point fixture mark on the cross axis.
const CROSS_CENTER: f32 = 5.0;

#[test]
fn framed_stacks_give_a_spacer_the_remaining_space() {
    let fixtures = repo_root().join("rc-player-gpui/crates/rc-player-core/tests/fixtures");
    let labels = ["rc--6-r0.0.0.0", "rc--12-r0.0.0.2", "rc--16-r0.0.0.3"];

    for (fixture, centers) in [
        (
            "weighted-row-in-frame",
            FILLED_CENTERS.map(|x| (x, CROSS_CENTER)),
        ),
        (
            "weighted-column-in-frame",
            FILLED_CENTERS.map(|y| (CROSS_CENTER, y)),
        ),
        (
            "weighted-row-padded-clip",
            INNER_WEIGHT_CENTERS.map(|x| (x, CROSS_CENTER)),
        ),
        (
            "weighted-state-in-row",
            INNER_WEIGHT_CENTERS.map(|x| (x, CROSS_CENTER)),
        ),
    ] {
        let bytes = std::fs::read(fixtures.join(format!("{fixture}.rc")))
            .expect("read the weighted stack fixture");
        let document = decode_document(&bytes).expect("decode the weighted stack fixture");
        let state = RcPlayerState::new(Arc::new(document));
        let size = state.logical_size();
        let env = Env {
            system_dark: false,
            scale: 1.0,
        };
        let mut runtime = Runtime::new(state, rc_player_view, size, env);
        runtime.frame(0.0);

        for (label, center) in labels.into_iter().zip(centers) {
            assert_eq!(runtime.find(label), Some(center), "{fixture} {label}");
        }
    }
}

/// Width of the sized row in the weighted-row tests.
const ROW_WIDTH: f32 = 62.0;
/// Side of each fixed square mark in the weighted-row tests.
const MARK_SIZE: f32 = 10.0;

/// A fixed `MARK_SIZE` square box.
fn mark_node(id: i32) -> RcNode {
    sized_node(
        id,
        RcNodeKind::Box {
            h_pos: positioning::START,
            v_pos: positioning::START,
        },
        (dim_type::EXACT, MARK_SIZE),
        (dim_type::EXACT, MARK_SIZE),
    )
}

/// A node with literal width and height modifiers of the given dimension types.
fn sized_node(id: i32, kind: RcNodeKind, width: (i32, f32), height: (i32, f32)) -> RcNode {
    let mut node = RcNode::new(id, kind);
    node.modifiers = vec![
        RcModifier::Width {
            dim_type: width.0,
            value: FloatWord::literal(width.1),
        },
        RcModifier::Height {
            dim_type: height.0,
            value: FloatWord::literal(height.1),
        },
    ];
    node
}

/// A zero-gap Row arranged by `h_pos` holding a mark, `middle` and a last mark with id 6.
fn row_around(middle: RcNode, width: Option<f32>, h_pos: i32) -> RcNode {
    let mut row = RcNode::new(
        2,
        RcNodeKind::Row {
            h_pos,
            v_pos: positioning::START,
            spaced_by: FloatWord::literal(0.0),
            collapsible: false,
        },
    );
    if let Some(width) = width {
        row.modifiers = vec![RcModifier::Width {
            dim_type: dim_type::EXACT,
            value: FloatWord::literal(width),
        }];
    }
    row.children = vec![mark_node(3), middle, mark_node(6)];
    row
}

/// Lays out `row` in a `ROW_WIDTH` by `MARK_SIZE` viewport; returns the centre of its last mark.
fn last_mark_center(row: RcNode, integers: &[(i32, i32)]) -> Option<(f32, f32)> {
    let mut doc = RcDocument {
        root: RcNode::new(1, RcNodeKind::Root),
        ..RcDocument::default()
    };
    doc.integers.extend(integers.iter().copied());
    doc.root.children.push(row);
    let env = Env {
        system_dark: false,
        scale: 1.0,
    };
    let mut runtime = Runtime::new(
        RcPlayerState::new(Arc::new(doc)),
        rc_player_view,
        (ROW_WIDTH, MARK_SIZE),
        env,
    );
    runtime.frame(0.0);
    runtime.find("rc-6-r0.0.2")
}

/// A content-free Box with the given modifiers.
fn spacer_node(modifiers: Vec<RcModifier>) -> RcNode {
    let mut spacer = RcNode::new(
        4,
        RcNodeKind::Box {
            h_pos: positioning::START,
            v_pos: positioning::START,
        },
    );
    spacer.modifiers = modifiers;
    spacer
}

/// A width weight of one.
fn width_weight() -> RcModifier {
    RcModifier::Width {
        dim_type: dim_type::WEIGHT,
        value: FloatWord::literal(1.0),
    }
}

/// A height weight of one.
fn height_weight() -> RcModifier {
    RcModifier::Height {
        dim_type: dim_type::WEIGHT,
        value: FloatWord::literal(1.0),
    }
}

#[test]
fn weighted_state_layout_still_grows_in_a_sized_row() {
    const STATE_INDEX_ID: i32 = 50;
    let mut state_layout = sized_node(
        4,
        RcNodeKind::State {
            h_pos: positioning::START,
            v_pos: positioning::START,
            index_id: STATE_INDEX_ID,
        },
        (dim_type::WEIGHT, 1.0),
        (dim_type::EXACT, MARK_SIZE),
    );
    state_layout.children.push(mark_node(5));
    let row = row_around(state_layout, Some(ROW_WIDTH), positioning::START);

    let center = last_mark_center(row, &[(STATE_INDEX_ID, 0)]);

    let half_mark = MARK_SIZE / 2.0;
    assert_eq!(center, Some((ROW_WIDTH - half_mark, half_mark)));
}

#[test]
fn height_weight_before_width_weight_still_fills_a_row() {
    let row = row_around(
        spacer_node(vec![height_weight(), width_weight()]),
        None,
        positioning::START,
    );

    let center = last_mark_center(row, &[]);

    let half_mark = MARK_SIZE / 2.0;
    assert_eq!(center, Some((ROW_WIDTH - half_mark, half_mark)));
}

#[test]
fn weight_inside_a_scroll_keeps_the_row_wrapped() {
    let scroll = RcModifier::Scroll {
        direction: 1,
        position: FloatWord::literal(0.0),
        max: FloatWord::literal(0.0),
        notch_max: FloatWord::literal(0.0),
    };
    let row = row_around(
        spacer_node(vec![scroll, width_weight()]),
        None,
        positioning::END,
    );

    let center = last_mark_center(row, &[]);

    let half_mark = MARK_SIZE / 2.0;
    assert_eq!(center, Some((MARK_SIZE + half_mark, half_mark)));
}

#[test]
fn click_modifier_mutates_int_state_and_emits_host_event() {
    let mut doc = RcDocument {
        header: RcHeader {
            major: 1,
            minor: 0,
            patch: 0,
            width: 240,
            height: 120,
            density_at_generation: 1.0,
            ..RcHeader::default()
        },
        ..RcDocument::default()
    };
    doc.integers.insert(10, 0);
    doc.texts.insert(1, "Tap me".to_string());

    let mut btn = RcNode::new(
        100,
        RcNodeKind::Box {
            h_pos: positioning::CENTER,
            v_pos: positioning::CENTER,
        },
    );
    btn.modifiers = vec![
        RcModifier::Width {
            dim_type: dim_type::EXACT,
            value: FloatWord::literal(200.0),
        },
        RcModifier::Height {
            dim_type: dim_type::EXACT,
            value: FloatWord::literal(80.0),
        },
        RcModifier::Click {
            actions: vec![
                RcAction::ValueIntChange {
                    target_id: 10,
                    value: 42,
                },
                RcAction::HostAction { action_id: 7 },
            ],
        },
    ];
    btn.children.push(RcNode::new(
        101,
        RcNodeKind::Text(RcTextProps {
            text_id: 1,
            ..RcTextProps::default()
        }),
    ));

    doc.root = RcNode::new(1, RcNodeKind::Root);
    doc.root.children.push(btn);

    let state = RcPlayerState::new(Arc::new(doc));
    let env = Env {
        system_dark: false,
        scale: 1.0,
    };
    let mut rt = Runtime::new(state, rc_player_view, (240.0, 120.0), env);
    rt.frame(0.0);

    let (x, y) = rt.find("rc-100-r0.0").expect("button node laid out");
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    rt.frame(1.0 / 60.0);

    assert_eq!(rt.state.store.integers.get(&10).copied(), Some(42));
    assert_eq!(rt.state.store.host_actions.len(), 1);
    assert_eq!(rt.state.events.len(), 2);
}

#[test]
fn canvas_draw_commands_render_without_panicking() {
    let mut doc = RcDocument {
        header: RcHeader {
            major: 1,
            minor: 0,
            patch: 0,
            width: 200,
            height: 200,
            density_at_generation: 1.0,
            ..RcHeader::default()
        },
        ..RcDocument::default()
    };
    doc.texts.insert(1, "Canvas".to_string());
    doc.root.draw_commands = vec![
        RcDrawCommand::DrawRoundRect {
            left: FloatWord::literal(10.0),
            top: FloatWord::literal(10.0),
            right: FloatWord::literal(190.0),
            bottom: FloatWord::literal(190.0),
            rx: FloatWord::literal(16.0),
            ry: FloatWord::literal(16.0),
            paint: RcPaint {
                color_argb: 0xff25_63eb,
                ..RcPaint::default()
            },
        },
        RcDrawCommand::DrawCircle {
            cx: FloatWord::literal(100.0),
            cy: FloatWord::literal(100.0),
            radius: FloatWord::literal(48.0),
            paint: RcPaint {
                color_argb: 0xffff_ffff,
                ..RcPaint::default()
            },
        },
        RcDrawCommand::DrawTextAnchored {
            text_id: 1,
            x: FloatWord::literal(100.0),
            y: FloatWord::literal(100.0),
            pan_x: FloatWord::literal(0.0),
            pan_y: FloatWord::literal(0.0),
            flags: 0,
            paint: RcPaint {
                color_argb: 0xff11_1827,
                text_size: FloatWord::literal(18.0),
                ..RcPaint::default()
            },
        },
    ];

    let state = RcPlayerState::new(Arc::new(doc));
    let env = Env {
        system_dark: false,
        scale: 2.0,
    };
    let mut rt = Runtime::new(state, rc_player_view, (200.0, 200.0), env);
    rt.frame(0.0);
    assert!(rt.find("rc-document-root").is_some());
}

#[test]
fn workbench_view_toggles_theme_and_renders_inspector() {
    let doc = load_sample("renders/swift-creation/card.rc");
    let wb = RcWorkbenchState::new(
        vec![LoadedRcDoc {
            label: "card.rc".to_string(),
            doc,
        }],
        RcThemeMode::Light,
        true,
        false,
    );
    let env = Env {
        system_dark: false,
        scale: 1.0,
    };
    let mut rt = Runtime::new(wb, rc_workbench_view, (900.0, 640.0), env);
    rt.frame(0.0);
    assert!(rt.find("wb-toolbar").is_some());
    assert!(rt.find("wb-inspector").is_some());
    assert!(rt.find("rc-document-root").is_some());
}
