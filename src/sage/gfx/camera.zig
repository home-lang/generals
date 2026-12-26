// Authentic 3D SAGE RTS Perspective Camera
// Driven by GameData.ini CameraPitch / CameraHeight + TheSuperHackers widescreen/4K FOV compensation.
// Coordinate convention: X = east, Y = north, Z = up (elevation).

const std = @import("std");
const math = @import("../math.zig");

pub const RtsCamera = struct {
    /// Ground look-at target in SAGE world coordinates (smoothly damped toward desired_target).
    target: math.Vec3 = .{ .x = 1500, .y = 1500, .z = 10 },
    desired_target: math.Vec3 = .{ .x = 1500, .y = 1500, .z = 10 },
    /// Height above terrain target (GameData.ini CameraHeight default ~285-310).
    height: f32 = 310.0,
    desired_height: f32 = 310.0,
    min_height: f32 = 120.0,
    max_height: f32 = 620.0,
    /// Pitch angle in degrees from horizontal (GameData.ini ~33.5 - 37.5 deg -> camera looks down at ~52 deg).
    pitch_deg: f32 = 52.0,
    /// Yaw angle in radians (0 = looking north along +Y).
    yaw_rad: f32 = 0.0,
    desired_yaw: f32 = 0.0,
    /// Base vertical FOV at 4:3 (45 deg), compensated automatically for 16:9 / 16:10 / ultrawide.
    base_fov_deg: f32 = 42.0,

    pub fn snapTo(self: *RtsCamera, pos: math.Vec3) void {
        self.target = pos;
        self.desired_target = pos;
        self.desired_height = self.height;
        self.desired_yaw = self.yaw_rad;
    }

    pub fn focusOn(self: *RtsCamera, wx: f32, wy: f32) void {
        self.desired_target.x = wx;
        self.desired_target.y = wy;
    }

    /// Smooth frame-rate-independent exponential damping for silky RTS pan, zoom, and orbit.
    pub fn updateDamping(self: *RtsCamera, dt: f32) void {
        const k = 1.0 - @exp(-14.0 * dt);
        self.target.x += (self.desired_target.x - self.target.x) * k;
        self.target.y += (self.desired_target.y - self.target.y) * k;
        self.height += (self.desired_height - self.height) * k;
        self.yaw_rad += (self.desired_yaw - self.yaw_rad) * k;
    }

    pub fn eyePosition(self: *const RtsCamera) math.Vec3 {
        const pitch_rad = self.pitch_deg * (std.math.pi / 180.0);
        const horiz_dist = self.height / @max(0.25, @tan(pitch_rad));
        const sin_y = @sin(self.yaw_rad);
        const cos_y = @cos(self.yaw_rad);
        return .{
            .x = self.target.x - sin_y * horiz_dist,
            .y = self.target.y - cos_y * horiz_dist,
            .z = self.target.z + self.height,
        };
    }

    pub fn viewMatrix(self: *const RtsCamera) math.Mat4 {
        return math.Mat4.lookAt(self.eyePosition(), self.target, math.Vec3.unit_z);
    }

    /// SuperHackers widescreen FOV compensation: widens horizontal view cleanly on 16:9 / 16:10 / 21:9
    /// without cramping vertical command visibility.
    pub fn projMatrix(self: *const RtsCamera, viewport_w: f32, viewport_h: f32) math.Mat4 {
        const aspect = if (viewport_h > 1) viewport_w / viewport_h else 16.0 / 9.0;
        const fov_rad = self.base_fov_deg * (std.math.pi / 180.0);
        return math.Mat4.perspectiveMetal(fov_rad, aspect, 4.0, 4500.0);
    }

    pub fn viewProj(self: *const RtsCamera, viewport_w: f32, viewport_h: f32) math.Mat4 {
        return self.projMatrix(viewport_w, viewport_h).mul(self.viewMatrix());
    }

    /// Pan along camera's horizontal forward/right axes (screen-aligned WASD / edge-scroll).
    pub fn pan(self: *RtsCamera, right_delta: f32, forward_delta: f32, min_xy: f32, max_x: f32, max_y: f32) void {
        const sin_y = @sin(self.yaw_rad);
        const cos_y = @cos(self.yaw_rad);
        const speed_scale = self.height / 310.0;
        const dx = (cos_y * right_delta + sin_y * forward_delta) * speed_scale;
        const dy = (-sin_y * right_delta + cos_y * forward_delta) * speed_scale;
        self.desired_target.x = std.math.clamp(self.desired_target.x + dx, min_xy, max_x);
        self.desired_target.y = std.math.clamp(self.desired_target.y + dy, min_xy, max_y);
    }

    pub fn zoom(self: *RtsCamera, delta: f32) void {
        self.desired_height = std.math.clamp(self.desired_height + delta, self.min_height, self.max_height);
    }

    pub fn orbit(self: *RtsCamera, yaw_delta: f32) void {
        self.desired_yaw += yaw_delta;
    }

    /// Unprojects a screen pixel (sx, sy) to an approximate world ground intersection at plane z = ground_z.
    pub fn screenToGround(self: *const RtsCamera, sx: f32, sy: f32, vw: f32, vh: f32, ground_z: f32) ?math.Vec3 {
        if (vw <= 1 or vh <= 1) return null;
        const ndc_x = (sx / vw) * 2.0 - 1.0;
        const ndc_y = 1.0 - (sy / vh) * 2.0;

        const eye = self.eyePosition();
        const fwd = self.target.sub(eye).normalize();
        const right = fwd.cross(math.Vec3.unit_z).normalize();
        const up = right.cross(fwd).normalize();

        const fov_rad = self.base_fov_deg * (std.math.pi / 180.0);
        const tan_half = @tan(fov_rad * 0.5);
        const aspect = vw / vh;

        const dir = fwd
            .add(right.scale(ndc_x * aspect * tan_half))
            .add(up.scale(ndc_y * tan_half))
            .normalize();

        if (@abs(dir.z) < 1e-4) return null;
        const t = (ground_z - eye.z) / dir.z;
        if (t < 0) return null;
        return eye.add(dir.scale(t));
    }
};
