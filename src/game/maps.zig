// Tactical Skirmish Map Geometry & Obstacles
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");

pub const ObstacleKind = enum {
    RockMesa,
    DeepWater,
    CityBlock,
    AlpineRidge,
};

pub const MapObstacle = struct {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    kind: ObstacleKind,

    pub fn toRect(self: MapObstacle) units.ObstacleRect {
        return .{ .x = self.x, .y = self.y, .width = self.width, .height = self.height };
    }
};

const DESERT_OBSTACLES = [_]MapObstacle{
    .{ .x = 610, .y = 390, .width = 84, .height = 58, .kind = .RockMesa },
    .{ .x = 1230, .y = 850, .width = 88, .height = 62, .kind = .RockMesa },
};

// 4 river segments leaving 3 wide tactical bridges at y=[255..325], [645..725], [1035..1105]
const RIVER_OBSTACLES = [_]MapObstacle{
    .{ .x = 928, .y = 0, .width = 64, .height = 255, .kind = .DeepWater },
    .{ .x = 918, .y = 325, .width = 64, .height = 320, .kind = .DeepWater },
    .{ .x = 918, .y = 725, .width = 64, .height = 310, .kind = .DeepWater },
    .{ .x = 948, .y = 1105, .width = 64, .height = 295, .kind = .DeepWater },
};

// 4 urban fortress concrete blocks framing the central command plaza
const URBAN_OBSTACLES = [_]MapObstacle{
    .{ .x = 640, .y = 370, .width = 130, .height = 95, .kind = .CityBlock },
    .{ .x = 1190, .y = 370, .width = 130, .height = 95, .kind = .CityBlock },
    .{ .x = 640, .y = 885, .width = 130, .height = 95, .kind = .CityBlock },
    .{ .x = 1190, .y = 885, .width = 130, .height = 95, .kind = .CityBlock },
};

// 4 glacial mountain ridges framing the central frozen basin and flanking passes
const ALPINE_OBSTACLES = [_]MapObstacle{
    .{ .x = 620, .y = 340, .width = 175, .height = 86, .kind = .AlpineRidge },
    .{ .x = 1060, .y = 330, .width = 175, .height = 86, .kind = .AlpineRidge },
    .{ .x = 610, .y = 835, .width = 185, .height = 86, .kind = .AlpineRidge },
    .{ .x = 1060, .y = 845, .width = 185, .height = 86, .kind = .AlpineRidge },
};

pub fn getMapObstacles(map: types.MapType) []const MapObstacle {
    return switch (map) {
        .DesertFury => &DESERT_OBSTACLES,
        .TwinRivers => &RIVER_OBSTACLES,
        .UrbanFortress => &URBAN_OBSTACLES,
        .AlpinePass => &ALPINE_OBSTACLES,
    };
}

pub fn overlapsMapObstacle(map: types.MapType, x: f32, y: f32, w: f32, h: f32, pad: f32) bool {
    for (getMapObstacles(map)) |obs| {
        if (x - pad < obs.x + obs.width and x + w + pad > obs.x and
            y - pad < obs.y + obs.height and y + h + pad > obs.y)
        {
            return true;
        }
    }
    return false;
}

test "twin rivers blocks river water while keeping all three bridges passable" {
    // Deep water at y=450 must overlap
    try std.testing.expect(overlapsMapObstacle(.TwinRivers, 930, 450, 40, 40, 0));
    // Center bridge at y=665 must be clear!
    try std.testing.expect(!overlapsMapObstacle(.TwinRivers, 920, 665, 40, 40, 0));
    // North bridge at y=270 must be clear!
    try std.testing.expect(!overlapsMapObstacle(.TwinRivers, 920, 270, 40, 40, 0));
    // South bridge at y=1050 must be clear!
    try std.testing.expect(!overlapsMapObstacle(.TwinRivers, 935, 1050, 40, 40, 0));
}

test "alpine pass blocks mountain ridges while keeping central basin and flanks clear" {
    try std.testing.expect(overlapsMapObstacle(.AlpinePass, 650, 360, 40, 40, 0));
    // Central frozen basin & supply pile (980, 690) must be clear
    try std.testing.expect(!overlapsMapObstacle(.AlpinePass, 940, 650, 80, 80, 0));
    // Oil derricks (740, 210) and (1140, 1180) must be clear
    try std.testing.expect(!overlapsMapObstacle(.AlpinePass, 720, 190, 40, 40, 0));
    try std.testing.expect(!overlapsMapObstacle(.AlpinePass, 1120, 1160, 40, 40, 0));
}
