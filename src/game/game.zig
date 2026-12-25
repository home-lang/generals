// Game module root
// Re-exports all game-related modules for convenience

pub const types = @import("types.zig");
pub const units = @import("units.zig");
pub const buildings = @import("buildings.zig");
pub const combat = @import("combat.zig");
pub const state = @import("state.zig");
pub const fog = @import("fog.zig");
pub const ai = @import("ai.zig");
pub const resources = @import("resources.zig");
pub const construction = @import("construction.zig");
pub const victory = @import("victory.zig");
pub const powers = @import("powers.zig");
pub const crates = @import("crates.zig");
pub const maps = @import("maps.zig");
pub const pathing = @import("pathing.zig");
pub const prefs = @import("prefs.zig");

// Re-export commonly used types at top level
pub const WORLD_WIDTH = types.WORLD_WIDTH;
pub const WORLD_HEIGHT = types.WORLD_HEIGHT;
pub const MatchMode = types.MatchMode;
pub const Difficulty = types.Difficulty;
pub const MapType = types.MapType;
pub const Faction = types.Faction;
pub const UnitType = types.UnitType;
pub const BuildingType = types.BuildingType;
pub const GameMode = types.GameMode;
pub const UnitStats = types.UnitStats;
pub const getUnitStats = types.getUnitStats;

pub const Unit = units.Unit;
pub const UnitManager = units.UnitManager;
pub const MAX_UNITS = units.MAX_UNITS;

pub const Building = buildings.Building;
pub const BuildingManager = buildings.BuildingManager;
pub const ProductionQueue = buildings.ProductionQueue;
pub const ProductionItem = buildings.ProductionItem;
pub const CompletedProduction = buildings.CompletedProduction;
pub const MAX_BUILDINGS = buildings.MAX_BUILDINGS;

pub const GameState = state.GameState;
pub const CombatSystem = combat.CombatSystem;
pub const Projectile = combat.Projectile;
pub const ProjectileKind = types.ProjectileKind;
pub const CombatEvent = combat.CombatEvent;
pub const CombatEventKind = combat.CombatEventKind;

pub const FogOfWar = fog.FogOfWar;
pub const FogState = fog.FogState;
pub const FOG_TILE_SIZE = fog.FOG_TILE_SIZE;
pub const FOG_MAP_WIDTH = fog.FOG_MAP_WIDTH;
pub const FOG_MAP_HEIGHT = fog.FOG_MAP_HEIGHT;

pub const AIController = ai.AIController;
pub const AIState = ai.AIState;

pub const SupplyPile = resources.SupplyPile;
pub const SupplyManager = resources.SupplyManager;
pub const WorkerState = resources.WorkerState;
pub const WorkerData = resources.WorkerData;
pub const WorkerManager = resources.WorkerManager;
pub const OilDerrick = resources.OilDerrick;
pub const OilDerrickManager = resources.OilDerrickManager;
pub const MAX_SUPPLY_PILES = resources.MAX_SUPPLY_PILES;
pub const MAX_WORKERS = resources.MAX_WORKERS;

pub const ConstructionManager = construction.ConstructionManager;
pub const ConstructionSite = construction.ConstructionSite;
pub const BuildPlacement = construction.BuildPlacement;
pub const MAX_CONSTRUCTION_SITES = construction.MAX_CONSTRUCTION_SITES;

pub const VictoryChecker = victory.VictoryChecker;
pub const GameResult = victory.GameResult;
pub const VictoryCondition = victory.VictoryCondition;

pub const GeneralsPowers = powers.GeneralsPowers;
pub const GeneralsRank = powers.GeneralsRank;
pub const PowerKind = powers.PowerKind;

pub const CrateManager = crates.CrateManager;
pub const CrateKind = crates.CrateKind;
pub const NavGrid = pathing.NavGrid;
pub const Preferences = prefs.Preferences;

test "end-to-end skirmish simulation stays bounded and free of NaNs" {
    const std = @import("std");
    var gs = GameState.init();
    gs.startSkirmishWithFaction(.USA);
    var cs = CombatSystem.init();
    var vc = VictoryChecker.init();
    var cm = CrateManager.init();
    var ai0 = AIController.initWithDifficulty(.China, .Hard);
    var ai1 = AIController.initWithDifficulty(.GLA, .Hard);
    var pq0 = ProductionQueue.init();
    var pq1 = ProductionQueue.init();
    var m = [2]i32{ 3000, 3000 };

    // Order USA units to attack-move into center
    for (gs.unit_manager.getUnits()) |*u| {
        if (u.faction == .USA) u.attackMoveTo(1000, 700);
    }

    // Run 600 simulation ticks (60 seconds at 0.1s)
    var tick: usize = 0;
    while (tick < 600) : (tick += 1) {
        for (gs.unit_manager.getUnits()) |*u| u.update(0.1);
        gs.unit_manager.resolveSeparation(0.1);
        cs.step(&gs.unit_manager, &gs.building_manager, 0.1, .USA);
        ai0.update(0.1, &gs.unit_manager, &gs.building_manager, &pq0, &m[0]);
        ai1.update(0.1, &gs.unit_manager, &gs.building_manager, &pq1, &m[1]);
        _ = cm.update(0.1, &gs.unit_manager, .USA, &gs.player_money, .{ .China, .GLA }, &m);
        vc.update(0.1, &gs.building_manager, &gs.unit_manager, .USA);
    }

    for (gs.unit_manager.getUnits()) |u| {
        try std.testing.expect(!std.math.isNan(u.x) and !std.math.isNan(u.y));
        try std.testing.expect(u.x >= 0 and u.x <= WORLD_WIDTH);
        try std.testing.expect(u.y >= 0 and u.y <= WORLD_HEIGHT);
    }
}

test "end-to-end Twin Rivers simulation keeps buildings and crates clear of river water" {
    const std = @import("std");
    var gs = GameState.init();
    gs.startSkirmishWithFaction(.USA);
    var cs = CombatSystem.init();
    var cm = CrateManager.init();
    var dm = OilDerrickManager.init();
    dm.addDerrick(740, 210);
    dm.addDerrick(1140, 1180);
    var ai0 = AIController.initWithDifficulty(.China, .Hard);
    var ai1 = AIController.initWithDifficulty(.GLA, .Hard);
    var pq0 = ProductionQueue.init();
    var pq1 = ProductionQueue.init();
    var m = [2]i32{ 3500, 3500 };
    var grid = NavGrid.buildFromMapAndBuildings(.TwinRivers, &gs.building_manager);

    // Route USA army across the river via A* nav grid
    for (gs.unit_manager.getUnits()) |*u| {
        if (u.faction == .USA) u.moveToPath(&grid, 1450, 950, true);
    }

    var obs_buf: [MAX_BUILDINGS + 12]units.ObstacleRect = undefined;
    var tick: usize = 0;
    while (tick < 450) : (tick += 1) {
        for (gs.unit_manager.getUnits()) |*u| u.update(0.1);
        gs.unit_manager.resolveSeparation(0.1);
        var obs_n: usize = 0;
        for (gs.building_manager.getBuildings()) |b| {
            if (!b.is_alive) continue;
            obs_buf[obs_n] = .{ .x = b.x, .y = b.y, .width = b.width, .height = b.height };
            obs_n += 1;
        }
        for (maps.getMapObstacles(.TwinRivers)) |mo| {
            obs_buf[obs_n] = mo.toRect();
            obs_n += 1;
        }
        gs.unit_manager.resolveObstacleCollisions(obs_buf[0..obs_n]);
        cs.stepWithNav(&gs.unit_manager, &gs.building_manager, 0.1, .USA, &grid);
        const b0 = ai0.updateWithContext(0.1, .TwinRivers, &gs.unit_manager, &gs.building_manager, &pq0, &m[0], &grid, &dm);
        const b1 = ai1.updateWithContext(0.1, .TwinRivers, &gs.unit_manager, &gs.building_manager, &pq1, &m[1], &grid, &dm);
        if (b0 or b1) {
            grid = NavGrid.buildFromMapAndBuildings(.TwinRivers, &gs.building_manager);
        }
        _ = dm.update(0.1, &gs.unit_manager, .USA, &gs.player_money, .{ .China, .GLA }, &m);
        _ = cm.updateWithMap(0.1, .TwinRivers, &gs.unit_manager, .USA, &gs.player_money, .{ .China, .GLA }, &m);
    }

    for (gs.unit_manager.getUnits()) |u| {
        try std.testing.expect(!std.math.isNan(u.x) and !std.math.isNan(u.y));
        try std.testing.expect(u.x >= 0 and u.x <= WORLD_WIDTH);
        try std.testing.expect(u.y >= 0 and u.y <= WORLD_HEIGHT);
    }
    for (gs.building_manager.getBuildings()) |b| {
        if (!b.is_alive) continue;
        try std.testing.expect(!maps.overlapsMapObstacle(.TwinRivers, b.x, b.y, b.width, b.height, 0));
    }
    for (cm.crates[0..cm.count]) |c| {
        if (!c.is_active) continue;
        try std.testing.expect(!maps.overlapsMapObstacle(.TwinRivers, c.x - 12, c.y - 12, 24, 24, 0));
    }
}

test {
    _ = types;
    _ = units;
    _ = buildings;
    _ = combat;
    _ = state;
    _ = fog;
    _ = ai;
    _ = resources;
    _ = construction;
    _ = victory;
    _ = powers;
    _ = crates;
    _ = maps;
    _ = pathing;
    _ = prefs;
}
