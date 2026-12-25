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

    // Resources & Tech Upgrades
    player_money: i32,
    player_power: i32,
    armor_upgraded: bool,
    weapon_upgraded: bool,
    supply_upgraded: bool,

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
            .armor_upgraded = false,
            .weapon_upgraded = false,
            .supply_upgraded = false,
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
        self.startSkirmishWithFaction(self.player_faction);
    }

    pub fn startSkirmishWithFaction(self: *GameState, faction: types.Faction) void {
        self.startSkirmishWithOptions(faction, 2);
    }

    pub fn startSkirmishWithOptions(self: *GameState, faction: types.Faction, enemy_count: u8) void {
        self.game_mode = .Skirmish;
        self.player_faction = faction;
        self.camera_x = 0;
        self.camera_y = 0;
        self.player_money = 5000;
        self.player_power = 0;
        self.armor_upgraded = false;
        self.weapon_upgraded = false;
        self.supply_upgraded = false;

        // Reset managers
        self.unit_manager = units.UnitManager.init();
        self.building_manager = buildings.BuildingManager.init();
        self.production_queue = buildings.ProductionQueue.init();
        self.selected_unit_index = null;
        self.selected_building_index = null;

        // Setup player base in top-left and 1 (1v1 Duel) or 2 (1v1v1 FFA) enemy bases
        self.setupFactionBase(faction, 120, 140, true);
        const enemies = getEnemyFactions(faction);
        self.setupFactionBase(enemies[0], 1580, 1020, false);
        if (enemy_count >= 2) {
            self.setupFactionBase(enemies[1], 1580, 140, false);
        }

        self.player_power = self.building_manager.calculatePower(faction).net;
    }

    pub fn getEnemyFactions(player: types.Faction) [2]types.Faction {
        return switch (player) {
            .USA => .{ .China, .GLA },
            .China => .{ .USA, .GLA },
            .GLA => .{ .USA, .China },
        };
    }

    fn setupFactionBase(self: *GameState, faction: types.Faction, base_x: f32, base_y: f32, is_top_left: bool) void {
        const dir_x: f32 = if (is_top_left) 1.0 else -1.0;
        const dir_y: f32 = if (base_y < 600.0) 1.0 else -1.0;

        _ = self.building_manager.addBuilding(buildings.Building.create(base_x, base_y, .CommandCenter, faction));
        _ = self.building_manager.addBuilding(buildings.Building.create(base_x + dir_x * 130.0, base_y, .Barracks, faction));
        _ = self.building_manager.addBuilding(buildings.Building.create(base_x, base_y + dir_y * 125.0, .WarFactory, faction));
        _ = self.building_manager.addBuilding(buildings.Building.create(base_x + dir_x * 130.0, base_y + dir_y * 125.0, .SupplyCenter, faction));
        if (faction != .GLA) {
            _ = self.building_manager.addBuilding(buildings.Building.create(base_x + dir_x * 245.0, base_y, .PowerPlant, faction));
        }

        // Starting army themed per faction
        const sx = base_x + dir_x * 230.0;
        const sy = base_y + dir_y * 140.0;
        _ = self.unit_manager.addUnit(units.Unit.create(sx, sy, faction, .Infantry));
        _ = self.unit_manager.addUnit(units.Unit.create(sx + 30.0, sy, faction, .Infantry));
        _ = self.unit_manager.addUnit(units.Unit.create(sx + 60.0, sy, faction, .Infantry));

        switch (faction) {
            .USA => {
                _ = self.unit_manager.addUnit(units.Unit.create(sx + 10.0, sy + 50.0, faction, .Crusader));
                _ = self.unit_manager.addUnit(units.Unit.create(sx + 65.0, sy + 50.0, faction, .Humvee));
            },
            .China => {
                _ = self.unit_manager.addUnit(units.Unit.create(sx + 10.0, sy + 50.0, faction, .Battlemaster));
                _ = self.unit_manager.addUnit(units.Unit.create(sx + 65.0, sy + 50.0, faction, .Battlemaster));
            },
            .GLA => {
                _ = self.unit_manager.addUnit(units.Unit.create(sx + 10.0, sy + 50.0, faction, .Scorpion));
                _ = self.unit_manager.addUnit(units.Unit.create(sx + 65.0, sy + 50.0, faction, .Technical));
            },
        }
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

    pub fn purchaseArmorUpgrade(self: *GameState) bool {
        if (self.armor_upgraded or self.player_money < types.ARMOR_UPGRADE_COST) return false;
        self.player_money -= types.ARMOR_UPGRADE_COST;
        self.armor_upgraded = true;
        for (self.unit_manager.getUnits()) |*u| {
            if (u.is_alive and u.faction == self.player_faction) {
                const bonus = u.max_health * 0.25;
                u.max_health += bonus;
                u.health += bonus;
            }
        }
        return true;
    }

    pub fn purchaseWeaponUpgrade(self: *GameState) bool {
        if (self.weapon_upgraded or self.player_money < types.WEAPON_UPGRADE_COST) return false;
        self.player_money -= types.WEAPON_UPGRADE_COST;
        self.weapon_upgraded = true;
        for (self.unit_manager.getUnits()) |*u| {
            if (u.is_alive and u.faction == self.player_faction and u.damage > 0) {
                u.base_damage *= 1.25;
                u.damage *= 1.25;
            }
        }
        return true;
    }

    /// Supply Center Logistics Upgrade (USA Supply Lines / China Heavy Convoy / GLA Worker Shoes):
    /// +25% worker speed, +40% carry capacity & faster harvesting!
    pub fn purchaseSupplyUpgrade(self: *GameState) bool {
        if (self.supply_upgraded or self.player_money < types.SUPPLY_UPGRADE_COST) return false;
        self.player_money -= types.SUPPLY_UPGRADE_COST;
        self.supply_upgraded = true;
        for (self.unit_manager.getUnits()) |*u| {
            if (u.is_alive and u.faction == self.player_faction and u.unit_type == .Worker) {
                u.speed *= 1.25;
            }
        }
        return true;
    }

    pub const SpawnedUnit = struct {
        unit_idx: usize,
        unit_type: types.UnitType,
    };

    pub fn updateProduction(self: *GameState, dt: f32) ?SpawnedUnit {
        var out: [buildings.MAX_QUEUE_ITEMS]SpawnedUnit = undefined;
        const n = self.updateProductionParallel(dt, &out);
        if (n > 0) return out[0];
        return null;
    }

    pub fn updateProductionParallel(self: *GameState, dt: f32, out: []SpawnedUnit) usize {
        // Low power halves production speed for USA/China (authentic C&C Generals!)
        const pwr = self.building_manager.calculatePower(self.player_faction);
        self.player_power = pwr.net;
        const speed_mult: f32 = if (self.player_faction != .GLA and pwr.net < 0) 0.5 else 1.0;

        var done_buf: [buildings.MAX_QUEUE_ITEMS]buildings.CompletedProduction = undefined;
        const done_n = self.production_queue.updateParallel(dt * speed_mult, &done_buf);
        var spawned_n: usize = 0;

        for (done_buf[0..done_n]) |completed| {
            if (self.building_manager.getBuilding(completed.building_idx)) |building| {
                if (!building.is_alive) continue;
                const spawn = building.getSpawnPoint();
                var new_unit = units.Unit.create(spawn.x, spawn.y, self.player_faction, completed.unit_type);
                if (self.armor_upgraded) {
                    new_unit.max_health *= 1.25;
                    new_unit.health = new_unit.max_health;
                }
                if (self.weapon_upgraded and new_unit.damage > 0) {
                    new_unit.base_damage *= 1.25;
                    new_unit.damage *= 1.25;
                }
                if (self.supply_upgraded and completed.unit_type == .Worker) {
                    new_unit.speed *= 1.25;
                }
                if (building.has_rally and completed.unit_type != .Worker) {
                    new_unit.attackMoveTo(building.rally_x, building.rally_y);
                }
                if (self.unit_manager.addUnit(new_unit)) |u_idx| {
                    if (spawned_n < out.len) {
                        out[spawned_n] = .{ .unit_idx = u_idx, .unit_type = completed.unit_type };
                        spawned_n += 1;
                    }
                } else {
                    // Army hit MAX_UNITS cap while item was training -> refund full cost!
                    self.player_money += types.getUnitStats(completed.unit_type, self.player_faction).cost;
                }
            }
        }
        return spawned_n;
    }
};

test "tech upgrades boost existing and newly trained units" {
    var gs = GameState.init();
    gs.startSkirmishWithFaction(.USA);
    const before_hp = gs.unit_manager.units[0].max_health;
    const before_dmg = gs.unit_manager.units[0].damage;

    try std.testing.expect(gs.purchaseArmorUpgrade());
    try std.testing.expect(!gs.purchaseArmorUpgrade()); // Cannot buy twice
    try std.testing.expect(gs.purchaseWeaponUpgrade());
    try std.testing.expectApproxEqAbs(before_hp * 1.25, gs.unit_manager.units[0].max_health, 0.1);
    try std.testing.expectApproxEqAbs(before_dmg * 1.25, gs.unit_manager.units[0].damage, 0.1);

    const w_idx = gs.unit_manager.addUnit(units.Unit.create(200, 200, .USA, .Worker)).?;
    const before_spd = gs.unit_manager.units[w_idx].speed;
    try std.testing.expect(gs.purchaseSupplyUpgrade());
    try std.testing.expect(!gs.purchaseSupplyUpgrade());
    try std.testing.expectApproxEqAbs(before_spd * 1.25, gs.unit_manager.units[w_idx].speed, 0.1);
}

test "completed production refunds cost if unit cap is reached" {
    var gs = GameState.init();
    gs.startSkirmishWithFaction(.USA);
    // Find USA Barracks
    var bks_idx: usize = 0;
    for (gs.building_manager.getBuildings(), 0..) |b, i| {
        if (b.is_alive and b.faction == .USA and b.building_type == .Barracks) {
            bks_idx = i;
            break;
        }
    }
    const money_before = gs.player_money;
    try std.testing.expect(gs.queueProduction(.Infantry, bks_idx));
    const inf_cost = types.getUnitStats(.Infantry, .USA).cost;
    try std.testing.expectEqual(money_before - inf_cost, gs.player_money);

    // Fill remaining unit slots to MAX_UNITS cap
    while (gs.unit_manager.addUnit(units.Unit.create(200, 200, .USA, .Infantry)) != null) {}
    try std.testing.expect(!gs.unit_manager.hasCapacity());

    // Completing queued infantry at cap should refund the full cost cleanly
    try std.testing.expect(gs.updateProduction(10.0) == null);
    try std.testing.expectEqual(money_before, gs.player_money);
}
