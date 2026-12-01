//! Reverse-Polish evaluator for `VECTOR_EXPRESSION` (opcode 116), matching `RcVectorRpn.kt`.
//!
//! Every stack slot holds four lanes. Scalars broadcast across all four lanes; vectors keep lanes
//! past their dimension at `0.0` through every operation so `dot`, `length`, and `normalize` stay
//! accurate at any dimension.

use std::collections::HashMap;

use crate::wire::{FloatWord, float_op, three_d};

const MAX_STACK: usize = 64;
const MAX_PROGRAM: usize = 512;
const SOFT_DOMAIN_EPS: f32 = 1e-6;

/// Evaluates a `VECTOR_EXPRESSION` program against `floats`, retrying with soft-domain division
/// if any output lane is non-finite, and writes `dimension` output lanes to `id .. id + dimension`.
pub fn apply_vector_expression(
    id: i32,
    dimension: u8,
    program: &[FloatWord],
    floats: &mut HashMap<i32, f32>,
) {
    if program.is_empty() || program.len() > MAX_PROGRAM {
        return;
    }
    let resolved: Vec<FloatWord> = program
        .iter()
        .map(|&word| {
            if is_resolvable_token(word) {
                let v = word
                    .reference_id()
                    .and_then(|ref_id| floats.get(&ref_id).copied())
                    .unwrap_or(0.0);
                FloatWord::literal(if v.is_finite() { v } else { 0.0 })
            } else {
                word
            }
        })
        .collect();

    let mut out = [0.0f32; 4];
    let mut lanes = match eval_program(&resolved, false, &mut out) {
        Some(l) => l,
        None => return,
    };

    if out[..lanes].iter().any(|v| !v.is_finite())
        && let Some(retry_lanes) = eval_program(&resolved, true, &mut out)
    {
        lanes = retry_lanes;
    }

    for (k, &lane) in out.iter().enumerate().take(dimension as usize) {
        let v = if k < lanes { lane } else { 0.0 };
        floats.insert(id + k as i32, if v.is_finite() { v } else { 0.0 });
    }
}

/// Whether `word` is a NaN-boxed variable reference (not a scalar/vector operator or array ref).
pub fn is_resolvable_token(word: FloatWord) -> bool {
    word.is_nan_encoded() && !word.is_any_operator() && !word.is_array_reference()
}

fn soft_denom(denom: f32, soft: bool) -> f32 {
    if soft && denom < SOFT_DOMAIN_EPS && denom > -SOFT_DOMAIN_EPS {
        if denom < 0.0 {
            -SOFT_DOMAIN_EPS
        } else {
            SOFT_DOMAIN_EPS
        }
    } else {
        denom
    }
}

fn java_round(x: f32) -> f32 {
    if x.is_nan() {
        return 0.0;
    }
    let r = ((x + 0.5) as f64).floor();
    if r >= 2_147_483_647.0 {
        2_147_483_647.0
    } else if r <= -2_147_483_648.0 {
        -2_147_483_648.0
    } else {
        (r as i32) as f32
    }
}

fn eval_program(program: &[FloatWord], soft: bool, out: &mut [f32; 4]) -> Option<usize> {
    let mut stack = [[0.0f32; 4]; MAX_STACK];
    let mut dims = [1usize; MAX_STACK];
    let mut sp: usize = 0;

    for &word in program {
        if word.is_nan_encoded() {
            let op = word.float_operator().or_else(|| word.vector_operator())?;
            sp = eval_op(&mut stack, &mut dims, sp, op, soft)?;
        } else {
            if sp >= MAX_STACK {
                return None;
            }
            let v = f32::from_bits(word.0);
            stack[sp] = [v; 4];
            dims[sp] = 1;
            sp += 1;
        }
    }

    if sp == 0 {
        return None;
    }
    *out = stack[sp - 1];
    Some(dims[sp - 1])
}

fn clear_padding(slot: &mut [f32; 4], dim: usize) {
    if dim <= 1 {
        return;
    }
    for lane in &mut slot[dim..4] {
        *lane = 0.0;
    }
}

fn eval_op(
    stack: &mut [[f32; 4]; MAX_STACK],
    dims: &mut [usize; MAX_STACK],
    sp: usize,
    op: u32,
    soft: bool,
) -> Option<usize> {
    let binary = |stack: &mut [[f32; 4]; MAX_STACK],
                  dims: &mut [usize; MAX_STACK],
                  sp: usize,
                  f: fn(f32, f32) -> f32|
     -> Option<usize> {
        if sp < 2 {
            return None;
        }
        let a = sp - 2;
        let b = sp - 1;
        for i in 0..4 {
            stack[a][i] = f(stack[a][i], stack[b][i]);
        }
        dims[a] = dims[a].max(dims[b]);
        clear_padding(&mut stack[a], dims[a]);
        Some(sp - 1)
    };

    let unary = |stack: &mut [[f32; 4]; MAX_STACK],
                 dims: &mut [usize; MAX_STACK],
                 sp: usize,
                 f: fn(f32) -> f32|
     -> Option<usize> {
        if sp < 1 {
            return None;
        }
        let top = sp - 1;
        for lane in &mut stack[top] {
            *lane = f(*lane);
        }
        clear_padding(&mut stack[top], dims[top]);
        Some(sp)
    };

    match op {
        float_op::ADD => binary(stack, dims, sp, |x, y| x + y),
        float_op::SUB => binary(stack, dims, sp, |x, y| x - y),
        float_op::MUL => binary(stack, dims, sp, |x, y| x * y),
        float_op::DIV => {
            if sp < 2 {
                return None;
            }
            let (a, b) = (sp - 2, sp - 1);
            for i in 0..4 {
                stack[a][i] /= soft_denom(stack[b][i], soft);
            }
            dims[a] = dims[a].max(dims[b]);
            clear_padding(&mut stack[a], dims[a]);
            Some(sp - 1)
        }
        float_op::MOD => {
            if sp < 2 {
                return None;
            }
            let (a, b) = (sp - 2, sp - 1);
            for i in 0..4 {
                stack[a][i] %= soft_denom(stack[b][i], soft);
            }
            dims[a] = dims[a].max(dims[b]);
            clear_padding(&mut stack[a], dims[a]);
            Some(sp - 1)
        }
        float_op::MIN => binary(stack, dims, sp, f32::min),
        float_op::MAX => binary(stack, dims, sp, f32::max),
        float_op::POW => binary(stack, dims, sp, |x, y| (x as f64).powf(y as f64) as f32),
        float_op::SQRT => unary(stack, dims, sp, |x| (x as f64).sqrt() as f32),
        float_op::ABS => unary(stack, dims, sp, f32::abs),
        float_op::SQUARE => unary(stack, dims, sp, |x| x * x),
        float_op::SIN => unary(stack, dims, sp, |x| (x as f64).sin() as f32),
        float_op::COS => unary(stack, dims, sp, |x| (x as f64).cos() as f32),
        float_op::FLOOR => unary(stack, dims, sp, |x| (x as f64).floor() as f32),
        float_op::CEIL => unary(stack, dims, sp, |x| (x as f64).ceil() as f32),
        float_op::ROUND => unary(stack, dims, sp, java_round),
        float_op::CHANGE_SIGN => unary(stack, dims, sp, |x| -x),
        float_op::INV => {
            if sp < 1 {
                return None;
            }
            let top = sp - 1;
            for lane in &mut stack[top] {
                *lane = 1.0 / soft_denom(*lane, soft);
            }
            clear_padding(&mut stack[top], dims[top]);
            Some(sp)
        }
        float_op::NOP => Some(sp),
        three_d::OP_VBUILD2 | three_d::OP_VBUILD3 | three_d::OP_VBUILD4 => {
            let n = match op {
                three_d::OP_VBUILD2 => 2,
                three_d::OP_VBUILD3 => 3,
                _ => 4,
            };
            if sp < n {
                return None;
            }
            let base = sp - n;
            let c0 = stack[base][0];
            let c1 = if n > 1 { stack[base + 1][0] } else { 0.0 };
            let c2 = if n > 2 { stack[base + 2][0] } else { 0.0 };
            let c3 = if n > 3 { stack[base + 3][0] } else { 0.0 };
            stack[base] = [c0, c1, c2, c3];
            dims[base] = n;
            Some(base + 1)
        }
        three_d::OP_VDOT => {
            if sp < 2 {
                return None;
            }
            let (a, b) = (sp - 2, sp - 1);
            let dot = stack[a][0] * stack[b][0]
                + stack[a][1] * stack[b][1]
                + stack[a][2] * stack[b][2]
                + stack[a][3] * stack[b][3];
            stack[a] = [dot; 4];
            dims[a] = 1;
            Some(sp - 1)
        }
        three_d::OP_VCROSS => {
            if sp < 2 {
                return None;
            }
            let (a, b) = (sp - 2, sp - 1);
            let (ax, ay, az) = (stack[a][0], stack[a][1], stack[a][2]);
            let (bx, by, bz) = (stack[b][0], stack[b][1], stack[b][2]);
            stack[a] = [ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx, 0.0];
            dims[a] = 3;
            Some(sp - 1)
        }
        three_d::OP_VLEN | three_d::OP_VLENSQ => {
            if sp < 1 {
                return None;
            }
            let top = sp - 1;
            let v = stack[top];
            let sq = v[0] * v[0] + v[1] * v[1] + v[2] * v[2] + v[3] * v[3];
            let r = if op == three_d::OP_VLEN {
                (sq as f64).sqrt() as f32
            } else {
                sq
            };
            stack[top] = [r; 4];
            dims[top] = 1;
            Some(sp)
        }
        three_d::OP_VNORM => {
            if sp < 1 {
                return None;
            }
            let top = sp - 1;
            let v = stack[top];
            let sq = v[0] * v[0] + v[1] * v[1] + v[2] * v[2] + v[3] * v[3];
            let inv = 1.0 / soft_denom((sq as f64).sqrt() as f32, soft);
            for lane in &mut stack[top] {
                *lane *= inv;
            }
            Some(sp)
        }
        _ => None,
    }
}
