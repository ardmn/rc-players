//! Measure version 5 (`COMPOSITIONAL_MEASURE`) engine tests: modifier chains evaluate in
//! declaration order and linear weights share what is left after spacing, as in AndroidX.

use rc_player_core::decoder::decode_document;
use rc_player_core::layout::{
    COMPOSITIONAL_MEASURE, DEFAULT_MEASURE_VERSION, LayoutHost, LayoutMemory, LayoutResult,
    layout_document, vis,
};
use rc_player_core::model::{RcModifier, RcNode, RcNodeKind, RcTextProps};
use rc_player_core::wire::{FloatWord, dim_type, positioning};

/// Literal-only host: every word is a plain float, everything is visible, text is one 10px
/// square per character on a single line.
struct LiteralHost;

impl LayoutHost for LiteralHost {
    fn dimension(&self, word: FloatWord) -> f32 {
        word.as_f32()
    }
    fn value(&self, word: FloatWord) -> f32 {
        word.as_f32()
    }
    fn int_value(&self, _id: i32) -> i32 {
        0
    }
    fn visibility(&self, node: &RcNode) -> i32 {
        if node
            .modifiers
            .iter()
            .any(|m| matches!(m, RcModifier::Visibility { visibility_id } if *visibility_id == 0))
        {
            vis::GONE
        } else {
            vis::VISIBLE
        }
    }
    fn text_size(&mut self, _n: &RcNode, _p: &RcTextProps, _w: f32, _h: f32) -> (f32, f32) {
        (0.0, 0.0)
    }
    fn text_max_word_width(&mut self, _n: &RcNode, _p: &RcTextProps) -> f32 {
        0.0
    }
    fn bitmap_size(&self, _id: i32) -> Option<(f32, f32)> {
        None
    }
}

fn lit(v: f32) -> FloatWord {
    FloatWord::literal(v)
}

fn width(t: i32, v: f32) -> RcModifier {
    RcModifier::Width {
        dim_type: t,
        value: lit(v),
    }
}

fn height(t: i32, v: f32) -> RcModifier {
    RcModifier::Height {
        dim_type: t,
        value: lit(v),
    }
}

fn width_in(min: f32, max: f32) -> RcModifier {
    RcModifier::WidthIn {
        min: lit(min),
        max: lit(max),
    }
}

fn padding(p: f32) -> RcModifier {
    RcModifier::Padding {
        left: lit(p),
        top: lit(p),
        right: lit(p),
        bottom: lit(p),
    }
}

fn boxed(id: i32, modifiers: Vec<RcModifier>, children: Vec<RcNode>) -> RcNode {
    let mut n = RcNode::new(
        id,
        RcNodeKind::Box {
            h_pos: positioning::START,
            v_pos: positioning::TOP,
        },
    );
    n.modifiers = modifiers;
    n.children = children;
    n
}

fn row(id: i32, spaced_by: f32, modifiers: Vec<RcModifier>, children: Vec<RcNode>) -> RcNode {
    let mut n = RcNode::new(
        id,
        RcNodeKind::Row {
            h_pos: positioning::START,
            v_pos: positioning::TOP,
            spaced_by: lit(spaced_by),
            collapsible: false,
        },
    );
    n.modifiers = modifiers;
    n.children = children;
    n
}

fn root(children: Vec<RcNode>) -> RcNode {
    let mut r = RcNode::new(-1, RcNodeKind::Root);
    r.children = children;
    r
}

fn run(root: &RcNode) -> LayoutResult {
    layout_document(
        root,
        1000.0,
        1000.0,
        &mut LiteralHost,
        &mut LayoutMemory::default(),
    )
}

fn size_of(result: &LayoutResult, node: &RcNode) -> (f32, f32) {
    let l = result.get(node).expect("node was laid out");
    (l.w, l.h)
}

#[test]
fn modifiers_apply_in_declaration_order() {
    // width(50) then widthIn(100, 200): the exact width wins, widthIn cannot widen it.
    let tree = root(vec![
        boxed(
            -2,
            vec![
                width(dim_type::EXACT, 50.0),
                width_in(100.0, 200.0),
                height(dim_type::EXACT, 10.0),
            ],
            vec![],
        ),
        boxed(
            -3,
            vec![
                width_in(100.0, 200.0),
                width(dim_type::EXACT, 50.0),
                height(dim_type::EXACT, 10.0),
            ],
            vec![],
        ),
        boxed(
            -4,
            vec![
                width_in(100.0, 200.0),
                width(dim_type::EXACT, 500.0),
                height(dim_type::EXACT, 10.0),
            ],
            vec![],
        ),
    ]);
    let r = run(&tree);
    assert_eq!(size_of(&r, &tree.children[0]).0, 50.0);
    // widthIn(100, 200) then width(50): the exact width is clamped into [100, 200].
    assert_eq!(size_of(&r, &tree.children[1]).0, 100.0);
    assert_eq!(size_of(&r, &tree.children[2]).0, 200.0);
}

#[test]
fn padding_order_changes_outer_size_and_content_frame() {
    let tree = root(vec![
        boxed(
            -2,
            vec![
                padding(10.0),
                width(dim_type::EXACT, 100.0),
                height(dim_type::EXACT, 100.0),
            ],
            vec![],
        ),
        boxed(
            -3,
            vec![
                width(dim_type::EXACT, 100.0),
                height(dim_type::EXACT, 100.0),
                padding(10.0),
            ],
            vec![],
        ),
    ]);
    let r = run(&tree);
    let outer_pad = r.get(&tree.children[0]).unwrap();
    assert_eq!((outer_pad.w, outer_pad.h), (120.0, 120.0));
    assert_eq!((outer_pad.content.x, outer_pad.content.w), (10.0, 100.0));
    let inner_pad = r.get(&tree.children[1]).unwrap();
    assert_eq!((inner_pad.w, inner_pad.h), (100.0, 100.0));
    assert_eq!((inner_pad.content.x, inner_pad.content.w), (10.0, 80.0));
    // The padding modifier's frame is the outer box; everything after it is inset.
    assert_eq!(inner_pad.frames[2].w, 100.0);
}

#[test]
fn fill_fraction_uses_the_current_constraint() {
    let child = boxed(
        -3,
        vec![width(dim_type::FILL, 0.5), height(dim_type::EXACT, 10.0)],
        vec![],
    );
    let tree = root(vec![boxed(
        -2,
        vec![padding(20.0), width(dim_type::EXACT, 200.0)],
        vec![child],
    )]);
    let r = run(&tree);
    // fillMaxWidth(0.5) of the 200px content box, not of the 240px padded box.
    assert_eq!(size_of(&r, &tree.children[0].children[0]).0, 100.0);
}

#[test]
fn row_weights_share_the_space_left_after_spacing() {
    let a = boxed(
        -3,
        vec![width(dim_type::WEIGHT, 1.0), height(dim_type::EXACT, 10.0)],
        vec![],
    );
    let b = boxed(
        -4,
        vec![width(dim_type::WEIGHT, 2.0), height(dim_type::EXACT, 10.0)],
        vec![],
    );
    let tree = root(vec![row(
        -2,
        10.0,
        vec![width(dim_type::EXACT, 400.0)],
        vec![a, b],
    )]);
    let r = run(&tree);
    let row = &tree.children[0];
    let first = r.get(&row.children[0]).unwrap();
    let second = r.get(&row.children[1]).unwrap();
    assert_eq!(first.w, 130.0);
    assert_eq!(second.w, 260.0);
    assert_eq!(first.x, 0.0);
    assert_eq!(second.x, 140.0);
}

#[test]
fn gone_children_take_no_space_or_spacing() {
    let gone = boxed(
        -3,
        vec![
            width(dim_type::EXACT, 50.0),
            RcModifier::Visibility { visibility_id: 0 },
        ],
        vec![],
    );
    let shown = boxed(
        -4,
        vec![width(dim_type::EXACT, 30.0), height(dim_type::EXACT, 10.0)],
        vec![],
    );
    let tree = root(vec![row(-2, 10.0, vec![], vec![gone, shown])]);
    let r = run(&tree);
    let row = &tree.children[0];
    assert!(r.get(&row.children[0]).unwrap().is_gone());
    assert_eq!(r.get(&row.children[1]).unwrap().x, 0.0);
    assert_eq!(size_of(&r, row), (30.0, 10.0));
}

#[test]
fn root_children_are_measured_against_the_viewport() {
    let tree = root(vec![boxed(
        -2,
        vec![
            width(dim_type::FILL, f32::NAN),
            height(dim_type::FILL, 0.25),
        ],
        vec![],
    )]);
    let r = run(&tree);
    assert_eq!(size_of(&r, &tree.children[0]), (1000.0, 250.0));
}

/// Builds a minimal modern document: a header carrying `properties` (`(key, int)` pairs) and no
/// operations.
fn header_only_document(properties: &[(u16, i32)]) -> Vec<u8> {
    let mut b = vec![0u8]; // Header opcode
    b.extend_from_slice(&(0x048c_0000u32 | 1).to_be_bytes()); // magic | major
    b.extend_from_slice(&1i32.to_be_bytes()); // minor
    b.extend_from_slice(&0i32.to_be_bytes()); // patch
    b.extend_from_slice(&(properties.len() as i32).to_be_bytes());
    for (key, value) in properties {
        b.extend_from_slice(&key.to_be_bytes()); // type 0 (int) << 10 | key
        b.extend_from_slice(&4u16.to_be_bytes());
        b.extend_from_slice(&value.to_be_bytes());
    }
    b
}

#[test]
fn measure_version_defaults_to_compositional() {
    assert_eq!(DEFAULT_MEASURE_VERSION, COMPOSITIONAL_MEASURE);
    let doc = decode_document(&header_only_document(&[(5, 100), (6, 100)])).expect("decode");
    assert_eq!(doc.header.measure_version, COMPOSITIONAL_MEASURE);
    let declared = decode_document(&header_only_document(&[(17, 4)])).expect("decode");
    assert_eq!(declared.header.measure_version, 4);
}

#[test]
fn active_state_pane_is_shown_even_when_scheduled_gone() {
    // `StateLayout.measure` forces the active pane VISIBLE; the inactive one is GONE.
    let gone = RcModifier::Visibility { visibility_id: 0 };
    let mut state = RcNode::new(
        -2,
        RcNodeKind::State {
            h_pos: positioning::START,
            v_pos: positioning::TOP,
            index_id: 0,
        },
    );
    state.children = vec![
        boxed(
            -3,
            vec![
                width(dim_type::EXACT, 80.0),
                height(dim_type::EXACT, 40.0),
                gone.clone(),
            ],
            vec![],
        ),
        boxed(-4, vec![width(dim_type::EXACT, 10.0)], vec![]),
    ];
    let tree = root(vec![state]);
    let r = run(&tree);
    let pane = r.get(&tree.children[0].children[0]).unwrap();
    assert!(!pane.is_gone());
    assert_eq!((pane.w, pane.h), (80.0, 40.0));
    assert_eq!(size_of(&r, &tree.children[0]), (80.0, 40.0));
    assert!(r.get(&tree.children[0].children[1]).unwrap().is_gone());
}
