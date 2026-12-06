use std::fs;
use std::path::Path;
use std::process::{self, Command};

use image::RgbaImage;

#[test]
fn framed_stacks_give_a_spacer_the_remaining_space() {
    for (axis, width, height, centers) in [
        ("row", "62", "10", [(5, 5), (47, 5), (57, 5)]),
        ("column", "10", "62", [(5, 5), (5, 47), (5, 57)]),
    ] {
        let fixture = format!("weighted-{axis}-in-frame");
        let pixels = render(&fixture, width, height);
        assert_marks(&pixels, centers, &fixture);
    }
}

#[test]
fn weighted_stacks_keep_invisible_space_and_omit_inactive_children() {
    let full = [(5, 5), (47, 5), (57, 5)];
    let collapsed = [(21, 5), (31, 5), (41, 5)];
    for (fixture, centers, child_drawn) in [
        ("weighted-row-visible", full, true),
        ("weighted-row-invisible", full, false),
        ("weighted-row-gone", collapsed, false),
        ("weighted-row-condition-on", full, false),
        ("weighted-row-condition-off", collapsed, false),
    ] {
        let pixels = render(fixture, "62", "10");
        assert_marks(&pixels, centers, fixture);
        assert_eq!(has_yellow(&pixels), child_drawn, "{fixture}");
    }

    let fixture = "weighted-column-invisible";
    let pixels = render(fixture, "10", "62");
    assert_marks(&pixels, [(5, 5), (5, 47), (5, 57)], fixture);
    assert!(!has_yellow(&pixels), "{fixture}");
}

#[test]
fn inner_weights_do_not_expand_the_stack() {
    let centers = [(18, 5), (34, 5), (44, 5)];
    for (fixture, child_drawn) in [
        ("weighted-row-padded-clip", false),
        ("weighted-state-in-row", true),
    ] {
        let pixels = render(fixture, "62", "10");
        assert_marks(&pixels, centers, fixture);
        assert_eq!(has_yellow(&pixels), child_drawn, "{fixture}");
    }
}

fn assert_marks(pixels: &RgbaImage, centers: [(u32, u32); 3], fixture: &str) {
    let colors = [[255, 0, 0, 255], [0, 0, 255, 255], [0, 255, 0, 255]];
    for ((x, y), color) in centers.into_iter().zip(colors) {
        assert_eq!(
            pixels.get_pixel(x, y).0,
            color,
            "{fixture} pixel at ({x}, {y})"
        );
    }
}

fn has_yellow(pixels: &RgbaImage) -> bool {
    // The weighted component contains an explicitly visible yellow child.
    pixels.pixels().any(|p| p.0 == [255, 255, 0, 255])
}

fn render(fixture: &str, width: &str, height: &str) -> RgbaImage {
    let fixtures = Path::new(env!("CARGO_MANIFEST_DIR")).join("../rc-player-core/tests/fixtures");
    let input = fixtures.join(format!("{fixture}.rc"));
    let png = std::env::temp_dir().join(format!("rc-gpui-{fixture}-{}.png", process::id()));
    let mut renderer = Command::new(env!("CARGO_BIN_EXE_rc-gpui-render"));
    if cfg!(target_os = "linux") && std::env::var_os("VK_ICD_FILENAMES").is_none() {
        for driver in [
            "lvp_icd.json",
            "lvp_icd.x86_64.json",
            "lvp_icd.aarch64.json",
        ] {
            let path = Path::new("/usr/share/vulkan/icd.d").join(driver);
            if path.is_file() {
                renderer.env("VK_ICD_FILENAMES", path);
                break;
            }
        }
    }
    let result = renderer
        .arg("--input")
        .arg(&input)
        .arg("--output")
        .arg(&png)
        .args(["--width", width, "--height", height])
        .output()
        .expect("start the headless GPUI renderer");
    assert!(
        result.status.success(),
        "{fixture}: {}",
        String::from_utf8_lossy(&result.stderr)
    );
    let image = image::open(&png);
    fs::remove_file(png).expect("remove the temporary render");
    image.expect("read the rendered PNG").to_rgba8()
}
