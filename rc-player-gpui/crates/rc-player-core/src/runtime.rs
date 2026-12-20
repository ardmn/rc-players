//! Stateful runtime engines for Remote Compose operations:
//! matrices, parametric/tweened paths, 2D meshes, particle systems, float/spring animations,
//! impulse timelines, touch expressions, wall-clock calendar attributes, bitmap fonts, and
//! deterministic Ahem text metrics.

use std::collections::HashMap;
use std::f32::consts::PI;

use crate::expr::{JavaRandom, eval_float_expr_with_resolver, resolve_float};
use crate::model::*;
use crate::wire::{
    FloatWord, float_op, mesh2d, path_cmd, path_expr, system_var, text_measure, touch_stop,
};

// ---------------------------------------------------------------------------
// Matrix evaluator (AndroidX MatrixOperations postfix stream + MatrixVectorMath)
// ---------------------------------------------------------------------------

pub fn identity_4x4() -> [f32; 16] {
    let mut m = [0.0f32; 16];
    m[0] = 1.0;
    m[5] = 1.0;
    m[10] = 1.0;
    m[15] = 1.0;
    m
}

pub fn multiply_4x4(a: &[f32; 16], b: &[f32; 16]) -> [f32; 16] {
    let mut out = [0.0f32; 16];
    for row in 0..4 {
        for col in 0..4 {
            let mut sum = 0.0f32;
            for inner in 0..4 {
                sum += a[row * 4 + inner] * b[inner * 4 + col];
            }
            out[row * 4 + col] = sum;
        }
    }
    out
}

fn rotation_x(degrees: f32) -> [f32; 16] {
    let mut m = identity_4x4();
    let rad = degrees * PI / 180.0;
    let c = rad.cos();
    let s = rad.sin();
    m[5] = c;
    m[6] = -s;
    m[9] = s;
    m[10] = c;
    m
}

fn rotation_y(degrees: f32) -> [f32; 16] {
    let mut m = identity_4x4();
    let rad = degrees * PI / 180.0;
    let c = rad.cos();
    let s = rad.sin();
    m[0] = c;
    m[2] = s;
    m[8] = -s;
    m[10] = c;
    m
}

fn rotation_z(degrees: f32) -> [f32; 16] {
    let mut m = identity_4x4();
    let rad = degrees * PI / 180.0;
    let c = rad.cos();
    let s = rad.sin();
    m[0] = c;
    m[1] = -s;
    m[4] = s;
    m[5] = c;
    m
}

fn translation_4x4(x: f32, y: f32, z: f32) -> [f32; 16] {
    let mut m = identity_4x4();
    m[3] = x;
    m[7] = y;
    m[11] = z;
    m
}

fn pivot_rotation_z(px: f32, py: f32, degrees: f32) -> [f32; 16] {
    let mut m = rotation_z(degrees);
    let c = m[0];
    let s = m[4];
    m[3] = px * (1.0 - c) + py * s;
    m[7] = py * (1.0 - c) - px * s;
    m
}

fn axis_rotation(x: f32, y: f32, z: f32, degrees: f32) -> [f32; 16] {
    let len_sq = x * x + y * y + z * z;
    if len_sq == 0.0 {
        return identity_4x4();
    }
    let len = len_sq.sqrt();
    let (ux, uy, uz) = (x / len, y / len, z / len);
    let rad = degrees * PI / 180.0;
    let c = rad.cos();
    let s = rad.sin();
    let omc = 1.0 - c;
    let mut m = identity_4x4();
    m[0] = c + ux * ux * omc;
    m[1] = ux * uy * omc - uz * s;
    m[2] = ux * uz * omc + uy * s;
    m[4] = uy * ux * omc + uz * s;
    m[5] = c + uy * uy * omc;
    m[6] = uy * uz * omc - ux * s;
    m[8] = uz * ux * omc - uy * s;
    m[9] = uz * uy * omc + ux * s;
    m[10] = c + uz * uz * omc;
    m
}

fn projection_4x4(fov_deg: f32, aspect: f32, near: f32, far: f32) -> [f32; 16] {
    let f = 1.0 / (fov_deg * PI / 360.0).tan();
    let range_inv = 1.0 / (near - far);
    let mut m = [0.0f32; 16];
    m[0] = f / aspect;
    m[5] = f;
    m[10] = (far + near) * range_inv;
    m[11] = -1.0;
    m[14] = 2.0 * far * near * range_inv;
    m
}

pub fn evaluate_matrix_expr(words: &[FloatWord], resolve: &impl Fn(FloatWord) -> f32) -> [f32; 16] {
    let values: Vec<f32> = words
        .iter()
        .map(|&w| {
            if w.matrix_operator().is_some() {
                w.as_f32()
            } else {
                resolve(w)
            }
        })
        .collect();
    let mut matrices = [identity_4x4(); 10];
    let mut idx: usize = 0;

    for (i, &w) in words.iter().enumerate() {
        let Some(op) = w.matrix_operator() else {
            continue;
        };
        let get = |back: usize| -> f32 {
            i.checked_sub(back)
                .and_then(|j| values.get(j).copied())
                .unwrap_or(0.0)
        };
        match op {
            1 => {
                if idx + 1 < matrices.len() {
                    idx += 1;
                    matrices[idx] = identity_4x4();
                }
            }
            2 => matrices[idx] = multiply_4x4(&matrices[idx], &rotation_x(get(1))),
            3 => matrices[idx] = multiply_4x4(&matrices[idx], &rotation_y(get(1))),
            4 => matrices[idx] = multiply_4x4(&matrices[idx], &rotation_z(get(1))),
            5 => matrices[idx] = multiply_4x4(&matrices[idx], &translation_4x4(get(1), 0.0, 0.0)),
            6 => matrices[idx] = multiply_4x4(&matrices[idx], &translation_4x4(0.0, get(1), 0.0)),
            7 => matrices[idx] = multiply_4x4(&matrices[idx], &translation_4x4(0.0, 0.0, get(1))),
            8 => {
                matrices[idx] = multiply_4x4(&matrices[idx], &translation_4x4(get(2), get(1), 0.0))
            }
            9 => {
                matrices[idx] =
                    multiply_4x4(&matrices[idx], &translation_4x4(get(3), get(2), get(1)))
            }
            10 => matrices[idx][0] *= get(1),
            11 => matrices[idx][5] *= get(1),
            12 => matrices[idx][10] *= get(1),
            13 => {
                matrices[idx][0] *= get(2);
                matrices[idx][5] *= get(1);
                matrices[idx][10] *= 0.0;
            }
            14 => {
                matrices[idx][0] *= get(3);
                matrices[idx][5] *= get(2);
                matrices[idx][10] *= get(1);
            }
            15 => {
                if idx > 0 {
                    matrices[idx - 1] = multiply_4x4(&matrices[idx - 1], &matrices[idx]);
                    idx -= 1;
                }
            }
            16 => {
                let r = pivot_rotation_z(get(2), get(1), get(3));
                matrices[idx] = multiply_4x4(&r, &matrices[idx]);
            }
            17 => {
                let r = axis_rotation(get(3), get(2), get(1), get(4));
                matrices[idx] = multiply_4x4(&r, &matrices[idx]);
            }
            18 => {
                let p = projection_4x4(get(4), get(3), get(2), get(1));
                matrices[idx] = multiply_4x4(&matrices[idx], &p);
            }
            _ => {}
        }
    }
    matrices[0]
}

pub fn matrix_constant_to_4x4(
    mc: &RcMatrixConstant,
    resolve: &impl Fn(FloatWord) -> f32,
) -> [f32; 16] {
    let mut m = identity_4x4();
    match mc.values.len() {
        16 => {
            for (i, &w) in mc.values.iter().enumerate() {
                m[i] = resolve(w);
            }
        }
        9 => {
            let v: Vec<f32> = mc.values.iter().map(|&w| resolve(w)).collect();
            m[0] = v[0];
            m[1] = v[1];
            m[3] = v[2];
            m[4] = v[3];
            m[5] = v[4];
            m[6] = v[5];
            m[8] = v[6];
            m[9] = v[7];
            m[10] = v[8];
            m[11] = 0.0;
            m[12] = 0.0;
            m[13] = 0.0;
            m[14] = 0.0;
            m[15] = 1.0;
        }
        _ => {}
    }
    m
}

pub fn eval_matrix_vector_math(
    math_type: u16,
    matrix: &[f32; 16],
    inputs: &[f32],
    output_len: usize,
) -> Vec<f32> {
    let mut output = vec![0.0f32; output_len];
    if math_type == 0 {
        for (row, out) in output.iter_mut().enumerate().take(4) {
            let mut result = matrix[3 + row * 4];
            for (col, &val) in inputs.iter().enumerate().take(4) {
                result += matrix[col + row * 4] * val;
            }
            *out = result;
        }
    } else {
        let mut input4 = [0.0f32; 4];
        input4[3] = 1.0;
        for (i, &val) in inputs.iter().enumerate().take(4) {
            input4[i] = val;
        }
        let mut output4 = [0.0f32; 4];
        for (row, out) in output4.iter_mut().enumerate() {
            for (col, &val) in input4.iter().enumerate() {
                *out += matrix[col + row * 4] * val;
            }
        }
        let w = output4[3];
        for (i, out) in output.iter_mut().enumerate().take(4) {
            *out = output4[i] / w;
        }
    }
    output
}

// ---------------------------------------------------------------------------
// Path expression generator, tweening, combining & arc-length sampling
// ---------------------------------------------------------------------------

fn encode_path_cmd(cmd: i32) -> FloatWord {
    FloatWord::path_command_word(cmd)
}

#[allow(clippy::too_many_arguments)]
pub fn generate_path_expr(
    id: i32,
    flags: i32,
    min: f32,
    max: f32,
    count_f: f32,
    expr_x: &[FloatWord],
    expr_y: &[FloatWord],
    resolve: &impl Fn(FloatWord) -> f32,
    float_arrays: &HashMap<i32, Vec<f32>>,
    rng: &mut JavaRandom,
) -> RcPath {
    let even_odd = ((flags & path_expr::WINDING_MASK) >> 24) == 1;
    let count = count_f as i32;
    if count < 1 {
        return RcPath {
            id,
            even_odd,
            words: Vec::new(),
        };
    }
    let count = (count as usize).min(4096);
    let is_loop = (flags & path_expr::LOOP) != 0;
    let step = if is_loop {
        (max - min) / count as f32
    } else if count > 1 {
        (max - min) / (count - 1) as f32
    } else {
        0.0
    };

    let mut xs = vec![0.0f32; count];
    let mut ys = vec![0.0f32; count];

    if (flags & path_expr::POLAR) != 0 {
        let cx = expr_y.first().copied().map(resolve).unwrap_or(0.0);
        let cy = expr_y.get(1).copied().map(resolve).unwrap_or(0.0);
        for i in 0..count {
            let angle = min + i as f32 * step;
            let radius =
                eval_float_expr_with_resolver(expr_x, resolve, float_arrays, &[angle], rng);
            xs[i] = cx + radius * angle.cos();
            ys[i] = cy + radius * angle.sin();
        }
    } else {
        for i in 0..count {
            let v = min + i as f32 * step;
            xs[i] = eval_float_expr_with_resolver(expr_x, resolve, float_arrays, &[v], rng);
            ys[i] = eval_float_expr_with_resolver(expr_y, resolve, float_arrays, &[v], rng);
        }
    }

    let mode = flags & 0x6;
    let words = match mode {
        path_expr::LINEAR => build_linear_path(&xs, &ys, is_loop),
        path_expr::MONOTONIC => build_curved_path(&xs, &ys, is_loop, true),
        _ => build_curved_path(&xs, &ys, is_loop, false),
    };
    RcPath {
        id,
        even_odd,
        words,
    }
}

fn build_linear_path(xs: &[f32], ys: &[f32], is_loop: bool) -> Vec<FloatWord> {
    let mut w = Vec::new();
    if xs.is_empty() {
        return w;
    }
    w.push(encode_path_cmd(path_cmd::MOVE));
    w.push(FloatWord::literal(xs[0]));
    w.push(FloatWord::literal(ys[0]));
    if xs.len() == 1 && !is_loop {
        return w;
    }
    let segs = if is_loop { xs.len() } else { xs.len() - 1 };
    for from in 0..segs {
        let to = (from + 1) % xs.len();
        w.push(encode_path_cmd(path_cmd::CUBIC));
        w.push(FloatWord::literal(xs[from]));
        w.push(FloatWord::literal(ys[from]));
        w.push(FloatWord::literal(xs[to]));
        w.push(FloatWord::literal(ys[to]));
        w.push(FloatWord::literal(xs[to]));
        w.push(FloatWord::literal(ys[to]));
    }
    if is_loop {
        w.push(encode_path_cmd(path_cmd::CLOSE));
    }
    w
}

fn build_curved_path(xs: &[f32], ys: &[f32], is_loop: bool, monotonic: bool) -> Vec<FloatWord> {
    let mut w = Vec::new();
    if xs.is_empty() {
        return w;
    }
    w.push(encode_path_cmd(path_cmd::MOVE));
    w.push(FloatWord::literal(xs[0]));
    w.push(FloatWord::literal(ys[0]));
    if xs.len() == 1 && !is_loop {
        return w;
    }
    let segs = if is_loop { xs.len() } else { xs.len() - 1 };
    let mut lengths = vec![0.0f32; segs];
    let mut x_slopes = vec![0.0f32; segs];
    let mut y_slopes = vec![0.0f32; segs];
    for from in 0..segs {
        let to = (from + 1) % xs.len();
        let dx = xs[to] - xs[from];
        let dy = ys[to] - ys[from];
        let dist = dx.hypot(dy).max(1e-12);
        lengths[from] = dist;
        x_slopes[from] = dx / dist;
        y_slopes[from] = dy / dist;
    }
    let x_tan = if monotonic {
        monotonic_tangents(&x_slopes, &lengths, is_loop)
    } else {
        smooth_tangents(&x_slopes, &lengths, is_loop)
    };
    let y_tan = if monotonic {
        monotonic_tangents(&y_slopes, &lengths, is_loop)
    } else {
        smooth_tangents(&y_slopes, &lengths, is_loop)
    };
    for from in 0..segs {
        let to = (from + 1) % xs.len();
        let scale = lengths[from] / 3.0;
        w.push(encode_path_cmd(path_cmd::CUBIC));
        w.push(FloatWord::literal(xs[from] + x_tan[from] * scale));
        w.push(FloatWord::literal(ys[from] + y_tan[from] * scale));
        w.push(FloatWord::literal(xs[to] - x_tan[to] * scale));
        w.push(FloatWord::literal(ys[to] - y_tan[to] * scale));
        w.push(FloatWord::literal(xs[to]));
        w.push(FloatWord::literal(ys[to]));
    }
    if is_loop {
        w.push(encode_path_cmd(path_cmd::CLOSE));
    }
    w
}

fn smooth_tangents(slopes: &[f32], lengths: &[f32], is_loop: bool) -> Vec<f32> {
    let count = if is_loop {
        slopes.len()
    } else {
        slopes.len() + 1
    };
    let mut tan = vec![0.0f32; count];
    if is_loop {
        for (i, slot) in tan.iter_mut().enumerate().take(count) {
            let prev = (i + slopes.len() - 1) % slopes.len();
            let next = i % slopes.len();
            *slot = (lengths[prev] * slopes[next] + lengths[next] * slopes[prev])
                / (lengths[prev] + lengths[next]);
        }
    } else {
        tan[0] = slopes[0];
        tan[count - 1] = *slopes.last().unwrap_or(&0.0);
        for i in 1..count - 1 {
            tan[i] = (lengths[i - 1] * slopes[i] + lengths[i] * slopes[i - 1])
                / (lengths[i - 1] + lengths[i]);
        }
    }
    tan
}

fn monotonic_tangents(slopes: &[f32], lengths: &[f32], is_loop: bool) -> Vec<f32> {
    let segs = slopes.len();
    let count = if is_loop { segs } else { segs + 1 };
    let mut tan = vec![0.0f32; count];
    for (i, slot) in tan.iter_mut().enumerate().take(count) {
        let prev = (i + segs - 1) % segs;
        let next = i % segs;
        *slot = if !is_loop && i == 0 {
            slopes[0]
        } else if !is_loop && i == count - 1 {
            *slopes.last().unwrap_or(&0.0)
        } else if slopes[prev] == 0.0
            || slopes[next] == 0.0
            || slopes[prev].signum() != slopes[next].signum()
        {
            0.0
        } else {
            let w1 = 2.0 * lengths[next] + lengths[prev];
            let w2 = lengths[next] + 2.0 * lengths[prev];
            (w1 + w2) / (w1 / slopes[prev] + w2 / slopes[next])
        };
    }
    for i in 0..segs {
        if slopes[i] == 0.0 {
            tan[i] = 0.0;
            tan[(i + 1) % count] = 0.0;
        } else {
            let a = tan[i] / slopes[i];
            let b = tan[(i + 1) % count] / slopes[i];
            let sq = a * a + b * b;
            if sq > 9.0 {
                let s = 3.0 / sq.sqrt();
                tan[i] = s * a * slopes[i];
                tan[(i + 1) % count] = s * b * slopes[i];
            }
        }
    }
    tan
}

/// Linearly interpolates two paths that have matching command streams (AndroidX `PathTween`).
pub fn tween_paths(
    out_id: i32,
    p1: &RcPath,
    p2: &RcPath,
    tween: f32,
    resolve: &impl Fn(FloatWord) -> f32,
) -> RcPath {
    let t = if tween.is_finite() { tween } else { 0.0 };
    if p1.words.len() != p2.words.len() {
        return RcPath {
            id: out_id,
            even_odd: p1.even_odd,
            words: if t < 0.5 {
                p1.words.clone()
            } else {
                p2.words.clone()
            },
        };
    }
    let mut words = Vec::with_capacity(p1.words.len());
    for (&w1, &w2) in p1.words.iter().zip(p2.words.iter()) {
        if w1.path_command().is_some() {
            words.push(w1);
        } else {
            let a = resolve(w1);
            let b = resolve(w2);
            words.push(FloatWord::literal(a + (b - a) * t));
        }
    }
    RcPath {
        id: out_id,
        even_odd: p1.even_odd,
        words,
    }
}

/// Combines two paths (UNION concatenates subpaths; XOR toggles even-odd; fallback preserves first).
pub fn combine_paths(out_id: i32, p1: &RcPath, p2: &RcPath, op: u8) -> RcPath {
    match op {
        // 0 = DIFFERENCE, 1 = INTERSECT, 2 = REVERSE_DIFFERENCE, 3 = UNION, 4 = XOR
        3 => {
            let mut words = p1.words.clone();
            words.extend_from_slice(&p2.words);
            RcPath {
                id: out_id,
                even_odd: p1.even_odd,
                words,
            }
        }
        4 => {
            let mut words = p1.words.clone();
            words.extend_from_slice(&p2.words);
            RcPath {
                id: out_id,
                even_odd: true,
                words,
            }
        }
        2 => RcPath {
            id: out_id,
            even_odd: p2.even_odd,
            words: p2.words.clone(),
        },
        _ => RcPath {
            id: out_id,
            even_odd: p1.even_odd,
            words: p1.words.clone(),
        },
    }
}

#[derive(Debug, Clone, Copy)]
pub struct PathSample {
    pub x: f32,
    pub y: f32,
    pub tx: f32,
    pub ty: f32,
    pub total_length: f32,
}

/// Flattens an `RcPath` into polyline segments in document coordinates.
pub fn flatten_path_points(path: &RcPath, resolve: &impl Fn(FloatWord) -> f32) -> Vec<(f32, f32)> {
    let mut pts = Vec::new();
    let mut i = 0usize;
    let w = &path.words;
    let mut cur = (0.0f32, 0.0f32);
    let mut sub_start = (0.0f32, 0.0f32);

    while i < w.len() {
        let Some(cmd) = w[i].path_command() else {
            i += 1;
            continue;
        };
        i += 1;
        match cmd {
            path_cmd::MOVE if i + 1 < w.len() => {
                cur = (resolve(w[i]), resolve(w[i + 1]));
                sub_start = cur;
                pts.push(cur);
                i += 2;
            }
            path_cmd::LINE if i + 3 < w.len() => {
                cur = (resolve(w[i + 2]), resolve(w[i + 3]));
                pts.push(cur);
                i += 4;
            }
            path_cmd::QUADRATIC if i + 5 < w.len() => {
                let (cx, cy) = (resolve(w[i + 2]), resolve(w[i + 3]));
                let (ex, ey) = (resolve(w[i + 4]), resolve(w[i + 5]));
                let (sx, sy) = cur;
                for s in 1..=16 {
                    let t = s as f32 / 16.0;
                    let mt = 1.0 - t;
                    let x = mt * mt * sx + 2.0 * mt * t * cx + t * t * ex;
                    let y = mt * mt * sy + 2.0 * mt * t * cy + t * t * ey;
                    pts.push((x, y));
                }
                cur = (ex, ey);
                i += 6;
            }
            path_cmd::CONIC if i + 6 < w.len() => {
                let (cx, cy) = (resolve(w[i + 2]), resolve(w[i + 3]));
                let (ex, ey) = (resolve(w[i + 4]), resolve(w[i + 5]));
                let weight = resolve(w[i + 6]).max(1e-4);
                let (sx, sy) = cur;
                for s in 1..=16 {
                    let t = s as f32 / 16.0;
                    let mt = 1.0 - t;
                    let denom = mt * mt + 2.0 * weight * mt * t + t * t;
                    let x = (mt * mt * sx + 2.0 * weight * mt * t * cx + t * t * ex) / denom;
                    let y = (mt * mt * sy + 2.0 * weight * mt * t * cy + t * t * ey) / denom;
                    pts.push((x, y));
                }
                cur = (ex, ey);
                i += 7;
            }
            path_cmd::CUBIC if i + 7 < w.len() => {
                let (c1x, c1y) = (resolve(w[i + 2]), resolve(w[i + 3]));
                let (c2x, c2y) = (resolve(w[i + 4]), resolve(w[i + 5]));
                let (ex, ey) = (resolve(w[i + 6]), resolve(w[i + 7]));
                let (sx, sy) = cur;
                for s in 1..=16 {
                    let t = s as f32 / 16.0;
                    let mt = 1.0 - t;
                    let x = mt * mt * mt * sx
                        + 3.0 * mt * mt * t * c1x
                        + 3.0 * mt * t * t * c2x
                        + t * t * t * ex;
                    let y = mt * mt * mt * sy
                        + 3.0 * mt * mt * t * c1y
                        + 3.0 * mt * t * t * c2y
                        + t * t * t * ey;
                    pts.push((x, y));
                }
                cur = (ex, ey);
                i += 8;
            }
            path_cmd::CLOSE => {
                if pts.last().copied() != Some(sub_start) {
                    pts.push(sub_start);
                }
                cur = sub_start;
            }
            path_cmd::DONE => break,
            _ => {}
        }
    }
    pts
}

pub fn sample_path_at_distance(pts: &[(f32, f32)], distance: f32) -> Option<PathSample> {
    if pts.len() < 2 {
        let &(x, y) = pts.first()?;
        return Some(PathSample {
            x,
            y,
            tx: 1.0,
            ty: 0.0,
            total_length: 0.0,
        });
    }
    let mut seg_lens = Vec::with_capacity(pts.len() - 1);
    let mut total = 0.0f32;
    for pair in pts.windows(2) {
        let l = (pair[1].0 - pair[0].0).hypot(pair[1].1 - pair[0].1);
        seg_lens.push(l);
        total += l;
    }
    let target = distance.clamp(0.0, total);
    let mut acc = 0.0f32;
    for (idx, &l) in seg_lens.iter().enumerate() {
        let p0 = pts[idx];
        let p1 = pts[idx + 1];
        if acc + l >= target || idx + 1 == seg_lens.len() {
            let local = if l > 1e-6 {
                ((target - acc) / l).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let dx = p1.0 - p0.0;
            let dy = p1.1 - p0.1;
            let d = dx.hypot(dy).max(1e-6);
            return Some(PathSample {
                x: p0.0 + dx * local,
                y: p0.1 + dy * local,
                tx: dx / d,
                ty: dy / d,
                total_length: total,
            });
        }
        acc += l;
    }
    None
}

// ---------------------------------------------------------------------------
// Mesh2D expansion & frame sampling (AndroidX AddMesh2D / MatrixFromMesh2D)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
pub struct Mesh2DGeometry {
    pub layout: i32,
    pub u_count: i32,
    pub v_count: i32,
    pub positions: Vec<f32>,
    pub uv: Vec<f32>,
    pub colors: Vec<u32>,
    pub indices: Vec<usize>,
}

fn wraps_u(layout: i32) -> bool {
    matches!(layout, mesh2d::LAYOUT_POLAR | mesh2d::LAYOUT_RING)
}

impl Mesh2DGeometry {
    pub fn frame_matrix(&self, u: f32, v: f32, flags: i32) -> Option<[f32; 6]> {
        if self.positions.len() < 2 {
            return None;
        }
        let uc = self.u_count.max(2);
        let vc = self.v_count.max(2);
        let wrap = wraps_u(self.layout);
        let du = 1.0 / if wrap { uc } else { uc - 1 } as f32;
        let dv = 1.0 / (vc - 1) as f32;
        let centre = self.sample_position(u, v);
        let (u_plus, u_minus, u_span) = if wrap {
            (
                self.sample_position(u + du * 0.5, v),
                self.sample_position(u - du * 0.5, v),
                du,
            )
        } else {
            let hi = (u + du * 0.5).min(1.0);
            let lo = (u - du * 0.5).max(0.0);
            let span = if hi - lo > 0.0 { hi - lo } else { du };
            (
                self.sample_position(hi, v),
                self.sample_position(lo, v),
                span,
            )
        };
        let v_hi = (v + dv * 0.5).min(1.0);
        let v_lo = (v - dv * 0.5).max(0.0);
        let v_span = if v_hi - v_lo > 0.0 { v_hi - v_lo } else { dv };
        let v_plus = self.sample_position(u, v_hi);
        let v_minus = self.sample_position(u, v_lo);

        let du_x = (u_plus.0 - u_minus.0) / u_span;
        let du_y = (u_plus.1 - u_minus.1) / u_span;
        let dv_x = (v_plus.0 - v_minus.0) / v_span;
        let dv_y = (v_plus.1 - v_minus.1) / v_span;
        let du_len = du_x.hypot(du_y);
        let dv_len = dv_x.hypot(dv_y);
        let cross = du_x * dv_y - du_y * dv_x;
        let eps = 1e-6f32;
        let mut eff = flags;
        if eff >= mesh2d::MATRIX_FLAG_FULL && cross.abs() < eps {
            eff = mesh2d::MATRIX_FLAG_SCALE;
        }
        if eff >= mesh2d::MATRIX_FLAG_SCALE && (du_len < eps || dv_len < eps) {
            eff = mesh2d::MATRIX_FLAG_ROTATION;
        }
        if eff >= mesh2d::MATRIX_FLAG_ROTATION && du_len < eps {
            eff = mesh2d::MATRIX_FLAG_ORIGIN;
        }
        let sign = if cross < 0.0 { -1.0 } else { 1.0 };
        let (a, b, c, d) = match eff {
            mesh2d::MATRIX_FLAG_FULL => (du_x, du_y, dv_x, dv_y),
            mesh2d::MATRIX_FLAG_SCALE => {
                let (ux, uy) = (du_x / du_len, du_y / du_len);
                (
                    ux * du_len,
                    uy * du_len,
                    -uy * dv_len * sign,
                    ux * dv_len * sign,
                )
            }
            mesh2d::MATRIX_FLAG_ROTATION => {
                let (ux, uy) = (du_x / du_len, du_y / du_len);
                (ux, uy, -uy * sign, ux * sign)
            }
            _ => (1.0, 0.0, 0.0, 1.0),
        };
        Some([a, b, c, d, centre.0, centre.1])
    }

    fn sample_position(&self, u: f32, v: f32) -> (f32, f32) {
        let count = self.positions.len() / 2;
        if count == 0 {
            return (0.0, 0.0);
        }
        let verts = &self.positions;
        let uc = self.u_count.max(0) as usize;
        let vc = self.v_count.max(0) as usize;
        if self.layout == mesh2d::LAYOUT_FAN && uc >= 1 && count > uc {
            let u_norm = ((u % 1.0) + 1.0) % 1.0;
            let fu = u_norm * uc as f32;
            let i0 = (fu.floor() as usize) % uc;
            let i1 = (i0 + 1) % uc;
            let tu = fu - fu.floor();
            let rim_x = (1.0 - tu) * verts[(1 + i0) * 2] + tu * verts[(1 + i1) * 2];
            let rim_y = (1.0 - tu) * verts[(1 + i0) * 2 + 1] + tu * verts[(1 + i1) * 2 + 1];
            let v_clamped = v.clamp(0.0, 1.0);
            return (
                (1.0 - v_clamped) * verts[0] + v_clamped * rim_x,
                (1.0 - v_clamped) * verts[1] + v_clamped * rim_y,
            );
        }
        if uc >= 2 && vc >= 2 && uc * vc <= count {
            let (i0, i1, tu) = if wraps_u(self.layout) {
                let u_norm = ((u % 1.0) + 1.0) % 1.0;
                let fu = u_norm * uc as f32;
                let i0 = (fu.floor() as usize) % uc;
                (i0, (i0 + 1) % uc, fu - fu.floor())
            } else {
                let fu = u.clamp(0.0, 1.0) * (uc - 1) as f32;
                let i0 = fu.floor() as usize;
                (i0, (i0 + 1).min(uc - 1), fu - i0 as f32)
            };
            let fv = v.clamp(0.0, 1.0) * (vc - 1) as f32;
            let j0 = fv.floor() as usize;
            let j1 = (j0 + 1).min(vc - 1);
            let tv = fv - j0 as f32;
            let bilinear = |c: usize| {
                let v00 = verts[(j0 * uc + i0) * 2 + c];
                let v10 = verts[(j0 * uc + i1) * 2 + c];
                let v01 = verts[(j1 * uc + i0) * 2 + c];
                let v11 = verts[(j1 * uc + i1) * 2 + c];
                let top = v00 + (v10 - v00) * tu;
                let bot = v01 + (v11 - v01) * tu;
                top + (bot - top) * tv
            };
            return (bilinear(0), bilinear(1));
        }
        let nearest = ((u.clamp(0.0, 1.0) * (count - 1) as f32).round() as usize).min(count - 1);
        (verts[nearest * 2], verts[nearest * 2 + 1])
    }
}

pub fn expand_mesh2d(
    op: &RcAddMesh2D,
    resolve: &impl Fn(FloatWord) -> f32,
    float_arrays: &HashMap<i32, Vec<f32>>,
    rng: &mut JavaRandom,
) -> Mesh2DGeometry {
    let empty = || Mesh2DGeometry {
        layout: op.layout,
        u_count: op.u_count,
        v_count: op.v_count,
        positions: Vec::new(),
        uv: Vec::new(),
        colors: Vec::new(),
        indices: Vec::new(),
    };
    if op.layout == mesh2d::LAYOUT_PATH_STRIP
        || op.mesh_type == mesh2d::TYPE_PATH_SPLINE_STRIP
        || op.mesh_type == mesh2d::TYPE_SPLINE_ROUND_STRIP
    {
        return empty();
    }
    if op.mesh_type == mesh2d::TYPE_EXPRESSION {
        let uc = op.u_count.max(2) as usize;
        let vc = op.v_count.max(2) as usize;
        if op.expressions.len() < 2 {
            return empty();
        }
        let mut positions = Vec::with_capacity(uc * vc * 2);
        let mut uv = Vec::with_capacity(uc * vc * 2);
        let wrap = wraps_u(op.layout);
        for j in 0..vc {
            let v = j as f32 / (vc - 1) as f32;
            for i in 0..uc {
                let u = if wrap {
                    i as f32 / uc as f32
                } else {
                    i as f32 / (uc - 1) as f32
                };
                let vars = [u, v, 0.0];
                let x = eval_float_expr_with_resolver(
                    &op.expressions[0],
                    resolve,
                    float_arrays,
                    &vars,
                    rng,
                );
                let y = eval_float_expr_with_resolver(
                    &op.expressions[1],
                    resolve,
                    float_arrays,
                    &vars,
                    rng,
                );
                positions.push(x);
                positions.push(y);
                uv.push(u);
                uv.push(v);
            }
        }
        let mut indices = Vec::new();
        let u_segs = if wrap { uc } else { uc - 1 };
        for j in 0..vc - 1 {
            for i in 0..u_segs {
                let i_next = (i + 1) % uc;
                let a = j * uc + i;
                let b = j * uc + i_next;
                let c = (j + 1) * uc + i;
                let d = (j + 1) * uc + i_next;
                indices.extend_from_slice(&[a, b, c, b, d, c]);
            }
        }
        return Mesh2DGeometry {
            layout: op.layout,
            u_count: op.u_count,
            v_count: op.v_count,
            positions,
            uv,
            colors: Vec::new(),
            indices,
        };
    }

    // Literal mesh
    let positions: Vec<f32> = op.vertices.iter().map(|&w| resolve(w)).collect();
    let vcount = positions.len() / 2;
    let uv = if op.uv.len() == vcount * 2 {
        op.uv.clone()
    } else {
        Vec::new()
    };
    let colors = if op.colors.len() == vcount {
        op.colors.clone()
    } else {
        Vec::new()
    };
    let mut indices = Vec::with_capacity(op.indices.len());
    let mut t = 0;
    while t + 2 < op.indices.len() {
        let a = op.indices[t] as usize;
        let b = op.indices[t + 1] as usize;
        let c = op.indices[t + 2] as usize;
        if a < vcount && b < vcount && c < vcount {
            indices.extend_from_slice(&[a, b, c]);
        }
        t += 3;
    }
    Mesh2DGeometry {
        layout: op.layout,
        u_count: op.u_count,
        v_count: op.v_count,
        positions,
        uv,
        colors,
        indices,
    }
}

// ---------------------------------------------------------------------------
// Particle runtime (matching AndroidX & RcParticleRuntime.kt)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
struct ParticleSystem {
    variable_ids: Vec<i32>,
    init_equations: Vec<Vec<FloatWord>>,
    particles: Vec<Vec<f32>>,
    ages: Vec<u32>,
    frozen: Vec<bool>,
}

#[derive(Debug, Clone)]
pub struct ParticleRuntime {
    rng: JavaRandom,
    systems: HashMap<i32, ParticleSystem>,
    initialized: bool,
    frame_work: usize,
    max_work_per_frame: usize,
    max_lifetime_frames: u32,
}

impl Default for ParticleRuntime {
    fn default() -> Self {
        Self {
            rng: JavaRandom::default(),
            systems: HashMap::new(),
            initialized: false,
            frame_work: 0,
            max_work_per_frame: 20_000,
            max_lifetime_frames: 3_600,
        }
    }
}

impl ParticleRuntime {
    pub fn reset(&mut self) {
        self.rng = JavaRandom::default();
        self.systems.clear();
        self.initialized = false;
        self.frame_work = 0;
    }

    pub fn begin_frame(
        &mut self,
        definitions: &[RcParticleDefine],
        floats: &HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
    ) {
        self.frame_work = 0;
        if !self.initialized {
            for def in definitions {
                self.define(def, floats, float_arrays);
            }
            self.initialized = true;
        }
    }

    fn define(
        &mut self,
        def: &RcParticleDefine,
        floats: &HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
    ) {
        if self.systems.contains_key(&def.id) || def.particle_count > 8_000 {
            return;
        }
        let var_count = def.variable_ids.len().min(def.init_equations.len());
        let mut sys = ParticleSystem {
            variable_ids: def.variable_ids[..var_count].to_vec(),
            init_equations: def.init_equations[..var_count].to_vec(),
            particles: vec![vec![0.0f32; var_count]; def.particle_count],
            ages: vec![0u32; def.particle_count],
            frozen: vec![false; def.particle_count],
        };
        let resolve = |w: FloatWord| resolve_float(w, floats);
        for idx in 0..sys.particles.len() {
            Self::init_particle(&mut sys, idx, &resolve, float_arrays, &mut self.rng);
        }
        self.systems.insert(def.id, sys);
    }

    fn init_particle(
        sys: &mut ParticleSystem,
        idx: usize,
        resolve: &impl Fn(FloatWord) -> f32,
        float_arrays: &HashMap<i32, Vec<f32>>,
        rng: &mut JavaRandom,
    ) {
        let vars = [idx as f32];
        for (vi, eq) in sys.init_equations.iter().enumerate() {
            sys.particles[idx][vi] =
                eval_float_expr_with_resolver(eq, resolve, float_arrays, &vars, rng);
        }
        sys.ages[idx] = 0;
        sys.frozen[idx] = false;
    }

    pub fn reseed(
        &mut self,
        id: i32,
        floats: &HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
    ) {
        let Some(sys) = self.systems.get_mut(&id) else {
            return;
        };
        let per_particle = 1 + sys.init_equations.iter().map(Vec::len).sum::<usize>();
        let resolve = |w: FloatWord| resolve_float(w, floats);
        for idx in 0..sys.particles.len() {
            if self.frame_work + per_particle > self.max_work_per_frame {
                break;
            }
            self.frame_work += per_particle;
            Self::init_particle(sys, idx, &resolve, float_arrays, &mut self.rng);
        }
    }

    pub fn snapshot(&self, id: i32) -> Vec<Vec<f32>> {
        self.systems
            .get(&id)
            .map(|s| s.particles.clone())
            .unwrap_or_default()
    }

    pub fn for_each(
        &mut self,
        spec: &RcParticleLoop,
        floats: &mut HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
        mut body: impl FnMut(&mut HashMap<i32, f32>),
    ) {
        let Some(mut sys) = self.systems.remove(&spec.id) else {
            return;
        };
        let var_count = sys.variable_ids.len();
        if spec.update_equations.len() == var_count {
            let cost = 1 + spec.update_equations.iter().map(Vec::len).sum::<usize>();
            for idx in 0..sys.particles.len() {
                if sys.frozen[idx] {
                    for (vi, &vid) in sys.variable_ids.iter().enumerate() {
                        floats.insert(vid, sys.particles[idx][vi]);
                    }
                    body(floats);
                    continue;
                }
                if self.frame_work + cost > self.max_work_per_frame {
                    break;
                }
                self.frame_work += cost;
                let prev = sys.particles[idx].clone();
                let var_ids = &sys.variable_ids;
                for (vi, eq) in spec.update_equations.iter().enumerate() {
                    let v =
                        eval_particle_expr(eq, var_ids, &prev, floats, float_arrays, &mut self.rng);
                    sys.particles[idx][vi] = v;
                }
                let child_vals = sys.particles[idx].clone();
                sys.ages[idx] += 1;
                let restart = eval_particle_expr(
                    &spec.restart_equation,
                    &sys.variable_ids,
                    &sys.particles[idx],
                    floats,
                    float_arrays,
                    &mut self.rng,
                );
                if restart > 0.0 {
                    let resolve = |w: FloatWord| resolve_float(w, floats);
                    Self::init_particle(&mut sys, idx, &resolve, float_arrays, &mut self.rng);
                } else if sys.ages[idx] >= self.max_lifetime_frames {
                    sys.frozen[idx] = true;
                }
                for (vi, &vid) in sys.variable_ids.iter().enumerate() {
                    floats.insert(vid, child_vals[vi]);
                }
                body(floats);
            }
        }
        self.systems.insert(spec.id, sys);
    }

    pub fn compare(
        &mut self,
        spec: &RcParticleCompare,
        floats: &mut HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
        mut body: impl FnMut(&mut HashMap<i32, f32>),
    ) {
        let Some(mut sys) = self.systems.remove(&spec.id) else {
            return;
        };
        let n = sys.particles.len();
        let start = resolve_particle_index(spec.min_index, 0, n, floats);
        let end = resolve_particle_index(spec.max_index, n, n, floats);
        let var_count = sys.variable_ids.len();
        if spec.first_equations.len() == var_count {
            if spec.second_equations.is_empty() {
                let cost = 1
                    + spec.condition.len()
                    + spec.first_equations.iter().map(Vec::len).sum::<usize>();
                for idx in start..end {
                    if self.frame_work + cost > self.max_work_per_frame {
                        break;
                    }
                    self.frame_work += cost;
                    for (vi, &vid) in sys.variable_ids.iter().enumerate() {
                        floats.insert(vid, sys.particles[idx][vi]);
                    }
                    let cond = eval_particle_expr(
                        &spec.condition,
                        &sys.variable_ids,
                        &sys.particles[idx],
                        floats,
                        float_arrays,
                        &mut self.rng,
                    );
                    if cond > 0.0 {
                        let prev = sys.particles[idx].clone();
                        for (vi, eq) in spec.first_equations.iter().enumerate() {
                            sys.particles[idx][vi] = eval_particle_expr(
                                eq,
                                &sys.variable_ids,
                                &prev,
                                floats,
                                float_arrays,
                                &mut self.rng,
                            );
                        }
                        for (vi, &vid) in sys.variable_ids.iter().enumerate() {
                            floats.insert(vid, sys.particles[idx][vi]);
                        }
                        body(floats);
                    }
                }
            } else if spec.second_equations.len() == var_count {
                let cost = 1
                    + spec.condition.len()
                    + spec.first_equations.iter().map(Vec::len).sum::<usize>()
                    + spec.second_equations.iter().map(Vec::len).sum::<usize>();
                'outer: for second_idx in start..end {
                    for first_idx in (second_idx + 1)..end {
                        if self.frame_work + cost > self.max_work_per_frame {
                            break 'outer;
                        }
                        self.frame_work += cost;
                        let first_prev = sys.particles[first_idx].clone();
                        let second_prev = sys.particles[second_idx].clone();
                        let cond = eval_particle_pair_expr(
                            &spec.condition,
                            &sys.variable_ids,
                            &first_prev,
                            &second_prev,
                            &first_prev,
                            floats,
                            float_arrays,
                            &mut self.rng,
                        );
                        if cond > 0.0 {
                            let mut first_next = vec![0.0f32; var_count];
                            let mut second_next = vec![0.0f32; var_count];
                            for vi in 0..var_count {
                                first_next[vi] = eval_particle_pair_expr(
                                    &spec.first_equations[vi],
                                    &sys.variable_ids,
                                    &first_prev,
                                    &second_prev,
                                    &first_prev,
                                    floats,
                                    float_arrays,
                                    &mut self.rng,
                                );
                                second_next[vi] = eval_particle_pair_expr(
                                    &spec.second_equations[vi],
                                    &sys.variable_ids,
                                    &first_prev,
                                    &second_prev,
                                    &second_prev,
                                    floats,
                                    float_arrays,
                                    &mut self.rng,
                                );
                            }
                            sys.particles[first_idx] = first_next;
                            for (vi, &vid) in sys.variable_ids.iter().enumerate() {
                                floats.insert(vid, sys.particles[first_idx][vi]);
                            }
                            body(floats);
                            sys.particles[second_idx] = second_next;
                            for (vi, &vid) in sys.variable_ids.iter().enumerate() {
                                floats.insert(vid, sys.particles[second_idx][vi]);
                            }
                            body(floats);
                        }
                    }
                }
            }
        }
        self.systems.insert(spec.id, sys);
    }
}

fn resolve_particle_index(
    word: FloatWord,
    default: usize,
    size: usize,
    floats: &HashMap<i32, f32>,
) -> usize {
    let v = resolve_float(word, floats);
    if !v.is_finite() || v < 0.0 {
        default.min(size)
    } else {
        (v as usize).min(size)
    }
}

fn eval_particle_expr(
    words: &[FloatWord],
    var_ids: &[i32],
    particle: &[f32],
    floats: &HashMap<i32, f32>,
    float_arrays: &HashMap<i32, Vec<f32>>,
    rng: &mut JavaRandom,
) -> f32 {
    if words.is_empty() {
        return 0.0;
    }
    let resolve = |w: FloatWord| {
        if let Some(id) = w.reference_id()
            && let Some(pos) = var_ids.iter().position(|&vid| vid == id)
        {
            return particle[pos];
        }
        resolve_float(w, floats)
    };
    eval_float_expr_with_resolver(words, &resolve, float_arrays, &[], rng)
}

#[allow(clippy::too_many_arguments)]
fn eval_particle_pair_expr(
    words: &[FloatWord],
    var_ids: &[i32],
    first: &[f32],
    second: &[f32],
    default_particle: &[f32],
    floats: &HashMap<i32, f32>,
    float_arrays: &HashMap<i32, Vec<f32>>,
    rng: &mut JavaRandom,
) -> f32 {
    if words.is_empty() {
        return 0.0;
    }
    let mut prepared = Vec::with_capacity(words.len());
    let mut i = 0;
    while i < words.len() {
        let w = words[i];
        let pos = w
            .reference_id()
            .and_then(|id| var_ids.iter().position(|&vid| vid == id));
        let selector = words.get(i + 1).and_then(|n| n.float_operator());
        if let (Some(p), Some(sel)) = (pos, selector)
            && (sel == float_op::CMD1 || sel == float_op::CMD2)
        {
            let val = if sel == float_op::CMD1 {
                first[p]
            } else {
                second[p]
            };
            prepared.push(FloatWord::literal(val));
            i += 2;
        } else {
            prepared.push(w);
            i += 1;
        }
    }
    eval_particle_expr(
        &prepared,
        var_ids,
        default_particle,
        floats,
        float_arrays,
        rng,
    )
}

// ---------------------------------------------------------------------------
// Float & Spring animations (matching AndroidX & RcFloatAnimation.kt)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
pub enum FloatAnimEngine {
    Tween(FloatTweenAnim),
    Spring(FloatSpringAnim),
}

#[derive(Debug, Clone)]
pub struct FloatTweenAnim {
    pub duration: f32,
    pub anim_type: i32,
    pub directional: i32,
    pub parameters: Vec<f32>,
    pub wrap: f32,
    pub initial: f32,
    pub target: f32,
    pub last_target: f32,
    pub last_change: f32,
}

#[derive(Debug, Clone)]
pub struct FloatSpringAnim {
    pub stiffness: f64,
    pub damping: f64,
    pub stop_threshold: f32,
    pub boundary_mode: u32,
    pub target: f64,
    pub last_time: f32,
    pub position: f32,
    pub velocity: f32,
    pub initialized: bool,
}

impl FloatAnimEngine {
    pub fn from_words(words: &[FloatWord]) -> Option<Self> {
        if words.is_empty() {
            return None;
        }
        if words.len() > 4 && words[0].as_f32() == 0.0 {
            let stiffness = words[1].as_f32() as f64;
            let damping = words[2].as_f32() as f64;
            let stop_threshold = words[3].as_f32();
            let boundary_mode = words[4].0;
            if stiffness.is_finite()
                && stiffness > 0.0
                && stop_threshold.is_finite()
                && stop_threshold > 0.0
            {
                return Some(Self::Spring(FloatSpringAnim {
                    stiffness,
                    damping,
                    stop_threshold,
                    boundary_mode,
                    target: 0.0,
                    last_time: 0.0,
                    position: 0.0,
                    velocity: 0.0,
                    initialized: false,
                }));
            }
            return None;
        }
        let duration = words.first().map(|w| w.as_f32()).unwrap_or(1.0);
        let bits = words.get(1).map(|w| w.0).unwrap_or(1);
        let anim_type = (bits & 0xff) as i32;
        let has_wrap = ((bits >> 8) & 1) != 0;
        let has_initial = ((bits >> 8) & 2) != 0;
        let directional = ((bits >> 10) & 3) as i32;
        let param_count = ((bits >> 16) & 0xffff) as usize;
        let parameters: Vec<f32> = words
            .iter()
            .skip(2)
            .take(param_count)
            .map(|w| w.as_f32())
            .collect();
        let tail = 2 + param_count;
        let initial = if has_initial {
            words.get(tail).map(|w| w.as_f32()).unwrap_or(f32::NAN)
        } else {
            f32::NAN
        };
        let wrap = if has_wrap {
            words
                .get(tail + usize::from(has_initial))
                .map(|w| w.as_f32())
                .unwrap_or(f32::NAN)
        } else {
            f32::NAN
        };
        Some(Self::Tween(FloatTweenAnim {
            duration: if duration.is_finite() && duration > 0.0 {
                duration
            } else {
                1.0
            },
            anim_type,
            directional,
            parameters,
            wrap,
            initial,
            target: f32::NAN,
            last_target: f32::NAN,
            last_change: f32::NAN,
        }))
    }

    pub fn evaluate(&mut self, target: f32, time_secs: f32) -> f32 {
        match self {
            Self::Tween(t) => t.evaluate(target, time_secs),
            Self::Spring(s) => s.evaluate(target, time_secs),
        }
    }

    pub fn is_animating(&self, time_secs: f32) -> bool {
        match self {
            Self::Tween(t) => {
                !t.last_change.is_nan()
                    && t.initial.is_finite()
                    && t.target.is_finite()
                    && t.initial != t.target
                    && (time_secs - t.last_change) < t.duration
            }
            Self::Spring(s) => s.initialized && !s.is_stopped(),
        }
    }
}

impl FloatTweenAnim {
    fn evaluate(&mut self, target: f32, time_secs: f32) -> f32 {
        if target != self.last_target {
            if self.last_target.is_nan() {
                self.set_target(target);
                if self.initial.is_nan() {
                    self.initial = if self.wrap.is_nan() {
                        target
                    } else {
                        target % self.wrap
                    };
                }
            } else {
                let current = self.sample(time_secs - self.last_change);
                self.initial = if self.wrap.is_nan() {
                    current
                } else {
                    current % self.wrap
                };
                self.set_target(target);
            }
            self.last_target = target;
            self.last_change = time_secs;
        }
        if self.last_change.is_nan() {
            self.last_change = time_secs;
        }
        self.sample(time_secs - self.last_change)
    }

    fn set_target(&mut self, value: f32) {
        self.target = value;
        if !self.wrap.is_nan() && self.wrap != 0.0 {
            let pos_wrap = |v: f32| {
                let mut r = v % self.wrap;
                if r < 0.0 {
                    r += self.wrap;
                }
                r
            };
            self.initial = pos_wrap(self.initial);
            self.target = pos_wrap(self.target);
            if self.initial.is_nan() {
                self.initial = self.target;
            }
            let mut delta = (self.target - self.initial) % 360.0;
            if delta < -self.wrap / 2.0 {
                delta += self.wrap;
            } else if delta > self.wrap / 2.0 {
                delta -= self.wrap;
            }
            if delta > 0.0 && self.target < self.initial {
                self.target += self.wrap;
            } else if delta < 0.0 && self.directional != 0 {
                if self.directional == 1 && self.target > self.initial {
                    self.initial = self.target;
                }
                if self.directional == 2 && self.target < self.initial {
                    self.initial = self.target;
                }
                self.target -= self.wrap;
            }
        }
    }

    fn sample(&mut self, elapsed: f32) -> f32 {
        if self.directional == 1 && self.target < self.initial {
            self.initial = self.target;
            return self.target;
        }
        if self.directional == 2 && self.target > self.initial {
            self.initial = self.target;
            return self.target;
        }
        let x = elapsed / self.duration;
        let e = eval_easing(self.anim_type, &self.parameters, x);
        e * (self.target - self.initial) + self.initial
    }
}

fn eval_easing(anim_type: i32, params: &[f32], x: f32) -> f32 {
    match anim_type {
        1 => cubic_bezier_ease(0.4, 0.0, 0.2, 1.0, x),
        2 => cubic_bezier_ease(0.4, 0.05, 0.8, 0.7, x),
        3 => cubic_bezier_ease(0.0, 0.0, 0.2, 0.95, x),
        4 => x.clamp(0.0, 1.0),
        5 => cubic_bezier_ease(0.36, 0.0, 0.66, -0.56, x),
        6 => cubic_bezier_ease(0.34, 1.56, 0.64, 1.0, x),
        11 if params.len() >= 4 => cubic_bezier_ease(params[0], params[1], params[2], params[3], x),
        12 if params.len() >= 2 => spline_ease(params, x),
        13 => bounce_ease(x),
        14 => elastic_ease(x),
        _ => cubic_bezier_ease(0.4, 0.0, 0.2, 1.0, x),
    }
}

fn cubic_bezier_ease(x1: f32, y1: f32, x2: f32, y2: f32, x: f32) -> f32 {
    if x <= 0.0 {
        return 0.0;
    }
    if x >= 1.0 {
        return 1.0;
    }
    let coord = |t: f32, a: f32, b: f32| {
        let om = 1.0 - t;
        a * 3.0 * om * om * t + b * 3.0 * om * t * t + t * t * t
    };
    let mut t = 0.5f32;
    let mut range = 0.5f32;
    while range > 0.01 {
        let tx = coord(t, x1, x2);
        range *= 0.5;
        if tx < x {
            t += range;
        } else {
            t -= range;
        }
    }
    let lx = coord(t - range, x1, x2);
    let ux = coord(t + range, x1, x2);
    let ly = coord(t - range, y1, y2);
    let uy = coord(t + range, y1, y2);
    if (ux - lx).abs() < 1e-7 {
        ly
    } else {
        (uy - ly) * (x - lx) / (ux - lx) + ly
    }
}

fn bounce_ease(x: f32) -> f32 {
    let n = 7.5625f32;
    let d = 2.75f32;
    let mut t = x;
    if t < 0.0 {
        0.0
    } else if t < 1.0 / d {
        1.0 / (1.0 + 1.0 / d) * (n * t * t + t)
    } else if t < 2.0 / d {
        t -= 1.5 / d;
        n * t * t + 0.75
    } else if t < 2.5 / d {
        t -= 2.25 / d;
        n * t * t + 0.9375
    } else if t <= 1.0 {
        t -= 2.625 / d;
        n * t * t + 0.984_375
    } else {
        1.0
    }
}

fn elastic_ease(x: f32) -> f32 {
    if x <= 0.0 {
        0.0
    } else if x >= 1.0 {
        1.0
    } else {
        2.0f32.powf(-10.0 * x) * ((x * 10.0 - 0.75) * (2.0 * PI / 3.0)).sin() + 1.0
    }
}

fn spline_ease(values: &[f32], x: f32) -> f32 {
    if x < 0.0 {
        return 0.0;
    }
    if x > 1.0 {
        return 1.0;
    }
    let src_count = values.len();
    let pt_count = src_count * 3 - 2;
    let offset = src_count - 1;
    let gap = 1.0 / offset as f64;
    let mut times = vec![0.0f64; pt_count];
    let mut pts = vec![0.0f64; pt_count];
    for (i, &v) in values.iter().enumerate() {
        pts[i + offset] = v as f64;
        times[i + offset] = i as f64 * gap;
        if i > 0 {
            pts[i + offset * 2] = v as f64 + 1.0;
            times[i + offset * 2] = i as f64 * gap + 1.0;
            pts[i - 1] = v as f64 - 1.0 - gap;
            times[i - 1] = i as f64 * gap - 1.0 - gap;
        }
    }
    let n = pts.len();
    let mut slopes = vec![0.0f64; n - 1];
    let mut tan = vec![0.0f64; n];
    for i in 0..n - 1 {
        slopes[i] = (pts[i + 1] - pts[i]) / (times[i + 1] - times[i]);
        tan[i] = if i == 0 {
            slopes[i]
        } else {
            (slopes[i - 1] + slopes[i]) * 0.5
        };
    }
    tan[n - 1] = slopes[n - 2];
    for i in 0..n - 1 {
        if slopes[i] == 0.0 {
            tan[i] = 0.0;
            tan[i + 1] = 0.0;
        } else {
            let a = tan[i] / slopes[i];
            let b = tan[i + 1] / slopes[i];
            let h = a.hypot(b);
            if h > 9.0 {
                let s = 3.0 / h;
                tan[i] = s * a * slopes[i];
                tan[i + 1] = s * b * slopes[i];
            }
        }
    }
    let pos = x as f64;
    if pos <= times[0] {
        return (pts[0] + (pos - times[0]) * tan[0]) as f32;
    }
    if pos >= times[n - 1] {
        return (pts[n - 1] + (pos - times[n - 1]) * tan[n - 1]) as f32;
    }
    let idx = (0..n - 1).find(|&i| pos < times[i + 1]).unwrap_or(n - 2);
    let h = times[idx + 1] - times[idx];
    let u = (pos - times[idx]) / h;
    let u2 = u * u;
    let u3 = u2 * u;
    (-2.0 * u3 * pts[idx + 1] + 3.0 * u2 * pts[idx + 1] + 2.0 * u3 * pts[idx] - 3.0 * u2 * pts[idx]
        + pts[idx]
        + h * tan[idx + 1] * u3
        + h * tan[idx] * u3
        - h * tan[idx + 1] * u2
        - 2.0 * h * tan[idx] * u2
        + h * tan[idx] * u) as f32
}

impl FloatSpringAnim {
    fn evaluate(&mut self, target: f32, time_secs: f32) -> f32 {
        if !self.initialized {
            self.target = target as f64;
            self.position = target;
            self.velocity = 0.0;
            self.last_time = time_secs;
            self.initialized = true;
            return target;
        }
        if target as f64 != self.target {
            if self.is_stopped() {
                self.advance(time_secs);
            }
            self.target = target as f64;
        }
        self.advance(time_secs)
    }

    fn advance(&mut self, time_secs: f32) -> f32 {
        let delta = (time_secs - self.last_time) as f64;
        self.last_time = time_secs;
        if delta > 0.0 {
            let steps =
                ((1.0 + 9.0 * (self.stiffness.sqrt() * delta * 4.0)) as usize).clamp(1, 1000);
            let dt = delta / steps as f64;
            for _ in 0..steps {
                let disp = self.position as f64 - self.target;
                let mut acc = -self.stiffness * disp - self.damping * self.velocity as f64;
                let mut avg_v = self.velocity as f64 + acc * dt / 2.0;
                let avg_disp = self.position as f64 + dt * avg_v / 2.0 - self.target;
                acc = -avg_disp * self.stiffness - avg_v * self.damping;
                let dv = acc * dt;
                avg_v = self.velocity as f64 + dv / 2.0;
                self.velocity += dv as f32;
                self.position += (avg_v * dt) as f32;
                if (self.boundary_mode & 1) != 0 && self.position < 0.0 {
                    self.position = -self.position;
                    self.velocity = -self.velocity;
                }
                if (self.boundary_mode & 2) != 0 && self.position > 1.0 {
                    self.position = 2.0 - self.position;
                    self.velocity = -self.velocity;
                }
            }
        }
        if self.is_stopped() {
            self.position = self.target as f32;
        }
        self.position
    }

    fn is_stopped(&self) -> bool {
        let disp = self.position as f64 - self.target;
        let energy = (self.velocity as f64).powi(2) + self.stiffness * disp * disp;
        (energy / self.stiffness).sqrt() <= self.stop_threshold as f64
    }
}

// ---------------------------------------------------------------------------
// Impulse timeline (matching AndroidX & RcImpulseTimeline.kt)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ImpulsePhase {
    Waiting,
    Initialize,
    Process,
    Idle,
}

#[derive(Debug, Clone)]
pub struct ImpulseTimeline {
    initial_pass: bool,
}

impl Default for ImpulseTimeline {
    fn default() -> Self {
        Self { initial_pass: true }
    }
}

impl ImpulseTimeline {
    pub fn evaluate(&mut self, time_secs: f32, start_at: f32, duration: f32) -> ImpulsePhase {
        if time_secs < start_at {
            return ImpulsePhase::Waiting;
        }
        if time_secs <= start_at + duration {
            return if self.initial_pass {
                self.initial_pass = false;
                ImpulsePhase::Initialize
            } else {
                ImpulsePhase::Process
            };
        }
        self.initial_pass = true;
        ImpulsePhase::Idle
    }
}

// ---------------------------------------------------------------------------
// Touch expression runtime (matching RcTouchExpressionRuntime.kt)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Default)]
pub struct TouchExprState {
    pub value_at_down: f32,
    pub expr_at_down: f32,
    pub last_value: f32,
}

impl TouchExprState {
    #[allow(clippy::too_many_arguments)]
    fn eval_touch(
        spec: &RcTouchExpr,
        x: f32,
        y: f32,
        vx: f32,
        vy: f32,
        floats: &HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
        rng: &mut JavaRandom,
    ) -> f32 {
        let resolve = |w: FloatWord| match w.reference_id() {
            Some(system_var::TOUCH_POS_X) => x,
            Some(system_var::TOUCH_POS_Y) => y,
            Some(system_var::TOUCH_VEL_X) => vx,
            Some(system_var::TOUCH_VEL_Y) => vy,
            _ => resolve_float(w, floats),
        };
        eval_float_expr_with_resolver(&spec.expression, &resolve, float_arrays, &[], rng)
    }

    fn constrain(spec: &RcTouchExpr, value: f32, floats: &HashMap<i32, f32>) -> f32 {
        let max = resolve_float(spec.max, floats);
        let min = resolve_float(spec.min, floats);
        let wraps = spec.min.is_nan_encoded() && spec.min.reference_id() == Some(0);
        if wraps {
            if max > 0.0 && max.is_finite() {
                ((value % max) + max) % max
            } else {
                value
            }
        } else if min.is_finite() && max.is_finite() && min <= max {
            value.clamp(min, max)
        } else {
            value
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn on_down(
        &mut self,
        spec: &RcTouchExpr,
        current_value: f32,
        x: f32,
        y: f32,
        floats: &HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
        rng: &mut JavaRandom,
    ) {
        self.value_at_down = current_value;
        self.last_value = current_value;
        self.expr_at_down = Self::eval_touch(spec, x, y, 0.0, 0.0, floats, float_arrays, rng);
    }

    #[allow(clippy::too_many_arguments)]
    pub fn on_drag(
        &mut self,
        spec: &RcTouchExpr,
        x: f32,
        y: f32,
        vx: f32,
        vy: f32,
        floats: &HashMap<i32, f32>,
        float_arrays: &HashMap<i32, Vec<f32>>,
        rng: &mut JavaRandom,
    ) -> f32 {
        let evaluated = Self::eval_touch(spec, x, y, vx, vy, floats, float_arrays, rng);
        let value = if spec.stop_mode == touch_stop::ABSOLUTE_POS {
            evaluated
        } else {
            self.value_at_down + evaluated - self.expr_at_down
        };
        let clamped = Self::constrain(spec, value, floats);
        self.last_value = clamped;
        clamped
    }

    pub fn stop_target(
        &self,
        spec: &RcTouchExpr,
        current_value: f32,
        floats: &HashMap<i32, f32>,
    ) -> f32 {
        let min = resolve_float(spec.min, floats);
        let max = resolve_float(spec.max, floats);
        let specs: Vec<f32> = spec
            .stop_spec
            .iter()
            .map(|&w| resolve_float(w, floats))
            .collect();
        let target = match spec.stop_mode {
            touch_stop::ENDS => {
                if current_value > (min + max) / 2.0 {
                    max
                } else {
                    min
                }
            }
            touch_stop::NOTCHES_EVEN | touch_stop::NOTCHES_SINGLE_EVEN => {
                let count = specs.first().copied().unwrap_or(1.0).max(1.0) as i32;
                let notch_max = specs.get(1).copied().unwrap_or(max);
                let step = (notch_max - min) / count as f32;
                if step == 0.0 {
                    min
                } else {
                    let mut snapped = min + ((current_value - min) / step).round() * step;
                    if spec.stop_mode == touch_stop::NOTCHES_SINGLE_EVEN {
                        snapped =
                            snapped.clamp(self.value_at_down - step, self.value_at_down + step);
                    }
                    snapped
                }
            }
            touch_stop::NOTCHES_PERCENTS => specs
                .iter()
                .map(|&p| min + p * (max - min))
                .min_by(|a, b| {
                    (a - current_value)
                        .abs()
                        .total_cmp(&(b - current_value).abs())
                })
                .unwrap_or(current_value),
            touch_stop::NOTCHES_ABSOLUTE => specs
                .iter()
                .copied()
                .min_by(|a, b| {
                    (a - current_value)
                        .abs()
                        .total_cmp(&(b - current_value).abs())
                })
                .unwrap_or(current_value),
            _ => current_value,
        };
        Self::constrain(spec, target, floats)
    }
}

// ---------------------------------------------------------------------------
// Wall-clock civil calendar decomposition (Howard Hinnant UTC algorithm)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy)]
pub struct CalendarSnapshot {
    pub epoch_millis: i64,
    pub year: i32,
    pub month: u32,           // 1..=12
    pub day_of_month: u32,    // 1..=31
    pub iso_day_of_week: u32, // 1=Mon..=7=Sun
    pub day_of_year: u32,     // 1..=366
    pub hour: u32,            // 0..=23
    pub minute: u32,          // 0..=59
    pub second: u32,          // 0..=59
    pub subsec_millis: u32,   // 0..=999
}

impl CalendarSnapshot {
    pub fn from_epoch_millis_utc(epoch_millis: i64) -> Self {
        let total_secs = epoch_millis.div_euclid(1000);
        let subsec_millis = epoch_millis.rem_euclid(1000) as u32;
        let days = total_secs.div_euclid(86_400);
        let secs_in_day = total_secs.rem_euclid(86_400) as u32;
        let hour = secs_in_day / 3600;
        let minute = (secs_in_day % 3600) / 60;
        let second = secs_in_day % 60;

        // ISO day of week: 1970-01-01 was Thursday (4).
        let iso_day_of_week = ((days + 3).rem_euclid(7) + 1) as u32;

        // Civil date from days since 1970-01-01.
        let z = days + 719_468;
        let era = z.div_euclid(146_097);
        let doe = (z - era * 146_097) as u64; // [0, 146096]
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
        let mut year = (yoe as i64 + era * 400) as i32;
        let doy_march = doe - (365 * yoe + yoe / 4 - yoe / 100);
        let mp = (5 * doy_march + 2) / 153;
        let day_of_month = (doy_march - (153 * mp + 2) / 5 + 1) as u32;
        let month = (if mp < 10 { mp + 3 } else { mp - 9 }) as u32;
        if month <= 2 {
            year += 1;
        }
        let is_leap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
        let month_offsets: [u32; 12] = if is_leap {
            [0, 31, 60, 91, 121, 152, 182, 213, 244, 274, 305, 335]
        } else {
            [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
        };
        let day_of_year = month_offsets[(month - 1) as usize] + day_of_month;

        Self {
            epoch_millis,
            year,
            month,
            day_of_month,
            iso_day_of_week,
            day_of_year,
            hour,
            minute,
            second,
            subsec_millis,
        }
    }
}

/// Evaluates AndroidX `TimeAttribute` types 0..=15.
pub fn eval_time_attribute(
    attr_type: i32,
    time_id: i32,
    arg_ids: &[i32],
    longs: &HashMap<i32, i64>,
    now_millis: i64,
    doc_load_millis: i64,
) -> Option<f32> {
    let exec_type = attr_type & 0xff;
    let now = CalendarSnapshot::from_epoch_millis_utc(now_millis);
    let selected_millis = longs.get(&time_id).copied().unwrap_or(now_millis);
    let selected = if selected_millis == now_millis {
        now
    } else {
        CalendarSnapshot::from_epoch_millis_utc(selected_millis)
    };
    let delta_millis = match exec_type {
        0..=2 => selected.epoch_millis.wrapping_sub(now.epoch_millis),
        3..=5 => {
            let arg_id = *arg_ids.first()?;
            let arg_val = longs.get(&arg_id).copied().unwrap_or(now_millis);
            selected.epoch_millis.wrapping_sub(arg_val)
        }
        _ => 0,
    };
    let v = match exec_type {
        0 | 3 => delta_millis as f32 * 0.001,
        1 | 4 => (delta_millis as f64 * 0.001 / 60.0) as f32,
        2 | 5 => (delta_millis as f64 * 0.001 / 3600.0) as f32,
        6 => selected.second as f32,
        7 => selected.minute as f32,
        8 => selected.hour as f32,
        9 => selected.day_of_month as f32,
        10 => (selected.month - 1) as f32,
        11 => (selected.iso_day_of_week - 1) as f32,
        12 => selected.year as f32,
        14 => selected.epoch_millis.wrapping_sub(doc_load_millis) as f32 * 0.001,
        15 => selected.day_of_year as f32,
        _ => return None,
    };
    Some(v)
}

// ---------------------------------------------------------------------------
// Bitmap font measurement & Ahem closed-form text measurement
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, Default)]
pub struct BitmapTextBounds {
    pub width: f32,
    pub height: f32,
    pub left: f32,
    pub top: f32,
    pub right: f32,
    pub bottom: f32,
}

pub fn measure_bitmap_text(
    font: &RcBitmapFont,
    text: &str,
    glyph_spacing: f32,
) -> BitmapTextBounds {
    let mut x = 0.0f32;
    let mut max_h = 0.0f32;
    let mut prev_chars: Option<&str> = None;
    let mut pos = 0usize;
    let mut first = true;
    while pos < text.len() {
        if let Some(glyph) = font.lookup_glyph(text, pos) {
            if !first {
                x += glyph_spacing;
            }
            if let Some(prev) = prev_chars {
                let pair = format!("{prev}{}", glyph.chars);
                if let Some(&kern) = font.kerning.get(&pair) {
                    x += kern as f32;
                }
            }
            let adv = (glyph.margin_left as f32)
                + (glyph.bitmap_width as f32)
                + (glyph.margin_right as f32);
            let h = (glyph.margin_top as f32)
                + (glyph.bitmap_height as f32)
                + (glyph.margin_bottom as f32);
            x += adv;
            max_h = max_h.max(h);
            prev_chars = Some(glyph.chars.as_str());
            pos += glyph.chars.len().max(1);
            first = false;
        } else {
            let ch_len = text[pos..].chars().next().map(char::len_utf8).unwrap_or(1);
            pos += ch_len;
        }
    }
    BitmapTextBounds {
        width: x,
        height: max_h,
        left: 0.0,
        top: 0.0,
        right: x,
        bottom: max_h,
    }
}

pub fn bitmap_text_measure_value(bounds: BitmapTextBounds, measure_type: i32) -> f32 {
    match measure_type & 0xff {
        text_measure::WIDTH => bounds.width,
        text_measure::HEIGHT => bounds.height,
        text_measure::LEFT => bounds.left,
        text_measure::RIGHT => bounds.right,
        text_measure::TOP => bounds.top,
        text_measure::BOTTOM => bounds.bottom,
        _ => bounds.width,
    }
}

/// Closed-form Ahem text metrics (`1.0 * font_size` advance, `0.8 * font_size` ascent, `0.2 * font_size` descent).
#[derive(Debug, Clone, Copy)]
pub struct TextMetricsBox {
    pub width: f32,
    pub height: f32,
    pub ascent: f32,
    pub descent: f32,
    pub left: f32,
    pub right: f32,
    pub top: f32,
    pub bottom: f32,
}

pub fn measure_ahem_single_line(text: &str, font_size: f32) -> TextMetricsBox {
    let fs = if font_size.is_finite() && font_size > 0.0 {
        font_size
    } else {
        16.0
    };
    let count = text.chars().count() as f32;
    let width = count * fs;
    let ascent = 0.8 * fs;
    let descent = 0.2 * fs;
    TextMetricsBox {
        width,
        height: fs,
        ascent,
        descent,
        left: 0.0,
        right: width,
        top: -ascent,
        bottom: descent,
    }
}

/// Greedy word-wrapping for closed-form Ahem metrics, returning `(width, height, lines)`.
pub fn wrap_ahem_text(
    text: &str,
    font_size: f32,
    max_width: Option<f32>,
    max_lines: usize,
    line_height_add: f32,
    line_height_mult: f32,
) -> (f32, f32, Vec<String>) {
    let fs = if font_size.is_finite() && font_size > 0.0 {
        font_size
    } else {
        16.0
    };
    let line_h = fs * line_height_mult + line_height_add;
    let limit = max_lines.max(1);
    let mut lines: Vec<String> = Vec::new();
    let max_chars = max_width.and_then(|mw| {
        if mw.is_finite() && mw > 0.0 {
            Some(((mw / fs).floor() as usize).max(1))
        } else {
            None
        }
    });

    for raw_line in text.split('\n') {
        if lines.len() >= limit {
            break;
        }
        let Some(cap) = max_chars else {
            lines.push(raw_line.to_string());
            continue;
        };
        if raw_line.chars().count() <= cap {
            lines.push(raw_line.to_string());
            continue;
        }
        let mut current = String::new();
        for word in raw_line.split(' ') {
            if lines.len() >= limit {
                break;
            }
            let word_len = word.chars().count();
            if !current.is_empty() && current.chars().count() + 1 + word_len <= cap {
                current.push(' ');
                current.push_str(word);
                continue;
            }
            if !current.is_empty() {
                lines.push(std::mem::take(&mut current));
                if lines.len() >= limit {
                    break;
                }
            }
            if word_len <= cap {
                current.push_str(word);
            } else {
                // Break long word by character capacity (matching rcAhemWrap).
                let chars: Vec<char> = word.chars().collect();
                let mut chunks = chars.chunks(cap).peekable();
                let mut piece_count = 0usize;
                while let Some(chunk) = chunks.next() {
                    if lines.len() >= limit {
                        break;
                    }
                    piece_count += 1;
                    let is_last = chunks.peek().is_none();
                    if !is_last || (chunk.len() == cap && piece_count > 1) {
                        lines.push(chunk.iter().collect());
                    } else {
                        current = chunk.iter().collect();
                    }
                }
            }
        }
        if !current.is_empty() && lines.len() < limit {
            lines.push(current);
        }
    }
    if lines.is_empty() {
        lines.push(String::new());
    }
    let width = lines
        .iter()
        .map(|l| l.chars().count() as f32 * fs)
        .fold(0.0f32, f32::max);
    let height = lines.len() as f32 * line_h;
    (width, height, lines)
}

pub fn eval_text_measure(text: &str, font_size: f32, measure_type: i32) -> f32 {
    let m = measure_ahem_single_line(text, font_size);
    match measure_type & 0xff {
        text_measure::WIDTH => m.width,
        text_measure::HEIGHT => m.height,
        text_measure::LEFT => m.left,
        text_measure::RIGHT => m.right,
        text_measure::TOP => m.top,
        text_measure::BOTTOM => m.bottom,
        text_measure::ASCENT => m.ascent,
        text_measure::DESCENT => m.descent,
        _ => m.width,
    }
}

pub fn eval_text_attribute(text: &str, font_size: f32, attr_type: i32) -> f32 {
    let m = measure_ahem_single_line(text, font_size);
    match attr_type & 0xff {
        0 => m.width,
        1 => m.height,
        2 => m.left,
        3 => m.right,
        4 => m.top,
        5 => m.bottom,
        6 => text.chars().count() as f32,
        7 => m.ascent,
        8 => m.descent,
        _ => m.width,
    }
}
