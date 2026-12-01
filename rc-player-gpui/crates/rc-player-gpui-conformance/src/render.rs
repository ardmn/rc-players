//! Headless PNG renderer and pooled worker protocol for `rc-gpui-render`.
//!
//! Mirrors compose-ai-tools' `rc-render-jvm` and `rc-swift-render` contract byte-for-byte so one
//! preview-server client (`RcJvmWorkerPool` + one-shot CLI) drives all three native renderers:
//!
//! - One-shot CLI:
//!   `rc-gpui-render --input <doc.rc> --output <out.png> --width <px> --height <px>
//!     [--density <f>] [--fontScale <f>] [--format png] [--theme light|dark]
//!     [--seeds <file>] [--time <seconds>]`
//! - Pooled worker:
//!   `rc-gpui-render --worker` speaking binary protocol v2 over stdin/stdout (big-endian).

use std::io::{self, Cursor, Read, Write};
use std::sync::Arc;

use base64::Engine as _;
use gpui::{
    AppContext, Context, Entity, HeadlessAppContext, IntoElement, ParentElement, Render, Styled,
    Window, WindowHandle, div, px, rgb, size,
};
use image::{ImageFormat, Rgba, RgbaImage};

use rc_player_core::decoder::decode_document;
use rc_player_gpui::state::{RcDocumentState, RcThemeMode};
use rc_player_gpui::view::RcPlayerView;

use crate::conformance::recover_alpha_from_black_and_white;

// 'RCW1' / 'RCQ1' / 'RCR1' as big-endian ASCII, matching `RcJvmWorkerPool.kt`.
pub const MAGIC_HELLO: i32 = 0x5243_5731;
pub const MAGIC_REQUEST: i32 = 0x5243_5131;
pub const MAGIC_RESPONSE: i32 = 0x5243_5231;
pub const PROTOCOL_VERSION: i32 = 2;
pub const STATUS_OK: i32 = 0;
pub const STATUS_FAILED: i32 = 1;
pub const FORMAT_SVG: i32 = 1;
pub const THEME_DARK: i32 = 1;

/// 256 MB cap matching `RcSwiftRenderWorker.swift`.
const MAX_PAYLOAD_BYTES: usize = 256 * 1024 * 1024;

/// A host-provided named-variable seed parsed from `rc-render-jvm` seed lines.
#[derive(Debug, Clone, PartialEq)]
pub enum RcSeed {
    Str(String, String),
    Float(String, f32),
    Int(String, i32),
    Color(String, u32),
}

/// Parameters for one headless PNG render, shared by one-shot and pooled worker modes.
#[derive(Debug, Clone)]
pub struct RcGpuiRenderRequest {
    pub width: u32,
    pub height: u32,
    pub density: f32,
    pub font_scale: f32,
    pub dark: bool,
    pub seeds: Vec<RcSeed>,
    pub time_seconds: f32,
}

impl RcGpuiRenderRequest {
    pub fn new(width: u32, height: u32) -> Self {
        Self {
            width,
            height,
            density: 1.0,
            font_scale: 1.0,
            dark: false,
            seeds: Vec::new(),
            time_seconds: 0.0,
        }
    }
}

/// Parses `rc-render-jvm`'s seed wire format (`<kind> <base64Name> <value>` per line).
///
/// Unknown kinds and malformed lines are skipped rather than treated as fatal.
pub fn parse_seed_text(text: &str) -> Vec<RcSeed> {
    let decode_utf8 = |raw: &str| -> Option<String> {
        let bytes = base64::engine::general_purpose::STANDARD
            .decode(raw.as_bytes())
            .ok()?;
        String::from_utf8(bytes).ok()
    };

    let mut out = Vec::new();
    for line in text.lines() {
        let mut parts = line.split(' ');
        let Some(kind) = parts.next() else {
            continue;
        };
        let Some(name_b64) = parts.next() else {
            continue;
        };
        let Some(raw_val) = parts.next() else {
            continue;
        };
        let Some(name) = decode_utf8(name_b64) else {
            continue;
        };
        match kind {
            "str" => {
                if let Some(val) = decode_utf8(raw_val) {
                    out.push(RcSeed::Str(name, val));
                }
            }
            "float" => {
                if let Ok(val) = raw_val.parse::<f32>()
                    && val.is_finite()
                {
                    out.push(RcSeed::Float(name, val));
                }
            }
            "int" => {
                if let Ok(val) = raw_val.parse::<i32>() {
                    out.push(RcSeed::Int(name, val));
                }
            }
            "color" => {
                if let Ok(val) = raw_val.parse::<i32>() {
                    out.push(RcSeed::Color(name, val as u32));
                }
            }
            _ => continue,
        }
    }
    out
}

/// Persistent root view inside the headless window whose child `RcPlayerView` is swapped per render.
struct RenderHostView {
    current: Option<Entity<RcPlayerView>>,
    white_backdrop: bool,
}

impl Render for RenderHostView {
    fn render(&mut self, _window: &mut Window, _cx: &mut Context<Self>) -> impl IntoElement {
        let mut root = div().size_full();
        if self.white_backdrop {
            root = root.bg(rgb(0xff_ffff));
        }
        if let Some(view) = &self.current {
            root.child(view.clone())
        } else {
            root
        }
    }
}

/// Reusable headless GPUI renderer backed by one `HeadlessAppContext` + `WgpuHeadlessRenderer` /
/// `MetalHeadlessRenderer`.
pub struct HeadlessGpuiRenderer {
    cx: HeadlessAppContext,
    window: WindowHandle<RenderHostView>,
}

impl HeadlessGpuiRenderer {
    pub fn new() -> Result<Self, String> {
        let text_system = gpui_platform::current_platform(true).text_system();
        let mut cx = HeadlessAppContext::with_platform(text_system, Arc::new(()), || {
            gpui_platform::current_headless_renderer()
        });
        let window = cx
            .open_window(size(px(400.0), px(400.0)), |_window, cx| {
                cx.new(|_cx| RenderHostView {
                    current: None,
                    white_backdrop: false,
                })
            })
            .map_err(|e| format!("failed to open headless GPUI window: {e}"))?;
        cx.simulate_window_scale_factor_change(window.into(), 1.0);
        Ok(Self { cx, window })
    }

    /// Renders `doc_bytes` into a PNG image of exact pixel size `(req.width, req.height)`.
    pub fn render_png(
        &mut self,
        doc_bytes: &[u8],
        req: &RcGpuiRenderRequest,
    ) -> Result<Vec<u8>, String> {
        if req.width == 0 || req.height == 0 {
            return Err(format!(
                "width and height must be positive (got {}x{})",
                req.width, req.height
            ));
        }

        let doc = Arc::new(decode_document(doc_bytes).map_err(|e| format!("decode error: {e}"))?);
        let density = if req.density.is_finite() && req.density > 0.0 {
            req.density
        } else {
            1.0
        };
        let font_scale = if req.font_scale.is_finite() && req.font_scale > 0.0 {
            req.font_scale
        } else {
            1.0
        };
        let time_secs = if req.time_seconds.is_finite() && req.time_seconds >= 0.0 {
            req.time_seconds
        } else {
            0.0
        };
        let logical_w = (req.width as f32 / density).max(1.0);
        let logical_h = (req.height as f32 / density).max(1.0);

        self.cx
            .simulate_window_scale_factor_change(self.window.into(), density);

        let mut render_result: Result<RgbaImage, String> =
            Err("headless window callback did not run".to_string());

        let update_res = self
            .cx
            .update_window(self.window.into(), |view, window, cx| {
                window.resize(size(px(logical_w), px(logical_h)));

                let doc_state = cx.new(|_cx| {
                    let mut s = RcDocumentState::new(doc.clone());
                    s.set_viewport(logical_w, logical_h);
                    s.set_host_density(density);
                    s.set_host_font_scale(font_scale);
                    s.set_theme_direct(if req.dark {
                        RcThemeMode::Dark
                    } else {
                        RcThemeMode::Light
                    });
                    s.set_deterministic_clock(time_secs, 0);
                    s.set_animations_enabled(false);
                    for seed in &req.seeds {
                        match seed {
                            RcSeed::Str(name, val) => {
                                s.set_named_text_direct(name, val.clone());
                            }
                            RcSeed::Float(name, val) => {
                                s.set_named_float_direct(name, *val);
                            }
                            RcSeed::Int(name, val) => {
                                s.set_named_int_direct(name, *val);
                            }
                            RcSeed::Color(name, argb) => {
                                s.set_named_color_direct(name, *argb);
                            }
                        }
                    }
                    s
                });
                let player_view = cx
                    .new(|cx| RcPlayerView::new(doc_state.clone(), cx).with_conformance_mode(true));

                let host = match view.downcast::<RenderHostView>() {
                    Ok(h) => h,
                    Err(_) => {
                        render_result = Err("unexpected headless root view type".to_string());
                        return;
                    }
                };
                host.update(cx, |h, cx| {
                    h.white_backdrop = false;
                    h.current = Some(player_view);
                    cx.notify();
                });

                // Draw two frames so ComponentValue layout feedback settles on frame 2.
                for _ in 0..2 {
                    window.draw(cx).clear(cx);
                }
                doc_state.update(cx, |s, _cx| {
                    s.runtime().borrow_mut().freeze_simulation = true;
                });

                // Recover exact transparent RGBA by rendering over black then white backdrops.
                render_result = match window.render_to_image() {
                    Ok(img_black) => {
                        host.update(cx, |h, cx| {
                            h.white_backdrop = true;
                            cx.notify();
                        });
                        window.draw(cx).clear(cx);
                        let img_white = window.render_to_image();
                        host.update(cx, |h, cx| {
                            h.white_backdrop = false;
                            cx.notify();
                        });
                        let recovered = match img_white {
                            Ok(white) if white.dimensions() == img_black.dimensions() => {
                                recover_alpha_from_black_and_white(&img_black, &white)
                            }
                            _ => img_black,
                        };
                        Ok(normalize_image_dimensions(recovered, req.width, req.height))
                    }
                    Err(err) => Err(format!("render_to_image failed: {err}")),
                };

                // Release document GPU textures before unmounting so pooled workers stay flat in RSS.
                doc_state.read(cx).drop_gpu_images(window);
                host.update(cx, |h, cx| {
                    h.current = None;
                    cx.notify();
                });
                window.draw(cx).clear(cx);
            });

        if let Err(err) = update_res {
            return Err(format!("headless window update failed: {err}"));
        }

        let img = render_result?;
        let mut png_bytes = Vec::new();
        img.write_to(&mut Cursor::new(&mut png_bytes), ImageFormat::Png)
            .map_err(|e| format!("failed to encode PNG: {e}"))?;
        Ok(png_bytes)
    }
}

/// Ensures the captured bitmap has exact `(target_w, target_h)` pixel dimensions even when a
/// fractional scale factor (e.g. `1.5`) causes 1px rounding in GPUI's backing surface.
fn normalize_image_dimensions(img: RgbaImage, target_w: u32, target_h: u32) -> RgbaImage {
    let (w, h) = img.dimensions();
    if w == target_w && h == target_h {
        return img;
    }
    if w.abs_diff(target_w) <= 2 && h.abs_diff(target_h) <= 2 {
        let mut out = RgbaImage::from_pixel(target_w, target_h, Rgba([0, 0, 0, 0]));
        let copy_w = w.min(target_w);
        let copy_h = h.min(target_h);
        for y in 0..copy_h {
            for x in 0..copy_w {
                out.put_pixel(x, y, *img.get_pixel(x, y));
            }
        }
        return out;
    }
    image::imageops::resize(
        &img,
        target_w,
        target_h,
        image::imageops::FilterType::Triangle,
    )
}

fn read_i32_be<R: Read>(reader: &mut R) -> io::Result<Option<i32>> {
    let mut buf = [0u8; 4];
    let mut filled = 0usize;
    while filled < 4 {
        match reader.read(&mut buf[filled..]) {
            Ok(0) => {
                if filled == 0 {
                    return Ok(None);
                }
                return Err(io::Error::new(
                    io::ErrorKind::UnexpectedEof,
                    "truncated int32 in worker frame",
                ));
            }
            Ok(n) => filled += n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        }
    }
    Ok(Some(i32::from_be_bytes(buf)))
}

fn read_payload<R: Read>(reader: &mut R) -> io::Result<Vec<u8>> {
    let len = read_i32_be(reader)?.ok_or_else(|| {
        io::Error::new(
            io::ErrorKind::UnexpectedEof,
            "unexpected EOF reading payload length",
        )
    })?;
    if len < 0 || (len as usize) > MAX_PAYLOAD_BYTES {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("implausible payload length {len}"),
        ));
    }
    let mut buf = vec![0u8; len as usize];
    reader.read_exact(&mut buf)?;
    Ok(buf)
}

fn write_response<W: Write>(
    writer: &mut W,
    request_id: i32,
    status: i32,
    payload: &[u8],
) -> io::Result<()> {
    let len = i32::try_from(payload.len())
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "response payload exceeds i32"))?;
    writer.write_all(&MAGIC_RESPONSE.to_be_bytes())?;
    writer.write_all(&request_id.to_be_bytes())?;
    writer.write_all(&status.to_be_bytes())?;
    writer.write_all(&len.to_be_bytes())?;
    writer.write_all(payload)?;
    writer.flush()
}

/// Runs the long-lived `--worker` frame loop over `reader` and `writer`, speaking protocol v2.
pub fn run_worker_loop<R: Read, W: Write>(
    renderer: &mut HeadlessGpuiRenderer,
    reader: &mut R,
    writer: &mut W,
) -> Result<(), String> {
    writer
        .write_all(&MAGIC_HELLO.to_be_bytes())
        .and_then(|_| writer.write_all(&PROTOCOL_VERSION.to_be_bytes()))
        .and_then(|_| writer.flush())
        .map_err(|e| format!("failed to write worker hello: {e}"))?;

    loop {
        let Some(magic) = read_i32_be(reader).map_err(|e| format!("worker read error: {e}"))?
        else {
            // Pool closed stdin: clean shutdown.
            return Ok(());
        };
        if magic != MAGIC_REQUEST {
            return Err(format!("unexpected frame magic {magic}; exiting"));
        }
        let read_req_i32 = |r: &mut R| -> Result<i32, String> {
            read_i32_be(r)
                .map_err(|e| format!("worker read error: {e}"))?
                .ok_or_else(|| "truncated request frame".to_string())
        };
        let request_id = read_req_i32(reader)?;
        let width = read_req_i32(reader)?;
        let height = read_req_i32(reader)?;
        let density_bits = read_req_i32(reader)?;
        let format = read_req_i32(reader)?;
        let theme = read_req_i32(reader)?;
        let seeds_bytes = read_payload(reader).map_err(|e| format!("worker seeds read: {e}"))?;
        let doc_bytes = read_payload(reader).map_err(|e| format!("worker doc read: {e}"))?;

        let (status, payload) = if format == FORMAT_SVG {
            (
                STATUS_FAILED,
                b"svg is not supported by the GPUI renderer".to_vec(),
            )
        } else if width <= 0 || height <= 0 {
            (
                STATUS_FAILED,
                format!("width and height must be positive (got {width}x{height})").into_bytes(),
            )
        } else {
            let mut req = RcGpuiRenderRequest::new(width as u32, height as u32);
            let density = f32::from_bits(density_bits as u32);
            if density.is_finite() && density > 0.0 {
                req.density = density;
            }
            req.dark = theme == THEME_DARK;
            if !seeds_bytes.is_empty() {
                let text = String::from_utf8_lossy(&seeds_bytes);
                req.seeds = parse_seed_text(&text);
            }
            match renderer.render_png(&doc_bytes, &req) {
                Ok(png) => (STATUS_OK, png),
                Err(err) => (STATUS_FAILED, err.into_bytes()),
            }
        };

        write_response(writer, request_id, status, &payload)
            .map_err(|e| format!("worker write error: {e}"))?;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_seed_text_handles_all_kinds_and_skips_malformed_lines() {
        let b64 = |s: &str| base64::engine::general_purpose::STANDARD.encode(s.as_bytes());
        let text = format!(
            "str {} {}\nfloat {} 3.5\nint {} -7\ncolor {} -65536\nunknown {} 1\nbadline\nfloat {} NaN\n",
            b64("title"),
            b64("Hello World"),
            b64("progress"),
            b64("count"),
            b64("accent"),
            b64("skip"),
            b64("nan_val"),
        );
        let parsed = parse_seed_text(&text);
        assert_eq!(
            parsed,
            vec![
                RcSeed::Str("title".to_string(), "Hello World".to_string()),
                RcSeed::Float("progress".to_string(), 3.5),
                RcSeed::Int("count".to_string(), -7),
                RcSeed::Color("accent".to_string(), 0xffff_0000),
            ]
        );
    }
}
