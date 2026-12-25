// Fog of War system
const std = @import("std");
const types = @import("types.zig");

// Map dimensions in tiles covering the full WORLD_WIDTH x WORLD_HEIGHT battlefield
pub const FOG_TILE_SIZE: f32 = 32.0;
pub const FOG_MAP_WIDTH: usize = 63; // 63 * 32 = 2016 >= 2000
pub const FOG_MAP_HEIGHT: usize = 44; // 44 * 32 = 1408 >= 1400

// Fog states
pub const FogState = enum(u8) {
    Unexplored, // Never seen - completely black
    Explored, // Was seen but no current vision - dark/gray
    Visible, // Currently visible - fully lit
};

pub const FogOfWar = struct {
    // Current visibility state
    visibility: [FOG_MAP_HEIGHT][FOG_MAP_WIDTH]FogState,
    // Has ever been explored
    explored: [FOG_MAP_HEIGHT][FOG_MAP_WIDTH]bool,

    pub fn init() FogOfWar {
        var fog = FogOfWar{
            .visibility = undefined,
            .explored = undefined,
        };

        // Initialize all tiles as unexplored
        for (0..FOG_MAP_HEIGHT) |y| {
            for (0..FOG_MAP_WIDTH) |x| {
                fog.visibility[y][x] = .Unexplored;
                fog.explored[y][x] = false;
            }
        }

        return fog;
    }

    // Reset visibility to explored state (called each frame before updating vision)
    pub fn resetVisibility(self: *FogOfWar) void {
        for (0..FOG_MAP_HEIGHT) |y| {
            for (0..FOG_MAP_WIDTH) |x| {
                if (self.visibility[y][x] == .Visible) {
                    self.visibility[y][x] = .Explored;
                }
            }
        }
    }

    // Reveal area around a world point with given vision radius
    pub fn revealArea(self: *FogOfWar, world_x: f32, world_y: f32, vision_radius: f32) void {
        const min_tx: i32 = @max(0, @as(i32, @intFromFloat(@floor((world_x - vision_radius) / FOG_TILE_SIZE))));
        const max_tx: i32 = @min(@as(i32, FOG_MAP_WIDTH - 1), @as(i32, @intFromFloat(@floor((world_x + vision_radius) / FOG_TILE_SIZE))));
        const min_ty: i32 = @max(0, @as(i32, @intFromFloat(@floor((world_y - vision_radius) / FOG_TILE_SIZE))));
        const max_ty: i32 = @min(@as(i32, FOG_MAP_HEIGHT - 1), @as(i32, @intFromFloat(@floor((world_y + vision_radius) / FOG_TILE_SIZE))));
        const radius_sq = vision_radius * vision_radius;

        var ty: i32 = min_ty;
        while (ty <= max_ty) : (ty += 1) {
            const tile_cy = (@as(f32, @floatFromInt(ty)) + 0.5) * FOG_TILE_SIZE;
            const dy = tile_cy - world_y;
            const dy_sq = dy * dy;

            var tx: i32 = min_tx;
            while (tx <= max_tx) : (tx += 1) {
                const tile_cx = (@as(f32, @floatFromInt(tx)) + 0.5) * FOG_TILE_SIZE;
                const dx = tile_cx - world_x;

                if (dx * dx + dy_sq <= radius_sq) {
                    const ux: usize = @intCast(tx);
                    const uy: usize = @intCast(ty);
                    self.visibility[uy][ux] = .Visible;
                    self.explored[uy][ux] = true;
                }
            }
        }
    }

    // Check if a world position is currently visible
    pub fn isVisible(self: *const FogOfWar, world_x: f32, world_y: f32) bool {
        if (world_x < 0 or world_y < 0) return false;
        const tx: usize = @intFromFloat(world_x / FOG_TILE_SIZE);
        const ty: usize = @intFromFloat(world_y / FOG_TILE_SIZE);

        if (tx >= FOG_MAP_WIDTH or ty >= FOG_MAP_HEIGHT) return false;

        return self.visibility[ty][tx] == .Visible;
    }

    // Check if a world position has been explored
    pub fn isExplored(self: *const FogOfWar, world_x: f32, world_y: f32) bool {
        if (world_x < 0 or world_y < 0) return false;
        const tx: usize = @intFromFloat(world_x / FOG_TILE_SIZE);
        const ty: usize = @intFromFloat(world_y / FOG_TILE_SIZE);

        if (tx >= FOG_MAP_WIDTH or ty >= FOG_MAP_HEIGHT) return false;

        return self.explored[ty][tx];
    }

    // Check if any corner or center of a world rectangle has been explored
    pub fn isRectExplored(self: *const FogOfWar, x: f32, y: f32, w: f32, h: f32) bool {
        return self.isExplored(x + w * 0.5, y + h * 0.5) or
            self.isExplored(x, y) or
            self.isExplored(x + w, y) or
            self.isExplored(x, y + h) or
            self.isExplored(x + w, y + h);
    }

    // Get fog state at tile coordinates
    pub fn getState(self: *const FogOfWar, tile_x: usize, tile_y: usize) FogState {
        if (tile_x >= FOG_MAP_WIDTH or tile_y >= FOG_MAP_HEIGHT) return .Unexplored;
        return self.visibility[tile_y][tile_x];
    }
};

test "fog of war reveals and transitions to explored" {
    var fog = FogOfWar.init();
    try std.testing.expect(!fog.isVisible(1500, 1000));
    try std.testing.expect(!fog.isExplored(1500, 1000));

    fog.revealArea(1500, 1000, 160);
    try std.testing.expect(fog.isVisible(1500, 1000));
    try std.testing.expect(fog.isExplored(1500, 1000));
    try std.testing.expect(!fog.isVisible(100, 100));

    fog.resetVisibility();
    try std.testing.expect(!fog.isVisible(1500, 1000));
    try std.testing.expect(fog.isExplored(1500, 1000));
    _ = types.WORLD_WIDTH;
}
