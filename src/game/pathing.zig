// Zero-allocation 2D Grid A* Pathfinder with Line-of-Sight String Pulling
const std = @import("std");
const types = @import("types.zig");
const maps = @import("maps.zig");
const buildings = @import("buildings.zig");

pub const NAV_CELL_SIZE: f32 = 40.0;
pub const NAV_COLS: usize = 50; // 50 * 40 = 2000
pub const NAV_ROWS: usize = 35; // 35 * 40 = 1400
pub const NAV_CELLS: usize = NAV_COLS * NAV_ROWS;
pub const MAX_WAYPOINTS: usize = 16;

const HeapNode = struct {
    cell: u16,
    f: f32,
};

pub const NavGrid = struct {
    blocked: [NAV_CELLS]bool,

    pub fn init() NavGrid {
        return .{ .blocked = @splat(false) };
    }

    pub fn buildFromMap(map_type: types.MapType) NavGrid {
        var grid = NavGrid.init();
        const pad: f32 = 10.0;
        for (0..NAV_ROWS) |r| {
            const cy = (@as(f32, @floatFromInt(r)) + 0.5) * NAV_CELL_SIZE;
            for (0..NAV_COLS) |c| {
                const cx = (@as(f32, @floatFromInt(c)) + 0.5) * NAV_CELL_SIZE;
                if (maps.overlapsMapObstacle(map_type, cx - pad, cy - pad, pad * 2.0, pad * 2.0, 0.0)) {
                    grid.blocked[r * NAV_COLS + c] = true;
                }
            }
        }
        return grid;
    }

    pub fn buildFromMapAndBuildings(map_type: types.MapType, building_manager: *const buildings.BuildingManager) NavGrid {
        var grid = buildFromMap(map_type);
        const bpad: f32 = 4.0;
        for (building_manager.buildings[0..building_manager.count]) |b| {
            if (!b.is_alive) continue;
            const c0 = worldToCol(@max(0.0, b.x - bpad));
            const c1 = worldToCol(@min(types.WORLD_WIDTH - 1.0, b.x + b.width + bpad));
            const r0 = worldToRow(@max(0.0, b.y - bpad));
            const r1 = worldToRow(@min(types.WORLD_HEIGHT - 1.0, b.y + b.height + bpad));
            var r = r0;
            while (r <= r1) : (r += 1) {
                const cy = (@as(f32, @floatFromInt(r)) + 0.5) * NAV_CELL_SIZE;
                var c = c0;
                while (c <= c1) : (c += 1) {
                    const cx = (@as(f32, @floatFromInt(c)) + 0.5) * NAV_CELL_SIZE;
                    if (cx >= b.x - bpad and cx <= b.x + b.width + bpad and
                        cy >= b.y - bpad and cy <= b.y + b.height + bpad)
                    {
                        grid.blocked[r * NAV_COLS + c] = true;
                    }
                }
            }
        }
        return grid;
    }

    inline fn worldToCol(x: f32) usize {
        const clamped = std.math.clamp(x, 0.0, types.WORLD_WIDTH - 1.0);
        return @min(NAV_COLS - 1, @as(usize, @intFromFloat(clamped / NAV_CELL_SIZE)));
    }

    inline fn worldToRow(y: f32) usize {
        const clamped = std.math.clamp(y, 0.0, types.WORLD_HEIGHT - 1.0);
        return @min(NAV_ROWS - 1, @as(usize, @intFromFloat(clamped / NAV_CELL_SIZE)));
    }

    inline fn cellCenter(col: usize, row: usize) [2]f32 {
        return .{
            (@as(f32, @floatFromInt(col)) + 0.5) * NAV_CELL_SIZE,
            (@as(f32, @floatFromInt(row)) + 0.5) * NAV_CELL_SIZE,
        };
    }

    pub fn hasLineOfSight(self: *const NavGrid, x1: f32, y1: f32, x2: f32, y2: f32) bool {
        const dx = x2 - x1;
        const dy = y2 - y1;
        const dist = @sqrt(dx * dx + dy * dy);
        if (dist < 1.0) return true;
        const steps: usize = @max(1, @as(usize, @intFromFloat(@ceil(dist / 16.0))));
        const inv = 1.0 / @as(f32, @floatFromInt(steps));
        var i: usize = 1;
        while (i < steps) : (i += 1) {
            const t = @as(f32, @floatFromInt(i)) * inv;
            const px = x1 + dx * t;
            const py = y1 + dy * t;
            const col = worldToCol(px);
            const row = worldToRow(py);
            if (self.blocked[row * NAV_COLS + col]) return false;
        }
        return true;
    }

    fn findNearestOpen(self: *const NavGrid, col: usize, row: usize) usize {
        const idx0 = row * NAV_COLS + col;
        if (!self.blocked[idx0]) return idx0;
        var radius: i32 = 1;
        while (radius <= 6) : (radius += 1) {
            var dy: i32 = -radius;
            while (dy <= radius) : (dy += 1) {
                var dx: i32 = -radius;
                while (dx <= radius) : (dx += 1) {
                    const nc = @as(i32, @intCast(col)) + dx;
                    const nr = @as(i32, @intCast(row)) + dy;
                    if (nc < 0 or nr < 0 or nc >= NAV_COLS or nr >= NAV_ROWS) continue;
                    const idx = @as(usize, @intCast(nr)) * NAV_COLS + @as(usize, @intCast(nc));
                    if (!self.blocked[idx]) return idx;
                }
            }
        }
        return idx0;
    }

    /// Computes a smoothed waypoint path (up to MAX_WAYPOINTS). Always returns >= 1 waypoint.
    pub fn findPath(
        self: *const NavGrid,
        start_x: f32,
        start_y: f32,
        goal_x: f32,
        goal_y: f32,
        out_waypoints: *[MAX_WAYPOINTS][2]f32,
    ) u8 {
        const gx = std.math.clamp(goal_x, 20.0, types.WORLD_WIDTH - 20.0);
        const gy = std.math.clamp(goal_y, 20.0, types.WORLD_HEIGHT - 20.0);

        // Fast path: straight line is unobstructed!
        if (self.hasLineOfSight(start_x, start_y, gx, gy)) {
            out_waypoints[0] = .{ gx, gy };
            return 1;
        }

        const start_cell: u16 = @intCast(self.findNearestOpen(worldToCol(start_x), worldToRow(start_y)));
        const goal_cell: u16 = @intCast(self.findNearestOpen(worldToCol(gx), worldToRow(gy)));

        if (start_cell == goal_cell) {
            out_waypoints[0] = .{ gx, gy };
            return 1;
        }

        var g_score: [NAV_CELLS]f32 = @splat(1e9);
        var came_from: [NAV_CELLS]u16 = @splat(0xFFFF);
        var closed: [NAV_CELLS]bool = @splat(false);

        var heap: [NAV_CELLS]HeapNode = undefined;
        var heap_len: usize = 0;

        const goal_c = goal_cell % NAV_COLS;
        const goal_r = goal_cell / NAV_COLS;

        g_score[start_cell] = 0.0;
        heapPush(&heap, &heap_len, .{ .cell = start_cell, .f = octileHeuristic(start_cell % NAV_COLS, start_cell / NAV_COLS, goal_c, goal_r) });

        const dirs = [_][2]i32{
            .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 },
            .{ 1, 1 }, .{ 1, -1 }, .{ -1, 1 }, .{ -1, -1 },
        };

        var found = false;
        while (heap_len > 0) {
            const cur = heapPop(&heap, &heap_len);
            if (cur.cell == goal_cell) {
                found = true;
                break;
            }
            if (closed[cur.cell]) continue;
            closed[cur.cell] = true;

            const cc: i32 = @intCast(cur.cell % NAV_COLS);
            const cr: i32 = @intCast(cur.cell / NAV_COLS);

            for (dirs) |d| {
                const nc = cc + d[0];
                const nr = cr + d[1];
                if (nc < 0 or nr < 0 or nc >= NAV_COLS or nr >= NAV_ROWS) continue;
                const n_idx: usize = @as(usize, @intCast(nr)) * NAV_COLS + @as(usize, @intCast(nc));
                if (closed[n_idx] or self.blocked[n_idx]) continue;

                // Prevent diagonal corner cutting through obstacles
                const is_diag = d[0] != 0 and d[1] != 0;
                if (is_diag) {
                    const adj1 = @as(usize, @intCast(cr)) * NAV_COLS + @as(usize, @intCast(nc));
                    const adj2 = @as(usize, @intCast(nr)) * NAV_COLS + @as(usize, @intCast(cc));
                    if (self.blocked[adj1] or self.blocked[adj2]) continue;
                }

                const step_cost: f32 = if (is_diag) 1.4142135 else 1.0;
                const tentative_g = g_score[cur.cell] + step_cost;
                if (tentative_g < g_score[n_idx]) {
                    came_from[n_idx] = cur.cell;
                    g_score[n_idx] = tentative_g;
                    const h = octileHeuristic(@intCast(nc), @intCast(nr), goal_c, goal_r);
                    heapPush(&heap, &heap_len, .{ .cell = @intCast(n_idx), .f = tentative_g + h });
                }
            }
        }

        if (!found) {
            out_waypoints[0] = .{ gx, gy };
            return 1;
        }

        // Reconstruct raw path (reversed)
        var raw: [256][2]f32 = undefined;
        var raw_len: usize = 0;
        var curr: u16 = goal_cell;
        while (curr != start_cell and curr != 0xFFFF and raw_len < raw.len) {
            raw[raw_len] = cellCenter(curr % NAV_COLS, curr / NAV_COLS);
            raw_len += 1;
            curr = came_from[curr];
        }
        // Reverse into forward order
        var fwd: [256][2]f32 = undefined;
        for (0..raw_len) |i| {
            fwd[i] = raw[raw_len - 1 - i];
        }
        if (raw_len > 0) {
            fwd[raw_len - 1] = .{ gx, gy };
        }

        // Greedy line-of-sight string pulling to produce sleek minimal waypoints
        var out_len: u8 = 0;
        var anchor_x = start_x;
        var anchor_y = start_y;
        var idx: usize = 0;
        while (idx < raw_len and out_len < MAX_WAYPOINTS - 1) {
            var furthest = idx;
            var probe = raw_len;
            while (probe > idx) {
                probe -= 1;
                if (self.hasLineOfSight(anchor_x, anchor_y, fwd[probe][0], fwd[probe][1])) {
                    furthest = probe;
                    break;
                }
            }
            out_waypoints[out_len] = fwd[furthest];
            out_len += 1;
            anchor_x = fwd[furthest][0];
            anchor_y = fwd[furthest][1];
            idx = furthest + 1;
        }

        if (out_len == 0 or (out_waypoints[out_len - 1][0] != gx or out_waypoints[out_len - 1][1] != gy)) {
            if (out_len < MAX_WAYPOINTS) {
                out_waypoints[out_len] = .{ gx, gy };
                out_len += 1;
            } else {
                out_waypoints[MAX_WAYPOINTS - 1] = .{ gx, gy };
            }
        }
        return out_len;
    }
};

fn octileHeuristic(c1: usize, r1: usize, c2: usize, r2: usize) f32 {
    const dx: f32 = @floatFromInt(if (c1 > c2) c1 - c2 else c2 - c1);
    const dy: f32 = @floatFromInt(if (r1 > r2) r1 - r2 else r2 - r1);
    return @max(dx, dy) + 0.4142135 * @min(dx, dy);
}

fn heapPush(heap: *[NAV_CELLS]HeapNode, len: *usize, node: HeapNode) void {
    if (len.* >= NAV_CELLS) return;
    var i = len.*;
    heap[i] = node;
    len.* += 1;
    while (i > 0) {
        const parent = (i - 1) / 2;
        if (heap[parent].f <= heap[i].f) break;
        const tmp = heap[parent];
        heap[parent] = heap[i];
        heap[i] = tmp;
        i = parent;
    }
}

fn heapPop(heap: *[NAV_CELLS]HeapNode, len: *usize) HeapNode {
    const top = heap[0];
    len.* -= 1;
    if (len.* == 0) return top;
    heap[0] = heap[len.*];
    var i: usize = 0;
    while (true) {
        const left = i * 2 + 1;
        const right = i * 2 + 2;
        var smallest = i;
        if (left < len.* and heap[left].f < heap[smallest].f) smallest = left;
        if (right < len.* and heap[right].f < heap[smallest].f) smallest = right;
        if (smallest == i) break;
        const tmp = heap[i];
        heap[i] = heap[smallest];
        heap[smallest] = tmp;
        i = smallest;
    }
    return top;
}

test "A* pathfinder routes cleanly across Twin Rivers bridges around deep water" {
    const grid = NavGrid.buildFromMap(.TwinRivers);
    var waypoints: [MAX_WAYPOINTS][2]f32 = undefined;
    // Left bank (300, 480) to right bank (1500, 480) — blocked directly by river!
    try std.testing.expect(!grid.hasLineOfSight(300, 480, 1500, 480));
    const count = grid.findPath(300, 480, 1500, 480, &waypoints);
    try std.testing.expect(count >= 2);
    // Final waypoint reaches exact destination
    try std.testing.expectApproxEqAbs(@as(f32, 1500.0), waypoints[count - 1][0], 0.1);
    // Every segment of the returned path must have clear line of sight (no water crossing!)
    var px: f32 = 300;
    var py: f32 = 480;
    for (0..count) |i| {
        try std.testing.expect(grid.hasLineOfSight(px, py, waypoints[i][0], waypoints[i][1]));
        px = waypoints[i][0];
        py = waypoints[i][1];
    }
}

test "A* pathfinder routes cleanly around live player and AI buildings" {
    var bm = buildings.BuildingManager.init();
    _ = bm.addBuilding(buildings.Building.create(500, 440, .WarFactory, .USA));
    _ = bm.addBuilding(buildings.Building.create(500, 520, .WarFactory, .USA));
    _ = bm.addBuilding(buildings.Building.create(500, 600, .WarFactory, .USA));

    const grid = NavGrid.buildFromMapAndBuildings(.DesertFury, &bm);
    try std.testing.expect(!grid.hasLineOfSight(380, 560, 720, 560));

    var waypoints: [MAX_WAYPOINTS][2]f32 = undefined;
    const count = grid.findPath(380, 560, 720, 560, &waypoints);
    try std.testing.expect(count >= 2);
    var px: f32 = 380;
    var py: f32 = 560;
    for (0..count) |i| {
        try std.testing.expect(grid.hasLineOfSight(px, py, waypoints[i][0], waypoints[i][1]));
        px = waypoints[i][0];
        py = waypoints[i][1];
    }
}

test "A* pathfinder routes cleanly around Alpine Pass mountain ridges" {
    const grid = NavGrid.buildFromMap(.AlpinePass);
    var waypoints: [MAX_WAYPOINTS][2]f32 = undefined;
    // Direct path from (520, 380) to (900, 380) crosses the NW mountain ridge!
    try std.testing.expect(!grid.hasLineOfSight(520, 380, 900, 380));
    const count = grid.findPath(520, 380, 900, 380, &waypoints);
    try std.testing.expect(count >= 2);
    var px: f32 = 520;
    var py: f32 = 380;
    for (0..count) |i| {
        try std.testing.expect(grid.hasLineOfSight(px, py, waypoints[i][0], waypoints[i][1]));
        px = waypoints[i][0];
        py = waypoints[i][1];
    }
}
