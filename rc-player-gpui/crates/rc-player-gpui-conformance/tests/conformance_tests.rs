use std::io::Write;
use std::path::Path;
use std::process::{Command, Stdio};

use base64::Engine as _;
use rc_player_core::decoder::decode_document;
use rc_player_core::wire::{dim_type, opcode};
use serde_json::json;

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
    let viewport_side = 300i32;
    b.push(opcode::HEADER);
    b.extend_from_slice(&1i32.to_be_bytes());
    b.extend_from_slice(&1i32.to_be_bytes());
    b.extend_from_slice(&0i32.to_be_bytes());
    b.extend_from_slice(&viewport_side.to_be_bytes());
    b.extend_from_slice(&viewport_side.to_be_bytes());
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

    let job = json!({
        "document": base64::engine::general_purpose::STANDARD.encode(&b),
        "output": std::env::temp_dir(),
        "textMetrics": "ahem",
        "animationsEnabled": false,
        "values": { "floats": ["100", "101", "102", "103"] },
        "frames": [{
            "id": "initial", "width": viewport_side, "height": viewport_side,
            "capture_raster": false, "paint_frames": 2,
        }],
    });
    // The worker initializes GPUI on its main thread, including on macOS.
    let mut worker = Command::new(env!("CARGO_BIN_EXE_rc-player-gpui-conformance"))
        .arg("--conformance-daemon")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("start the conformance worker");
    writeln!(worker.stdin.take().expect("worker stdin"), "{job}").expect("send a conformance job");
    let output = worker
        .wait_with_output()
        .expect("read the conformance result");
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let res: serde_json::Value =
        serde_json::from_slice(&output.stdout).expect("conformance result");
    let frame = &res["frames"][0];
    let tree = frame["tree"]
        .as_array()
        .unwrap_or_else(|| panic!("conformance frame has no tree: {res}"));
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
    assert!(
        (root_x - 15.0).abs() < 0.5 && (root_y - 115.0).abs() < 0.5,
        "ComponentValue POS_ROOT_X/POS_ROOT_Y must be root (15, 90+25=115), got ({root_x}, {root_y})"
    );
}
