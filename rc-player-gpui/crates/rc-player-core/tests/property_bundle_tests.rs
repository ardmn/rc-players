//! Wire decoding and runtime evaluation tests for AndroidX alpha26
//! `PropertyBundleModifierOperation` (95) and `PropertyBundleLookupOperation` (96).

use rc_player_core::decoder::decode_document;
use rc_player_core::state::{RcFrameParams, RcRuntimeStore, RcThemeMode};
use rc_player_core::wire::{opcode, property_key};

fn frame_params() -> RcFrameParams {
    RcFrameParams {
        viewport_width: 200.0,
        viewport_height: 200.0,
        host_density: 1.0,
        host_font_scale: 1.0,
        anim_secs: 0.0,
        delta_secs: 0.0,
        wall_millis: 0,
        theme: RcThemeMode::Light,
        animations_enabled: false,
        begin_new_frame: true,
    }
}

fn write_header(buf: &mut Vec<u8>) {
    buf.push(opcode::HEADER);
    buf.extend_from_slice(&1i32.to_be_bytes()); // major
    buf.extend_from_slice(&1i32.to_be_bytes()); // minor
    buf.extend_from_slice(&0i32.to_be_bytes()); // patch
    buf.extend_from_slice(&200i32.to_be_bytes()); // width
    buf.extend_from_slice(&200i32.to_be_bytes()); // height
    buf.extend_from_slice(&0i64.to_be_bytes()); // capabilities
}

fn push_i32(buf: &mut Vec<u8>, v: i32) {
    buf.extend_from_slice(&v.to_be_bytes());
}

#[test]
fn property_bundle_decode_lookup_and_mutation() {
    let mut buf = Vec::new();
    write_header(&mut buf);

    // Root layout (componentId = 1)
    buf.push(opcode::LAYOUT_ROOT);
    push_i32(&mut buf, 1);

    // Box layout (componentId = 10, animId = -1, hPos = 0, vPos = 0)
    buf.push(opcode::LAYOUT_BOX);
    push_i32(&mut buf, 10);
    push_i32(&mut buf, -1);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 0);

    // PropertyBundleModifierOperation (version=0, bundleId=1, parentBundleId=-1, count=2)
    buf.push(opcode::MODIFIER_PROPERTY_BUNDLE);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 1);
    push_i32(&mut buf, -1);
    push_i32(&mut buf, 2);
    push_i32(&mut buf, property_key::FOCUSED);
    push_i32(&mut buf, 1);
    push_i32(&mut buf, property_key::PROPERTY_PRESSED);
    push_i32(&mut buf, 0);

    // Self lookup inside Box -> valueId=50
    buf.push(opcode::PROPERTY_BUNDLE_LOOKUP);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 50);
    push_i32(&mut buf, property_key::SELF_COMPONENT_ID);
    push_i32(&mut buf, property_key::FOCUSED);
    push_i32(&mut buf, -1);

    // LayoutContent (componentId=11) with self lookup -> resolves parent Box (10)
    buf.push(opcode::LAYOUT_CONTENT);
    push_i32(&mut buf, 11);
    buf.push(opcode::PROPERTY_BUNDLE_LOOKUP);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 51);
    push_i32(&mut buf, property_key::SELF_COMPONENT_ID);
    push_i32(&mut buf, property_key::PROPERTY_PRESSED);
    push_i32(&mut buf, 99);
    buf.push(opcode::CONTAINER_END); // end LayoutContent

    buf.push(opcode::CONTAINER_END); // end Box

    // Explicit lookup by componentId=10 for missing key -> defaultValue=77
    buf.push(opcode::PROPERTY_BUNDLE_LOOKUP);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 52);
    push_i32(&mut buf, 10);
    push_i32(&mut buf, property_key::CAN_FOCUS);
    push_i32(&mut buf, 77);

    // Explicit lookup for unknown componentId=999 -> defaultValue=88
    buf.push(opcode::PROPERTY_BUNDLE_LOOKUP);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 53);
    push_i32(&mut buf, 999);
    push_i32(&mut buf, property_key::FOCUSED);
    push_i32(&mut buf, 88);

    buf.push(opcode::CONTAINER_END); // end Root

    let doc = decode_document(&buf).expect("document with property bundle should decode");
    let mut store = RcRuntimeStore::from_doc(&doc, 0);
    store.refresh_frame(&doc, frame_params());

    assert_eq!(store.integers.get(&50).copied(), Some(1));
    assert_eq!(store.integers.get(&51).copied(), Some(0));
    assert_eq!(store.integers.get(&52).copied(), Some(77));
    assert_eq!(store.integers.get(&53).copied(), Some(88));

    // Mutate PROPERTY_PRESSED and re-evaluate frame.
    assert!(store.set_component_property(&doc, 10, property_key::PROPERTY_PRESSED, 1));
    store.refresh_frame(&doc, frame_params());
    assert_eq!(store.integers.get(&51).copied(), Some(1));
}

#[test]
fn property_bundle_rejects_bad_version_and_enforces_entry_cap() {
    let mut bad_ver = Vec::new();
    write_header(&mut bad_ver);
    bad_ver.push(opcode::MODIFIER_PROPERTY_BUNDLE);
    push_i32(&mut bad_ver, 1); // unsupported version
    push_i32(&mut bad_ver, 0);
    push_i32(&mut bad_ver, -1);
    push_i32(&mut bad_ver, 0);
    assert!(decode_document(&bad_ver).is_err());

    let mut bad_count = Vec::new();
    write_header(&mut bad_count);
    bad_count.push(opcode::MODIFIER_PROPERTY_BUNDLE);
    push_i32(&mut bad_count, 0);
    push_i32(&mut bad_count, 0);
    push_i32(&mut bad_count, -1);
    push_i32(&mut bad_count, (property_key::MAX_ENTRIES + 1) as i32);
    assert!(decode_document(&bad_count).is_err());

    // Runtime cap enforcement
    let mut empty = Vec::new();
    write_header(&mut empty);
    let doc = decode_document(&empty).unwrap();
    let mut store = RcRuntimeStore::from_doc(&doc, 0);
    for key in 0..(property_key::MAX_ENTRIES as i32) {
        assert!(store.set_component_property(&doc, 10, key, key * 2));
    }
    assert!(!store.set_component_property(&doc, 10, 9999, 1));
    assert!(store.set_component_property(&doc, 10, 0, 123));
    assert_eq!(store.component_property(&doc, 10, 0, -1), 123);
}

#[test]
fn property_bundle_themed_lookups_preserve_theme_guards() {
    let mut buf = Vec::new();
    write_header(&mut buf);

    buf.push(opcode::LAYOUT_ROOT);
    push_i32(&mut buf, 1);

    buf.push(opcode::LAYOUT_BOX);
    push_i32(&mut buf, 10);
    push_i32(&mut buf, -1);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 0);

    buf.push(opcode::MODIFIER_PROPERTY_BUNDLE);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 1);
    push_i32(&mut buf, -1);
    push_i32(&mut buf, 2);
    push_i32(&mut buf, property_key::FOCUSED);
    push_i32(&mut buf, 1);
    push_i32(&mut buf, property_key::CAN_FOCUS);
    push_i32(&mut buf, 2);

    // LIGHT theme (-3) lookup -> 1
    buf.push(opcode::THEME);
    push_i32(&mut buf, -3);
    buf.push(opcode::PROPERTY_BUNDLE_LOOKUP);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 50);
    push_i32(&mut buf, property_key::SELF_COMPONENT_ID);
    push_i32(&mut buf, property_key::FOCUSED);
    push_i32(&mut buf, -1);

    // DARK theme (-2) lookup -> 2
    buf.push(opcode::THEME);
    push_i32(&mut buf, -2);
    buf.push(opcode::PROPERTY_BUNDLE_LOOKUP);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 50);
    push_i32(&mut buf, property_key::SELF_COMPONENT_ID);
    push_i32(&mut buf, property_key::CAN_FOCUS);
    push_i32(&mut buf, -1);

    buf.push(opcode::CONTAINER_END); // end Box
    buf.push(opcode::CONTAINER_END); // end Root

    let doc = decode_document(&buf).expect("themed property bundle doc should decode");

    let mut light_store = RcRuntimeStore::from_doc(&doc, 0);
    let mut light_params = frame_params();
    light_params.theme = RcThemeMode::Light;
    light_store.refresh_frame(&doc, light_params);
    assert_eq!(light_store.integers.get(&50).copied(), Some(1));

    let mut dark_store = RcRuntimeStore::from_doc(&doc, 0);
    let mut dark_params = frame_params();
    dark_params.theme = RcThemeMode::Dark;
    dark_store.refresh_frame(&doc, dark_params);
    assert_eq!(dark_store.integers.get(&50).copied(), Some(2));
}

#[test]
fn property_bundle_lookup_inside_false_conditional_box_is_skipped() {
    let mut buf = Vec::new();
    write_header(&mut buf);

    buf.push(opcode::LAYOUT_ROOT);
    push_i32(&mut buf, 1);

    // IntegerConstant(50) = 99 (baseline value that must not be overwritten by inactive branch)
    buf.push(opcode::DATA_INT);
    push_i32(&mut buf, 50);
    push_i32(&mut buf, 99);

    // False conditional (EQUAL: 0.0 == 1.0 -> false) containing a Box with a PropertyBundleLookup
    buf.push(opcode::CONDITIONAL_OPERATIONS);
    buf.push(0); // TYPE_EQ
    buf.extend_from_slice(&0.0f32.to_be_bytes());
    buf.extend_from_slice(&1.0f32.to_be_bytes());

    buf.push(opcode::LAYOUT_BOX);
    push_i32(&mut buf, 10);
    push_i32(&mut buf, -1);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 0);

    buf.push(opcode::MODIFIER_PROPERTY_BUNDLE);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 1);
    push_i32(&mut buf, -1);
    push_i32(&mut buf, 1);
    push_i32(&mut buf, property_key::FOCUSED);
    push_i32(&mut buf, 1);

    buf.push(opcode::PROPERTY_BUNDLE_LOOKUP);
    push_i32(&mut buf, 0);
    push_i32(&mut buf, 50);
    push_i32(&mut buf, property_key::SELF_COMPONENT_ID);
    push_i32(&mut buf, property_key::FOCUSED);
    push_i32(&mut buf, -1);

    buf.push(opcode::CONTAINER_END); // end Box
    buf.push(opcode::CONTAINER_END); // end Conditional
    buf.push(opcode::CONTAINER_END); // end Root

    let doc = decode_document(&buf).expect("conditional property bundle doc should decode");
    let mut store = RcRuntimeStore::from_doc(&doc, 0);
    store.refresh_frame(&doc, frame_params());
    assert_eq!(store.integers.get(&50).copied(), Some(99));
}
