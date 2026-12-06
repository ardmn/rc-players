//! Remote Compose canvas draw-command renderer for Rune.
//!
//! Converts `RcDrawCommand` streams into layered Rune `El` trees:
//! - Vector primitives (`DrawRect`, `DrawRoundRect`, `DrawCircle`, `DrawOval`, `DrawArc`,
//!   `DrawSector`, `DrawLine`, `DrawPath`, `DrawTweenPath`, `DrawMesh2D`) accumulate into
//!   GPU-rendered `rune::Shape`s with full 2D affine transforms, solid fills/strokes,
//!   `FillRule::NonZero`/`EvenOdd`, and linear/radial/sweep gradients.
//! - Text commands (`DrawText`, `DrawTextAnchored`) emit positioned Rune `text(...)` layers
//!   in exact paint order.
//! - Bitmap commands (`DrawBitmap`, `DrawBitmapScaled`) emit positioned Rune `pixels(...)` layers.
//! - Draft 3D extension commands (`Rc3DCommand`) rasterize through `rc_player_core::Rc3DEngine`
//!   and composite as RGBA `rune::Pixels`.

use std::sync::Arc;

use rc_player_core::expr::resolve_float;
use rc_player_core::model::*;
use rc_player_core::runtime::{eval_text_measure, tween_paths};
use rc_player_core::three_d::{Rc3DEngine, Rc3DMeshData};
use rc_player_core::wire::{FloatWord, path_cmd, text_measure};
use rune::shape::Gradient as ShapeGradient;
use rune::tok::TextStyle;
use rune::{Color, El, FillRule, LineCap, Path, Pixels, Shape, SurfaceFit, canvas, el, text};

use crate::state::{Affine2D, RcPlayerState, RcRuntimeStore, argb_to_color};

/// Renders a list of `RcDrawCommand`s into a layered Rune `El`.
///
/// When `content_children` are present (e.g. a wrap-content `Box` with background draw commands
/// whose `ComponentValue` references its laid-out bounds), the vector draw layer is rendered
/// via Rune's `canvas_with(|size, _| ...)` pinned behind the normal-flow children so Taffy
/// sizes the container naturally and the canvas receives the exact laid-out `[width, height]`.
pub fn render_canvas_commands(
    player: &RcPlayerState,
    commands: &[RcDrawCommand],
    width: f32,
    height: f32,
    component_ids: &[i32],
    content_children: Vec<El>,
) -> El {
    let has_only_vector_draws = !commands.is_empty() && !has_non_vector_commands(commands);
    if has_only_vector_draws {
        let doc = Arc::clone(&player.doc);
        let base_store = player.store.clone();
        let theme = player.theme;
        let unit_scale = player.unit_scale();
        let cmds = commands.to_vec();
        let comp_ids = component_ids.to_vec();

        let vec_layer = rune::canvas_with(move |size: [f32; 2], _t: f32| {
            let w = size[0].max(1.0);
            let h = size[1].max(1.0);
            let mut store = base_store.clone();
            let wire_w = w / unit_scale.max(1e-4);
            let wire_h = h / unit_scale.max(1e-4);
            for cv in &doc.component_values {
                if comp_ids.contains(&cv.component_id) {
                    match cv.value_type {
                        0 => {
                            store.floats.insert(cv.value_id, wire_w);
                        }
                        1 => {
                            store.floats.insert(cv.value_id, wire_h);
                        }
                        _ => {}
                    }
                }
            }
            let mut filter = -1;
            for op in &doc.eval_ops {
                store.execute_eval_op(op, &doc, theme, &mut filter, false, 0);
            }
            let mut b = VectorOnlyBuilder {
                doc: &doc,
                store,
                theme,
                matrix: Affine2D::IDENTITY.scale(unit_scale, unit_scale, 0.0, 0.0),
                matrix_stack: Vec::new(),
                shape: Shape::new(),
            };
            b.exec_commands(&cmds, 0);
            b.shape
        })
        .pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0));

        if content_children.is_empty() {
            return el().w_full().h_full().child(vec_layer);
        }
        let mut container = el().child(vec_layer);
        for child in content_children {
            container = container.child(child);
        }
        return container;
    }

    let unit_scale = player.unit_scale();
    let mut store = player.store.clone();
    // Populate ComponentValue width (0) / height (1) slots in wire units for this component.
    let wire_w = width / unit_scale.max(1e-4);
    let wire_h = height / unit_scale.max(1e-4);
    for cv in &player.doc.component_values {
        if component_ids.contains(&cv.component_id) {
            match cv.value_type {
                0 => {
                    store.floats.insert(cv.value_id, wire_w);
                }
                1 => {
                    store.floats.insert(cv.value_id, wire_h);
                }
                _ => {}
            }
        }
    }
    // Re-evaluate document eval_ops that may depend on those ComponentValue widths/heights.
    let mut filter = -1;
    for op in &player.doc.eval_ops {
        store.execute_eval_op(op, &player.doc, player.theme, &mut filter, false, 0);
    }

    let mut ctx = CanvasBuilder {
        player,
        store,
        width: width.max(1.0),
        height: height.max(1.0),
        unit_scale,
        matrix: Affine2D::IDENTITY.scale(unit_scale, unit_scale, 0.0, 0.0),
        matrix_stack: Vec::new(),
        current_shape: Shape::new(),
        layers: Vec::new(),
        content_children,
        drew_content: false,
        engine_3d: None,
    };

    ctx.exec_commands(commands, 0);
    ctx.flush_shape();

    // If DrawContent was never explicitly encountered, append any remaining content children.
    if !ctx.drew_content && !ctx.content_children.is_empty() {
        let children = std::mem::take(&mut ctx.content_children);
        ctx.layers.extend(children);
    }

    let mut container = el().w_full().h_full().clip_rounded(0.0);
    for layer in ctx.layers {
        container = container.child(layer);
    }
    container
}

fn has_non_vector_commands(commands: &[RcDrawCommand]) -> bool {
    commands.iter().any(|cmd| match cmd {
        RcDrawCommand::DrawText { .. }
        | RcDrawCommand::DrawTextAnchored { .. }
        | RcDrawCommand::DrawBitmap { .. }
        | RcDrawCommand::DrawBitmapScaled { .. }
        | RcDrawCommand::ThreeD(_) => true,
        RcDrawCommand::Conditional { body, .. } | RcDrawCommand::Loop { body, .. } => {
            has_non_vector_commands(body)
        }
        _ => false,
    })
}

struct VectorOnlyBuilder<'a> {
    doc: &'a RcDocument,
    store: RcRuntimeStore,
    theme: crate::state::RcThemeMode,
    matrix: Affine2D,
    matrix_stack: Vec<Affine2D>,
    shape: Shape,
}

impl<'a> VectorOnlyBuilder<'a> {
    fn resolve(&self, w: FloatWord) -> f32 {
        self.store.resolve_word_finite(w)
    }

    fn resolve_paint_color(&self, paint: &RcPaint) -> Color {
        let argb = self.store.resolve_color(paint.color_id, paint.color_argb);
        let mut c = argb_to_color(argb);
        let alpha = self.resolve(paint.alpha);
        if alpha.is_finite() {
            c.a = (c.a * alpha.clamp(0.0, 1.0)).clamp(0.0, 1.0);
        }
        c
    }

    fn resolve_paint_gradient(&self, paint: &RcPaint) -> Option<ShapeGradient> {
        let g = paint.gradient.as_ref()?;
        if g.color_words.is_empty() {
            return None;
        }
        let alpha = self.resolve(paint.alpha).clamp(0.0, 1.0);
        let n = g.color_words.len();
        let mut stops = Vec::with_capacity(n);
        for (i, &cw) in g.color_words.iter().enumerate() {
            let argb = if (g.color_register & (1u32 << i.min(31))) != 0 {
                self.store.colors.get(&cw).copied().unwrap_or(cw as u32)
            } else {
                cw as u32
            };
            let mut c = argb_to_color(argb);
            c.a *= alpha;
            let pos = if let Some(&sw) = g.stop_words.get(i) {
                self.resolve(sw).clamp(0.0, 1.0)
            } else if n > 1 {
                i as f32 / (n - 1) as f32
            } else {
                0.0
            };
            stops.push((pos, c));
        }
        match g.kind {
            0 if g.coord_words.len() >= 4 => {
                let p0 = self.matrix.map_point(
                    self.resolve(g.coord_words[0]),
                    self.resolve(g.coord_words[1]),
                );
                let p1 = self.matrix.map_point(
                    self.resolve(g.coord_words[2]),
                    self.resolve(g.coord_words[3]),
                );
                Some(ShapeGradient::linear(p0, p1, &stops))
            }
            1 if g.coord_words.len() >= 3 => {
                let center = self.matrix.map_point(
                    self.resolve(g.coord_words[0]),
                    self.resolve(g.coord_words[1]),
                );
                let radius = (self.resolve(g.coord_words[2]) * self.matrix.approx_scale()).max(1.0);
                Some(ShapeGradient::radial(center, radius, &stops))
            }
            _ => Some(ShapeGradient::linear_angle(0.0, &stops)),
        }
    }

    fn apply_path_paint(&mut self, path: &Path, rule: FillRule, paint: &RcPaint) {
        let do_fill = paint.style == 0 || paint.style == 2;
        let do_stroke = paint.style == 1 || paint.style == 2;
        if do_fill {
            let shape = std::mem::replace(&mut self.shape, Shape::new());
            self.shape = if let Some(grad) = self.resolve_paint_gradient(paint) {
                shape.fill_path_gradient_with(path, rule, grad)
            } else {
                let color = self.resolve_paint_color(paint);
                shape.fill_path_with(path, rule, color)
            };
        }
        if do_stroke {
            let sw = (self.resolve(paint.stroke_width) * self.matrix.approx_scale()).max(0.5);
            let color = self.resolve_paint_color(paint);
            let cap = CanvasBuilder::paint_cap(paint);
            let shape = std::mem::replace(&mut self.shape, Shape::new());
            self.shape = shape.stroke_path(path, sw, cap, color);
        }
    }

    fn exec_commands(&mut self, commands: &[RcDrawCommand], depth: usize) {
        if depth > 16 {
            return;
        }
        for cmd in commands {
            match cmd {
                RcDrawCommand::MatrixSave => self.matrix_stack.push(self.matrix),
                RcDrawCommand::MatrixRestore => {
                    if let Some(prev) = self.matrix_stack.pop() {
                        self.matrix = prev;
                    }
                }
                RcDrawCommand::MatrixTranslate { dx, dy } => {
                    let dx = self.resolve(*dx);
                    let dy = self.resolve(*dy);
                    self.matrix = self.matrix.translate(dx, dy);
                }
                RcDrawCommand::MatrixScale { sx, sy, px, py } => {
                    let sx = self.resolve(*sx);
                    let sy = self.resolve(*sy);
                    let px = self.resolve(*px);
                    let py = self.resolve(*py);
                    self.matrix = self.matrix.scale(sx, sy, px, py);
                }
                RcDrawCommand::MatrixRotate { angle, px, py } => {
                    let deg = self.resolve(*angle);
                    let px = self.resolve(*px);
                    let py = self.resolve(*py);
                    self.matrix = self.matrix.rotate_deg(deg, px, py);
                }
                RcDrawCommand::MatrixSkew { kx, ky } => {
                    let kx = self.resolve(*kx);
                    let ky = self.resolve(*ky);
                    self.matrix = self.matrix.skew(kx, ky);
                }
                RcDrawCommand::DrawRect {
                    left,
                    top,
                    right,
                    bottom,
                    paint,
                } => {
                    let p = build_rect_path(
                        self.matrix,
                        self.resolve(*left),
                        self.resolve(*top),
                        self.resolve(*right),
                        self.resolve(*bottom),
                    );
                    self.apply_path_paint(&p, FillRule::NonZero, paint);
                }
                RcDrawCommand::DrawRoundRect {
                    left,
                    top,
                    right,
                    bottom,
                    rx,
                    ry,
                    paint,
                } => {
                    let p = build_round_rect_path(
                        self.matrix,
                        self.resolve(*left),
                        self.resolve(*top),
                        self.resolve(*right),
                        self.resolve(*bottom),
                        self.resolve(*rx).max(0.0),
                        self.resolve(*ry).max(0.0),
                    );
                    self.apply_path_paint(&p, FillRule::NonZero, paint);
                }
                RcDrawCommand::DrawCircle {
                    cx,
                    cy,
                    radius,
                    paint,
                } => {
                    let cx = self.resolve(*cx);
                    let cy = self.resolve(*cy);
                    let r = self.resolve(*radius).max(0.0);
                    if r > 0.0 {
                        let p = build_oval_path(self.matrix, cx - r, cy - r, cx + r, cy + r);
                        self.apply_path_paint(&p, FillRule::NonZero, paint);
                    }
                }
                RcDrawCommand::DrawOval {
                    left,
                    top,
                    right,
                    bottom,
                    paint,
                } => {
                    let p = build_oval_path(
                        self.matrix,
                        self.resolve(*left),
                        self.resolve(*top),
                        self.resolve(*right),
                        self.resolve(*bottom),
                    );
                    self.apply_path_paint(&p, FillRule::NonZero, paint);
                }
                RcDrawCommand::DrawArc {
                    left,
                    top,
                    right,
                    bottom,
                    start_angle,
                    sweep_angle,
                    paint,
                } => {
                    let p = build_arc_path(
                        self.matrix,
                        self.resolve(*left),
                        self.resolve(*top),
                        self.resolve(*right),
                        self.resolve(*bottom),
                        self.resolve(*start_angle),
                        self.resolve(*sweep_angle),
                        false,
                    );
                    self.apply_path_paint(&p, FillRule::NonZero, paint);
                }
                RcDrawCommand::DrawSector {
                    left,
                    top,
                    right,
                    bottom,
                    start_angle,
                    sweep_angle,
                    paint,
                } => {
                    let p = build_arc_path(
                        self.matrix,
                        self.resolve(*left),
                        self.resolve(*top),
                        self.resolve(*right),
                        self.resolve(*bottom),
                        self.resolve(*start_angle),
                        self.resolve(*sweep_angle),
                        true,
                    );
                    self.apply_path_paint(&p, FillRule::NonZero, paint);
                }
                RcDrawCommand::DrawLine {
                    x1,
                    y1,
                    x2,
                    y2,
                    paint,
                } => {
                    let p1 = self.matrix.map_point(self.resolve(*x1), self.resolve(*y1));
                    let p2 = self.matrix.map_point(self.resolve(*x2), self.resolve(*y2));
                    let sw =
                        (self.resolve(paint.stroke_width) * self.matrix.approx_scale()).max(0.5);
                    let color = self.resolve_paint_color(paint);
                    let cap = CanvasBuilder::paint_cap(paint);
                    let shape = std::mem::replace(&mut self.shape, Shape::new());
                    self.shape = shape.line(p1, p2, sw, cap, color);
                }
                RcDrawCommand::DrawPath { path_id, paint } => {
                    if let Some(rc_path) = self
                        .store
                        .computed_paths
                        .get(path_id)
                        .or_else(|| self.doc.paths.get(path_id))
                        .cloned()
                    {
                        let (p, rule) = build_rc_path(self.matrix, &self.store, &rc_path);
                        self.apply_path_paint(&p, rule, paint);
                    }
                }
                RcDrawCommand::DrawTweenPath {
                    path1_id,
                    path2_id,
                    tween,
                    paint,
                    ..
                } => {
                    let p1 = self
                        .store
                        .computed_paths
                        .get(path1_id)
                        .or_else(|| self.doc.paths.get(path1_id))
                        .cloned();
                    let p2 = self
                        .store
                        .computed_paths
                        .get(path2_id)
                        .or_else(|| self.doc.paths.get(path2_id))
                        .cloned();
                    if let (Some(a), Some(b)) = (p1, p2) {
                        let t = self.resolve(*tween);
                        let floats_ref = &self.store.floats;
                        let resolve = |w: FloatWord| resolve_float(w, floats_ref);
                        let blended = tween_paths(-1, &a, &b, t, &resolve);
                        let (p, rule) = build_rc_path(self.matrix, &self.store, &blended);
                        self.apply_path_paint(&p, rule, paint);
                    }
                }
                RcDrawCommand::EvalOp(op) => {
                    let mut filter = -1;
                    self.store.execute_eval_op(
                        op,
                        self.doc,
                        self.theme,
                        &mut filter,
                        false,
                        depth + 1,
                    );
                }
                RcDrawCommand::Conditional {
                    uid,
                    cond_type,
                    left,
                    right,
                    body,
                } => {
                    if self
                        .store
                        .evaluate_conditional(*uid, *cond_type, *left, *right)
                    {
                        self.exec_commands(body, depth + 1);
                    }
                }
                RcDrawCommand::Loop {
                    index_id,
                    from,
                    step,
                    until,
                    body,
                } => {
                    let from_v = self.resolve(*from);
                    let step_v = self.resolve(*step);
                    let until_v = self.resolve(*until);
                    if step_v.abs() < 1e-6 {
                        continue;
                    }
                    let mut cur = from_v;
                    let mut iters = 0;
                    while iters < 2048
                        && ((step_v > 0.0 && cur < until_v) || (step_v < 0.0 && cur > until_v))
                    {
                        self.store.floats.insert(*index_id, cur);
                        self.store.integers.insert(*index_id, cur as i32);
                        self.exec_commands(body, depth + 1);
                        cur += step_v;
                        iters += 1;
                    }
                }
                _ => {}
            }
        }
    }
}

fn build_rect_path(matrix: Affine2D, l: f32, t: f32, r: f32, b: f32) -> Path {
    Path::new()
        .move_to(matrix.map_point(l, t))
        .line_to(matrix.map_point(r, t))
        .line_to(matrix.map_point(r, b))
        .line_to(matrix.map_point(l, b))
        .close()
}

fn build_round_rect_path(
    matrix: Affine2D,
    l: f32,
    t: f32,
    r: f32,
    b: f32,
    rx: f32,
    ry: f32,
) -> Path {
    let w = (r - l).max(0.0);
    let h = (b - t).max(0.0);
    let rx = rx.min(w * 0.5);
    let ry = ry.min(h * 0.5);
    if rx <= 0.01 && ry <= 0.01 {
        return build_rect_path(matrix, l, t, r, b);
    }
    const K: f32 = 0.552_284_8;
    let kx = rx * K;
    let ky = ry * K;
    let m = |x, y| matrix.map_point(x, y);
    Path::new()
        .move_to(m(l + rx, t))
        .line_to(m(r - rx, t))
        .cubic_to(m(r - rx + kx, t), m(r, t + ry - ky), m(r, t + ry))
        .line_to(m(r, b - ry))
        .cubic_to(m(r, b - ry + ky), m(r - rx + kx, b), m(r - rx, b))
        .line_to(m(l + rx, b))
        .cubic_to(m(l + rx - kx, b), m(l, b - ry + ky), m(l, b - ry))
        .line_to(m(l, t + ry))
        .cubic_to(m(l, t + ry - ky), m(l + rx - kx, t), m(l + rx, t))
        .close()
}

fn build_oval_path(matrix: Affine2D, l: f32, t: f32, r: f32, b: f32) -> Path {
    let cx = (l + r) * 0.5;
    let cy = (t + b) * 0.5;
    let rx = (r - l).abs() * 0.5;
    let ry = (b - t).abs() * 0.5;
    const K: f32 = 0.552_284_8;
    let kx = rx * K;
    let ky = ry * K;
    let m = |x, y| matrix.map_point(x, y);
    Path::new()
        .move_to(m(cx + rx, cy))
        .cubic_to(m(cx + rx, cy + ky), m(cx + kx, cy + ry), m(cx, cy + ry))
        .cubic_to(m(cx - kx, cy + ry), m(cx - rx, cy + ky), m(cx - rx, cy))
        .cubic_to(m(cx - rx, cy - ky), m(cx - kx, cy - ry), m(cx, cy - ry))
        .cubic_to(m(cx + kx, cy - ry), m(cx + rx, cy - ky), m(cx + rx, cy))
        .close()
}

#[allow(clippy::too_many_arguments)]
fn build_arc_path(
    matrix: Affine2D,
    l: f32,
    t: f32,
    r: f32,
    b: f32,
    start_deg: f32,
    sweep_deg: f32,
    closed_sector: bool,
) -> Path {
    let cx = (l + r) * 0.5;
    let cy = (t + b) * 0.5;
    let rx = (r - l).abs() * 0.5;
    let ry = (b - t).abs() * 0.5;
    let steps = ((sweep_deg.abs() / 6.0).ceil() as usize).clamp(4, 96);
    let start_rad = start_deg.to_radians();
    let sweep_rad = sweep_deg.to_radians();
    let mut p = Path::new();
    if closed_sector {
        p = p.move_to(matrix.map_point(cx, cy));
    }
    for i in 0..=steps {
        let a = start_rad + sweep_rad * (i as f32 / steps as f32);
        let pt = matrix.map_point(cx + a.cos() * rx, cy + a.sin() * ry);
        p = if i == 0 && !closed_sector {
            p.move_to(pt)
        } else {
            p.line_to(pt)
        };
    }
    if closed_sector {
        p = p.close();
    }
    p
}

/// Moves to `start` when a segment follows a close: Rune would continue from the last point.
fn reopen(path: Path, start: Option<[f32; 2]>) -> Path {
    match start {
        Some(start) => path.move_to(start),
        None => path,
    }
}

/// Decodes AndroidX `PathData` words into a Rune path in canvas coordinates.
///
/// Every segment after a move repeats the current point before its own operands, in the layout
/// AndroidX [`FloatsToPath`](https://cs.android.com/androidx/platform/frameworks/support/+/androidx-main:compose/remote/remote-player-core/src/main/java/androidx/compose/remote/player/core/platform/FloatsToPath.java)
/// reads. A segment after a close starts at the closed contour's origin, as in SVG 2 and Skia.
/// `DONE` or a truncated segment ends the path and keeps every complete segment before it.
fn build_rc_path(matrix: Affine2D, store: &RcRuntimeStore, rc_path: &RcPath) -> (Path, FillRule) {
    let rule = if rc_path.even_odd {
        FillRule::EvenOdd
    } else {
        FillRule::NonZero
    };
    let point = |x, y| matrix.map_point(store.resolve_word_finite(x), store.resolve_word_finite(y));
    let mut path = Path::new();
    let mut words = rc_path.words.as_slice();
    let mut subpath_start = None;
    let mut restart_at = None;
    while let Some((tag, operands)) = words.split_first() {
        let command = tag.path_command();
        match (command, operands) {
            (Some(path_cmd::MOVE), [x, y, rest @ ..]) => {
                let start = point(*x, *y);
                subpath_start = Some(start);
                restart_at = None;
                path = path.move_to(start);
                words = rest;
            }
            (Some(path_cmd::LINE), [_, _, x, y, rest @ ..]) => {
                path = reopen(path, restart_at.take()).line_to(point(*x, *y));
                words = rest;
            }
            (Some(path_cmd::QUADRATIC), [_, _, cx, cy, x, y, rest @ ..]) => {
                path = reopen(path, restart_at.take()).quad_to(point(*cx, *cy), point(*x, *y));
                words = rest;
            }
            (Some(path_cmd::CONIC), [_, _, cx, cy, x, y, _weight, rest @ ..]) => {
                // Rune has no conic, so the weight is ignored.
                path = reopen(path, restart_at.take()).quad_to(point(*cx, *cy), point(*x, *y));
                words = rest;
            }
            (Some(path_cmd::CUBIC), [_, _, c1x, c1y, c2x, c2y, x, y, rest @ ..]) => {
                path = reopen(path, restart_at.take()).cubic_to(
                    point(*c1x, *c1y),
                    point(*c2x, *c2y),
                    point(*x, *y),
                );
                words = rest;
            }
            (Some(path_cmd::CLOSE), _) => {
                path = path.close();
                restart_at = subpath_start;
                words = operands;
            }
            (
                Some(
                    path_cmd::DONE
                    | path_cmd::MOVE
                    | path_cmd::LINE
                    | path_cmd::QUADRATIC
                    | path_cmd::CONIC
                    | path_cmd::CUBIC,
                ),
                _,
            ) => break,
            _ => words = operands,
        }
    }
    (path, rule)
}

struct CanvasBuilder<'a> {
    player: &'a RcPlayerState,
    store: RcRuntimeStore,
    width: f32,
    height: f32,
    unit_scale: f32,
    matrix: Affine2D,
    matrix_stack: Vec<Affine2D>,
    current_shape: Shape,
    layers: Vec<El>,
    content_children: Vec<El>,
    drew_content: bool,
    engine_3d: Option<Rc3DEngine>,
}

impl<'a> CanvasBuilder<'a> {
    fn flush_shape(&mut self) {
        if !self.current_shape.is_empty() {
            let shape = std::mem::replace(&mut self.current_shape, Shape::new());
            let layer = canvas(shape)
                .absolute(0.0, 0.0)
                .w(self.width)
                .h(self.height);
            self.layers.push(layer);
        }
    }

    fn resolve(&self, w: FloatWord) -> f32 {
        self.store.resolve_word_finite(w)
    }

    fn resolve_paint_color(&self, paint: &RcPaint) -> Color {
        let argb = self.store.resolve_color(paint.color_id, paint.color_argb);
        let mut c = argb_to_color(argb);
        let alpha = self.resolve(paint.alpha);
        if alpha.is_finite() {
            c.a = (c.a * alpha.clamp(0.0, 1.0)).clamp(0.0, 1.0);
        }
        c
    }

    fn resolve_paint_gradient(&self, paint: &RcPaint) -> Option<ShapeGradient> {
        let g = paint.gradient.as_ref()?;
        if g.color_words.is_empty() {
            return None;
        }
        let alpha = self.resolve(paint.alpha).clamp(0.0, 1.0);
        let n = g.color_words.len();
        let mut stops = Vec::with_capacity(n);
        for (i, &cw) in g.color_words.iter().enumerate() {
            let argb = if (g.color_register & (1u32 << i.min(31))) != 0 {
                self.store.colors.get(&cw).copied().unwrap_or(cw as u32)
            } else {
                cw as u32
            };
            let mut c = argb_to_color(argb);
            c.a *= alpha;
            let pos = if let Some(&sw) = g.stop_words.get(i) {
                self.resolve(sw).clamp(0.0, 1.0)
            } else if n > 1 {
                i as f32 / (n - 1) as f32
            } else {
                0.0
            };
            stops.push((pos, c));
        }

        match g.kind {
            0 if g.coord_words.len() >= 4 => {
                let p0 = self.matrix.map_point(
                    self.resolve(g.coord_words[0]),
                    self.resolve(g.coord_words[1]),
                );
                let p1 = self.matrix.map_point(
                    self.resolve(g.coord_words[2]),
                    self.resolve(g.coord_words[3]),
                );
                Some(ShapeGradient::linear(p0, p1, &stops))
            }
            1 if g.coord_words.len() >= 3 => {
                let center = self.matrix.map_point(
                    self.resolve(g.coord_words[0]),
                    self.resolve(g.coord_words[1]),
                );
                let radius = (self.resolve(g.coord_words[2]) * self.matrix.approx_scale()).max(1.0);
                Some(ShapeGradient::radial(center, radius, &stops))
            }
            _ => Some(ShapeGradient::linear_angle(0.0, &stops)),
        }
    }

    fn paint_cap(paint: &RcPaint) -> LineCap {
        match paint.stroke_cap {
            1 => LineCap::Round,
            _ => LineCap::Butt,
        }
    }

    fn apply_path_paint(&mut self, path: &Path, rule: FillRule, paint: &RcPaint) {
        let do_fill = paint.style == 0 || paint.style == 2;
        let do_stroke = paint.style == 1 || paint.style == 2;

        if do_fill {
            let shape = std::mem::replace(&mut self.current_shape, Shape::new());
            self.current_shape = if let Some(grad) = self.resolve_paint_gradient(paint) {
                shape.fill_path_gradient_with(path, rule, grad)
            } else {
                let color = self.resolve_paint_color(paint);
                shape.fill_path_with(path, rule, color)
            };
        }
        if do_stroke {
            let sw = (self.resolve(paint.stroke_width) * self.matrix.approx_scale()).max(0.5);
            let color = self.resolve_paint_color(paint);
            let cap = Self::paint_cap(paint);
            let shape = std::mem::replace(&mut self.current_shape, Shape::new());
            self.current_shape = shape.stroke_path(path, sw, cap, color);
        }
    }

    fn exec_commands(&mut self, commands: &[RcDrawCommand], depth: usize) {
        if depth > 16 {
            return;
        }
        for cmd in commands {
            self.exec_command(cmd, depth);
        }
    }

    fn exec_command(&mut self, cmd: &RcDrawCommand, depth: usize) {
        match cmd {
            RcDrawCommand::MatrixSave => {
                self.matrix_stack.push(self.matrix);
            }
            RcDrawCommand::MatrixRestore => {
                if let Some(prev) = self.matrix_stack.pop() {
                    self.matrix = prev;
                }
            }
            RcDrawCommand::MatrixTranslate { dx, dy } => {
                let dx = self.resolve(*dx);
                let dy = self.resolve(*dy);
                self.matrix = self.matrix.translate(dx, dy);
            }
            RcDrawCommand::MatrixScale { sx, sy, px, py } => {
                let sx = self.resolve(*sx);
                let sy = self.resolve(*sy);
                let px = self.resolve(*px);
                let py = self.resolve(*py);
                self.matrix = self.matrix.scale(sx, sy, px, py);
            }
            RcDrawCommand::MatrixRotate { angle, px, py } => {
                let deg = self.resolve(*angle);
                let px = self.resolve(*px);
                let py = self.resolve(*py);
                self.matrix = self.matrix.rotate_deg(deg, px, py);
            }
            RcDrawCommand::MatrixSkew { kx, ky } => {
                let kx = self.resolve(*kx);
                let ky = self.resolve(*ky);
                self.matrix = self.matrix.skew(kx, ky);
            }
            RcDrawCommand::ClipRect { .. }
            | RcDrawCommand::ClipPath { .. }
            | RcDrawCommand::MatrixFromPath { .. }
            | RcDrawCommand::MatrixFromMesh2D { .. }
            | RcDrawCommand::DrawToBitmap { .. } => {}
            RcDrawCommand::DrawRect {
                left,
                top,
                right,
                bottom,
                paint,
            } => {
                let l = self.resolve(*left);
                let t = self.resolve(*top);
                let r = self.resolve(*right);
                let b = self.resolve(*bottom);
                let path = self.rect_path(l, t, r, b);
                self.apply_path_paint(&path, FillRule::NonZero, paint);
            }
            RcDrawCommand::DrawRoundRect {
                left,
                top,
                right,
                bottom,
                rx,
                ry,
                paint,
            } => {
                let l = self.resolve(*left);
                let t = self.resolve(*top);
                let r = self.resolve(*right);
                let b = self.resolve(*bottom);
                let rx = self.resolve(*rx).max(0.0);
                let ry = self.resolve(*ry).max(0.0);
                let path = self.round_rect_path(l, t, r, b, rx, ry);
                self.apply_path_paint(&path, FillRule::NonZero, paint);
            }
            RcDrawCommand::DrawCircle {
                cx,
                cy,
                radius,
                paint,
            } => {
                let cx = self.resolve(*cx);
                let cy = self.resolve(*cy);
                let r = self.resolve(*radius).max(0.0);
                if r > 0.0 {
                    let path = self.oval_path(cx - r, cy - r, cx + r, cy + r);
                    self.apply_path_paint(&path, FillRule::NonZero, paint);
                }
            }
            RcDrawCommand::DrawOval {
                left,
                top,
                right,
                bottom,
                paint,
            } => {
                let l = self.resolve(*left);
                let t = self.resolve(*top);
                let r = self.resolve(*right);
                let b = self.resolve(*bottom);
                let path = self.oval_path(l, t, r, b);
                self.apply_path_paint(&path, FillRule::NonZero, paint);
            }
            RcDrawCommand::DrawArc {
                left,
                top,
                right,
                bottom,
                start_angle,
                sweep_angle,
                paint,
            } => {
                let l = self.resolve(*left);
                let t = self.resolve(*top);
                let r = self.resolve(*right);
                let b = self.resolve(*bottom);
                let start = self.resolve(*start_angle);
                let sweep = self.resolve(*sweep_angle);
                let path = self.arc_path(l, t, r, b, start, sweep, false);
                self.apply_path_paint(&path, FillRule::NonZero, paint);
            }
            RcDrawCommand::DrawSector {
                left,
                top,
                right,
                bottom,
                start_angle,
                sweep_angle,
                paint,
            } => {
                let l = self.resolve(*left);
                let t = self.resolve(*top);
                let r = self.resolve(*right);
                let b = self.resolve(*bottom);
                let start = self.resolve(*start_angle);
                let sweep = self.resolve(*sweep_angle);
                let path = self.arc_path(l, t, r, b, start, sweep, true);
                self.apply_path_paint(&path, FillRule::NonZero, paint);
            }
            RcDrawCommand::DrawLine {
                x1,
                y1,
                x2,
                y2,
                paint,
            } => {
                let p1 = self.matrix.map_point(self.resolve(*x1), self.resolve(*y1));
                let p2 = self.matrix.map_point(self.resolve(*x2), self.resolve(*y2));
                let sw = (self.resolve(paint.stroke_width) * self.matrix.approx_scale()).max(0.5);
                let color = self.resolve_paint_color(paint);
                let cap = Self::paint_cap(paint);
                let shape = std::mem::replace(&mut self.current_shape, Shape::new());
                self.current_shape = shape.line(p1, p2, sw, cap, color);
            }
            RcDrawCommand::DrawPath { path_id, paint } => {
                if let Some(rc_path) = self
                    .store
                    .computed_paths
                    .get(path_id)
                    .or_else(|| self.player.doc.paths.get(path_id))
                    .cloned()
                {
                    let (path, rule) = build_rc_path(self.matrix, &self.store, &rc_path);
                    self.apply_path_paint(&path, rule, paint);
                }
            }
            RcDrawCommand::DrawTweenPath {
                path1_id,
                path2_id,
                tween,
                paint,
                ..
            } => {
                let p1 = self
                    .store
                    .computed_paths
                    .get(path1_id)
                    .or_else(|| self.player.doc.paths.get(path1_id))
                    .cloned();
                let p2 = self
                    .store
                    .computed_paths
                    .get(path2_id)
                    .or_else(|| self.player.doc.paths.get(path2_id))
                    .cloned();
                if let (Some(a), Some(b)) = (p1, p2) {
                    let t = self.resolve(*tween);
                    let floats_ref = &self.store.floats;
                    let resolve = |w: FloatWord| resolve_float(w, floats_ref);
                    let blended = tween_paths(-1, &a, &b, t, &resolve);
                    let (path, rule) = build_rc_path(self.matrix, &self.store, &blended);
                    self.apply_path_paint(&path, rule, paint);
                }
            }
            RcDrawCommand::DrawText {
                text_id,
                start,
                end,
                x,
                y,
                paint,
                ..
            } => {
                let Some(full) = self.store.texts.get(text_id).cloned() else {
                    return;
                };
                let chars: Vec<char> = full.chars().collect();
                let s = (*start).max(0) as usize;
                let e = if *end < 0 || (*end as usize) > chars.len() {
                    chars.len()
                } else {
                    *end as usize
                };
                let slice: String = if s < e {
                    chars[s..e].iter().collect()
                } else {
                    String::new()
                };
                if slice.is_empty() {
                    return;
                }
                let font_size = (self.resolve(paint.text_size) * self.unit_scale).max(1.0);
                let pos = self.matrix.map_point(self.resolve(*x), self.resolve(*y));
                let color = self.resolve_paint_color(paint);
                self.flush_shape();
                // Canvas DrawText y is baseline; approximate top as y - 0.8 * font_size.
                let top = pos[1] - font_size * 0.8;
                let label = text(slice)
                    .font(TextStyle::new(font_size, 400.0))
                    .color(color)
                    .absolute(pos[0], top);
                self.layers.push(label);
            }
            RcDrawCommand::DrawTextAnchored {
                text_id,
                x,
                y,
                pan_x,
                pan_y,
                paint,
                ..
            } => {
                let Some(content) = self.store.texts.get(text_id).cloned() else {
                    return;
                };
                if content.is_empty() {
                    return;
                }
                let font_size = (self.resolve(paint.text_size) * self.unit_scale).max(1.0);
                let px = self.resolve(*pan_x);
                let py = self.resolve(*pan_y);
                let pos = self.matrix.map_point(self.resolve(*x), self.resolve(*y));
                let color = self.resolve_paint_color(paint);

                let est_w = eval_text_measure(&content, font_size, text_measure::WIDTH);
                let est_h = eval_text_measure(&content, font_size, text_measure::HEIGHT);
                // pan_x in [-1, 1]: -1 = left-aligned, 0 = centered, 1 = right-aligned.
                let draw_x = pos[0] - est_w * (px + 1.0) * 0.5;
                let draw_y = pos[1] - est_h * (py + 1.0) * 0.5;

                self.flush_shape();
                let label = text(content)
                    .font(TextStyle::new(font_size, 400.0))
                    .color(color)
                    .absolute(draw_x, draw_y);
                self.layers.push(label);
            }
            RcDrawCommand::DrawBitmap {
                image_id,
                left,
                top,
                right,
                bottom,
                paint,
            } => {
                if let Some(pixels) = self.player.bitmaps.get(image_id) {
                    let l = self.resolve(*left);
                    let t = self.resolve(*top);
                    let r = self.resolve(*right);
                    let b = self.resolve(*bottom);
                    let p0 = self.matrix.map_point(l, t);
                    let p1 = self.matrix.map_point(r, b);
                    let w = (p1[0] - p0[0]).abs().max(1.0);
                    let h = (p1[1] - p0[1]).abs().max(1.0);
                    let alpha = self.resolve(paint.alpha).clamp(0.0, 1.0);
                    self.flush_shape();
                    let img = el()
                        .absolute(p0[0].min(p1[0]), p0[1].min(p1[1]))
                        .size(w, h)
                        .pixels_fit(pixels, SurfaceFit::Fill)
                        .opacity(alpha);
                    self.layers.push(img);
                }
            }
            RcDrawCommand::DrawBitmapScaled {
                image_id,
                dst_left,
                dst_top,
                dst_right,
                dst_bottom,
                scale_type,
                paint,
                ..
            } => {
                if let Some(pixels) = self.player.bitmaps.get(image_id) {
                    let l = self.resolve(*dst_left);
                    let t = self.resolve(*dst_top);
                    let r = self.resolve(*dst_right);
                    let b = self.resolve(*dst_bottom);
                    let p0 = self.matrix.map_point(l, t);
                    let p1 = self.matrix.map_point(r, b);
                    let w = (p1[0] - p0[0]).abs().max(1.0);
                    let h = (p1[1] - p0[1]).abs().max(1.0);
                    let fit = match *scale_type {
                        6 | 7 => SurfaceFit::Fill,
                        _ => SurfaceFit::Fit,
                    };
                    let alpha = self.resolve(paint.alpha).clamp(0.0, 1.0);
                    self.flush_shape();
                    let img = el()
                        .absolute(p0[0].min(p1[0]), p0[1].min(p1[1]))
                        .size(w, h)
                        .pixels_fit(pixels, fit)
                        .opacity(alpha);
                    self.layers.push(img);
                }
            }
            RcDrawCommand::AddMesh2D(spec) => {
                self.store.expand_mesh2d(spec, &self.player.doc);
            }
            RcDrawCommand::DrawMesh2D { mesh_id, paint, .. } => {
                if let Some(geom) = self.store.computed_meshes_2d.get(mesh_id).cloned() {
                    let fallback = self.resolve_paint_color(paint);
                    let mut shape = std::mem::replace(&mut self.current_shape, Shape::new());
                    let vcount = geom.positions.len() / 2;
                    for &[i0, i1, i2] in geom.indices.as_chunks::<3>().0 {
                        if i0 < vcount && i1 < vcount && i2 < vcount {
                            let p0 = self
                                .matrix
                                .map_point(geom.positions[i0 * 2], geom.positions[i0 * 2 + 1]);
                            let p1 = self
                                .matrix
                                .map_point(geom.positions[i1 * 2], geom.positions[i1 * 2 + 1]);
                            let p2 = self
                                .matrix
                                .map_point(geom.positions[i2 * 2], geom.positions[i2 * 2 + 1]);
                            let c = geom
                                .colors
                                .get(i0)
                                .map(|&argb| argb_to_color(argb))
                                .unwrap_or(fallback);
                            shape = shape.fill(vec![p0, p1, p2], c);
                        }
                    }
                    self.current_shape = shape;
                }
            }
            RcDrawCommand::DrawContent => {
                self.drew_content = true;
                self.flush_shape();
                let children = std::mem::take(&mut self.content_children);
                self.layers.extend(children);
            }
            RcDrawCommand::EvalOp(op) => {
                let mut filter = -1;
                self.store.execute_eval_op(
                    op,
                    &self.player.doc,
                    self.player.theme,
                    &mut filter,
                    true,
                    depth + 1,
                );
            }
            RcDrawCommand::Conditional {
                uid,
                cond_type,
                left,
                right,
                body,
            } => {
                if self
                    .store
                    .evaluate_conditional(*uid, *cond_type, *left, *right)
                {
                    self.exec_commands(body, depth + 1);
                }
            }
            RcDrawCommand::Loop {
                index_id,
                from,
                step,
                until,
                body,
            } => {
                let from_v = self.resolve(*from);
                let step_v = self.resolve(*step);
                let until_v = self.resolve(*until);
                if step_v.abs() < 1e-6 {
                    return;
                }
                let mut cur = from_v;
                let mut iters = 0;
                while iters < 2048
                    && ((step_v > 0.0 && cur < until_v) || (step_v < 0.0 && cur > until_v))
                {
                    self.store.floats.insert(*index_id, cur);
                    self.store.integers.insert(*index_id, cur as i32);
                    self.exec_commands(body, depth + 1);
                    cur += step_v;
                    iters += 1;
                }
            }
            RcDrawCommand::FunctionCall { id, args } => {
                if let Some(fdef) = self.player.doc.functions.get(id).cloned() {
                    let arg_vals: Vec<f32> = args.iter().map(|&w| self.resolve(w)).collect();
                    let saved: Vec<(i32, Option<f32>)> = fdef
                        .arg_ids
                        .iter()
                        .map(|&aid| (aid, self.store.floats.get(&aid).copied()))
                        .collect();
                    for (&aid, &val) in fdef.arg_ids.iter().zip(arg_vals.iter()) {
                        self.store.floats.insert(aid, val);
                    }
                    self.exec_commands(&fdef.draw_body, depth + 1);
                    for (aid, prev) in saved {
                        if let Some(v) = prev {
                            self.store.floats.insert(aid, v);
                        } else {
                            self.store.floats.remove(&aid);
                        }
                    }
                }
            }
            RcDrawCommand::ThreeD(cmd_3d) => {
                self.exec_3d_command(cmd_3d);
            }
            RcDrawCommand::DrawTextOnPath { .. }
            | RcDrawCommand::DrawTextOnCircle { .. }
            | RcDrawCommand::DrawBitmapFontText { .. }
            | RcDrawCommand::DrawBitmapFontTextOnPath { .. }
            | RcDrawCommand::DrawBitmapTextAnchored { .. }
            | RcDrawCommand::Impulse { .. }
            | RcDrawCommand::ParticleReseed { .. }
            | RcDrawCommand::ParticleLoop { .. }
            | RcDrawCommand::ParticleCompare { .. }
            | RcDrawCommand::RunAction { .. } => {}
        }
    }

    fn exec_3d_command(&mut self, cmd: &Rc3DCommand) {
        let w = (self.width.ceil() as usize).clamp(1, 2048);
        let h = (self.height.ceil() as usize).clamp(1, 2048);
        let orbit = self.player.orbit_3d;
        let wireframe = self.player.wireframe_3d;
        let engine = self.engine_3d.get_or_insert_with(|| {
            let mut e = Rc3DEngine::new();
            e.begin_pass(w, h, orbit, wireframe);
            e
        });

        match cmd {
            Rc3DCommand::DefineMesh {
                id,
                indices,
                verts,
                normals,
                uv,
            } => {
                engine.define_mesh(
                    *id,
                    Arc::new(Rc3DMeshData {
                        indices: indices.clone(),
                        verts: verts.clone(),
                        normals: normals.clone(),
                        uv: (!uv.is_empty()).then(|| uv.clone()),
                    }),
                );
            }
            Rc3DCommand::SetCamera {
                projection,
                proj_params,
                view_params,
            } => {
                let p: Vec<f32> = proj_params
                    .iter()
                    .map(|&w| self.store.resolve_word_finite(w))
                    .collect();
                let v: Vec<f32> = view_params
                    .iter()
                    .map(|&w| self.store.resolve_word_finite(w))
                    .collect();
                engine.set_camera(*projection, &p, &v);
            }
            Rc3DCommand::MatrixOp { sub, args } => {
                let a: Vec<f32> = args
                    .iter()
                    .map(|&w| self.store.resolve_word_finite(w))
                    .collect();
                engine.matrix_op(*sub, &a);
            }
            Rc3DCommand::SetLights {
                types,
                colors,
                params,
            } => {
                let p: Vec<f32> = params
                    .iter()
                    .map(|&w| self.store.resolve_word_finite(w))
                    .collect();
                engine.set_lights(types, colors, &p);
            }
            Rc3DCommand::SetTexture { bitmap_id } => {
                let tex = self
                    .player
                    .textures_3d
                    .get(bitmap_id)
                    .cloned()
                    .map(Arc::new);
                engine.set_texture(tex);
            }
            Rc3DCommand::DrawMesh {
                mesh_id,
                mode,
                paint,
            } => {
                let argb = self.store.resolve_color(paint.color_id, paint.color_argb);
                engine.set_base_color(argb);
                if let Some(comp) = engine.draw_mesh_to_bgra(*mesh_id, *mode) {
                    let mut rgba = comp.pixels_bgra;
                    for px in rgba.as_chunks_mut::<4>().0 {
                        px.swap(0, 2);
                    }
                    let pixels = Pixels::from_rgba(comp.width, comp.height, rgba);
                    let (l, t, r, b) = comp.pixel_rect;
                    self.flush_shape();
                    let layer = el()
                        .absolute(l as f32, t as f32)
                        .size((r - l) as f32, (b - t) as f32)
                        .pixels_fit(&pixels, SurfaceFit::Fill);
                    self.layers.push(layer);
                }
            }
            Rc3DCommand::PaintState { .. }
            | Rc3DCommand::VectorExpression { .. }
            | Rc3DCommand::MeshExpression { .. }
            | Rc3DCommand::MeshPrimitive { .. } => {}
        }
    }

    fn rect_path(&self, l: f32, t: f32, r: f32, b: f32) -> Path {
        Path::new()
            .move_to(self.matrix.map_point(l, t))
            .line_to(self.matrix.map_point(r, t))
            .line_to(self.matrix.map_point(r, b))
            .line_to(self.matrix.map_point(l, b))
            .close()
    }

    fn round_rect_path(&self, l: f32, t: f32, r: f32, b: f32, rx: f32, ry: f32) -> Path {
        let w = (r - l).max(0.0);
        let h = (b - t).max(0.0);
        let rx = rx.min(w * 0.5);
        let ry = ry.min(h * 0.5);
        if rx <= 0.01 && ry <= 0.01 {
            return self.rect_path(l, t, r, b);
        }
        // Standard cubic Bezier kappa for 90-degree quarter-ellipse.
        const K: f32 = 0.552_284_8;
        let kx = rx * K;
        let ky = ry * K;
        let m = |x, y| self.matrix.map_point(x, y);
        Path::new()
            .move_to(m(l + rx, t))
            .line_to(m(r - rx, t))
            .cubic_to(m(r - rx + kx, t), m(r, t + ry - ky), m(r, t + ry))
            .line_to(m(r, b - ry))
            .cubic_to(m(r, b - ry + ky), m(r - rx + kx, b), m(r - rx, b))
            .line_to(m(l + rx, b))
            .cubic_to(m(l + rx - kx, b), m(l, b - ry + ky), m(l, b - ry))
            .line_to(m(l, t + ry))
            .cubic_to(m(l, t + ry - ky), m(l + rx - kx, t), m(l + rx, t))
            .close()
    }

    fn oval_path(&self, l: f32, t: f32, r: f32, b: f32) -> Path {
        let cx = (l + r) * 0.5;
        let cy = (t + b) * 0.5;
        let rx = (r - l).abs() * 0.5;
        let ry = (b - t).abs() * 0.5;
        const K: f32 = 0.552_284_8;
        let kx = rx * K;
        let ky = ry * K;
        let m = |x, y| self.matrix.map_point(x, y);
        Path::new()
            .move_to(m(cx + rx, cy))
            .cubic_to(m(cx + rx, cy + ky), m(cx + kx, cy + ry), m(cx, cy + ry))
            .cubic_to(m(cx - kx, cy + ry), m(cx - rx, cy + ky), m(cx - rx, cy))
            .cubic_to(m(cx - rx, cy - ky), m(cx - kx, cy - ry), m(cx, cy - ry))
            .cubic_to(m(cx + kx, cy - ry), m(cx + rx, cy - ky), m(cx + rx, cy))
            .close()
    }

    #[allow(clippy::too_many_arguments)]
    fn arc_path(
        &self,
        l: f32,
        t: f32,
        r: f32,
        b: f32,
        start_deg: f32,
        sweep_deg: f32,
        closed_sector: bool,
    ) -> Path {
        let cx = (l + r) * 0.5;
        let cy = (t + b) * 0.5;
        let rx = (r - l).abs() * 0.5;
        let ry = (b - t).abs() * 0.5;
        let steps = ((sweep_deg.abs() / 6.0).ceil() as usize).clamp(4, 96);
        let start_rad = start_deg.to_radians();
        let sweep_rad = sweep_deg.to_radians();
        let mut p = Path::new();
        if closed_sector {
            p = p.move_to(self.matrix.map_point(cx, cy));
        }
        for i in 0..=steps {
            let a = start_rad + sweep_rad * (i as f32 / steps as f32);
            let pt = self.matrix.map_point(cx + a.cos() * rx, cy + a.sin() * ry);
            p = if i == 0 && !closed_sector {
                p.move_to(pt)
            } else {
                p.line_to(pt)
            };
        }
        if closed_sector {
            p = p.close();
        }
        p
    }
}

#[cfg(test)]
mod path_tests {
    use super::*;

    fn wire_path(segments: &[(i32, &[f32])]) -> RcPath {
        let mut words = Vec::new();
        for &(command, operands) in segments {
            words.push(FloatWord::path_command_word(command));
            words.extend(operands.iter().copied().map(FloatWord::literal));
        }
        RcPath {
            id: 1,
            even_odd: true,
            words,
        }
    }

    /// Decodes `rc_path` with literal operands and no canvas transform.
    fn decode(rc_path: &RcPath) -> (Path, FillRule) {
        let store = RcRuntimeStore::from_doc(&RcDocument::default(), 0);
        build_rc_path(Affine2D::IDENTITY, &store, rc_path)
    }

    #[test]
    fn wire_segments_skip_the_repeated_start_point() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::QUADRATIC, &[8.0, 3.0, 10.0, 4.0, 8.0, 6.0]),
            (path_cmd::CONIC, &[8.0, 6.0, 10.0, 9.0, 8.0, 10.0, 1.0]),
            (
                path_cmd::CUBIC,
                &[8.0, 10.0, 6.0, 10.0, 4.0, 12.0, 2.0, 10.0],
            ),
            (path_cmd::DONE, &[]),
        ]);

        let (actual, _) = decode(&rc_path);

        let expected = Path::from_svg("M2 3 L8 3 Q10 4 8 6 Q10 9 8 10 C6 10 4 12 2 10");
        assert_eq!(actual, expected);
    }

    #[test]
    fn repeated_start_point_operands_are_not_drawn() {
        let not_the_current_point = 99.0;
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (
                path_cmd::LINE,
                &[not_the_current_point, not_the_current_point, 8.0, 3.0],
            ),
            (path_cmd::CLOSE, &[]),
            (
                path_cmd::LINE,
                &[not_the_current_point, not_the_current_point, 6.0, 8.0],
            ),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3 Z M2 3 L6 8"));
    }

    #[test]
    fn segment_after_close_starts_at_the_contour_origin() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::LINE, &[8.0, 3.0, 8.0, 6.0]),
            (path_cmd::CLOSE, &[]),
            (path_cmd::LINE, &[2.0, 3.0, 6.0, 8.0]),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3 L8 6 Z M2 3 L6 8"));
    }

    #[test]
    fn segments_are_mapped_through_the_canvas_matrix() {
        let (dx, dy) = (10.0, 20.0);
        let translate = Affine2D::IDENTITY.translate(dx, dy);
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
        ]);
        let store = RcRuntimeStore::from_doc(&RcDocument::default(), 0);

        let (actual, _) = build_rc_path(translate, &store, &rc_path);

        assert_eq!(actual, Path::from_svg("M12 23 L18 23"));
    }

    #[test]
    fn even_odd_flag_selects_the_fill_rule() {
        let rc_path = wire_path(&[(path_cmd::MOVE, &[2.0, 3.0])]);

        let (_, rule) = decode(&rc_path);

        assert_eq!(rule, FillRule::EvenOdd);
    }

    #[test]
    fn move_after_close_starts_at_the_move_point() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::CLOSE, &[]),
            (path_cmd::MOVE, &[5.0, 5.0]),
            (path_cmd::LINE, &[5.0, 5.0, 6.0, 8.0]),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3 Z M5 5 L6 8"));
    }

    #[test]
    fn truncated_path_retains_the_complete_prefix() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::CUBIC, &[8.0, 3.0, 2.0, 3.0]),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3"));
    }
}
