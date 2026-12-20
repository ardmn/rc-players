use std::collections::HashMap;
use std::path::Path;

use rc_player_core::decoder::decode_document;
use rc_player_core::expr::{
    apply_text_subtext, apply_text_transform, eval_color_attr, eval_color_expr, eval_float_expr,
    eval_int_expr, format_text_from_float,
};
use rc_player_core::model::{RcColorExpr, RcNodeKind};
use rc_player_core::wire::{FloatWord, color_attr, color_expr_mode, float_op, int_op};

fn op_word(op: u32) -> FloatWord {
    FloatWord(0xff80_0000 | (FloatWord::OPERATOR_OFFSET + op))
}

fn ref_word(id: i32) -> FloatWord {
    FloatWord(0x7fc0_0000 | (id as u32 & FloatWord::REFERENCE_MASK))
}

#[test]
fn carousel_scroll_modifier_keeps_content_inside_row() {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../renders/swift-creation/carousel.rc");
    if !path.is_file() {
        return;
    }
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
fn decodes_rc3d_depth_scene_fixture_and_gates_core_only() {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../rc-player/three-d/src/jvmTest/resources/rc-fixtures/rc3d-depth-scene.rc");
    if !path.is_file() {
        return;
    }
    let bytes = std::fs::read(&path).expect("read rc3d-depth-scene.rc");

    // Opt-out (core_only) must reject draft 3D opcodes, matching AndroidX core players.
    let core_err = rc_player_core::decode_document_with_options(
        &bytes,
        rc_player_core::DecodeOptions::core_only(),
    )
    .expect_err("core_only should reject draft 3D opcodes");
    assert!(
        matches!(
            core_err,
            rc_player_core::wire::WireError::Unsupported { .. }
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
    use rc_player_core::three_d::vector_rpn::apply_vector_expression;
    use rc_player_core::wire::{float_op, three_d};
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
    use rc_player_core::three_d::primitives::build_primitive;
    use rc_player_core::wire::three_d;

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
    use rc_player_core::three_d::mesh_expr::generate_mesh_expression;
    use rc_player_core::wire::{float_op, three_d};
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
    use rc_player_core::three_d::primitives::build_primitive;
    use rc_player_core::three_d::{Rc3DEngine, Rc3DOrbit, Rc3DTexture};
    use rc_player_core::wire::three_d;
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
    let comp = engine.draw_mesh_to_bgra(1, three_d::MODE_SOFTWARE_FLAT);
    assert!(
        comp.is_some(),
        "textured plane should emit a non-empty BGRA composite"
    );
}

#[test]
fn all_manifest_implemented_opcodes_are_named_and_covered() {
    let manifest_path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../rc-player/protocol/src/main/rc-operations.manifest");
    if !manifest_path.is_file() {
        return;
    }
    let text = std::fs::read_to_string(&manifest_path).expect("read rc-operations.manifest");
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
        let stable = rc_player_core::wire::opcode::stable_name(op);
        let cls = rc_player_core::wire::opcode::androidx_class_name(op);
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
fn moving_system_vars_detected_in_direct_draw_operands() {
    use rc_player_core::wire::{opcode, system_var};

    let mut buf = Vec::new();
    buf.push(opcode::HEADER);
    buf.extend_from_slice(&1i32.to_be_bytes());
    buf.extend_from_slice(&0i32.to_be_bytes());
    buf.extend_from_slice(&0i32.to_be_bytes());
    buf.extend_from_slice(&200i32.to_be_bytes());
    buf.extend_from_slice(&200i32.to_be_bytes());
    buf.extend_from_slice(&0i64.to_be_bytes());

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
fn dp_documents_use_device_pixel_units_and_scale_dp_fields_by_the_density() {
    use rc_player_core::model::RcHeader;
    use rc_player_core::wire::density_behavior;
    use rc_player_core::{dp_unit_scale, logical_doc_size, logical_unit_scale};

    let dp = RcHeader {
        width: 200,
        height: 100,
        density_behavior: density_behavior::DP,
        ..RcHeader::default()
    };
    // One document unit is a device pixel; a dp-typed field is one logical point per dp.
    assert_eq!(logical_unit_scale(&dp, 2.0), 0.5);
    assert_eq!(dp_unit_scale(&dp, 2.0), 1.0);
    assert_eq!(logical_doc_size(&dp, 2.0), (200.0, 100.0));
    assert_eq!(logical_unit_scale(&dp, 1.0), 1.0);

    // LEGACY keeps every field in units captured at the generation density.
    let legacy = RcHeader {
        width: 200,
        height: 100,
        density_at_generation: 2.0,
        density_behavior: density_behavior::LEGACY,
        ..RcHeader::default()
    };
    assert_eq!(logical_unit_scale(&legacy, 3.0), 0.5);
    assert_eq!(dp_unit_scale(&legacy, 3.0), 0.5);
    assert_eq!(logical_doc_size(&legacy, 3.0), (100.0, 50.0));
}

/// `Component.mAnimationId`: the layout operation's `animationId`, overridden by an
/// `AnimationSpec`'s. `StateLayout` pairs shared elements across its states by it.
#[test]
fn layout_animation_ids_are_decoded_and_animation_specs_override_them() {
    use rc_player_core::model::RcAnimationSpec;
    use rc_player_core::wire::opcode;

    let mut buf = Vec::new();
    buf.push(opcode::HEADER);
    buf.extend_from_slice(&1i32.to_be_bytes());
    buf.extend_from_slice(&0i32.to_be_bytes());
    buf.extend_from_slice(&0i32.to_be_bytes());
    buf.extend_from_slice(&200i32.to_be_bytes());
    buf.extend_from_slice(&200i32.to_be_bytes());
    buf.extend_from_slice(&0i64.to_be_bytes());
    buf.push(opcode::LAYOUT_ROOT);
    buf.extend_from_slice(&(-2i32).to_be_bytes());
    for (id, anim) in [(-3i32, 900i32), (-4, -1)] {
        buf.push(opcode::LAYOUT_BOX);
        buf.extend_from_slice(&id.to_be_bytes());
        buf.extend_from_slice(&anim.to_be_bytes());
        buf.extend_from_slice(&1i32.to_be_bytes());
        buf.extend_from_slice(&4i32.to_be_bytes());
        buf.push(opcode::CONTAINER_END);
    }
    buf.push(opcode::CONTAINER_END);

    let doc = decode_document(&buf).expect("decode doc with layout animation ids");
    let ids: Vec<(i32, i32)> = doc
        .root
        .children
        .iter()
        .map(|n| (n.component_id, n.animation_id()))
        .collect();
    assert_eq!(ids, vec![(-3, 900), (-4, -1)]);

    let mut node = doc.root.children[1].clone();
    node.animation_spec = Some(RcAnimationSpec {
        animation_id: 100,
        motion_duration: FloatWord::literal(300.0),
        motion_easing_type: 1,
        visibility_duration: FloatWord::literal(300.0),
        visibility_easing_type: 1,
        enter_animation: 0,
        exit_animation: 1,
        enter_function_id: -1,
        exit_function_id: -1,
    });
    assert_eq!(node.animation_id(), 100);
}
