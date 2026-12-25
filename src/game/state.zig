// Game state module
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");
const buildings = @import("buildings.zig");

pub const GameState = struct {
    // Core game state
    camera_x: f32,
    camera_y: f32,
    game_mode: types.GameMode,
    player_faction: types.Faction,

    // Resources
    player_money: i32,
    player_power: i32,

    // Managers
    unit_manager: units.UnitManager,
    building_manager: buildings.BuildingManager,
    production_queue: buildings.ProductionQueue,

    // Selection state
    selected_unit_index: ?usize,
    selected_building_index: ?usize,
    selection_start_x: f32,
    selection_start_y: f32,
    is_selecting: bool,

    // Timing
    last_frame_time: i64,

    pub fn init() GameState {
        return GameState{
            .camera_x = 0,
            .camera_y = 0,
            .game_mode = .MainMenu,
            .player_faction = .USA,
            .player_money = 5000,
            .player_power = 100,
            .unit_manager = units.UnitManager.init(),
            .building_manager = buildings.BuildingManager.init(),
            .production_queue = buildings.ProductionQueue.init(),
            .selected_unit_index = null,
            .selected_building_index = null,
            .selection_start_x = 0,
            .selection_start_y = 0,
            .is_selecting = false,
            .last_frame_time = 0,
        };
    }

    pub fn startSkirmish(self: *GameState) void {
        self.game_mode = .Skirmish;
        self.camera_x = 0;
        self.camera_y = 0;
        self.player_money = 5000;
        self.player_power = 100;

        // Reset managers
        self.unit_manager = units.UnitManager.init();
        self.building_manager = buildings.BuildingManager.init();
        self.production_queue = buildings.ProductionQueue.init();

        // Setup initial units and buildings
        self.setupPlayerBase();
        self.setupEnemyBase();
    }

    fn setupPlayerBase(self: *GameState) void {
        // Player buildings (USA - top-left quadrant)
        _ = self.building_manager.addBuilding(buildings.Building.create(120, 140, .CommandCenter, .USA));
        _ = self.building_manager.addBuilding(buildings.Building.create(260, 140, .Barracks, .USA));
        _ = self.building_manager.addBuilding(buildings.Building.create(120, 280, .WarFactory, .USA));
        _ = self.building_manager.addBuilding(buildings.Building.create(260, 280, .SupplyCenter, .USA));
        _ = self.building_manager.addBuilding(buildings.Building.create(380, 140, .PowerPlant, .USA));

        // Player starting units
        _ = self.unit_manager.addUnit(units.Unit.create(390, 280, .USA, .Infantry));
        _ = self.unit_manager.addUnit(units.Unit.create(420, 280, .USA, .Infantry));
        _ = self.unit_manager.addUnit(units.Unit.create(450, 280, .USA, .Infantry));
        _ = self.unit_manager.addUnit(units.Unit.create(400, 340, .USA, .Crusader));
        _ = self.unit_manager.addUnit(units.Unit.create(460, 340, .USA, .Humvee));
    }

    fn setupEnemyBase(self: *GameState) void {
        // Enemy buildings (China - bottom-right quadrant)
        _ = self.building_manager.addBuilding(buildings.Building.create(1580, 1020, .CommandCenter, .China));
        _ = self.building_manager.addBuilding(buildings.Building.create(1450, 1020, .Barracks, .China));
        _ = self.building_manager.addBuilding(buildings.Building.create(1580, 900, .WarFactory, .China));
        _ = self.building_manager.addBuilding(buildings.Building.create(1450, 900, .SupplyCenter, .China));
        _ = self.building_manager.addBuilding(buildings.Building.create(1710, 1020, .PowerPlant, .China));

        // Enemy starting units (China)
        _ = self.unit_manager.addUnit(units.Unit.create(1380, 960, .China, .Infantry));
        _ = self.unit_manager.addUnit(units.Unit.create(1380, 995, .China, .Infantry));
        _ = self.unit_manager.addUnit(units.Unit.create(1380, 1030, .China, .Battlemaster));
        _ = self.unit_manager.addUnit(units.Unit.create(1420, 1080, .China, .Battlemaster));
    }

    pub fn selectUnit(self: *GameState, idx: usize) void {
        // Deselect previous
        if (self.selected_unit_index) |prev_idx| {
            if (self.unit_manager.getUnit(prev_idx)) |prev_unit| {
                prev_unit.selected = false;
            }
        }

        self.selected_unit_index = idx;
        self.selected_building_index = null;

        if (self.unit_manager.getUnit(idx)) |unit| {
            unit.selected = true;
        }
    }

    pub fn selectBuilding(self: *GameState, idx: usize) void {
        self.selected_building_index = idx;
        self.selected_unit_index = null;

        // Deselect all units
        for (self.unit_manager.getUnits()) |*unit| {
            unit.selected = false;
        }
    }

    pub fn clearSelection(self: *GameState) void {
        if (self.selected_unit_index) |idx| {
            if (self.unit_manager.getUnit(idx)) |unit| {
                unit.selected = false;
            }
        }
        self.selected_unit_index = null;
        self.selected_building_index = null;
    }

    pub fn moveCamera(self: *GameState, dx: f32, dy: f32, viewport_w: f32, viewport_h: f32) void {
        self.camera_x += dx;
        self.camera_y += dy;
        self.clampCamera(viewport_w, viewport_h);
    }

    pub fn centerCameraOn(self: *GameState, world_x: f32, world_y: f32, viewport_w: f32, viewport_h: f32) void {
        self.camera_x = world_x - viewport_w * 0.5;
        self.camera_y = world_y - (viewport_h - 100.0) * 0.5;
        self.clampCamera(viewport_w, viewport_h);
    }

    pub fn clampCamera(self: *GameState, viewport_w: f32, viewport_h: f32) void {
        const max_x = @max(0.0, types.WORLD_WIDTH - viewport_w);
        const playable_h = @max(200.0, viewport_h - 100.0);
        const max_y = @max(0.0, types.WORLD_HEIGHT - playable_h);

        if (self.camera_x < 0) self.camera_x = 0;
        if (self.camera_y < -40.0) self.camera_y = -40.0;
        if (self.camera_x > max_x) self.camera_x = max_x;
        if (self.camera_y > max_y) self.camera_y = max_y;
    }

    pub fn queueProduction(self: *GameState, unit_type: types.UnitType, building_idx: usize) bool {
        if (!self.unit_manager.hasCapacity()) return false;
        const bld = self.building_manager.getBuilding(building_idx) orelse return false;
        if (!bld.is_alive or bld.faction != self.player_faction) return false;
        if (!bld.canProduce(unit_type)) return false;

        const cost = buildings.ProductionQueue.getCost(unit_type, self.player_faction);
        if (self.player_money < cost) return false;

        if (self.production_queue.queueUnit(unit_type, self.player_faction, building_idx)) {
            self.player_money -= cost;
            return true;
        }
        return false;
    }

    pub fn updateProduction(self: *GameState, dt: f32) ?struct { unit_idx: usize, unit_type: types.UnitType } {
        // Low power halves production speed for USA/China (authentic C&C Generals!)
        const pwr = self.building_manager.calculatePower(self.player_faction);
        self.player_power = pwr.net;
        const speed_mult: f32 = if (self.player_faction != .GLA and pwr.net < 0) 0.5 else 1.0;

        if (self.production_queue.update(dt * speed_mult)) |completed| {
            if (self.building_manager.getBuilding(completed.building_idx)) |building| {
                if (!building.is_alive) return null;
                const spawn = building.getSpawnPoint();
                var new_unit = units.Unit.create(spawn.x, spawn.y, self.player_faction, completed.unit_type);
                if (building.has_rally and completed.unit_type != .Worker) {
                    new_unit.attackMoveTo(building.rally_x, building.rally_y);
                }
                if (self.unit_manager.addUnit(new_unit)) |u_idx| {
                    return .{ .unit_idx = u_idx, .unit_type = completed.unit_type };
                }
            }
        }
        return null;
    }
};
