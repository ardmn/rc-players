use std::path::Path;

use base64::Engine as _;
use rc_player_core::decoder::decode_document;
use rc_player_core::wire::{dim_type, opcode};
use rc_player_gpui_conformance::conformance::{
    ConformanceJob, FrameRequest, HeadlessConformanceRunner, InputStep, ValueRequests,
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

/// A `DENSITY_BEHAVIOR_DP` document lays out in device pixels: AndroidX multiplies its sizes,
/// padding and offsets by the density, so the tree and `ComponentValue`s report pixels, while the
/// raster keeps the requested pixel size.
#[test]
fn dp_document_reports_device_pixels_at_the_playback_density() {
    let mut b = Vec::new();
    b.push(opcode::HEADER);
    b.extend_from_slice(&(rc_player_core::wire::HEADER_MAGIC | 1).to_be_bytes());
    b.extend_from_slice(&1i32.to_be_bytes());
    b.extend_from_slice(&0i32.to_be_bytes());
    b.extend_from_slice(&1i32.to_be_bytes()); // one property
    b.extend_from_slice(&rc_player_core::wire::header_key::DENSITY_BEHAVIOR.to_be_bytes());
    b.extend_from_slice(&4u16.to_be_bytes());
    b.extend_from_slice(&rc_player_core::wire::density_behavior::DP.to_be_bytes());

    let push_box = |buf: &mut Vec<u8>, id: i32| {
        buf.push(opcode::LAYOUT_BOX);
        buf.extend_from_slice(&id.to_be_bytes());
        buf.extend_from_slice(&(-1i32).to_be_bytes());
        buf.extend_from_slice(&1i32.to_be_bytes());
        buf.extend_from_slice(&4i32.to_be_bytes());
    };
    let push_dim = |buf: &mut Vec<u8>, op: u8, v: f32| {
        buf.push(op);
        buf.extend_from_slice(&dim_type::EXACT.to_be_bytes());
        buf.extend_from_slice(&v.to_be_bytes());
    };
    let push_floats = |buf: &mut Vec<u8>, op: u8, vs: &[f32]| {
        buf.push(op);
        for v in vs {
            buf.extend_from_slice(&v.to_be_bytes());
        }
    };

    b.push(opcode::LAYOUT_ROOT);
    b.extend_from_slice(&(-2i32).to_be_bytes());
    // Box(-3): padding (10, 5) dp -> Box(-4): offset (3, 4) dp, 30x20 dp.
    push_box(&mut b, -3);
    push_floats(&mut b, opcode::MODIFIER_PADDING, &[10.0, 5.0, 0.0, 0.0]);
    push_box(&mut b, -4);
    push_floats(&mut b, opcode::MODIFIER_OFFSET, &[3.0, 4.0]);
    push_dim(&mut b, opcode::MODIFIER_WIDTH, 30.0);
    push_dim(&mut b, opcode::MODIFIER_HEIGHT, 20.0);
    for (cv_type, vid) in [(0i32, 100i32), (4, 102), (5, 103)] {
        b.push(opcode::COMPONENT_VALUE);
        b.extend_from_slice(&cv_type.to_be_bytes());
        b.extend_from_slice(&(-4i32).to_be_bytes());
        b.extend_from_slice(&vid.to_be_bytes());
    }
    b.push(opcode::CONTAINER_END); // end Box(-4)
    b.push(opcode::CONTAINER_END); // end Box(-3)
    b.push(opcode::CONTAINER_END); // end Root(-2)

    let tmp = std::env::temp_dir().join("rc_gpui_dp_density");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: base64::engine::general_purpose::STANDARD.encode(&b),
        output: tmp.to_string_lossy().into_owned(),
        font_path: None,
        text_metrics: Some("ahem".to_string()),
        density: 2.0,
        animations_enabled: false,
        values: ValueRequests {
            floats: vec!["100".to_string(), "102".to_string(), "103".to_string()],
            ..Default::default()
        },
        frames: vec![FrameRequest {
            id: "dp".to_string(),
            width: 300,
            height: 200,
            time: 0.0,
            wall_clock: None,
            theme: None,
            reset_doc: false,
            capture_raster: true,
            repaint: true,
            paint_frames: Some(2),
            animations_enabled: Some(false),
            new_steps: Vec::new(),
        }],
    };
    let res = runner.execute_job(&job);
    let frame = &res["frames"][0];
    let tree = frame["tree"].as_array().expect("tree array");
    let node = |id: i64| {
        tree.iter()
            .find(|n| n["id"].as_i64() == Some(id))
            .unwrap_or_else(|| panic!("missing node {id} in {tree:?}"))
    };
    let close = |v: &serde_json::Value, want: f64| (v.as_f64().unwrap() - want).abs() < 0.5;
    let root = node(-2);
    assert!(
        close(&root["width"], 300.0) && close(&root["height"], 200.0),
        "root must span the 300x200 px viewport, got {root:?}"
    );
    let outer = node(-3);
    assert!(
        close(&outer["width"], 80.0) && close(&outer["height"], 50.0),
        "padded Box(-3) must be (30 + 10) x (20 + 5) dp = 80x50 px, got {outer:?}"
    );
    let inner = node(-4);
    assert!(
        close(&inner["width"], 60.0) && close(&inner["height"], 40.0),
        "Box(-4) must be 30x20 dp = 60x40 px, got {inner:?}"
    );
    let floats = &frame["values"]["floats"];
    assert!(
        close(&floats["100"], 60.0),
        "ComponentValue WIDTH must be 60 px, got {floats:?}"
    );
    assert!(
        close(&floats["102"], 20.0) && close(&floats["103"], 10.0),
        "ComponentValue POS_ROOT must be the padding (20, 10) px, got {floats:?}"
    );
    let png = image::open(tmp.join("dp.png")).expect("raster").to_rgba8();
    assert_eq!(png.dimensions(), (300, 200), "raster keeps the pixel size");
}

/// `ScrollModifierOperation.layout`: a measure version 5 scroll modifier whose `max` and
/// `notchMax` are variables receives the scroll range and the content dimension.
#[test]
fn scroll_modifier_publishes_its_range_and_content_dimension() {
    use rc_player_core::wire::FloatWord;

    let mut b = Vec::new();
    b.push(opcode::HEADER);
    b.extend_from_slice(&(rc_player_core::wire::HEADER_MAGIC | 1).to_be_bytes());
    b.extend_from_slice(&1i32.to_be_bytes());
    b.extend_from_slice(&0i32.to_be_bytes());
    b.extend_from_slice(&0i32.to_be_bytes()); // no properties

    let push_box = |buf: &mut Vec<u8>, id: i32| {
        buf.push(opcode::LAYOUT_BOX);
        buf.extend_from_slice(&id.to_be_bytes());
        buf.extend_from_slice(&(-1i32).to_be_bytes());
        buf.extend_from_slice(&1i32.to_be_bytes());
        buf.extend_from_slice(&4i32.to_be_bytes());
    };
    let push_dim = |buf: &mut Vec<u8>, op: u8, v: f32| {
        buf.push(op);
        buf.extend_from_slice(&dim_type::EXACT.to_be_bytes());
        buf.extend_from_slice(&v.to_be_bytes());
    };

    b.push(opcode::LAYOUT_ROOT);
    b.extend_from_slice(&(-2i32).to_be_bytes());
    // Box(-3): 100x60, vertical scroll publishing max -> 100, content -> 101.
    push_box(&mut b, -3);
    push_dim(&mut b, opcode::MODIFIER_WIDTH, 100.0);
    push_dim(&mut b, opcode::MODIFIER_HEIGHT, 60.0);
    b.push(opcode::MODIFIER_SCROLL);
    b.extend_from_slice(&0i32.to_be_bytes());
    b.extend_from_slice(&0.0f32.to_be_bytes());
    b.extend_from_slice(&FloatWord::reference(100).0.to_be_bytes());
    b.extend_from_slice(&FloatWord::reference(101).0.to_be_bytes());
    // Box(-4): 100x150 content.
    push_box(&mut b, -4);
    push_dim(&mut b, opcode::MODIFIER_WIDTH, 100.0);
    push_dim(&mut b, opcode::MODIFIER_HEIGHT, 150.0);
    b.push(opcode::CONTAINER_END); // end Box(-4)
    b.push(opcode::CONTAINER_END); // end Box(-3)
    b.push(opcode::CONTAINER_END); // end Root(-2)

    let tmp = std::env::temp_dir().join("rc_gpui_scroll_dimensions");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: base64::engine::general_purpose::STANDARD.encode(&b),
        output: tmp.to_string_lossy().into_owned(),
        font_path: None,
        text_metrics: Some("ahem".to_string()),
        density: 1.0,
        animations_enabled: false,
        values: ValueRequests {
            floats: vec!["100".to_string(), "101".to_string()],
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
    let floats = &res["frames"][0]["values"]["floats"];
    assert_eq!(floats["100"].as_f64(), Some(90.0), "scroll max in {floats}");
    assert_eq!(
        floats["101"].as_f64(),
        Some(150.0),
        "content height in {floats}"
    );
}

/// `StateLayout.layoutPreviousTreeCompositional`: while a transition runs, every slot of a shared
/// element the previous pane holds is laid out at the active element's box, including the slot in
/// a third pane that is neither the old nor the new state. The document is the corpus's
/// `animation_state_3_states` (AndroidX, Apache 2.0): Start (-9) -> Center (-12) -> End (-15), one
/// animation id, switched from Start to Center by a click.
#[test]
fn a_shared_element_in_an_untouched_pane_takes_the_active_box_during_a_transition() {
    const DOCUMENT: &[&str] = &[
        "AASMAAEAAAABAAAAAAAAAAQABQAEAAABLAAGAAQAAADIDAkAHAAAABhhbmltYXRpb25fc3RhdGVfM19zdGF0ZXMA",
        "DgAEAAACAYwAAAAqAAAAAMj////+zP////3/////AAAAAQAAAAQAAAAAEAAAAAE/gAAAQwAAAAE/gAAANwAAAAAA",
        "AAAAAAAAAAAAAAA98PDxPiSkpT5s7O0/gAAAAAAAAMn////82f////v/////AAAAAAAAAAAAAAAqEAAAAAE/gAAA",
        "QwAAAABC8AAANwAAAAAAAAAAAAAAAAAAAAA98PDxPmjo6T8Kios/gAAAAAAAAMn////6y/////n/////AAAAAQAA",
        "AAIAAAAAEAAAAAE/gAAAQwAAAABC8AAANwAAAAAAAAAAAAAAAAAAAAA98PDxPiSkpT5s7O0/gAAAAAAAAMn////4",
        "yv////f/////AAAAAgAAAAIQAAAAAEJwAABDAAAAAEJwAAA3AAAAAAAAAAAAAAAAAAAAAD8Tk5Q/RcXGP339/j+A",
        "AAAAAAAADgAAAGRDlgAAAAAAAUOWAAAAAAABAAAAAAAAAAHW1tbL////9v////8AAAACAAAAAgAAAAAQAAAAAT+A",
        "AABDAAAAAELwAAA3AAAAAAAAAAAAAAAAAAAAAD2goKE+pqanPjS0tT+AAAAAAAAAyf////XK////9P////8AAAAC",
        "AAAAAhAAAAAAQqAAAEMAAAAAQqAAADcAAAAAAAAAAAAAAAAAAAAAPxOTlD9FxcY/ff3+P4AAAAAAAAAOAAAAZEOW",
        "AAAAAAABQ5YAAAAAAAEAAAAAAAAAAdbW1sv////z/////wAAAAMAAAACAAAAABAAAAABP4AAAEMAAAAAQvAAADcA",
        "AAAAAAAAAAAAAAAAAAAAPv7+/z3o6Ok96OjpP4AAAAAAAADJ////8sr////x/////wAAAAIAAAACEAAAAABCcAAA",
        "QwAAAABCcAAANwAAAAAAAAAAAAAAAAAAAAA/E5OUP0XFxj99/f4/gAAAAAAAAA4AAABkQ5YAAAAAAAFDlgAAAAAA",
        "AQAAAAAAAAAB1tbW1tZmAAAAKwAAAAVzdGF0Zcr////w/////wAAAAIAAAACEAAAAABDIAAAQwAAAABCQAAANwAA",
        "AAAAAAAAAAAAAAAAAAA/E5OUP0XFxj99/f4/gAAAAAAAADvUAAAAKgAAAAHW1tbW1g==",
    ];
    let frame = |id: &str, steps: Vec<InputStep>| FrameRequest {
        id: id.to_string(),
        width: 300,
        height: 200,
        time: 0.0,
        wall_clock: None,
        theme: None,
        reset_doc: false,
        capture_raster: false,
        repaint: true,
        paint_frames: Some(if id == "initial" { 2 } else { 1 }),
        animations_enabled: None,
        new_steps: steps,
    };
    let tmp = std::env::temp_dir().join("rc_gpui_shared_third_pane");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: DOCUMENT.concat(),
        output: tmp.to_string_lossy().into_owned(),
        font_path: None,
        text_metrics: Some("ahem".to_string()),
        density: 1.0,
        animations_enabled: true,
        values: ValueRequests::default(),
        frames: vec![
            frame("initial", Vec::new()),
            frame(
                "trigger",
                vec![InputStep {
                    kind: "click".to_string(),
                    x: Some(80.0),
                    y: Some(140.0),
                    dx: None,
                    dy: None,
                    at: Some(0.0),
                }],
            ),
            frame("frame_0", Vec::new()),
        ],
    };
    let res = runner.execute_job(&job);
    let node = |frame: usize, id: i64| {
        let tree = res["frames"][frame]["tree"].as_array().expect("tree array");
        tree.iter()
            .find(|n| n["id"].as_i64() == Some(id))
            .cloned()
            .unwrap_or_else(|| panic!("missing node {id} in {tree:?}"))
    };
    let close = |v: &serde_json::Value, want: f64| (v.as_f64().unwrap() - want).abs() < 0.5;
    // The End pane's element: never shown, laid out at Center's box.
    let end = node(2, -15);
    assert!(
        close(&end["x"], 110.0)
            && close(&end["y"], 20.0)
            && close(&end["width"], 80.0)
            && close(&end["height"], 80.0)
            && end["visibility"] == "VISIBLE",
        "-15 must take the active element's box (110, 20) 80x80, got {end:?}"
    );
    // The previous pane's element still animates from where it was.
    let start = node(2, -9);
    assert!(
        close(&start["x"], 0.0) && close(&start["width"], 60.0),
        "-9 must start its transition from its own box, got {start:?}"
    );
}

/// `Paint.setStrokeCap(ROUND)`: a line's ends are rounded past its endpoints, as Android strokes
/// them. The document is the corpus's `canvas_draw_primitives` (AndroidX, Apache 2.0); its pink
/// line runs from (160, 140) to (260, 240), 6 px wide, with a round cap.
#[test]
fn a_round_capped_line_paints_past_its_endpoints() {
    const DOCUMENT: &[&str] = &[
        "AASMAAEAAAABAAAAAAAAAAIABQAEAAABLAAGAAQAAAEsyP////7N/////f////8QAAAAAX/AAABDAAAAAX/AAADJ",
        "/////M/////7KAAAAAMAAAAE/zuC9gAAAAgqQaAAAEGgAABCyAAAQsgAACgAAAADAAAABP8QuYEAAAAILkNIAABC",
        "cAAAQiAAACgAAAADAAAABP/1ngsAAAAIM0GgAABDDAAAQvAAAENwAABBgAAAQYAAACgAAAAGAAAABP/sSJkAAQAI",
        "AAAABUDAAAAAAQAHL0MgAABDDAAAQ4IAAENwAAAoAAAAAwAAAAT/i1z2AAAACDhCoAAAQ1wAAENcAABDjAAA1tbW",
        "1g==",
    ];
    let tmp = std::env::temp_dir().join("rc_gpui_round_cap");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: DOCUMENT.concat(),
        output: tmp.to_string_lossy().into_owned(),
        font_path: None,
        text_metrics: Some("ahem".to_string()),
        density: 1.0,
        animations_enabled: false,
        values: ValueRequests::default(),
        frames: vec![FrameRequest {
            id: "cap".to_string(),
            width: 300,
            height: 300,
            time: 0.0,
            wall_clock: None,
            theme: None,
            reset_doc: false,
            capture_raster: true,
            repaint: true,
            paint_frames: Some(2),
            animations_enabled: Some(false),
            new_steps: Vec::new(),
        }],
    };
    runner.execute_job(&job);
    let png = image::open(tmp.join("cap.png")).expect("raster").to_rgba8();
    let pink = image::Rgba([236, 72, 153, 255]);
    // Behind each endpoint, on the line's axis: inside the round cap, outside a butt cap.
    for (x, y) in [(158, 139), (261, 240)] {
        assert_eq!(
            *png.get_pixel(x, y),
            pink,
            "({x}, {y}) lies in the line's round cap"
        );
    }
}

/// `DrawTextOnPath` turns each glyph to the path's tangent. GPUI paints glyphs upright, so a turned
/// glyph is drawn from the outlines of the font the host registered. The document is the corpus's
/// `text_on_path_glyph_placement` (AndroidX, Apache 2.0): "XYZ" at 24 px down a vertical path from
/// (200, 20), hOffset 10 and vOffset 6, so the first glyph's baseline origin is (194, 30) and the
/// glyphs run down the page, their tops facing +x.
#[test]
fn text_on_a_vertical_path_is_turned_to_the_path() {
    let font = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../Tests/RcNativePlayerUIKitTests/Fixtures/fonts/Roboto-Regular.ttf");
    if !font.is_file() {
        return;
    }
    const DOCUMENT: &[&str] = &[
        "AASMAAEAAAABAAAAAAAAAAQABQAEAAABkAAGAAQAAAGQDAkAIAAAABx0ZXh0X29uX3BhdGhfZ2x5cGhfcGxhY2Vt",
        "ZW50AA4ABAAAAgHI/////s3////9/////xAAAAABf8AAAEMAAAABf8AAAMn////8KAAAAAUAAAAE/zi9+AAAAAgA",
        "AAABQcAAAJ8AAAAqQaAAAELIAACgAAAAKgAAAAX/gAALAAAAAAAAAABDvgAAQsgAAGYAAAArAAAAA0FCQzUAAAAr",
        "AAAAKsCAAABBQAAAnwAAACxDSAAAQaAAAKAAAAAsAAAABf+AAAsAAAAAAAAAAENIAABDvgAAZgAAAC0AAAADWFla",
        "NQAAAC0AAAAsQMAAAEEgAADW1tY=",
    ];
    let tmp = std::env::temp_dir().join("rc_gpui_text_on_path_turned");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: DOCUMENT.concat(),
        output: tmp.to_string_lossy().into_owned(),
        font_path: Some(font.to_string_lossy().into_owned()),
        text_metrics: Some("ahem".to_string()),
        density: 1.0,
        animations_enabled: false,
        values: ValueRequests::default(),
        frames: vec![FrameRequest {
            id: "turned".to_string(),
            width: 400,
            height: 400,
            time: 0.0,
            wall_clock: None,
            theme: None,
            reset_doc: false,
            capture_raster: true,
            repaint: true,
            paint_frames: Some(2),
            animations_enabled: Some(false),
            new_steps: Vec::new(),
        }],
    };
    runner.execute_job(&job);
    let png = image::open(tmp.join("turned.png"))
        .expect("raster")
        .to_rgba8();
    let ink = |xs: std::ops::Range<u32>, ys: std::ops::Range<u32>| {
        ys.flat_map(|y| xs.clone().map(move |x| (x, y)))
            .filter(|&(x, y)| png.get_pixel(x, y)[3] > 128 && png.get_pixel(x, y)[0] < 200)
            .count()
    };
    // Upright glyphs would stand on their baselines, above y = 30 for the first one.
    assert_eq!(
        ink(185..220, 0..29),
        0,
        "nothing may be drawn above the path's first glyph origin"
    );
    // Turned glyphs lie beside the path, between the baseline (x = 194) and the ascent.
    assert!(
        ink(195..215, 30..105) > 100,
        "the turned glyphs must be drawn right of the baseline, down the path"
    );
}

/// A character the registered outlines lack is drawn upright by GPUI's text system rather than
/// dropped. The document is `text_on_path_glyph_placement` with its vertical "XYZ" (3 bytes)
/// replaced by a snowman (U+2603, also 3 bytes in UTF-8), which Roboto does not have. Its baseline
/// origin is still (194, 30), so an upright glyph stands above y = 30.
#[test]
fn a_glyph_missing_from_the_outlines_is_drawn_upright_instead_of_dropped() {
    let font = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../Tests/RcNativePlayerUIKitTests/Fixtures/fonts/Roboto-Regular.ttf");
    if !font.is_file() {
        return;
    }
    const DOCUMENT: &[&str] = &[
        "AASMAAEAAAABAAAAAAAAAAQABQAEAAABkAAGAAQAAAGQDAkAIAAAABx0ZXh0X29uX3BhdGhfZ2x5cGhfcGxhY2Vt",
        "ZW50AA4ABAAAAgHI/////s3////9/////xAAAAABf8AAAEMAAAABf8AAAMn////8KAAAAAUAAAAE/zi9+AAAAAgA",
        "AAABQcAAAJ8AAAAqQaAAAELIAACgAAAAKgAAAAX/gAALAAAAAAAAAABDvgAAQsgAAGYAAAArAAAAA0FCQzUAAAAr",
        "AAAAKsCAAABBQAAAnwAAACxDSAAAQaAAAKAAAAAsAAAABf+AAAsAAAAAAAAAAENIAABDvgAAZgAAAC0AAAAD4piD",
        "NQAAAC0AAAAsQMAAAEEgAADW1tY=",
    ];
    let tmp = std::env::temp_dir().join("rc_gpui_text_on_path_missing_glyph");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: DOCUMENT.concat(),
        output: tmp.to_string_lossy().into_owned(),
        font_path: Some(font.to_string_lossy().into_owned()),
        text_metrics: Some("ahem".to_string()),
        density: 1.0,
        animations_enabled: false,
        values: ValueRequests::default(),
        frames: vec![FrameRequest {
            id: "missing".to_string(),
            width: 400,
            height: 400,
            time: 0.0,
            wall_clock: None,
            theme: None,
            reset_doc: false,
            capture_raster: true,
            repaint: true,
            paint_frames: Some(2),
            animations_enabled: Some(false),
            new_steps: Vec::new(),
        }],
    };
    runner.execute_job(&job);
    let png = image::open(tmp.join("missing.png"))
        .expect("raster")
        .to_rgba8();
    let ink = (0..40u32)
        .flat_map(|y| (180..240u32).map(move |x| (x, y)))
        .filter(|&(x, y)| png.get_pixel(x, y)[3] > 64)
        .count();
    assert!(
        ink > 10,
        "the snowman must be drawn upright above its baseline origin (194, 30), found {ink} ink pixels"
    );
}

/// `DrawTextOnCircle` glyphs are recorded in the trace like every other text operation's, so
/// `total_glyphs` and `glyph_runs` report what is drawn. The document is the corpus's
/// `text_on_circle_stream_alignment` (AndroidX, Apache 2.0): "CIRCLE" on a circle, then "OK" along
/// a path, eight glyphs in all.
#[test]
fn text_on_a_circle_is_recorded_in_the_trace() {
    const DOCUMENT: &[&str] = &[
        "AASMAAEAAAABAAAAAAAAAAQABQAEAAABkAAGAAQAAAGQDAkAIwAAAB90ZXh0X29uX2NpcmNsZV9zdHJlYW1fYWxp",
        "Z25tZW50AA4ABAAAAgHI/////s3////9/////xAAAAABf8AAAEMAAAABf8AAAMn////8z/////soAAAABQAAAAT/",
        "AAAAAAAACAAAAAFBwAAAZgAAACoAAAAGQ0lSQ0xFOQAAACpDSAAAQ0gAAEKgAAAAAAAAAAAAAAEBnwAAACtBoAAA",
        "Q7QAAKAAAAArAAAABf+AAAsAAAAAAAAAAEO+AABDtAAAZgAAACwAAAACT0s1AAAALAAAACsAAAAAQKAAANbW1tY=",
    ];
    let tmp = std::env::temp_dir().join("rc_gpui_text_on_circle_trace");
    let _ = std::fs::create_dir_all(&tmp);
    let mut runner = HeadlessConformanceRunner::new().expect("headless GPUI runner");
    let job = ConformanceJob {
        document: DOCUMENT.concat(),
        output: tmp.to_string_lossy().into_owned(),
        font_path: None,
        text_metrics: Some("ahem".to_string()),
        density: 1.0,
        animations_enabled: false,
        values: ValueRequests::default(),
        frames: vec![FrameRequest {
            id: "initial".to_string(),
            width: 400,
            height: 400,
            time: 0.0,
            wall_clock: None,
            theme: None,
            reset_doc: false,
            capture_raster: false,
            repaint: true,
            paint_frames: Some(1),
            animations_enabled: Some(false),
            new_steps: Vec::new(),
        }],
    };
    let res = runner.execute_job(&job);
    let records = &res["frames"][0]["records"];
    let runs = records["glyph_runs"].as_array().expect("glyph_runs array");
    let circle = runs
        .iter()
        .find(|r| r["text"] == "CIRCLE")
        .unwrap_or_else(|| panic!("no glyph run for the circle text in {runs:?}"));
    assert_eq!(circle["glyphCount"], 6, "{circle:?}");
    assert!(
        runs.iter()
            .any(|r| r["text"] == "OK" && r["glyphCount"] == 2),
        "the path text must still be recorded after the circle op: {runs:?}"
    );
    assert_eq!(records["total_glyphs"], 8, "{records:?}");
}
