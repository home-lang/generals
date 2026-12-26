// GPU Asset Cache for Metal 3D (Real .W3D Models & .DDS/.TGA Textures straight from .big VFS)
// Zero placeholder meshes — loads genuine W3D geometry, pivot hierarchies, and BC1/2/3/RGBA8 textures.

const std = @import("std");
const math = @import("../math.zig");
const vfs_mod = @import("../vfs/vfs.zig");
const ini_mod = @import("../ini/registry.zig");
const w3d = @import("w3d.zig");
const texture = @import("texture.zig");

pub const Metal3DRenderer = extern struct {
    device: ?*anyopaque = null,
    queue: ?*anyopaque = null,
    layer: ?*anyopaque = null,
    depth_tex: ?*anyopaque = null,
    depth_state_opaque: ?*anyopaque = null,
    depth_state_readonly: ?*anyopaque = null,
    pipeline_w3d: ?*anyopaque = null,
    pipeline_terrain: ?*anyopaque = null,
    pipeline_fx3d: ?*anyopaque = null,
    pipeline_hud2d: ?*anyopaque = null,
    sampler_repeat: ?*anyopaque = null,
    sampler_clamp: ?*anyopaque = null,
    drawable_w: u32 = 0,
    drawable_h: u32 = 0,
    logical_w: f32 = 1600,
    logical_h: f32 = 900,
    in_frame: bool = false,
};

pub extern "c" fn metal3d_create(ns_window: ?*anyopaque) Metal3DRenderer;
pub extern "c" fn metal3d_upload_texture(
    r: *Metal3DRenderer,
    width: u32,
    height: u32,
    mip_count: u32,
    format_id: u32,
    pixels: [*]const u8,
    byte_len: u32,
) u32;
pub extern "c" fn metal3d_upload_mesh(
    r: *Metal3DRenderer,
    verts: [*]const w3d.MeshVertex,
    vert_count: u32,
    indices: [*]const u32,
    index_count: u32,
) u32;
pub extern "c" fn metal3d_set_frame_camera(
    view_proj_16: *const [16]f32,
    cam_x: f32,
    cam_y: f32,
    cam_z: f32,
    sun_x: f32,
    sun_y: f32,
    sun_z: f32,
    diff_r: f32,
    diff_g: f32,
    diff_b: f32,
    amb_r: f32,
    amb_g: f32,
    amb_b: f32,
) void;
pub extern "c" fn metal3d_begin_frame(r: *Metal3DRenderer, ns_window: ?*anyopaque, clear_r: f32, clear_g: f32, clear_b: f32) bool;
pub extern "c" fn metal3d_draw_mesh(
    r: *Metal3DRenderer,
    mesh_id: u32,
    tex_id: u32,
    model_16: *const [16]f32,
    is_terrain: bool,
    hc_r: f32,
    hc_g: f32,
    hc_b: f32,
    hc_blend: f32,
    flash_r: f32,
    flash_g: f32,
    flash_b: f32,
    flash_blend: f32,
) void;
pub extern "c" fn metal3d_push_fx3d_tri(
    x0: f32, y0: f32, z0: f32,
    x1: f32, y1: f32, z1: f32,
    x2: f32, y2: f32, z2: f32,
    r: f32, g: f32, b: f32, a: f32,
) void;
pub extern "c" fn metal3d_push_hud_rect(x: f32, y: f32, w: f32, h: f32, r: f32, g: f32, b: f32, a: f32) void;
pub extern "c" fn metal3d_end_frame(r: *Metal3DRenderer) void;

pub const GpuSubMesh = struct {
    mesh_id: u32,
    tex_id: u32,
    bone_index: u32,
    is_house_color: bool,
    is_turret: bool,
};

pub const GpuModel = struct {
    sub_meshes: []GpuSubMesh,
    pivots: []w3d.Pivot,
    radius: f32,
    height: f32,
};

pub const AssetCache = struct {
    allocator: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    renderer: *Metal3DRenderer,
    vfs: *const vfs_mod.Vfs,
    reg: *const ini_mod.Registry,
    textures: std.StringHashMapUnmanaged(u32) = .empty,
    models: std.StringHashMapUnmanaged(?*GpuModel) = .empty,
    textures_loaded: usize = 0,
    models_loaded: usize = 0,

    pub fn init(
        allocator: std.mem.Allocator,
        renderer: *Metal3DRenderer,
        vfs: *const vfs_mod.Vfs,
        reg: *const ini_mod.Registry,
    ) AssetCache {
        return .{
            .allocator = allocator,
            .arena = std.heap.ArenaAllocator.init(allocator),
            .renderer = renderer,
            .vfs = vfs,
            .reg = reg,
        };
    }

    pub fn deinit(self: *AssetCache) void {
        self.arena.deinit();
    }

    fn lowerBuf(buf: []u8, s: []const u8) ?[]const u8 {
        if (s.len > buf.len) return null;
        for (s, 0..) |c, i| buf[i] = std.ascii.toLower(c);
        return buf[0..s.len];
    }

    /// Loads and uploads a .dds or .tga texture by SAGE name (e.g. "AVHummer.tga" or "tsand01.dds").
    /// Automatically tries both .dds and .tga extensions matching SAGE TextureLoader!
    pub fn getTexture(self: *AssetCache, name: []const u8) u32 {
        if (name.len == 0) return 0;
        var kbuf: [256]u8 = undefined;
        const lkey = lowerBuf(&kbuf, name) orelse return 0;
        if (self.textures.get(lkey)) |cached| return cached;

        const alloc = self.arena.allocator();
        const owned_key = alloc.dupe(u8, lkey) catch return 0;

        // Strip extension to try .dds first (hardware BC1/2/3), then .tga, then exact name
        const stem = if (std.mem.lastIndexOfScalar(u8, lkey, '.')) |dot| lkey[0..dot] else lkey;
        var cand_buf: [280]u8 = undefined;

        const attempts = [_][]const u8{
            std.fmt.bufPrint(&cand_buf, "{s}.dds", .{stem}) catch lkey,
            lkey,
        };

        var raw_opt: ?[]const u8 = null;
        for (attempts) |cand| {
            if (self.vfs.readBigSlice(cand)) |slice| {
                raw_opt = slice;
                break;
            } else |_| {}
        }
        if (raw_opt == null) {
            const tga_cand = std.fmt.bufPrint(&cand_buf, "{s}.tga", .{stem}) catch "";
            if (tga_cand.len > 0) {
                raw_opt = self.vfs.readBigSlice(tga_cand) catch null;
            }
        }

        var tex_id: u32 = 0;
        if (raw_opt) |raw| {
            if (texture.decodeAuto(self.allocator, raw)) |decoded_const| {
                var decoded = decoded_const;
                defer decoded.deinit();
                tex_id = metal3d_upload_texture(
                    self.renderer,
                    decoded.width,
                    decoded.height,
                    decoded.mipmap_count,
                    @intFromEnum(decoded.format),
                    decoded.pixels.ptr,
                    @intCast(decoded.pixels.len),
                );
                if (tex_id != 0) self.textures_loaded += 1;
            } else |_| {}
        }

        self.textures.put(alloc, owned_key, tex_id) catch {};
        return tex_id;
    }

    /// Resolves a Terrain.ini class name (e.g. "SandMediumType1") -> real .dds/.tga GPU texture handle!
    pub fn getTerrainClassTexture(self: *AssetCache, class_name: []const u8) u32 {
        if (self.reg.getTerrainTexture(class_name)) |tt| {
            if (tt.texture.len > 0) {
                const tid = self.getTexture(tt.texture);
                if (tid != 0) return tid;
            }
        }
        return self.getTexture(class_name);
    }

    /// Loads and uploads a real .W3D model (all visible sub-meshes + pivot hierarchy + real textures) from VFS.
    pub fn getModel(self: *AssetCache, model_name: []const u8) ?*GpuModel {
        if (model_name.len == 0) return null;
        var kbuf: [256]u8 = undefined;
        const lkey = lowerBuf(&kbuf, model_name) orelse return null;
        if (self.models.get(lkey)) |cached| return cached;

        const alloc = self.arena.allocator();
        const owned_key = alloc.dupe(u8, lkey) catch return null;

        var fname_buf: [280]u8 = undefined;
        const fname = if (std.mem.endsWith(u8, lkey, ".w3d"))
            lkey
        else
            std.fmt.bufPrint(&fname_buf, "{s}.w3d", .{lkey}) catch lkey;

        const raw = self.vfs.readBigSlice(fname) catch {
            self.models.put(alloc, owned_key, null) catch {};
            return null;
        };

        var parsed = w3d.parse(self.allocator, raw) catch {
            self.models.put(alloc, owned_key, null) catch {};
            return null;
        };
        defer parsed.deinit();

        var subs: std.ArrayListUnmanaged(GpuSubMesh) = .empty;
        for (parsed.meshes) |m| {
            if (m.is_hidden or m.is_collision_box) continue;
            if (m.vertices.len == 0 or m.indices.len == 0) continue;

            // Skip muzzle flashes & helper bones by name
            if (containsIgnoreCase(m.name, "muzzle") or containsIgnoreCase(m.name, "shadow") or
                containsIgnoreCase(m.name, "ug_") or containsIgnoreCase(m.name, "fire"))
            {
                continue;
            }

            const mid = metal3d_upload_mesh(
                self.renderer,
                m.vertices.ptr,
                @intCast(m.vertices.len),
                m.indices.ptr,
                @intCast(m.indices.len),
            );
            if (mid == 0) continue;

            const tid = if (m.texture_name.len > 0) self.getTexture(m.texture_name) else 0;
            subs.append(alloc, .{
                .mesh_id = mid,
                .tex_id = tid,
                .bone_index = m.bone_index,
                .is_house_color = m.is_house_color,
                .is_turret = containsIgnoreCase(m.name, "turret") or containsIgnoreCase(m.name, "barrel"),
            }) catch continue;
        }

        if (subs.items.len == 0) {
            self.models.put(alloc, owned_key, null) catch {};
            return null;
        }

        const pivots_copy = alloc.alloc(w3d.Pivot, parsed.pivots.len) catch return null;
        for (parsed.pivots, 0..) |p, pi| {
            pivots_copy[pi] = .{
                .name = alloc.dupe(u8, p.name) catch "",
                .parent_idx = p.parent_idx,
                .translation = p.translation,
                .rotation = p.rotation,
            };
        }

        const dx = parsed.bounds_max.x - parsed.bounds_min.x;
        const dy = parsed.bounds_max.y - parsed.bounds_min.y;
        const dz = parsed.bounds_max.z - parsed.bounds_min.z;

        const gm = alloc.create(GpuModel) catch return null;
        gm.* = .{
            .sub_meshes = subs.toOwnedSlice(alloc) catch &.{},
            .pivots = pivots_copy,
            .radius = @max(6.0, @max(dx, dy) * 0.5),
            .height = @max(4.0, dz),
        };

        self.models.put(alloc, owned_key, gm) catch {};
        self.models_loaded += 1;
        return gm;
    }

    pub fn drawModel(
        self: *AssetCache,
        gm: *const GpuModel,
        world_pos: math.Vec3,
        yaw_rad: f32,
        turret_rel_yaw: f32,
        scale: f32,
        house_rgb: [3]f32,
        flash_rgb: [3]f32,
        flash_blend: f32,
    ) void {
        var pivot_mats: [64]math.Mat4 = @splat(math.Mat4.identity);
        if (gm.pivots.len > 0) {
            const tmp_model = w3d.Model{
                .arena = undefined,
                .pivots = gm.pivots,
            };
            tmp_model.computePivotMatrices(&pivot_mats, turret_rel_yaw);
        }

        var scale_mat = math.Mat4.identity;
        scale_mat.cols[0][0] = scale;
        scale_mat.cols[1][1] = scale;
        scale_mat.cols[2][2] = scale;

        const root_rot = math.Quat.fromAxisAngle(math.Vec3.unit_z, yaw_rad);
        const world_mat = math.Mat4.fromQuatTranslation(root_rot, world_pos).mul(scale_mat);

        for (gm.sub_meshes) |sm| {
            var mat = world_mat;
            if (sm.bone_index < pivot_mats.len and gm.pivots.len > 0) {
                mat = world_mat.mul(pivot_mats[sm.bone_index]);
            } else if (sm.is_turret and turret_rel_yaw != 0) {
                const trot = math.Mat4.fromQuatTranslation(math.Quat.fromAxisAngle(math.Vec3.unit_z, turret_rel_yaw), math.Vec3.zero);
                mat = world_mat.mul(trot);
            }
            const hc_blend: f32 = if (sm.is_house_color) 0.92 else 0.14;
            const mat_flat: *const [16]f32 = @ptrCast(&mat.cols);
            metal3d_draw_mesh(
                self.renderer,
                sm.mesh_id,
                sm.tex_id,
                mat_flat,
                false,
                house_rgb[0],
                house_rgb[1],
                house_rgb[2],
                hc_blend,
                flash_rgb[0],
                flash_rgb[1],
                flash_rgb[2],
                flash_blend,
            );
        }
    }
};

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}
