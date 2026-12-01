//! Parametric mesh generators for `MESH_PRIMITIVE_3D` (opcode 120), matching `RcPrimitive3D`,
//! `RcPrimitive3DSolids`, `RcPrimitive3DSweep`, and `RcMonotonicCurveFit`.
//!
//! All 23 primitive types are supported, with exact CCW-from-outside winding and grid-edge-first
//! quad triangulation so wireframe edge masks select meridians/parallels/quad sides cleanly.

use std::collections::HashMap;
use std::f64::consts::PI;

use crate::three_d::Rc3DMeshData;
use crate::three_d::math::{cross3, perp_basis};
use crate::wire::three_d;

const DEFAULT_RADIAL: usize = 24;
const DEFAULT_TUBE_SIDES: usize = 14;
const DEFAULT_ROUND_SEG: usize = 4;
const MAX_SEGMENTS: usize = 512;
const MAX_GEOMETRY_ELEMENTS: usize = 3_000_000;
const MAX_TUBE_PER_SPAN: usize = 256;
const MAX_SCANLINE_WORK: u64 = 20_000_000;

/// Builds a parametric primitive mesh from `(prim_type, segments, flags, channels)`.
pub fn build_primitive(
    prim_type: i32,
    segments: f32,
    flags: i32,
    channels: &[Vec<f32>],
) -> Option<Rc3DMeshData> {
    let p = channels.first()?.as_slice();
    let uvm = (flags & three_d::FLAG_UV_MASK) >> three_d::FLAG_UV_SHIFT;
    let empty: &[f32] = &[];

    match prim_type {
        three_d::PRIM_SPHERE => {
            if p.len() < 4 {
                return None;
            }
            let slices = seg_count(segments, DEFAULT_RADIAL, 3);
            let stacks = lround(slices as f64 * 0.5).max(2) as usize;
            sphere_band(p[0], 0.0, PI as f32, stacks, slices, p[1], p[2], p[3], uvm)
        }
        three_d::PRIM_CYLINDER => {
            if p.len() < 7 {
                return None;
            }
            cylinder(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                p[5],
                p[6],
                seg_count(segments, DEFAULT_RADIAL, 3),
            )
        }
        three_d::PRIM_CONE => {
            if p.len() < 5 {
                return None;
            }
            cone(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                seg_count(segments, DEFAULT_RADIAL, 3),
            )
        }
        three_d::PRIM_CUBE => {
            if p.len() < 6 {
                return None;
            }
            cube(p[0], p[1], p[2], p[3], p[4], p[5], uvm)
        }
        three_d::PRIM_ROUNDED_CUBE => {
            if p.len() < 7 {
                return None;
            }
            rounded_cube(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                p[5],
                p[6],
                seg_count(segments, DEFAULT_ROUND_SEG, 1),
            )
        }
        three_d::PRIM_SPHERICAL_SECTOR => {
            if p.len() < 5 {
                return None;
            }
            let slices = seg_count(segments, DEFAULT_RADIAL, 3);
            let stacks = lround(slices as f64 / 3.0).max(2) as usize;
            spherical_sector(p[0], p[1], p[2], p[3], p[4], slices, stacks)
        }
        three_d::PRIM_SPHERICAL_DOME => {
            if p.len() < 5 {
                return None;
            }
            let slices = seg_count(segments, DEFAULT_RADIAL, 3);
            let stacks = lround(slices as f64 / 3.0).max(2) as usize;
            spherical_dome(p[0], p[1], p[2], p[3], p[4], slices, stacks)
        }
        three_d::PRIM_TUBE => tube(p, false, segments, flags),
        three_d::PRIM_CAP_TUBE => tube(p, true, segments, flags),
        three_d::PRIM_PROFILE_TUBE => {
            profile_tube(p, seg_count(segments, DEFAULT_TUBE_SIDES, 3), flags)
        }
        three_d::PRIM_TORUS => {
            if p.len() < 5 {
                return None;
            }
            let major_r = p[0];
            let minor_r = p[1];
            let major_seg = seg_count(segments, DEFAULT_RADIAL, 3);
            let ratio = if major_r.abs() > 1e-6 {
                (minor_r / major_r).abs()
            } else {
                0.5
            };
            let minor_seg = lround((major_seg as f32 * ratio) as f64).max(3) as usize;
            torus(
                major_r, minor_r, p[2], p[3], p[4], major_seg, minor_seg, uvm,
            )
        }
        three_d::PRIM_PLANE => {
            if p.len() < 5 {
                return None;
            }
            plane(p[0], p[1], p[2], p[3], p[4], uvm)
        }
        three_d::PRIM_EXTRUDE_CIRCLE => {
            if p.len() < 5 {
                return None;
            }
            extrude_circle(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                seg_count(segments, DEFAULT_RADIAL, 3),
            )
        }
        three_d::PRIM_EXTRUDE_SECTOR => {
            if p.len() < 7 {
                return None;
            }
            extrude_sector(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                p[5],
                p[6],
                seg_count(segments, DEFAULT_RADIAL, 1),
            )
        }
        three_d::PRIM_EXTRUDE_SEGMENT => {
            if p.len() < 7 {
                return None;
            }
            extrude_segment(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                p[5],
                p[6],
                seg_count(segments, DEFAULT_RADIAL, 1),
            )
        }
        three_d::PRIM_EXTRUDE_ARC => {
            if p.len() < 8 {
                return None;
            }
            extrude_arc(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                p[5],
                p[6],
                p[7],
                seg_count(segments, DEFAULT_RADIAL, 1),
            )
        }
        three_d::PRIM_EXTRUDE_ROUNDED_RECT => {
            if p.len() < 7 {
                return None;
            }
            extrude_rounded_rect(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                p[5],
                p[6],
                seg_count(segments, 6, 1),
            )
        }
        three_d::PRIM_EXTRUDE_SQUIRCLE => {
            if p.len() < 6 {
                return None;
            }
            extrude_squircle(
                p[0],
                p[1],
                p[2],
                p[3],
                p[4],
                p[5],
                seg_count(segments, 48, 8),
            )
        }
        three_d::PRIM_EXTRUDE_PATH => extrude_path(p),
        three_d::PRIM_LATHE => {
            let profile = channels.get(1).map(Vec::as_slice).unwrap_or(empty);
            let cx = p.first().copied().unwrap_or(0.0);
            let cy = p.get(1).copied().unwrap_or(0.0);
            let cz = p.get(2).copied().unwrap_or(0.0);
            lathe(profile, cx, cy, cz, seg_count(segments, DEFAULT_RADIAL, 3))
        }
        three_d::PRIM_SWEEP => {
            let xsec = channels.get(1).map(Vec::as_slice).unwrap_or(empty);
            let path = channels.get(2).map(Vec::as_slice).unwrap_or(empty);
            let scales = channels.get(3).map(Vec::as_slice);
            let twists = channels.get(4).map(Vec::as_slice);
            sweep(p, xsec, path, scales, twists)
        }
        three_d::PRIM_HELIX => {
            if p.len() < 4 {
                return None;
            }
            let cx = p.get(4).copied().unwrap_or(0.0);
            let cy = p.get(5).copied().unwrap_or(0.0);
            let cz = p.get(6).copied().unwrap_or(0.0);
            helix(
                p[0],
                p[1],
                p[2],
                p[3],
                cx,
                cy,
                cz,
                seg_count(segments, 12, 3),
            )
        }
        three_d::PRIM_ICOSPHERE => {
            if p.is_empty() {
                return None;
            }
            let cx = p.get(1).copied().unwrap_or(0.0);
            let cy = p.get(2).copied().unwrap_or(0.0);
            let cz = p.get(3).copied().unwrap_or(0.0);
            let subdiv = if segments > 0.0 {
                lround(segments as f64)
            } else {
                2
            }
            .clamp(0, 4) as usize;
            icosphere(p[0], cx, cy, cz, subdiv)
        }
        _ => None,
    }
}

#[inline]
fn lround(d: f64) -> i32 {
    if !d.is_finite() {
        return 0;
    }
    let t = d.trunc();
    let r = if (d - t).abs() >= 0.5 {
        t + d.signum()
    } else {
        t
    };
    r as i64 as i32
}

#[inline]
fn seg_count(segments: f32, default: usize, min_v: usize) -> usize {
    let n = if segments > 0.0 {
        lround(segments as f64).max(0) as usize
    } else {
        default
    };
    n.clamp(min_v, MAX_SEGMENTS)
}

#[inline]
fn alloc_floats(n: usize) -> Option<Vec<f32>> {
    if n > MAX_GEOMETRY_ELEMENTS {
        return None;
    }
    Some(vec![0.0; n])
}

#[inline]
fn alloc_ints(n: usize) -> Option<Vec<i32>> {
    if n > MAX_GEOMETRY_ELEMENTS {
        return None;
    }
    Some(vec![0; n])
}

fn concat_meshes(parts: &[Rc3DMeshData]) -> Option<Rc3DMeshData> {
    let all_uv = !parts.is_empty()
        && parts
            .iter()
            .all(|m| m.uv.as_ref().is_some_and(|u| !u.is_empty()));
    let nv: usize = parts.iter().map(|m| m.verts.len()).sum();
    let nn: usize = parts.iter().map(|m| m.normals.len()).sum();
    let ni: usize = parts.iter().map(|m| m.indices.len()).sum();
    let nu: usize = if all_uv {
        parts
            .iter()
            .map(|m| m.uv.as_ref().map_or(0, Vec::len))
            .sum()
    } else {
        0
    };

    if nv > MAX_GEOMETRY_ELEMENTS
        || nn > MAX_GEOMETRY_ELEMENTS
        || ni > MAX_GEOMETRY_ELEMENTS
        || nu > MAX_GEOMETRY_ELEMENTS
    {
        return None;
    }

    let mut verts = Vec::with_capacity(nv);
    let mut normals = Vec::with_capacity(nn);
    let mut indices = Vec::with_capacity(ni);
    let mut uv = if all_uv {
        Some(Vec::with_capacity(nu))
    } else {
        None
    };

    let mut base = 0i32;
    for m in parts {
        verts.extend_from_slice(&m.verts);
        normals.extend_from_slice(&m.normals);
        for &i in &m.indices {
            indices.push(i + base);
        }
        if let (Some(dst), Some(src)) = (&mut uv, &m.uv) {
            dst.extend_from_slice(src);
        }
        base += (m.verts.len() / 3) as i32;
    }

    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv,
    })
}

#[allow(clippy::too_many_arguments)]
fn disk(
    cx: f32,
    cy: f32,
    cz: f32,
    ux: f32,
    uy: f32,
    uz: f32,
    vx: f32,
    vy: f32,
    vz: f32,
    radius: f32,
    sides: usize,
    flip: bool,
) -> Option<Rc3DMeshData> {
    let mut nrm = cross3(ux, uy, uz, vx, vy, vz);
    if flip {
        nrm = [-nrm[0], -nrm[1], -nrm[2]];
    }
    let mut verts = alloc_floats((sides + 1) * 3)?;
    let mut normals = alloc_floats((sides + 1) * 3)?;
    for j in 0..sides {
        let phi = 2.0 * PI * (j as f64) / (sides as f64);
        let c = phi.cos() as f32;
        let s = phi.sin() as f32;
        let p = j * 3;
        verts[p] = cx + radius * (c * ux + s * vx);
        verts[p + 1] = cy + radius * (c * uy + s * vy);
        verts[p + 2] = cz + radius * (c * uz + s * vz);
        normals[p] = nrm[0];
        normals[p + 1] = nrm[1];
        normals[p + 2] = nrm[2];
    }
    let center = sides;
    verts[center * 3] = cx;
    verts[center * 3 + 1] = cy;
    verts[center * 3 + 2] = cz;
    normals[center * 3] = nrm[0];
    normals[center * 3 + 1] = nrm[1];
    normals[center * 3 + 2] = nrm[2];

    let mut indices = alloc_ints(sides * 3)?;
    let mut k = 0;
    for j in 0..sides {
        let j1 = (j + 1) % sides;
        if flip {
            indices[k] = center as i32;
            indices[k + 1] = j1 as i32;
            indices[k + 2] = j as i32;
        } else {
            indices[k] = center as i32;
            indices[k + 1] = j as i32;
            indices[k + 2] = j1 as i32;
        }
        k += 3;
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

// ---- Closed-form solids ----

#[allow(clippy::too_many_arguments)]
fn sphere_band(
    radius: f32,
    theta_min: f32,
    theta_max: f32,
    stacks: usize,
    slices: usize,
    cx: f32,
    cy: f32,
    cz: f32,
    uvm: i32,
) -> Option<Rc3DMeshData> {
    let rows = stacks + 1;
    let cols = slices + 1;
    let mut verts = alloc_floats(rows * cols * 3)?;
    let mut normals = alloc_floats(rows * cols * 3)?;
    let mut uv = if uvm != 0 {
        Some(alloc_floats(rows * cols * 2)?)
    } else {
        None
    };

    let mut p = 0;
    let mut q = 0;
    for i in 0..=stacks {
        let theta = theta_min + (theta_max - theta_min) * (i as f32) / (stacks as f32);
        let sin_t = (theta as f64).sin() as f32;
        let cos_t = (theta as f64).cos() as f32;
        for j in 0..=slices {
            let phi = 2.0 * PI * (j as f64) / (slices as f64);
            let nx = sin_t * (phi.cos() as f32);
            let ny = cos_t;
            let nz = sin_t * (phi.sin() as f32);
            normals[p] = nx;
            normals[p + 1] = ny;
            normals[p + 2] = nz;
            verts[p] = cx + nx * radius;
            verts[p + 1] = cy + ny * radius;
            verts[p + 2] = cz + nz * radius;
            p += 3;
            if let Some(ref mut u) = uv {
                u[q] = 1.0 - (j as f32) / (slices as f32);
                u[q + 1] = 1.0 - (i as f32) / (stacks as f32);
                q += 2;
            }
        }
    }

    let mut indices = alloc_ints(stacks * slices * 6)?;
    let mut k = 0;
    for i in 0..stacks {
        for j in 0..slices {
            let a = (i * cols + j) as i32;
            let b = ((i + 1) * cols + j) as i32;
            let c = ((i + 1) * cols + (j + 1)) as i32;
            let d = (i * cols + (j + 1)) as i32;
            indices[k] = d;
            indices[k + 1] = c;
            indices[k + 2] = b;
            indices[k + 3] = b;
            indices[k + 4] = a;
            indices[k + 5] = d;
            k += 6;
        }
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv,
    })
}

#[allow(clippy::too_many_arguments)]
fn torus(
    major_r: f32,
    minor_r: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    seg_u: usize,
    seg_v: usize,
    uvm: i32,
) -> Option<Rc3DMeshData> {
    let cols = seg_v + 1;
    let rows = seg_u + 1;
    let mut verts = alloc_floats(rows * cols * 3)?;
    let mut normals = alloc_floats(rows * cols * 3)?;
    let mut uv = if uvm != 0 {
        Some(alloc_floats(rows * cols * 2)?)
    } else {
        None
    };

    let mut p = 0;
    let mut q = 0;
    for i in 0..=seg_u {
        let u = 2.0 * PI * (i as f64) / (seg_u as f64);
        let cu = u.cos() as f32;
        let su = u.sin() as f32;
        for j in 0..=seg_v {
            let v = 2.0 * PI * (j as f64) / (seg_v as f64);
            let cv = v.cos() as f32;
            let sv = v.sin() as f32;
            normals[p] = cv * cu;
            normals[p + 1] = sv;
            normals[p + 2] = cv * su;
            verts[p] = cx + (major_r + minor_r * cv) * cu;
            verts[p + 1] = cy + minor_r * sv;
            verts[p + 2] = cz + (major_r + minor_r * cv) * su;
            p += 3;
            if let Some(ref mut uv_buf) = uv {
                uv_buf[q] = (i as f32) / (seg_u as f32);
                uv_buf[q + 1] = (j as f32) / (seg_v as f32);
                q += 2;
            }
        }
    }

    let mut indices = alloc_ints(seg_u * seg_v * 6)?;
    let mut k = 0;
    for i in 0..seg_u {
        for j in 0..seg_v {
            let a = (i * cols + j) as i32;
            let b = ((i + 1) * cols + j) as i32;
            let c = ((i + 1) * cols + (j + 1)) as i32;
            let d = (i * cols + (j + 1)) as i32;
            indices[k] = d;
            indices[k + 1] = c;
            indices[k + 2] = b;
            indices[k + 3] = b;
            indices[k + 4] = a;
            indices[k + 5] = d;
            k += 6;
        }
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv,
    })
}

fn plane(width: f32, height: f32, cx: f32, cy: f32, cz: f32, uvm: i32) -> Option<Rc3DMeshData> {
    let hw = width * 0.5;
    let hh = height * 0.5;
    let verts = vec![
        cx - hw,
        cy - hh,
        cz,
        cx + hw,
        cy - hh,
        cz,
        cx + hw,
        cy + hh,
        cz,
        cx - hw,
        cy + hh,
        cz,
    ];
    let normals = vec![0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0];
    let indices = vec![0, 1, 2, 2, 3, 0];
    let uv = if uvm != 0 {
        Some(vec![0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0])
    } else {
        None
    };
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv,
    })
}

const CUBE_FACE: [[f32; 3]; 6] = [
    [0.0, 0.0, 1.0],
    [0.0, 0.0, -1.0],
    [1.0, 0.0, 0.0],
    [-1.0, 0.0, 0.0],
    [0.0, 1.0, 0.0],
    [0.0, -1.0, 0.0],
];

const CUBE_CORNERS: [[i32; 12]; 6] = [
    [-1, -1, 1, 1, -1, 1, 1, 1, 1, -1, 1, 1],
    [1, -1, -1, -1, -1, -1, -1, 1, -1, 1, 1, -1],
    [1, -1, 1, 1, -1, -1, 1, 1, -1, 1, 1, 1],
    [-1, -1, -1, -1, -1, 1, -1, 1, 1, -1, 1, -1],
    [-1, 1, 1, 1, 1, 1, 1, 1, -1, -1, 1, -1],
    [-1, -1, -1, 1, -1, -1, 1, -1, 1, -1, -1, 1],
];

const CUBE_FACE_UV: [f32; 8] = [0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0];

fn cube(dx: f32, dy: f32, dz: f32, cx: f32, cy: f32, cz: f32, uvm: i32) -> Option<Rc3DMeshData> {
    let (hx, hy, hz) = (dx * 0.5, dy * 0.5, dz * 0.5);
    let mut verts = vec![0.0f32; 24 * 3];
    let mut normals = vec![0.0f32; 24 * 3];
    let mut indices = vec![0i32; 36];
    let mut uv = if uvm != 0 {
        Some(vec![0.0f32; 24 * 2])
    } else {
        None
    };

    let mut vp = 0;
    let mut ip = 0;
    let mut qp = 0;
    for f in 0..6 {
        let base = (f * 4) as i32;
        let corners = &CUBE_CORNERS[f];
        for c in 0..4 {
            verts[vp] = cx + (corners[c * 3] as f32) * hx;
            verts[vp + 1] = cy + (corners[c * 3 + 1] as f32) * hy;
            verts[vp + 2] = cz + (corners[c * 3 + 2] as f32) * hz;
            normals[vp] = CUBE_FACE[f][0];
            normals[vp + 1] = CUBE_FACE[f][1];
            normals[vp + 2] = CUBE_FACE[f][2];
            vp += 3;
            if let Some(ref mut uv_buf) = uv {
                uv_buf[qp] = CUBE_FACE_UV[c * 2];
                uv_buf[qp + 1] = CUBE_FACE_UV[c * 2 + 1];
                qp += 2;
            }
        }
        indices[ip] = base;
        indices[ip + 1] = base + 1;
        indices[ip + 2] = base + 2;
        indices[ip + 3] = base + 2;
        indices[ip + 4] = base + 3;
        indices[ip + 5] = base;
        ip += 6;
    }

    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv,
    })
}

fn cone(radius: f32, height: f32, cx: f32, cy: f32, cz: f32, seg: usize) -> Option<Rc3DMeshData> {
    let slant = ((height * height + radius * radius) as f64).sqrt() as f32;
    let n_y = if slant > 0.0 { radius / slant } else { 0.0 };
    let n_s = if slant > 0.0 { height / slant } else { 1.0 };
    let mut verts = alloc_floats((seg + 1) * 2 * 3)?;
    let mut normals = alloc_floats((seg + 1) * 2 * 3)?;
    for j in 0..=seg {
        let phi = 2.0 * PI * (j as f64) / (seg as f64);
        let c = phi.cos() as f32;
        let s = phi.sin() as f32;
        let b = j * 3;
        let a = (seg + 1 + j) * 3;
        verts[b] = cx + radius * c;
        verts[b + 1] = cy;
        verts[b + 2] = cz + radius * s;
        normals[b] = n_s * c;
        normals[b + 1] = n_y;
        normals[b + 2] = n_s * s;
        verts[a] = cx;
        verts[a + 1] = cy + height;
        verts[a + 2] = cz;
        normals[a] = n_s * c;
        normals[a + 1] = n_y;
        normals[a + 2] = n_s * s;
    }
    let mut indices = alloc_ints(seg * 3)?;
    for j in 0..seg {
        indices[j * 3] = j as i32;
        indices[j * 3 + 1] = (seg + 1 + j) as i32;
        indices[j * 3 + 2] = (j + 1) as i32;
    }
    let side = Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    };
    let base = disk(cx, cy, cz, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, radius, seg, false)?;
    concat_meshes(&[side, base])
}

#[allow(clippy::too_many_arguments)]
fn cylinder(
    radius: f32,
    x1: f32,
    y1: f32,
    z1: f32,
    x2: f32,
    y2: f32,
    z2: f32,
    seg: usize,
) -> Option<Rc3DMeshData> {
    let (mut ax, mut ay, mut az) = (x2 - x1, y2 - y1, z2 - z1);
    let len = (((ax * ax + ay * ay + az * az) as f64).sqrt() as f32).max(1e-6);
    ax /= len;
    ay /= len;
    az /= len;
    let (u, v) = perp_basis(ax, ay, az);
    let mut verts = alloc_floats((seg + 1) * 2 * 3)?;
    let mut normals = alloc_floats((seg + 1) * 2 * 3)?;
    for j in 0..=seg {
        let phi = 2.0 * PI * (j as f64) / (seg as f64);
        let c = phi.cos() as f32;
        let s = phi.sin() as f32;
        let dx = c * u[0] + s * v[0];
        let dy = c * u[1] + s * v[1];
        let dz = c * u[2] + s * v[2];
        let bi = j * 3;
        let ti = (seg + 1 + j) * 3;
        verts[bi] = x1 + radius * dx;
        verts[bi + 1] = y1 + radius * dy;
        verts[bi + 2] = z1 + radius * dz;
        verts[ti] = x2 + radius * dx;
        verts[ti + 1] = y2 + radius * dy;
        verts[ti + 2] = z2 + radius * dz;
        normals[bi] = dx;
        normals[bi + 1] = dy;
        normals[bi + 2] = dz;
        normals[ti] = dx;
        normals[ti + 1] = dy;
        normals[ti + 2] = dz;
    }
    let mut indices = alloc_ints(seg * 6)?;
    let mut k = 0;
    for j in 0..seg {
        let bj = j as i32;
        let bj1 = (j + 1) as i32;
        let tj = (seg + 1 + j) as i32;
        let tj1 = (seg + 1 + j + 1) as i32;
        indices[k] = tj;
        indices[k + 1] = bj;
        indices[k + 2] = bj1;
        indices[k + 3] = bj1;
        indices[k + 4] = tj1;
        indices[k + 5] = tj;
        k += 6;
    }
    let side = Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    };
    let cap_b = disk(
        x1, y1, z1, u[0], u[1], u[2], v[0], v[1], v[2], radius, seg, true,
    )?;
    let cap_t = disk(
        x2, y2, z2, u[0], u[1], u[2], v[0], v[1], v[2], radius, seg, false,
    )?;
    concat_meshes(&[side, cap_b, cap_t])
}

const ROUNDED_FACES: [(usize, i32); 6] = [(0, 1), (0, -1), (1, 1), (1, -1), (2, 1), (2, -1)];

#[allow(clippy::too_many_arguments)]
fn rounded_cube(
    dx: f32,
    dy: f32,
    dz: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    r: f32,
    seg: usize,
) -> Option<Rc3DMeshData> {
    let ex = (dx * 0.5 - r).max(0.0);
    let ey = (dy * 0.5 - r).max(0.0);
    let ez = (dz * 0.5 - r).max(0.0);
    let (ox, oy, oz) = (ex + r, ey + r, ez + r);
    let per_face = (seg + 1) * (seg + 1);
    let mut verts = alloc_floats(6 * per_face * 3)?;
    let mut normals = alloc_floats(6 * per_face * 3)?;
    let mut indices = alloc_ints(6 * seg * seg * 6)?;
    let mut vp = 0;
    let mut ip = 0;
    let mut vbase = 0i32;

    for &(axis, sign) in &ROUNDED_FACES {
        let mut u_dir = [0.0f32; 3];
        let mut v_dir = [0.0f32; 3];
        let mut n_dir = [0.0f32; 3];
        n_dir[axis] = sign as f32;
        match (axis, sign > 0) {
            (0, true) => {
                u_dir[1] = 1.0;
                v_dir[2] = 1.0;
            }
            (0, false) => {
                u_dir[2] = 1.0;
                v_dir[1] = 1.0;
            }
            (1, true) => {
                u_dir[2] = 1.0;
                v_dir[0] = 1.0;
            }
            (1, false) => {
                u_dir[0] = 1.0;
                v_dir[2] = 1.0;
            }
            (_, true) => {
                u_dir[0] = 1.0;
                v_dir[1] = 1.0;
            }
            (_, false) => {
                u_dir[1] = 1.0;
                v_dir[0] = 1.0;
            }
        }
        for s in 0..=seg {
            let u = (s as f32 / seg as f32) * 2.0 - 1.0;
            for t in 0..=seg {
                let w = (t as f32 / seg as f32) * 2.0 - 1.0;
                let px = n_dir[0] * ox + u_dir[0] * (u * ox) + v_dir[0] * (w * ox);
                let py = n_dir[1] * oy + u_dir[1] * (u * oy) + v_dir[1] * (w * oy);
                let pz = n_dir[2] * oz + u_dir[2] * (u * oz) + v_dir[2] * (w * oz);
                let qx = px.clamp(-ex, ex);
                let qy = py.clamp(-ey, ey);
                let qz = pz.clamp(-ez, ez);
                let (mut ddx, mut ddy, mut ddz) = (px - qx, py - qy, pz - qz);
                let mut l = ((ddx * ddx + ddy * ddy + ddz * ddz) as f64).sqrt() as f32;
                if l < 1e-6 {
                    ddx = n_dir[0];
                    ddy = n_dir[1];
                    ddz = n_dir[2];
                    l = 1.0;
                }
                let inv = 1.0 / l;
                verts[vp] = cx + qx + r * ddx * inv;
                verts[vp + 1] = cy + qy + r * ddy * inv;
                verts[vp + 2] = cz + qz + r * ddz * inv;
                normals[vp] = ddx * inv;
                normals[vp + 1] = ddy * inv;
                normals[vp + 2] = ddz * inv;
                vp += 3;
            }
        }
        let stride = (seg + 1) as i32;
        for s in 0..seg as i32 {
            for t in 0..seg as i32 {
                let a = vbase + s * stride + t;
                let b = vbase + (s + 1) * stride + t;
                let c = vbase + (s + 1) * stride + (t + 1);
                let d = vbase + s * stride + (t + 1);
                indices[ip] = a;
                indices[ip + 1] = b;
                indices[ip + 2] = c;
                indices[ip + 3] = c;
                indices[ip + 4] = d;
                indices[ip + 5] = a;
                ip += 6;
            }
        }
        vbase += per_face as i32;
    }

    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

fn spherical_sector(
    radius: f32,
    angle: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    slices: usize,
    stacks: usize,
) -> Option<Rc3DMeshData> {
    let cap = sphere_band(radius, 0.0, angle, stacks, slices, cx, cy, cz, 0)?;
    let ca = (angle as f64).cos() as f32;
    let sa = (angle as f64).sin() as f32;
    let ring_y = radius * ca;
    let ring_r = radius * sa;
    let mut verts = alloc_floats((slices + 1) * 2 * 3)?;
    let mut normals = alloc_floats((slices + 1) * 2 * 3)?;
    for j in 0..=slices {
        let phi = 2.0 * PI * (j as f64) / (slices as f64);
        let c = phi.cos() as f32;
        let s = phi.sin() as f32;
        let ri = j * 3;
        let ai = (slices + 1 + j) * 3;
        verts[ri] = cx + ring_r * c;
        verts[ri + 1] = cy + ring_y;
        verts[ri + 2] = cz + ring_r * s;
        verts[ai] = cx;
        verts[ai + 1] = cy;
        verts[ai + 2] = cz;
        let (nx, ny, nz) = (ca * c, -sa, ca * s);
        normals[ri] = nx;
        normals[ri + 1] = ny;
        normals[ri + 2] = nz;
        normals[ai] = nx;
        normals[ai + 1] = ny;
        normals[ai + 2] = nz;
    }
    let mut indices = alloc_ints(slices * 3)?;
    for j in 0..slices {
        indices[j * 3] = j as i32;
        indices[j * 3 + 1] = (j + 1) as i32;
        indices[j * 3 + 2] = (slices + 1 + j) as i32;
    }
    let cone_m = Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    };
    concat_meshes(&[cap, cone_m])
}

fn spherical_dome(
    radius: f32,
    angle: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    slices: usize,
    stacks: usize,
) -> Option<Rc3DMeshData> {
    let cap = sphere_band(radius, 0.0, angle, stacks, slices, cx, cy, cz, 0)?;
    let ring_y = radius * ((angle as f64).cos() as f32);
    let ring_r = radius * ((angle as f64).sin() as f32);
    let base = disk(
        cx,
        cy + ring_y,
        cz,
        1.0,
        0.0,
        0.0,
        0.0,
        0.0,
        1.0,
        ring_r,
        slices,
        false,
    )?;
    concat_meshes(&[cap, base])
}

const ICO_FACES: [i32; 60] = [
    0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1,
    8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
];

fn icosphere(radius: f32, cx: f32, cy: f32, cz: f32, subdiv: usize) -> Option<Rc3DMeshData> {
    let t = ((1.0 + 5.0f64.sqrt()) / 2.0) as f32;
    let base: [[f32; 3]; 12] = [
        [-1.0, t, 0.0],
        [1.0, t, 0.0],
        [-1.0, -t, 0.0],
        [1.0, -t, 0.0],
        [0.0, -1.0, t],
        [0.0, 1.0, t],
        [0.0, -1.0, -t],
        [0.0, 1.0, -t],
        [t, 0.0, -1.0],
        [t, 0.0, 1.0],
        [-t, 0.0, -1.0],
        [-t, 0.0, 1.0],
    ];
    let mut dirs: Vec<[f32; 3]> = base
        .iter()
        .map(|v| {
            let len = ((v[0] * v[0] + v[1] * v[1] + v[2] * v[2]) as f64).sqrt() as f32;
            [v[0] / len, v[1] / len, v[2] / len]
        })
        .collect();
    let mut tris: Vec<[i32; 3]> = (0..20)
        .map(|f| [ICO_FACES[f * 3], ICO_FACES[f * 3 + 1], ICO_FACES[f * 3 + 2]])
        .collect();
    let mut mid: HashMap<(i32, i32), i32> = HashMap::new();

    for _ in 0..subdiv {
        let mut next = Vec::with_capacity(tris.len() * 4);
        for tr in &tris {
            let mut get_mid = |i: i32, j: i32| -> i32 {
                let key = if i < j { (i, j) } else { (j, i) };
                if let Some(&idx) = mid.get(&key) {
                    return idx;
                }
                let a = dirs[i as usize];
                let b = dirs[j as usize];
                let (mx, my, mz) = (
                    (a[0] + b[0]) * 0.5,
                    (a[1] + b[1]) * 0.5,
                    (a[2] + b[2]) * 0.5,
                );
                let len = ((mx * mx + my * my + mz * mz) as f64).sqrt() as f32;
                let idx = dirs.len() as i32;
                dirs.push([mx / len, my / len, mz / len]);
                mid.insert(key, idx);
                idx
            };
            let a = get_mid(tr[0], tr[1]);
            let b = get_mid(tr[1], tr[2]);
            let c = get_mid(tr[2], tr[0]);
            next.push([tr[0], a, c]);
            next.push([tr[1], b, a]);
            next.push([tr[2], c, b]);
            next.push([a, b, c]);
        }
        tris = next;
    }

    let mut verts = alloc_floats(dirs.len() * 3)?;
    let mut normals = alloc_floats(dirs.len() * 3)?;
    for (i, d) in dirs.iter().enumerate() {
        verts[i * 3] = cx + radius * d[0];
        verts[i * 3 + 1] = cy + radius * d[1];
        verts[i * 3 + 2] = cz + radius * d[2];
        normals[i * 3] = d[0];
        normals[i * 3 + 1] = d[1];
        normals[i * 3 + 2] = d[2];
    }
    let mut indices = alloc_ints(tris.len() * 3)?;
    for (k, tr) in tris.iter().enumerate() {
        indices[k * 3] = tr[0];
        indices[k * 3 + 1] = tr[1];
        indices[k * 3 + 2] = tr[2];
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

fn lathe(profile: &[f32], cx: f32, cy: f32, cz: f32, seg: usize) -> Option<Rc3DMeshData> {
    let n_prof = profile.len() / 2;
    if n_prof < 2 {
        return None;
    }
    let cols = seg + 1;
    let mut verts = alloc_floats(n_prof * cols * 3)?;
    let mut normals = alloc_floats(n_prof * cols * 3)?;
    let mut pnr = vec![0.0f32; n_prof];
    let mut pny = vec![0.0f32; n_prof];
    for e in 0..(n_prof - 1) {
        let dr = profile[(e + 1) * 2] - profile[e * 2];
        let dy = profile[(e + 1) * 2 + 1] - profile[e * 2 + 1];
        let (mut nr, mut ny) = (dy, -dr);
        let len = ((nr * nr + ny * ny) as f64).sqrt() as f32;
        if len > 1e-9 {
            nr /= len;
            ny /= len;
        }
        pnr[e] += nr;
        pny[e] += ny;
        pnr[e + 1] += nr;
        pny[e + 1] += ny;
    }
    for i in 0..n_prof {
        let len = ((pnr[i] * pnr[i] + pny[i] * pny[i]) as f64).sqrt() as f32;
        if len > 1e-9 {
            pnr[i] /= len;
            pny[i] /= len;
        } else {
            pnr[i] = 1.0;
            pny[i] = 0.0;
        }
    }
    for i in 0..n_prof {
        let r = profile[i * 2];
        let y = profile[i * 2 + 1];
        for j in 0..=seg {
            let phi = 2.0 * PI * (j as f64) / (seg as f64);
            let c = phi.cos() as f32;
            let s = phi.sin() as f32;
            let idx = (i * cols + j) * 3;
            verts[idx] = cx + r * c;
            verts[idx + 1] = cy + y;
            verts[idx + 2] = cz + r * s;
            normals[idx] = pnr[i] * c;
            normals[idx + 1] = pny[i];
            normals[idx + 2] = pnr[i] * s;
        }
    }
    let mut indices = alloc_ints((n_prof - 1) * seg * 6)?;
    let mut k = 0;
    for i in 0..(n_prof - 1) {
        for j in 0..seg {
            let a = (i * cols + j) as i32;
            let b = (i * cols + j + 1) as i32;
            let c = ((i + 1) * cols + j) as i32;
            let d = ((i + 1) * cols + j + 1) as i32;
            indices[k] = b;
            indices[k + 1] = a;
            indices[k + 2] = c;
            indices[k + 3] = c;
            indices[k + 4] = d;
            indices[k + 5] = b;
            k += 6;
        }
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

// ---- Extruded 2D shapes ----

fn fan_cap(count: usize) -> Option<(Vec<i32>, Vec<usize>)> {
    let center = count as i32;
    let mut cap = alloc_ints(count * 3)?;
    let mut loop_idx = Vec::with_capacity(count);
    for j in 0..count {
        let j1 = (j + 1) % count;
        cap[j * 3] = center;
        cap[j * 3 + 1] = j as i32;
        cap[j * 3 + 2] = j1 as i32;
        loop_idx.push(j);
    }
    Some((cap, loop_idx))
}

fn extrude_2d(
    poly2d: &[f32],
    cap_tris: &[i32],
    loop_idx: &[usize],
    depth: f32,
    cx: f32,
    cy: f32,
    cz: f32,
) -> Option<Rc3DMeshData> {
    let np = poly2d.len() / 2;
    let hd = depth * 0.5;
    let le = loop_idx.len();
    let vcount = np * 2 + le * 4;
    let mut verts = alloc_floats(vcount * 3)?;
    let mut normals = alloc_floats(vcount * 3)?;
    for i in 0..np {
        let (x, y) = (poly2d[i * 2], poly2d[i * 2 + 1]);
        let f = i * 3;
        verts[f] = cx + x;
        verts[f + 1] = cy + y;
        verts[f + 2] = cz + hd;
        normals[f + 2] = 1.0;
        let b = (np + i) * 3;
        verts[b] = cx + x;
        verts[b + 1] = cy + y;
        verts[b + 2] = cz - hd;
        normals[b + 2] = -1.0;
    }
    let mut indices = alloc_ints(cap_tris.len() * 2 + le * 6)?;
    let mut io = 0;
    let mut t = 0;
    while t + 2 < cap_tris.len() {
        indices[io] = cap_tris[t];
        indices[io + 1] = cap_tris[t + 1];
        indices[io + 2] = cap_tris[t + 2];
        io += 3;
        t += 3;
    }
    t = 0;
    while t + 2 < cap_tris.len() {
        indices[io] = np as i32 + cap_tris[t];
        indices[io + 1] = np as i32 + cap_tris[t + 2];
        indices[io + 2] = np as i32 + cap_tris[t + 1];
        io += 3;
        t += 3;
    }
    let side_base = np * 2;
    for e in 0..le {
        let ia = loop_idx[e];
        let ib = loop_idx[(e + 1) % le];
        let (ax, ay) = (poly2d[ia * 2], poly2d[ia * 2 + 1]);
        let (bx, by) = (poly2d[ib * 2], poly2d[ib * 2 + 1]);
        let (mut nx, mut ny) = (by - ay, -(bx - ax));
        let len = ((nx * nx + ny * ny) as f64).sqrt() as f32;
        if len > 1e-9 {
            nx /= len;
            ny /= len;
        }
        let base = side_base + e * 4;
        set_v(
            &mut verts,
            &mut normals,
            base,
            cx + ax,
            cy + ay,
            cz + hd,
            nx,
            ny,
            0.0,
        );
        set_v(
            &mut verts,
            &mut normals,
            base + 1,
            cx + bx,
            cy + by,
            cz + hd,
            nx,
            ny,
            0.0,
        );
        set_v(
            &mut verts,
            &mut normals,
            base + 2,
            cx + ax,
            cy + ay,
            cz - hd,
            nx,
            ny,
            0.0,
        );
        set_v(
            &mut verts,
            &mut normals,
            base + 3,
            cx + bx,
            cy + by,
            cz - hd,
            nx,
            ny,
            0.0,
        );
        let b = base as i32;
        indices[io] = b;
        indices[io + 1] = b + 2;
        indices[io + 2] = b + 3;
        indices[io + 3] = b;
        indices[io + 4] = b + 3;
        indices[io + 5] = b + 1;
        io += 6;
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

#[allow(clippy::too_many_arguments)]
fn set_v(
    verts: &mut [f32],
    normals: &mut [f32],
    i: usize,
    x: f32,
    y: f32,
    z: f32,
    nx: f32,
    ny: f32,
    nz: f32,
) {
    let p = i * 3;
    verts[p] = x;
    verts[p + 1] = y;
    verts[p + 2] = z;
    normals[p] = nx;
    normals[p + 1] = ny;
    normals[p + 2] = nz;
}

fn extrude_circle(
    radius: f32,
    depth: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    sides: usize,
) -> Option<Rc3DMeshData> {
    let mut poly = vec![0.0f32; (sides + 1) * 2];
    for j in 0..sides {
        let phi = 2.0 * PI * (j as f64) / (sides as f64);
        poly[j * 2] = radius * (phi.cos() as f32);
        poly[j * 2 + 1] = radius * (phi.sin() as f32);
    }
    let (cap, loop_idx) = fan_cap(sides)?;
    extrude_2d(&poly, &cap, &loop_idx, depth, cx, cy, cz)
}

#[allow(clippy::too_many_arguments)]
fn extrude_sector(
    radius: f32,
    a0: f32,
    sweep_a: f32,
    depth: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    n: usize,
) -> Option<Rc3DMeshData> {
    let mut poly = vec![0.0f32; (n + 2) * 2];
    for k in 0..=n {
        let phi = (a0 + sweep_a * (k as f32) / (n as f32)) as f64;
        poly[(1 + k) * 2] = radius * (phi.cos() as f32);
        poly[(1 + k) * 2 + 1] = radius * (phi.sin() as f32);
    }
    let mut cap = alloc_ints(n * 3)?;
    for k in 0..n {
        cap[k * 3] = 0;
        cap[k * 3 + 1] = (1 + k) as i32;
        cap[k * 3 + 2] = (2 + k) as i32;
    }
    let loop_idx: Vec<usize> = (0..=(n + 1)).collect();
    extrude_2d(&poly, &cap, &loop_idx, depth, cx, cy, cz)
}

#[allow(clippy::too_many_arguments)]
fn extrude_segment(
    radius: f32,
    a0: f32,
    sweep_a: f32,
    depth: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    n: usize,
) -> Option<Rc3DMeshData> {
    let mut poly = vec![0.0f32; (n + 1) * 2];
    for k in 0..=n {
        let phi = (a0 + sweep_a * (k as f32) / (n as f32)) as f64;
        poly[k * 2] = radius * (phi.cos() as f32);
        poly[k * 2 + 1] = radius * (phi.sin() as f32);
    }
    let mut cap = alloc_ints(n.saturating_sub(1) * 3)?;
    let mut mi = 0;
    for k in 1..n {
        cap[mi] = 0;
        cap[mi + 1] = k as i32;
        cap[mi + 2] = (k + 1) as i32;
        mi += 3;
    }
    let loop_idx: Vec<usize> = (0..=n).collect();
    extrude_2d(&poly, &cap, &loop_idx, depth, cx, cy, cz)
}

#[allow(clippy::too_many_arguments)]
fn extrude_arc(
    r0: f32,
    r1: f32,
    a0: f32,
    sweep_a: f32,
    depth: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    n: usize,
) -> Option<Rc3DMeshData> {
    let inner = n + 1;
    let mut poly = vec![0.0f32; 2 * (n + 1) * 2];
    for k in 0..=n {
        let phi = (a0 + sweep_a * (k as f32) / (n as f32)) as f64;
        let c = phi.cos() as f32;
        let s = phi.sin() as f32;
        poly[k * 2] = r1 * c;
        poly[k * 2 + 1] = r1 * s;
        let ii = inner + k;
        poly[ii * 2] = r0 * c;
        poly[ii * 2 + 1] = r0 * s;
    }
    let mut cap = alloc_ints(n * 6)?;
    let mut mi = 0;
    for k in 0..n {
        let (o0, o1) = (k as i32, (k + 1) as i32);
        let (i0, i1) = ((inner + k) as i32, (inner + k + 1) as i32);
        cap[mi] = o0;
        cap[mi + 1] = o1;
        cap[mi + 2] = i1;
        cap[mi + 3] = o0;
        cap[mi + 4] = i1;
        cap[mi + 5] = i0;
        mi += 6;
    }
    let mut loop_idx = Vec::with_capacity(2 * (n + 1));
    for k in 0..=n {
        loop_idx.push(k);
    }
    for k in (0..=n).rev() {
        loop_idx.push(inner + k);
    }
    extrude_2d(&poly, &cap, &loop_idx, depth, cx, cy, cz)
}

#[allow(clippy::too_many_arguments)]
fn extrude_rounded_rect(
    width: f32,
    height: f32,
    cr_in: f32,
    depth: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    cseg: usize,
) -> Option<Rc3DMeshData> {
    let (hw, hh) = (width * 0.5, height * 0.5);
    let cr = cr_in.clamp(0.0, hw.min(hh));
    let (ix, iy) = (hw - cr, hh - cr);
    let ccx = [ix, ix, -ix, -ix];
    let ccy = [-iy, iy, iy, -iy];
    let start_a = [-(PI / 2.0) as f32, 0.0f32, (PI / 2.0) as f32, PI as f32];
    let per = cseg + 1;
    let pcount = 4 * per;
    let mut poly = vec![0.0f32; (pcount + 1) * 2];
    let mut pi = 0;
    for corner in 0..4 {
        for s in 0..=cseg {
            let ang = (start_a[corner] as f64) + (PI / 2.0) * (s as f64) / (cseg as f64);
            poly[pi * 2] = ccx[corner] + cr * (ang.cos() as f32);
            poly[pi * 2 + 1] = ccy[corner] + cr * (ang.sin() as f32);
            pi += 1;
        }
    }
    let (cap, loop_idx) = fan_cap(pcount)?;
    extrude_2d(&poly, &cap, &loop_idx, depth, cx, cy, cz)
}

fn extrude_squircle(
    radius: f32,
    exponent: f32,
    depth: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    samples: usize,
) -> Option<Rc3DMeshData> {
    let e = if exponent <= 0.0 { 4.0 } else { exponent };
    let p2 = (2.0 / e) as f64;
    let mut poly = vec![0.0f32; (samples + 1) * 2];
    for j in 0..samples {
        let phi = 2.0 * PI * (j as f64) / (samples as f64);
        let ct = phi.cos() as f32;
        let st = phi.sin() as f32;
        let sct = if ct > 0.0 {
            1.0
        } else if ct < 0.0 {
            -1.0
        } else {
            0.0
        };
        let sst = if st > 0.0 {
            1.0
        } else if st < 0.0 {
            -1.0
        } else {
            0.0
        };
        poly[j * 2] = radius * sct * ((ct.abs() as f64).powf(p2) as f32);
        poly[j * 2 + 1] = radius * sst * ((st.abs() as f64).powf(p2) as f32);
    }
    let (cap, loop_idx) = fan_cap(samples)?;
    extrude_2d(&poly, &cap, &loop_idx, depth, cx, cy, cz)
}

// ---- Monotone cubic Hermite spline (matching RcMonotonicCurveFit.kt) ----

struct MonotonicCurveFit {
    t: Vec<f64>,
    y: Vec<Vec<f64>>,
    tangent: Vec<Vec<f64>>,
    sorted: bool,
}

impl MonotonicCurveFit {
    fn new(time: Vec<f64>, y: Vec<Vec<f64>>) -> Self {
        let n = time.len();
        let dim = y[0].len();
        let sorted = time.windows(2).all(|w| w[1] >= w[0]);
        let mut slope = vec![vec![0.0; dim]; n - 1];
        let mut tangent = vec![vec![0.0; dim]; n];
        for j in 0..dim {
            for i in 0..(n - 1) {
                let dt = time[i + 1] - time[i];
                slope[i][j] = (y[i + 1][j] - y[i][j]) / dt;
                if i == 0 {
                    tangent[i][j] = slope[i][j];
                } else {
                    tangent[i][j] = (slope[i - 1][j] + slope[i][j]) * 0.5;
                }
            }
            tangent[n - 1][j] = slope[n - 2][j];
        }
        for i in 0..(n - 1) {
            for j in 0..dim {
                if slope[i][j] == 0.0 {
                    tangent[i][j] = 0.0;
                    tangent[i + 1][j] = 0.0;
                } else {
                    let a = tangent[i][j] / slope[i][j];
                    let b = tangent[i + 1][j] / slope[i][j];
                    let hh = a.hypot(b);
                    if hh > 9.0 {
                        let tt = 3.0 / hh;
                        tangent[i][j] = tt * a * slope[i][j];
                        tangent[i + 1][j] = tt * b * slope[i][j];
                    }
                }
            }
        }
        Self {
            t: time,
            y,
            tangent,
            sorted,
        }
    }

    fn interval(&self, t: f64, inclusive: bool) -> usize {
        let last = self.t.len() - 1;
        if !self.sorted {
            for i in 0..last {
                if if inclusive {
                    t <= self.t[i + 1]
                } else {
                    t < self.t[i + 1]
                } {
                    return i;
                }
            }
            return last;
        }
        let (mut lo, mut hi) = (0, last);
        while lo < hi {
            let mid = (lo + hi) >> 1;
            let end = self.t[mid + 1];
            if if inclusive { t <= end } else { t < end } {
                hi = mid;
            } else {
                lo = mid + 1;
            }
        }
        lo
    }

    fn exact_knot(&self, t: f64, limit: usize) -> Option<usize> {
        if !self.sorted {
            return (0..=limit).find(|&i| t == self.t[i]);
        }
        let (mut lo, mut hi) = (0, limit + 1);
        while lo < hi {
            let mid = (lo + hi) >> 1;
            if self.t[mid] < t {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        if lo <= limit && self.t[lo] == t {
            Some(lo)
        } else {
            None
        }
    }

    fn interpolate(h: f64, x: f64, y1: f64, y2: f64, t1: f64, t2: f64) -> f64 {
        let x2 = x * x;
        let x3 = x2 * x;
        -2.0 * x3 * y2 + 3.0 * x2 * y2 + 2.0 * x3 * y1 - 3.0 * x2 * y1
            + y1
            + h * t2 * x3
            + h * t1 * x3
            - h * t2 * x2
            - 2.0 * h * t1 * x2
            + h * t1 * x
    }

    fn diff(h: f64, x: f64, y1: f64, y2: f64, t1: f64, t2: f64) -> f64 {
        let x2 = x * x;
        -6.0 * x2 * y2 + 6.0 * x * y2 + 6.0 * x2 * y1 - 6.0 * x * y1
            + 3.0 * h * t2 * x2
            + 3.0 * h * t1 * x2
            - 2.0 * h * t2 * x
            - 4.0 * h * t1 * x
            + h * t1
    }

    fn get_slope(&self, mut t: f64, out: &mut [f64]) {
        let n = self.t.len();
        if t <= self.t[0] {
            t = self.t[0];
        } else if t >= self.t[n - 1] {
            t = self.t[n - 1];
        }
        if t.is_nan() {
            return;
        }
        let i = self.interval(t, true);
        if i >= n - 1 {
            return;
        }
        let h = self.t[i + 1] - self.t[i];
        let x = (t - self.t[i]) / h;
        for (j, slot) in out.iter_mut().enumerate() {
            *slot = Self::diff(
                h,
                x,
                self.y[i][j],
                self.y[i + 1][j],
                self.tangent[i][j],
                self.tangent[i + 1][j],
            ) / h;
        }
    }

    fn get_pos(&self, t: f64, out: &mut [f64]) {
        let n = self.t.len();
        let dim = out.len();
        if t <= self.t[0] {
            let mut tmp = vec![0.0; dim];
            self.get_slope(self.t[0], &mut tmp);
            for j in 0..dim {
                out[j] = self.y[0][j] + (t - self.t[0]) * tmp[j];
            }
            return;
        }
        if t >= self.t[n - 1] {
            let mut tmp = vec![0.0; dim];
            self.get_slope(self.t[n - 1], &mut tmp);
            for j in 0..dim {
                out[j] = self.y[n - 1][j] + (t - self.t[n - 1]) * tmp[j];
            }
            return;
        }
        if t.is_nan() {
            return;
        }
        let i = self.interval(t, false);
        if let Some(hit) = self.exact_knot(t, i.min(n - 2)) {
            out[..dim].copy_from_slice(&self.y[hit][..dim]);
        }
        if i < n - 1 {
            let h = self.t[i + 1] - self.t[i];
            let x = (t - self.t[i]) / h;
            for (j, slot) in out.iter_mut().enumerate() {
                *slot = Self::interpolate(
                    h,
                    x,
                    self.y[i][j],
                    self.y[i + 1][j],
                    self.tangent[i][j],
                    self.tangent[i + 1][j],
                );
            }
        }
    }

    fn get_pos_at(&self, t: f64, j: usize) -> f64 {
        let mut tmp = vec![0.0; self.y[0].len()];
        self.get_pos(t, &mut tmp);
        tmp[j]
    }
}

// ---- Swept shapes: tube, profile_tube, sweep, helix, extrude_path ----

#[allow(clippy::too_many_arguments)]
fn build_tube_from_centerline(
    px: &[f32],
    py: &[f32],
    pz: &[f32],
    tx: &[f32],
    ty: &[f32],
    tz: &[f32],
    radii: &[f32],
    sides: usize,
    capped: bool,
) -> Option<Rc3DMeshData> {
    let n = px.len();
    let cols = sides + 1;
    let mut verts = alloc_floats(n * cols * 3)?;
    let mut normals = alloc_floats(n * cols * 3)?;
    let (mut u, mut vv) = perp_basis(tx[0], ty[0], tz[0]);

    for i in 0..n {
        if i > 0 {
            let dot = u[0] * tx[i] + u[1] * ty[i] + u[2] * tz[i];
            u[0] -= dot * tx[i];
            u[1] -= dot * ty[i];
            u[2] -= dot * tz[i];
            let ul = ((u[0] * u[0] + u[1] * u[1] + u[2] * u[2]) as f64).sqrt() as f32;
            if ul < 1e-6 {
                let (nu, nv) = perp_basis(tx[i], ty[i], tz[i]);
                u = nu;
                vv = nv;
            } else {
                u[0] /= ul;
                u[1] /= ul;
                u[2] /= ul;
                vv = cross3(tx[i], ty[i], tz[i], u[0], u[1], u[2]);
            }
        }
        let ri = radii[i];
        for j in 0..=sides {
            let phi = 2.0 * PI * (j as f64) / (sides as f64);
            let c = phi.cos() as f32;
            let s = phi.sin() as f32;
            let dx = c * u[0] + s * vv[0];
            let dy = c * u[1] + s * vv[1];
            let dz = c * u[2] + s * vv[2];
            let p = (i * cols + j) * 3;
            verts[p] = px[i] + ri * dx;
            verts[p + 1] = py[i] + ri * dy;
            verts[p + 2] = pz[i] + ri * dz;
            normals[p] = dx;
            normals[p + 1] = dy;
            normals[p + 2] = dz;
        }
    }

    let mut indices = alloc_ints((n - 1) * sides * 6)?;
    let mut k = 0;
    for i in 0..(n - 1) {
        for j in 0..sides {
            let a = (i * cols + j) as i32;
            let b = (i * cols + j + 1) as i32;
            let cc = ((i + 1) * cols + j) as i32;
            let d = ((i + 1) * cols + j + 1) as i32;
            indices[k] = cc;
            indices[k + 1] = a;
            indices[k + 2] = b;
            indices[k + 3] = b;
            indices[k + 4] = d;
            indices[k + 5] = cc;
            k += 6;
        }
    }
    let wall = Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    };
    if !capped {
        return Some(wall);
    }
    let (u0, v0) = perp_basis(tx[0], ty[0], tz[0]);
    let (u1, v1) = perp_basis(tx[n - 1], ty[n - 1], tz[n - 1]);
    let cap0 = disk(
        px[0], py[0], pz[0], u0[0], u0[1], u0[2], v0[0], v0[1], v0[2], radii[0], sides, true,
    )?;
    let cap1 = disk(
        px[n - 1],
        py[n - 1],
        pz[n - 1],
        u1[0],
        u1[1],
        u1[2],
        v1[0],
        v1[1],
        v1[2],
        radii[n - 1],
        sides,
        false,
    )?;
    concat_meshes(&[wall, cap0, cap1])
}

fn build_position_fit(cxp: &[f32], cyp: &[f32], czp: &[f32]) -> (Vec<f64>, MonotonicCurveFit) {
    let cn = cxp.len();
    let mut knot = vec![0.0f64; cn];
    let mut y = vec![vec![0.0; 3]; cn];
    y[0] = vec![cxp[0] as f64, cyp[0] as f64, czp[0] as f64];
    for i in 1..cn {
        let dx = cxp[i] - cxp[i - 1];
        let dy = cyp[i] - cyp[i - 1];
        let dz = czp[i] - czp[i - 1];
        let d = ((dx * dx + dy * dy + dz * dz) as f64).sqrt();
        knot[i] = knot[i - 1] + d.max(1e-4);
        y[i] = vec![cxp[i] as f64, cyp[i] as f64, czp[i] as f64];
    }
    let fit = MonotonicCurveFit::new(knot.clone(), y);
    (knot, fit)
}

#[allow(clippy::too_many_arguments)]
fn spline_sweep(
    fit: &MonotonicCurveFit,
    knot: &[f64],
    sides: usize,
    capped: bool,
    path_per_span: f32,
    radius_fit: Option<&MonotonicCurveFit>,
    const_radius: f32,
) -> Option<Rc3DMeshData> {
    let cn = knot.len();
    let manual = path_per_span > 0.0;
    let fixed_ns = if manual {
        lround(path_per_span as f64).clamp(1, MAX_TUBE_PER_SPAN as i32) as usize
    } else {
        0
    };
    let mut per_span = vec![0usize; cn - 1];
    let mut total: usize = 1;
    let mut a = [0.0f64; 3];
    let mut b = [0.0f64; 3];
    for i in 0..(cn - 1) {
        let ns = if manual {
            fixed_ns
        } else {
            let (k0, k1) = (knot[i], knot[i + 1]);
            let r_mid = radius_fit
                .map(|rf| rf.get_pos_at((k0 + k1) * 0.5, 0) as f32)
                .unwrap_or(const_radius);
            let step = (2.0 * (r_mid.abs() as f64) * (PI / sides as f64).sin()).max(1e-4);
            let mut arc = 0.0;
            fit.get_pos(k0, &mut a);
            for s in 1..=6 {
                fit.get_pos(k0 + (k1 - k0) * (s as f64) / 6.0, &mut b);
                let (dx, dy, dz) = (b[0] - a[0], b[1] - a[1], b[2] - a[2]);
                arc += (dx * dx + dy * dy + dz * dz).sqrt();
                a = b;
            }
            lround(arc / step).clamp(1, MAX_TUBE_PER_SPAN as i32) as usize
        };
        per_span[i] = ns;
        total = total.checked_add(ns)?;
    }

    if (total as u64) * ((sides + 1) as u64) * 3 > MAX_GEOMETRY_ELEMENTS as u64 {
        return None;
    }

    let mut px = vec![0.0f32; total];
    let mut py = vec![0.0f32; total];
    let mut pz = vec![0.0f32; total];
    let mut tx = vec![0.0f32; total];
    let mut ty = vec![0.0f32; total];
    let mut tz = vec![0.0f32; total];
    let mut radii = vec![0.0f32; total];
    let mut pos = [0.0f64; 3];
    let mut slope = [0.0f64; 3];
    let (mut ptx, mut pty, mut ptz) = (0.0f32, 1.0f32, 0.0f32);
    let mut w = 0;

    let mut sample = |t: f64, w: &mut usize| {
        fit.get_pos(t, &mut pos);
        fit.get_slope(t, &mut slope);
        px[*w] = pos[0] as f32;
        py[*w] = pos[1] as f32;
        pz[*w] = pos[2] as f32;
        let (sx, sy, sz) = (slope[0] as f32, slope[1] as f32, slope[2] as f32);
        let l = ((sx * sx + sy * sy + sz * sz) as f64).sqrt() as f32;
        if l < 1e-6 {
            tx[*w] = ptx;
            ty[*w] = pty;
            tz[*w] = ptz;
        } else {
            tx[*w] = sx / l;
            ty[*w] = sy / l;
            tz[*w] = sz / l;
            ptx = tx[*w];
            pty = ty[*w];
            ptz = tz[*w];
        }
        radii[*w] = radius_fit
            .map(|rf| (rf.get_pos_at(t, 0) as f32).max(0.0))
            .unwrap_or(const_radius);
        *w += 1;
    };

    for i in 0..(cn - 1) {
        let (k0, k1) = (knot[i], knot[i + 1]);
        let ns = per_span[i];
        for s in 0..ns {
            let t = k0 + (k1 - k0) * (s as f64) / (ns as f64);
            sample(t, &mut w);
        }
    }
    sample(knot[cn - 1], &mut w);
    build_tube_from_centerline(&px, &py, &pz, &tx, &ty, &tz, &radii, sides, capped)
}

fn catmull(p0: f32, p1: f32, p2: f32, p3: f32, t: f32) -> f32 {
    let t2 = t * t;
    let t3 = t2 * t;
    0.5 * ((2.0 * p1)
        + (-p0 + p2) * t
        + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
        + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
}

fn tube(params: &[f32], capped: bool, segments: f32, flags: i32) -> Option<Rc3DMeshData> {
    if params.is_empty() {
        return None;
    }
    let radius = params[0];
    let manual_density = (flags & three_d::FLAG_TUBE_PATH_DENSITY) != 0;
    let off = if manual_density { 2 } else { 1 };
    if params.len() < off {
        return None;
    }
    let path_per_span = if manual_density { params[1] } else { 0.0 };
    let cn = (params.len() - off) / 3;
    if cn < 2 {
        return None;
    }
    let mut cxp = vec![0.0f32; cn];
    let mut cyp = vec![0.0f32; cn];
    let mut czp = vec![0.0f32; cn];
    for i in 0..cn {
        cxp[i] = params[off + i * 3];
        cyp[i] = params[off + i * 3 + 1];
        czp[i] = params[off + i * 3 + 2];
    }
    let sides = seg_count(segments, DEFAULT_TUBE_SIDES, 3);
    if (flags & three_d::FLAG_TUBE_LEGACY) != 0 {
        let (px, py, pz) = if (flags & three_d::FLAG_SPLINE) != 0 {
            let per = if path_per_span > 0.0 {
                lround(path_per_span as f64).clamp(1, MAX_TUBE_PER_SPAN as i32) as usize
            } else {
                seg_count(segments, 8, 1)
            };
            let n = (cn - 1) * per + 1;
            if (n as u64) * ((sides + 1) as u64) * 3 > MAX_GEOMETRY_ELEMENTS as u64 {
                return None;
            }
            let (mut px, mut py, mut pz) = (vec![0.0; n], vec![0.0; n], vec![0.0; n]);
            let mut w = 0;
            for i in 0..(cn - 1) {
                let i0 = i.saturating_sub(1);
                let i2 = i + 1;
                let i3 = (i + 2).min(cn - 1);
                for s in 0..per {
                    let t = (s as f32) / (per as f32);
                    px[w] = catmull(cxp[i0], cxp[i], cxp[i2], cxp[i3], t);
                    py[w] = catmull(cyp[i0], cyp[i], cyp[i2], cyp[i3], t);
                    pz[w] = catmull(czp[i0], czp[i], czp[i2], czp[i3], t);
                    w += 1;
                }
            }
            px[w] = cxp[cn - 1];
            py[w] = cyp[cn - 1];
            pz[w] = czp[cn - 1];
            (px, py, pz)
        } else {
            (cxp, cyp, czp)
        };
        let n = px.len();
        let (mut tx, mut ty, mut tz) = (vec![0.0; n], vec![0.0; n], vec![0.0; n]);
        for i in 0..n {
            let (mut ax, mut ay, mut az) = (0.0f32, 0.0, 0.0);
            if i > 0 {
                ax += px[i] - px[i - 1];
                ay += py[i] - py[i - 1];
                az += pz[i] - pz[i - 1];
            }
            if i + 1 < n {
                ax += px[i + 1] - px[i];
                ay += py[i + 1] - py[i];
                az += pz[i + 1] - pz[i];
            }
            let l = ((ax * ax + ay * ay + az * az) as f64).sqrt() as f32;
            if l < 1e-6 {
                tx[i] = 0.0;
                ty[i] = 1.0;
                tz[i] = 0.0;
            } else {
                tx[i] = ax / l;
                ty[i] = ay / l;
                tz[i] = az / l;
            }
        }
        let radii = vec![radius; n];
        return build_tube_from_centerline(&px, &py, &pz, &tx, &ty, &tz, &radii, sides, capped);
    }

    let (knot, fit) = build_position_fit(&cxp, &cyp, &czp);
    spline_sweep(&fit, &knot, sides, capped, path_per_span, None, radius)
}

fn profile_tube(params: &[f32], sides: usize, flags: i32) -> Option<Rc3DMeshData> {
    if params.is_empty() {
        return None;
    }
    let n_points = lround(params[0] as f64);
    if n_points < 2 {
        return None;
    }
    let n_points = n_points as usize;
    let manual_density = (flags & three_d::FLAG_TUBE_PATH_DENSITY) != 0;
    let capped = (flags & three_d::FLAG_TUBE_CAP) != 0;
    let pos_off = if manual_density { 2 } else { 1 };
    if params.len() < pos_off {
        return None;
    }
    let path_per_span = if manual_density { params[1] } else { 0.0 };
    let r_off = pos_off.checked_add(n_points.checked_mul(3)?)?;
    if r_off >= params.len() {
        return None;
    }
    let n_r = params.len() - r_off;
    let mut cxp = vec![0.0f32; n_points];
    let mut cyp = vec![0.0f32; n_points];
    let mut czp = vec![0.0f32; n_points];
    for i in 0..n_points {
        cxp[i] = params[pos_off + i * 3];
        cyp[i] = params[pos_off + i * 3 + 1];
        czp[i] = params[pos_off + i * 3 + 2];
    }
    let (knot, fit) = build_position_fit(&cxp, &cyp, &czp);
    let path_len = knot[n_points - 1];
    let radius_fit = if n_r >= 2 {
        let rk: Vec<f64> = (0..n_r)
            .map(|j| path_len * (j as f64) / ((n_r - 1) as f64))
            .collect();
        let rv: Vec<Vec<f64>> = (0..n_r).map(|j| vec![params[r_off + j] as f64]).collect();
        Some(MonotonicCurveFit::new(rk, rv))
    } else {
        None
    };
    spline_sweep(
        &fit,
        &knot,
        sides,
        capped,
        path_per_span,
        radius_fit.as_ref(),
        params[r_off],
    )
}

#[allow(clippy::too_many_arguments)]
fn sweep_cap(
    verts: &mut [f32],
    normals: &mut [f32],
    indices: &mut [i32],
    mut io: usize,
    vbase: usize,
    station_row: usize,
    cols: usize,
    m: usize,
    fnx: f32,
    fny: f32,
    fnz: f32,
) -> usize {
    let (mut ccx, mut ccy, mut ccz) = (0.0f32, 0.0, 0.0);
    for k in 0..m {
        let p = (station_row * cols + k) * 3;
        ccx += verts[p];
        ccy += verts[p + 1];
        ccz += verts[p + 2];
    }
    ccx /= m as f32;
    ccy /= m as f32;
    ccz /= m as f32;
    set_v(verts, normals, vbase, ccx, ccy, ccz, fnx, fny, fnz);
    for k in 0..m {
        let src = (station_row * cols + k) * 3;
        let (x, y, z) = (verts[src], verts[src + 1], verts[src + 2]);
        set_v(verts, normals, vbase + 1 + k, x, y, z, fnx, fny, fnz);
    }
    let r0 = vbase + 1;
    let r1 = vbase + 1 + (1 % m);
    let (ux, uy, uz) = (
        verts[r0 * 3] - ccx,
        verts[r0 * 3 + 1] - ccy,
        verts[r0 * 3 + 2] - ccz,
    );
    let (wx, wy, wz) = (
        verts[r1 * 3] - ccx,
        verts[r1 * 3 + 1] - ccy,
        verts[r1 * 3 + 2] - ccz,
    );
    let g = cross3(ux, uy, uz, wx, wy, wz);
    let flip = (g[0] * fnx + g[1] * fny + g[2] * fnz) < 0.0;
    for k in 0..m {
        let aa = (vbase + 1 + k) as i32;
        let bb = (vbase + 1 + ((k + 1) % m)) as i32;
        indices[io] = vbase as i32;
        if flip {
            indices[io + 1] = bb;
            indices[io + 2] = aa;
        } else {
            indices[io + 1] = aa;
            indices[io + 2] = bb;
        }
        io += 3;
    }
    io
}

fn sweep(
    scalars: &[f32],
    xsec: &[f32],
    path: &[f32],
    scales: Option<&[f32]>,
    twists: Option<&[f32]>,
) -> Option<Rc3DMeshData> {
    let m = xsec.len() / 2;
    let n = path.len() / 3;
    if m < 2 || n < 2 {
        return None;
    }
    let closed = scalars.first().copied().unwrap_or(0.0) != 0.0;
    let cap_start = scalars.get(1).copied().unwrap_or(0.0) != 0.0;
    let cap_end = scalars.get(2).copied().unwrap_or(0.0) != 0.0;
    let cx = scalars.get(3).copied().unwrap_or(0.0);
    let cy = scalars.get(4).copied().unwrap_or(0.0);
    let cz = scalars.get(5).copied().unwrap_or(0.0);

    let (mut px, mut py, mut pz) = (vec![0.0; n], vec![0.0; n], vec![0.0; n]);
    for i in 0..n {
        px[i] = cx + path[i * 3];
        py[i] = cy + path[i * 3 + 1];
        pz[i] = cz + path[i * 3 + 2];
    }
    let (mut tx, mut ty, mut tz) = (vec![0.0; n], vec![0.0; n], vec![0.0; n]);
    for i in 0..n {
        let a = i.saturating_sub(1);
        let b = (i + 1).min(n - 1);
        let (dx, dy, dz) = (px[b] - px[a], py[b] - py[a], pz[b] - pz[a]);
        let l = (((dx * dx + dy * dy + dz * dz) as f64).sqrt() as f32).max(1e-9);
        tx[i] = dx / l;
        ty[i] = dy / l;
        tz[i] = dz / l;
    }
    let (mut nlx, mut nly) = (vec![0.0f32; m], vec![0.0f32; m]);
    let x_edges = if closed { m } else { m - 1 };
    for e in 0..x_edges {
        let (k0, k1) = (e, (e + 1) % m);
        let (dx, dy) = (
            xsec[k1 * 2] - xsec[k0 * 2],
            xsec[k1 * 2 + 1] - xsec[k0 * 2 + 1],
        );
        let (mut ex, mut ey) = (dy, -dx);
        let l = ((ex * ex + ey * ey) as f64).sqrt() as f32;
        if l > 1e-9 {
            ex /= l;
            ey /= l;
        }
        nlx[k0] += ex;
        nly[k0] += ey;
        nlx[k1] += ex;
        nly[k1] += ey;
    }
    for k in 0..m {
        let l = ((nlx[k] * nlx[k] + nly[k] * nly[k]) as f64).sqrt() as f32;
        if l > 1e-9 {
            nlx[k] /= l;
            nly[k] /= l;
        } else {
            nlx[k] = 1.0;
            nly[k] = 0.0;
        }
    }

    let cols = if closed { m + 1 } else { m };
    let wall_v = n * cols;
    let cap_v = (if cap_start { m + 1 } else { 0 }) + (if cap_end { m + 1 } else { 0 });
    let mut verts = alloc_floats((wall_v + cap_v) * 3)?;
    let mut normals = alloc_floats((wall_v + cap_v) * 3)?;
    let wall_strips = if closed { m } else { m - 1 };
    let wall_tris = (n - 1) * wall_strips * 2;
    let cap_tris = (if cap_start { m } else { 0 }) + (if cap_end { m } else { 0 });
    let mut indices = alloc_ints((wall_tris + cap_tris) * 3)?;

    let (mut u, mut v) = perp_basis(tx[0], ty[0], tz[0]);
    for i in 0..n {
        if i > 0 {
            let dot = u[0] * tx[i] + u[1] * ty[i] + u[2] * tz[i];
            u[0] -= dot * tx[i];
            u[1] -= dot * ty[i];
            u[2] -= dot * tz[i];
            let ul = ((u[0] * u[0] + u[1] * u[1] + u[2] * u[2]) as f64).sqrt() as f32;
            if ul < 1e-6 {
                let (nu, nv) = perp_basis(tx[i], ty[i], tz[i]);
                u = nu;
                v = nv;
            } else {
                u[0] /= ul;
                u[1] /= ul;
                u[2] /= ul;
                v = cross3(tx[i], ty[i], tz[i], u[0], u[1], u[2]);
            }
        }
        let s = scales.and_then(|sc| sc.get(i).copied()).unwrap_or(1.0);
        let tw = twists.and_then(|tws| tws.get(i).copied()).unwrap_or(0.0);
        let ct = (tw as f64).cos() as f32;
        let st = (tw as f64).sin() as f32;
        for j in 0..cols {
            let k = j % m;
            let (lx, ly) = (xsec[k * 2], xsec[k * 2 + 1]);
            let rx = ct * lx - st * ly;
            let ry = st * lx + ct * ly;
            let p = (i * cols + j) * 3;
            verts[p] = px[i] + s * (rx * u[0] + ry * v[0]);
            verts[p + 1] = py[i] + s * (rx * u[1] + ry * v[1]);
            verts[p + 2] = pz[i] + s * (rx * u[2] + ry * v[2]);
            let nrx = ct * nlx[k] - st * nly[k];
            let nry = st * nlx[k] + ct * nly[k];
            let (mut nx, mut ny, mut nz) = (
                nrx * u[0] + nry * v[0],
                nrx * u[1] + nry * v[1],
                nrx * u[2] + nry * v[2],
            );
            let nl = ((nx * nx + ny * ny + nz * nz) as f64).sqrt() as f32;
            if nl > 1e-9 {
                nx /= nl;
                ny /= nl;
                nz /= nl;
            }
            normals[p] = nx;
            normals[p + 1] = ny;
            normals[p + 2] = nz;
        }
    }

    let mut io = 0;
    for i in 0..(n - 1) {
        for j in 0..wall_strips {
            let a = (i * cols + j) as i32;
            let b = (i * cols + j + 1) as i32;
            let cc = ((i + 1) * cols + j) as i32;
            let d = ((i + 1) * cols + j + 1) as i32;
            indices[io] = cc;
            indices[io + 1] = a;
            indices[io + 2] = b;
            indices[io + 3] = b;
            indices[io + 4] = d;
            indices[io + 5] = cc;
            io += 6;
        }
    }
    let mut cap_base = wall_v;
    if cap_start {
        io = sweep_cap(
            &mut verts,
            &mut normals,
            &mut indices,
            io,
            cap_base,
            0,
            cols,
            m,
            -tx[0],
            -ty[0],
            -tz[0],
        );
        cap_base += m + 1;
    }
    if cap_end {
        let _ = sweep_cap(
            &mut verts,
            &mut normals,
            &mut indices,
            io,
            cap_base,
            n - 1,
            cols,
            m,
            tx[n - 1],
            ty[n - 1],
            tz[n - 1],
        );
    }

    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

#[allow(clippy::too_many_arguments)]
fn helix(
    coil_r: f32,
    tube_r: f32,
    pitch: f32,
    turns: f32,
    cx: f32,
    cy: f32,
    cz: f32,
    sides: usize,
) -> Option<Rc3DMeshData> {
    let per_turn = (sides * 2).max(8);
    let requested = (per_turn as f64) * (turns.abs() as f64);
    if !requested.is_finite()
        || requested * ((sides + 1) as f64) * 3.0 > MAX_GEOMETRY_ELEMENTS as f64
    {
        return None;
    }
    let stations = (lround(per_turn as f64 * turns.abs() as f64) + 1).max(2) as usize;
    let mut path = alloc_floats(stations * 3)?;
    let total_rise = pitch * turns;
    for i in 0..stations {
        let f = (i as f32) / ((stations - 1) as f32);
        let ang = 2.0 * PI * (turns as f64) * (f as f64);
        path[i * 3] = coil_r * (ang.cos() as f32);
        path[i * 3 + 1] = total_rise * (f - 0.5);
        path[i * 3 + 2] = coil_r * (ang.sin() as f32);
    }
    let mut xsec = vec![0.0f32; sides * 2];
    for k in 0..sides {
        let a = 2.0 * PI * (k as f64) / (sides as f64);
        xsec[k * 2] = tube_r * (a.cos() as f32);
        xsec[k * 2 + 1] = tube_r * (a.sin() as f32);
    }
    let scalars = [1.0, 1.0, 1.0, cx, cy, cz];
    sweep(&scalars, &xsec, &path, None, None)
}

fn signed_area(ring: &[f32]) -> f32 {
    let n = ring.len() / 2;
    let mut a = 0.0f32;
    for i in 0..n {
        let j = (i + 1) % n;
        a += ring[i * 2] * ring[j * 2 + 1] - ring[j * 2] * ring[i * 2 + 1];
    }
    a * 0.5
}

fn point_in_polygon(ring: &[f32], px: f32, py: f32) -> bool {
    let n = ring.len() / 2;
    let mut inside = false;
    let mut j = n.saturating_sub(1);
    for i in 0..n {
        let (xi, yi) = (ring[i * 2], ring[i * 2 + 1]);
        let (xj, yj) = (ring[j * 2], ring[j * 2 + 1]);
        let crosses = (yi > py) != (yj > py);
        if crosses && px < (xj - xi) * (py - yi) / (yj - yi) + xi {
            inside = !inside;
        }
        j = i;
    }
    inside
}

fn is_hole(contours: &[Vec<f32>], ring_index: usize) -> bool {
    let ring = &contours[ring_index];
    if ring.len() < 2 {
        return false;
    }
    let (px, py) = (ring[0], ring[1]);
    let mut inside = 0usize;
    for (c, contour) in contours.iter().enumerate() {
        if c != ring_index && point_in_polygon(contour, px, py) {
            inside += 1;
        }
    }
    (inside & 1) == 1
}

fn miter_inset(ring: &[f32], b: f32, miter_limit: f32) -> Vec<f32> {
    let n = ring.len() / 2;
    let mut out = vec![0.0f32; ring.len()];
    let sign = if signed_area(ring) >= 0.0 { 1.0 } else { -1.0 };
    for i in 0..n {
        let ip = (i + n - 1) % n;
        let inx = (i + 1) % n;
        let (mut pdx, mut pdy) = (
            ring[i * 2] - ring[ip * 2],
            ring[i * 2 + 1] - ring[ip * 2 + 1],
        );
        let (mut ndx, mut ndy) = (
            ring[inx * 2] - ring[i * 2],
            ring[inx * 2 + 1] - ring[i * 2 + 1],
        );
        let pl = ((pdx * pdx + pdy * pdy) as f64).sqrt() as f32;
        if pl > 1e-9 {
            pdx /= pl;
            pdy /= pl;
        }
        let nl = ((ndx * ndx + ndy * ndy) as f64).sqrt() as f32;
        if nl > 1e-9 {
            ndx /= nl;
            ndy /= nl;
        }
        let (n1x, n1y) = (sign * -pdy, sign * pdx);
        let (n2x, n2y) = (sign * -ndy, sign * ndx);
        let (mut mx, mut my) = (n1x + n2x, n1y + n2y);
        let ml = ((mx * mx + my * my) as f64).sqrt() as f32;
        if ml < 1e-6 {
            out[i * 2] = ring[i * 2] + b * n2x;
            out[i * 2 + 1] = ring[i * 2 + 1] + b * n2y;
            continue;
        }
        mx /= ml;
        my /= ml;
        let cosv = mx * n1x + my * n1y;
        let l = b / cosv.max(1.0 / miter_limit);
        out[i * 2] = ring[i * 2] + l * mx;
        out[i * 2 + 1] = ring[i * 2 + 1] + l * my;
    }
    out
}

fn scanline_caps(
    contours: &[Vec<f32>],
    cx: f32,
    cy: f32,
    front_z: f32,
    back_z: f32,
) -> Option<Rc3DMeshData> {
    let edge_count: usize = contours.iter().map(|r| r.len() / 2).sum();
    let mut e_ylo = Vec::with_capacity(edge_count);
    let mut e_yhi = Vec::with_capacity(edge_count);
    let mut e_xlo = Vec::with_capacity(edge_count);
    let mut e_slope = Vec::with_capacity(edge_count);
    let mut e_dir = Vec::with_capacity(edge_count);
    let mut ys = Vec::with_capacity(edge_count * 2);

    for ring in contours {
        let n = ring.len() / 2;
        for i in 0..n {
            let ay = ring[i * 2 + 1];
            let j = (i + 1) % n;
            let by = ring[j * 2 + 1];
            ys.push(ay);
            if ay == by {
                continue;
            }
            let (ax, bx) = (ring[i * 2], ring[j * 2]);
            if ay < by {
                e_ylo.push(ay);
                e_yhi.push(by);
                e_xlo.push(ax);
            } else {
                e_ylo.push(by);
                e_yhi.push(ay);
                e_xlo.push(bx);
            }
            e_slope.push((bx - ax) / (by - ay));
            e_dir.push(if by > ay { 1i32 } else { -1i32 });
        }
    }

    let ne = e_ylo.len();
    ys.sort_by(|a, b| a.total_cmp(b));
    let mut unique_y: Vec<f32> = Vec::with_capacity(ys.len());
    for y in ys {
        if unique_y.last().is_none_or(|&prev| y > prev + 1e-7) {
            unique_y.push(y);
        }
    }
    if (unique_y.len() as u64) * (ne as u64) > MAX_SCANLINE_WORK {
        return None;
    }

    let mut traps: Vec<[f32; 8]> = Vec::new();
    let mut crossings: Vec<(f32, usize)> = Vec::with_capacity(ne);
    for w in unique_y.windows(2) {
        let (y_a, y_b) = (w[0], w[1]);
        if y_b - y_a < 1e-7 {
            continue;
        }
        let ymid = 0.5 * (y_a + y_b);
        crossings.clear();
        for e in 0..ne {
            if e_ylo[e] < ymid && ymid < e_yhi[e] {
                let x = e_xlo[e] + (ymid - e_ylo[e]) * e_slope[e];
                crossings.push((x, e));
            }
        }
        if crossings.len() < 2 {
            continue;
        }
        crossings.sort_by(|a, b| a.0.total_cmp(&b.0));
        let mut winding = 0i32;
        for i in 0..(crossings.len() - 1) {
            winding += e_dir[crossings[i].1];
            if winding == 0 {
                continue;
            }
            let le = crossings[i].1;
            let re = crossings[i + 1].1;
            let x_ltop = e_xlo[le] + (y_b - e_ylo[le]) * e_slope[le];
            let x_lbot = e_xlo[le] + (y_a - e_ylo[le]) * e_slope[le];
            let x_rtop = e_xlo[re] + (y_b - e_ylo[re]) * e_slope[re];
            let x_rbot = e_xlo[re] + (y_a - e_ylo[re]) * e_slope[re];
            if ((traps.len() + 1) as u64) * 24 > MAX_GEOMETRY_ELEMENTS as u64 {
                return None;
            }
            traps.push([x_ltop, y_b, x_rtop, y_b, x_rbot, y_a, x_lbot, y_a]);
        }
    }

    let t = traps.len();
    let mut verts = alloc_floats(t * 8 * 3)?;
    let mut normals = alloc_floats(t * 8 * 3)?;
    let mut indices = alloc_ints(t * 12)?;
    let mut io = 0;
    let back_base = (t * 4) as i32;
    for (q, g) in traps.iter().enumerate() {
        let fb = (q * 4) as i32;
        let bb = back_base + fb;
        for j in 0..4 {
            let (x, y) = (g[j * 2], g[j * 2 + 1]);
            let f = (q * 4 + j) * 3;
            verts[f] = cx + x;
            verts[f + 1] = cy + y;
            verts[f + 2] = front_z;
            normals[f + 2] = 1.0;
            let bk = (t * 4 + q * 4 + j) * 3;
            verts[bk] = cx + x;
            verts[bk + 1] = cy + y;
            verts[bk + 2] = back_z;
            normals[bk + 2] = -1.0;
        }
        indices[io] = fb;
        indices[io + 1] = fb + 2;
        indices[io + 2] = fb + 1;
        indices[io + 3] = fb;
        indices[io + 4] = fb + 3;
        indices[io + 5] = fb + 2;
        indices[io + 6] = bb;
        indices[io + 7] = bb + 1;
        indices[io + 8] = bb + 2;
        indices[io + 9] = bb;
        indices[io + 10] = bb + 2;
        indices[io + 11] = bb + 3;
        io += 12;
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

fn extrude_path_sides(
    contours: &[Vec<f32>],
    inset: Option<&[Vec<f32>]>,
    cx: f32,
    cy: f32,
    cz: f32,
    hd: f32,
    b: f32,
) -> Option<Rc3DMeshData> {
    let beveled = b > 0.0 && inset.is_some();
    let wall_hd = hd - b;
    let inv = std::f32::consts::FRAC_1_SQRT_2;
    let edge_count: usize = contours.iter().map(|r| r.len() / 2).sum();
    let vpe = if beveled { 12 } else { 4 };
    let tpe = if beveled { 6 } else { 2 };
    let mut verts = alloc_floats(edge_count * vpe * 3)?;
    let mut normals = alloc_floats(edge_count * vpe * 3)?;
    let mut indices = alloc_ints(edge_count * tpe * 3)?;
    let mut io = 0;
    let mut se = 0usize;

    for (c, ring) in contours.iter().enumerate() {
        let n = ring.len() / 2;
        if n < 3 {
            se += n;
            continue;
        }
        let ins = inset.map(|v| &v[c]);
        let hole = is_hole(contours, c);
        let reverse = (signed_area(ring) > 0.0) == hole;
        for i in 0..n {
            let ia = if reverse { (n - i) % n } else { i };
            let ib = if reverse {
                (n - i - 1 + n) % n
            } else {
                (i + 1) % n
            };
            let (ax, ay) = (ring[ia * 2], ring[ia * 2 + 1]);
            let (bx, by) = (ring[ib * 2], ring[ib * 2 + 1]);
            let (mut nx, mut ny) = (by - ay, -(bx - ax));
            let len = ((nx * nx + ny * ny) as f64).sqrt() as f32;
            if len > 1e-9 {
                nx /= len;
                ny /= len;
            }
            if let Some(ins) = ins {
                let (iax, iay) = (ins[ia * 2], ins[ia * 2 + 1]);
                let (ibx, iby) = (ins[ib * 2], ins[ib * 2 + 1]);
                let v = se * 12;
                let (cnx, cny) = (nx * inv, ny * inv);
                set_v(
                    &mut verts,
                    &mut normals,
                    v,
                    cx + iax,
                    cy + iay,
                    cz + hd,
                    cnx,
                    cny,
                    inv,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 1,
                    cx + ibx,
                    cy + iby,
                    cz + hd,
                    cnx,
                    cny,
                    inv,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 2,
                    cx + ax,
                    cy + ay,
                    cz + wall_hd,
                    cnx,
                    cny,
                    inv,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 3,
                    cx + bx,
                    cy + by,
                    cz + wall_hd,
                    cnx,
                    cny,
                    inv,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 4,
                    cx + ax,
                    cy + ay,
                    cz + wall_hd,
                    nx,
                    ny,
                    0.0,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 5,
                    cx + bx,
                    cy + by,
                    cz + wall_hd,
                    nx,
                    ny,
                    0.0,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 6,
                    cx + ax,
                    cy + ay,
                    cz - wall_hd,
                    nx,
                    ny,
                    0.0,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 7,
                    cx + bx,
                    cy + by,
                    cz - wall_hd,
                    nx,
                    ny,
                    0.0,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 8,
                    cx + ax,
                    cy + ay,
                    cz - wall_hd,
                    cnx,
                    cny,
                    -inv,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 9,
                    cx + bx,
                    cy + by,
                    cz - wall_hd,
                    cnx,
                    cny,
                    -inv,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 10,
                    cx + iax,
                    cy + iay,
                    cz - hd,
                    cnx,
                    cny,
                    -inv,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 11,
                    cx + ibx,
                    cy + iby,
                    cz - hd,
                    cnx,
                    cny,
                    -inv,
                );
                for quad_off in [0i32, 4, 8] {
                    let q = v as i32 + quad_off;
                    indices[io] = q;
                    indices[io + 1] = q + 2;
                    indices[io + 2] = q + 3;
                    indices[io + 3] = q;
                    indices[io + 4] = q + 3;
                    indices[io + 5] = q + 1;
                    io += 6;
                }
            } else {
                let v = se * 4;
                set_v(
                    &mut verts,
                    &mut normals,
                    v,
                    cx + ax,
                    cy + ay,
                    cz + hd,
                    nx,
                    ny,
                    0.0,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 1,
                    cx + bx,
                    cy + by,
                    cz + hd,
                    nx,
                    ny,
                    0.0,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 2,
                    cx + ax,
                    cy + ay,
                    cz - hd,
                    nx,
                    ny,
                    0.0,
                );
                set_v(
                    &mut verts,
                    &mut normals,
                    v + 3,
                    cx + bx,
                    cy + by,
                    cz - hd,
                    nx,
                    ny,
                    0.0,
                );
                let vb = v as i32;
                indices[io] = vb;
                indices[io + 1] = vb + 2;
                indices[io + 2] = vb + 3;
                indices[io + 3] = vb;
                indices[io + 4] = vb + 3;
                indices[io + 5] = vb + 1;
                io += 6;
            }
            se += 1;
        }
    }
    Some(Rc3DMeshData {
        verts,
        normals,
        indices,
        uv: None,
    })
}

fn extrude_path(p: &[f32]) -> Option<Rc3DMeshData> {
    if p.len() < 6 {
        return None;
    }
    let (depth, cx, cy, cz, bevel) = (p[0], p[1], p[2], p[3], p[4]);
    let nc = lround(p[5] as f64);
    if nc < 0 || (nc as usize) > p.len() {
        return None;
    }
    let nc = nc as usize;
    let mut contours = Vec::with_capacity(nc);
    let mut idx = 6usize;
    for _ in 0..nc {
        if idx >= p.len() {
            return None;
        }
        let cnt = lround(p[idx] as f64);
        idx += 1;
        if cnt < 0 || (cnt as usize) > (p.len() - idx) / 2 {
            return None;
        }
        let cnt = cnt as usize;
        let ring = p[idx..idx + cnt * 2].to_vec();
        idx += cnt * 2;
        contours.push(ring);
    }
    let total_points: u64 = contours.iter().map(|r| (r.len() / 2) as u64).sum();
    if (contours.len() as u64) * total_points > MAX_SCANLINE_WORK {
        return None;
    }
    let hd = depth * 0.5;
    if bevel <= 0.0 {
        let caps = scanline_caps(&contours, cx, cy, cz + hd, cz - hd)?;
        let sides = extrude_path_sides(&contours, None, cx, cy, cz, hd, 0.0)?;
        return concat_meshes(&[caps, sides]);
    }
    let b = bevel.min(hd * 0.9);
    let inset: Vec<Vec<f32>> = contours.iter().map(|r| miter_inset(r, b, 4.0)).collect();
    let caps = scanline_caps(&inset, cx, cy, cz + hd, cz - hd)?;
    let sides = extrude_path_sides(&contours, Some(&inset), cx, cy, cz, hd, b)?;
    concat_meshes(&[caps, sides])
}
