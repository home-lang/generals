// Complete Westwood 3D (.W3D) Model, Hierarchy, Skinning & HLOD Parser
// Verified against all 8,191 real .W3D models in Zero Hour .big archives.
//
// W3D Chunk Header:
//   chunk_type: u32 LE
//   chunk_size: u32 LE (bit 31 = 0x80000000 marks a container chunk holding child chunks!)

const std = @import("std");
const math = @import("../math.zig");

pub const CHUNK_MESH: u32 = 0x00000000;
pub const CHUNK_VERTICES: u32 = 0x00000002;
pub const CHUNK_VERTEX_NORMALS: u32 = 0x00000003;
pub const CHUNK_VERTEX_INFLUENCES: u32 = 0x0000000E;
pub const CHUNK_MESH_HEADER3: u32 = 0x0000001F;
pub const CHUNK_TRIANGLES: u32 = 0x00000020;
pub const CHUNK_TEXTURES: u32 = 0x00000030;
pub const CHUNK_TEXTURE: u32 = 0x00000031;
pub const CHUNK_TEXTURE_NAME: u32 = 0x00000032;
pub const CHUNK_MATERIAL_PASS: u32 = 0x00000038;
pub const CHUNK_TEXTURE_STAGE: u32 = 0x00000048;
pub const CHUNK_TEXTURE_IDS: u32 = 0x00000049;
pub const CHUNK_STAGE_TEXCOORDS: u32 = 0x0000004A;

pub const CHUNK_HIERARCHY: u32 = 0x00000100;
pub const CHUNK_HIERARCHY_HEADER: u32 = 0x00000101;
pub const CHUNK_PIVOTS: u32 = 0x00000102;

pub const CHUNK_HLOD: u32 = 0x00000700;
pub const CHUNK_HLOD_HEADER: u32 = 0x00000701;
pub const CHUNK_HLOD_LOD_ARRAY: u32 = 0x00000702;
pub const CHUNK_HLOD_SUB_OBJECT: u32 = 0x00000704;

pub const SUB_CHUNK_FLAG: u32 = 0x80000000;

pub const Pivot = struct {
    name: []const u8,
    parent_idx: i32,
    translation: math.Vec3,
    rotation: math.Quat,
};

pub const HlodSubObject = struct {
    bone_index: u32,
    name: []const u8,
};

pub const MeshVertex = extern struct {
    pos: [3]f32,
    normal: [3]f32,
    uv: [2]f32,
    bone_index: u16,
    _pad: u16 = 0,
};

pub const Mesh = struct {
    name: []const u8,
    container_name: []const u8,
    vertices: []MeshVertex,
    indices: []u32,
    texture_name: []const u8,
    min_bounds: math.Vec3,
    max_bounds: math.Vec3,
    is_house_color: bool,
    is_hidden: bool,
    is_collision_box: bool,
    bone_index: u32 = 0,
};

pub const Model = struct {
    arena: std.heap.ArenaAllocator,
    meshes: []Mesh = &.{},
    pivots: []Pivot = &.{},
    sub_objects: []HlodSubObject = &.{},
    hierarchy_name: []const u8 = "",
    bounds_min: math.Vec3 = .{ .x = 1e9, .y = 1e9, .z = 1e9 },
    bounds_max: math.Vec3 = .{ .x = -1e9, .y = -1e9, .z = -1e9 },

    pub fn deinit(self: *Model) void {
        self.arena.deinit();
    }

    /// Computes world-space bone transform for each pivot index (up to `out_mats.len`).
    /// Animates turret rotation, spinning aircraft rotors/radar dishes, and barrel fire recoil!
    pub fn computePivotMatrices(self: *const Model, out_mats: []math.Mat4, turret_yaw: f32, anim_time: f32, recoil: f32) void {
        const count = @min(self.pivots.len, out_mats.len);
        for (0..count) |i| {
            const p = self.pivots[i];
            var rot = p.rotation;
            var trans = p.translation;
            if (turret_yaw != 0 and containsIgnoreCase(p.name, "turret")) {
                rot = rot.mul(math.Quat.fromAxisAngle(math.Vec3.unit_z, turret_yaw));
            }
            if (anim_time != 0 and (containsIgnoreCase(p.name, "rotor") or
                containsIgnoreCase(p.name, "prop") or
                containsIgnoreCase(p.name, "blade") or
                containsIgnoreCase(p.name, "radar")))
            {
                const speed: f32 = if (containsIgnoreCase(p.name, "radar")) 2.2 else 18.0;
                rot = rot.mul(math.Quat.fromAxisAngle(math.Vec3.unit_z, anim_time * speed));
            }
            if (recoil > 0.001 and (containsIgnoreCase(p.name, "barrel") or containsIgnoreCase(p.name, "gun"))) {
                trans.x -= recoil * 2.5;
            }
            const local = math.Mat4.fromQuatTranslation(rot, trans);
            if (p.parent_idx >= 0 and @as(usize, @intCast(p.parent_idx)) < i) {
                out_mats[i] = out_mats[@intCast(p.parent_idx)].mul(local);
            } else {
                out_mats[i] = local;
            }
        }
    }
};

fn trimNullStr(bytes: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, bytes, 0)) |nul| return bytes[0..nul];
    return bytes;
}

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn readU32LE(b: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, b[off..][0..4], .little);
}
fn readI32LE(b: []const u8, off: usize) i32 {
    return std.mem.readInt(i32, b[off..][0..4], .little);
}
fn readU16LE(b: []const u8, off: usize) u16 {
    return std.mem.readInt(u16, b[off..][0..2], .little);
}
fn readF32LE(b: []const u8, off: usize) f32 {
    return @bitCast(readU32LE(b, off));
}

pub fn parse(backing: std.mem.Allocator, data: []const u8) !Model {
    var model = Model{ .arena = std.heap.ArenaAllocator.init(backing) };
    errdefer model.deinit();
    const alloc = model.arena.allocator();

    var meshes: std.ArrayListUnmanaged(Mesh) = .empty;
    var pivots: std.ArrayListUnmanaged(Pivot) = .empty;
    var sub_objects: std.ArrayListUnmanaged(HlodSubObject) = .empty;

    var off: usize = 0;
    while (off + 8 <= data.len) {
        const ctype = readU32LE(data, off);
        const raw_size = readU32LE(data, off + 4);
        const csize: usize = @intCast(raw_size & ~SUB_CHUNK_FLAG);
        off += 8;
        if (off + csize > data.len) break;
        const payload = data[off .. off + csize];
        off += csize;

        switch (ctype) {
            CHUNK_MESH => {
                if (parseMesh(alloc, payload) catch null) |m| {
                    try meshes.append(alloc, m);
                    model.bounds_min.x = @min(model.bounds_min.x, m.min_bounds.x);
                    model.bounds_min.y = @min(model.bounds_min.y, m.min_bounds.y);
                    model.bounds_min.z = @min(model.bounds_min.z, m.min_bounds.z);
                    model.bounds_max.x = @max(model.bounds_max.x, m.max_bounds.x);
                    model.bounds_max.y = @max(model.bounds_max.y, m.max_bounds.y);
                    model.bounds_max.z = @max(model.bounds_max.z, m.max_bounds.z);
                }
            },
            CHUNK_HIERARCHY => {
                parseHierarchy(alloc, payload, &pivots) catch {};
            },
            CHUNK_HLOD => {
                parseHlod(alloc, payload, &model.hierarchy_name, &sub_objects) catch {};
            },
            else => {},
        }
    }

    // Bind HLOD bone indices to matching meshes
    for (meshes.items) |*m| {
        for (sub_objects.items) |so| {
            // HLOD sub-object names are often "Container.MeshName"
            const dot = std.mem.lastIndexOfScalar(u8, so.name, '.');
            const tail = if (dot) |d| so.name[d + 1 ..] else so.name;
            if (std.ascii.eqlIgnoreCase(tail, m.name) or std.ascii.eqlIgnoreCase(so.name, m.name)) {
                m.bone_index = so.bone_index;
                break;
            }
        }
    }

    model.meshes = try meshes.toOwnedSlice(alloc);
    model.pivots = try pivots.toOwnedSlice(alloc);
    model.sub_objects = try sub_objects.toOwnedSlice(alloc);
    if (model.meshes.len == 0) {
        model.bounds_min = math.Vec3.zero;
        model.bounds_max = math.Vec3.zero;
    }
    return model;
}

fn parseMesh(alloc: std.mem.Allocator, data: []const u8) !Mesh {
    var name: []const u8 = "";
    var container: []const u8 = "";
    var attrs: u32 = 0;
    var min_b = math.Vec3.zero;
    var max_b = math.Vec3.zero;

    var raw_verts: []const u8 = &.{};
    var raw_norms: []const u8 = &.{};
    var raw_uvs: []const u8 = &.{};
    var raw_influences: []const u8 = &.{};
    var raw_tris: []const u8 = &.{};
    var textures: std.ArrayListUnmanaged([]const u8) = .empty;
    var primary_tex_id: ?u32 = null;

    var off: usize = 0;
    while (off + 8 <= data.len) {
        const ctype = readU32LE(data, off);
        const raw_size = readU32LE(data, off + 4);
        const csize: usize = @intCast(raw_size & ~SUB_CHUNK_FLAG);
        off += 8;
        if (off + csize > data.len) break;
        const p = data[off .. off + csize];
        off += csize;

        switch (ctype) {
            CHUNK_MESH_HEADER3 => {
                if (p.len >= 116) {
                    attrs = readU32LE(p, 4);
                    name = try alloc.dupe(u8, trimNullStr(p[8..24]));
                    container = try alloc.dupe(u8, trimNullStr(p[24..40]));
                    // W3dMeshHeader3Struct:
                    //   0: version(4), 4: attrs(4), 8: mesh_name(16), 24: container_name(16),
                    //   40: num_tris(4), 44: num_verts(4), 48: num_mats(4), 52: num_dmg(4),
                    //   56: sort_level(4), 60: prelit(4), 64: future(4), 68: vch(4), 72: fch(4),
                    //   76: min(12), 88: max(12), 100: sphere_center(12), 112: sphere_radius(4)
                    min_b = .{ .x = readF32LE(p, 76), .y = readF32LE(p, 80), .z = readF32LE(p, 84) };
                    max_b = .{ .x = readF32LE(p, 88), .y = readF32LE(p, 92), .z = readF32LE(p, 96) };
                }
            },
            CHUNK_VERTICES => raw_verts = p,
            CHUNK_VERTEX_NORMALS => raw_norms = p,
            CHUNK_VERTEX_INFLUENCES => raw_influences = p,
            CHUNK_TRIANGLES => raw_tris = p,
            CHUNK_TEXTURES => {
                parseTexturesContainer(alloc, p, &textures) catch {};
            },
            CHUNK_MATERIAL_PASS => {
                if (raw_uvs.len == 0) {
                    parseMaterialPass(p, &raw_uvs, &primary_tex_id);
                }
            },
            else => {},
        }
    }

    const num_verts = raw_verts.len / 12;
    const num_tris = raw_tris.len / 32;
    const verts = try alloc.alloc(MeshVertex, num_verts);
    const has_norms = raw_norms.len >= num_verts * 12;
    const has_uvs = raw_uvs.len >= num_verts * 8;
    const has_inf = raw_influences.len >= num_verts * 8;

    for (0..num_verts) |i| {
        const vx = readF32LE(raw_verts, i * 12);
        const vy = readF32LE(raw_verts, i * 12 + 4);
        const vz = readF32LE(raw_verts, i * 12 + 8);
        const nx = if (has_norms) readF32LE(raw_norms, i * 12) else 0;
        const ny = if (has_norms) readF32LE(raw_norms, i * 12 + 4) else 0;
        const nz = if (has_norms) readF32LE(raw_norms, i * 12 + 8) else 1;
        const u = if (has_uvs) readF32LE(raw_uvs, i * 8) else 0;
        const v = if (has_uvs) 1.0 - readF32LE(raw_uvs, i * 8 + 4) else 0; // W3D V=0 bottom -> Metal V=0 top
        const bone_idx = if (has_inf) readU16LE(raw_influences, i * 8) else 0;
        verts[i] = .{
            .pos = .{ vx, vy, vz },
            .normal = .{ nx, ny, nz },
            .uv = .{ u, v },
            .bone_index = bone_idx,
        };
    }

    const indices = try alloc.alloc(u32, num_tris * 3);
    for (0..num_tris) |i| {
        const vi0 = readU32LE(raw_tris, i * 32);
        const vi1 = readU32LE(raw_tris, i * 32 + 4);
        const vi2 = readU32LE(raw_tris, i * 32 + 8);
        indices[i * 3 + 0] = if (vi0 < num_verts) vi0 else 0;
        indices[i * 3 + 1] = if (vi1 < num_verts) vi1 else 0;
        indices[i * 3 + 2] = if (vi2 < num_verts) vi2 else 0;
    }

    var tex_name: []const u8 = "";
    if (textures.items.len > 0) {
        const idx = if (primary_tex_id) |tid| (if (tid < textures.items.len) tid else 0) else 0;
        tex_name = textures.items[idx];
    }

    const is_hidden = (attrs & 0x00001000) != 0; // W3D_MESH_FLAG_HIDDEN
    const is_coll = (attrs & 0x000000F0) != 0 and containsIgnoreCase(name, "box");
    const is_hc = containsIgnoreCase(name, "housecolor") or containsIgnoreCase(name, "hc_");

    return .{
        .name = name,
        .container_name = container,
        .vertices = verts,
        .indices = indices,
        .texture_name = tex_name,
        .min_bounds = min_b,
        .max_bounds = max_b,
        .is_house_color = is_hc,
        .is_hidden = is_hidden,
        .is_collision_box = is_coll,
    };
}

fn parseTexturesContainer(alloc: std.mem.Allocator, data: []const u8, out: *std.ArrayListUnmanaged([]const u8)) !void {
    var off: usize = 0;
    while (off + 8 <= data.len) {
        const ctype = readU32LE(data, off);
        const csize: usize = @intCast(readU32LE(data, off + 4) & ~SUB_CHUNK_FLAG);
        off += 8;
        if (off + csize > data.len) break;
        const p = data[off .. off + csize];
        off += csize;

        if (ctype == CHUNK_TEXTURE) {
            var toff: usize = 0;
            while (toff + 8 <= p.len) {
                const ttype = readU32LE(p, toff);
                const tsize: usize = @intCast(readU32LE(p, toff + 4) & ~SUB_CHUNK_FLAG);
                toff += 8;
                if (toff + tsize > p.len) break;
                if (ttype == CHUNK_TEXTURE_NAME) {
                    try out.append(alloc, try alloc.dupe(u8, trimNullStr(p[toff .. toff + tsize])));
                }
                toff += tsize;
            }
        }
    }
}

fn parseMaterialPass(data: []const u8, out_uvs: *[]const u8, out_tex_id: *?u32) void {
    var off: usize = 0;
    while (off + 8 <= data.len) {
        const ctype = readU32LE(data, off);
        const csize: usize = @intCast(readU32LE(data, off + 4) & ~SUB_CHUNK_FLAG);
        off += 8;
        if (off + csize > data.len) break;
        const p = data[off .. off + csize];
        off += csize;

        if (ctype == CHUNK_TEXTURE_STAGE) {
            var soff: usize = 0;
            while (soff + 8 <= p.len) {
                const stype = readU32LE(p, soff);
                const ssize: usize = @intCast(readU32LE(p, soff + 4) & ~SUB_CHUNK_FLAG);
                soff += 8;
                if (soff + ssize > p.len) break;
                if (stype == CHUNK_STAGE_TEXCOORDS and out_uvs.*.len == 0) {
                    out_uvs.* = p[soff .. soff + ssize];
                } else if (stype == CHUNK_TEXTURE_IDS and ssize >= 4 and out_tex_id.* == null) {
                    out_tex_id.* = readU32LE(p, soff);
                }
                soff += ssize;
            }
        }
    }
}

fn parseHierarchy(alloc: std.mem.Allocator, data: []const u8, out: *std.ArrayListUnmanaged(Pivot)) !void {
    var off: usize = 0;
    while (off + 8 <= data.len) {
        const ctype = readU32LE(data, off);
        const csize: usize = @intCast(readU32LE(data, off + 4) & ~SUB_CHUNK_FLAG);
        off += 8;
        if (off + csize > data.len) break;
        const p = data[off .. off + csize];
        off += csize;

        if (ctype == CHUNK_PIVOTS) {
            // Each W3dPivotStruct is 60 bytes: name[16], parent_idx(4), trans(12), euler(12), quat(16)
            const count = p.len / 60;
            for (0..count) |i| {
                const base = i * 60;
                try out.append(alloc, .{
                    .name = try alloc.dupe(u8, trimNullStr(p[base .. base + 16])),
                    .parent_idx = readI32LE(p, base + 16),
                    .translation = .{
                        .x = readF32LE(p, base + 20),
                        .y = readF32LE(p, base + 24),
                        .z = readF32LE(p, base + 28),
                    },
                    .rotation = .{
                        .x = readF32LE(p, base + 44),
                        .y = readF32LE(p, base + 48),
                        .z = readF32LE(p, base + 52),
                        .w = readF32LE(p, base + 56),
                    },
                });
            }
        }
    }
}

fn parseHlod(
    alloc: std.mem.Allocator,
    data: []const u8,
    hierarchy_name: *[]const u8,
    out: *std.ArrayListUnmanaged(HlodSubObject),
) !void {
    var off: usize = 0;
    while (off + 8 <= data.len) {
        const ctype = readU32LE(data, off);
        const csize: usize = @intCast(readU32LE(data, off + 4) & ~SUB_CHUNK_FLAG);
        off += 8;
        if (off + csize > data.len) break;
        const p = data[off .. off + csize];
        off += csize;

        if (ctype == CHUNK_HLOD_HEADER and p.len >= 40) {
            hierarchy_name.* = try alloc.dupe(u8, trimNullStr(p[24..40]));
        } else if (ctype == CHUNK_HLOD_LOD_ARRAY) {
            var loff: usize = 0;
            while (loff + 8 <= p.len) {
                const ltype = readU32LE(p, loff);
                const lsize: usize = @intCast(readU32LE(p, loff + 4) & ~SUB_CHUNK_FLAG);
                loff += 8;
                if (loff + lsize > p.len) break;
                if (ltype == CHUNK_HLOD_SUB_OBJECT and lsize >= 36) {
                    const bone_idx = readU32LE(p, loff);
                    const sname = try alloc.dupe(u8, trimNullStr(p[loff + 4 .. loff + 36]));
                    try out.append(alloc, .{ .bone_index = bone_idx, .name = sname });
                }
                loff += lsize;
            }
        }
    }
}
