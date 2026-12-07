use std::fs;
use std::path::Path;
use std::process::{self, Command};

use image::RgbaImage;

/// Long side of every fixture viewport: 300 px along the stack.
const STACK_LENGTH: u32 = 300;
/// Side of each square mark, and the fixture's cross-axis size.
const MARK_SIZE: u32 = 50;
/// Mark centres along the stack when the weighted child takes the remaining space. The AndroidX
/// View player draws the marks at 0, 200 and 250 (`renders/rust-weighted-spacer-layout`).
const FILLED_CENTERS: [u32; 3] = [25, 225, 275];
/// Mark centres when the 150 px stack stays packed and centred: AndroidX draws 75, 125 and 175.
const PACKED_CENTERS: [u32; 3] = [100, 150, 200];

#[test]
fn a_stack_fills_when_a_child_that_is_laid_out_has_a_weight() {
    for (fixture, centers) in [
        ("row-weight", FILLED_CENTERS),
        ("column-weight", FILLED_CENTERS),
        ("collapsible-row-weight", FILLED_CENTERS),
        ("row-state-layout-weight", FILLED_CENTERS),
        ("row-padding-before-weight", FILLED_CENTERS),
        ("row-weight-before-padding", FILLED_CENTERS),
        ("row-padding-clip-before-weight", FILLED_CENTERS),
        ("row-scroll-before-weight", FILLED_CENTERS),
        ("row-invisible-weight", FILLED_CENTERS),
        ("column-invisible-weight", FILLED_CENTERS),
        ("row-gone-weight", PACKED_CENTERS),
        ("row-conditional-weight-on", PACKED_CENTERS),
        ("row-conditional-weight-off", PACKED_CENTERS),
    ] {
        let horizontal = !fixture.starts_with("column");

        let pixels = render(fixture, horizontal);

        let colors = [[255, 0, 0, 255], [0, 0, 255, 255], [0, 255, 0, 255]];
        for (center, color) in centers.into_iter().zip(colors) {
            let (x, y) = if horizontal {
                (center, MARK_SIZE / 2)
            } else {
                (MARK_SIZE / 2, center)
            };
            assert_eq!(
                pixels.get_pixel(x, y).0,
                color,
                "{fixture} pixel at ({x}, {y})"
            );
        }
    }
}

/// Renders an AndroidX-written fixture at its own viewport size.
fn render(fixture: &str, horizontal: bool) -> RgbaImage {
    let (width, height) = if horizontal {
        (STACK_LENGTH, MARK_SIZE)
    } else {
        (MARK_SIZE, STACK_LENGTH)
    };
    let input = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../renders/rust-weighted-spacer-layout/androidx")
        .join(format!("{fixture}.rc"));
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
        .args([
            "--width",
            &width.to_string(),
            "--height",
            &height.to_string(),
        ])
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
