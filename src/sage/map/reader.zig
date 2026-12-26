// EA SAGE Binary .map Parser ("CkMp" + EAR RefPack decompression)
// Parses real C&C Generals: Zero Hour maps directly from .big archives:
//   - HeightMapData (elevations, playable border bounds, world Z = elev * 0.625, cell = 10.0)
//   - BlendTileData (tile indices, secondary blends, texture class names -> Terrain.ini)
//   - GlobalLighting (sun direction, diffuse & ambient RGB)
//   - ObjectsList (placed structures, props, supply docks, oil derricks, bridges, and Player_N_Start waypoints)
//   - PolygonTriggers (water planes, rivers, camera/script polygons)

const std = @import("std");
const math = @import("../math.zig");
const refpack = @import("../vfs/refpack.zig");

pub const CELL_SIZE: f32 = 10.0;
pub const HEIGHT_SCALE: f32 = 0.625;

pub const Error = error{
    InvalidMagic,
    TruncatedData,
    OutOfMemory,
};

pub const TextureClass = struct {
    first_tile: u32,
    num_tiles: u32,
    width: u32,
    name: []const u8,
};

pub const MapObject = struct {
    template_name: []const u8,
    pos: math.Vec3,
    angle: f32,
    road_options: u32,
    waypoint_name: []const u8 = "",
    owner: []const u8 = "",
    initial_health_pct: i32 = 100,
    is_waypoint: bool = false,
};

pub const WaterPolygon = struct {
    name: []const u8,
    is_river: bool,
    points: []math.Vec3,
};

pub const MapLight = struct {
    ambient: math.Vec3 = .{ .x = 0.42, .y = 0.40, .z = 0.38 },
    diffuse: math.Vec3 = .{ .x = 0.95, .y = 0.90, .z = 0.80 },
    direction: math.Vec3 = .{ .x = -0.45, .y = -0.55, .z = -0.70 },
};

pub const MapData = struct {
    arena: std.heap.ArenaAllocator,
    width: u32 = 0,
    height: u32 = 0,
    border_size: u32 = 0,
    /// Raw 0..255 height values (`width * height`, row-major Y*width + X).
    elevations: []u8 = &.{},
    /// Primary terrain tile index (`tile >> 4` = class tile offset).
    tiles: []u16 = &.{},
    /// Blend tile index (1-based).
    blends: []u16 = &.{},
    texture_classes: []TextureClass = &.{},
    objects: []MapObject = &.{},
    start_positions: [8]?math.Vec3 = @splat(null),
    start_count: u8 = 0,
    water_polygons: []WaterPolygon = &.{},
    lighting: MapLight = .{},
    chunk_count: usize = 0,

    pub fn deinit(self: *MapData) void {
        self.arena.deinit();
    }

    pub fn worldWidth(self: *const MapData) f32 {
        return @as(f32, @floatFromInt(self.width)) * CELL_SIZE;
    }

    pub fn worldHeight(self: *const MapData) f32 {
        return @as(f32, @floatFromInt(self.height)) * CELL_SIZE;
    }

    /// Bilinear terrain height lookup in SAGE world coordinates.
    pub fn sampleHeight(self: *const MapData, wx: f32, wy: f32) f32 {
        if (self.width < 2 or self.height < 2 or self.elevations.len < self.width * self.height) return 0;
        const fx = std.math.clamp(wx / CELL_SIZE, 0.0, @as(f32, @floatFromInt(self.width - 1)) - 0.001);
        const fy = std.math.clamp(wy / CELL_SIZE, 0.0, @as(f32, @floatFromInt(self.height - 1)) - 0.001);
        const x0: usize = @intFromFloat(@floor(fx));
        const y0: usize = @intFromFloat(@floor(fy));
        const tx = fx - @as(f32, @floatFromInt(x0));
        const ty = fy - @as(f32, @floatFromInt(y0));
        const w: usize = self.width;

        const h00 = @as(f32, @floatFromInt(self.elevations[y0 * w + x0])) * HEIGHT_SCALE;
        const h10 = @as(f32, @floatFromInt(self.elevations[y0 * w + x0 + 1])) * HEIGHT_SCALE;
        const h01 = @as(f32, @floatFromInt(self.elevations[(y0 + 1) * w + x0])) * HEIGHT_SCALE;
        const h11 = @as(f32, @floatFromInt(self.elevations[(y0 + 1) * w + x0 + 1])) * HEIGHT_SCALE;

        const hx0 = h00 + (h10 - h00) * tx;
        const hx1 = h01 + (h11 - h01) * tx;
        return hx0 + (hx1 - hx0) * ty;
    }

    /// Surface normal at grid cell (x, y) via central differences.
    pub fn cellNormal(self: *const MapData, x: u32, y: u32) math.Vec3 {
        if (self.width < 3 or self.height < 3) return math.Vec3.unit_z;
        const w: usize = self.width;
        const xm: usize = if (x > 0) x - 1 else 0;
        const xp: usize = @min(@as(usize, x) + 1, w - 1);
        const ym: usize = if (y > 0) y - 1 else 0;
        const yp: usize = @min(@as(usize, y) + 1, @as(usize, self.height) - 1);
        const hl = @as(f32, @floatFromInt(self.elevations[@as(usize, y) * w + xm])) * HEIGHT_SCALE;
        const hr = @as(f32, @floatFromInt(self.elevations[@as(usize, y) * w + xp])) * HEIGHT_SCALE;
        const hd = @as(f32, @floatFromInt(self.elevations[ym * w + @as(usize, x)])) * HEIGHT_SCALE;
        const hu = @as(f32, @floatFromInt(self.elevations[yp * w + @as(usize, x)])) * HEIGHT_SCALE;
        return (math.Vec3{
            .x = hl - hr,
            .y = hd - hu,
            .z = 2.0 * CELL_SIZE,
        }).normalize();
    }

    /// Maps a cell's raw `tiles[idx]` u16 into its texture_classes index (0 if unknown).
    pub fn textureClassIndexForTile(self: *const MapData, raw_tile: u16) u16 {
        const base = @as(u32, raw_tile) >> 2;
        for (self.texture_classes, 0..) |tc, idx| {
            if (base >= tc.first_tile and base < tc.first_tile + tc.num_tiles) {
                return @intCast(idx);
            }
        }
        return 0;
    }
};

const Cursor = struct {
    buf: []const u8,
    pos: usize = 0,

    fn rem(self: *const Cursor) usize {
        return self.buf.len - self.pos;
    }
    fn readU8(self: *Cursor) !u8 {
        if (self.pos + 1 > self.buf.len) return Error.TruncatedData;
        const v = self.buf[self.pos];
        self.pos += 1;
        return v;
    }
    fn readU16(self: *Cursor) !u16 {
        if (self.pos + 2 > self.buf.len) return Error.TruncatedData;
        const v = std.mem.readInt(u16, self.buf[self.pos..][0..2], .little);
        self.pos += 2;
        return v;
    }
    fn readI32(self: *Cursor) !i32 {
        if (self.pos + 4 > self.buf.len) return Error.TruncatedData;
        const v = std.mem.readInt(i32, self.buf[self.pos..][0..4], .little);
        self.pos += 4;
        return v;
    }
    fn readU32(self: *Cursor) !u32 {
        if (self.pos + 4 > self.buf.len) return Error.TruncatedData;
        const v = std.mem.readInt(u32, self.buf[self.pos..][0..4], .little);
        self.pos += 4;
        return v;
    }
    fn readF32(self: *Cursor) !f32 {
        const bits = try self.readU32();
        return @bitCast(bits);
    }
    fn readBytes(self: *Cursor, n: usize) ![]const u8 {
        if (self.pos + n > self.buf.len) return Error.TruncatedData;
        const s = self.buf[self.pos .. self.pos + n];
        self.pos += n;
        return s;
    }
    fn readAsciiU16(self: *Cursor) ![]const u8 {
        const len = try self.readU16();
        return self.readBytes(len);
    }
    fn readAsciiU8(self: *Cursor) ![]const u8 {
        const len = try self.readU8();
        return self.readBytes(len);
    }
};

pub fn parse(backing: std.mem.Allocator, raw_bytes: []const u8) !MapData {
    var map = MapData{ .arena = std.heap.ArenaAllocator.init(backing) };
    errdefer map.deinit();
    const alloc = map.arena.allocator();

    // Decompress EAR/RefPack if compressed
    const data: []const u8 = if (refpack.isEarCompressed(raw_bytes))
        try refpack.decompressEar(alloc, raw_bytes)
    else
        raw_bytes;

    if (data.len < 8 or !std.mem.eql(u8, data[0..4], "CkMp")) return Error.InvalidMagic;

    var cur = Cursor{ .buf = data, .pos = 4 };

    // 1. Read Chunk String Table
    const str_count = try cur.readU32();
    var id_to_name: std.AutoHashMapUnmanaged(u32, []const u8) = .empty;
    for (0..str_count) |_| {
        const name = try cur.readAsciiU8();
        const id = try cur.readU32();
        try id_to_name.put(alloc, id, try alloc.dupe(u8, name));
    }

    var objects_list: std.ArrayListUnmanaged(MapObject) = .empty;
    var water_list: std.ArrayListUnmanaged(WaterPolygon) = .empty;

    // 2. Walk Top-Level Chunks
    while (cur.rem() >= 10) {
        const chunk_id = try cur.readU32();
        const chunk_ver = try cur.readU16();
        const chunk_size = try cur.readU32();
        const payload = cur.readBytes(chunk_size) catch break;
        map.chunk_count += 1;

        const cname = id_to_name.get(chunk_id) orelse continue;

        if (std.mem.eql(u8, cname, "HeightMapData")) {
            parseHeightMap(alloc, &map, payload, chunk_ver) catch {};
        } else if (std.mem.eql(u8, cname, "BlendTileData")) {
            parseBlendTileData(alloc, &map, payload, chunk_ver) catch {};
        } else if (std.mem.eql(u8, cname, "GlobalLighting")) {
            parseGlobalLighting(&map, payload) catch {};
        } else if (std.mem.eql(u8, cname, "ObjectsList")) {
            parseObjectsList(alloc, &id_to_name, &map, &objects_list, payload) catch {};
        } else if (std.mem.eql(u8, cname, "PolygonTriggers")) {
            parsePolygonTriggers(alloc, &water_list, payload, chunk_ver) catch {};
        }
    }

    map.objects = try objects_list.toOwnedSlice(alloc);
    map.water_polygons = try water_list.toOwnedSlice(alloc);
    return map;
}

fn parseHeightMap(alloc: std.mem.Allocator, map: *MapData, payload: []const u8, version: u16) !void {
    var c = Cursor{ .buf = payload };
    const w = try c.readI32();
    const h = try c.readI32();
    const border = try c.readI32();
    if (w <= 0 or h <= 0 or w > 4096 or h > 4096) return;

    if (version >= 3) {
        const border_count = try c.readI32();
        if (border_count > 0 and border_count < 64) {
            for (0..@intCast(border_count)) |_| {
                _ = try c.readI32();
                _ = try c.readI32();
            }
        }
    }

    const data_size = try c.readI32();
    const expected: usize = @intCast(w * h);
    if (data_size <= 0 or @as(usize, @intCast(data_size)) < expected) return;

    const raw_elev = try c.readBytes(expected);
    map.width = @intCast(w);
    map.height = @intCast(h);
    map.border_size = if (border >= 0) @intCast(border) else 0;
    map.elevations = try alloc.dupe(u8, raw_elev);
}

fn parseBlendTileData(alloc: std.mem.Allocator, map: *MapData, payload: []const u8, version: u16) !void {
    var c = Cursor{ .buf = payload };
    const num_tiles_i = try c.readI32();
    if (num_tiles_i <= 0 or num_tiles_i > 16_777_216) return;
    const n: usize = @intCast(num_tiles_i);

    const tiles = try alloc.alloc(u16, n);
    for (0..n) |i| tiles[i] = try c.readU16();
    map.tiles = tiles;

    const blends = try alloc.alloc(u16, n);
    for (0..n) |i| blends[i] = try c.readU16();
    map.blends = blends;

    if (version >= 6) {
        _ = try c.readBytes(n * 2); // extra_blends
    }
    if (version >= 5) {
        _ = try c.readBytes(n * 2); // cliff_info
    }

    // Impassable bitmap (v7/v8 stores 1 bit-packed row-aligned bitmap: ((w + 7) / 8) * h bytes)
    const w: usize = if (map.width > 0) map.width else 1;
    const h: usize = if (map.height > 0) map.height else 1;
    const row_bytes = (w + 7) / 8;
    const bitmask_size = row_bytes * h;

    if (version >= 7) {
        if (c.rem() >= bitmask_size) _ = try c.readBytes(bitmask_size);
    } else if (version >= 2) {
        if (c.rem() >= n) _ = try c.readBytes(n);
    }

    // Read texture class table safely if cursor aligns
    if (c.rem() < 16) return;
    _ = try c.readI32(); // num_bitmap_tiles
    _ = try c.readI32(); // num_blended_tiles
    if (version >= 5) _ = try c.readI32(); // num_cliff_info
    const num_classes_i = try c.readI32();
    if (num_classes_i <= 0 or num_classes_i > 256) return;

    var classes: std.ArrayListUnmanaged(TextureClass) = .empty;
    for (0..@intCast(num_classes_i)) |_| {
        if (c.rem() < 18) break;
        const first_tile = try c.readU32();
        const num_t = try c.readU32();
        const tw = try c.readU32();
        _ = try c.readU32(); // legacy
        const name = c.readAsciiU16() catch break;
        try classes.append(alloc, .{
            .first_tile = first_tile,
            .num_tiles = num_t,
            .width = tw,
            .name = try alloc.dupe(u8, name),
        });
    }
    map.texture_classes = try classes.toOwnedSlice(alloc);
}

fn parseGlobalLighting(map: *MapData, payload: []const u8) !void {
    var c = Cursor{ .buf = payload };
    const tod = try c.readI32(); // 1=Morning, 2=Afternoon, 3=Evening, 4=Night
    const idx: usize = if (tod >= 1 and tod <= 4) @intCast(tod - 1) else 1;
    // Each lighting set has ambient(3), diffuse(3), lightPos(3) = 9 floats = 36 bytes (times 3 lights = 108 bytes in ZH)
    const set_stride: usize = 36 * 3;
    const base = idx * set_stride;
    if (base + 36 > payload.len) {
        if (payload.len >= 40) {
            c.pos = 4;
            map.lighting.ambient = .{ .x = try c.readF32(), .y = try c.readF32(), .z = try c.readF32() };
            map.lighting.diffuse = .{ .x = try c.readF32(), .y = try c.readF32(), .z = try c.readF32() };
            const lpos = math.Vec3{ .x = try c.readF32(), .y = try c.readF32(), .z = try c.readF32() };
            if (lpos.len() > 0.01) map.lighting.direction = lpos.normalize();
        }
        return;
    }
    c.pos = 4 + base;
    map.lighting.ambient = .{ .x = try c.readF32(), .y = try c.readF32(), .z = try c.readF32() };
    map.lighting.diffuse = .{ .x = try c.readF32(), .y = try c.readF32(), .z = try c.readF32() };
    const lpos = math.Vec3{ .x = try c.readF32(), .y = try c.readF32(), .z = try c.readF32() };
    if (lpos.len() > 0.01) map.lighting.direction = lpos.normalize();
}

fn parseObjectsList(
    alloc: std.mem.Allocator,
    id_to_name: *const std.AutoHashMapUnmanaged(u32, []const u8),
    map: *MapData,
    out: *std.ArrayListUnmanaged(MapObject),
    payload: []const u8,
) !void {
    var c = Cursor{ .buf = payload };
    while (c.rem() >= 10) {
        const cid = try c.readU32();
        _ = try c.readU16(); // version
        const csize = try c.readU32();
        const sub = c.readBytes(csize) catch break;

        const cname = id_to_name.get(cid) orelse continue;
        if (!std.mem.eql(u8, cname, "Object")) continue;

        var oc = Cursor{ .buf = sub };
        const px = oc.readF32() catch continue;
        const py = oc.readF32() catch continue;
        const pz = oc.readF32() catch continue;
        const angle = oc.readF32() catch continue;
        const road_opts = oc.readU32() catch continue;
        const tname = oc.readAsciiU16() catch continue;

        var obj = MapObject{
            .template_name = try alloc.dupe(u8, tname),
            .pos = .{ .x = px, .y = py, .z = pz },
            .angle = angle,
            .road_options = road_opts,
            .is_waypoint = std.mem.indexOf(u8, tname, "Waypoint") != null,
        };

        // Parse attached SAGE Dict
        if (oc.rem() >= 2) {
            const pair_count = oc.readU16() catch 0;
            for (0..pair_count) |_| {
                const kt = oc.readU32() catch break;
                const key_id = kt >> 8;
                const val_type = kt & 0xFF;
                const key_name = id_to_name.get(key_id) orelse "";

                switch (val_type) {
                    0 => { _ = oc.readU8() catch break; },
                    1 => {
                        const iv = oc.readI32() catch break;
                        if (std.mem.eql(u8, key_name, "objectInitialHealth")) obj.initial_health_pct = iv;
                    },
                    2 => { _ = oc.readF32() catch break; },
                    3 => {
                        const sv = oc.readAsciiU16() catch break;
                        if (std.mem.eql(u8, key_name, "waypointName")) {
                            obj.waypoint_name = try alloc.dupe(u8, sv);
                            if (std.mem.startsWith(u8, sv, "Player_") and std.mem.endsWith(u8, sv, "_Start")) {
                                const mid = sv["Player_".len .. sv.len - "_Start".len];
                                if (std.fmt.parseInt(usize, mid, 10)) |slot| {
                                    if (slot >= 1 and slot <= 8) {
                                        if (map.start_positions[slot - 1] == null) map.start_count += 1;
                                        map.start_positions[slot - 1] = obj.pos;
                                    }
                                } else |_| {}
                            }
                        } else if (std.mem.eql(u8, key_name, "originalOwner")) {
                            obj.owner = try alloc.dupe(u8, sv);
                        }
                    },
                    4 => {
                        const ulen = oc.readU16() catch break;
                        _ = oc.readBytes(@as(usize, ulen) * 2) catch break;
                    },
                    else => break,
                }
            }
        }

        try out.append(alloc, obj);
    }
}

fn parsePolygonTriggers(
    alloc: std.mem.Allocator,
    out: *std.ArrayListUnmanaged(WaterPolygon),
    payload: []const u8,
    version: u16,
) !void {
    var c = Cursor{ .buf = payload };
    const count = try c.readI32();
    if (count <= 0 or count > 4096) return;

    for (0..@intCast(count)) |_| {
        const name = c.readAsciiU16() catch break;
        _ = c.readI32() catch break; // trigger id
        const is_water = (c.readU8() catch break) != 0;
        var is_river = false;
        if (version >= 3) {
            is_river = (c.readU8() catch break) != 0;
            _ = c.readI32() catch break; // river_start
        }
        const npts = c.readI32() catch break;
        if (npts < 0 or npts > 10000) break;

        const pts = try alloc.alloc(math.Vec3, @intCast(npts));
        for (0..@intCast(npts)) |pi| {
            const x = c.readI32() catch break;
            const y = c.readI32() catch break;
            const z = c.readI32() catch break;
            pts[pi] = .{
                .x = @floatFromInt(x),
                .y = @floatFromInt(y),
                .z = @floatFromInt(z),
            };
        }

        if (is_water) {
            try out.append(alloc, .{
                .name = try alloc.dupe(u8, name),
                .is_river = is_river,
                .points = pts,
            });
        }
    }
}

test "MapData bilinear height sampling interpolates smoothly" {
    var map = MapData{
        .arena = std.heap.ArenaAllocator.init(std.testing.allocator),
        .width = 2,
        .height = 2,
    };
    defer map.deinit();
    const elev = try map.arena.allocator().dupe(u8, &[_]u8{ 0, 16, 16, 32 });
    map.elevations = elev;
    try std.testing.expectApproxEqAbs(@as(f32, 10.0), map.sampleHeight(5.0, 5.0), 1e-4);
}
