// Combat system module (projectiles, unit-vs-unit, unit-vs-building, turrets, counters)
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");
const buildings = @import("buildings.zig");
const pathing = @import("pathing.zig");

pub const MAX_PROJECTILES = 192;

pub const Projectile = struct {
    x: f32,
    y: f32,
    prev_x: f32,
    prev_y: f32,
    target_x: f32,
    target_y: f32,
    speed: f32,
    damage: f32,
    splash_radius: f32,
    kind: types.ProjectileKind,
    faction: types.Faction,
    attacker_unit_idx: ?usize,
    target_unit_idx: ?usize,
    target_building_idx: ?usize,
    is_active: bool,
    is_flank: bool = false,
    lifetime: f32,
};

pub const CombatEventKind = enum {
    WeaponFired,
    UnitHit,
    FlankHit,
    UnitDestroyed,
    BuildingDestroyed,
    UnitPromoted,
    BaseUnderAttack,
    LaserIntercept,
    SalvageBonus,
};

pub const CombatEvent = struct {
    kind: CombatEventKind,
    x: f32,
    y: f32,
    x2: f32 = 0,
    y2: f32 = 0,
    radius: f32,
    faction: types.Faction,
    projectile_kind: types.ProjectileKind = .Bullet,
};

pub const MAX_COMBAT_EVENTS = 64;

pub const CombatSystem = struct {
    projectiles: [MAX_PROJECTILES]Projectile,
    projectile_count: usize,
    events: [MAX_COMBAT_EVENTS]CombatEvent,
    event_count: usize,

    pub fn init() CombatSystem {
        return CombatSystem{
            .projectiles = undefined,
            .projectile_count = 0,
            .events = undefined,
            .event_count = 0,
        };
    }

    pub fn clearEvents(self: *CombatSystem) void {
        self.event_count = 0;
    }

    fn emitEvent(self: *CombatSystem, ev: CombatEvent) void {
        if (self.event_count < MAX_COMBAT_EVENTS) {
            self.events[self.event_count] = ev;
            self.event_count += 1;
        }
    }

    pub fn spawnProjectile(self: *CombatSystem, proj: Projectile) void {
        if (self.projectile_count < MAX_PROJECTILES) {
            self.projectiles[self.projectile_count] = proj;
            self.projectile_count += 1;
            return;
        }
        // Replace oldest inactive or slot 0
        for (0..self.projectile_count) |i| {
            if (!self.projectiles[i].is_active) {
                self.projectiles[i] = proj;
                return;
            }
        }
    }

    // Rock-paper-scissors armor/counter multipliers
    pub fn getDamageMultiplier(attacker_type: types.UnitType, target_type: types.UnitType) f32 {
        return switch (attacker_type) {
            .Infantry => switch (target_type) {
                .Overlord, .Paladin => 0.45,
                .Crusader, .Battlemaster, .Scorpion => 0.65,
                .Infantry, .Worker => 1.15,
                else => 1.0,
            },
            .Humvee, .Technical, .QuadCannon => switch (target_type) {
                .Infantry, .Worker, .Comanche => 1.45,
                .Overlord, .Paladin => 0.55,
                else => 0.9,
            },
            .Crusader, .Battlemaster, .Scorpion => switch (target_type) {
                .Crusader, .Battlemaster, .Scorpion, .Humvee, .Technical => 1.25,
                .Infantry => 0.85,
                .Comanche => 0.5,
                else => 1.0,
            },
            .Paladin, .Overlord => switch (target_type) {
                .Crusader, .Battlemaster, .Scorpion, .Paladin, .Overlord => 1.3,
                .Infantry => 1.1,
                else => 1.0,
            },
            .Comanche => switch (target_type) {
                .QuadCannon => 0.75,
                .Crusader, .Battlemaster, .Overlord, .Paladin => 1.25,
                else => 1.1,
            },
            else => 1.0,
        };
    }

    pub fn getBuildingDamageMultiplier(attacker_type: types.UnitType) f32 {
        return switch (attacker_type) {
            .Overlord, .Paladin => 1.45,
            .Crusader, .Battlemaster, .Scorpion, .Comanche => 1.25,
            .Infantry => 0.85,
            else => 1.0,
        };
    }

    /// Authentic directional rear-armor flanking multiplier (+35% damage to armored ground vehicles hit from behind).
    pub fn getDirectionalArmorMultiplier(attacker_x: f32, attacker_y: f32, target: *const units.Unit) f32 {
        if (target.unit_type == .Infantry or target.unit_type == .Worker or target.is_aircraft) return 1.0;
        const dx = target.x - attacker_x;
        const dy = target.y - attacker_y;
        const len = @sqrt(dx * dx + dy * dy);
        if (len < 1.0) return 1.0;
        const dir_x = dx / len;
        const dir_y = dy / len;
        const fwd_x = @cos(target.angle);
        const fwd_y = @sin(target.angle);
        // When attacker fires along the same direction the target is facing, the shot strikes the target's rear armor!
        const dot = dir_x * fwd_x + dir_y * fwd_y;
        return if (dot > 0.45) 1.35 else 1.0;
    }

    /// Full combat step: unit targeting (units + buildings), defense turrets, projectile flight & impact
    pub fn step(
        self: *CombatSystem,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        dt: f32,
        player_faction: types.Faction,
    ) void {
        self.stepWithNav(unit_manager, building_manager, dt, player_faction, null);
    }

    pub fn stepWithNav(
        self: *CombatSystem,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        dt: f32,
        player_faction: types.Faction,
        nav_grid: ?*const pathing.NavGrid,
    ) void {
        self.stepWithOptions(unit_manager, building_manager, dt, player_faction, nav_grid, false);
    }

    pub fn stepWithOptions(
        self: *CombatSystem,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        dt: f32,
        player_faction: types.Faction,
        nav_grid: ?*const pathing.NavGrid,
        ai_allied: bool,
    ) void {
        self.clearEvents();
        const all_units = unit_manager.getUnits();
        const all_buildings = building_manager.getBuildings();

        // 0. Signature Faction Doctrines: China Horde Bonus, Overlord Propaganda Aura & Paladin Point-Defense Laser
        for (all_units, 0..) |*unit, i| {
            if (!unit.is_alive) continue;
            unit.has_horde_bonus = false;
            if (unit.faction == .China and unit.unit_type != .Worker) {
                var nearby_china: usize = 0;
                for (all_units) |other| {
                    if (!other.is_alive or other.faction != .China or other.unit_type == .Worker) continue;
                    const dx = other.x - unit.x;
                    const dy = other.y - unit.y;
                    if (dx * dx + dy * dy <= 120.0 * 120.0) {
                        nearby_china += 1;
                        if (nearby_china >= 4) {
                            unit.has_horde_bonus = true;
                            break;
                        }
                    }
                }
            }
            if (unit.unit_type == .Overlord) {
                for (all_units, 0..) |*ally, j| {
                    if (i == j or !ally.is_alive or ally.faction != unit.faction or ally.health >= ally.max_health) continue;
                    if (unit.distanceTo(ally) <= 135.0) {
                        ally.health = @min(ally.max_health, ally.health + 6.0 * dt);
                    }
                }
            } else if (unit.unit_type == .Paladin and unit.pdl_timer <= 0) {
                for (self.projectiles[0..self.projectile_count]) |*p| {
                    if (!p.is_active or !types.areEnemies(p.faction, unit.faction, player_faction, ai_allied) or p.kind != .Rocket) continue;
                    const dx = p.x - unit.x;
                    const dy = p.y - unit.y;
                    if (dx * dx + dy * dy <= 115.0 * 115.0) {
                        p.is_active = false;
                        unit.pdl_timer = 1.8;
                        self.emitEvent(.{
                            .kind = .LaserIntercept,
                            .x = unit.x,
                            .y = unit.y,
                            .x2 = p.x,
                            .y2 = p.y,
                            .radius = 12,
                            .faction = unit.faction,
                        });
                        break;
                    }
                }
            }
        }

        // 1. Unit combat & target chasing
        for (all_units, 0..) |*unit, i| {
            if (!unit.is_alive or unit.damage <= 0) continue;

            // Validate forced targets
            if (unit.forced_target_unit) |ftu| {
                if (ftu >= all_units.len or !all_units[ftu].is_alive or !types.areEnemies(all_units[ftu].faction, unit.faction, player_faction, ai_allied)) {
                    unit.forced_target_unit = null;
                }
            }
            if (unit.forced_target_building) |ftb| {
                if (ftb >= all_buildings.len or !all_buildings[ftb].is_alive or !types.areEnemies(all_buildings[ftb].faction, unit.faction, player_faction, ai_allied)) {
                    unit.forced_target_building = null;
                }
            }

            // Forced target handling (chase if out of range, shoot if in range)
            if (unit.forced_target_unit) |target_idx| {
                const target = &all_units[target_idx];
                const dist = unit.distanceTo(target);
                if (dist <= unit.attack_range) {
                    unit.target_x = unit.x;
                    unit.target_y = unit.y;
                    unit.waypoint_count = 0;
                    unit.facePoint(target.x, target.y);
                    if (unit.canAttack()) {
                        self.fireUnitAtUnit(unit, i, target, target_idx);
                    }
                } else if (nav_grid != null and !unit.is_aircraft and !nav_grid.?.hasLineOfSight(unit.x, unit.y, target.x, target.y)) {
                    if (unit.waypoint_count == 0 or unit.waypoint_idx >= unit.waypoint_count) {
                        const saved = target_idx;
                        unit.moveToPath(nav_grid.?, target.x, target.y, false);
                        unit.forced_target_unit = saved;
                    }
                } else {
                    unit.waypoint_count = 0;
                    unit.target_x = target.x;
                    unit.target_y = target.y;
                }
                continue;
            }

            if (unit.forced_target_building) |bld_idx| {
                const target_bld = &all_buildings[bld_idx];
                const dist = target_bld.distanceToPoint(unit.x, unit.y);
                if (dist <= unit.attack_range) {
                    unit.target_x = unit.x;
                    unit.target_y = unit.y;
                    unit.waypoint_count = 0;
                    unit.facePoint(target_bld.centerX(), target_bld.centerY());
                    if (unit.canAttack()) {
                        self.fireUnitAtBuilding(unit, i, target_bld, bld_idx);
                    }
                } else if (unit.waypoint_count == 0 or unit.waypoint_idx >= unit.waypoint_count) {
                    unit.target_x = target_bld.centerX();
                    unit.target_y = target_bld.centerY();
                }
                continue;
            }

            // Auto-acquire nearest enemy unit within attack range (prioritize armed combat threats over unarmed workers!)
            var best_unit: ?usize = null;
            var best_unit_dist: f32 = unit.attack_range;
            var best_is_armed = false;
            for (all_units, 0..) |*other, j| {
                if (i == j or !other.is_alive or !types.areEnemies(other.faction, unit.faction, player_faction, ai_allied)) continue;
                const d = unit.distanceTo(other);
                if (d >= unit.attack_range) continue;
                const armed = other.damage > 0;
                if (best_unit == null or (armed and !best_is_armed) or (armed == best_is_armed and d < best_unit_dist)) {
                    best_unit_dist = d;
                    best_unit = j;
                    best_is_armed = armed;
                }
            }

            if (best_unit) |target_idx| {
                const target = &all_units[target_idx];
                if (unit.attack_move) {
                    // Pause to engage on attack-move
                    unit.target_x = unit.x;
                    unit.target_y = unit.y;
                }
                unit.facePoint(target.x, target.y);
                if (unit.canAttack()) {
                    self.fireUnitAtUnit(unit, i, target, target_idx);
                }
                continue;
            }

            // Auto-acquire nearest enemy building within attack range (prioritize Defense Turrets first!)
            var best_bld: ?usize = null;
            var best_bld_dist: f32 = unit.attack_range;
            var best_is_turret = false;
            for (all_buildings, 0..) |*bld, b_idx| {
                if (!bld.is_alive or !types.areEnemies(bld.faction, unit.faction, player_faction, ai_allied)) continue;
                const d = bld.distanceToPoint(unit.x, unit.y);
                if (d >= unit.attack_range) continue;
                const is_turret = bld.building_type == .DefenseTurret;
                if (best_bld == null or (is_turret and !best_is_turret) or (is_turret == best_is_turret and d < best_bld_dist)) {
                    best_bld_dist = d;
                    best_bld = b_idx;
                    best_is_turret = is_turret;
                }
            }

            if (best_bld) |bld_idx| {
                const target_bld = &all_buildings[bld_idx];
                if (unit.attack_move) {
                    unit.target_x = unit.x;
                    unit.target_y = unit.y;
                }
                unit.facePoint(target_bld.centerX(), target_bld.centerY());
                if (unit.canAttack()) {
                    self.fireUnitAtBuilding(unit, i, target_bld, bld_idx);
                }
                continue;
            }

            // If on attack-move and no target in weapon range, resume advancing or pursue sight targets
            if (unit.attack_move) {
                var sight_enemy: ?usize = null;
                var sight_dist: f32 = unit.vision_range;
                for (all_units, 0..) |*other, j| {
                    if (!other.is_alive or !types.areEnemies(other.faction, unit.faction, player_faction, ai_allied)) continue;
                    const d = unit.distanceTo(other);
                    if (d < sight_dist) {
                        if (nav_grid) |grid| {
                            if (!unit.is_aircraft and !grid.hasLineOfSight(unit.x, unit.y, other.x, other.y)) continue;
                        }
                        sight_dist = d;
                        sight_enemy = j;
                    }
                }
                if (sight_enemy) |e_idx| {
                    unit.target_x = all_units[e_idx].x;
                    unit.target_y = all_units[e_idx].y;
                } else if (unit.waypoint_count > 0 and unit.waypoint_idx < unit.waypoint_count) {
                    unit.target_x = unit.waypoints[unit.waypoint_idx][0];
                    unit.target_y = unit.waypoints[unit.waypoint_idx][1];
                } else {
                    unit.target_x = unit.attack_move_x;
                    unit.target_y = unit.attack_move_y;
                }
            } else if (unit.isIdle() and !unit.hold_position) {
                // Idle guard: chase enemies slightly beyond range (skipped when holding position or blocked by river/walls!)
                const guard_range = @min(unit.vision_range, unit.attack_range * 1.45);
                var guard_target: ?usize = null;
                var guard_dist: f32 = guard_range;
                for (all_units, 0..) |*other, j| {
                    if (!other.is_alive or !types.areEnemies(other.faction, unit.faction, player_faction, ai_allied)) continue;
                    const d = unit.distanceTo(other);
                    if (d < guard_dist) {
                        if (nav_grid) |grid| {
                            if (!unit.is_aircraft and !grid.hasLineOfSight(unit.x, unit.y, other.x, other.y)) continue;
                        }
                        guard_dist = d;
                        guard_target = j;
                    }
                }
                if (guard_target) |e_idx| {
                    unit.target_x = all_units[e_idx].x;
                    unit.target_y = all_units[e_idx].y;
                }
            }
        }

        // 2. Defense Turret combat (automated base defenses!)
        const usa_powered = building_manager.calculatePower(.USA).net >= 0;
        const china_powered = building_manager.calculatePower(.China).net >= 0;

        for (all_buildings) |*bld| {
            if (!bld.is_alive) continue;
            if (bld.hit_flash > 0) {
                bld.hit_flash = @max(0.0, bld.hit_flash - dt);
            }
            if (bld.building_type != .DefenseTurret) continue;
            if (bld.attack_timer > 0) {
                bld.attack_timer = @max(0.0, bld.attack_timer - dt);
            }
            // GLA Stinger Site needs no power; USA Patriot & China Gattling require power
            const has_power = switch (bld.faction) {
                .USA => usa_powered,
                .China => china_powered,
                .GLA => true,
            };
            if (!has_power) continue;

            const turret_range: f32 = 250.0;
            const cx = bld.centerX();
            const cy = bld.centerY();

            var best_target: ?usize = null;
            var best_dist: f32 = turret_range;
            for (all_units, 0..) |*other, j| {
                if (!other.is_alive or !types.areEnemies(other.faction, bld.faction, player_faction, ai_allied)) continue;
                const d = other.distanceToPoint(cx, cy);
                if (d < best_dist) {
                    best_dist = d;
                    best_target = j;
                }
            }

            if (best_target) |t_idx| {
                const target = &all_units[t_idx];
                bld.turret_angle = std.math.atan2(target.y - cy, target.x - cx);
                if (bld.attack_timer <= 0) {
                    bld.attack_timer = switch (bld.faction) {
                        .USA => 0.85,
                        .China => 0.35,
                        .GLA => 0.75,
                    };
                    const kind: types.ProjectileKind = switch (bld.faction) {
                        .USA => .Rocket,
                        .China => .Bullet,
                        .GLA => .Rocket,
                    };
                    const dmg: f32 = switch (bld.faction) {
                        .USA => 32.0,
                        .China => 15.0,
                        .GLA => 26.0,
                    };
                    self.spawnProjectile(.{
                        .x = cx,
                        .y = cy,
                        .prev_x = cx,
                        .prev_y = cy,
                        .target_x = target.x,
                        .target_y = target.y,
                        .speed = 460.0,
                        .damage = dmg,
                        .splash_radius = if (kind == .Rocket) 16.0 else 0.0,
                        .kind = kind,
                        .faction = bld.faction,
                        .attacker_unit_idx = null,
                        .target_unit_idx = t_idx,
                        .target_building_idx = null,
                        .is_active = true,
                        .lifetime = 1.5,
                    });
                    self.emitEvent(.{ .kind = .WeaponFired, .x = cx, .y = cy, .radius = 8, .faction = bld.faction, .projectile_kind = kind });
                }
            }
        }

        // 3. Update projectiles & resolve hits
        self.updateProjectiles(unit_manager, building_manager, dt, player_faction, ai_allied);
    }

    fn fireUnitAtUnit(self: *CombatSystem, unit: *units.Unit, unit_idx: usize, target: *const units.Unit, target_idx: usize) void {
        unit.attack(target_idx);
        const stats = types.getUnitStats(unit.unit_type, unit.faction);
        const mult = getDamageMultiplier(unit.unit_type, target.unit_type);
        const armor_mult = getDirectionalArmorMultiplier(unit.x, unit.y, target);
        const proj_speed: f32 = switch (stats.projectile) {
            .Laser => 950.0,
            .Bullet => 640.0,
            .Shell => 430.0,
            .Rocket => 380.0,
        };
        const muzzle_x = unit.x + @cos(unit.angle) * (unit.size * 0.5);
        const muzzle_y = unit.y + @sin(unit.angle) * (unit.size * 0.5);
        self.spawnProjectile(.{
            .x = muzzle_x,
            .y = muzzle_y,
            .prev_x = muzzle_x,
            .prev_y = muzzle_y,
            .target_x = target.x,
            .target_y = target.y,
            .speed = proj_speed,
            .damage = unit.damage * mult * armor_mult,
            .splash_radius = stats.splash_radius,
            .kind = stats.projectile,
            .faction = unit.faction,
            .attacker_unit_idx = unit_idx,
            .target_unit_idx = target_idx,
            .target_building_idx = null,
            .is_active = true,
            .is_flank = armor_mult > 1.05,
            .lifetime = 2.0,
        });
        self.emitEvent(.{ .kind = .WeaponFired, .x = muzzle_x, .y = muzzle_y, .radius = 6, .faction = unit.faction, .projectile_kind = stats.projectile });
    }

    fn fireUnitAtBuilding(self: *CombatSystem, unit: *units.Unit, unit_idx: usize, target: *const buildings.Building, bld_idx: usize) void {
        unit.attackBuilding(bld_idx);
        const stats = types.getUnitStats(unit.unit_type, unit.faction);
        const mult = getBuildingDamageMultiplier(unit.unit_type);
        const proj_speed: f32 = switch (stats.projectile) {
            .Laser => 950.0,
            .Bullet => 640.0,
            .Shell => 430.0,
            .Rocket => 380.0,
        };
        const muzzle_x = unit.x + @cos(unit.angle) * (unit.size * 0.5);
        const muzzle_y = unit.y + @sin(unit.angle) * (unit.size * 0.5);
        self.spawnProjectile(.{
            .x = muzzle_x,
            .y = muzzle_y,
            .prev_x = muzzle_x,
            .prev_y = muzzle_y,
            .target_x = target.centerX(),
            .target_y = target.centerY(),
            .speed = proj_speed,
            .damage = unit.damage * mult,
            .splash_radius = stats.splash_radius,
            .kind = stats.projectile,
            .faction = unit.faction,
            .attacker_unit_idx = unit_idx,
            .target_unit_idx = null,
            .target_building_idx = bld_idx,
            .is_active = true,
            .lifetime = 2.0,
        });
        self.emitEvent(.{ .kind = .WeaponFired, .x = muzzle_x, .y = muzzle_y, .radius = 6, .faction = unit.faction, .projectile_kind = stats.projectile });
    }

    fn updateProjectiles(
        self: *CombatSystem,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        dt: f32,
        player_faction: types.Faction,
        ai_allied: bool,
    ) void {
        var idx: usize = 0;
        while (idx < self.projectile_count) {
            var p = &self.projectiles[idx];
            if (!p.is_active) {
                self.removeProjectile(idx);
                continue;
            }

            p.lifetime -= dt;
            if (p.lifetime <= 0) {
                self.removeProjectile(idx);
                continue;
            }

            // Track moving target if still alive
            if (p.target_unit_idx) |t_idx| {
                if (unit_manager.getUnit(t_idx)) |tu| {
                    if (tu.is_alive) {
                        p.target_x = tu.x;
                        p.target_y = tu.y;
                    }
                }
            }

            p.prev_x = p.x;
            p.prev_y = p.y;

            const dx = p.target_x - p.x;
            const dy = p.target_y - p.y;
            const dist = @sqrt(dx * dx + dy * dy);
            const step_dist = p.speed * dt;

            if (dist <= step_dist + 6.0) {
                // Impact!
                p.x = p.target_x;
                p.y = p.target_y;
                self.applyImpact(p, unit_manager, building_manager, player_faction, ai_allied);
                self.removeProjectile(idx);
                continue;
            } else {
                p.x += (dx / dist) * step_dist;
                p.y += (dy / dist) * step_dist;
            }
            idx += 1;
        }
    }

    fn creditUnitKill(
        self: *CombatSystem,
        p: *const Projectile,
        victim_type: types.UnitType,
        victim_x: f32,
        victim_y: f32,
        unit_manager: *units.UnitManager,
    ) void {
        if (p.attacker_unit_idx) |a_idx| {
            if (unit_manager.getUnit(a_idx)) |attacker| {
                if (attacker.is_alive) {
                    if (attacker.addKill()) {
                        self.emitEvent(.{ .kind = .UnitPromoted, .x = attacker.x, .y = attacker.y, .radius = 18, .faction = attacker.faction });
                    }
                    // Authentic GLA Vehicle Auto-Salvage on enemy vehicle kills!
                    const is_gla_veh = attacker.faction == .GLA and
                        (attacker.unit_type == .Technical or attacker.unit_type == .Scorpion or attacker.unit_type == .QuadCannon);
                    const victim_is_veh = victim_type != .Infantry and victim_type != .Worker;
                    if (is_gla_veh and victim_is_veh) {
                        attacker.health = @min(attacker.max_health, attacker.health + 15.0);
                        self.emitEvent(.{ .kind = .SalvageBonus, .x = victim_x, .y = victim_y, .radius = 16, .faction = attacker.faction });
                    }
                }
            }
        }
    }

    fn applyImpact(
        self: *CombatSystem,
        p: *const Projectile,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
        player_faction: types.Faction,
        ai_allied: bool,
    ) void {
        if (p.target_unit_idx) |t_idx| {
            if (unit_manager.getUnit(t_idx)) |target| {
                if (target.is_alive and types.areEnemies(target.faction, p.faction, player_faction, ai_allied)) {
                    const died = target.takeDamage(p.damage);
                    if (p.is_flank) {
                        self.emitEvent(.{ .kind = .FlankHit, .x = target.x, .y = target.y, .radius = 12, .faction = p.faction });
                    }
                    if (died) {
                        self.emitEvent(.{ .kind = .UnitDestroyed, .x = target.x, .y = target.y, .radius = target.size * 1.15, .faction = target.faction });
                        self.creditUnitKill(p, target.unit_type, target.x, target.y, unit_manager);
                    } else {
                        self.emitEvent(.{ .kind = .UnitHit, .x = target.x, .y = target.y, .radius = 8, .faction = target.faction });
                    }
                }
            }
        } else if (p.target_building_idx) |b_idx| {
            if (building_manager.getBuilding(b_idx)) |bld| {
                if (bld.is_alive and types.areEnemies(bld.faction, p.faction, player_faction, ai_allied)) {
                    if (bld.faction == player_faction) {
                        self.emitEvent(.{ .kind = .BaseUnderAttack, .x = bld.centerX(), .y = bld.centerY(), .radius = 30, .faction = bld.faction });
                    }
                    const destroyed = bld.takeDamage(p.damage);
                    if (destroyed) {
                        self.emitEvent(.{ .kind = .BuildingDestroyed, .x = bld.centerX(), .y = bld.centerY(), .radius = @max(bld.width, bld.height) * 0.85, .faction = bld.faction });
                        // Signature GLA Hole Ambush: 2 Rebels emerge from destroyed GLA production structures!
                        if (bld.faction == .GLA and (bld.building_type == .CommandCenter or bld.building_type == .Barracks or bld.building_type == .WarFactory)) {
                            _ = unit_manager.addUnit(units.Unit.create(bld.centerX() - 18.0, bld.centerY(), .GLA, .Infantry));
                            _ = unit_manager.addUnit(units.Unit.create(bld.centerX() + 18.0, bld.centerY(), .GLA, .Infantry));
                        }
                        if (p.attacker_unit_idx) |a_idx| {
                            if (unit_manager.getUnit(a_idx)) |attacker| {
                                if (attacker.is_alive and attacker.addKill()) {
                                    self.emitEvent(.{ .kind = .UnitPromoted, .x = attacker.x, .y = attacker.y, .radius = 18, .faction = attacker.faction });
                                }
                            }
                        }
                    } else {
                        self.emitEvent(.{ .kind = .UnitHit, .x = p.x, .y = p.y, .radius = 10, .faction = bld.faction });
                    }
                }
            }
        }

        // Splash damage to nearby enemy units (also awards veterancy & salvage on kills!)
        if (p.splash_radius > 0) {
            for (unit_manager.getUnits(), 0..) |*u, u_idx| {
                if (!u.is_alive or !types.areEnemies(u.faction, p.faction, player_faction, ai_allied)) continue;
                if (p.target_unit_idx != null and p.target_unit_idx.? == u_idx) continue;
                const d = u.distanceToPoint(p.x, p.y);
                if (d <= p.splash_radius) {
                    const falloff = 1.0 - (d / p.splash_radius) * 0.5;
                    if (u.takeDamage(p.damage * 0.45 * falloff)) {
                        self.emitEvent(.{ .kind = .UnitDestroyed, .x = u.x, .y = u.y, .radius = u.size, .faction = u.faction });
                        self.creditUnitKill(p, u.unit_type, u.x, u.y, unit_manager);
                    }
                }
            }
        }
    }

    fn removeProjectile(self: *CombatSystem, idx: usize) void {
        if (idx < self.projectile_count - 1) {
            self.projectiles[idx] = self.projectiles[self.projectile_count - 1];
        }
        self.projectile_count -= 1;
    }

    // Count alive units by faction
    pub fn countFactionUnits(unit_manager: *const units.UnitManager, faction: types.Faction) usize {
        return unit_manager.aliveCountForFaction(faction);
    }
};

test "units can target, damage, and destroy enemy buildings via projectiles" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    const tank_idx = um.addUnit(units.Unit.create(200, 200, .USA, .Overlord)).?;
    const bld_idx = bm.addBuilding(buildings.Building.create(260, 180, .PowerPlant, .China)).?;
    um.units[tank_idx].setForcedTargetBuilding(bld_idx);

    // Simulate 25 seconds of combat
    var t: usize = 0;
    while (t < 250) : (t += 1) {
        um.units[tank_idx].update(0.1);
        cs.step(&um, &bm, 0.1, .USA);
    }

    try std.testing.expect(!bm.buildings[bld_idx].is_alive);
    try std.testing.expectEqual(@as(f32, 0), bm.buildings[bld_idx].health);
}

test "defense turret fires at incoming enemy units when powered" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    _ = bm.addBuilding(buildings.Building.create(100, 100, .PowerPlant, .USA));
    _ = bm.addBuilding(buildings.Building.create(200, 200, .DefenseTurret, .USA));
    const enemy_idx = um.addUnit(units.Unit.create(320, 220, .China, .Infantry)).?;

    var t: usize = 0;
    while (t < 80) : (t += 1) {
        um.units[enemy_idx].update(0.1);
        cs.step(&um, &bm, 0.1, .USA);
    }

    try std.testing.expect(!um.units[enemy_idx].is_alive);
}

test "hold position unit does not chase out-of-range enemies" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    const guard_idx = um.addUnit(units.Unit.create(200, 200, .USA, .Crusader)).?;
    um.units[guard_idx].toggleHoldPosition();
    // Place enemy just beyond attack_range (165) but within guard_range (~210)
    _ = um.addUnit(units.Unit.create(395, 200, .China, .Infantry));

    cs.step(&um, &bm, 0.1, .USA);
    um.units[guard_idx].update(0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 200.0), um.units[guard_idx].x, 0.01);
}

test "Paladin point-defense laser intercepts incoming enemy rockets" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    const pal_idx = um.addUnit(units.Unit.create(300, 300, .USA, .Paladin)).?;
    cs.spawnProjectile(.{
        .x = 380,
        .y = 300,
        .prev_x = 390,
        .prev_y = 300,
        .target_x = 300,
        .target_y = 300,
        .speed = 380,
        .damage = 40,
        .splash_radius = 14,
        .kind = .Rocket,
        .faction = .GLA,
        .attacker_unit_idx = null,
        .target_unit_idx = pal_idx,
        .target_building_idx = null,
        .is_active = true,
        .lifetime = 2.0,
    });

    cs.step(&um, &bm, 0.05, .USA);
    try std.testing.expectEqual(@as(usize, 0), cs.projectile_count);
    try std.testing.expect(um.units[pal_idx].pdl_timer > 0);
    try std.testing.expect(cs.event_count >= 1);
    try std.testing.expectEqual(CombatEventKind.LaserIntercept, cs.events[0].kind);
}

test "Overlord propaganda aura heals nearby friendly units" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    _ = um.addUnit(units.Unit.create(400, 400, .China, .Overlord));
    const ally_idx = um.addUnit(units.Unit.create(460, 400, .China, .Battlemaster)).?;
    um.units[ally_idx].health = 80;

    cs.step(&um, &bm, 1.0, .China);
    try std.testing.expect(um.units[ally_idx].health > 85.0);
}

test "splash damage kills credit attacker with kills and veterancy" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    const ovl_idx = um.addUnit(units.Unit.create(200, 200, .China, .Overlord)).?;
    const e1 = um.addUnit(units.Unit.create(320, 200, .USA, .Infantry)).?;
    const e2 = um.addUnit(units.Unit.create(332, 200, .USA, .Infantry)).?;
    um.units[e1].health = 5;
    um.units[e2].health = 5;

    cs.step(&um, &bm, 0.05, .China);
    var t: usize = 0;
    while (t < 20) : (t += 1) {
        cs.step(&um, &bm, 0.05, .China);
    }
    try std.testing.expect(!um.units[e1].is_alive and !um.units[e2].is_alive);
    try std.testing.expect(um.units[ovl_idx].kills >= 2);
    try std.testing.expect(um.units[ovl_idx].veterancy >= 1);
}

test "smart targeting prioritizes armed threats over workers and defense turrets over passive buildings" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    const tank_idx = um.addUnit(units.Unit.create(200, 200, .USA, .Crusader)).?;
    // Unarmed worker is closer (60px) than armed enemy tank (120px)
    const worker_idx = um.addUnit(units.Unit.create(260, 200, .China, .Worker)).?;
    const armed_idx = um.addUnit(units.Unit.create(320, 200, .China, .Battlemaster)).?;

    cs.step(&um, &bm, 0.05, .USA);
    try std.testing.expectEqual(@as(?usize, armed_idx), um.units[tank_idx].target_unit);

    // Clear enemy units; place passive PowerPlant closer than DefenseTurret
    um.units[worker_idx].is_alive = false;
    um.units[armed_idx].is_alive = false;
    um.units[tank_idx].attack_timer = 0;
    _ = bm.addBuilding(buildings.Building.create(240, 180, .PowerPlant, .China));
    const turret_idx = bm.addBuilding(buildings.Building.create(300, 180, .DefenseTurret, .China)).?;

    cs.step(&um, &bm, 0.05, .USA);
    try std.testing.expectEqual(@as(?usize, turret_idx), um.units[tank_idx].target_building);
}

test "Team2v1 alliance prevents AI factions from firing on each other while engaging player" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    const chi_idx = um.addUnit(units.Unit.create(200, 200, .China, .Battlemaster)).?;
    const gla_idx = um.addUnit(units.Unit.create(260, 200, .GLA, .Scorpion)).?;

    // With ai_allied=true and player=USA, China & GLA must NOT shoot each other!
    cs.stepWithOptions(&um, &bm, 0.05, .USA, null, true);
    try std.testing.expectEqual(@as(usize, 0), cs.projectile_count);
    _ = gla_idx;

    // Adding a USA unit in range causes both allied AIs to fire at USA!
    const usa_idx = um.addUnit(units.Unit.create(230, 250, .USA, .Crusader)).?;
    cs.stepWithOptions(&um, &bm, 0.05, .USA, null, true);
    try std.testing.expect(cs.projectile_count >= 2);
    try std.testing.expectEqual(@as(?usize, usa_idx), um.units[chi_idx].target_unit);
}

test "China Horde Bonus, USA Repair Drone, and GLA Rebel Hole activate cleanly" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    // 4 Chinese combat units within 120px activate Horde Bonus!
    const c0 = um.addUnit(units.Unit.create(300, 300, .China, .Battlemaster)).?;
    _ = um.addUnit(units.Unit.create(330, 300, .China, .Battlemaster));
    _ = um.addUnit(units.Unit.create(300, 330, .China, .Infantry));
    _ = um.addUnit(units.Unit.create(330, 330, .China, .Infantry));
    cs.step(&um, &bm, 0.05, .China);
    try std.testing.expect(um.units[c0].has_horde_bonus);

    // USA Crusader repairs via Battle Drone after 3s out of combat
    const usa_tank = um.addUnit(units.Unit.create(900, 900, .USA, .Crusader)).?;
    um.units[usa_tank].health = 100;
    um.units[usa_tank].combat_idle_timer = 3.5;
    um.units[usa_tank].update(1.0);
    try std.testing.expect(um.units[usa_tank].health > 103.0);

    // Destroying a GLA Barracks spawns 2 defensive Rebels from the rubble!
    const gla_bks = bm.addBuilding(buildings.Building.create(1200, 600, .Barracks, .GLA)).?;
    bm.buildings[gla_bks].health = 10;
    const before_gla = um.aliveCountForFaction(.GLA);
    cs.spawnProjectile(.{
        .x = 1230,
        .y = 630,
        .prev_x = 1220,
        .prev_y = 630,
        .target_x = bm.buildings[gla_bks].centerX(),
        .target_y = bm.buildings[gla_bks].centerY(),
        .speed = 500,
        .damage = 50,
        .splash_radius = 0,
        .kind = .Shell,
        .faction = .USA,
        .attacker_unit_idx = null,
        .target_unit_idx = null,
        .target_building_idx = gla_bks,
        .is_active = true,
        .lifetime = 1.0,
    });
    cs.step(&um, &bm, 0.1, .USA);
    try std.testing.expect(!bm.buildings[gla_bks].is_alive);
    try std.testing.expectEqual(before_gla + 2, um.aliveCountForFaction(.GLA));
}

test "directional rear-armor flanking deals 35 percent bonus damage and emits FlankHit" {
    var cs = CombatSystem.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    // Target tank at (300, 300) facing east (angle = 0)
    const target_idx = um.addUnit(units.Unit.create(300, 300, .China, .Battlemaster)).?;
    um.units[target_idx].angle = 0.0;

    // Frontal shot from east (420, 300) -> 1.0x
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), CombatSystem.getDirectionalArmorMultiplier(420, 300, &um.units[target_idx]), 0.001);
    // Rear flank shot from west (180, 300) -> 1.35x
    try std.testing.expectApproxEqAbs(@as(f32, 1.35), CombatSystem.getDirectionalArmorMultiplier(180, 300, &um.units[target_idx]), 0.001);

    // Fire a real rear-flank shot and verify FlankHit event & boosted damage
    const flanker_idx = um.addUnit(units.Unit.create(200, 300, .USA, .Crusader)).?;
    um.units[target_idx].hold_position = true;
    um.units[target_idx].damage = 0; // Keep target facing east without turning
    const hp_before = um.units[target_idx].health;
    um.units[flanker_idx].setForcedTargetUnit(target_idx);

    var saw_flank = false;
    var step_i: usize = 0;
    while (step_i < 12) : (step_i += 1) {
        cs.step(&um, &bm, 0.05, .USA);
        for (cs.events[0..cs.event_count]) |ev| {
            if (ev.kind == .FlankHit) saw_flank = true;
        }
    }
    try std.testing.expect(saw_flank);
    const expected = um.units[flanker_idx].damage * CombatSystem.getDamageMultiplier(.Crusader, .Battlemaster) * 1.35;
    try std.testing.expectApproxEqAbs(hp_before - expected, um.units[target_idx].health, 0.5);
}
