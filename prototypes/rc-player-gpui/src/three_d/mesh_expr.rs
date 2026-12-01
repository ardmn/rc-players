//! `MESH_EXPRESSION_3D` (opcode 117): parametric surface generation from float RPN expressions
//! over a `(u, v)` grid, matching `RcMeshExpressionGenerator.kt`.

use std::collections::HashMap;
use std::f64::consts::PI;

use crate::expr::eval_float_expr;
use crate::three_d::Rc3DMeshData;
use crate::wire::{FloatWord, three_d};

const MAX_GRID: usize = 1024;

#[allow(clippy::too_many_arguments)]
pub fn generate_mesh_expression(
    surface_type: i32,
    flags: i32,
    params: &[f32],
    position: &[Vec<FloatWord>],
    normal: &[Vec<FloatWord>],
    uv_exprs: &[Vec<FloatWord>],
    floats: &HashMap<i32, f32>,
    arrays: &HashMap<i32, Vec<f32>>,
) -> Option<Rc3DMeshData> {
    let u_count = grid_count(surface_type, params, 0)?;
    let v_count = grid_count(surface_type, params, 1)?;
    if !(2..=MAX_GRID).contains(&u_count) || !(2..=MAX_GRID).contains(&v_count) {
        return None;
    }

    let vertex_count = u_count.checked_mul(v_count)?;
    let mut verts = vec![0.0f32; vertex_count * 3];
    let mut normals = vec![0.0f32; vertex_count * 3];
    let mut uv = vec![0.0f32; vertex_count * 2];
    let mut indices = vec![0i32; (u_count - 1) * (v_count - 1) * 6];
    let flip = (flags & three_d::SURFACE_FLAG_FLIP_WINDING) != 0;

    let mut k = 0;
    for i in 0..(u_count - 1) {
        for j in 0..(v_count - 1) {
            let a = (i * v_count + j) as i32;
            let b = (i * v_count + (j + 1)) as i32;
            let c = ((i + 1) * v_count + (j + 1)) as i32;
            let d = ((i + 1) * v_count + j) as i32;
            if flip {
                indices[k] = a;
                indices[k + 1] = c;
                indices[k + 2] = b;
                indices[k + 3] = c;
                indices[k + 4] = a;
                indices[k + 5] = d;
            } else {
                indices[k] = a;
                indices[k + 1] = b;
                indices[k + 2] = c;
                indices[k + 3] = c;
                indices[k + 4] = d;
                indices[k + 5] = a;
            }
            k += 6;
        }
    }

    // Pass 1: positions & UV
    let has_uv = uv_exprs.len() >= 2;
    for i in 0..u_count {
        let fu = i as f32 / (u_count - 1) as f32;
        for j in 0..v_count {
            let fv = j as f32 / (v_count - 1) as f32;
            let idx = i * v_count + j;
            let (a, b) = params_for(surface_type, params, fu, fv);
            let vars = [a, b, 0.0];
            let off = idx * 3;
            match surface_type {
                three_d::SURFACE_HEIGHT_FIELD => {
                    let mut h = eval_float_expr(&position[0], floats, arrays, &vars);
                    let y_min = params[6];
                    let y_max = params[7];
                    if h < y_min {
                        h = y_min;
                    }
                    if h > y_max {
                        h = y_max;
                    }
                    verts[off] = a;
                    verts[off + 1] = h;
                    verts[off + 2] = b;
                }
                three_d::SURFACE_SPHERE => {
                    let r = params[0] + eval_float_expr(&position[0], floats, arrays, &vars);
                    let sin_v = (b as f64).sin() as f32;
                    verts[off] = r * sin_v * ((a as f64).cos() as f32);
                    verts[off + 1] = r * ((b as f64).cos() as f32);
                    verts[off + 2] = r * sin_v * ((a as f64).sin() as f32);
                }
                three_d::SURFACE_CYLINDER => {
                    let r = params[0] + eval_float_expr(&position[0], floats, arrays, &vars);
                    verts[off] = r * ((a as f64).cos() as f32);
                    verts[off + 1] = b;
                    verts[off + 2] = r * ((a as f64).sin() as f32);
                }
                _ => {
                    verts[off] = eval_float_expr(&position[0], floats, arrays, &vars);
                    verts[off + 1] = eval_float_expr(&position[1], floats, arrays, &vars);
                    verts[off + 2] = eval_float_expr(&position[2], floats, arrays, &vars);
                }
            }
            if has_uv {
                uv[idx * 2] = eval_float_expr(&uv_exprs[0], floats, arrays, &vars);
                uv[idx * 2 + 1] = eval_float_expr(&uv_exprs[1], floats, arrays, &vars);
            } else {
                uv[idx * 2] = fu;
                uv[idx * 2 + 1] = fv;
            }
        }
    }

    // Pass 2: normals
    if normal.len() >= 3 {
        for i in 0..u_count {
            let fu = i as f32 / (u_count - 1) as f32;
            for j in 0..v_count {
                let fv = j as f32 / (v_count - 1) as f32;
                let (a, b) = params_for(surface_type, params, fu, fv);
                let vars = [a, b, 0.0];
                let n = (i * v_count + j) * 3;
                normals[n] = eval_float_expr(&normal[0], floats, arrays, &vars);
                normals[n + 1] = eval_float_expr(&normal[1], floats, arrays, &vars);
                normals[n + 2] = eval_float_expr(&normal[2], floats, arrays, &vars);
            }
        }
    } else {
        finite_difference_normals(&verts, &mut normals, u_count, v_count);
    }

    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: Some(uv),
    })
}

fn grid_count(surface_type: i32, p: &[f32], axis: usize) -> Option<usize> {
    let idx = match surface_type {
        three_d::SURFACE_HEIGHT_FIELD => {
            if axis == 0 {
                2
            } else {
                5
            }
        }
        three_d::SURFACE_SPHERE => {
            if axis == 0 {
                1
            } else {
                2
            }
        }
        three_d::SURFACE_CYLINDER => {
            if axis == 0 {
                2
            } else {
                3
            }
        }
        _ => {
            if axis == 0 {
                2
            } else {
                5
            }
        }
    };
    let val = *p.get(idx)?;
    if !val.is_finite() || val < 0.0 {
        return None;
    }
    Some(val as usize)
}

#[inline]
fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn params_for(surface_type: i32, p: &[f32], fu: f32, fv: f32) -> (f32, f32) {
    match surface_type {
        three_d::SURFACE_HEIGHT_FIELD => (lerp(p[0], p[1], fu), lerp(p[3], p[4], fv)),
        three_d::SURFACE_SPHERE => (fu * (2.0 * PI) as f32, fv * PI as f32),
        three_d::SURFACE_CYLINDER => (fu * (2.0 * PI) as f32, lerp(-p[1] * 0.5, p[1] * 0.5, fv)),
        _ => (lerp(p[0], p[1], fu), lerp(p[3], p[4], fv)),
    }
}

fn finite_difference_normals(verts: &[f32], normals: &mut [f32], u_count: usize, v_count: usize) {
    for i in 0..u_count {
        let ip = (i + 1).min(u_count - 1);
        let im = i.saturating_sub(1);
        for j in 0..v_count {
            let jp = (j + 1).min(v_count - 1);
            let jm = j.saturating_sub(1);
            let a = (ip * v_count + j) * 3;
            let b = (im * v_count + j) * 3;
            let c = (i * v_count + jp) * 3;
            let d = (i * v_count + jm) * 3;
            let dux = verts[a] - verts[b];
            let duy = verts[a + 1] - verts[b + 1];
            let duz = verts[a + 2] - verts[b + 2];
            let dvx = verts[c] - verts[d];
            let dvy = verts[c + 1] - verts[d + 1];
            let dvz = verts[c + 2] - verts[d + 2];
            let nx = duy * dvz - duz * dvy;
            let ny = duz * dvx - dux * dvz;
            let nz = dux * dvy - duy * dvx;
            let len = ((nx * nx + ny * ny + nz * nz) as f64).sqrt() as f32;
            let n = (i * v_count + j) * 3;
            if len > 1e-8 {
                normals[n] = nx / len;
                normals[n + 1] = ny / len;
                normals[n + 2] = nz / len;
            } else {
                normals[n] = 0.0;
                normals[n + 1] = 1.0;
                normals[n + 2] = 0.0;
            }
        }
    }
}
