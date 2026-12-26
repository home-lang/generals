// Deterministic 3D math primitives for EA SAGE (C&C Generals: Zero Hour)
// Coordinate convention matches SAGE world space: X = east, Y = north, Z = up (height).

const std = @import("std");

pub const Vec2 = extern struct {
    x: f32 = 0,
    y: f32 = 0,

    pub fn add(a: Vec2, b: Vec2) Vec2 {
        return .{ .x = a.x + b.x, .y = a.y + b.y };
    }
    pub fn sub(a: Vec2, b: Vec2) Vec2 {
        return .{ .x = a.x - b.x, .y = a.y - b.y };
    }
    pub fn scale(a: Vec2, s: f32) Vec2 {
        return .{ .x = a.x * s, .y = a.y * s };
    }
    pub fn dot(a: Vec2, b: Vec2) f32 {
        return a.x * b.x + a.y * b.y;
    }
    pub fn lenSq(a: Vec2) f32 {
        return a.x * a.x + a.y * a.y;
    }
    pub fn len(a: Vec2) f32 {
        return @sqrt(a.lenSq());
    }
};

pub const Vec3 = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,

    pub const zero = Vec3{ .x = 0, .y = 0, .z = 0 };
    pub const unit_z = Vec3{ .x = 0, .y = 0, .z = 1 };

    pub fn add(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x + b.x, .y = a.y + b.y, .z = a.z + b.z };
    }
    pub fn sub(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x - b.x, .y = a.y - b.y, .z = a.z - b.z };
    }
    pub fn scale(a: Vec3, s: f32) Vec3 {
        return .{ .x = a.x * s, .y = a.y * s, .z = a.z * s };
    }
    pub fn dot(a: Vec3, b: Vec3) f32 {
        return a.x * b.x + a.y * b.y + a.z * b.z;
    }
    pub fn cross(a: Vec3, b: Vec3) Vec3 {
        return .{
            .x = a.y * b.z - a.z * b.y,
            .y = a.z * b.x - a.x * b.z,
            .z = a.x * b.y - a.y * b.x,
        };
    }
    pub fn lenSq(a: Vec3) f32 {
        return a.x * a.x + a.y * a.y + a.z * a.z;
    }
    pub fn len(a: Vec3) f32 {
        return @sqrt(a.lenSq());
    }
    pub fn normalize(a: Vec3) Vec3 {
        const l = a.len();
        if (l <= 1e-6) return Vec3.zero;
        return a.scale(1.0 / l);
    }
    pub fn lerp(a: Vec3, b: Vec3, t: f32) Vec3 {
        return .{
            .x = a.x + (b.x - a.x) * t,
            .y = a.y + (b.y - a.y) * t,
            .z = a.z + (b.z - a.z) * t,
        };
    }
};

pub const Vec4 = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,
    w: f32 = 1,
};

pub const Quat = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,
    w: f32 = 1,

    pub const identity = Quat{ .x = 0, .y = 0, .z = 0, .w = 1 };

    pub fn mul(a: Quat, b: Quat) Quat {
        return .{
            .x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            .y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            .z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            .w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
        };
    }

    pub fn fromAxisAngle(axis: Vec3, radians: f32) Quat {
        const n = axis.normalize();
        const half = radians * 0.5;
        const s = @sin(half);
        return .{ .x = n.x * s, .y = n.y * s, .z = n.z * s, .w = @cos(half) };
    }

    pub fn normalize(q: Quat) Quat {
        const l = @sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
        if (l <= 1e-6) return Quat.identity;
        const inv = 1.0 / l;
        return .{ .x = q.x * inv, .y = q.y * inv, .z = q.z * inv, .w = q.w * inv };
    }

    pub fn slerp(a: Quat, b_in: Quat, t: f32) Quat {
        var b = b_in;
        var cos_theta = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
        if (cos_theta < 0) {
            cos_theta = -cos_theta;
            b = .{ .x = -b.x, .y = -b.y, .z = -b.z, .w = -b.w };
        }
        if (cos_theta > 0.9995) {
            return (Quat{
                .x = a.x + (b.x - a.x) * t,
                .y = a.y + (b.y - a.y) * t,
                .z = a.z + (b.z - a.z) * t,
                .w = a.w + (b.w - a.w) * t,
            }).normalize();
        }
        const theta = std.math.acos(std.math.clamp(cos_theta, -1.0, 1.0));
        const sin_theta = @sin(theta);
        const wa = @sin((1.0 - t) * theta) / sin_theta;
        const wb = @sin(t * theta) / sin_theta;
        return .{
            .x = a.x * wa + b.x * wb,
            .y = a.y * wa + b.y * wb,
            .z = a.z * wa + b.z * wb,
            .w = a.w * wa + b.w * wb,
        };
    }
};

/// Column-major 4x4 matrix matching Metal `float4x4`.
pub const Mat4 = extern struct {
    cols: [4][4]f32,

    pub const identity = Mat4{
        .cols = .{
            .{ 1, 0, 0, 0 },
            .{ 0, 1, 0, 0 },
            .{ 0, 0, 1, 0 },
            .{ 0, 0, 0, 1 },
        },
    };

    pub fn translation(t: Vec3) Mat4 {
        var m = Mat4.identity;
        m.cols[3][0] = t.x;
        m.cols[3][1] = t.y;
        m.cols[3][2] = t.z;
        return m;
    }

    pub fn fromQuatTranslation(q_in: Quat, t: Vec3) Mat4 {
        const q = q_in.normalize();
        const xx = q.x * q.x;
        const yy = q.y * q.y;
        const zz = q.z * q.z;
        const xy = q.x * q.y;
        const xz = q.x * q.z;
        const yz = q.y * q.z;
        const wx = q.w * q.x;
        const wy = q.w * q.y;
        const wz = q.w * q.z;
        return .{
            .cols = .{
                .{ 1 - 2 * (yy + zz), 2 * (xy + wz), 2 * (xz - wy), 0 },
                .{ 2 * (xy - wz), 1 - 2 * (xx + zz), 2 * (yz + wx), 0 },
                .{ 2 * (xz + wy), 2 * (yz - wx), 1 - 2 * (xx + yy), 0 },
                .{ t.x, t.y, t.z, 1 },
            },
        };
    }

    pub fn mul(a: Mat4, b: Mat4) Mat4 {
        var out: Mat4 = undefined;
        for (0..4) |c| {
            for (0..4) |r| {
                out.cols[c][r] =
                    a.cols[0][r] * b.cols[c][0] +
                    a.cols[1][r] * b.cols[c][1] +
                    a.cols[2][r] * b.cols[c][2] +
                    a.cols[3][r] * b.cols[c][3];
            }
        }
        return out;
    }

    /// Right-handed lookAt matrix (Z-up SAGE world space).
    pub fn lookAt(eye: Vec3, target: Vec3, up: Vec3) Mat4 {
        const f = target.sub(eye).normalize();
        const s = f.cross(up).normalize();
        const u = s.cross(f);
        return .{
            .cols = .{
                .{ s.x, u.x, -f.x, 0 },
                .{ s.y, u.y, -f.y, 0 },
                .{ s.z, u.z, -f.z, 0 },
                .{ -s.dot(eye), -u.dot(eye), f.dot(eye), 1 },
            },
        };
    }

    /// Right-handed perspective projection for Metal NDC depth [0, 1].
    pub fn perspectiveMetal(fov_y_rad: f32, aspect: f32, near: f32, far: f32) Mat4 {
        const f = 1.0 / @tan(fov_y_rad * 0.5);
        const nf = 1.0 / (near - far);
        return .{
            .cols = .{
                .{ f / aspect, 0, 0, 0 },
                .{ 0, f, 0, 0 },
                .{ 0, 0, far * nf, -1 },
                .{ 0, 0, far * near * nf, 0 },
            },
        };
    }

    /// Right-handed orthographic projection for Metal NDC depth [0, 1] (used by 2048x2048 Sun Shadow Map).
    pub fn orthoMetal(left: f32, right: f32, bottom: f32, top: f32, near: f32, far: f32) Mat4 {
        const rl = 1.0 / (right - left);
        const tb = 1.0 / (top - bottom);
        const nf = 1.0 / (near - far);
        return .{
            .cols = .{
                .{ 2.0 * rl, 0, 0, 0 },
                .{ 0, 2.0 * tb, 0, 0 },
                .{ 0, 0, nf, 0 },
                .{ -(right + left) * rl, -(top + bottom) * tb, near * nf, 1 },
            },
        };
    }

    pub fn transformPoint(m: Mat4, p: Vec3) Vec3 {
        return .{
            .x = m.cols[0][0] * p.x + m.cols[1][0] * p.y + m.cols[2][0] * p.z + m.cols[3][0],
            .y = m.cols[0][1] * p.x + m.cols[1][1] * p.y + m.cols[2][1] * p.z + m.cols[3][1],
            .z = m.cols[0][2] * p.x + m.cols[1][2] * p.y + m.cols[2][2] * p.z + m.cols[3][2],
        };
    }
};

pub const AABB = extern struct {
    min: Vec3 = Vec3.zero,
    max: Vec3 = Vec3.zero,

    pub fn contains(self: AABB, p: Vec3) bool {
        return p.x >= self.min.x and p.x <= self.max.x and
            p.y >= self.min.y and p.y <= self.max.y and
            p.z >= self.min.z and p.z <= self.max.z;
    }
};

/// SuperHackers PR #3715: Octile distance heuristic prevents path cost overestimation.
pub inline fn octileDistance(dx: f32, dy: f32) f32 {
    const ax = @abs(dx);
    const ay = @abs(dy);
    const hi = @max(ax, ay);
    const lo = @min(ax, ay);
    return hi + (std.math.sqrt2 - 1.0) * lo;
}

test "Mat4 quat transform and octile distance" {
    const q = Quat.fromAxisAngle(Vec3.unit_z, std.math.pi * 0.5);
    const m = Mat4.fromQuatTranslation(q, .{ .x = 10, .y = 20, .z = 30 });
    const p = m.transformPoint(.{ .x = 1, .y = 0, .z = 0 });
    try std.testing.expectApproxEqAbs(@as(f32, 10.0), p.x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 21.0), p.y, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 30.0), p.z, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, std.math.sqrt2), octileDistance(1, 1), 1e-5);
}
