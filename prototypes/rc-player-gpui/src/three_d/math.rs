//! 4x4 column-major right-handed OpenGL matrix math matching AndroidX / `RcMatrix4`.

/// Column-major 4x4 float matrix (`m[col * 4 + row]`), right-handed, `+Y` up, `-Z` forward.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Mat4(pub [f32; 16]);

impl Default for Mat4 {
    fn default() -> Self {
        Self::IDENTITY
    }
}

impl Mat4 {
    pub const IDENTITY: Self = Self([
        1.0, 0.0, 0.0, 0.0, // col 0
        0.0, 1.0, 0.0, 0.0, // col 1
        0.0, 0.0, 1.0, 0.0, // col 2
        0.0, 0.0, 0.0, 1.0, // col 3
    ]);

    pub fn from_slice(s: &[f32]) -> Option<Self> {
        if s.len() == 16 {
            let mut m = [0.0f32; 16];
            m.copy_from_slice(s);
            Some(Self(m))
        } else {
            None
        }
    }

    pub fn is_perspective(&self) -> bool {
        self.0[15] == 0.0
    }

    /// Column-major matrix product `self * rhs`.
    pub fn mul(&self, rhs: &Self) -> Self {
        let a = &self.0;
        let b = &rhs.0;
        let mut r = [0.0f32; 16];
        for col in 0..4 {
            let cb = col * 4;
            for row in 0..4 {
                r[cb + row] = a[row] * b[cb]
                    + a[4 + row] * b[cb + 1]
                    + a[8 + row] * b[cb + 2]
                    + a[12 + row] * b[cb + 3];
            }
        }
        Self(r)
    }

    /// Post-multiply by a translation (`glTranslate`).
    pub fn translate(&mut self, tx: f32, ty: f32, tz: f32) {
        let m = &mut self.0;
        m[12] += m[0] * tx + m[4] * ty + m[8] * tz;
        m[13] += m[1] * tx + m[5] * ty + m[9] * tz;
        m[14] += m[2] * tx + m[6] * ty + m[10] * tz;
        m[15] += m[3] * tx + m[7] * ty + m[11] * tz;
    }

    /// Post-multiply by a non-uniform scale (`glScale`).
    pub fn scale(&mut self, sx: f32, sy: f32, sz: f32) {
        let m = &mut self.0;
        for v in &mut m[0..4] {
            *v *= sx;
        }
        for v in &mut m[4..8] {
            *v *= sy;
        }
        for v in &mut m[8..12] {
            *v *= sz;
        }
    }

    /// Post-multiply by a rotation about `(x, y, z)` by `angle_radians` (`glRotate` in radians).
    pub fn rotate_axis(&mut self, angle_radians: f32, x: f32, y: f32, z: f32) {
        let len = ((x * x + y * y + z * z) as f64).sqrt() as f32;
        if len == 0.0 {
            return;
        }
        let ix = x / len;
        let iy = y / len;
        let iz = z / len;
        let c = (angle_radians as f64).cos() as f32;
        let s = (angle_radians as f64).sin() as f32;
        let omc = 1.0 - c;

        let r00 = ix * ix * omc + c;
        let r01 = iy * ix * omc + iz * s;
        let r02 = iz * ix * omc - iy * s;
        let r10 = ix * iy * omc - iz * s;
        let r11 = iy * iy * omc + c;
        let r12 = iz * iy * omc + ix * s;
        let r20 = ix * iz * omc + iy * s;
        let r21 = iy * iz * omc - ix * s;
        let r22 = iz * iz * omc + c;

        let m = &mut self.0;
        let (a00, a01, a02, a03) = (m[0], m[1], m[2], m[3]);
        let (a10, a11, a12, a13) = (m[4], m[5], m[6], m[7]);
        let (a20, a21, a22, a23) = (m[8], m[9], m[10], m[11]);

        m[0] = a00 * r00 + a10 * r01 + a20 * r02;
        m[1] = a01 * r00 + a11 * r01 + a21 * r02;
        m[2] = a02 * r00 + a12 * r01 + a22 * r02;
        m[3] = a03 * r00 + a13 * r01 + a23 * r02;
        m[4] = a00 * r10 + a10 * r11 + a20 * r12;
        m[5] = a01 * r10 + a11 * r11 + a21 * r12;
        m[6] = a02 * r10 + a12 * r11 + a22 * r12;
        m[7] = a03 * r10 + a13 * r11 + a23 * r12;
        m[8] = a00 * r20 + a10 * r21 + a20 * r22;
        m[9] = a01 * r20 + a11 * r21 + a21 * r22;
        m[10] = a02 * r20 + a12 * r21 + a22 * r22;
        m[11] = a03 * r20 + a13 * r21 + a23 * r22;
    }

    /// `gluPerspective`: `fov_y_radians` is the full vertical field of view.
    pub fn perspective(fov_y_radians: f32, aspect: f32, near: f32, far: f32) -> Self {
        let f = (1.0 / ((fov_y_radians as f64) * 0.5).tan()) as f32;
        let nf = 1.0 / (near - far);
        let mut out = [0.0f32; 16];
        out[0] = f / aspect;
        out[5] = f;
        out[10] = (far + near) * nf;
        out[11] = -1.0;
        out[14] = 2.0 * far * near * nf;
        Self(out)
    }

    /// `glOrtho`.
    pub fn ortho(left: f32, right: f32, bottom: f32, top: f32, near: f32, far: f32) -> Self {
        let lr = 1.0 / (left - right);
        let bt = 1.0 / (bottom - top);
        let nf = 1.0 / (near - far);
        let mut out = [0.0f32; 16];
        out[0] = -2.0 * lr;
        out[5] = -2.0 * bt;
        out[10] = 2.0 * nf;
        out[12] = (left + right) * lr;
        out[13] = (top + bottom) * bt;
        out[14] = (far + near) * nf;
        out[15] = 1.0;
        Self(out)
    }

    /// Right-handed `gluLookAt`.
    #[allow(clippy::too_many_arguments)]
    pub fn look_at(
        eye_x: f32,
        eye_y: f32,
        eye_z: f32,
        center_x: f32,
        center_y: f32,
        center_z: f32,
        up_x: f32,
        up_y: f32,
        up_z: f32,
    ) -> Self {
        let mut fx = center_x - eye_x;
        let mut fy = center_y - eye_y;
        let mut fz = center_z - eye_z;
        let fl = ((fx * fx + fy * fy + fz * fz) as f64).sqrt() as f32;
        if fl == 0.0 {
            return Self::IDENTITY;
        }
        fx /= fl;
        fy /= fl;
        fz /= fl;

        let mut sx = fy * up_z - fz * up_y;
        let mut sy = fz * up_x - fx * up_z;
        let mut sz = fx * up_y - fy * up_x;
        let sl = ((sx * sx + sy * sy + sz * sz) as f64).sqrt() as f32;
        if sl == 0.0 {
            return Self::IDENTITY;
        }
        sx /= sl;
        sy /= sl;
        sz /= sl;

        let ux = sy * fz - sz * fy;
        let uy = sz * fx - sx * fz;
        let uz = sx * fy - sy * fx;

        Self([
            sx,
            ux,
            -fx,
            0.0,
            sy,
            uy,
            -fy,
            0.0,
            sz,
            uz,
            -fz,
            0.0,
            -(sx * eye_x + sy * eye_y + sz * eye_z),
            -(ux * eye_x + uy * eye_y + uz * eye_z),
            fx * eye_x + fy * eye_y + fz * eye_z,
            1.0,
        ])
    }

    /// Transform point `(x, y, z, 1)`.
    #[inline]
    pub fn transform_point(&self, x: f32, y: f32, z: f32) -> [f32; 4] {
        let m = &self.0;
        [
            m[0] * x + m[4] * y + m[8] * z + m[12],
            m[1] * x + m[5] * y + m[9] * z + m[13],
            m[2] * x + m[6] * y + m[10] * z + m[14],
            m[3] * x + m[7] * y + m[11] * z + m[15],
        ]
    }

    /// Transform direction `(x, y, z, 0)`, ignoring translation.
    #[inline]
    pub fn transform_direction(&self, x: f32, y: f32, z: f32) -> [f32; 3] {
        let m = &self.0;
        [
            m[0] * x + m[4] * y + m[8] * z,
            m[1] * x + m[5] * y + m[9] * z,
            m[2] * x + m[6] * y + m[10] * z,
        ]
    }

    /// Inverse transpose of the upper-left 3x3 (normal matrix), keeping normals perpendicular
    /// under non-uniform scale. Falls back to the linear part if singular.
    pub fn normal_matrix(&self) -> Self {
        let m = &self.0;
        let (ax, ay, az) = (m[0], m[1], m[2]);
        let (bx, by, bz) = (m[4], m[5], m[6]);
        let (cx, cy, cz) = (m[8], m[9], m[10]);

        let n0x = by * cz - bz * cy;
        let n0y = bz * cx - bx * cz;
        let n0z = bx * cy - by * cx;
        let n1x = cy * az - cz * ay;
        let n1y = cz * ax - cx * az;
        let n1z = cx * ay - cy * ax;
        let n2x = ay * bz - az * by;
        let n2y = az * bx - ax * bz;
        let n2z = ax * by - ay * bx;

        let det = ax * n0x + ay * n0y + az * n0z;
        let mut out = [0.0f32; 16];
        out[15] = 1.0;
        if det == 0.0 || !det.is_finite() {
            out[0] = ax;
            out[1] = ay;
            out[2] = az;
            out[4] = bx;
            out[5] = by;
            out[6] = bz;
            out[8] = cx;
            out[9] = cy;
            out[10] = cz;
            return Self(out);
        }
        let inv = 1.0 / det;
        out[0] = n0x * inv;
        out[1] = n0y * inv;
        out[2] = n0z * inv;
        out[4] = n1x * inv;
        out[5] = n1y * inv;
        out[6] = n1z * inv;
        out[8] = n2x * inv;
        out[9] = n2y * inv;
        out[10] = n2z * inv;
        Self(out)
    }
}

#[inline]
pub fn cross3(ax: f32, ay: f32, az: f32, bx: f32, by: f32, bz: f32) -> [f32; 3] {
    [ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx]
}

/// Orthonormal basis `(u, v)` perpendicular to unit vector `d`.
pub fn perp_basis(dx: f32, dy: f32, dz: f32) -> ([f32; 3], [f32; 3]) {
    let (ax, ay, az) = (dx.abs(), dy.abs(), dz.abs());
    let (rx, ry, rz) = if ax <= ay && ax <= az {
        (1.0f32, 0.0, 0.0)
    } else if ay <= az {
        (0.0, 1.0, 0.0)
    } else {
        (0.0, 0.0, 1.0)
    };
    let ux = dy * rz - dz * ry;
    let uy = dz * rx - dx * rz;
    let uz = dx * ry - dy * rx;
    let ul = (((ux * ux + uy * uy + uz * uz) as f64).sqrt() as f32).max(1e-6);
    let u = [ux / ul, uy / ul, uz / ul];
    let v = cross3(dx, dy, dz, u[0], u[1], u[2]);
    (u, v)
}
