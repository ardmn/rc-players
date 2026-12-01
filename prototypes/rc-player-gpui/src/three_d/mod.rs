//! Remote Compose draft 3D extension engine (`androidx.remote.draft-3d`, opcodes 110–118 and 120).
//!
//! Designed for GPUI's retained element lifecycle:
//! - Meshes (`Rc3DMeshData`) and textures (`Rc3DTexture`) are immutable `Arc`-shared values cached
//!   across frames.
//! - The depth-buffered rasterizer writes directly into GPUI's native BGRA `[u8; 4]` format and
//!   tracks tight per-draw dirty rectangles, extracting only the pixels written by each `DRAW_MESH_3D`
//!   into a cropped `Arc<RenderImage>` so 3D draws interleave cleanly with native GPUI 2D quads,
//!   paths, and shaped text in document order.

pub mod math;
pub mod mesh_expr;
pub mod primitives;
pub mod rasterizer;
pub mod vector_rpn;

use std::collections::HashMap;
use std::sync::Arc;

use gpui::RenderImage;
use image::{Frame, RgbaImage};
use smallvec::smallvec;

use crate::three_d::math::Mat4;
use crate::wire::three_d;

const NEAR_W_EPSILON: f32 = 1e-4;
const AMBIENT: f32 = 0.2;
const MAX_LIGHTS: usize = 32;
const WIRE_DEPTH_BIAS: f32 = 6e-4;

/// Immutable triangle mesh data shared between cache, engine, and tests.
#[derive(Debug, Clone)]
pub struct Rc3DMeshData {
    pub verts: Vec<f32>,
    pub normals: Vec<f32>,
    pub indices: Vec<i32>,
    pub uv: Option<Vec<f32>>,
}

impl Rc3DMeshData {
    pub fn triangle_count(&self) -> usize {
        self.indices.len() / 3
    }

    pub fn vertex_count(&self) -> usize {
        self.verts.len() / 3
    }
}

/// Pre-decoded unpremultiplied ARGB texture buffer for `SET_TEXTURE_3D`, decoded once per document.
#[derive(Debug, Clone)]
pub struct Rc3DTexture {
    pub width: usize,
    pub height: usize,
    pub pixels_argb: Vec<u32>,
}

/// Optional interactive camera orbit offset controlled by GPUI views (identity when zeroed).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Rc3DOrbit {
    pub yaw_rad: f32,
    pub pitch_rad: f32,
    pub zoom: f32,
}

impl Default for Rc3DOrbit {
    fn default() -> Self {
        Self {
            yaw_rad: 0.0,
            pitch_rad: 0.0,
            zoom: 1.0,
        }
    }
}

impl Rc3DOrbit {
    pub fn is_identity(self) -> bool {
        self.yaw_rad.abs() < 1e-6 && self.pitch_rad.abs() < 1e-6 && (self.zoom - 1.0).abs() < 1e-6
    }

    pub fn to_bits_key(self) -> [u32; 3] {
        [
            self.yaw_rad.to_bits(),
            self.pitch_rad.to_bits(),
            self.zoom.to_bits(),
        ]
    }
}

/// Tight cropped BGRA composite produced by a single `DRAW_MESH_3D` operation.
#[derive(Clone)]
pub struct Rc3DComposite {
    /// Pixel bounds inside the 3D viewport buffer: `(left, top, right, bottom)`.
    pub pixel_rect: (usize, usize, usize, usize),
    /// Buffer dimensions `(width, height)` that `pixel_rect` is relative to.
    pub buffer_size: (usize, usize),
    /// Cropped BGRA `RenderImage` ready for `window.paint_image`.
    pub image: Arc<RenderImage>,
}

#[derive(Debug, Clone, Copy)]
struct Light {
    light_type: i32,
    r: f32,
    g: f32,
    b: f32,
    wx: f32,
    wy: f32,
    wz: f32,
    intensity: f32,
}

#[derive(Debug, Clone, Copy)]
struct EyeLight {
    light_type: i32,
    x: f32,
    y: f32,
    z: f32,
    r: f32,
    g: f32,
    b: f32,
}

/// Per-canvas retained 3D rasterization engine.
///
/// Reuses its color and depth buffers across frames; after each `draw_mesh_to_composite`, only the
/// written dirty color region is cleared while the depth buffer persists until `clear_depth()`.
pub struct Rc3DEngine {
    proj: Mat4,
    view: Mat4,
    model: Mat4,
    mv: Mat4,
    nm: Mat4,
    mvp: Mat4,
    meshes: HashMap<i32, Arc<Rc3DMeshData>>,
    color_buf: Vec<[u8; 4]>,
    zbuf: Vec<f32>,
    width: usize,
    height: usize,
    dirty_left: usize,
    dirty_top: usize,
    dirty_right: usize,
    dirty_bottom: usize,
    base_color_argb: u32,
    lights: Vec<Light>,
    lights_touched: bool,
    eye_lights: Vec<EyeLight>,
    texture: Option<Arc<Rc3DTexture>>,
    spec_strength: f32,
    shininess: f32,
    depth_bias_c: f32,
    depth_bias_s: f32,
    orbit: Rc3DOrbit,
    wireframe_override: bool,
}

impl Default for Rc3DEngine {
    fn default() -> Self {
        Self::new()
    }
}

impl Rc3DEngine {
    pub fn new() -> Self {
        Self {
            proj: Mat4::IDENTITY,
            view: Mat4::IDENTITY,
            model: Mat4::IDENTITY,
            mv: Mat4::IDENTITY,
            nm: Mat4::IDENTITY,
            mvp: Mat4::IDENTITY,
            meshes: HashMap::new(),
            color_buf: Vec::new(),
            zbuf: Vec::new(),
            width: 0,
            height: 0,
            dirty_left: 0,
            dirty_top: 0,
            dirty_right: 0,
            dirty_bottom: 0,
            base_color_argb: 0xffff_ffff,
            lights: Vec::new(),
            lights_touched: false,
            eye_lights: Vec::new(),
            texture: None,
            spec_strength: 0.0,
            shininess: 32.0,
            depth_bias_c: 0.0,
            depth_bias_s: 0.0,
            orbit: Rc3DOrbit::default(),
            wireframe_override: false,
        }
    }

    /// Resets per-frame transient 3D render state while keeping allocated pixel/depth buffers.
    pub fn begin_pass(
        &mut self,
        width: usize,
        height: usize,
        orbit: Rc3DOrbit,
        wireframe_override: bool,
    ) {
        self.set_size(width, height);
        self.clear_depth();
        self.proj = Mat4::IDENTITY;
        self.view = Mat4::IDENTITY;
        self.model = Mat4::IDENTITY;
        self.lights.clear();
        self.lights_touched = false;
        self.texture = None;
        self.spec_strength = 0.0;
        self.shininess = 32.0;
        self.depth_bias_c = 0.0;
        self.depth_bias_s = 0.0;
        self.base_color_argb = 0xffff_ffff;
        self.orbit = orbit;
        self.wireframe_override = wireframe_override;
    }

    pub fn set_size(&mut self, width: usize, height: usize) {
        if width == 0 || height == 0 {
            return;
        }
        if self.width != width || self.height != height || self.color_buf.len() != width * height {
            let len = width * height;
            self.color_buf = vec![[0, 0, 0, 0]; len];
            self.zbuf = vec![f32::INFINITY; len];
            self.width = width;
            self.height = height;
            self.reset_dirty();
        }
    }

    pub fn width(&self) -> usize {
        self.width
    }

    pub fn height(&self) -> usize {
        self.height
    }

    pub fn color_buffer(&self) -> &[[u8; 4]] {
        &self.color_buf
    }

    pub fn define_mesh(&mut self, id: i32, mesh: Arc<Rc3DMeshData>) {
        self.meshes.insert(id, mesh);
    }

    pub fn mesh(&self, id: i32) -> Option<&Arc<Rc3DMeshData>> {
        self.meshes.get(&id)
    }

    pub fn set_camera(&mut self, projection: i32, p: &[f32], v: &[f32]) {
        if projection == three_d::PROJECTION_PERSPECTIVE {
            if p.len() != 4 {
                return;
            }
            self.proj = Mat4::perspective(p[0], p[1], p[2], p[3]);
        } else {
            if p.len() != 6 {
                return;
            }
            self.proj = Mat4::ortho(p[0], p[1], p[2], p[3], p[4], p[5]);
        }
        if v.len() != 9 {
            return;
        }
        let mut eye = [v[0], v[1], v[2]];
        let center = [v[3], v[4], v[5]];
        let up = [v[6], v[7], v[8]];

        // Apply optional interactive GPUI workbench orbit around the document camera's target.
        if !self.orbit.is_identity() {
            let dx = eye[0] - center[0];
            let dy = eye[1] - center[1];
            let dz = eye[2] - center[2];
            let zoom = self.orbit.zoom.clamp(0.25, 4.0);
            let (mut rx, mut ry, mut rz) = (dx / zoom, dy / zoom, dz / zoom);

            // Pitch around X, then yaw around Y.
            let (sp, cp) = self.orbit.pitch_rad.sin_cos();
            let ny = ry * cp - rz * sp;
            let nz = ry * sp + rz * cp;
            ry = ny;
            rz = nz;

            let (sy, cy) = self.orbit.yaw_rad.sin_cos();
            let nx = rx * cy + rz * sy;
            let nz2 = -rx * sy + rz * cy;
            rx = nx;
            rz = nz2;

            eye = [center[0] + rx, center[1] + ry, center[2] + rz];
        }

        self.view = Mat4::look_at(
            eye[0], eye[1], eye[2], center[0], center[1], center[2], up[0], up[1], up[2],
        );
        self.model = Mat4::IDENTITY;
    }

    pub fn matrix_op(&mut self, sub: i32, args: &[f32]) {
        match sub {
            three_d::M3_IDENTITY => self.model = Mat4::IDENTITY,
            three_d::M3_TRANSLATE if args.len() == 3 => {
                self.model.translate(args[0], args[1], args[2])
            }
            three_d::M3_SCALE if args.len() == 3 => self.model.scale(args[0], args[1], args[2]),
            three_d::M3_ROTATE_AXIS if args.len() == 4 => {
                self.model.rotate_axis(args[0], args[1], args[2], args[3])
            }
            three_d::M3_MULTIPLY => {
                if let Some(m) = Mat4::from_slice(args) {
                    self.model = self.model.mul(&m);
                }
            }
            _ => {}
        }
    }

    pub fn clear_depth(&mut self) {
        if self.zbuf.is_empty() {
            return;
        }
        rasterizer::clear_depth(&mut self.zbuf);
        self.color_buf.fill([0, 0, 0, 0]);
        self.reset_dirty();
    }

    pub fn clear_color(&mut self) {
        if self.dirty_left < self.dirty_right {
            for y in self.dirty_top..self.dirty_bottom {
                let row = y * self.width;
                self.color_buf[row + self.dirty_left..row + self.dirty_right].fill([0, 0, 0, 0]);
            }
        }
        self.reset_dirty();
    }

    pub fn set_lights(&mut self, types: &[i32], colors: &[u32], params: &[f32]) {
        self.lights.clear();
        for i in 0..types.len().min(colors.len()) {
            if self.lights.len() >= MAX_LIGHTS {
                break;
            }
            let p = i * 4;
            if p + 3 >= params.len() {
                break;
            }
            let argb = colors[i];
            self.lights.push(Light {
                light_type: types[i],
                r: (((argb >> 16) & 0xff) as f32) * (1.0 / 255.0),
                g: (((argb >> 8) & 0xff) as f32) * (1.0 / 255.0),
                b: ((argb & 0xff) as f32) * (1.0 / 255.0),
                wx: params[p],
                wy: params[p + 1],
                wz: params[p + 2],
                intensity: params[p + 3],
            });
        }
        self.lights_touched = true;
    }

    pub fn set_material(&mut self, spec_strength: f32, shininess: f32) {
        self.spec_strength = spec_strength;
        self.shininess = if shininess > 0.0 { shininess } else { 1.0 };
    }

    pub fn set_depth_bias(&mut self, constant: f32, slope: f32) {
        self.depth_bias_c = constant;
        self.depth_bias_s = slope;
    }

    pub fn set_texture(&mut self, tex: Option<Arc<Rc3DTexture>>) {
        self.texture = tex;
    }

    pub fn set_base_color(&mut self, argb: u32) {
        self.base_color_argb = argb;
    }

    fn reset_dirty(&mut self) {
        self.dirty_left = 0;
        self.dirty_top = 0;
        self.dirty_right = 0;
        self.dirty_bottom = 0;
    }

    fn mark_triangle_dirty(&mut self, tri: &[f32; 9]) {
        let (x0, x1, x2) = (tri[0], tri[3], tri[6]);
        let (y0, y1, y2) = (tri[1], tri[4], tri[7]);
        let l = ((x0.min(x1).min(x2).floor() as i32) - 1).clamp(0, self.width as i32) as usize;
        let r = ((x0.max(x1).max(x2).ceil() as i32) + 2).clamp(0, self.width as i32) as usize;
        let t = ((y0.min(y1).min(y2).floor() as i32) - 1).clamp(0, self.height as i32) as usize;
        let b = ((y0.max(y1).max(y2).ceil() as i32) + 2).clamp(0, self.height as i32) as usize;
        if l >= r || t >= b {
            return;
        }
        if self.dirty_left >= self.dirty_right {
            self.dirty_left = l;
            self.dirty_top = t;
            self.dirty_right = r;
            self.dirty_bottom = b;
        } else {
            self.dirty_left = self.dirty_left.min(l);
            self.dirty_top = self.dirty_top.min(t);
            self.dirty_right = self.dirty_right.max(r);
            self.dirty_bottom = self.dirty_bottom.max(b);
        }
    }

    fn prepare_frame(&mut self) {
        let pv = self.proj.mul(&self.view);
        self.mv = self.view.mul(&self.model);
        self.nm = self.mv.normal_matrix();
        self.mvp = pv.mul(&self.model);
        self.prepare_lights_eye_space();
    }

    fn prepare_lights_eye_space(&mut self) {
        self.eye_lights.clear();
        if !self.lights_touched {
            let intensity = 1.0 - AMBIENT;
            self.eye_lights.push(EyeLight {
                light_type: three_d::LIGHT_DIRECTIONAL,
                x: 0.0,
                y: 0.0,
                z: 1.0,
                r: intensity,
                g: intensity,
                b: intensity,
            });
            return;
        }
        for l in &self.lights {
            let (ex, ey, ez) = if l.light_type == three_d::LIGHT_POINT {
                let p = self.view.transform_point(l.wx, l.wy, l.wz);
                (p[0], p[1], p[2])
            } else {
                let d = self.view.transform_direction(l.wx, l.wy, l.wz);
                let (mut x, mut y, mut z) = (-d[0], -d[1], -d[2]);
                let len = ((x * x + y * y + z * z) as f64).sqrt() as f32;
                if len > 0.0 {
                    x /= len;
                    y /= len;
                    z /= len;
                }
                (x, y, z)
            };
            self.eye_lights.push(EyeLight {
                light_type: l.light_type,
                x: ex,
                y: ey,
                z: ez,
                r: l.r * l.intensity,
                g: l.g * l.intensity,
                b: l.b * l.intensity,
            });
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn lit_color(&self, base: u32, nx: f32, ny: f32, nz: f32, px: f32, py: f32, pz: f32) -> u32 {
        let nlen = ((nx * nx + ny * ny + nz * nz) as f64).sqrt() as f32;
        let inv = if nlen == 0.0 { 0.0 } else { 1.0 / nlen };
        if self.spec_strength > 0.0 {
            return self.lit_color_specular(base, nx * inv, ny * inv, nz * inv, px, py, pz);
        }
        let (mut lr, mut lg, mut lb) = (AMBIENT, AMBIENT, AMBIENT);
        for l in &self.eye_lights {
            let (lx, ly, lz) = if l.light_type == three_d::LIGHT_POINT {
                let (mut dx, mut dy, mut dz) = (l.x - px, l.y - py, l.z - pz);
                let ll = ((dx * dx + dy * dy + dz * dz) as f64).sqrt() as f32;
                if ll > 0.0 {
                    dx /= ll;
                    dy /= ll;
                    dz /= ll;
                }
                (dx, dy, dz)
            } else {
                (l.x, l.y, l.z)
            };
            let mut d = (nx * lx + ny * ly + nz * lz) * inv;
            if d < 0.0 {
                d = -d; // two-sided lighting at this profile
            }
            lr += l.r * d;
            lg += l.g * d;
            lb += l.b * d;
        }
        let a = (base >> 24) & 0xff;
        let r = ((((base >> 16) & 0xff) as f32) * lr).clamp(0.0, 255.0) as u32;
        let g = ((((base >> 8) & 0xff) as f32) * lg).clamp(0.0, 255.0) as u32;
        let b = (((base & 0xff) as f32) * lb).clamp(0.0, 255.0) as u32;
        (a << 24) | (r << 16) | (g << 8) | b
    }

    #[allow(clippy::too_many_arguments)]
    fn lit_color_specular(
        &self,
        base: u32,
        mut nfx: f32,
        mut nfy: f32,
        mut nfz: f32,
        px: f32,
        py: f32,
        pz: f32,
    ) -> u32 {
        let vlen = ((px * px + py * py + pz * pz) as f64).sqrt() as f32;
        let (vx, vy, vz) = if vlen > 0.0 {
            (-px / vlen, -py / vlen, -pz / vlen)
        } else {
            (0.0, 0.0, 1.0)
        };
        if nfx * vx + nfy * vy + nfz * vz < 0.0 {
            nfx = -nfx;
            nfy = -nfy;
            nfz = -nfz;
        }
        let (mut lr, mut lg, mut lb) = (AMBIENT, AMBIENT, AMBIENT);
        let (mut sr, mut sg, mut sb) = (0.0f32, 0.0, 0.0);
        for l in &self.eye_lights {
            let (lx, ly, lz) = if l.light_type == three_d::LIGHT_POINT {
                let (mut dx, mut dy, mut dz) = (l.x - px, l.y - py, l.z - pz);
                let ll = ((dx * dx + dy * dy + dz * dz) as f64).sqrt() as f32;
                if ll > 0.0 {
                    dx /= ll;
                    dy /= ll;
                    dz /= ll;
                }
                (dx, dy, dz)
            } else {
                (l.x, l.y, l.z)
            };
            let ndl = nfx * lx + nfy * ly + nfz * lz;
            if ndl <= 0.0 {
                continue;
            }
            lr += l.r * ndl;
            lg += l.g * ndl;
            lb += l.b * ndl;
            let (hx, hy, hz) = (lx + vx, ly + vy, lz + vz);
            let hlen = ((hx * hx + hy * hy + hz * hz) as f64).sqrt() as f32;
            if hlen <= 0.0 {
                continue;
            }
            let ndh = (nfx * hx + nfy * hy + nfz * hz) / hlen;
            if ndh <= 0.0 {
                continue;
            }
            let spec = (ndh as f64).powf(self.shininess as f64) as f32 * self.spec_strength;
            sr += l.r * spec;
            sg += l.g * spec;
            sb += l.b * spec;
        }
        let a = (base >> 24) & 0xff;
        let r = ((((base >> 16) & 0xff) as f32) * lr + sr * 255.0).clamp(0.0, 255.0) as u32;
        let g = ((((base >> 8) & 0xff) as f32) * lg + sg * 255.0).clamp(0.0, 255.0) as u32;
        let b = (((base & 0xff) as f32) * lb + sb * 255.0).clamp(0.0, 255.0) as u32;
        (a << 24) | (r << 16) | (g << 8) | b
    }

    #[allow(clippy::too_many_arguments)]
    fn project_triangle(
        &self,
        m: &Rc3DMeshData,
        smooth: bool,
        t: usize,
        base_color: u32,
        w: f32,
        h: f32,
    ) -> Option<([f32; 9], [u32; 3], [f32; 3])> {
        let i0 = usize::try_from(m.indices[t]).ok()? * 3;
        let i1 = usize::try_from(m.indices[t + 1]).ok()? * 3;
        let i2 = usize::try_from(m.indices[t + 2]).ok()? * 3;
        let nv = m.verts.len();
        if i0 + 2 >= nv || i1 + 2 >= nv || i2 + 2 >= nv {
            return None;
        }

        let c0 = self
            .mvp
            .transform_point(m.verts[i0], m.verts[i0 + 1], m.verts[i0 + 2]);
        let c1 = self
            .mvp
            .transform_point(m.verts[i1], m.verts[i1 + 1], m.verts[i1 + 2]);
        let c2 = self
            .mvp
            .transform_point(m.verts[i2], m.verts[i2 + 1], m.verts[i2 + 2]);

        if c0[3] < NEAR_W_EPSILON || c1[3] < NEAR_W_EPSILON || c2[3] < NEAR_W_EPSILON {
            return None;
        }

        let inv_w = [1.0 / c0[3], 1.0 / c1[3], 1.0 / c2[3]];
        let (nx0, ny0, nz0) = (c0[0] * inv_w[0], c0[1] * inv_w[0], c0[2] * inv_w[0]);
        let (nx1, ny1, nz1) = (c1[0] * inv_w[1], c1[1] * inv_w[1], c1[2] * inv_w[1]);
        let (nx2, ny2, nz2) = (c2[0] * inv_w[2], c2[1] * inv_w[2], c2[2] * inv_w[2]);

        let sx0 = (nx0 * 0.5 + 0.5) * w;
        let sy0 = (1.0 - (ny0 * 0.5 + 0.5)) * h;
        let mut sz0 = nz0 * 0.5 + 0.5;
        let sx1 = (nx1 * 0.5 + 0.5) * w;
        let sy1 = (1.0 - (ny1 * 0.5 + 0.5)) * h;
        let mut sz1 = nz1 * 0.5 + 0.5;
        let sx2 = (nx2 * 0.5 + 0.5) * w;
        let sy2 = (1.0 - (ny2 * 0.5 + 0.5)) * h;
        let mut sz2 = nz2 * 0.5 + 0.5;

        // Screen-space back-face cull (y down => CCW in NDC has negative signed area).
        let signed_area = (sx1 - sx0) * (sy2 - sy0) - (sx2 - sx0) * (sy1 - sy0);
        if signed_area > 0.0 {
            return None;
        }

        if (self.depth_bias_c != 0.0 || self.depth_bias_s != 0.0) && signed_area != 0.0 {
            let inv_a = 1.0 / signed_area;
            let dzdx = ((sz1 - sz0) * (sy2 - sy0) - (sz2 - sz0) * (sy1 - sy0)) * inv_a;
            let dzdy = ((sz2 - sz0) * (sx1 - sx0) - (sz1 - sz0) * (sx2 - sx0)) * inv_a;
            let slope = dzdx.abs().max(dzdy.abs());
            let bias = self.depth_bias_c + self.depth_bias_s * slope;
            sz0 += bias;
            sz1 += bias;
            sz2 += bias;
        }

        let tri_screen = [sx0, sy0, sz0, sx1, sy1, sz1, sx2, sy2, sz2];

        let ev0 = self
            .mv
            .transform_point(m.verts[i0], m.verts[i0 + 1], m.verts[i0 + 2]);
        let ev1 = self
            .mv
            .transform_point(m.verts[i1], m.verts[i1 + 1], m.verts[i1 + 2]);
        let ev2 = self
            .mv
            .transform_point(m.verts[i2], m.verts[i2 + 1], m.verts[i2 + 2]);

        let nn = m.normals.len();
        let tri_color = if smooth && nn > 0 && i0 + 2 < nn && i1 + 2 < nn && i2 + 2 < nn {
            let n0 =
                self.nm
                    .transform_direction(m.normals[i0], m.normals[i0 + 1], m.normals[i0 + 2]);
            let n1 =
                self.nm
                    .transform_direction(m.normals[i1], m.normals[i1 + 1], m.normals[i1 + 2]);
            let n2 =
                self.nm
                    .transform_direction(m.normals[i2], m.normals[i2 + 1], m.normals[i2 + 2]);
            [
                self.lit_color(base_color, n0[0], n0[1], n0[2], ev0[0], ev0[1], ev0[2]),
                self.lit_color(base_color, n1[0], n1[1], n1[2], ev1[0], ev1[1], ev1[2]),
                self.lit_color(base_color, n2[0], n2[1], n2[2], ev2[0], ev2[1], ev2[2]),
            ]
        } else {
            let (ax, ay, az) = (ev1[0] - ev0[0], ev1[1] - ev0[1], ev1[2] - ev0[2]);
            let (bx, by, bz) = (ev2[0] - ev0[0], ev2[1] - ev0[1], ev2[2] - ev0[2]);
            let nxn = ay * bz - az * by;
            let nyn = az * bx - ax * bz;
            let nzn = ax * by - ay * bx;
            if self.spec_strength > 0.0 {
                [
                    self.lit_color(base_color, nxn, nyn, nzn, ev0[0], ev0[1], ev0[2]),
                    self.lit_color(base_color, nxn, nyn, nzn, ev1[0], ev1[1], ev1[2]),
                    self.lit_color(base_color, nxn, nyn, nzn, ev2[0], ev2[1], ev2[2]),
                ]
            } else {
                let cx = (ev0[0] + ev1[0] + ev2[0]) * (1.0 / 3.0);
                let cy = (ev0[1] + ev1[1] + ev2[1]) * (1.0 / 3.0);
                let cz = (ev0[2] + ev1[2] + ev2[2]) * (1.0 / 3.0);
                let shaded = self.lit_color(base_color, nxn, nyn, nzn, cx, cy, cz);
                [shaded, shaded, shaded]
            }
        };

        Some((tri_screen, tri_color, inv_w))
    }

    /// Rasterizes `mesh_id` into `self.color_buf` / `self.zbuf`.
    pub fn draw_mesh(&mut self, mesh_id: i32, mode_in: i32) {
        let Some(mesh) = self.meshes.get(&mesh_id).cloned() else {
            return;
        };
        if self.color_buf.is_empty() || self.width == 0 || self.height == 0 {
            return;
        }
        let mode = if self.wireframe_override {
            mode_in | three_d::MODE_WIREFRAME
        } else {
            mode_in
        };

        self.prepare_frame();
        let w = self.width;
        let h = self.height;
        let wf = w as f32;
        let hf = h as f32;
        let base_color = self.base_color_argb;

        if (mode & three_d::MODE_WIREFRAME) != 0 {
            self.draw_mesh_wireframe(&mesh, base_color, w, h, mode);
            return;
        }

        let smooth = (mode & three_d::MODE_SMOOTH_MASK) != 0 && !mesh.normals.is_empty();
        let tex = self.texture.clone();
        let uv_opt = mesh.uv.as_deref().filter(|u| !u.is_empty());
        let textured = tex.is_some() && uv_opt.is_some();
        let interpolate = smooth || self.spec_strength > 0.0;

        let n = mesh.indices.len();
        let mut t = 0;
        while t + 2 < n {
            if let Some((tri, colors, inv_w)) =
                self.project_triangle(&mesh, smooth, t, base_color, wf, hf)
            {
                self.mark_triangle_dirty(&tri);
                if textured {
                    let tex_ref = tex.as_ref().unwrap();
                    let uv = uv_opt.unwrap();
                    let q0 = (mesh.indices[t] as usize) * 2;
                    let q1 = (mesh.indices[t + 1] as usize) * 2;
                    let q2 = (mesh.indices[t + 2] as usize) * 2;
                    if q0 + 1 < uv.len() && q1 + 1 < uv.len() && q2 + 1 < uv.len() {
                        rasterizer::fill_triangle_textured(
                            &mut self.zbuf,
                            &mut self.color_buf,
                            &tex_ref.pixels_argb,
                            tex_ref.width,
                            tex_ref.height,
                            colors[2],
                            colors[1],
                            colors[0],
                            w,
                            h,
                            tri[6],
                            tri[7],
                            tri[8],
                            uv[q2],
                            uv[q2 + 1],
                            inv_w[2],
                            tri[3],
                            tri[4],
                            tri[5],
                            uv[q1],
                            uv[q1 + 1],
                            inv_w[1],
                            tri[0],
                            tri[1],
                            tri[2],
                            uv[q0],
                            uv[q0 + 1],
                            inv_w[0],
                        );
                    }
                } else if interpolate {
                    rasterizer::fill_triangle_gouraud(
                        &mut self.zbuf,
                        &mut self.color_buf,
                        colors[2],
                        colors[1],
                        colors[0],
                        w,
                        h,
                        tri[6],
                        tri[7],
                        tri[8],
                        tri[3],
                        tri[4],
                        tri[5],
                        tri[0],
                        tri[1],
                        tri[2],
                    );
                } else {
                    rasterizer::fill_triangle(
                        &mut self.zbuf,
                        &mut self.color_buf,
                        colors[0],
                        w,
                        h,
                        tri[6],
                        tri[7],
                        tri[8],
                        tri[3],
                        tri[4],
                        tri[5],
                        tri[0],
                        tri[1],
                        tri[2],
                    );
                }
            }
            t += 3;
        }
    }

    fn draw_mesh_wireframe(
        &mut self,
        mesh: &Rc3DMeshData,
        line_color: u32,
        w: usize,
        h: usize,
        mode: i32,
    ) {
        let mut edges = mode & three_d::WIRE_EDGE_MASK;
        if edges == 0 {
            edges = three_d::WIRE_EDGE_MASK;
        }
        let e0 = (edges & three_d::WIRE_EDGE0) != 0;
        let e1 = (edges & three_d::WIRE_EDGE1) != 0;
        let e2 = (edges & three_d::WIRE_EDGE2) != 0;
        let wf = w as f32;
        let hf = h as f32;
        let n = mesh.indices.len();

        // Pass 1: depth prepass of front faces.
        let mut t = 0;
        while t + 2 < n {
            if let Some((tri, _, _)) = self.project_triangle(mesh, false, t, line_color, wf, hf) {
                rasterizer::fill_triangle_depth_only(
                    &mut self.zbuf,
                    w,
                    h,
                    tri[6],
                    tri[7],
                    tri[8],
                    tri[3],
                    tri[4],
                    tri[5],
                    tri[0],
                    tri[1],
                    tri[2],
                );
            }
            t += 3;
        }

        // Pass 2: selected edges depth-tested against the prepass.
        t = 0;
        while t + 2 < n {
            if let Some((tri, _, _)) = self.project_triangle(mesh, false, t, line_color, wf, hf) {
                self.mark_triangle_dirty(&tri);
                let (ax, ay, az) = (tri[0], tri[1], tri[2]);
                let (bx, by, bz) = (tri[3], tri[4], tri[5]);
                let (cx, cy, cz) = (tri[6], tri[7], tri[8]);
                if e0 {
                    rasterizer::draw_line_depth_tested(
                        &self.zbuf,
                        &mut self.color_buf,
                        line_color,
                        w,
                        h,
                        ax,
                        ay,
                        az,
                        bx,
                        by,
                        bz,
                        WIRE_DEPTH_BIAS,
                    );
                }
                if e1 {
                    rasterizer::draw_line_depth_tested(
                        &self.zbuf,
                        &mut self.color_buf,
                        line_color,
                        w,
                        h,
                        bx,
                        by,
                        bz,
                        cx,
                        cy,
                        cz,
                        WIRE_DEPTH_BIAS,
                    );
                }
                if e2 {
                    rasterizer::draw_line_depth_tested(
                        &self.zbuf,
                        &mut self.color_buf,
                        line_color,
                        w,
                        h,
                        cx,
                        cy,
                        cz,
                        ax,
                        ay,
                        az,
                        WIRE_DEPTH_BIAS,
                    );
                }
            }
            t += 3;
        }
    }

    /// Rasterizes `mesh_id`, extracts only the dirty bounding rectangle as a BGRA `RenderImage`
    /// for GPUI, and clears the dirty color region while preserving the depth buffer for later
    /// interleaved 3D draws.
    pub fn draw_mesh_to_composite(&mut self, mesh_id: i32, mode: i32) -> Option<Rc3DComposite> {
        self.draw_mesh(mesh_id, mode);
        if self.dirty_left >= self.dirty_right || self.dirty_top >= self.dirty_bottom {
            return None;
        }
        let (l, t, r, b) = (
            self.dirty_left,
            self.dirty_top,
            self.dirty_right,
            self.dirty_bottom,
        );
        let rw = r - l;
        let rh = b - t;
        let mut raw = Vec::with_capacity(rw * rh * 4);
        let mut any_visible = false;
        for y in t..b {
            let row = y * self.width;
            for x in l..r {
                let px = self.color_buf[row + x];
                if px[3] != 0 {
                    any_visible = true;
                }
                raw.extend_from_slice(&px);
            }
        }
        self.clear_color();
        if !any_visible {
            return None;
        }
        let bgra_img = RgbaImage::from_raw(rw as u32, rh as u32, raw)?;
        let image = Arc::new(RenderImage::new(smallvec![Frame::new(bgra_img)]));
        Some(Rc3DComposite {
            pixel_rect: (l, t, r, b),
            buffer_size: (self.width, self.height),
            image,
        })
    }
}
