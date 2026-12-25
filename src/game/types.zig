// Game type definitions
// Shared types used across all game modules
const std = @import("std");

pub const WORLD_WIDTH: f32 = 2000.0;
pub const WORLD_HEIGHT: f32 = 1400.0;

pub const MatchMode = enum {
    Duel1v1,
    FreeForAll,
    Team2v1,

    pub fn label(self: MatchMode) []const u8 {
        return switch (self) {
            .Duel1v1 => "1V1 DUEL",
            .FreeForAll => "1V1V1 FFA",
            .Team2v1 => "1V2 TEAM",
        };
    }

    pub fn enemyCount(self: MatchMode) u8 {
        return if (self == .Duel1v1) 1 else 2;
    }

    pub fn aiAllied(self: MatchMode) bool {
        return self == .Team2v1;
    }
};

pub fn areEnemies(a: Faction, b: Faction, player_faction: Faction, ai_allied: bool) bool {
    if (a == b) return false;
    if (ai_allied and a != player_faction and b != player_faction) return false;
    return true;
}

pub const Difficulty = enum {
    Easy,
    Normal,
    Hard,

    pub fn label(self: Difficulty) []const u8 {
        return switch (self) {
            .Easy => "EASY",
            .Normal => "NORMAL",
            .Hard => "HARD",
        };
    }
};

pub const MapType = enum {
    DesertFury,
    TwinRivers,
    UrbanFortress,
    AlpinePass,

    pub fn label(self: MapType) []const u8 {
        return switch (self) {
            .DesertFury => "DESERT FURY",
            .TwinRivers => "TWIN RIVERS",
            .UrbanFortress => "URBAN FORTRESS",
            .AlpinePass => "ALPINE PASS",
        };
    }
};

pub const ARMOR_UPGRADE_COST: i32 = 1000;
pub const WEAPON_UPGRADE_COST: i32 = 1200;
pub const SUPPLY_UPGRADE_COST: i32 = 900;

pub fn getSupplyUpgradeName(faction: Faction) []const u8 {
    return switch (faction) {
        .USA => "SUPPLY LINES",
        .China => "HEAVY CONVOY",
        .GLA => "WORKER SHOES",
    };
}

pub const Faction = enum {
    USA,
    China,
    GLA,

    pub fn name(self: Faction) []const u8 {
        return switch (self) {
            .USA => "USA",
            .China => "CHINA",
            .GLA => "GLA",
        };
    }
};

pub const UnitType = enum {
    Infantry,
    Tank,
    Humvee,
    Crusader,
    Paladin,
    Comanche,
    Battlemaster,
    Overlord,
    Technical,
    Scorpion,
    QuadCannon,
    Worker, // Resource gatherer (Dozer for USA, Dozer for China, Worker for GLA)
};

pub const BuildingType = enum {
    CommandCenter,
    Barracks,
    WarFactory,
    SupplyCenter,
    PowerPlant,
    DefenseTurret, // Patriot (USA), Gattling Cannon (China), Stinger Site (GLA)
};

pub const GameMode = enum {
    MainMenu,
    Skirmish,
    Campaign,
    GeneralsChallenge,
    Multiplayer,
};

pub const ProjectileKind = enum {
    Bullet,
    Shell,
    Rocket,
    Laser,
};

// Unit stats by type
pub const UnitStats = struct {
    size: f32,
    speed: f32,
    health: f32,
    damage: f32,
    range: f32,
    vision: f32,
    cooldown: f32,
    build_time: f32,
    cost: i32,
    projectile: ProjectileKind,
    splash_radius: f32,
    is_aircraft: bool,
};

pub fn getUnitStats(unit_type: UnitType, faction: Faction) UnitStats {
    var stats: UnitStats = switch (unit_type) {
        .Infantry => .{ .size = 20, .speed = 68, .health = 65, .damage = 9, .range = 125, .vision = 190, .cooldown = 0.65, .build_time = 4.0, .cost = 200, .projectile = .Bullet, .splash_radius = 0, .is_aircraft = false },
        .Humvee => .{ .size = 28, .speed = 135, .health = 110, .damage = 14, .range = 155, .vision = 230, .cooldown = 0.55, .build_time = 6.0, .cost = 550, .projectile = .Bullet, .splash_radius = 0, .is_aircraft = false },
        .Crusader => .{ .size = 34, .speed = 92, .health = 180, .damage = 28, .range = 165, .vision = 210, .cooldown = 1.15, .build_time = 9.0, .cost = 800, .projectile = .Shell, .splash_radius = 12, .is_aircraft = false },
        .Paladin => .{ .size = 38, .speed = 82, .health = 250, .damage = 38, .range = 180, .vision = 220, .cooldown = 1.10, .build_time = 13.0, .cost = 1100, .projectile = .Laser, .splash_radius = 16, .is_aircraft = false },
        .Comanche => .{ .size = 34, .speed = 155, .health = 140, .damage = 24, .range = 190, .vision = 280, .cooldown = 0.85, .build_time = 12.0, .cost = 1200, .projectile = .Rocket, .splash_radius = 22, .is_aircraft = true },
        .Battlemaster => .{ .size = 36, .speed = 88, .health = 195, .damage = 30, .range = 160, .vision = 200, .cooldown = 1.15, .build_time = 9.0, .cost = 800, .projectile = .Shell, .splash_radius = 14, .is_aircraft = false },
        .Overlord => .{ .size = 46, .speed = 64, .health = 380, .damage = 58, .range = 190, .vision = 220, .cooldown = 1.35, .build_time = 18.0, .cost = 1800, .projectile = .Shell, .splash_radius = 26, .is_aircraft = false },
        .Technical => .{ .size = 28, .speed = 148, .health = 95, .damage = 13, .range = 145, .vision = 230, .cooldown = 0.50, .build_time = 5.0, .cost = 450, .projectile = .Bullet, .splash_radius = 0, .is_aircraft = false },
        .Scorpion => .{ .size = 32, .speed = 104, .health = 145, .damage = 25, .range = 160, .vision = 210, .cooldown = 1.05, .build_time = 7.5, .cost = 600, .projectile = .Rocket, .splash_radius = 14, .is_aircraft = false },
        .QuadCannon => .{ .size = 32, .speed = 98, .health = 130, .damage = 16, .range = 175, .vision = 230, .cooldown = 0.42, .build_time = 7.5, .cost = 700, .projectile = .Bullet, .splash_radius = 0, .is_aircraft = false },
        .Worker => .{ .size = 26, .speed = 72, .health = 110, .damage = 0, .range = 0, .vision = 170, .cooldown = 1.0, .build_time = 7.0, .cost = 400, .projectile = .Bullet, .splash_radius = 0, .is_aircraft = false },
        .Tank => .{ .size = 34, .speed = 90, .health = 170, .damage = 26, .range = 160, .vision = 200, .cooldown = 1.15, .build_time = 9.0, .cost = 750, .projectile = .Shell, .splash_radius = 12, .is_aircraft = false },
    };

    // Subtle authentic faction flavor bonuses
    switch (faction) {
        .USA => {
            stats.vision *= 1.08; // High-tech sensors
        },
        .China => {
            stats.health *= 1.06; // Heavy armor doctrine
        },
        .GLA => {
            stats.speed *= 1.08; // Fast guerrilla mobility
        },
    }
    return stats;
}

pub fn getUnitName(unit_type: UnitType, faction: Faction) []const u8 {
    return switch (unit_type) {
        .Infantry => switch (faction) {
            .USA => "RANGER",
            .China => "RED GUARD",
            .GLA => "REBEL",
        },
        .Worker => switch (faction) {
            .USA => "DOZER",
            .China => "DOZER",
            .GLA => "WORKER",
        },
        .Humvee => "HUMVEE",
        .Crusader => "CRUSADER",
        .Paladin => "PALADIN",
        .Comanche => "COMANCHE",
        .Battlemaster => "BATTLEMASTER",
        .Overlord => "OVERLORD",
        .Technical => "TECHNICAL",
        .Scorpion => "SCORPION",
        .QuadCannon => "QUAD CANNON",
        .Tank => "TANK",
    };
}

// Building stats (single source of truth across placement, construction, and live buildings)
pub const BuildingStats = struct {
    width: f32,
    height: f32,
    health: f32,
    cost: i32,
    build_time: f32,
    power: i32, // Positive = produces, negative = consumes
    vision: f32,
};

pub fn getBuildingStats(building_type: BuildingType) BuildingStats {
    return switch (building_type) {
        .CommandCenter => .{ .width = 96, .height = 84, .health = 2200, .cost = 2000, .build_time = 20.0, .power = 2, .vision = 290 },
        .PowerPlant => .{ .width = 64, .height = 60, .health = 650, .cost = 500, .build_time = 8.0, .power = 10, .vision = 190 },
        .Barracks => .{ .width = 72, .height = 64, .health = 900, .cost = 600, .build_time = 10.0, .power = -2, .vision = 210 },
        .WarFactory => .{ .width = 92, .height = 74, .health = 1350, .cost = 1000, .build_time = 14.0, .power = -3, .vision = 220 },
        .SupplyCenter => .{ .width = 82, .height = 64, .health = 850, .cost = 800, .build_time = 11.0, .power = -1, .vision = 210 },
        .DefenseTurret => .{ .width = 48, .height = 48, .health = 700, .cost = 700, .build_time = 9.0, .power = -3, .vision = 260 },
    };
}

pub fn getBuildingName(building_type: BuildingType, faction: Faction) []const u8 {
    return switch (building_type) {
        .CommandCenter => "COMMAND CTR",
        .PowerPlant => switch (faction) {
            .USA => "COLD FUSION",
            .China => "NUKE REACTOR",
            .GLA => "GENERATOR",
        },
        .Barracks => "BARRACKS",
        .WarFactory => switch (faction) {
            .GLA => "ARMS DEALER",
            else => "WAR FACTORY",
        },
        .SupplyCenter => switch (faction) {
            .GLA => "SUPPLY STASH",
            else => "SUPPLY CTR",
        },
        .DefenseTurret => switch (faction) {
            .USA => "PATRIOT",
            .China => "GATTLING",
            .GLA => "STINGER SITE",
        },
    };
}

test "building stats are positive and consistent" {
    const cc = getBuildingStats(.CommandCenter);
    try std.testing.expect(cc.width > 0 and cc.height > 0 and cc.health > 0);
    const pp = getBuildingStats(.PowerPlant);
    try std.testing.expect(pp.power > 0);
    const dt = getBuildingStats(.DefenseTurret);
    try std.testing.expect(dt.power < 0 and dt.cost > 0);
    // Alliance helper checks
    try std.testing.expect(areEnemies(.China, .GLA, .USA, false));
    try std.testing.expect(!areEnemies(.China, .GLA, .USA, true));
    try std.testing.expect(areEnemies(.China, .USA, .USA, true));
}
