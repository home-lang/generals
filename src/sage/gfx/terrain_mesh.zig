// 3D Heightmap Terrain Mesh Builder (grouped by real BlendTileData texture classes!)
// Converts EA .map HeightMapData + BlendTileData into Metal-ready indexed vertex buffers
// so each terrain texture class (Sand, Cliff, Dirt, Grass, Asphalt, Snow) renders with its real .tga/.dds tile!

const std = @import("std");
const math = @import("../math.zig");
const map_mod = @import("../map/reader.zig");
const w3d = @import("w3d.zig");

pub const TerrainBatch = struct {
    texture_class_name: []const u8,
    vertices: []w3d.MeshVertex,
    indices: []u32,
};

pub const TerrainGeometry = struct {
    arena: std.heap.ArenaAllocator,
    batches: []TerrainBatch = &.{},

    pub fn deinit(self: *TerrainGeometry) void {
        self.arena.deinit();
    }
};

/// Builds batched 3D heightmap geometry grouped by texture class (up to `max_classes`, default 48).
pub fn buildTerrainMesh(backing: std.mem.Allocator, map: *const map_mod.MapData) !TerrainGeometry {
    var geom = TerrainGeometry{ .arena = std.heap.ArenaAllocator.init(backing) };
    errdefer geom.deinit();
    const alloc = geom.arena.allocator();

    if (map.width < 2 or map.height < 2 or map.elevations.len < map.width * map.height) {
        return geom;
    }

    const num_classes: usize = @max(1, @min(map.texture_classes.len, 64));
    const vlists = try alloc.alloc(std.ArrayListUnmanaged(w3d.MeshVertex), num_classes);
    const ilists = try alloc.alloc(std.ArrayListUnmanaged(u32), num_classes);
    for (0..num_classes) |i| {
        vlists[i] = .empty;
        ilists[i] = .empty;
    }

    const w: usize = map.width;
    const h: usize = map.height;
    const has_tiles = map.tiles.len >= w * h and map.texture_classes.len > 0;
    const uv_scale: f32 = 0.25; // 4 cells per tile repeat (authentic SAGE terrain scale)

    var y: usize = 0;
    while (y + 1 < h) : (y += 1) {
        var x: usize = 0;
        while (x + 1 < w) : (x += 1) {
            const idx00 = y * w + x;
            const idx10 = y * w + (x + 1);
            const idx01 = (y + 1) * w + x;
            const idx11 = (y + 1) * w + (x + 1);

            const cls: usize = if (has_tiles)
                @min(@as(usize, map.textureClassIndexForTile(map.tiles[idx00])), num_classes - 1)
            else
                0;

            const x0 = @as(f32, @floatFromInt(x)) * map_mod.CELL_SIZE;
            const x1 = @as(f32, @floatFromInt(x + 1)) * map_mod.CELL_SIZE;
            const y0 = @as(f32, @floatFromInt(y)) * map_mod.CELL_SIZE;
            const y1 = @as(f32, @floatFromInt(y + 1)) * map_mod.CELL_SIZE;

            const z00 = @as(f32, @floatFromInt(map.elevations[idx00])) * map_mod.HEIGHT_SCALE;
            const z10 = @as(f32, @floatFromInt(map.elevations[idx10])) * map_mod.HEIGHT_SCALE;
            const z01 = @as(f32, @floatFromInt(map.elevations[idx01])) * map_mod.HEIGHT_SCALE;
            const z11 = @as(f32, @floatFromInt(map.elevations[idx11])) * map_mod.HEIGHT_SCALE;

            const n00 = map.cellNormal(@intCast(x), @intCast(y));
            const n10 = map.cellNormal(@intCast(x + 1), @intCast(y));
            const n01 = map.cellNormal(@intCast(x), @intCast(y + 1));
            const n11 = map.cellNormal(@intCast(x + 1), @intCast(y + 1));

            const tu0 = @as(f32, @floatFromInt(x)) * uv_scale;
            const tu1 = @as(f32, @floatFromInt(x + 1)) * uv_scale;
            const tv0 = @as(f32, @floatFromInt(y)) * uv_scale;
            const tv1 = @as(f32, @floatFromInt(y + 1)) * uv_scale;

            const base_v: u32 = @intCast(vlists[cls].items.len);
            try vlists[cls].appendSlice(alloc, &.{
                .{ .pos = .{ x0, y0, z00 }, .normal = .{ n00.x, n00.y, n00.z }, .uv = .{ tu0, tv0 }, .bone_index = 0 },
                .{ .pos = .{ x1, y0, z10 }, .normal = .{ n10.x, n10.y, n10.z }, .uv = .{ tu1, tv0 }, .bone_index = 0 },
                .{ .pos = .{ x0, y1, z01 }, .normal = .{ n01.x, n01.y, n01.z }, .uv = .{ tu0, tv1 }, .bone_index = 0 },
                .{ .pos = .{ x1, y1, z11 }, .normal = .{ n11.x, n11.y, n11.z }, .uv = .{ tu1, tv1 }, .bone_index = 0 },
            });
            try ilists[cls].appendSlice(alloc, &.{
                base_v + 0, base_v + 1, base_v + 2,
                base_v + 1, base_v + 3, base_v + 2,
            });
        }
    }

    var batches: std.ArrayListUnmanaged(TerrainBatch) = .empty;
    for (0..num_classes) |i| {
        if (ilists[i].items.len == 0) continue;
        const cname = if (i < map.texture_classes.len) map.texture_classes[i].name else "DefaultTerrain";
        try batches.append(alloc, .{
            .texture_class_name = cname,
            .vertices = try vlists[i].toOwnedSlice(alloc),
            .indices = try ilists[i].toOwnedSlice(alloc),
        });
    }
    geom.batches = try batches.toOwnedSlice(alloc);
    return geom;
}
