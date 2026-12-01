//! 28.4 fixed-point edge-function depth-buffered triangle rasterizer matching `RcRasterizer.kt`,
//! writing directly into GPUI's native BGRA `[u8; 4]` pixel layout (`[b, g, r, a]`) so extracted
//! dirty sub-rects upload to GPUI's sprite atlas with zero channel-swizzle overhead.

/// Packs an unpremultiplied ARGB (`0xAARRGGBB`) integer into a BGRA pixel `[b, g, r, a]`.
#[inline]
pub fn argb_to_bgra(argb: u32) -> [u8; 4] {
    [
        (argb & 0xff) as u8,
        ((argb >> 8) & 0xff) as u8,
        ((argb >> 16) & 0xff) as u8,
        ((argb >> 24) & 0xff) as u8,
    ]
}

pub fn clear_depth(zbuf: &mut [f32]) {
    zbuf.fill(f32::INFINITY);
}

#[derive(Default)]
struct Setup {
    ok: bool,
    dx: f32,
    dy: f32,
    zoff: f32,
    minx: usize,
    maxx: usize,
    miny: usize,
    maxy: usize,
    fdx12: i32,
    fdx23: i32,
    fdx31: i32,
    fdy12: i32,
    fdy23: i32,
    fdy31: i32,
    cy1: i64,
    cy2: i64,
    cy3: i64,
    swapped: bool,
}

#[allow(clippy::too_many_arguments)]
fn setup(
    w: usize,
    h: usize,
    fx3: f32,
    fy3: f32,
    fz3: f32,
    fx2_in: f32,
    fy2_in: f32,
    fz2_in: f32,
    fx1_in: f32,
    fy1_in: f32,
    fz1_in: f32,
) -> Setup {
    let mut s = Setup::default();
    let (mut fx1, mut fy1, mut fz1) = (fx1_in, fy1_in, fz1_in);
    let (mut fx2, mut fy2, mut fz2) = (fx2_in, fy2_in, fz2_in);
    if ((fx1 - fx2) * (fy3 - fy2) - (fy1 - fy2) * (fx3 - fx2)) < 0.0 {
        std::mem::swap(&mut fx1, &mut fx2);
        std::mem::swap(&mut fy1, &mut fy2);
        std::mem::swap(&mut fz1, &mut fz2);
        s.swapped = true;
    }

    let (d1, d2, d3) = (fx1 as f64, fx2 as f64, fx3 as f64);
    let (e1, e2, e3) = (fy1 as f64, fy2 as f64, fy3 as f64);
    let (g1, g2, g3) = (fz1 as f64, fz2 as f64, fz3 as f64);
    let d = d1 * (e3 - e2) - d2 * e3 + d3 * e2 + (d2 - d3) * e1;
    if d == 0.0 || !d.is_finite() {
        return s;
    }

    s.dx = (-(e1 * (g3 - g2) - e2 * g3 + e3 * g2 + (e2 - e3) * g1) / d) as f32;
    s.dy = ((d1 * (g3 - g2) - d2 * g3 + d3 * g2 + (d2 - d3) * g1) / d) as f32;
    s.zoff = ((d1 * (e3 * g2 - e2 * g3) + e1 * (d2 * g3 - d3 * g2) + (d3 * e2 - d2 * e3) * g1) / d)
        as f32;

    let y1 = (16.0 * fy1 + 0.5) as i32;
    let y2 = (16.0 * fy2 + 0.5) as i32;
    let y3 = (16.0 * fy3 + 0.5) as i32;
    let x1 = (16.0 * fx1 + 0.5) as i32;
    let x2 = (16.0 * fx2 + 0.5) as i32;
    let x3 = (16.0 * fx3 + 0.5) as i32;

    let dx12 = x1.wrapping_sub(x2);
    let dx23 = x2.wrapping_sub(x3);
    let dx31 = x3.wrapping_sub(x1);
    let dy12 = y1.wrapping_sub(y2);
    let dy23 = y2.wrapping_sub(y3);
    let dy31 = y3.wrapping_sub(y1);

    s.fdx12 = dx12.wrapping_shl(4);
    s.fdx23 = dx23.wrapping_shl(4);
    s.fdx31 = dx31.wrapping_shl(4);
    s.fdy12 = dy12.wrapping_shl(4);
    s.fdy23 = dy23.wrapping_shl(4);
    s.fdy31 = dy31.wrapping_shl(4);

    let minx = ((x1.min(x2).min(x3) + 0xf) >> 4).clamp(0, w as i32);
    let maxx = ((x1.max(x2).max(x3) + 0xf) >> 4).clamp(0, w as i32);
    let miny = ((y1.min(y2).min(y3) + 0xf) >> 4).clamp(0, h as i32);
    let maxy = ((y1.max(y2).max(y3) + 0xf) >> 4).clamp(0, h as i32);
    if minx >= maxx || miny >= maxy {
        return s;
    }
    s.minx = minx as usize;
    s.maxx = maxx as usize;
    s.miny = miny as usize;
    s.maxy = maxy as usize;

    let mut c1 = (dy12 as i64) * (x1 as i64) - (dx12 as i64) * (y1 as i64);
    let mut c2 = (dy23 as i64) * (x2 as i64) - (dx23 as i64) * (y2 as i64);
    let mut c3 = (dy31 as i64) * (x3 as i64) - (dx31 as i64) * (y3 as i64);

    // Top-left fill rule so shared edges have neither gaps nor double coverage.
    if dy12 < 0 || (dy12 == 0 && dx12 > 0) {
        c1 += 1;
    }
    if dy23 < 0 || (dy23 == 0 && dx23 > 0) {
        c2 += 1;
    }
    if dy31 < 0 || (dy31 == 0 && dx31 > 0) {
        c3 += 1;
    }

    let minx16 = (minx as i64) << 4;
    let miny16 = (miny as i64) << 4;
    s.cy1 = c1 + (dx12 as i64) * miny16 - (dy12 as i64) * minx16;
    s.cy2 = c2 + (dx23 as i64) * miny16 - (dy23 as i64) * minx16;
    s.cy3 = c3 + (dx31 as i64) * miny16 - (dy31 as i64) * minx16;
    s.ok = true;
    s
}

/// Flat-shaded triangle with depth test (`color_argb` is `0xAARRGGBB`).
#[allow(clippy::too_many_arguments)]
pub fn fill_triangle(
    zbuf: &mut [f32],
    img: &mut [[u8; 4]],
    color_argb: u32,
    w: usize,
    h: usize,
    fx3: f32,
    fy3: f32,
    fz3: f32,
    fx2: f32,
    fy2: f32,
    fz2: f32,
    fx1: f32,
    fy1: f32,
    fz1: f32,
) {
    let s = setup(w, h, fx3, fy3, fz3, fx2, fy2, fz2, fx1, fy1, fz1);
    if !s.ok {
        return;
    }
    let bgra = argb_to_bgra(color_argb);
    let mut cy1 = s.cy1 as i32;
    let mut cy2 = s.cy2 as i32;
    let mut cy3 = s.cy3 as i32;
    let minx_f = s.minx as f32;
    let mut off = s.miny * w;
    for y in s.miny..s.maxy {
        let mut cx1 = cy1;
        let mut cx2 = cy2;
        let mut cx3 = cy3;
        let mut zval = s.zoff + s.dy * (y as f32) + s.dx * minx_f;
        let z_row = &mut zbuf[off + s.minx..off + s.maxx];
        let i_row = &mut img[off + s.minx..off + s.maxx];
        let mut entered = false;
        for (z_slot, i_slot) in z_row.iter_mut().zip(i_row.iter_mut()) {
            if cx1 > 0 && cx2 > 0 && cx3 > 0 {
                entered = true;
                if *z_slot > zval {
                    *z_slot = zval;
                    *i_slot = bgra;
                }
            } else if entered {
                break;
            }
            cx1 = cx1.wrapping_sub(s.fdy12);
            cx2 = cx2.wrapping_sub(s.fdy23);
            cx3 = cx3.wrapping_sub(s.fdy31);
            zval += s.dx;
        }
        cy1 = cy1.wrapping_add(s.fdx12);
        cy2 = cy2.wrapping_add(s.fdx23);
        cy3 = cy3.wrapping_add(s.fdx31);
        off += w;
    }
}

/// Gouraud-shaded triangle interpolating vertex colors barycentrically.
#[allow(clippy::too_many_arguments)]
pub fn fill_triangle_gouraud(
    zbuf: &mut [f32],
    img: &mut [[u8; 4]],
    c3: u32,
    c2_in: u32,
    c1_in: u32,
    w: usize,
    h: usize,
    fx3: f32,
    fy3: f32,
    fz3: f32,
    fx2: f32,
    fy2: f32,
    fz2: f32,
    fx1: f32,
    fy1: f32,
    fz1: f32,
) {
    let s = setup(w, h, fx3, fy3, fz3, fx2, fy2, fz2, fx1, fy1, fz1);
    if !s.ok {
        return;
    }
    let (c1, c2) = if s.swapped {
        (c2_in, c1_in)
    } else {
        (c1_in, c2_in)
    };

    let mut cy1 = s.cy1 as i32;
    let mut cy2 = s.cy2 as i32;
    let mut cy3 = s.cy3 as i32;
    let sum = (cy1 as i64) + (cy2 as i64) + (cy3 as i64);
    if sum == 0 {
        return;
    }
    let inv = 1.0f32 / (sum as f32);

    let (a1, r1, g1, b1) = unpack_argb_f32(c1);
    let (a2, r2, g2, b2) = unpack_argb_f32(c2);
    let (a3, r3, g3, b3) = unpack_argb_f32(c3);
    let (a1, r1, g1, b1) = (a1 * inv, r1 * inv, g1 * inv, b1 * inv);
    let (a2, r2, g2, b2) = (a2 * inv, r2 * inv, g2 * inv, b2 * inv);
    let (a3, r3, g3, b3) = (a3 * inv, r3 * inv, g3 * inv, b3 * inv);

    let minx_f = s.minx as f32;
    let mut off = s.miny * w;
    for y in s.miny..s.maxy {
        let mut cx1 = cy1;
        let mut cx2 = cy2;
        let mut cx3 = cy3;
        let mut zval = s.zoff + s.dy * (y as f32) + s.dx * minx_f;
        let z_row = &mut zbuf[off + s.minx..off + s.maxx];
        let i_row = &mut img[off + s.minx..off + s.maxx];
        let mut entered = false;
        for (z_slot, i_slot) in z_row.iter_mut().zip(i_row.iter_mut()) {
            if cx1 > 0 && cx2 > 0 && cx3 > 0 {
                entered = true;
                if *z_slot > zval {
                    *z_slot = zval;
                    let w1 = cx2 as f32;
                    let w2 = cx3 as f32;
                    let w3 = cx1 as f32;
                    let a = (w1 * a1 + w2 * a2 + w3 * a3).clamp(0.0, 255.0) as u8;
                    let r = (w1 * r1 + w2 * r2 + w3 * r3).clamp(0.0, 255.0) as u8;
                    let g = (w1 * g1 + w2 * g2 + w3 * g3).clamp(0.0, 255.0) as u8;
                    let b = (w1 * b1 + w2 * b2 + w3 * b3).clamp(0.0, 255.0) as u8;
                    *i_slot = [b, g, r, a];
                }
            } else if entered {
                break;
            }
            cx1 = cx1.wrapping_sub(s.fdy12);
            cx2 = cx2.wrapping_sub(s.fdy23);
            cx3 = cx3.wrapping_sub(s.fdy31);
            zval += s.dx;
        }
        cy1 = cy1.wrapping_add(s.fdx12);
        cy2 = cy2.wrapping_add(s.fdx23);
        cy3 = cy3.wrapping_add(s.fdx31);
        off += w;
    }
}

/// Perspective-correct textured triangle with alpha cutout (alpha == 0 writes neither color nor depth).
#[allow(clippy::too_many_arguments)]
pub fn fill_triangle_textured(
    zbuf: &mut [f32],
    img: &mut [[u8; 4]],
    tex: &[u32],
    tex_w: usize,
    tex_h: usize,
    c3: u32,
    c2_in: u32,
    c1_in: u32,
    w: usize,
    h: usize,
    fx3: f32,
    fy3: f32,
    fz3: f32,
    u3: f32,
    v3: f32,
    iw3: f32,
    fx2: f32,
    fy2: f32,
    fz2: f32,
    u2_in: f32,
    v2_in: f32,
    iw2_in: f32,
    fx1: f32,
    fy1: f32,
    fz1: f32,
    u1_in: f32,
    v1_in: f32,
    iw1_in: f32,
) {
    let s = setup(w, h, fx3, fy3, fz3, fx2, fy2, fz2, fx1, fy1, fz1);
    if !s.ok {
        return;
    }
    let (c1, c2) = if s.swapped {
        (c2_in, c1_in)
    } else {
        (c1_in, c2_in)
    };
    let (u1, u2) = if s.swapped {
        (u2_in, u1_in)
    } else {
        (u1_in, u2_in)
    };
    let (v1, v2) = if s.swapped {
        (v2_in, v1_in)
    } else {
        (v1_in, v2_in)
    };
    let (iw1, iw2) = if s.swapped {
        (iw2_in, iw1_in)
    } else {
        (iw1_in, iw2_in)
    };

    let mut cy1 = s.cy1;
    let mut cy2 = s.cy2;
    let mut cy3 = s.cy3;
    let sum = cy1 + cy2 + cy3;
    if sum == 0 {
        return;
    }
    let inv = 1.0f32 / (sum as f32);

    let (a1, r1, g1, b1) = unpack_argb_f32(c1);
    let (a2, r2, g2, b2) = unpack_argb_f32(c2);
    let (a3, r3, g3, b3) = unpack_argb_f32(c3);
    let (a1, r1, g1, b1) = (a1 * inv, r1 * inv, g1 * inv, b1 * inv);
    let (a2, r2, g2, b2) = (a2 * inv, r2 * inv, g2 * inv, b2 * inv);
    let (a3, r3, g3, b3) = (a3 * inv, r3 * inv, g3 * inv, b3 * inv);

    let (uiw1, uiw2, uiw3) = (u1 * iw1, u2 * iw2, u3 * iw3);
    let (viw1, viw2, viw3) = (v1 * iw1, v2 * iw2, v3 * iw3);

    let fdy12 = s.fdy12 as i64;
    let fdy23 = s.fdy23 as i64;
    let fdy31 = s.fdy31 as i64;
    let fdx12 = s.fdx12 as i64;
    let fdx23 = s.fdx23 as i64;
    let fdx31 = s.fdx31 as i64;

    let minx_f = s.minx as f32;
    let tex_w_f = tex_w as f32;
    let tex_h_f = tex_h as f32;
    let max_tx = (tex_w - 1) as isize;
    let max_ty = (tex_h - 1) as isize;

    let mut off = s.miny * w;
    for y in s.miny..s.maxy {
        let mut cx1 = cy1;
        let mut cx2 = cy2;
        let mut cx3 = cy3;
        let mut zval = s.zoff + s.dy * (y as f32) + s.dx * minx_f;
        let z_row = &mut zbuf[off + s.minx..off + s.maxx];
        let i_row = &mut img[off + s.minx..off + s.maxx];
        let mut entered = false;
        for (z_slot, i_slot) in z_row.iter_mut().zip(i_row.iter_mut()) {
            if cx1 > 0 && cx2 > 0 && cx3 > 0 {
                entered = true;
                if *z_slot > zval {
                    let w1 = cx2 as f32;
                    let w2 = cx3 as f32;
                    let w3 = cx1 as f32;
                    let denom = w1 * iw1 + w2 * iw2 + w3 * iw3;
                    if denom != 0.0 {
                        let inv_w = 1.0 / denom;
                        let u = (w1 * uiw1 + w2 * uiw2 + w3 * uiw3) * inv_w;
                        let v = (w1 * viw1 + w2 * viw2 + w3 * viw3) * inv_w;
                        let tx = ((u * tex_w_f) as isize).clamp(0, max_tx) as usize;
                        let ty = (((1.0 - v) * tex_h_f) as isize).clamp(0, max_ty) as usize;
                        let texel = tex[ty * tex_w + tx];
                        let ta = (texel >> 24) & 0xff;
                        if ta != 0 {
                            *z_slot = zval;
                            let la = (w1 * a1 + w2 * a2 + w3 * a3).clamp(0.0, 255.0) as u32;
                            let lr = (w1 * r1 + w2 * r2 + w3 * r3).clamp(0.0, 255.0) as u32;
                            let lg = (w1 * g1 + w2 * g2 + w3 * g3).clamp(0.0, 255.0) as u32;
                            let lb = (w1 * b1 + w2 * b2 + w3 * b3).clamp(0.0, 255.0) as u32;
                            let a = ((ta * la) / 255) as u8;
                            let r = ((((texel >> 16) & 0xff) * lr) / 255) as u8;
                            let g = ((((texel >> 8) & 0xff) * lg) / 255) as u8;
                            let b = (((texel & 0xff) * lb) / 255) as u8;
                            *i_slot = [b, g, r, a];
                        }
                    }
                }
            } else if entered {
                break;
            }
            cx1 -= fdy12;
            cx2 -= fdy23;
            cx3 -= fdy31;
            zval += s.dx;
        }
        cy1 += fdx12;
        cy2 += fdx23;
        cy3 += fdx31;
        off += w;
    }
}

/// Depth-only pass for hidden-line wireframe rendering.
#[allow(clippy::too_many_arguments)]
pub fn fill_triangle_depth_only(
    zbuf: &mut [f32],
    w: usize,
    h: usize,
    fx3: f32,
    fy3: f32,
    fz3: f32,
    fx2: f32,
    fy2: f32,
    fz2: f32,
    fx1: f32,
    fy1: f32,
    fz1: f32,
) {
    let s = setup(w, h, fx3, fy3, fz3, fx2, fy2, fz2, fx1, fy1, fz1);
    if !s.ok {
        return;
    }
    let mut cy1 = s.cy1 as i32;
    let mut cy2 = s.cy2 as i32;
    let mut cy3 = s.cy3 as i32;
    let minx_f = s.minx as f32;
    let mut off = s.miny * w;
    for y in s.miny..s.maxy {
        let mut cx1 = cy1;
        let mut cx2 = cy2;
        let mut cx3 = cy3;
        let mut zval = s.zoff + s.dy * (y as f32) + s.dx * minx_f;
        let z_row = &mut zbuf[off + s.minx..off + s.maxx];
        let mut entered = false;
        for z_slot in z_row.iter_mut() {
            if cx1 > 0 && cx2 > 0 && cx3 > 0 {
                entered = true;
                if *z_slot > zval {
                    *z_slot = zval;
                }
            } else if entered {
                break;
            }
            cx1 = cx1.wrapping_sub(s.fdy12);
            cx2 = cx2.wrapping_sub(s.fdy23);
            cx3 = cx3.wrapping_sub(s.fdy31);
            zval += s.dx;
        }
        cy1 = cy1.wrapping_add(s.fdx12);
        cy2 = cy2.wrapping_add(s.fdx23);
        cy3 = cy3.wrapping_add(s.fdx31);
        off += w;
    }
}

/// Depth-tested wireframe edge line with Liang-Barsky viewport clipping for long edges.
#[allow(clippy::too_many_arguments)]
pub fn draw_line_depth_tested(
    zbuf: &[f32],
    img: &mut [[u8; 4]],
    color_argb: u32,
    w: usize,
    h: usize,
    x0: f32,
    y0: f32,
    z0: f32,
    x1: f32,
    y1: f32,
    z1: f32,
    bias: f32,
) {
    let dx = x1 - x0;
    let dy = y1 - y0;
    let length = dx.abs().max(dy.abs());
    let limit = ((w + h) as f32) * 2.0 + 4.0;
    if !length.is_finite() || length > limit {
        if let Some([cx0, cy0, cz0, cx1, cy1, cz1]) = clip_to_viewport(x0, y0, z0, x1, y1, z1, w, h)
        {
            draw_line_depth_tested(
                zbuf, img, color_argb, w, h, cx0, cy0, cz0, cx1, cy1, cz1, bias,
            );
        }
        return;
    }
    let steps = (length as i32).max(1);
    let inv = 1.0 / (steps as f32);
    let sx = dx * inv;
    let sy = dy * inv;
    let sz = (z1 - z0) * inv;
    let bgra = argb_to_bgra(color_argb);

    let (mut px, mut py, mut pz) = (x0, y0, z0);
    for _ in 0..=steps {
        let ix = px as i32;
        let iy = py as i32;
        if ix >= 0 && (ix as usize) < w && iy >= 0 && (iy as usize) < h {
            let idx = (ix as usize) + (iy as usize) * w;
            if zbuf[idx] >= pz - bias {
                img[idx] = bgra;
            }
        }
        px += sx;
        py += sy;
        pz += sz;
    }
}

#[allow(clippy::too_many_arguments)]
fn clip_to_viewport(
    x0: f32,
    y0: f32,
    z0: f32,
    x1: f32,
    y1: f32,
    z1: f32,
    w: usize,
    h: usize,
) -> Option<[f32; 6]> {
    if !(x0.is_finite() && y0.is_finite() && x1.is_finite() && y1.is_finite()) {
        return None;
    }
    let dx = (x1 - x0) as f64;
    let dy = (y1 - y0) as f64;
    let mut t0 = 0.0f64;
    let mut t1 = 1.0f64;
    let p = [-dx, dx, -dy, dy];
    let q = [
        (x0 as f64) + 1.0,
        (w as f64) + 1.0 - (x0 as f64),
        (y0 as f64) + 1.0,
        (h as f64) + 1.0 - (y0 as f64),
    ];
    for k in 0..4 {
        if p[k] == 0.0 {
            if q[k] < 0.0 {
                return None;
            }
        } else {
            let r = q[k] / p[k];
            if p[k] < 0.0 {
                if r > t1 {
                    return None;
                }
                if r > t0 {
                    t0 = r;
                }
            } else {
                if r < t0 {
                    return None;
                }
                if r < t1 {
                    t1 = r;
                }
            }
        }
    }
    let dz = (z1 - z0) as f64;
    Some([
        ((x0 as f64) + t0 * dx) as f32,
        ((y0 as f64) + t0 * dy) as f32,
        ((z0 as f64) + t0 * dz) as f32,
        ((x0 as f64) + t1 * dx) as f32,
        ((y0 as f64) + t1 * dy) as f32,
        ((z0 as f64) + t1 * dz) as f32,
    ])
}

#[inline]
fn unpack_argb_f32(c: u32) -> (f32, f32, f32, f32) {
    (
        ((c >> 24) & 0xff) as f32,
        ((c >> 16) & 0xff) as f32,
        ((c >> 8) & 0xff) as f32,
        (c & 0xff) as f32,
    )
}
