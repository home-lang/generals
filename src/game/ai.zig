// Skirmish AI Opponent system
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");
const buildings = @import("buildings.zig");
const pathing = @import("pathing.zig");
const maps = @import("maps.zig");
const resources = @import("resources.zig");
const crates = @import("crates.zig");

pub const AIState = enum {
    Idle,
    Attacking,
    Defending,
    Producing,
};

pub const AIController = struct {
    faction: types.Faction,
    difficulty: types.Difficulty,
    state: AIState,
    think_timer: f32,
    think_interval: f32,
    attack_timer: f32,
    attack_interval: f32,
    income_timer: f32,
    oil_timer: f32,
    crate_timer: f32,
    max_army: usize,
    build_step: u32,
    wave_count: u32,
    preferred_target_faction: ?types.Faction,
    allied_mode: bool,
    armor_upgraded: bool,
    weapon_upgraded: bool,
    last_attack_target_x: f32,
    last_attack_target_y: f32,

    pub fn init(faction: types.Faction) AIController {
        return initWithDifficulty(faction, .Normal);
    }

    pub fn initWithDifficulty(faction: types.Faction, difficulty: types.Difficulty) AIController {
        return switch (difficulty) {
            .Easy => .{
                .faction = faction,
                .difficulty = difficulty,
                .state = .Idle,
                .think_timer = 0,
                .think_interval = 3.0,
                .attack_timer = 0,
                .attack_interval = 75.0,
                .income_timer = 0,
                .oil_timer = 32.0,
                .crate_timer = 16.0,
                .max_army = 6,
                .build_step = 0,
                .wave_count = 0,
                .preferred_target_faction = null,
                .allied_mode = false,
                .armor_upgraded = false,
                .weapon_upgraded = false,
                .last_attack_target_x = 0,
                .last_attack_target_y = 0,
            },
            .Normal => .{
                .faction = faction,
                .difficulty = difficulty,
                .state = .Idle,
                .think_timer = 0,
                .think_interval = 2.0,
                .attack_timer = 0,
                .attack_interval = 50.0,
                .income_timer = 0,
                .oil_timer = 22.0,
                .crate_timer = 10.0,
                .max_army = 10,
                .build_step = 0,
                .wave_count = 0,
                .preferred_target_faction = null,
                .allied_mode = false,
                .armor_upgraded = false,
                .weapon_upgraded = false,
                .last_attack_target_x = 0,
                .last_attack_target_y = 0,
            },
            .Hard => .{
                .faction = faction,
                .difficulty = difficulty,
                .state = .Idle,
                .think_timer = 0,
                .think_interval = 1.2,
                .attack_timer = 0,
                .attack_interval = 35.0,
                .income_timer = 0,
                .oil_timer = 15.0,
                .crate_timer = 7.0,
                .max_army = 15,
                .build_step = 0,
                .wave_count = 0,
                .preferred_target_faction = null,
                .allied_mode = false,
                .armor_upgraded = false,
                .weapon_upgraded = false,
                .last_attack_target_x = 0,
                .last_attack_target_y = 0,
            },
        };
    }

    pub fn update(
        self: *AIController,
        dt: f32,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        production_queue: *buildings.ProductionQueue,
        ai_money: *i32,
    ) void {
        self.updateWithNav(dt, unit_manager, building_manager, production_queue, ai_money, null);
    }

    pub fn updateWithNav(
        self: *AIController,
        dt: f32,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        production_queue: *buildings.ProductionQueue,
        ai_money: *i32,
        nav_grid: ?*const pathing.NavGrid,
    ) void {
        _ = self.updateWithContext(dt, .DesertFury, unit_manager, building_manager, production_queue, ai_money, nav_grid, null);
    }

    /// Full tactical AI step. Returns true if the AI constructed a new building (so NavGrid can refresh).
    pub fn updateWithContext(
        self: *AIController,
        dt: f32,
        map_type: types.MapType,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        production_queue: *buildings.ProductionQueue,
        ai_money: *i32,
        nav_grid: ?*const pathing.NavGrid,
        derrick_manager: ?*const resources.OilDerrickManager,
    ) bool {
        return self.updateWithWorld(dt, map_type, unit_manager, building_manager, production_queue, ai_money, nav_grid, derrick_manager, null);
    }

    /// Full world-aware tactical AI step (includes battlefield crate hunting, counter-production, flanking & wounded retreat).
    pub fn updateWithWorld(
        self: *AIController,
        dt: f32,
        map_type: types.MapType,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        production_queue: *buildings.ProductionQueue,
        ai_money: *i32,
        nav_grid: ?*const pathing.NavGrid,
        derrick_manager: ?*const resources.OilDerrickManager,
        crate_manager: ?*const crates.CrateManager,
    ) bool {
        var built_structure = false;
        self.think_timer += dt;
        self.attack_timer += dt;
        self.income_timer += dt;
        self.oil_timer -= dt;
        self.crate_timer -= dt;

        // Passive supply trickle scaled by difficulty
        if (self.income_timer >= 2.0) {
            self.income_timer -= 2.0;
            const bonus: i32 = switch (self.difficulty) {
                .Easy => 70,
                .Normal => 120,
                .Hard => 190,
            };
            ai_money.* += bonus;
        }

        if (self.think_timer >= self.think_interval) {
            self.think_timer = 0;
            if (self.manageBase(map_type, building_manager, ai_money)) {
                built_structure = true;
            }
            self.think(unit_manager, building_manager, production_queue, ai_money);
            if (self.difficulty == .Hard) {
                self.retreatWoundedHeavies(unit_manager, building_manager, nav_grid);
            }
        }

        if (self.oil_timer <= 0) {
            self.oil_timer = switch (self.difficulty) {
                .Easy => 38.0,
                .Normal => 26.0,
                .Hard => 18.0,
            };
            if (derrick_manager) |dm| {
                self.contestOilDerricks(unit_manager, building_manager, nav_grid, dm);
            }
        }

        if (self.crate_timer <= 0) {
            self.crate_timer = switch (self.difficulty) {
                .Easy => 18.0,
                .Normal => 11.0,
                .Hard => 7.0,
            };
            if (crate_manager) |cm| {
                self.huntNearbyCrates(unit_manager, nav_grid, cm);
            }
        }

        if (self.attack_timer >= self.attack_interval) {
            self.attack_timer = 0;
            self.launchAttack(unit_manager, building_manager, nav_grid);
        }

        self.defendBase(unit_manager, building_manager, nav_grid);
        return built_structure;
    }

    fn getBaseCenter(self: *const AIController, building_manager: *const buildings.BuildingManager) struct { x: f32, y: f32 } {
        for (building_manager.buildings[0..building_manager.count]) |b| {
            if (b.is_alive and b.faction == self.faction and b.building_type == .CommandCenter) {
                return .{ .x = b.centerX(), .y = b.centerY() };
            }
        }
        for (building_manager.buildings[0..building_manager.count]) |b| {
            if (b.is_alive and b.faction == self.faction) {
                return .{ .x = b.centerX(), .y = b.centerY() };
            }
        }
        return .{ .x = types.WORLD_WIDTH * 0.5, .y = types.WORLD_HEIGHT * 0.5 };
    }

    fn findOpenBuildSpot(
        base_x: f32,
        base_y: f32,
        btype: types.BuildingType,
        map_type: types.MapType,
        building_manager: *const buildings.BuildingManager,
    ) ?struct { x: f32, y: f32 } {
        const stats = types.getBuildingStats(btype);
        // Bias placement toward the map center (front of base!)
        const dir_x: f32 = if (base_x < types.WORLD_WIDTH * 0.5) 1.0 else -1.0;
        const dir_y: f32 = if (base_y < types.WORLD_HEIGHT * 0.5) 1.0 else -1.0;
        const offsets = [_][2]f32{
            .{ dir_x * 165.0, dir_y * 75.0 },
            .{ dir_x * 75.0, dir_y * 165.0 },
            .{ dir_x * 220.0, dir_y * 155.0 },
            .{ dir_x * 260.0, dir_y * 30.0 },
            .{ dir_x * 20.0, dir_y * 250.0 },
            .{ -dir_x * 95.0, dir_y * 115.0 },
            .{ dir_x * 110.0, -dir_y * 95.0 },
        };
        for (offsets) |off| {
            const x = std.math.clamp(base_x + off[0] - stats.width * 0.5, 24.0, types.WORLD_WIDTH - stats.width - 24.0);
            const y = std.math.clamp(base_y + off[1] - stats.height * 0.5, 24.0, types.WORLD_HEIGHT - stats.height - 24.0);
            if (!building_manager.overlapsRect(x, y, stats.width, stats.height, 14.0) and
                !maps.overlapsMapObstacle(map_type, x, y, stats.width, stats.height, 8.0))
            {
                return .{ .x = x, .y = y };
            }
        }
        return null;
    }

    fn manageBase(
        self: *AIController,
        map_type: types.MapType,
        building_manager: *buildings.BuildingManager,
        ai_money: *i32,
    ) bool {
        var has_cc = false;
        var has_barracks = false;
        var has_factory = false;
        var has_supply = false;
        var turret_count: usize = 0;

        for (building_manager.getBuildings()) |*b| {
            if (!b.is_alive or b.faction != self.faction) continue;
            switch (b.building_type) {
                .CommandCenter => has_cc = true,
                .Barracks => has_barracks = true,
                .WarFactory => has_factory = true,
                .SupplyCenter => has_supply = true,
                .DefenseTurret => turret_count += 1,
                else => {},
            }
            // Repair damaged AI structures when affordable
            if (b.health < b.max_health * 0.85 and ai_money.* >= 120) {
                const heal: f32 = switch (self.difficulty) {
                    .Easy => 45.0,
                    .Normal => 85.0,
                    .Hard => 130.0,
                };
                b.health = @min(b.max_health, b.health + heal);
                ai_money.* -= 35;
            }
        }

        if (!has_cc) return false;
        const base = self.getBaseCenter(building_manager);

        // 1. Keep power positive for USA/China
        if (self.faction != .GLA) {
            const pwr = building_manager.calculatePower(self.faction);
            const pp_cost = types.getBuildingStats(.PowerPlant).cost;
            if (pwr.net < 2 and ai_money.* >= pp_cost) {
                if (findOpenBuildSpot(base.x, base.y, .PowerPlant, map_type, building_manager)) |pos| {
                    if (building_manager.addBuilding(buildings.Building.create(pos.x, pos.y, .PowerPlant, self.faction)) != null) {
                        ai_money.* -= pp_cost;
                        return true;
                    }
                }
            }
        }

        // 2. Rebuild lost Supply Center, Barracks, or War Factory
        if (!has_supply) {
            const cost = types.getBuildingStats(.SupplyCenter).cost;
            if (ai_money.* >= cost) {
                if (findOpenBuildSpot(base.x, base.y, .SupplyCenter, map_type, building_manager)) |pos| {
                    if (building_manager.addBuilding(buildings.Building.create(pos.x, pos.y, .SupplyCenter, self.faction)) != null) {
                        ai_money.* -= cost;
                        return true;
                    }
                }
            }
        }
        if (!has_barracks) {
            const cost = types.getBuildingStats(.Barracks).cost;
            if (ai_money.* >= cost) {
                if (findOpenBuildSpot(base.x, base.y, .Barracks, map_type, building_manager)) |pos| {
                    if (building_manager.addBuilding(buildings.Building.create(pos.x, pos.y, .Barracks, self.faction)) != null) {
                        ai_money.* -= cost;
                        return true;
                    }
                }
            }
        }
        if (!has_factory) {
            const cost = types.getBuildingStats(.WarFactory).cost;
            if (ai_money.* >= cost + 200) {
                if (findOpenBuildSpot(base.x, base.y, .WarFactory, map_type, building_manager)) |pos| {
                    if (building_manager.addBuilding(buildings.Building.create(pos.x, pos.y, .WarFactory, self.faction)) != null) {
                        ai_money.* -= cost;
                        return true;
                    }
                }
            }
        }

        // 3. Construct Defense Turrets around base based on difficulty
        const max_turrets: usize = switch (self.difficulty) {
            .Easy => 1,
            .Normal => 2,
            .Hard => 3,
        };
        if (turret_count < max_turrets) {
            const t_cost = types.getBuildingStats(.DefenseTurret).cost;
            if (ai_money.* >= t_cost + 400) {
                if (findOpenBuildSpot(base.x, base.y, .DefenseTurret, map_type, building_manager)) |pos| {
                    if (building_manager.addBuilding(buildings.Building.create(pos.x, pos.y, .DefenseTurret, self.faction)) != null) {
                        ai_money.* -= t_cost;
                        return true;
                    }
                }
            }
        }
        return false;
    }

    fn think(
        self: *AIController,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        production_queue: *buildings.ProductionQueue,
        ai_money: *i32,
    ) void {
        if (production_queue.count >= 2 or !unit_manager.hasCapacity()) return;

        var combat_count: usize = 0;
        var worker_count: usize = 0;
        for (unit_manager.units[0..unit_manager.count]) |unit| {
            if (unit.faction == self.faction and unit.is_alive) {
                if (unit.unit_type == .Worker) {
                    worker_count += 1;
                } else {
                    combat_count += 1;
                }
            }
        }

        var cc_idx: ?usize = null;
        var barracks_idx: ?usize = null;
        var factory_idx: ?usize = null;
        for (building_manager.buildings[0..building_manager.count], 0..) |b, i| {
            if (!b.is_alive or b.faction != self.faction) continue;
            switch (b.building_type) {
                .CommandCenter => cc_idx = i,
                .Barracks => barracks_idx = i,
                .WarFactory => factory_idx = i,
                else => {},
            }
        }

        // Maintain at least 1 active worker for real harvesting
        if (worker_count == 0) {
            const producer = cc_idx orelse barracks_idx;
            if (producer) |idx| {
                const w_cost = types.getUnitStats(.Worker, self.faction).cost;
                if (ai_money.* >= w_cost and production_queue.queueUnit(.Worker, self.faction, idx)) {
                    ai_money.* -= w_cost;
                    self.state = .Producing;
                    return;
                }
            }
        }

        // Normal & Hard AI invest surplus credits into War Factory Armor & Weapon upgrades!
        if (self.difficulty != .Easy and factory_idx != null) {
            if (!self.armor_upgraded and ai_money.* >= types.ARMOR_UPGRADE_COST + 1200) {
                ai_money.* -= types.ARMOR_UPGRADE_COST;
                self.armor_upgraded = true;
                for (unit_manager.getUnits()) |*u| {
                    if (u.is_alive and u.faction == self.faction) {
                        const bonus = u.max_health * 0.25;
                        u.max_health += bonus;
                        u.health += bonus;
                    }
                }
            } else if (!self.weapon_upgraded and ai_money.* >= types.WEAPON_UPGRADE_COST + 1400) {
                ai_money.* -= types.WEAPON_UPGRADE_COST;
                self.weapon_upgraded = true;
                for (unit_manager.getUnits()) |*u| {
                    if (u.is_alive and u.faction == self.faction and u.damage > 0) {
                        u.base_damage *= 1.25;
                        u.damage *= 1.25;
                    }
                }
            }
        }

        if (combat_count >= self.max_army) return;

        // Mixed unit composition cycling through infantry, light vehicles, main tanks, and heavy/air
        // Normal & Hard AI dynamically counter enemy aircraft, heavy armor, or infantry swarms!
        const slot = self.build_step % 4;
        self.build_step += 1;

        var enemy_air: usize = 0;
        var enemy_heavy: usize = 0;
        var enemy_inf: usize = 0;
        if (self.difficulty != .Easy) {
            const pf = self.preferred_target_faction orelse self.faction;
            for (unit_manager.units[0..unit_manager.count]) |u| {
                if (!u.is_alive or !types.areEnemies(u.faction, self.faction, pf, self.allied_mode)) continue;
                if (u.is_aircraft) {
                    enemy_air += 1;
                } else if (u.unit_type == .Paladin or u.unit_type == .Overlord) {
                    enemy_heavy += 1;
                } else if (u.unit_type == .Infantry) {
                    enemy_inf += 1;
                }
            }
        }

        var chosen_unit: types.UnitType = .Infantry;
        var producer_idx: ?usize = null;

        if (factory_idx != null and enemy_air >= 2 and (slot == 1 or slot == 3)) {
            // Dynamic Anti-Air counter!
            producer_idx = factory_idx;
            chosen_unit = switch (self.faction) {
                .USA => .Humvee,
                .China => .QuadCannon,
                .GLA => .QuadCannon,
            };
        } else if (factory_idx != null and enemy_heavy >= 2 and slot == 2) {
            // Dynamic Anti-Heavy Armor counter!
            producer_idx = factory_idx;
            chosen_unit = switch (self.faction) {
                .USA => .Paladin,
                .China => .Overlord,
                .GLA => .Scorpion,
            };
        } else if (factory_idx != null and enemy_inf >= 5 and slot == 1) {
            // Dynamic Anti-Infantry counter!
            producer_idx = factory_idx;
            chosen_unit = switch (self.faction) {
                .USA => .Humvee,
                .China => .QuadCannon,
                .GLA => .Technical,
            };
        } else if (slot == 0 and barracks_idx != null) {
            chosen_unit = .Infantry;
            producer_idx = barracks_idx;
        } else if (factory_idx) |f_idx| {
            producer_idx = f_idx;
            chosen_unit = switch (self.faction) {
                .USA => switch (slot) {
                    1 => .Humvee,
                    2 => .Crusader,
                    3 => if (self.difficulty == .Hard) .Comanche else .Paladin,
                    else => .Crusader,
                },
                .China => switch (slot) {
                    1 => .QuadCannon,
                    2 => .Battlemaster,
                    3 => if (self.difficulty == .Easy) .Battlemaster else .Overlord,
                    else => .Battlemaster,
                },
                .GLA => switch (slot) {
                    1 => .Technical,
                    2 => .Scorpion,
                    3 => .QuadCannon,
                    else => .Scorpion,
                },
            };
        } else if (barracks_idx) |b_idx| {
            chosen_unit = .Infantry;
            producer_idx = b_idx;
        }

        if (producer_idx) |idx| {
            const cost = types.getUnitStats(chosen_unit, self.faction).cost;
            if (ai_money.* >= cost) {
                if (production_queue.queueUnit(chosen_unit, self.faction, idx)) {
                    ai_money.* -= cost;
                    self.state = .Producing;
                }
            } else if (barracks_idx) |b_idx| {
                // Fallback to infantry if low on funds
                const inf_cost = types.getUnitStats(.Infantry, self.faction).cost;
                if (ai_money.* >= inf_cost and production_queue.queueUnit(.Infantry, self.faction, b_idx)) {
                    ai_money.* -= inf_cost;
                    self.state = .Producing;
                }
            }
        }
    }

    fn launchAttack(
        self: *AIController,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        nav_grid: ?*const pathing.NavGrid,
    ) void {
        const base = self.getBaseCenter(building_manager);

        // Find target: in 1v2 Allied Team mode ONLY attack player; in FFA alternate between player and nearest rival!
        self.wave_count +%= 1;
        const focus_preferred = self.preferred_target_faction != null and (self.allied_mode or (self.wave_count % 2 == 1));
        const pf = self.preferred_target_faction orelse self.faction;
        var found_target = false;
        var target_x: f32 = types.WORLD_WIDTH * 0.5;
        var target_y: f32 = types.WORLD_HEIGHT * 0.5;
        var best_dist: f32 = 1e9;

        // Priority 0: Target preferred_target_faction (player) Command Center/base
        if (focus_preferred) {
            const pref = self.preferred_target_faction.?;
            for (building_manager.buildings[0..building_manager.count]) |b| {
                if (!b.is_alive or b.faction != pref) continue;
                const weight: f32 = if (b.building_type == .CommandCenter) 0.25 else 1.0;
                const dx = b.centerX() - base.x;
                const dy = b.centerY() - base.y;
                const d = (dx * dx + dy * dy) * weight;
                if (d < best_dist) {
                    best_dist = d;
                    target_x = b.centerX();
                    target_y = b.centerY();
                    found_target = true;
                }
            }
        }

        // Priority 1: Nearest enemy Command Center
        if (!found_target) {
            for (building_manager.buildings[0..building_manager.count]) |b| {
                if (!b.is_alive or !types.areEnemies(b.faction, self.faction, pf, self.allied_mode) or b.building_type != .CommandCenter) continue;
                const dx = b.centerX() - base.x;
                const dy = b.centerY() - base.y;
                const d = dx * dx + dy * dy;
                if (d < best_dist) {
                    best_dist = d;
                    target_x = b.centerX();
                    target_y = b.centerY();
                    found_target = true;
                }
            }
        }

        // Priority 2: Any enemy building
        if (!found_target) {
            for (building_manager.buildings[0..building_manager.count]) |b| {
                if (!b.is_alive or !types.areEnemies(b.faction, self.faction, pf, self.allied_mode)) continue;
                const dx = b.centerX() - base.x;
                const dy = b.centerY() - base.y;
                const d = dx * dx + dy * dy;
                if (d < best_dist) {
                    best_dist = d;
                    target_x = b.centerX();
                    target_y = b.centerY();
                    found_target = true;
                }
            }
        }

        // Priority 3: Nearest enemy unit
        if (!found_target) {
            for (unit_manager.units[0..unit_manager.count]) |u| {
                if (!u.is_alive or !types.areEnemies(u.faction, self.faction, pf, self.allied_mode)) continue;
                const dx = u.x - base.x;
                const dy = u.y - base.y;
                const d = dx * dx + dy * dy;
                if (d < best_dist) {
                    best_dist = d;
                    target_x = u.x;
                    target_y = u.y;
                    found_target = true;
                }
            }
        }

        if (!found_target) return;

        self.last_attack_target_x = target_x;
        self.last_attack_target_y = target_y;
        self.state = .Attacking;

        // Hard AI wave 2+ locates an enemy economy structure (SupplyCenter / PowerPlant) for fast flank raiders!
        var flank_x: f32 = target_x;
        var flank_y: f32 = target_y;
        var has_flank_target = false;
        if (self.difficulty == .Hard and self.wave_count >= 2) {
            var best_econ_d: f32 = 1e9;
            for (building_manager.buildings[0..building_manager.count]) |b| {
                if (!b.is_alive or !types.areEnemies(b.faction, self.faction, pf, self.allied_mode)) continue;
                if (b.building_type != .SupplyCenter and b.building_type != .PowerPlant) continue;
                const dx = b.centerX() - target_x;
                const dy = b.centerY() - target_y;
                const d_from_cc = dx * dx + dy * dy;
                if (d_from_cc > 3600.0 and d_from_cc < best_econ_d) {
                    best_econ_d = d_from_cc;
                    flank_x = b.centerX();
                    flank_y = b.centerY();
                    has_flank_target = true;
                }
            }
        }

        // Count available combat units (never send workers!)
        var combat_units: usize = 0;
        for (unit_manager.units[0..unit_manager.count]) |u| {
            if (u.faction == self.faction and u.is_alive and u.unit_type != .Worker) {
                combat_units += 1;
            }
        }
        // Keep up to 2 home defenders when army has >= 5 units
        const reserve_defenders: usize = if (combat_units >= 5) 2 else 0;
        var skipped: usize = 0;
        var sent_count: usize = 0;

        for (unit_manager.units[0..unit_manager.count]) |*unit| {
            if (unit.faction != self.faction or !unit.is_alive or unit.unit_type == .Worker) continue;
            if (skipped < reserve_defenders) {
                skipped += 1;
                continue;
            }
            const is_fast_raider = unit.unit_type == .Humvee or unit.unit_type == .Technical or unit.unit_type == .Scorpion or unit.unit_type == .Comanche;
            const dest_x = if (has_flank_target and is_fast_raider) flank_x else target_x;
            const dest_y = if (has_flank_target and is_fast_raider) flank_y else target_y;
            const spread_x = @as(f32, @floatFromInt(@mod(@as(i32, @intCast(sent_count)), 4))) * 34.0 - 50.0;
            const spread_y = @as(f32, @floatFromInt(sent_count / 4)) * 34.0 - 20.0;
            if (nav_grid) |grid| {
                unit.moveToPath(grid, dest_x + spread_x, dest_y + spread_y, true);
            } else {
                unit.attackMoveTo(dest_x + spread_x, dest_y + spread_y);
            }
            sent_count += 1;
        }
    }

    fn huntNearbyCrates(
        self: *AIController,
        unit_manager: *units.UnitManager,
        nav_grid: ?*const pathing.NavGrid,
        crate_manager: *const crates.CrateManager,
    ) void {
        const hunt_radius_sq: f32 = 520.0 * 520.0;
        for (crate_manager.crates[0..crate_manager.count]) |c| {
            if (!c.is_active) continue;
            var best_u: ?usize = null;
            var best_d2: f32 = hunt_radius_sq;
            for (unit_manager.units[0..unit_manager.count], 0..) |u, idx| {
                if (!u.is_alive or u.faction != self.faction or u.unit_type == .Worker or u.is_aircraft) continue;
                if (!u.isIdle()) continue;
                const dx = u.x - c.x;
                const dy = u.y - c.y;
                const d2 = dx * dx + dy * dy;
                if (d2 < best_d2) {
                    best_d2 = d2;
                    best_u = idx;
                }
            }
            if (best_u) |u_idx| {
                const u = &unit_manager.units[u_idx];
                if (nav_grid) |grid| {
                    u.moveToPath(grid, c.x, c.y, true);
                } else {
                    u.attackMoveTo(c.x, c.y);
                }
                return; // Dispatch one collector per crate-check tick
            }
        }
    }

    fn retreatWoundedHeavies(
        self: *AIController,
        unit_manager: *units.UnitManager,
        building_manager: *const buildings.BuildingManager,
        nav_grid: ?*const pathing.NavGrid,
    ) void {
        const base = self.getBaseCenter(building_manager);
        for (unit_manager.units[0..unit_manager.count]) |*u| {
            if (!u.is_alive or u.faction != self.faction) continue;
            const is_heavy = u.unit_type == .Paladin or u.unit_type == .Overlord or u.unit_type == .Crusader or u.unit_type == .Battlemaster;
            if (!is_heavy) continue;
            if (u.health >= u.max_health * 0.28) continue;
            const dx = u.x - base.x;
            const dy = u.y - base.y;
            if (dx * dx + dy * dy <= 260.0 * 260.0) continue;
            // Already retreating toward base?
            const tdx = u.target_x - base.x;
            const tdy = u.target_y - base.y;
            if (tdx * tdx + tdy * tdy <= 140.0 * 140.0) continue;
            if (nav_grid) |grid| {
                u.moveToPath(grid, base.x, base.y, false);
            } else {
                u.moveTo(base.x, base.y);
            }
        }
    }

    fn contestOilDerricks(
        self: *AIController,
        unit_manager: *units.UnitManager,
        building_manager: *const buildings.BuildingManager,
        nav_grid: ?*const pathing.NavGrid,
        derrick_manager: *const resources.OilDerrickManager,
    ) void {
        const base = self.getBaseCenter(building_manager);
        var best_idx: ?usize = null;
        var best_dist_sq: f32 = 1e12;
        for (derrick_manager.derricks[0..derrick_manager.count], 0..) |d, i| {
            if (d.owner != null and d.owner.? == self.faction) continue;
            const dx = d.x - base.x;
            const dy = d.y - base.y;
            const d2 = dx * dx + dy * dy;
            if (d2 < best_dist_sq) {
                best_dist_sq = d2;
                best_idx = i;
            }
        }
        const target_idx = best_idx orelse return;
        const derrick = derrick_manager.derricks[target_idx];

        // Dispatch up to 2 idle ground combat units to capture the Oil Derrick
        var sent: usize = 0;
        for (unit_manager.units[0..unit_manager.count]) |*u| {
            if (sent >= 2) break;
            if (!u.is_alive or u.faction != self.faction or u.unit_type == .Worker or u.is_aircraft) continue;
            if (!u.isIdle()) continue;
            if (nav_grid) |grid| {
                u.moveToPath(grid, derrick.x, derrick.y, true);
            } else {
                u.attackMoveTo(derrick.x, derrick.y);
            }
            sent += 1;
        }
    }

    fn defendBase(
        self: *AIController,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        nav_grid: ?*const pathing.NavGrid,
    ) void {
        // Check if any enemy is threatening one of our buildings
        var threat_x: f32 = 0;
        var threat_y: f32 = 0;
        var under_attack = false;
        const defense_radius_sq: f32 = 340.0 * 340.0;

        const pf = self.preferred_target_faction orelse self.faction;
        outer: for (building_manager.buildings[0..building_manager.count]) |b| {
            if (!b.is_alive or b.faction != self.faction) continue;
            for (unit_manager.units[0..unit_manager.count]) |enemy| {
                if (!enemy.is_alive or !types.areEnemies(enemy.faction, self.faction, pf, self.allied_mode)) continue;
                const dx = enemy.x - b.centerX();
                const dy = enemy.y - b.centerY();
                if (dx * dx + dy * dy <= defense_radius_sq) {
                    threat_x = enemy.x;
                    threat_y = enemy.y;
                    under_attack = true;
                    break :outer;
                }
            }
        }

        if (under_attack) {
            self.state = .Defending;
            for (unit_manager.units[0..unit_manager.count]) |*unit| {
                if (unit.faction != self.faction or !unit.is_alive or unit.unit_type == .Worker) continue;
                if (unit.isIdle()) {
                    if (nav_grid) |grid| {
                        unit.moveToPath(grid, threat_x, threat_y, true);
                    } else {
                        unit.attackMoveTo(threat_x, threat_y);
                    }
                }
            }
        }
    }
};

test "AI trains units and excludes workers from attack waves" {
    var ai = AIController.initWithDifficulty(.China, .Hard);
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();
    var pq = buildings.ProductionQueue.init();
    var money: i32 = 3000;

    _ = bm.addBuilding(buildings.Building.create(1500, 1000, .CommandCenter, .China));
    _ = bm.addBuilding(buildings.Building.create(1400, 1000, .WarFactory, .China));
    _ = bm.addBuilding(buildings.Building.create(120, 140, .CommandCenter, .USA));

    const w_idx = um.addUnit(units.Unit.create(1500, 1060, .China, .Worker)).?;
    const t_idx = um.addUnit(units.Unit.create(1450, 1060, .China, .Battlemaster)).?;

    ai.update(2.0, &um, &bm, &pq, &money);
    try std.testing.expect(pq.count > 0);

    ai.update(40.0, &um, &bm, &pq, &money);
    // Worker must NOT be sent to attack USA base
    try std.testing.expectApproxEqAbs(@as(f32, 1500.0), um.units[w_idx].target_x, 1.0);
    // Tank must be sent toward USA CC
    try std.testing.expect(um.units[t_idx].attack_move);
}

test "AI repairs damaged buildings and constructs defense turrets" {
    var ai = AIController.initWithDifficulty(.China, .Normal);
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();
    var pq = buildings.ProductionQueue.init();
    var money: i32 = 3000;

    const cc_idx = bm.addBuilding(buildings.Building.create(1500, 1000, .CommandCenter, .China)).?;
    _ = bm.addBuilding(buildings.Building.create(1400, 1000, .PowerPlant, .China));
    _ = bm.addBuilding(buildings.Building.create(1300, 1000, .Barracks, .China));
    _ = bm.addBuilding(buildings.Building.create(1500, 880, .WarFactory, .China));
    _ = bm.addBuilding(buildings.Building.create(1400, 880, .SupplyCenter, .China));
    bm.buildings[cc_idx].health = 1000;

    ai.update(2.5, &um, &bm, &pq, &money);
    try std.testing.expect(bm.buildings[cc_idx].health > 1000);

    var turrets: usize = 0;
    for (bm.getBuildings()) |b| {
        if (b.is_alive and b.faction == .China and b.building_type == .DefenseTurret) turrets += 1;
    }
    try std.testing.expect(turrets >= 1);
}

test "AI avoids river obstacles when building and dispatches units to capture Oil Derricks" {
    var ai = AIController.initWithDifficulty(.China, .Hard);
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();
    var pq = buildings.ProductionQueue.init();
    var dm = resources.OilDerrickManager.init();
    dm.addDerrick(1140, 1180);
    var money: i32 = 4000;

    // Place base close to Twin Rivers water
    _ = bm.addBuilding(buildings.Building.create(1020, 420, .CommandCenter, .China));
    _ = bm.addBuilding(buildings.Building.create(1140, 420, .PowerPlant, .China));
    _ = bm.addBuilding(buildings.Building.create(1140, 500, .SupplyCenter, .China));
    const tank_idx = um.addUnit(units.Unit.create(1100, 580, .China, .Battlemaster)).?;
    const grid = pathing.NavGrid.buildFromMapAndBuildings(.TwinRivers, &bm);

    ai.oil_timer = 0.0;
    const built = ai.updateWithContext(2.0, .TwinRivers, &um, &bm, &pq, &money, &grid, &dm);
    try std.testing.expect(built);
    // Verify no AI building overlaps Twin Rivers deep water
    for (bm.getBuildings()) |b| {
        if (!b.is_alive) continue;
        try std.testing.expect(!maps.overlapsMapObstacle(.TwinRivers, b.x, b.y, b.width, b.height, 0));
    }
    // Tank should have been dispatched toward the neutral Oil Derrick!
    try std.testing.expect(um.units[tank_idx].attack_move);
    try std.testing.expectApproxEqAbs(@as(f32, 1140.0), um.units[tank_idx].attack_move_x, 1.0);
}

test "Hard AI researches Armor and Weapon upgrades when surplus credits allow" {
    var ai = AIController.initWithDifficulty(.China, .Hard);
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();
    var pq = buildings.ProductionQueue.init();
    var money: i32 = 5000;

    _ = bm.addBuilding(buildings.Building.create(1500, 1000, .CommandCenter, .China));
    _ = bm.addBuilding(buildings.Building.create(1400, 1000, .PowerPlant, .China));
    _ = bm.addBuilding(buildings.Building.create(1400, 900, .SupplyCenter, .China));
    _ = bm.addBuilding(buildings.Building.create(1300, 1000, .Barracks, .China));
    _ = bm.addBuilding(buildings.Building.create(1500, 880, .WarFactory, .China));
    _ = um.addUnit(units.Unit.create(1450, 1060, .China, .Worker));
    const tank_idx = um.addUnit(units.Unit.create(1420, 1060, .China, .Battlemaster)).?;
    const orig_hp = um.units[tank_idx].max_health;
    const orig_dmg = um.units[tank_idx].damage;

    ai.update(2.0, &um, &bm, &pq, &money);
    try std.testing.expect(ai.armor_upgraded);
    try std.testing.expectApproxEqAbs(orig_hp * 1.25, um.units[tank_idx].max_health, 0.5);

    pq.count = 0; // Allow next think cycle
    ai.update(2.0, &um, &bm, &pq, &money);
    try std.testing.expect(ai.weapon_upgraded);
    try std.testing.expectApproxEqAbs(orig_dmg * 1.25, um.units[tank_idx].damage, 0.5);
}

test "AI dynamically counters enemy air, hunts nearby crates, and retreats wounded heavies" {
    var ai = AIController.initWithDifficulty(.China, .Hard);
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();
    var pq = buildings.ProductionQueue.init();
    var cm = crates.CrateManager.init();
    var money: i32 = 1600;

    _ = bm.addBuilding(buildings.Building.create(1500, 1000, .CommandCenter, .China));
    _ = bm.addBuilding(buildings.Building.create(1400, 1000, .PowerPlant, .China));
    _ = bm.addBuilding(buildings.Building.create(1400, 900, .SupplyCenter, .China));
    _ = bm.addBuilding(buildings.Building.create(1300, 1000, .Barracks, .China));
    _ = bm.addBuilding(buildings.Building.create(1500, 880, .WarFactory, .China));
    _ = um.addUnit(units.Unit.create(1460, 1040, .China, .Worker));

    // Enemy USA deploys 2 Comanche helicopters -> China AI must counter with QuadCannon!
    _ = um.addUnit(units.Unit.create(400, 400, .USA, .Comanche));
    _ = um.addUnit(units.Unit.create(440, 400, .USA, .Comanche));
    ai.build_step = 1; // Anti-air counter slot

    // Idle China tank near a Cash crate & critically wounded Overlord far from base
    const hunter_idx = um.addUnit(units.Unit.create(900, 700, .China, .Battlemaster)).?;
    const wounded_idx = um.addUnit(units.Unit.create(600, 500, .China, .Overlord)).?;
    um.units[wounded_idx].health = um.units[wounded_idx].max_health * 0.2;
    _ = cm.spawnCrate(1020, 700, .Cash);
    ai.crate_timer = 0.0;

    _ = ai.updateWithWorld(2.0, .DesertFury, &um, &bm, &pq, &money, null, null, &cm);
    try std.testing.expect(pq.count >= 1);
    try std.testing.expectEqual(types.UnitType.QuadCannon, pq.items[0].unit_type);
    // Idle hunter dispatched to crate!
    try std.testing.expectApproxEqAbs(@as(f32, 1020.0), um.units[hunter_idx].attack_move_x, 1.0);
    // Wounded Overlord ordered back toward China base center (~1548, 1042)!
    try std.testing.expect(um.units[wounded_idx].target_x > 1450.0);
}
