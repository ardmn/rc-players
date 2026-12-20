//! Headless GPUI conformance runner (`--conformance-batch` and `--conformance-daemon`).
//!
//! Uses GPUI's cross-platform [`HeadlessAppContext`] backed by [`gpui_platform::current_headless_renderer`]
//! (`WgpuHeadlessRenderer` / `MetalHeadlessRenderer`) and real platform text shaping with `Ahem.ttf`
//! loaded via `cx.text_system().add_fonts(...)`. In daemon mode, a single headless GPUI context and
//! window are reused across all conformance golds so GPU initialization happens only once.

use std::borrow::Cow;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;

use base64::Engine as _;
use gpui::{
    AppContext, Context, Entity, HeadlessAppContext, IntoElement, ParentElement, Render, Styled,
    Window, WindowHandle, div, px, rgb, size,
};
use serde::Deserialize;
use serde_json::{Map, Value, json};

use rc_player_core::decoder::decode_document;
use rc_player_core::model::RcDocument;
use rc_player_core::wire::{conditional, opcode};
use rc_player_gpui::state::{RcDocumentState, RcHostActionValue, RcThemeMode};
use rc_player_gpui::view::RcPlayerView;

/// Persistent root view inside the headless window whose child `RcPlayerView` is swapped per gold.
struct ConformanceHostView {
    current: Option<Entity<RcPlayerView>>,
    white_backdrop: bool,
}

impl Render for ConformanceHostView {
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

#[derive(Debug, Deserialize)]
pub struct ConformanceJob {
    pub document: String,
    pub output: String,
    #[serde(rename = "fontPath", default)]
    pub font_path: Option<String>,
    #[serde(rename = "textMetrics", default)]
    pub text_metrics: Option<String>,
    #[serde(default = "default_density")]
    pub density: f32,
    #[serde(rename = "animationsEnabled", default = "default_true")]
    pub animations_enabled: bool,
    #[serde(default)]
    pub values: ValueRequests,
    #[serde(default)]
    pub frames: Vec<FrameRequest>,
}

fn default_density() -> f32 {
    1.0
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Default, Deserialize)]
pub struct ValueRequests {
    #[serde(default)]
    pub floats: Vec<String>,
    #[serde(default)]
    pub integers: Vec<String>,
    #[serde(default)]
    pub texts: Vec<String>,
    #[serde(default)]
    pub colors: Vec<String>,
    #[serde(default)]
    pub matrices: Vec<String>,
    #[serde(default)]
    pub float_arrays_dynamic: Vec<String>,
    #[serde(default)]
    pub float_arrays_data: Vec<String>,
}

#[derive(Debug, Deserialize)]
pub struct FrameRequest {
    pub id: String,
    pub width: u32,
    pub height: u32,
    #[serde(default)]
    pub time: f64,
    #[serde(default)]
    pub wall_clock: Option<Value>,
    #[serde(default)]
    pub theme: Option<i32>,
    #[serde(default)]
    pub reset_doc: bool,
    #[serde(default = "default_true")]
    pub capture_raster: bool,
    #[serde(default = "default_true")]
    pub repaint: bool,
    #[serde(default)]
    pub paint_frames: Option<u32>,
    #[serde(default)]
    pub animations_enabled: Option<bool>,
    #[serde(default)]
    pub new_steps: Vec<InputStep>,
}

#[derive(Debug, Deserialize)]
pub struct InputStep {
    pub kind: String,
    #[serde(default)]
    pub x: Option<f32>,
    #[serde(default)]
    pub y: Option<f32>,
    #[serde(default)]
    pub dx: Option<f32>,
    #[serde(default)]
    pub dy: Option<f32>,
    #[serde(default)]
    pub at: Option<f64>,
}

/// Reusable headless GPUI runner hosting one `HeadlessAppContext` + `WgpuHeadlessRenderer`.
pub struct HeadlessConformanceRunner {
    cx: HeadlessAppContext,
    window: WindowHandle<ConformanceHostView>,
    loaded_fonts: HashSet<PathBuf>,
    ahem_family: Option<String>,
    /// The window's current scale factor: the density of the last job.
    scale_factor: f32,
}

impl HeadlessConformanceRunner {
    pub fn new() -> Result<Self, String> {
        let text_system = gpui_platform::current_platform(true).text_system();
        let mut cx = HeadlessAppContext::with_platform(text_system, Arc::new(()), || {
            gpui_platform::current_headless_renderer()
        });
        let window = cx
            .open_window(size(px(400.0), px(400.0)), |_window, cx| {
                cx.new(|_cx| ConformanceHostView {
                    current: None,
                    white_backdrop: false,
                })
            })
            .map_err(|e| format!("failed to open headless GPUI window: {e}"))?;
        // Override TestWindow's 2x default so 400x400 logical pixels render exact 400x400 PNGs.
        cx.simulate_window_scale_factor_change(window.into(), 1.0);
        Ok(Self {
            cx,
            window,
            loaded_fonts: HashSet::new(),
            ahem_family: None,
            scale_factor: 1.0,
        })
    }

    fn ensure_font_loaded(&mut self, font_path: Option<&str>) {
        let Some(p) = font_path else {
            return;
        };
        let path = PathBuf::from(p);
        if self.loaded_fonts.contains(&path) {
            return;
        }
        let Ok(bytes) = fs::read(&path) else {
            return;
        };
        let outlines: Arc<[u8]> = Arc::from(bytes.as_slice());
        if self
            .cx
            .text_system()
            .add_fonts(vec![Cow::Owned(bytes)])
            .is_ok()
        {
            // The corpus font was renamed Ahem -> RcTestBlock upstream; the family name follows the
            // file, so an older corpus still resolves.
            let family = path
                .file_stem()
                .and_then(|s| s.to_str())
                .filter(|s| *s == "RcTestBlock")
                .unwrap_or("Ahem")
                .to_string();
            // Glyphs `DrawTextOnPath` turns off the horizontal are drawn from these outlines.
            rc_player_gpui::outline_fonts::register_font_outlines(family.clone(), outlines);
            self.loaded_fonts.insert(path);
            self.ahem_family = Some(family);
        }
    }

    pub fn execute_job(&mut self, job: &ConformanceJob) -> Value {
        self.ensure_font_loaded(job.font_path.as_deref());
        let out_dir = Path::new(&job.output);
        if let Err(err) = fs::create_dir_all(out_dir) {
            return json!({
                "error": format!("failed to create output directory {}: {err}", job.output),
                "frames": [],
            });
        }

        let bytes = match base64::engine::general_purpose::STANDARD.decode(job.document.trim()) {
            Ok(b) => b,
            Err(err) => {
                return json!({
                    "error": format!("invalid base64 document: {err}"),
                    "frames": [],
                });
            }
        };

        let doc = match decode_document(&bytes) {
            Ok(d) => Arc::new(d),
            Err(err) => {
                return json!({
                    "error": format!("decode error: {err}"),
                    "frames": [],
                });
            }
        };

        // Frames are sized in device pixels. Like `rc-gpui-render`, mount at `px / density` logical
        // points on a window whose scale factor is the density, so the PNG keeps the requested
        // pixel size and a DP document lays out in device pixels as AndroidX does.
        let density = if job.density.is_finite() && job.density > 0.0 {
            job.density
        } else {
            1.0
        };
        let use_ahem_metrics = job.text_metrics.as_deref() == Some("ahem");
        let forced_font = self.ahem_family.clone();
        let initial_w = job.frames.first().map(|f| f.width).unwrap_or(400).max(1) as f32 / density;
        let initial_h = job.frames.first().map(|f| f.height).unwrap_or(400).max(1) as f32 / density;

        if self.scale_factor != density {
            // A scale change re-reads the window's bounds into GPUI's viewport. `Window::resize`
            // only updates the test window's bounds, so set them first: the job's own size at a
            // non-unit density, and the 400x400 the runner opened with when returning to 1.0.
            let (vw, vh) = if density == 1.0 {
                (400.0, 400.0)
            } else {
                (initial_w, initial_h)
            };
            let _ = self
                .cx
                .update_window(self.window.into(), |_view, window, _cx| {
                    window.resize(size(px(vw), px(vh)));
                });
            self.cx
                .simulate_window_scale_factor_change(self.window.into(), density);
            self.scale_factor = density;
        }
        let initial_wall_millis = job
            .frames
            .first()
            .and_then(|f| f.wall_clock.as_ref())
            .map(extract_wall_clock_millis)
            .unwrap_or(0);

        let (mut doc_state, mut _player_view) = self.mount_document(
            doc.clone(),
            initial_w,
            initial_h,
            density,
            use_ahem_metrics,
            forced_font.clone(),
            job.animations_enabled,
            0.0,
            initial_wall_millis,
        );

        let mut last_touch = (0.0f32, 0.0f32);
        let mut cur_anim_en = job.animations_enabled;
        let mut frame_results = Vec::with_capacity(job.frames.len());

        for frame in &job.frames {
            let fw = frame.width.max(1) as f32 / density;
            let fh = frame.height.max(1) as f32 / density;
            let wall_millis = frame
                .wall_clock
                .as_ref()
                .map(extract_wall_clock_millis)
                .unwrap_or(initial_wall_millis);

            if frame.reset_doc {
                let (new_state, new_view) = self.mount_document(
                    doc.clone(),
                    fw,
                    fh,
                    density,
                    use_ahem_metrics,
                    forced_font.clone(),
                    frame.animations_enabled.unwrap_or(job.animations_enabled),
                    frame.time as f32,
                    wall_millis,
                );
                doc_state = new_state;
                _player_view = new_view;
            }

            // Resize headless window and update viewport/theme/clock before gestures.
            let _ = self
                .cx
                .update_window(self.window.into(), |_view, window, cx| {
                    window.resize(size(px(fw), px(fh)));
                    doc_state.update(cx, |s, _cx| {
                        s.set_viewport(fw, fh);
                        if let Some(enabled) = frame.animations_enabled {
                            s.set_animations_enabled(enabled);
                        }
                        if let Some(t) = frame.theme {
                            s.set_theme_direct(if t == -2 {
                                RcThemeMode::Dark
                            } else {
                                RcThemeMode::Light
                            });
                        }
                        s.set_wall_clock_millis(wall_millis);
                    });
                });

            // Dispatch incremental input steps for this frame (if any).
            let mut input_handled: Option<bool> = None;
            if !frame.new_steps.is_empty() {
                let mut last_handled = false;
                for step in &frame.new_steps {
                    let event_time = step.at.unwrap_or(frame.time) as f32;
                    self.cx.update(|cx| {
                        doc_state.update(cx, |s, _cx| {
                            s.set_anim_secs(event_time);
                            last_handled = match step.kind.as_str() {
                                "click" => {
                                    let x = step.x.unwrap_or(0.0);
                                    let y = step.y.unwrap_or(0.0);
                                    last_touch = (x, y);
                                    s.dispatch_click_at(x, y, 0)
                                }
                                "longPress" => {
                                    let x = step.x.unwrap_or(0.0);
                                    let y = step.y.unwrap_or(0.0);
                                    last_touch = (x, y);
                                    s.dispatch_click_at(x, y, 1)
                                }
                                "doubleClick" => {
                                    let x = step.x.unwrap_or(0.0);
                                    let y = step.y.unwrap_or(0.0);
                                    last_touch = (x, y);
                                    s.dispatch_click_at(x, y, 2)
                                }
                                "touch_down" => {
                                    let x = step.x.unwrap_or(0.0);
                                    let y = step.y.unwrap_or(0.0);
                                    last_touch = (x, y);
                                    s.dispatch_touch_down(x, y)
                                }
                                "touch_drag" => {
                                    let x = step.x.unwrap_or(last_touch.0 + step.dx.unwrap_or(0.0));
                                    let y = step.y.unwrap_or(last_touch.1 + step.dy.unwrap_or(0.0));
                                    let vx = step.dx.unwrap_or(x - last_touch.0);
                                    let vy = step.dy.unwrap_or(y - last_touch.1);
                                    last_touch = (x, y);
                                    s.dispatch_touch_drag(x, y, vx, vy)
                                }
                                "touch_up" => {
                                    let x = step.x.unwrap_or(last_touch.0);
                                    let y = step.y.unwrap_or(last_touch.1);
                                    let vx = step.dx.unwrap_or(0.0);
                                    let vy = step.dy.unwrap_or(0.0);
                                    last_touch = (x, y);
                                    s.dispatch_touch_up(x, y, vx, vy)
                                }
                                _ => false,
                            };
                        });
                    });
                }
                input_handled = Some(last_handled);
            }

            // Set capture clock & draw the frame through GPUI's full layout/prepaint/paint pipeline.
            let mut render_error: Option<String> = None;
            let draw_count = if !frame.repaint {
                0
            } else {
                frame.paint_frames.unwrap_or(1)
            };
            if let Some(en) = frame.animations_enabled {
                cur_anim_en = en;
            }
            let _ = self
                .cx
                .update_window(self.window.into(), |view, window, cx| {
                    doc_state.update(cx, |s, _cx| {
                        s.set_anim_secs(frame.time as f32);
                        s.set_animations_enabled(cur_anim_en);
                        s.runtime().borrow_mut().freeze_simulation = false;
                    });
                    for _ in 0..draw_count {
                        window.draw(cx).clear(cx);
                    }
                    doc_state.update(cx, |s, _cx| {
                        s.runtime().borrow_mut().freeze_simulation = true;
                    });
                    if frame.capture_raster {
                        // WgpuHeadlessRenderer hardcodes `wgpu::Color::BLACK` as its clear color.
                        // Recover exact Porter-Duff RGBA (including transparent background pixels)
                        // by comparing the normal black-cleared frame against a frozen white-backdrop pass.
                        match window.render_to_image() {
                            Ok(img_black) => {
                                let img_white_res =
                                    if let Ok(host) = view.downcast::<ConformanceHostView>() {
                                        host.update(cx, |h, cx| {
                                            h.white_backdrop = true;
                                            cx.notify();
                                        });
                                        window.draw(cx).clear(cx);
                                        let white_img = window.render_to_image();
                                        host.update(cx, |h, cx| {
                                            h.white_backdrop = false;
                                            cx.notify();
                                        });
                                        Some(white_img)
                                    } else {
                                        None
                                    };
                                let final_img = match img_white_res {
                                    Some(Ok(img_white))
                                        if img_white.dimensions() == img_black.dimensions() =>
                                    {
                                        recover_alpha_from_black_and_white(&img_black, &img_white)
                                    }
                                    _ => img_black,
                                };
                                let png_path = out_dir.join(format!("{}.png", frame.id));
                                if let Err(err) = final_img.save(&png_path) {
                                    render_error = Some(format!("failed to save PNG: {err}"));
                                }
                            }
                            Err(err) => {
                                render_error = Some(format!("render_to_image failed: {err}"));
                            }
                        }
                    }
                });

            // Collect tree, values, and records directly from live `RcDocumentState`.
            let frame_json = self.cx.update(|cx| {
                let st = doc_state.read(cx);
                let tree = build_tree_json(st);
                let values = build_values_json(st, &job.values);
                let records = build_records_json(st);
                let mut obj = Map::new();
                obj.insert("id".to_string(), Value::String(frame.id.clone()));
                obj.insert("tree".to_string(), tree);
                obj.insert("values".to_string(), values);
                obj.insert("records".to_string(), records);
                if let Some(handled) = input_handled {
                    obj.insert("input_handled".to_string(), Value::Bool(handled));
                }
                if let Some(err) = render_error {
                    obj.insert("error".to_string(), Value::String(err));
                }
                Value::Object(obj)
            });
            frame_results.push(frame_json);
        }

        // Release document view between golds so GPU sprite atlas / textures don't accumulate.
        let _ = self
            .cx
            .update_window(self.window.into(), |view, _window, cx| {
                if let Ok(host) = view.downcast::<ConformanceHostView>() {
                    host.update(cx, |h, cx| {
                        h.current = None;
                        cx.notify();
                    });
                }
            });

        json!({ "frames": frame_results })
    }

    #[allow(clippy::too_many_arguments)]
    fn mount_document(
        &mut self,
        doc: Arc<RcDocument>,
        width: f32,
        height: f32,
        density: f32,
        ahem_text_metrics: bool,
        forced_font_family: Option<String>,
        animations_enabled: bool,
        anim_secs: f32,
        wall_clock_millis: i64,
    ) -> (Entity<RcDocumentState>, Entity<RcPlayerView>) {
        let mut out_state: Option<Entity<RcDocumentState>> = None;
        let mut out_view: Option<Entity<RcPlayerView>> = None;
        let _ = self
            .cx
            .update_window(self.window.into(), |view, window, cx| {
                window.resize(size(px(width), px(height)));
                let state = cx.new(|_cx| {
                    let mut s = RcDocumentState::new(doc);
                    s.set_viewport(width, height);
                    s.set_host_density(density);
                    s.set_conformance_options(
                        ahem_text_metrics,
                        forced_font_family,
                        animations_enabled,
                    );
                    s.set_deterministic_clock(anim_secs, wall_clock_millis);
                    // Keep simulation frozen until an explicit `window.draw` in `execute_job` runs.
                    s.runtime().borrow_mut().freeze_simulation = true;
                    s
                });
                let player =
                    cx.new(|cx| RcPlayerView::new(state.clone(), cx).with_conformance_mode(true));
                if let Ok(host) = view.downcast::<ConformanceHostView>() {
                    host.update(cx, |h, cx| {
                        h.current = Some(player.clone());
                        cx.notify();
                    });
                }
                out_state = Some(state);
                out_view = Some(player);
            });
        (
            out_state.expect("failed to mount RcDocumentState"),
            out_view.expect("failed to mount RcPlayerView"),
        )
    }
}

/// Runs a single conformance job JSON file and prints the JSON response to stdout.
pub fn run_conformance_batch(job_path: &Path) -> Result<(), String> {
    let raw = fs::read_to_string(job_path)
        .map_err(|e| format!("failed to read {}: {e}", job_path.display()))?;
    let job: ConformanceJob = serde_json::from_str(&raw)
        .map_err(|e| format!("failed to parse {}: {e}", job_path.display()))?;
    let mut runner = HeadlessConformanceRunner::new()?;
    let result = runner.execute_job(&job);
    println!(
        "{}",
        serde_json::to_string(&result).map_err(|e| format!("serialize error: {e}"))?
    );
    Ok(())
}

/// Runs as a long-lived line-delimited JSON daemon over stdin/stdout, reusing ONE headless GPUI
/// context & Vulkan/Metal renderer across every gold in a conformance run.
pub fn run_conformance_daemon() -> Result<(), String> {
    let mut runner = HeadlessConformanceRunner::new()?;
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());
    for line in stdin.lock().lines() {
        let line = line.map_err(|e| format!("stdin read error: {e}"))?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let response = match serde_json::from_str::<ConformanceJob>(trimmed) {
            Ok(job) => runner.execute_job(&job),
            Err(err) => json!({
                "error": format!("invalid job JSON: {err}"),
                "frames": [],
            }),
        };
        serde_json::to_writer(&mut out, &response)
            .map_err(|e| format!("stdout write error: {e}"))?;
        out.write_all(b"\n")
            .map_err(|e| format!("stdout newline error: {e}"))?;
        out.flush()
            .map_err(|e| format!("stdout flush error: {e}"))?;
    }
    Ok(())
}

/// Exact Porter-Duff SRC_OVER alpha recovery from two renders of the same scene over black
/// `(0, 0, 0)` and white `(255, 255, 255)` backdrops.
pub fn recover_alpha_from_black_and_white(
    black: &image::RgbaImage,
    white: &image::RgbaImage,
) -> image::RgbaImage {
    let (w, h) = black.dimensions();
    let mut out = image::RgbaImage::new(w, h);
    for (pb, (pw, po)) in black.pixels().zip(white.pixels().zip(out.pixels_mut())) {
        let dr = (pw[0] as f32 - pb[0] as f32).clamp(0.0, 255.0);
        let dg = (pw[1] as f32 - pb[1] as f32).clamp(0.0, 255.0);
        let db = (pw[2] as f32 - pb[2] as f32).clamp(0.0, 255.0);
        let alpha = (1.0 - (dr + dg + db) / (3.0 * 255.0)).clamp(0.0, 1.0);
        if alpha <= 0.002 {
            *po = image::Rgba([0, 0, 0, 0]);
        } else {
            let r = (pb[0] as f32 / alpha).round().clamp(0.0, 255.0) as u8;
            let g = (pb[1] as f32 / alpha).round().clamp(0.0, 255.0) as u8;
            let b = (pb[2] as f32 / alpha).round().clamp(0.0, 255.0) as u8;
            let a = (alpha * 255.0).round().clamp(0.0, 255.0) as u8;
            *po = image::Rgba([r, g, b, a]);
        }
    }
    out
}

// ---------------------------------------------------------------------------
// Wall-clock extraction from conformance `clock_snapshot` JSON
// ---------------------------------------------------------------------------

fn extract_wall_clock_millis(val: &Value) -> i64 {
    if let Some(ms) = val
        .get("timestamp_millis")
        .or_else(|| val.get("epoch_millis"))
        .and_then(Value::as_i64)
    {
        return ms;
    }
    if let Some(ms) = val
        .get("timestamp_millis")
        .or_else(|| val.get("epoch_millis"))
        .and_then(Value::as_f64)
    {
        return ms.round() as i64;
    }
    if let Some(cont) = val.get("continuous_seconds").and_then(Value::as_f64) {
        return (cont * 1000.0).round() as i64;
    }
    if let Some(secs) = val.get("epoch_seconds").and_then(Value::as_i64) {
        return secs * 1000;
    }
    // Synthesize UTC epoch millis from explicit calendar fields if provided.
    let year = val.get("year").and_then(Value::as_i64).unwrap_or(1970);
    let month = val.get("month").and_then(Value::as_i64).unwrap_or(1);
    let day = val
        .get("day_of_month")
        .or_else(|| val.get("day"))
        .and_then(Value::as_i64)
        .unwrap_or(1);
    let hour = val.get("hour").and_then(Value::as_f64).unwrap_or(0.0);
    let minute = val.get("minute").and_then(Value::as_f64).unwrap_or(0.0);
    let second = val.get("second").and_then(Value::as_f64).unwrap_or(0.0);
    let days = days_from_civil(year, month, day);
    let tod_ms = ((hour * 3600.0 + minute * 60.0 + second) * 1000.0).round() as i64;
    days * 86_400_000 + tod_ms + val.get("millis").and_then(Value::as_i64).unwrap_or(0)
}

fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = if m > 2 { m - 3 } else { m + 9 };
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

// ---------------------------------------------------------------------------
// Conformance probe builders (matching CmpEngine.kt & Comparators.kt)
// ---------------------------------------------------------------------------

fn build_tree_json(state: &RcDocumentState) -> Value {
    let tracker = state.layout_tracker().borrow();
    let mut nodes = tracker.components.clone();
    nodes.sort_by_key(|c| c.id);
    let arr: Vec<Value> = nodes
        .into_iter()
        .map(|c| {
            let mut m = Map::new();
            m.insert("id".into(), json!(c.id));
            m.insert("kind".into(), json!(c.kind));
            m.insert("depth".into(), json!(c.depth));
            m.insert("x".into(), json!(clean_f32(c.x)));
            m.insert("y".into(), json!(clean_f32(c.y)));
            m.insert("width".into(), json!(clean_f32(c.width)));
            m.insert("height".into(), json!(clean_f32(c.height)));
            m.insert("isGone".into(), json!(c.visibility.is_gone()));
            m.insert("visibility".into(), json!(c.visibility.label()));
            if c.scroll_x.abs() > 1e-4 {
                m.insert("scroll_x".into(), json!(clean_f32(c.scroll_x)));
            }
            if c.scroll_y.abs() > 1e-4 {
                m.insert("scroll_y".into(), json!(clean_f32(c.scroll_y)));
            }
            Value::Object(m)
        })
        .collect();
    Value::Array(arr)
}

fn clean_f32(v: f32) -> f64 {
    if v.is_finite() { v as f64 } else { 0.0 }
}

fn resolve_target_id(state: &RcDocumentState, target: &str) -> (Option<i32>, bool) {
    if let Ok(n) = target.parse::<i32>() {
        return (Some(n), true);
    }
    (state.find_named_var(target).map(|v| v.id), false)
}

fn build_values_json(state: &RcDocumentState, req: &ValueRequests) -> Value {
    let doc = state.document();
    let rt = state.runtime().borrow();
    let mut root = Map::new();

    if !req.floats.is_empty() {
        let mut bucket = Map::new();
        for target in &req.floats {
            let (id_opt, is_numeric) = resolve_target_id(state, target);
            if let Some(id) = id_opt {
                if let Some(&v) = rt.floats.get(&id) {
                    bucket.insert(target.clone(), json!(clean_f32(v)));
                } else if is_numeric {
                    bucket.insert(target.clone(), Value::Null);
                }
            }
        }
        root.insert("floats".into(), Value::Object(bucket));
    }

    if !req.integers.is_empty() {
        let mut bucket = Map::new();
        for target in &req.integers {
            let (id_opt, is_numeric) = resolve_target_id(state, target);
            if let Some(id) = id_opt {
                if let Some(&v) = rt.integers.get(&id) {
                    bucket.insert(target.clone(), json!(v));
                } else if is_numeric {
                    bucket.insert(target.clone(), Value::Null);
                }
            }
        }
        root.insert("integers".into(), Value::Object(bucket));
    }

    if !req.texts.is_empty() {
        let mut bucket = Map::new();
        for target in &req.texts {
            let (id_opt, is_numeric) = resolve_target_id(state, target);
            if let Some(id) = id_opt {
                if let Some(v) = rt.texts.get(&id) {
                    bucket.insert(target.clone(), Value::String(v.clone()));
                } else if is_numeric {
                    bucket.insert(target.clone(), Value::Null);
                }
            }
        }
        root.insert("texts".into(), Value::Object(bucket));
    }

    if !req.colors.is_empty() {
        let mut bucket = Map::new();
        for target in &req.colors {
            let (id_opt, is_numeric) = resolve_target_id(state, target);
            if let Some(id) = id_opt {
                if let Some(&c) = rt.colors.get(&id) {
                    bucket.insert(target.clone(), json!(c as u64));
                } else if is_numeric {
                    // A color slot nothing has written reads as 0, as AndroidX
                    // `RemoteContext.getColor` (and the CMP player's `color(id)`) report it: a
                    // ColorExpression is evaluated in the paint pass, so in a document that never
                    // paints it its slot stays unset.
                    bucket.insert(target.clone(), json!(0u64));
                }
            }
        }
        root.insert("colors".into(), Value::Object(bucket));
    }

    if !req.matrices.is_empty() {
        let mut bucket = Map::new();
        for target in &req.matrices {
            let (id_opt, is_numeric) = resolve_target_id(state, target);
            if let Some(id) = id_opt {
                if let Some(m) = rt.computed_matrices.get(&id) {
                    let vals: Vec<Value> = m.iter().map(|&v| json!(clean_f32(v))).collect();
                    bucket.insert(target.clone(), Value::Array(vals));
                } else if let Some(mc) = doc.matrices.get(&id) {
                    let vals: Vec<Value> = mc
                        .values
                        .iter()
                        .map(|&w| json!(clean_f32(rt.resolve_word(w))))
                        .collect();
                    bucket.insert(target.clone(), Value::Array(vals));
                } else if is_numeric {
                    bucket.insert(target.clone(), Value::Null);
                }
            }
        }
        root.insert("matrices".into(), Value::Object(bucket));
    }

    if !req.float_arrays_dynamic.is_empty() {
        let mut bucket = Map::new();
        for target in &req.float_arrays_dynamic {
            let (id_opt, is_numeric) = resolve_target_id(state, target);
            if let Some(id) = id_opt {
                if let Some(arr) = rt.float_array_values(doc, id) {
                    let vals: Vec<Value> = arr.iter().map(|&v| json!(clean_f32(v))).collect();
                    bucket.insert(target.clone(), Value::Array(vals));
                } else if is_numeric {
                    bucket.insert(target.clone(), Value::Null);
                }
            }
        }
        root.insert("float_arrays_dynamic".into(), Value::Object(bucket));
    }

    if !req.float_arrays_data.is_empty() {
        let mut bucket = Map::new();
        for target in &req.float_arrays_data {
            let (id_opt, is_numeric) = resolve_target_id(state, target);
            if let Some(id) = id_opt {
                if let Some(words) = doc.float_lists.get(&id) {
                    let vals: Vec<Value> = words
                        .iter()
                        .map(|&w| json!(clean_f32(rt.resolve_word(w))))
                        .collect();
                    bucket.insert(target.clone(), Value::Array(vals));
                } else if let Some(dyn_list) = rt.dynamic_float_lists.get(&id) {
                    let vals: Vec<Value> = dyn_list.iter().map(|&v| json!(clean_f32(v))).collect();
                    bucket.insert(target.clone(), Value::Array(vals));
                } else if is_numeric {
                    bucket.insert(target.clone(), Value::Null);
                }
            }
        }
        root.insert("float_arrays_data".into(), Value::Object(bucket));
    }

    Value::Object(root)
}

fn build_records_json(state: &RcDocumentState) -> Value {
    let doc = state.document();
    let rt = state.runtime().borrow();
    let tracker = state.layout_tracker().borrow();
    let mut rec = Map::new();

    // ops:count
    rec.insert("ops_count".into(), json!(doc.linked_op_count));

    // ops:present / ops:absent / ops:counts (dual vocabulary: androidxClassName + stableName)
    let mut all_names: Vec<String> = Vec::with_capacity(doc.raw_opcodes.len() * 2 + 1);
    all_names.push("Header".to_string());
    for &op in &doc.raw_opcodes {
        let cls = opcode::androidx_class_name(op);
        let stable = opcode::stable_name(op);
        if !cls.is_empty() && cls != "Unknown" {
            all_names.push(cls.to_string());
            if !stable.is_empty() && stable != "Unknown" && stable != cls {
                all_names.push(stable.to_string());
            }
        } else if !stable.is_empty() && stable != "Unknown" {
            all_names.push(stable.to_string());
        }
    }
    let mut counts_map: HashMap<String, usize> = HashMap::new();
    let mut distinct_present: Vec<Value> = Vec::new();
    let mut seen_present: HashSet<String> = HashSet::new();
    for name in &all_names {
        *counts_map.entry(name.clone()).or_insert(0) += 1;
        if seen_present.insert(name.clone()) {
            distinct_present.push(Value::String(name.clone()));
        }
    }
    rec.insert("ops_present".into(), Value::Array(distinct_present));
    let counts_obj: Map<String, Value> =
        counts_map.into_iter().map(|(k, v)| (k, json!(v))).collect();
    rec.insert("ops_counts".into(), Value::Object(counts_obj));

    // ops:component_count & ops:distinct_ids
    let comp_count = tracker
        .components
        .iter()
        .filter(|c| c.kind != "RootLayoutComponent")
        .count();
    let comp_ids: Vec<i32> = tracker.components.iter().map(|c| c.id).collect();
    let unique_ids: HashSet<i32> = comp_ids.iter().copied().collect();
    rec.insert("component_count".into(), json!(comp_count));
    rec.insert(
        "distinct_ids".into(),
        json!(unique_ids.len() == comp_ids.len()),
    );

    // ops:total_glyphs
    let total_glyphs: usize = rt.text_runs.iter().map(|r| r.glyph_count).sum();
    rec.insert("total_glyphs".into(), json!(total_glyphs));

    // particles (first ParticleDefine system in wire order)
    if let Some(first_pd) = doc.particle_defines.first() {
        let snap = rt.particle_runtime.snapshot(first_pd.id);
        let rows: Vec<Value> = snap
            .into_iter()
            .map(|p| Value::Array(p.into_iter().map(|v| json!(clean_f32(v))).collect()))
            .collect();
        rec.insert("particles".into(), Value::Array(rows));
    }

    // draw_log:commands (portable vocabulary derived from wire stream, matching CmpEngine.drawLog)
    let draw_cmds: Vec<Value> = doc
        .raw_opcodes
        .iter()
        .filter_map(|&op| {
            let name = opcode::stable_name(op);
            if name == "PaintValues" {
                Some("paint".to_string())
            } else if let Some(rest) = name.strip_prefix("Matrix") {
                Some(lowercase_first(rest))
            } else if name.starts_with("Draw") || name.starts_with("Clip") {
                Some(lowercase_first(name))
            } else {
                None
            }
        })
        .map(Value::String)
        .collect();
    rec.insert("draw_log_commands".into(), Value::Array(draw_cmds));

    // records:components
    let drawn_components: Vec<Value> = doc
        .drawn_component_names
        .iter()
        .map(|&s| Value::String(s.to_string()))
        .collect();
    rec.insert("components".into(), Value::Array(drawn_components));

    // records:paths
    let mut paths_obj = Map::new();
    for &id in &doc.declared_path_ids {
        paths_obj.insert(id.to_string(), json!({ "present": true }));
    }
    rec.insert("paths".into(), Value::Object(paths_obj));

    // records:tweens
    let mut tweens_obj = Map::new();
    for &id in &doc.declared_tween_ids {
        tweens_obj.insert(id.to_string(), json!({ "present": true }));
    }
    rec.insert("tweens".into(), Value::Object(tweens_obj));

    // records:uniforms
    let mut uniforms_obj = Map::new();
    for shader in doc.shaders.values() {
        let mut names = Map::new();
        for (n, _) in &shader.float_uniforms {
            names.insert(n.clone(), Value::Bool(true));
        }
        for (n, _) in &shader.int_uniforms {
            names.insert(n.clone(), Value::Bool(true));
        }
        for (n, _) in &shader.bitmap_uniforms {
            names.insert(n.clone(), Value::Bool(true));
        }
        uniforms_obj.insert(shader.shader_id.to_string(), Value::Object(names));
    }
    rec.insert("uniforms".into(), Value::Object(uniforms_obj));

    // records:animation_specs
    let anim_specs: Vec<Value> = doc
        .animation_specs
        .iter()
        .map(|spec| {
            json!({
                "animationId": spec.animation_id,
                "animationEnabled": spec.is_enabled(),
                "motionDuration": clean_f32(rt.resolve_word(spec.motion_duration)),
                "motionEasingType": spec.motion_easing_type,
                "visibilityDuration": clean_f32(rt.resolve_word(spec.visibility_duration)),
                "visibilityEasingType": spec.visibility_easing_type,
                "enterAnimation": spec.enter_androidx_value(),
                "exitAnimation": spec.exit_androidx_value(),
            })
        })
        .collect();
    rec.insert("animation_specs".into(), Value::Array(anim_specs));

    // records:component_bindings
    let bindings: Vec<Value> = doc
        .component_bindings
        .iter()
        .enumerate()
        .map(|(idx, b)| match &b.spec {
            None => json!({
                "componentIndex": idx,
                "componentType": b.component_type,
                "usesDefaultSpec": true,
                "animationId": -1,
                "animationEnabled": true,
                "motionDuration": 300.0,
                "motionEasingType": 1,
                "visibilityDuration": 300.0,
                "visibilityEasingType": 1,
                "enterAnimation": 0,
                "exitAnimation": 1,
            }),
            Some(spec) => json!({
                "componentIndex": idx,
                "componentType": b.component_type,
                "usesDefaultSpec": false,
                "animationId": spec.animation_id,
                "animationEnabled": spec.is_enabled(),
                "motionDuration": clean_f32(rt.resolve_word(spec.motion_duration)),
                "motionEasingType": spec.motion_easing_type,
                "visibilityDuration": clean_f32(rt.resolve_word(spec.visibility_duration)),
                "visibilityEasingType": spec.visibility_easing_type,
                "enterAnimation": spec.enter_androidx_value(),
                "exitAnimation": spec.exit_androidx_value(),
                "componentAnimationId": spec.animation_id,
            }),
        })
        .collect();
    rec.insert("component_bindings".into(), Value::Array(bindings));

    // records:impulses
    let impulses: Vec<Value> = doc
        .impulse_records
        .iter()
        .map(|imp| {
            json!({
                "duration": clean_f32(imp.duration.as_f32()),
                "startAt": clean_f32(imp.start_at.as_f32()),
            })
        })
        .collect();
    rec.insert("impulses".into(), Value::Array(impulses));

    // records:semantics
    let semantics: Vec<Value> = doc
        .semantics_records
        .iter()
        .map(|sem| {
            json!({
                "contentDescriptionId": sem.content_description_id,
                "role": sem.role,
                "textId": sem.text_id,
                "stateDescriptionId": sem.state_description_id,
                "mode": sem.mode,
                "enabled": sem.enabled,
                "clickable": sem.clickable,
            })
        })
        .collect();
    rec.insert("semantics".into(), Value::Array(semantics));

    // trace:host_actions
    let host_actions: Vec<Value> = rt
        .host_actions
        .iter()
        .map(|a| {
            let val = match &a.value {
                RcHostActionValue::None => Value::Null,
                RcHostActionValue::Float(v) => json!(clean_f32(*v)),
                RcHostActionValue::Int(v) => json!(*v),
                RcHostActionValue::Text(s) => Value::String(s.clone()),
                RcHostActionValue::FloatList(list) => {
                    Value::Array(list.iter().map(|&v| json!(clean_f32(v))).collect())
                }
            };
            json!({ "name": a.name, "value": val })
        })
        .collect();
    rec.insert("host_actions".into(), Value::Array(host_actions));

    // records:anchor_runs & relation:anchor_runs
    let anchor_runs: Vec<Value> = rt
        .text_runs
        .iter()
        .filter(|r| r.glyphs.is_empty())
        .map(|r| {
            json!({
                "text": r.text,
                "x": clean_f32(r.draw_x),
                "y": clean_f32(r.draw_y),
            })
        })
        .collect();
    rec.insert("anchor_runs".into(), Value::Array(anchor_runs));

    // records:glyph_runs
    let glyph_runs: Vec<Value> = rt
        .text_runs
        .iter()
        .filter(|r| !r.glyphs.is_empty())
        .map(|r| {
            let xs: Vec<f32> = r.glyphs.iter().map(|g| g.0).collect();
            let ys: Vec<f32> = r.glyphs.iter().map(|g| g.1).collect();
            let rots: Vec<f32> = r.glyphs.iter().map(|g| g.2).collect();
            let mut m = Map::new();
            m.insert("text".into(), Value::String(r.text.clone()));
            m.insert("glyphCount".into(), json!(r.glyph_count));
            if let Some(rot) = shared_f32(&rots) {
                m.insert("allRotationsDeg".into(), json!(clean_f32(rot)));
            }
            if let Some(x) = shared_f32(&xs) {
                m.insert("allDeviceX".into(), json!(clean_f32(x)));
            }
            if let Some(y) = shared_f32(&ys) {
                m.insert("allDeviceY".into(), json!(clean_f32(y)));
            }
            m.insert("firstDeviceX".into(), json!(clean_f32(xs[0])));
            m.insert("firstDeviceY".into(), json!(clean_f32(ys[0])));
            m.insert(
                "deviceXOrder".into(),
                Value::String(order_label(&xs).into()),
            );
            m.insert(
                "deviceYOrder".into(),
                Value::String(order_label(&ys).into()),
            );
            Value::Object(m)
        })
        .collect();
    rec.insert("glyph_runs".into(), Value::Array(glyph_runs));

    // trace:branches
    if let Some(branches) = build_branches_json(doc, &rt) {
        rec.insert("branches".into(), branches);
    }

    Value::Object(rec)
}

fn build_branches_json(
    doc: &RcDocument,
    rt: &rc_player_gpui::state::RcRuntimeStore,
) -> Option<Value> {
    let mut ran_by_uid: HashMap<usize, bool> = HashMap::new();
    let mut entries = Vec::with_capacity(doc.conditional_tree.len());
    for meta in &doc.conditional_tree {
        let parent_ran = meta
            .parent_uid
            .map(|p| ran_by_uid.get(&p).copied().unwrap_or(false))
            .unwrap_or(true);
        let a = rt.resolve_word(meta.left);
        let b = rt.resolve_word(meta.right);
        let holds = if let Some(&v) = rt.branch_evaluations.get(&meta.uid) {
            v
        } else {
            match meta.cond_type {
                conditional::EQUAL => a == b,
                conditional::NOT_EQUAL => a != b,
                conditional::LESS_THAN => a < b,
                conditional::LESS_THAN_OR_EQUAL => a <= b,
                conditional::GREATER_THAN => a > b,
                conditional::GREATER_THAN_OR_EQUAL => a >= b,
                _ => return None,
            }
        };
        let ran = parent_ran && holds;
        ran_by_uid.insert(meta.uid, ran);
        let type_str = match meta.cond_type {
            conditional::EQUAL => "eq",
            conditional::NOT_EQUAL => "neq",
            conditional::LESS_THAN => "lt",
            conditional::LESS_THAN_OR_EQUAL => "lte",
            conditional::GREATER_THAN => "gt",
            conditional::GREATER_THAN_OR_EQUAL => "gte",
            _ => "changed",
        };
        entries.push(json!({
            "path": meta.path,
            "type": type_str,
            "a": clean_f32(a),
            "b": clean_f32(b),
            "executed": ran,
            "executedChildOps": if ran { meta.child_op_count } else { 0 },
        }));
    }
    Some(Value::Array(entries))
}

fn lowercase_first(s: &str) -> String {
    let mut chars = s.chars();
    match chars.next() {
        Some(c) => format!("{}{}", c.to_lowercase(), chars.as_str()),
        None => String::new(),
    }
}

const GLYPH_EPSILON: f32 = 1e-2;

fn shared_f32(vals: &[f32]) -> Option<f32> {
    let first = *vals.first()?;
    if vals.iter().all(|&v| (v - first).abs() <= GLYPH_EPSILON) {
        Some(first)
    } else {
        None
    }
}

fn order_label(vals: &[f32]) -> &'static str {
    if vals.len() < 2 {
        return "constant";
    }
    let mut all_inc = true;
    let mut all_dec = true;
    let mut all_const = true;
    for pair in vals.windows(2) {
        let d = pair[1] - pair[0];
        if d <= GLYPH_EPSILON {
            all_inc = false;
        }
        if d >= -GLYPH_EPSILON {
            all_dec = false;
        }
        if d.abs() > GLYPH_EPSILON {
            all_const = false;
        }
    }
    if all_const {
        "constant"
    } else if all_inc {
        "increasing"
    } else if all_dec {
        "decreasing"
    } else {
        "mixed"
    }
}
