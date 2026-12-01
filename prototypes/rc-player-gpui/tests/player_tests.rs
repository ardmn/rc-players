use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use rc_player_gpui::decoder::decode_document;
use rc_player_gpui::dump::dump_document;
use rc_player_gpui::expr::{
    apply_text_subtext, apply_text_transform, eval_color_attr, eval_color_expr, eval_float_expr,
    eval_int_expr, format_text_from_float,
};
use rc_player_gpui::model::{RcColorExpr, RcNodeKind};
use rc_player_gpui::state::RcDocumentState;
use rc_player_gpui::wire::{FloatWord, color_attr, color_expr_mode, float_op, int_op};

fn op_word(op: u32) -> FloatWord {
    FloatWord(0xff80_0000 | (FloatWord::OPERATOR_OFFSET + op))
}

fn ref_word(id: i32) -> FloatWord {
    FloatWord(0x7fc0_0000 | (id as u32 & FloatWord::REFERENCE_MASK))
}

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
    let renders_dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../renders");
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
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../renders/swift-creation/card.rc");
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
fn carousel_scroll_modifier_keeps_content_inside_row() {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../renders/swift-creation/carousel.rc");
    let bytes = std::fs::read(&path).expect("read carousel.rc");
    let doc = decode_document(&bytes).expect("decode carousel.rc");

    assert_eq!(
        doc.root.children.len(),
        1,
        "Root should contain only the scrolling Row (ScrollModifier must not pop the Row)"
    );
    let row = &doc.root.children[0];
    assert!(matches!(row.kind, RcNodeKind::Row { .. }));
    assert!(
        !row.children.is_empty(),
        "Scrolling Row must retain its Content child"
    );
}

#[test]
fn float_rpn_expression_evaluation() {
    let mut floats = HashMap::new();
    floats.insert(42, 10.0);
    floats.insert(43, 4.0);
    let arrays = HashMap::new();

    // (10 + 4) * 2 = 28
    let words = [
        ref_word(42),
        ref_word(43),
        op_word(float_op::ADD),
        FloatWord::literal(2.0),
        op_word(float_op::MUL),
    ];
    let res = eval_float_expr(&words, &floats, &arrays, &[]);
    assert!((res - 28.0).abs() < 1e-5);

    // lerp(10, 20, 0.25) = 12.5
    let lerp_words = [
        FloatWord::literal(10.0),
        FloatWord::literal(20.0),
        FloatWord::literal(0.25),
        op_word(float_op::LERP),
    ];
    assert!((eval_float_expr(&lerp_words, &floats, &arrays, &[]) - 12.5).abs() < 1e-5);
}

#[test]
fn int_rpn_expression_evaluation() {
    let mut ints = HashMap::new();
    ints.insert(50, 7);
    // (var[50] + 5) * 3 = 36
    let tokens = [
        50,
        5,
        int_op::OFFSET + int_op::ADD,
        3,
        int_op::OFFSET + int_op::MUL,
    ];
    let mask = 0b00101 | 0b10000; // indices 0, 2, 4 marked
    assert_eq!(eval_int_expr(mask, &tokens, &ints), 36);
}

#[test]
fn color_expression_and_attributes() {
    let colors = HashMap::new();
    let floats = HashMap::new();
    // Interpolate 50% between black (0xff000000) and white (0xffffffff)
    let expr = RcColorExpr {
        out_id: 100,
        mode_and_alpha: color_expr_mode::COLOR_COLOR as i32,
        first: 0xff00_0000u32 as i32,
        second: 0xffff_ffffu32 as i32,
        third: FloatWord::literal(0.5).0 as i32,
    };
    let mid = eval_color_expr(&expr, &colors, &floats);
    let r = eval_color_attr(color_attr::RED, mid);
    assert!(r > 0.65 && r < 0.80, "gamma-corrected 50% gray red={r}");
}

#[test]
fn text_formatting_and_transforms() {
    assert_eq!(format_text_from_float(62.0, 2, 0, 0), "62");
    assert_eq!(format_text_from_float(3.5, 1, 2, 3), "3.50");
    assert_eq!(format_text_from_float(3.5, 1, 2, 1), "3.5");
    assert_eq!(apply_text_transform("hello world", 0, -1, 4), "Hello World");
    assert_eq!(apply_text_subtext("remote compose", 7, 7), "compose");
}

#[test]
fn sequential_actions_observe_earlier_mutations() {
    use rc_player_gpui::model::{RcAction, RcDocument, RcHeader, RcIntExpr};
    use rc_player_gpui::state::RcHostEvent;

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
        // 1) Set int[50] = 5
        RcAction::ValueIntChange {
            target_id: 50,
            value: 5,
        },
        // 2) Evaluate expr[60] (= int[50] + 10 = 15) and write to int[50]
        RcAction::ValueIntExprChange {
            target_id: 50,
            expr_id: 60,
        },
        // 3) Emit HostNamedAction reading int[50] -> must observe 15, not 1 or 5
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
fn decodes_rc3d_depth_scene_fixture_and_gates_core_only() {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../rc-player/three-d/src/jvmTest/resources/rc-fixtures/rc3d-depth-scene.rc");
    let bytes = std::fs::read(&path).expect("read rc3d-depth-scene.rc");

    // Opt-out (core_only) must reject draft 3D opcodes, matching AndroidX core players.
    let core_err = rc_player_gpui::decode_document_with_options(
        &bytes,
        rc_player_gpui::DecodeOptions::core_only(),
    )
    .expect_err("core_only should reject draft 3D opcodes");
    assert!(
        matches!(
            core_err,
            rc_player_gpui::wire::WireError::Unsupported { .. }
        ),
        "expected Unsupported error, got {core_err:?}"
    );

    // Default / with_3d decodes cleanly with zero unsupported ops.
    let doc = decode_document(&bytes).expect("decode rc3d-depth-scene.rc with 3D enabled");
    assert!(doc.unsupported_ops.is_empty(), "{:?}", doc.unsupported_ops);
    assert!(doc.has_3d);
    assert_eq!(doc.three_d_mesh_count, 3);
    assert_eq!(doc.three_d_draw_count, 3);
}

#[test]
fn three_d_vector_rpn_zero_padded_lanes_and_soft_domain() {
    use rc_player_gpui::three_d::vector_rpn::apply_vector_expression;
    use rc_player_gpui::wire::{float_op, three_d};
    use std::collections::HashMap;

    let mut floats = HashMap::new();
    // length(vec3(1, 2, 3) + 1) = length(2, 3, 4) = sqrt(4 + 9 + 16) = sqrt(29)
    let prog = vec![
        FloatWord::literal(1.0),
        FloatWord::literal(2.0),
        FloatWord::literal(3.0),
        FloatWord::operator_word(three_d::OP_VBUILD3),
        FloatWord::literal(1.0),
        FloatWord::operator_word(float_op::ADD),
        FloatWord::operator_word(three_d::OP_VLEN),
    ];
    apply_vector_expression(200, 1, &prog, &mut floats);
    let len = floats[&200];
    assert!(
        (len - 29.0f32.sqrt()).abs() < 1e-4,
        "expected sqrt(29), got {len}"
    );

    // cross((1, 0, 0), (0, 1, 0)) = (0, 0, 1)
    let cross_prog = vec![
        FloatWord::literal(1.0),
        FloatWord::literal(0.0),
        FloatWord::literal(0.0),
        FloatWord::operator_word(three_d::OP_VBUILD3),
        FloatWord::literal(0.0),
        FloatWord::literal(1.0),
        FloatWord::literal(0.0),
        FloatWord::operator_word(three_d::OP_VBUILD3),
        FloatWord::operator_word(three_d::OP_VCROSS),
    ];
    apply_vector_expression(210, 3, &cross_prog, &mut floats);
    assert!((floats[&210] - 0.0).abs() < 1e-5);
    assert!((floats[&211] - 0.0).abs() < 1e-5);
    assert!((floats[&212] - 1.0).abs() < 1e-5);

    // Soft-domain retry on normalize(0, 0, 0) yields finite zeros rather than NaN.
    let norm_zero = vec![
        FloatWord::literal(0.0),
        FloatWord::literal(0.0),
        FloatWord::literal(0.0),
        FloatWord::operator_word(three_d::OP_VBUILD3),
        FloatWord::operator_word(three_d::OP_VNORM),
    ];
    apply_vector_expression(220, 3, &norm_zero, &mut floats);
    assert!(floats[&220].is_finite() && floats[&221].is_finite() && floats[&222].is_finite());
}

#[test]
fn three_d_primitives_build_all_23_shapes() {
    use rc_player_gpui::three_d::primitives::build_primitive;
    use rc_player_gpui::wire::three_d;

    let cases: Vec<(i32, f32, i32, Vec<Vec<f32>>)> = vec![
        (
            three_d::PRIM_SPHERE,
            12.0,
            three_d::FLAG_UV_MASK,
            vec![vec![1.0, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_CYLINDER,
            12.0,
            0,
            vec![vec![0.5, 0.0, -1.0, 0.0, 0.0, 1.0, 0.0]],
        ),
        (
            three_d::PRIM_CONE,
            12.0,
            0,
            vec![vec![0.5, 1.0, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_CUBE,
            0.0,
            three_d::FLAG_UV_MASK,
            vec![vec![1.0, 1.0, 1.0, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_ROUNDED_CUBE,
            3.0,
            0,
            vec![vec![1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.2]],
        ),
        (
            three_d::PRIM_SPHERICAL_SECTOR,
            12.0,
            0,
            vec![vec![1.0, 1.0, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_SPHERICAL_DOME,
            12.0,
            0,
            vec![vec![1.0, 1.0, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_TUBE,
            8.0,
            0,
            vec![vec![0.1, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0]],
        ),
        (
            three_d::PRIM_CAP_TUBE,
            8.0,
            0,
            vec![vec![0.1, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0]],
        ),
        (
            three_d::PRIM_PROFILE_TUBE,
            8.0,
            three_d::FLAG_TUBE_CAP,
            vec![vec![2.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.2, 0.1]],
        ),
        (
            three_d::PRIM_TORUS,
            16.0,
            three_d::FLAG_UV_MASK,
            vec![vec![1.0, 0.3, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_PLANE,
            0.0,
            three_d::FLAG_UV_MASK,
            vec![vec![2.0, 2.0, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_EXTRUDE_CIRCLE,
            12.0,
            0,
            vec![vec![0.5, 0.4, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_EXTRUDE_SECTOR,
            8.0,
            0,
            vec![vec![0.5, 0.0, 1.5, 0.4, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_EXTRUDE_SEGMENT,
            8.0,
            0,
            vec![vec![0.5, 0.0, 1.5, 0.4, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_EXTRUDE_ARC,
            8.0,
            0,
            vec![vec![0.3, 0.6, 0.0, 1.5, 0.4, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_EXTRUDE_ROUNDED_RECT,
            4.0,
            0,
            vec![vec![1.0, 0.8, 0.2, 0.3, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_EXTRUDE_SQUIRCLE,
            16.0,
            0,
            vec![vec![0.6, 4.0, 0.3, 0.0, 0.0, 0.0]],
        ),
        (
            three_d::PRIM_EXTRUDE_PATH,
            0.0,
            0,
            vec![vec![
                0.4, 0.0, 0.0, 0.0, 0.05, 1.0, 4.0, -0.5, -0.5, 0.5, -0.5, 0.5, 0.5, -0.5, 0.5,
            ]],
        ),
        (
            three_d::PRIM_LATHE,
            12.0,
            0,
            vec![vec![0.0, 0.0, 0.0], vec![0.2, -0.5, 0.5, 0.0, 0.2, 0.5]],
        ),
        (
            three_d::PRIM_SWEEP,
            0.0,
            0,
            vec![
                vec![1.0, 1.0, 1.0],
                vec![-0.2, -0.2, 0.2, -0.2, 0.2, 0.2, -0.2, 0.2],
                vec![0.0, -0.5, 0.0, 0.0, 0.5, 0.0],
            ],
        ),
        (three_d::PRIM_HELIX, 8.0, 0, vec![vec![0.5, 0.1, 0.4, 2.0]]),
        (three_d::PRIM_ICOSPHERE, 1.0, 0, vec![vec![1.0]]),
    ];

    for (ty, seg, flags, channels) in cases {
        let mesh = build_primitive(ty, seg, flags, &channels)
            .unwrap_or_else(|| panic!("primitive type {ty} failed to build"));
        assert!(mesh.triangle_count() > 0, "primitive {ty} had 0 triangles");
        assert_eq!(mesh.verts.len(), mesh.normals.len());
        let max_v = mesh.vertex_count() as i32;
        for &idx in &mesh.indices {
            assert!(
                idx >= 0 && idx < max_v,
                "primitive {ty} index {idx} out of 0..{max_v}"
            );
        }
    }
}

#[test]
fn three_d_mesh_expression_generates_height_field() {
    use rc_player_gpui::three_d::mesh_expr::generate_mesh_expression;
    use rc_player_gpui::wire::{float_op, three_d};
    use std::collections::HashMap;

    // y = sin(VAR1) * cos(VAR2) on [-2, 2] x [-2, 2] with 8x8 grid
    let expr = vec![
        FloatWord::operator_word(float_op::VAR1),
        FloatWord::operator_word(float_op::SIN),
        FloatWord::operator_word(float_op::VAR2),
        FloatWord::operator_word(float_op::COS),
        FloatWord::operator_word(float_op::MUL),
    ];
    let mesh = generate_mesh_expression(
        three_d::SURFACE_HEIGHT_FIELD,
        0,
        &[-2.0, 2.0, 8.0, -2.0, 2.0, 8.0, -1.0, 1.0],
        &[expr],
        &[],
        &[],
        &HashMap::new(),
        &HashMap::new(),
    )
    .expect("generate height field");
    assert_eq!(mesh.vertex_count(), 64);
    assert_eq!(mesh.triangle_count(), 7 * 7 * 2);
    assert!(mesh.uv.is_some());
}

#[test]
fn three_d_depth_occlusion_wireframe_and_texture() {
    use rc_player_gpui::three_d::primitives::build_primitive;
    use rc_player_gpui::three_d::{Rc3DEngine, Rc3DOrbit, Rc3DTexture};
    use rc_player_gpui::wire::three_d;
    use std::sync::Arc;

    let mut engine = Rc3DEngine::new();
    engine.begin_pass(128, 128, Rc3DOrbit::default(), false);
    engine.set_camera(
        three_d::PROJECTION_PERSPECTIVE,
        &[0.9, 1.0, 0.1, 50.0],
        &[0.0, 0.0, 4.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0],
    );

    let plane = Arc::new(
        build_primitive(
            three_d::PRIM_PLANE,
            0.0,
            three_d::FLAG_UV_MASK,
            &[vec![2.0, 2.0, 0.0, 0.0, 0.0]],
        )
        .unwrap(),
    );
    engine.define_mesh(1, plane);

    // Draw red plane in FRONT (z = +0.5), then blue plane BEHIND (z = -0.5).
    // The depth buffer must keep the center pixel red.
    engine.matrix_op(three_d::M3_IDENTITY, &[]);
    engine.matrix_op(three_d::M3_TRANSLATE, &[0.0, 0.0, 0.5]);
    engine.set_base_color(0xffff_0000);
    engine.draw_mesh(1, three_d::MODE_SOFTWARE_FLAT);

    engine.matrix_op(three_d::M3_IDENTITY, &[]);
    engine.matrix_op(three_d::M3_TRANSLATE, &[0.0, 0.0, -0.5]);
    engine.set_base_color(0xff00_00ff);
    engine.draw_mesh(1, three_d::MODE_SOFTWARE_FLAT);

    let center = engine.color_buffer()[64 * 128 + 64]; // BGRA
    assert!(
        center[2] > 180 && center[0] == 0,
        "expected front red pixel, got BGRA {center:?}"
    );

    // Wireframe draw writes visible edge pixels after clear_depth.
    engine.clear_depth();
    engine.matrix_op(three_d::M3_IDENTITY, &[]);
    engine.set_base_color(0xff00_ff00);
    engine.draw_mesh(1, three_d::MODE_SOFTWARE_FLAT | three_d::MODE_WIREFRAME);
    let green_pixels = engine
        .color_buffer()
        .iter()
        .filter(|px| px[3] == 255 && px[1] > 200)
        .count();
    assert!(
        green_pixels > 50,
        "expected wireframe edges, got {green_pixels} pixels"
    );

    // Textured plane with transparent cutout leaves center transparent.
    engine.clear_depth();
    let tex = Arc::new(Rc3DTexture {
        width: 2,
        height: 2,
        pixels_argb: vec![0xff00_ff00, 0x0000_0000, 0xff00_ff00, 0xff00_ff00],
    });
    engine.set_texture(Some(tex));
    engine.set_base_color(0xffff_ffff);
    let comp = engine.draw_mesh_to_composite(1, three_d::MODE_SOFTWARE_FLAT);
    assert!(
        comp.is_some(),
        "textured plane should emit a non-empty GPUI composite"
    );
}

#[test]
fn all_manifest_implemented_opcodes_are_named_and_covered() {
    let manifest_path = Path::new("../../rc-player/protocol/src/main/rc-operations.manifest");
    if !manifest_path.is_file() {
        return;
    }
    let text = std::fs::read_to_string(manifest_path).expect("read rc-operations.manifest");
    let mut implemented_count = 0usize;
    let mut missing = Vec::new();
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let cols: Vec<&str> = trimmed.split('|').collect();
        if cols.len() < 4 || cols[3] != "implemented" {
            continue;
        }
        let op: u8 = cols[0].parse().expect("valid opcode number");
        implemented_count += 1;
        let stable = rc_player_gpui::wire::opcode::stable_name(op);
        let cls = rc_player_gpui::wire::opcode::androidx_class_name(op);
        if stable == "Unknown" || cls == "Unknown" {
            missing.push(format!("{op} ({})", cols[1]));
        }
        if let Some(&expected_cls) = cols.get(4)
            && expected_cls != "-"
            && cls != expected_cls
        {
            missing.push(format!(
                "{op} ({}): expected androidx_class_name={expected_cls:?}, got {cls:?}",
                cols[1]
            ));
        }
    }
    assert!(
        implemented_count >= 165,
        "expected >= 165 implemented opcodes in manifest, got {implemented_count}"
    );
    assert!(
        missing.is_empty(),
        "manifest implemented opcodes mismatch in wire.rs: {missing:#?}"
    );
}

#[test]
fn decodes_all_official_conformance_golds_with_zero_unsupported_ops() {
    use base64::Engine as _;

    let gold_dir = Path::new(
        "../../../rc-players-conformance-spec/third_party/rc-conformance-spec/compose/remote/specification/conformance/gold",
    );
    if !gold_dir.is_dir() {
        return;
    }
    let mut files = Vec::new();
    fn walk(dir: &Path, out: &mut Vec<std::path::PathBuf>) {
        if let Ok(rd) = std::fs::read_dir(dir) {
            for entry in rd.flatten() {
                let p = entry.path();
                if p.is_dir() {
                    walk(&p, out);
                } else if p.to_str().is_some_and(|s| s.ends_with(".gold.json")) {
                    out.push(p);
                }
            }
        }
    }
    walk(gold_dir, &mut files);
    files.sort();
    assert!(
        files.len() >= 300,
        "expected full conformance corpus (>= 300 golds), got {}",
        files.len()
    );

    let mut decode_errors = Vec::new();
    let mut unsupported = Vec::new();
    for path in &files {
        let raw = std::fs::read_to_string(path).unwrap();
        let val: serde_json::Value = serde_json::from_str(&raw).unwrap();
        let b64 = val["document_base64"].as_str().unwrap();
        let bytes = base64::engine::general_purpose::STANDARD
            .decode(b64.trim())
            .unwrap();
        match decode_document(&bytes) {
            Ok(doc) => {
                if !doc.unsupported_ops.is_empty() {
                    let ops: Vec<String> = doc
                        .unsupported_ops
                        .iter()
                        .map(|u| format!("{}({})", u.opcode, u.name))
                        .collect();
                    unsupported.push(format!("{}: {:?}", path.display(), ops));
                }
            }
            Err(err) => {
                decode_errors.push(format!("{}: {err}", path.display()));
            }
        }
    }
    assert!(
        decode_errors.is_empty(),
        "conformance golds failed to decode ({}/{}): {:#?}",
        decode_errors.len(),
        files.len(),
        &decode_errors[..decode_errors.len().min(20)]
    );
    assert!(
        unsupported.is_empty(),
        "conformance golds had unsupported ops ({}/{}): {:#?}",
        unsupported.len(),
        files.len(),
        &unsupported[..unsupported.len().min(20)]
    );
}

#[test]
fn moving_system_vars_detected_in_direct_draw_operands() {
    use rc_player_gpui::wire::{opcode, system_var};

    // Build a minimal legacy header (major, minor, patch, width, height, capabilities: i64) +
    // DRAW_CIRCLE referencing ANIMATION_TIME directly (not inside FloatExpression).
    let mut buf = Vec::new();
    buf.push(opcode::HEADER);
    buf.extend_from_slice(&1i32.to_be_bytes()); // major
    buf.extend_from_slice(&0i32.to_be_bytes()); // minor
    buf.extend_from_slice(&0i32.to_be_bytes()); // patch
    buf.extend_from_slice(&200i32.to_be_bytes()); // width
    buf.extend_from_slice(&200i32.to_be_bytes()); // height
    buf.extend_from_slice(&0i64.to_be_bytes()); // capabilities

    buf.push(opcode::DRAW_CIRCLE);
    buf.extend_from_slice(&100.0f32.to_bits().to_be_bytes());
    buf.extend_from_slice(&100.0f32.to_bits().to_be_bytes());
    buf.extend_from_slice(
        &FloatWord::reference(system_var::ANIMATION_TIME)
            .0
            .to_be_bytes(),
    );

    let doc = decode_document(&buf).expect("decode doc with direct ANIMATION_TIME draw operand");
    assert!(
        doc.uses_moving_system_vars,
        "direct FloatWord reference to ANIMATION_TIME in DRAW_CIRCLE must set uses_moving_system_vars"
    );
}

#[test]
fn draw_bitmap_scaled_maps_source_subrect_into_image_bounds() {
    use gpui::{Bounds, point, px, size};
    use rc_player_gpui::canvas::compute_scaled_image_bounds;
    use rc_player_gpui::wire::bitmap_scale;

    let dst = Bounds {
        origin: point(px(10.0), px(20.0)),
        size: size(px(100.0), px(100.0)),
    };
    // Crop source tile [20..70, 10..60] (50x50) out of a 100x100 atlas into a 100x100 dst (2x scale).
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
    // Full 100x100 atlas maps to 200x200 at origin (10 - 20*2, 20 - 10*2) = (-30, 0).
    assert!((f32::from(image_bounds.origin.x) - (-30.0)).abs() < 1e-3);
    assert!((f32::from(image_bounds.origin.y) - 0.0).abs() < 1e-3);
    assert!((f32::from(image_bounds.size.width) - 200.0).abs() < 1e-3);
    assert!((f32::from(image_bounds.size.height) - 200.0).abs() < 1e-3);
}

#[test]
fn scroll_modifier_publishes_offset_back_to_bound_float_variable() {
    use rc_player_gpui::model::RcDocument;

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
fn multi_child_wrapping_box_measures_to_max_child_extents_and_component_values_end_to_end() {
    use base64::Engine as _;
    use rc_player_gpui::conformance::{
        ConformanceJob, FrameRequest, HeadlessConformanceRunner, ValueRequests,
    };
    use rc_player_gpui::wire::{dim_type, opcode};

    // Encode a real Remote Compose binary document with:
    //   Root(-2) -> Wrapping Box(-3, no width/height) containing two overlay children:
    //     Child A(-4): 120x40
    //     Child B(-5): 60x90
    // Expected wrapping Box(-3) size: (max(120, 60), max(40, 90)) = (120, 90).
    // Plus a nested padded container (-6, pad left=15, top=25) -> child (-7, 30x20) with
    // ComponentValue bindings for POS_X (100), POS_Y (101), POS_ROOT_X (102), POS_ROOT_Y (103).
    let mut b = Vec::new();
    // Legacy header v1.1.0, 300x300
    b.push(opcode::HEADER);
    b.extend_from_slice(&1i32.to_be_bytes());
    b.extend_from_slice(&1i32.to_be_bytes());
    b.extend_from_slice(&0i32.to_be_bytes());
    b.extend_from_slice(&300i32.to_be_bytes());
    b.extend_from_slice(&300i32.to_be_bytes());
    b.extend_from_slice(&0i64.to_be_bytes());

    let push_box = |buf: &mut Vec<u8>, id: i32| {
        buf.push(opcode::LAYOUT_BOX);
        buf.extend_from_slice(&id.to_be_bytes());
        buf.extend_from_slice(&(-1i32).to_be_bytes());
        buf.extend_from_slice(&1i32.to_be_bytes());
        buf.extend_from_slice(&4i32.to_be_bytes());
    };
    let push_w = |buf: &mut Vec<u8>, w: f32| {
        buf.push(opcode::MODIFIER_WIDTH);
        buf.extend_from_slice(&dim_type::EXACT.to_be_bytes());
        buf.extend_from_slice(&w.to_be_bytes());
    };
    let push_h = |buf: &mut Vec<u8>, h: f32| {
        buf.push(opcode::MODIFIER_HEIGHT);
        buf.extend_from_slice(&dim_type::EXACT.to_be_bytes());
        buf.extend_from_slice(&h.to_be_bytes());
    };

    // Root(-2)
    b.push(opcode::LAYOUT_ROOT);
    b.extend_from_slice(&(-2i32).to_be_bytes());
    // Wrapping Box(-3)
    push_box(&mut b, -3);
    push_box(&mut b, -4);
    push_w(&mut b, 120.0);
    push_h(&mut b, 40.0);
    b.push(opcode::CONTAINER_END);
    push_box(&mut b, -5);
    push_w(&mut b, 60.0);
    push_h(&mut b, 90.0);
    b.push(opcode::CONTAINER_END);
    b.push(opcode::CONTAINER_END); // end Box(-3)

    // Padded Box(-6, pad left=15, top=25) -> Box(-7, 30x20) with ComponentValues
    push_box(&mut b, -6);
    b.push(opcode::MODIFIER_PADDING);
    b.extend_from_slice(&15.0f32.to_be_bytes());
    b.extend_from_slice(&25.0f32.to_be_bytes());
    b.extend_from_slice(&0.0f32.to_be_bytes());
    b.extend_from_slice(&0.0f32.to_be_bytes());
    push_box(&mut b, -7);
    push_w(&mut b, 30.0);
    push_h(&mut b, 20.0);
    for (cv_type, vid) in [(2i32, 100i32), (3, 101), (4, 102), (5, 103)] {
        b.push(opcode::COMPONENT_VALUE);
        b.extend_from_slice(&cv_type.to_be_bytes());
        b.extend_from_slice(&(-7i32).to_be_bytes());
        b.extend_from_slice(&vid.to_be_bytes());
    }
    b.push(opcode::CONTAINER_END); // end Box(-7)
    b.push(opcode::CONTAINER_END); // end Box(-6)
    b.push(opcode::CONTAINER_END); // end Root(-2)

    let doc_b64 = base64::engine::general_purpose::STANDARD.encode(&b);
    let tmp = std::env::temp_dir().join("rc_gpui_codex_regressions");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: doc_b64,
        output: tmp.to_string_lossy().into_owned(),
        font_path: None,
        text_metrics: Some("ahem".to_string()),
        density: 1.0,
        animations_enabled: false,
        values: ValueRequests {
            floats: vec![
                "100".to_string(),
                "101".to_string(),
                "102".to_string(),
                "103".to_string(),
            ],
            ..Default::default()
        },
        frames: vec![FrameRequest {
            id: "initial".to_string(),
            width: 300,
            height: 300,
            time: 0.0,
            wall_clock: None,
            theme: None,
            reset_doc: false,
            capture_raster: false,
            repaint: true,
            paint_frames: Some(2),
            animations_enabled: Some(false),
            new_steps: Vec::new(),
        }],
    };
    let res = runner.execute_job(&job);
    let frame = &res["frames"][0];
    let tree = frame["tree"].as_array().expect("tree array");
    let find_node = |id: i64| {
        tree.iter()
            .find(|n| n["id"].as_i64() == Some(id))
            .unwrap_or_else(|| panic!("missing node {id} in {tree:?}"))
    };
    // Codex 4745919639: multi-child wrapping Box(-3) must size to (max(120,60), max(40,90)) = (120, 90).
    let wrap_box = find_node(-3);
    assert!(
        (wrap_box["width"].as_f64().unwrap() - 120.0).abs() < 0.5,
        "wrapping Box(-3) width must be 120, got {wrap_box:?}"
    );
    assert!(
        (wrap_box["height"].as_f64().unwrap() - 90.0).abs() < 0.5,
        "wrapping Box(-3) height must be 90, got {wrap_box:?}"
    );

    // Codex 4745919664: ComponentValue POS_X/Y (local) vs POS_ROOT_X/Y (root) in nested padded Box(-6).
    let floats = &frame["values"]["floats"];
    let local_x = floats["100"].as_f64().unwrap();
    let local_y = floats["101"].as_f64().unwrap();
    let root_x = floats["102"].as_f64().unwrap();
    let root_y = floats["103"].as_f64().unwrap();
    assert!(
        (local_x - 0.0).abs() < 0.5 && (local_y - 0.0).abs() < 0.5,
        "ComponentValue POS_X/POS_Y inside padded Box(-6) must be local (0, 0), got ({local_x}, {local_y})"
    );
    assert!(
        (root_x - 15.0).abs() < 0.5 && (root_y - 115.0).abs() < 0.5,
        "ComponentValue POS_ROOT_X/POS_ROOT_Y must be root (15, 90+25=115), got ({root_x}, {root_y})"
    );
}
