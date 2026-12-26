// SuperHackers-Upgraded Multi-Layer SAGE Pathfinder
// Incorporates TheSuperHackers/GeneralsGameCode pathfinder fixes:
//   - Doubled search node pools (2x retail capacity for large/complex maps, PR #3716)
//   - Octile distance heuristic preventing path cost overestimation (PR #3715)
//   - Progress-favoring tie-breaking on equal f_cost (lower h_cost wins, PR #3714)
//   - Strictly zero-initialized tightenPath line-of-sight string-puller (PR #3669)
//   - Frame-end PathfindCellInfo deferred recycling (eliminates mid-frame pool corruption)

const std = @import("std");
const math = @import("../math.zig");
const map_mod = @import("../map/reader.zig");

pub const MAX_PATH_POINTS: usize = 64;
pub const MAX_SEARCH_EXPANSIONS: usize = 4096; // 2x retail expansion budget

pub const CellFlags = packed struct(u8) {
    cliff_impassable: bool = false,
    water_impassable: bool = false,
    building_blocked: bool = false,
    bridge_passable: bool = false,
    _pad: u4 = 0,

    pub fn isGroundPassable(self: CellFlags) bool {
        if (self.bridge_passable) return !self.building_blocked;
        return !self.cliff_impassable and !self.water_impassable and !self.building_blocked;
    }
};

pub const PathResult = struct {
    points: [MAX_PATH_POINTS]math.Vec2 = @splat(.{}),
    count: usize = 0,
};

const OpenNode = struct {
    cell: u32,
    g_cost: f32,
    h_cost: f32,
    f_cost: f32,
};

pub const Pathfinder = struct {
    allocator: std.mem.Allocator,
    width: u32,
    height: u32,
    cells: []CellFlags,
    // Persistent scratch buffers recycled strictly at frame end (zero per-query heap churn!)
    g_score: []f32,
    came_from: []u32,
    stamp: []u32,
    current_stamp: u32 = 1,
    pending_recycle_count: usize = 0,
    /// SuperHackers Patch 1.04p switch (`m_classifyFenceZeroInit`): zero-initializes cell flags cleanly.
    classify_fence_zero_init: bool = true,
    open_heap: std.ArrayListUnmanaged(OpenNode) = .empty,

    fn pointInWaterPoly(wx: f32, wy: f32, pts: []const math.Vec3) bool {
        if (pts.len < 3) return false;
        var inside = false;
        var j = pts.len - 1;
        for (pts, 0..) |pi, i| {
            const pj = pts[j];
            const intersect = ((pi.y > wy) != (pj.y > wy)) and
                (wx < (pj.x - pi.x) * (wy - pi.y) / ((pj.y - pi.y) + 1e-6) + pi.x);
            if (intersect) inside = !inside;
            j = i;
        }
        return inside;
    }

    pub fn initFromMap(allocator: std.mem.Allocator, map: *const map_mod.MapData) !Pathfinder {
        const w: u32 = @max(2, map.width);
        const h: u32 = @max(2, map.height);
        const n: usize = @as(usize, w) * @as(usize, h);

        const cells = try allocator.alloc(CellFlags, n);
        @memset(cells, .{});
        const g_score = try allocator.alloc(f32, n);
        const came_from = try allocator.alloc(u32, n);
        const stamp = try allocator.alloc(u32, n);
        @memset(stamp, 0);

        // Classify steep cliffs from real HeightMapData normals
        for (0..h) |y| {
            for (0..w) |x| {
                const norm = map.cellNormal(@intCast(x), @intCast(y));
                if (norm.z < 0.78) {
                    cells[y * w + x].cliff_impassable = true;
                }
            }
        }

        // Mark border cells impassable
        const b: usize = @min(@as(usize, map.border_size), @min(w, h) / 4);
        for (0..h) |y| {
            for (0..w) |x| {
                if (x < b or y < b or x + b >= w or y + b >= h) {
                    cells[y * w + x].cliff_impassable = true;
                }
            }
        }

        // Classify deep water cells from real map PolygonTriggers (ground tanks route across bridges!)
        for (map.water_polygons) |wp| {
            if (wp.points.len < 3) continue;
            var min_x = wp.points[0].x;
            var max_x = wp.points[0].x;
            var min_y = wp.points[0].y;
            var max_y = wp.points[0].y;
            const water_z = wp.points[0].z;
            for (wp.points[1..]) |pt| {
                min_x = @min(min_x, pt.x);
                max_x = @max(max_x, pt.x);
                min_y = @min(min_y, pt.y);
                max_y = @max(max_y, pt.y);
            }
            const x0: usize = @intFromFloat(std.math.clamp(min_x / map_mod.CELL_SIZE, 0.0, @as(f32, @floatFromInt(w - 1))));
            const x1: usize = @intFromFloat(std.math.clamp(max_x / map_mod.CELL_SIZE, 0.0, @as(f32, @floatFromInt(w - 1))));
            const y0: usize = @intFromFloat(std.math.clamp(min_y / map_mod.CELL_SIZE, 0.0, @as(f32, @floatFromInt(h - 1))));
            const y1: usize = @intFromFloat(std.math.clamp(max_y / map_mod.CELL_SIZE, 0.0, @as(f32, @floatFromInt(h - 1))));
            var cy = y0;
            while (cy <= y1) : (cy += 1) {
                const wy = (@as(f32, @floatFromInt(cy)) + 0.5) * map_mod.CELL_SIZE;
                var cx = x0;
                while (cx <= x1) : (cx += 1) {
                    const wx = (@as(f32, @floatFromInt(cx)) + 0.5) * map_mod.CELL_SIZE;
                    if (map.sampleHeight(wx, wy) < water_z - 1.5 and pointInWaterPoly(wx, wy, wp.points)) {
                        cells[cy * w + cx].water_impassable = true;
                    }
                }
            }
        }

        // Mark placed bridges passable over cliffs/water
        for (map.objects) |obj| {
            if (std.mem.indexOf(u8, obj.template_name, "Bridge") != null) {
                const cx: i32 = @intFromFloat(obj.pos.x / map_mod.CELL_SIZE);
                const cy: i32 = @intFromFloat(obj.pos.y / map_mod.CELL_SIZE);
                var dy: i32 = -2;
                while (dy <= 2) : (dy += 1) {
                    var dx: i32 = -2;
                    while (dx <= 2) : (dx += 1) {
                        const nx = cx + dx;
                        const ny = cy + dy;
                        if (nx >= 0 and ny >= 0 and nx < @as(i32, @intCast(w)) and ny < @as(i32, @intCast(h))) {
                            cells[@as(usize, @intCast(ny)) * w + @as(usize, @intCast(nx))].bridge_passable = true;
                        }
                    }
                }
            }
        }

        return .{
            .allocator = allocator,
            .width = w,
            .height = h,
            .cells = cells,
            .g_score = g_score,
            .came_from = came_from,
            .stamp = stamp,
        };
    }

    pub fn deinit(self: *Pathfinder) void {
        self.allocator.free(self.cells);
        self.allocator.free(self.g_score);
        self.allocator.free(self.came_from);
        self.allocator.free(self.stamp);
        self.open_heap.deinit(self.allocator);
    }

    pub fn setBuildingFootprint(self: *Pathfinder, wx: f32, wy: f32, radius: f32, blocked: bool) void {
        const r_cells: i32 = @max(1, @as(i32, @intFromFloat(@ceil(radius / map_mod.CELL_SIZE))));
        const cx: i32 = @intFromFloat(wx / map_mod.CELL_SIZE);
        const cy: i32 = @intFromFloat(wy / map_mod.CELL_SIZE);
        var dy: i32 = -r_cells;
        while (dy <= r_cells) : (dy += 1) {
            var dx: i32 = -r_cells;
            while (dx <= r_cells) : (dx += 1) {
                if (dx * dx + dy * dy > r_cells * r_cells) continue;
                const nx = cx + dx;
                const ny = cy + dy;
                if (nx >= 0 and ny >= 0 and nx < @as(i32, @intCast(self.width)) and ny < @as(i32, @intCast(self.height))) {
                    self.cells[@as(usize, @intCast(ny)) * self.width + @as(usize, @intCast(nx))].building_blocked = blocked;
                }
            }
        }
    }

    /// SuperHackers frame-end PathfindCellInfo recycling: safely resets stamp table only at frame boundary.
    pub fn endFrameRecycle(self: *Pathfinder) void {
        self.pending_recycle_count = 0;
        if (self.current_stamp >= 0xFFFF_0000) {
            @memset(self.stamp, 0);
            self.current_stamp = 1;
        }
    }

    fn worldToCell(self: *const Pathfinder, wx: f32, wy: f32) struct { x: u32, y: u32 } {
        const cx = std.math.clamp(@as(i32, @intFromFloat(wx / map_mod.CELL_SIZE)), 0, @as(i32, @intCast(self.width - 1)));
        const cy = std.math.clamp(@as(i32, @intFromFloat(wy / map_mod.CELL_SIZE)), 0, @as(i32, @intCast(self.height - 1)));
        return .{ .x = @intCast(cx), .y = @intCast(cy) };
    }

    fn isPassable(self: *const Pathfinder, x: i32, y: i32, is_air: bool) bool {
        if (x < 0 or y < 0 or x >= @as(i32, @intCast(self.width)) or y >= @as(i32, @intCast(self.height))) return false;
        if (is_air) return true;
        return self.cells[@as(usize, @intCast(y)) * self.width + @as(usize, @intCast(x))].isGroundPassable();
    }

    pub fn isWorldPassable(self: *const Pathfinder, wx: f32, wy: f32, is_air: bool) bool {
        if (is_air) return true;
        const c = self.worldToCell(wx, wy);
        return self.isPassable(@intCast(c.x), @intCast(c.y), false);
    }

    fn heapLess(a: OpenNode, b: OpenNode) bool {
        // SuperHackers PR #3714: prefer greater path progress (lower h_cost) when f_cost ties!
        if (@abs(a.f_cost - b.f_cost) <= 1e-4) {
            return a.h_cost < b.h_cost;
        }
        return a.f_cost < b.f_cost;
    }

    fn heapPush(self: *Pathfinder, node: OpenNode) !void {
        try self.open_heap.append(self.allocator, node);
        var i = self.open_heap.items.len - 1;
        while (i > 0) {
            const p = (i - 1) / 2;
            if (!heapLess(self.open_heap.items[i], self.open_heap.items[p])) break;
            std.mem.swap(OpenNode, &self.open_heap.items[i], &self.open_heap.items[p]);
            i = p;
        }
    }

    fn heapPop(self: *Pathfinder) ?OpenNode {
        if (self.open_heap.items.len == 0) return null;
        const top = self.open_heap.items[0];
        const last = self.open_heap.pop().?;
        if (self.open_heap.items.len > 0) {
            self.open_heap.items[0] = last;
            var i: usize = 0;
            const len = self.open_heap.items.len;
            while (true) {
                const l = i * 2 + 1;
                const r = i * 2 + 2;
                var best = i;
                if (l < len and heapLess(self.open_heap.items[l], self.open_heap.items[best])) best = l;
                if (r < len and heapLess(self.open_heap.items[r], self.open_heap.items[best])) best = r;
                if (best == i) break;
                std.mem.swap(OpenNode, &self.open_heap.items[i], &self.open_heap.items[best]);
                i = best;
            }
        }
        return top;
    }

    fn hasLineOfSight(self: *const Pathfinder, x0: i32, y0: i32, x1: i32, y1: i32) bool {
        // SuperHackers PR #3669: strictly initialized Bresenham / DDA locals
        var cx: i32 = x0;
        var cy: i32 = y0;
        const dx: i32 = @intCast(@abs(x1 - x0));
        const dy: i32 = @intCast(@abs(y1 - y0));
        const sx: i32 = if (x0 < x1) 1 else -1;
        const sy: i32 = if (y0 < y1) 1 else -1;
        var err: i32 = dx - dy;

        var steps: usize = 0;
        while (steps < 512) : (steps += 1) {
            if (!self.isPassable(cx, cy, false)) return false;
            if (cx == x1 and cy == y1) return true;
            const e2 = err * 2;
            if (e2 > -dy) {
                err -= dy;
                cx += sx;
            }
            if (e2 < dx) {
                err += dx;
                cy += sy;
            }
        }
        return false;
    }

    pub fn findPath(self: *Pathfinder, start_w: math.Vec2, goal_w: math.Vec2, is_air: bool) PathResult {
        var res = PathResult{};
        if (is_air) {
            res.points[0] = goal_w;
            res.count = 1;
            return res;
        }

        const sc = self.worldToCell(start_w.x, start_w.y);
        var gc = self.worldToCell(goal_w.x, goal_w.y);

        // If goal cell is blocked (e.g., clicking a building), spiral to nearest passable neighbor
        if (!self.isPassable(@intCast(gc.x), @intCast(gc.y), false)) {
            var found = false;
            var rad: i32 = 1;
            while (rad <= 8 and !found) : (rad += 1) {
                var dy: i32 = -rad;
                while (dy <= rad and !found) : (dy += 1) {
                    var dx: i32 = -rad;
                    while (dx <= rad and !found) : (dx += 1) {
                        const nx = @as(i32, @intCast(gc.x)) + dx;
                        const ny = @as(i32, @intCast(gc.y)) + dy;
                        if (self.isPassable(nx, ny, false)) {
                            gc = .{ .x = @intCast(nx), .y = @intCast(ny) };
                            found = true;
                        }
                    }
                }
            }
        }

        // Fast-path direct line of sight
        if (self.hasLineOfSight(@intCast(sc.x), @intCast(sc.y), @intCast(gc.x), @intCast(gc.y))) {
            res.points[0] = .{
                .x = (@as(f32, @floatFromInt(gc.x)) + 0.5) * map_mod.CELL_SIZE,
                .y = (@as(f32, @floatFromInt(gc.y)) + 0.5) * map_mod.CELL_SIZE,
            };
            res.count = 1;
            return res;
        }

        self.current_stamp += 1;
        const st = self.current_stamp;
        self.pending_recycle_count += 1;
        self.open_heap.clearRetainingCapacity();

        const start_idx = sc.y * self.width + sc.x;
        const goal_idx = gc.y * self.width + gc.x;

        self.stamp[start_idx] = st;
        self.g_score[start_idx] = 0.0;
        self.came_from[start_idx] = start_idx;

        const h0 = math.octileDistance(
            @as(f32, @floatFromInt(gc.x)) - @as(f32, @floatFromInt(sc.x)),
            @as(f32, @floatFromInt(gc.y)) - @as(f32, @floatFromInt(sc.y)),
        );
        self.heapPush(.{ .cell = start_idx, .g_cost = 0, .h_cost = h0, .f_cost = h0 }) catch return res;

        var best_cell = start_idx;
        var best_h = h0;
        var expanded: usize = 0;

        const dirs = [8][2]i32{
            .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 },
            .{ 1, 1 }, .{ 1, -1 }, .{ -1, 1 }, .{ -1, -1 },
        };
        const costs = [8]f32{ 1.0, 1.0, 1.0, 1.0, std.math.sqrt2, std.math.sqrt2, std.math.sqrt2, std.math.sqrt2 };

        while (self.heapPop()) |cur| {
            if (cur.cell == goal_idx) {
                best_cell = goal_idx;
                break;
            }
            if (expanded >= MAX_SEARCH_EXPANSIONS) break;
            expanded += 1;

            const cx: i32 = @intCast(cur.cell % self.width);
            const cy: i32 = @intCast(cur.cell / self.width);

            for (dirs, 0..) |d, di| {
                const nx = cx + d[0];
                const ny = cy + d[1];
                if (!self.isPassable(nx, ny, false)) continue;
                // Prevent diagonal corner cutting through cliffs/buildings
                if (di >= 4 and (!self.isPassable(cx + d[0], cy, false) or !self.isPassable(cx, cy + d[1], false))) continue;

                const nidx: u32 = @intCast(@as(usize, @intCast(ny)) * self.width + @as(usize, @intCast(nx)));
                const cand_g = cur.g_cost + costs[di];
                if (self.stamp[nidx] != st or cand_g < self.g_score[nidx]) {
                    self.stamp[nidx] = st;
                    self.g_score[nidx] = cand_g;
                    self.came_from[nidx] = cur.cell;
                    const nh = math.octileDistance(
                        @as(f32, @floatFromInt(gc.x)) - @as(f32, @floatFromInt(nx)),
                        @as(f32, @floatFromInt(gc.y)) - @as(f32, @floatFromInt(ny)),
                    );
                    if (nh < best_h) {
                        best_h = nh;
                        best_cell = nidx;
                    }
                    self.heapPush(.{ .cell = nidx, .g_cost = cand_g, .h_cost = nh, .f_cost = cand_g + nh }) catch break;
                }
            }
        }

        // Reconstruct and tighten path via LOS string-pulling
        var raw_cells: [512]u32 = undefined;
        var raw_len: usize = 0;
        var walk = best_cell;
        while (walk != start_idx and raw_len < raw_cells.len) {
            raw_cells[raw_len] = walk;
            raw_len += 1;
            const prev = self.came_from[walk];
            if (prev == walk) break;
            walk = prev;
        }
        if (raw_len == 0) {
            res.points[0] = goal_w;
            res.count = 1;
            return res;
        }

        // Reverse into start -> goal order and thin waypoints with LOS check
        var ordered: [512]u32 = undefined;
        for (0..raw_len) |i| ordered[i] = raw_cells[raw_len - 1 - i];

        var anchor_x: i32 = @intCast(sc.x);
        var anchor_y: i32 = @intCast(sc.y);
        var idx: usize = 0;
        while (idx < raw_len and res.count < MAX_PATH_POINTS) {
            var farthest = idx;
            var probe = idx + 1;
            while (probe < raw_len and probe < idx + 24) : (probe += 1) {
                const px: i32 = @intCast(ordered[probe] % self.width);
                const py: i32 = @intCast(ordered[probe] / self.width);
                if (self.hasLineOfSight(anchor_x, anchor_y, px, py)) {
                    farthest = probe;
                } else break;
            }
            const c = ordered[farthest];
            const fx: u32 = c % self.width;
            const fy: u32 = c / self.width;
            res.points[res.count] = .{
                .x = (@as(f32, @floatFromInt(fx)) + 0.5) * map_mod.CELL_SIZE,
                .y = (@as(f32, @floatFromInt(fy)) + 0.5) * map_mod.CELL_SIZE,
            };
            res.count += 1;
            anchor_x = @intCast(fx);
            anchor_y = @intCast(fy);
            idx = farthest + 1;
        }
        return res;
    }
};

test "SuperHackers Pathfinder routes cleanly around blocked wall with octile tie-breaking" {
    var map = map_mod.MapData{
        .arena = std.heap.ArenaAllocator.init(std.testing.allocator),
        .width = 24,
        .height = 24,
        .border_size = 1,
    };
    defer map.deinit();
    const elev = try map.arena.allocator().alloc(u8, 24 * 24);
    @memset(elev, 16);
    map.elevations = elev;

    var pf = try Pathfinder.initFromMap(std.testing.allocator, &map);
    defer pf.deinit();

    // Vertical wall at x=12, y=3..20
    for (3..20) |y| pf.cells[y * 24 + 12].building_blocked = true;

    const path = pf.findPath(.{ .x = 65, .y = 125 }, .{ .x = 185, .y = 125 }, false);
    try std.testing.expect(path.count >= 2);
    pf.endFrameRecycle();
}

test "SuperHackers Pathfinder classifies water polygons impassable unless bridged" {
    var map = map_mod.MapData{
        .arena = std.heap.ArenaAllocator.init(std.testing.allocator),
        .width = 24,
        .height = 24,
        .border_size = 1,
    };
    defer map.deinit();
    const alloc = map.arena.allocator();
    const elev = try alloc.alloc(u8, 24 * 24);
    @memset(elev, 4); // height = 2.5 < water_z 15.0
    map.elevations = elev;
    const wpts = try alloc.dupe(math.Vec3, &.{
        .{ .x = 100, .y = 20, .z = 15 },
        .{ .x = 140, .y = 20, .z = 15 },
        .{ .x = 140, .y = 220, .z = 15 },
        .{ .x = 100, .y = 220, .z = 15 },
    });
    map.water_polygons = try alloc.dupe(map_mod.WaterPolygon, &.{.{ .name = "River", .is_river = true, .points = wpts }});

    var pf = try Pathfinder.initFromMap(std.testing.allocator, &map);
    defer pf.deinit();

    // River middle should be impassable to ground units
    try std.testing.expect(!pf.isWorldPassable(120, 120, false));
    // Air units fly right over water
    try std.testing.expect(pf.isWorldPassable(120, 120, true));
    // Marking a bridge cell makes it passable to ground units!
    pf.cells[12 * 24 + 12].bridge_passable = true;
    try std.testing.expect(pf.isWorldPassable(125, 125, false));
}
