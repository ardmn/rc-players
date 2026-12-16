use std::path::Path;

use base64::Engine as _;
use rc_player_core::decoder::decode_document;
use rc_player_core::wire::{dim_type, opcode};
use rc_player_gpui_conformance::conformance::{
    ConformanceJob, FrameRequest, HeadlessConformanceRunner, ValueRequests,
};

#[test]
fn decodes_all_official_conformance_golds_with_zero_unsupported_ops() {
    let gold_dir = Path::new(env!("CARGO_MANIFEST_DIR")).join(
        "../../../../rc-players-conformance-spec/third_party/rc-conformance-spec/compose/remote/specification/conformance/gold",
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
    walk(&gold_dir, &mut files);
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
fn multi_child_wrapping_box_measures_to_max_child_extents_and_component_values_end_to_end() {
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
    let wrap_box = find_node(-3);
    assert!(
        (wrap_box["width"].as_f64().unwrap() - 120.0).abs() < 0.5,
        "wrapping Box(-3) width must be 120, got {wrap_box:?}"
    );
    assert!(
        (wrap_box["height"].as_f64().unwrap() - 90.0).abs() < 0.5,
        "wrapping Box(-3) height must be 90, got {wrap_box:?}"
    );

    let floats = &frame["values"]["floats"];
    let local_x = floats["100"].as_f64().unwrap();
    let local_y = floats["101"].as_f64().unwrap();
    let root_x = floats["102"].as_f64().unwrap();
    let root_y = floats["103"].as_f64().unwrap();
    assert!(
        (local_x - 0.0).abs() < 0.5 && (local_y - 0.0).abs() < 0.5,
        "ComponentValue POS_X/POS_Y inside padded Box(-6) must be local (0, 0), got ({local_x}, {local_y})"
    );
    // `RootLayoutComponent` measures every root child at (0, 0): sibling roots overlay, they do
    // not stack, so Box(-6) starts at the origin and only its padding offsets Box(-7).
    assert!(
        (root_x - 15.0).abs() < 0.5 && (root_y - 25.0).abs() < 0.5,
        "ComponentValue POS_ROOT_X/POS_ROOT_Y must be root (15, 25), got ({root_x}, {root_y})"
    );
}
