// Unit management module
const std = @import("std");
const types = @import("types.zig");
const pathing = @import("pathing.zig");

pub const Unit = struct {
    x: f32,
    y: f32,
    target_x: f32,
    target_y: f32,
    waypoints: [pathing.MAX_WAYPOINTS][2]f32,
    waypoint_count: u8,
    waypoint_idx: u8,
    angle: f32,
    speed: f32,
    size: f32,
    selected: bool,
    faction: types.Faction,
    unit_type: types.UnitType,
    health: f32,
    max_health: f32,
    damage: f32,
    base_damage: f32,
    attack_range: f32,
    vision_range: f32,
    attack_cooldown: f32,
    attack_timer: f32,
    pdl_timer: f32,
    recoil: f32,
    hit_flash: f32,
    combat_idle_timer: f32,
    has_horde_bonus: bool,
    target_unit: ?usize,
    target_building: ?usize,
    forced_target_unit: ?usize,
    forced_target_building: ?usize,
    attack_move: bool,
    attack_move_x: f32,
    attack_move_y: f32,
    patrol_active: bool,
    patrol_ax: f32,
    patrol_ay: f32,
    patrol_bx: f32,
    patrol_by: f32,
    patrol_to_b: bool,
    kills: u16,
    veterancy: u8, // 0=Recruit, 1=Veteran, 2=Elite, 3=Heroic
    hold_position: bool,
    is_aircraft: bool,
    is_alive: bool,

    pub fn create(x: f32, y: f32, faction: types.Faction, unit_type: types.UnitType) Unit {
        const stats = types.getUnitStats(unit_type, faction);
        const clamped_x = std.math.clamp(x, 20.0, types.WORLD_WIDTH - 20.0);
        const clamped_y = std.math.clamp(y, 20.0, types.WORLD_HEIGHT - 20.0);
        return Unit{
            .x = clamped_x,
            .y = clamped_y,
            .target_x = clamped_x,
            .target_y = clamped_y,
            .waypoints = undefined,
            .waypoint_count = 0,
            .waypoint_idx = 0,
            .angle = 0.0,
            .speed = stats.speed,
            .size = stats.size,
            .selected = false,
            .faction = faction,
            .unit_type = unit_type,
            .health = stats.health,
            .max_health = stats.health,
            .damage = stats.damage,
            .base_damage = stats.damage,
            .attack_range = stats.range,
            .vision_range = stats.vision,
            .attack_cooldown = stats.cooldown,
            .attack_timer = 0,
            .pdl_timer = 0,
            .recoil = 0,
            .hit_flash = 0,
            .combat_idle_timer = 4.0,
            .has_horde_bonus = false,
            .target_unit = null,
            .target_building = null,
            .forced_target_unit = null,
            .forced_target_building = null,
            .attack_move = false,
            .attack_move_x = clamped_x,
            .attack_move_y = clamped_y,
            .patrol_active = false,
            .patrol_ax = clamped_x,
            .patrol_ay = clamped_y,
            .patrol_bx = clamped_x,
            .patrol_by = clamped_y,
            .patrol_to_b = true,
            .kills = 0,
            .veterancy = 0,
            .hold_position = false,
            .is_aircraft = stats.is_aircraft,
            .is_alive = true,
        };
    }

    pub fn update(self: *Unit, dt: f32) void {
        if (!self.is_alive) return;

        // Movement
        const dx = self.target_x - self.x;
        const dy = self.target_y - self.y;
        const dist = @sqrt(dx * dx + dy * dy);

        if (dist > 2.5) {
            const desired_angle = std.math.atan2(dy, dx);
            self.angle = lerpAngle(self.angle, desired_angle, @min(1.0, dt * 10.0));
            const is_armored_veh = self.unit_type != .Infantry and self.unit_type != .Worker and !self.is_aircraft;
            const dmg_speed_mult: f32 = if (is_armored_veh and self.health < self.max_health * 0.35) 0.85 else 1.0;
            const move_dist = self.speed * dmg_speed_mult * dt;
            if (move_dist >= dist) {
                self.x = self.target_x;
                self.y = self.target_y;
                self.advanceWaypoint();
            } else {
                self.x += (dx / dist) * move_dist;
                self.y += (dy / dist) * move_dist;
                if (dist < 16.0 and self.waypoint_idx + 1 < self.waypoint_count) {
                    self.advanceWaypoint();
                }
            }
        } else if (self.waypoint_idx + 1 < self.waypoint_count) {
            self.advanceWaypoint();
        } else if (self.patrol_active) {
            // Reached patrol endpoint -> reverse and continue patrolling!
            const dest_x = if (self.patrol_to_b) self.patrol_bx else self.patrol_ax;
            const dest_y = if (self.patrol_to_b) self.patrol_by else self.patrol_ay;
            const pdx = dest_x - self.x;
            const pdy = dest_y - self.y;
            if (pdx * pdx + pdy * pdy < 700.0) {
                self.patrol_to_b = !self.patrol_to_b;
                const next_x = if (self.patrol_to_b) self.patrol_bx else self.patrol_ax;
                const next_y = if (self.patrol_to_b) self.patrol_by else self.patrol_ay;
                self.target_x = next_x;
                self.target_y = next_y;
                self.attack_move = true;
                self.attack_move_x = next_x;
                self.attack_move_y = next_y;
            }
        } else if (self.attack_move) {
            const adx = self.attack_move_x - self.x;
            const ady = self.attack_move_y - self.y;
            if (adx * adx + ady * ady < 600.0) {
                self.attack_move = false;
            }
        }

        // Clamp inside world bounds
        const margin = self.size * 0.5 + 6.0;
        self.x = std.math.clamp(self.x, margin, types.WORLD_WIDTH - margin);
        self.y = std.math.clamp(self.y, margin, types.WORLD_HEIGHT - margin);

        // Update attack & point-defense timers
        if (self.attack_timer > 0) {
            self.attack_timer = @max(0.0, self.attack_timer - dt);
        }
        if (self.pdl_timer > 0) {
            self.pdl_timer = @max(0.0, self.pdl_timer - dt);
        }
        if (self.recoil > 0) {
            self.recoil = @max(0.0, self.recoil - dt * 5.5);
        }
        if (self.hit_flash > 0) {
            self.hit_flash = @max(0.0, self.hit_flash - dt);
        }
        self.combat_idle_timer = @min(10.0, self.combat_idle_timer + dt);

        // USA Repair Drone: armored vehicles slowly self-repair when out of combat for 3s+
        if (self.faction == .USA and self.combat_idle_timer >= 3.0 and self.health < self.max_health) {
            if (self.unit_type == .Humvee or self.unit_type == .Crusader or self.unit_type == .Paladin) {
                self.health = @min(self.max_health, self.health + 4.0 * dt);
            }
        }

        // Elite / Heroic passive self-repair
        if (self.veterancy >= 2 and self.health < self.max_health) {
            const regen_rate: f32 = if (self.veterancy >= 3) 8.0 else 3.0;
            self.health = @min(self.max_health, self.health + regen_rate * dt);
        }
    }

    fn advanceWaypoint(self: *Unit) void {
        if (self.waypoint_idx + 1 < self.waypoint_count) {
            self.waypoint_idx += 1;
            self.target_x = self.waypoints[self.waypoint_idx][0];
            self.target_y = self.waypoints[self.waypoint_idx][1];
        } else {
            self.waypoint_count = 0;
            self.waypoint_idx = 0;
        }
    }

    pub fn patrolTo(self: *Unit, grid: ?*const pathing.NavGrid, dest_x: f32, dest_y: f32) void {
        const margin = self.size * 0.5 + 8.0;
        const bx = std.math.clamp(dest_x, margin, types.WORLD_WIDTH - margin);
        const by = std.math.clamp(dest_y, margin, types.WORLD_HEIGHT - margin);
        const ax = self.x;
        const ay = self.y;
        if (grid) |g| {
            self.moveToPath(g, bx, by, true);
        } else {
            self.attackMoveTo(bx, by);
        }
        self.patrol_active = true;
        self.patrol_ax = ax;
        self.patrol_ay = ay;
        self.patrol_bx = bx;
        self.patrol_by = by;
        self.patrol_to_b = true;
    }

    pub fn moveToPath(self: *Unit, grid: *const pathing.NavGrid, x: f32, y: f32, is_attack_move: bool) void {
        if (self.is_aircraft) {
            if (is_attack_move) self.attackMoveTo(x, y) else self.moveTo(x, y);
            return;
        }
        const count = grid.findPath(self.x, self.y, x, y, &self.waypoints);
        self.waypoint_count = count;
        self.waypoint_idx = 0;
        self.target_x = self.waypoints[0][0];
        self.target_y = self.waypoints[0][1];
        self.forced_target_unit = null;
        self.forced_target_building = null;
        self.hold_position = false;
        self.patrol_active = false;
        self.attack_move = is_attack_move;
        if (is_attack_move) {
            self.attack_move_x = self.waypoints[count - 1][0];
            self.attack_move_y = self.waypoints[count - 1][1];
        }
    }

    pub fn moveTo(self: *Unit, x: f32, y: f32) void {
        const margin = self.size * 0.5 + 8.0;
        self.target_x = std.math.clamp(x, margin, types.WORLD_WIDTH - margin);
        self.target_y = std.math.clamp(y, margin, types.WORLD_HEIGHT - margin);
        self.waypoint_count = 0;
        self.waypoint_idx = 0;
        self.forced_target_unit = null;
        self.forced_target_building = null;
        self.attack_move = false;
        self.patrol_active = false;
        self.hold_position = false;
    }

    pub fn attackMoveTo(self: *Unit, x: f32, y: f32) void {
        const margin = self.size * 0.5 + 8.0;
        const cx = std.math.clamp(x, margin, types.WORLD_WIDTH - margin);
        const cy = std.math.clamp(y, margin, types.WORLD_HEIGHT - margin);
        self.target_x = cx;
        self.target_y = cy;
        self.waypoint_count = 0;
        self.waypoint_idx = 0;
        self.attack_move = true;
        self.patrol_active = false;
        self.attack_move_x = cx;
        self.attack_move_y = cy;
        self.forced_target_unit = null;
        self.forced_target_building = null;
        self.hold_position = false;
    }

    pub fn toggleHoldPosition(self: *Unit) void {
        self.hold_position = !self.hold_position;
        if (self.hold_position) {
            self.stop();
            self.hold_position = true;
        }
    }

    pub fn setForcedTargetUnit(self: *Unit, idx: usize) void {
        self.forced_target_unit = idx;
        self.forced_target_building = null;
        self.attack_move = false;
    }

    pub fn setForcedTargetBuilding(self: *Unit, idx: usize) void {
        self.forced_target_building = idx;
        self.forced_target_unit = null;
        self.attack_move = false;
    }

    pub fn stop(self: *Unit) void {
        self.target_x = self.x;
        self.target_y = self.y;
        self.waypoint_count = 0;
        self.waypoint_idx = 0;
        self.forced_target_unit = null;
        self.forced_target_building = null;
        self.attack_move = false;
        self.patrol_active = false;
    }

    pub fn isIdle(self: *const Unit) bool {
        const dx = self.target_x - self.x;
        const dy = self.target_y - self.y;
        return (dx * dx + dy * dy) < 64.0;
    }

    pub fn facePoint(self: *Unit, tx: f32, ty: f32) void {
        self.angle = std.math.atan2(ty - self.y, tx - self.x);
    }

    pub fn takeDamage(self: *Unit, dmg: f32) bool {
        if (!self.is_alive) return false;
        self.health -= dmg;
        self.hit_flash = 0.13;
        self.combat_idle_timer = 0.0;
        if (self.health <= 0) {
            self.health = 0;
            self.is_alive = false;
            self.selected = false;
            return true; // died
        }
        return false;
    }

    pub fn addKill(self: *Unit) bool {
        self.kills += 1;
        const new_vet: u8 = if (self.kills >= 8) 3 else if (self.kills >= 4) 2 else if (self.kills >= 2) 1 else 0;
        if (new_vet > self.veterancy) {
            self.veterancy = new_vet;
            const dmg_mult: f32 = switch (new_vet) {
                1 => 1.20,
                2 => 1.40,
                3 => 1.65,
                else => 1.0,
            };
            self.damage = self.base_damage * dmg_mult;
            // Promotion heal bonus
            self.health = @min(self.max_health, self.health + self.max_health * 0.25);
            return true; // promoted!
        }
        return false;
    }

    pub fn canAttack(self: *const Unit) bool {
        return self.is_alive and self.damage > 0 and self.attack_timer <= 0;
    }

    pub fn distanceTo(self: *const Unit, other: *const Unit) f32 {
        const dx = other.x - self.x;
        const dy = other.y - self.y;
        return @sqrt(dx * dx + dy * dy);
    }

    pub fn distanceToPoint(self: *const Unit, px: f32, py: f32) f32 {
        const dx = px - self.x;
        const dy = py - self.y;
        return @sqrt(dx * dx + dy * dy);
    }

    pub fn isEnemy(self: *const Unit, other: *const Unit) bool {
        return self.faction != other.faction;
    }

    pub fn attack(self: *Unit, target_idx: usize) void {
        const vet_mult: f32 = if (self.veterancy >= 3) 0.78 else if (self.veterancy >= 1) 0.90 else 1.0;
        const horde_mult: f32 = if (self.has_horde_bonus) 0.82 else 1.0;
        self.attack_timer = self.attack_cooldown * vet_mult * horde_mult;
        self.recoil = 1.0;
        self.combat_idle_timer = 0.0;
        self.target_unit = target_idx;
        self.target_building = null;
    }

    pub fn attackBuilding(self: *Unit, bld_idx: usize) void {
        const vet_mult: f32 = if (self.veterancy >= 3) 0.78 else if (self.veterancy >= 1) 0.90 else 1.0;
        const horde_mult: f32 = if (self.has_horde_bonus) 0.82 else 1.0;
        self.attack_timer = self.attack_cooldown * vet_mult * horde_mult;
        self.recoil = 1.0;
        self.combat_idle_timer = 0.0;
        self.target_building = bld_idx;
        self.target_unit = null;
    }
};

fn lerpAngle(a: f32, b: f32, t: f32) f32 {
    const two_pi: f32 = std.math.pi * 2.0;
    var diff = @mod(b - a + std.math.pi, two_pi) - std.math.pi;
    if (diff < -std.math.pi) diff += two_pi;
    return a + diff * t;
}

pub const MAX_UNITS = 256;

pub const ObstacleRect = struct {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
};

pub const UnitManager = struct {
    units: [MAX_UNITS]Unit,
    count: usize,

    pub fn init() UnitManager {
        return UnitManager{
            .units = undefined,
            .count = 0,
        };
    }

    pub fn addUnit(self: *UnitManager, unit: Unit) ?usize {
        if (self.count < MAX_UNITS) {
            self.units[self.count] = unit;
            self.count += 1;
            return self.count - 1;
        }
        // Reuse a dead slot if array reached capacity
        for (0..self.count) |i| {
            if (!self.units[i].is_alive) {
                self.units[i] = unit;
                return i;
            }
        }
        return null;
    }

    pub fn hasCapacity(self: *const UnitManager) bool {
        if (self.count < MAX_UNITS) return true;
        for (self.units[0..self.count]) |u| {
            if (!u.is_alive) return true;
        }
        return false;
    }

    pub fn getUnit(self: *UnitManager, idx: usize) ?*Unit {
        if (idx >= self.count) return null;
        return &self.units[idx];
    }

    pub fn getUnitConst(self: *const UnitManager, idx: usize) ?*const Unit {
        if (idx >= self.count) return null;
        return &self.units[idx];
    }

    pub fn getUnits(self: *UnitManager) []Unit {
        return self.units[0..self.count];
    }

    pub fn aliveCount(self: *const UnitManager) usize {
        var alive: usize = 0;
        for (self.units[0..self.count]) |unit| {
            if (unit.is_alive) alive += 1;
        }
        return alive;
    }

    pub fn aliveCountForFaction(self: *const UnitManager, faction: types.Faction) usize {
        var alive: usize = 0;
        for (self.units[0..self.count]) |unit| {
            if (unit.is_alive and unit.faction == faction) alive += 1;
        }
        return alive;
    }

    /// Soft separation force so units don't stack into a single overlapping blob
    pub fn resolveSeparation(self: *UnitManager, dt: f32) void {
        const push_strength: f32 = 95.0;
        const n = self.count;
        var i: usize = 0;
        while (i < n) : (i += 1) {
            var unit_a = &self.units[i];
            if (!unit_a.is_alive) continue;

            var j: usize = i + 1;
            while (j < n) : (j += 1) {
                var unit_b = &self.units[j];
                if (!unit_b.is_alive) continue;
                // Aircraft fly over ground units
                if (unit_a.is_aircraft != unit_b.is_aircraft) continue;

                const min_dist = (unit_a.size + unit_b.size) * 0.52;
                const dx = unit_b.x - unit_a.x;
                const dy = unit_b.y - unit_a.y;
                const dist_sq = dx * dx + dy * dy;

                if (dist_sq < min_dist * min_dist) {
                    const dist = @sqrt(dist_sq);
                    var nx: f32 = 1.0;
                    var ny: f32 = 0.0;
                    if (dist > 0.01) {
                        nx = dx / dist;
                        ny = dy / dist;
                    } else {
                        // Deterministic tie-breaker when perfectly overlapping
                        const ang = @as(f32, @floatFromInt((i * 7 + j * 13) % 360)) * (std.math.pi / 180.0);
                        nx = @cos(ang);
                        ny = @sin(ang);
                    }
                    const overlap = (min_dist - dist) / min_dist;
                    const push = overlap * push_strength * dt;
                    unit_a.x = std.math.clamp(unit_a.x - nx * push, 20.0, types.WORLD_WIDTH - 20.0);
                    unit_a.y = std.math.clamp(unit_a.y - ny * push, 20.0, types.WORLD_HEIGHT - 20.0);
                    unit_b.x = std.math.clamp(unit_b.x + nx * push, 20.0, types.WORLD_WIDTH - 20.0);
                    unit_b.y = std.math.clamp(unit_b.y + ny * push, 20.0, types.WORLD_HEIGHT - 20.0);
                }
            }
        }
    }

    /// Push ground units smoothly outside building obstacles (aircraft fly over freely)
    pub fn resolveObstacleCollisions(self: *UnitManager, obstacles: []const ObstacleRect) void {
        for (self.units[0..self.count]) |*u| {
            if (!u.is_alive or u.is_aircraft) continue;
            const r = u.size * 0.48;

            for (obstacles) |obs| {
                const closest_x = std.math.clamp(u.x, obs.x, obs.x + obs.width);
                const closest_y = std.math.clamp(u.y, obs.y, obs.y + obs.height);
                const dx = u.x - closest_x;
                const dy = u.y - closest_y;
                const dist_sq = dx * dx + dy * dy;

                if (dist_sq < r * r) {
                    if (dist_sq > 0.0001) {
                        const dist = @sqrt(dist_sq);
                        const pen = r - dist;
                        u.x += (dx / dist) * pen;
                        u.y += (dy / dist) * pen;
                    } else {
                        // Unit center is inside building AABB — push out along shallowest axis
                        const left_d = u.x - obs.x;
                        const right_d = (obs.x + obs.width) - u.x;
                        const top_d = u.y - obs.y;
                        const bot_d = (obs.y + obs.height) - u.y;
                        const min_d = @min(@min(left_d, right_d), @min(top_d, bot_d));
                        if (min_d == left_d) {
                            u.x = obs.x - r;
                        } else if (min_d == right_d) {
                            u.x = obs.x + obs.width + r;
                        } else if (min_d == top_d) {
                            u.y = obs.y - r;
                        } else {
                            u.y = obs.y + obs.height + r;
                        }
                    }
                    u.x = std.math.clamp(u.x, 20.0, types.WORLD_WIDTH - 20.0);
                    u.y = std.math.clamp(u.y, 20.0, types.WORLD_HEIGHT - 20.0);
                }
            }
        }
    }
};

test "unit movement clamps inside world and veterancy boosts damage" {
    var u = Unit.create(100, 100, .USA, .Crusader);
    const initial_dmg = u.damage;
    u.moveTo(-500, 9999);
    try std.testing.expect(u.target_x >= 20.0);
    try std.testing.expect(u.target_y <= types.WORLD_HEIGHT - 20.0);

    _ = u.addKill();
    try std.testing.expectEqual(@as(u8, 0), u.veterancy);
    try std.testing.expect(u.addKill()); // 2nd kill -> Veteran
    try std.testing.expectEqual(@as(u8, 1), u.veterancy);
    try std.testing.expect(u.damage > initial_dmg);
}

test "unit separation pushes overlapping units apart" {
    var mgr = UnitManager.init();
    _ = mgr.addUnit(Unit.create(200, 200, .USA, .Infantry));
    _ = mgr.addUnit(Unit.create(200, 200, .USA, .Infantry));
    mgr.resolveSeparation(0.1);
    const d = mgr.units[0].distanceTo(&mgr.units[1]);
    try std.testing.expect(d > 1.0);
}

test "ground units collide with building obstacles while aircraft fly over" {
    var mgr = UnitManager.init();
    const tank_idx = mgr.addUnit(Unit.create(220, 220, .USA, .Crusader)).?;
    const heli_idx = mgr.addUnit(Unit.create(220, 220, .USA, .Comanche)).?;
    const obs = [_]ObstacleRect{.{ .x = 200, .y = 200, .width = 80, .height = 80 }};
    mgr.resolveObstacleCollisions(&obs);
    // Tank must be pushed outside obstacle
    const tx = mgr.units[tank_idx].x;
    const ty = mgr.units[tank_idx].y;
    const inside = tx > 200 and tx < 280 and ty > 200 and ty < 280;
    try std.testing.expect(!inside);
    // Helicopter remains unaffected
    try std.testing.expectApproxEqAbs(@as(f32, 220.0), mgr.units[heli_idx].x, 0.01);
}

test "critically damaged ground vehicles suffer speed penalty until repaired" {
    var healthy = Unit.create(200, 200, .USA, .Crusader);
    var damaged = Unit.create(200, 200, .USA, .Crusader);
    damaged.health = damaged.max_health * 0.25;
    healthy.moveTo(600, 200);
    damaged.moveTo(600, 200);
    healthy.update(1.0);
    damaged.update(1.0);
    try std.testing.expect(damaged.x < healthy.x - 5.0);
}

test "patrol unit reaches destination B and automatically loops back toward A" {
    var scout = Unit.create(200, 200, .USA, .Humvee);
    scout.patrolTo(null, 320, 200);
    try std.testing.expect(scout.patrol_active and scout.patrol_to_b);
    // Advance until scout reaches (320, 200) and reverses direction
    for (0..30) |_| {
        scout.update(0.1);
    }
    try std.testing.expect(scout.patrol_active);
    try std.testing.expect(!scout.patrol_to_b);
    try std.testing.expectApproxEqAbs(@as(f32, 200.0), scout.attack_move_x, 1.0);
}
