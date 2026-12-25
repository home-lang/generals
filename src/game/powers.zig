// Generals Powers & Tactical Superweapon Strikes
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");
const buildings = @import("buildings.zig");
const fog = @import("fog.zig");

pub const GeneralsRank = struct {
    xp: u32,
    rank: u8, // 1..5

    pub const THRESHOLDS = [_]u32{ 0, 100, 260, 480, 800 };

    pub fn init() GeneralsRank {
        return .{ .xp = 0, .rank = 1 };
    }

    /// Adds XP and returns the newly reached rank (2..5) if promoted.
    pub fn addXp(self: *GeneralsRank, amount: u32) ?u8 {
        self.xp +|= amount;
        var new_rank: u8 = 1;
        for (THRESHOLDS, 0..) |thresh, idx| {
            if (self.xp >= thresh) {
                new_rank = @intCast(idx + 1);
            }
        }
        if (new_rank > self.rank) {
            self.rank = new_rank;
            return new_rank;
        }
        return null;
    }

    pub fn progressToNext(self: *const GeneralsRank) f32 {
        if (self.rank >= 5) return 1.0;
        const cur_min = THRESHOLDS[self.rank - 1];
        const next_min = THRESHOLDS[self.rank];
        if (next_min <= cur_min) return 1.0;
        return std.math.clamp(
            @as(f32, @floatFromInt(self.xp -| cur_min)) / @as(f32, @floatFromInt(next_min - cur_min)),
            0.0,
            1.0,
        );
    }

    pub fn powerCooldownMult(self: *const GeneralsRank) f32 {
        return if (self.rank >= 2) 1.25 else 1.0;
    }

    pub fn trainsVeterans(self: *const GeneralsRank) bool {
        return self.rank >= 3;
    }

    pub fn productionSpeedMult(self: *const GeneralsRank) f32 {
        return if (self.rank >= 4) 1.25 else 1.0;
    }

    pub fn title(self: *const GeneralsRank) []const u8 {
        return switch (self.rank) {
            1 => "RANK 1",
            2 => "RANK 2",
            3 => "RANK 3",
            4 => "RANK 4",
            else => "RANK 5",
        };
    }

    pub fn perkBanner(new_rank: u8) []const u8 {
        return switch (new_rank) {
            2 => "PROMOTED TO 2-STAR GENERAL! +$300 & FASTER POWERS",
            3 => "PROMOTED TO 3-STAR GENERAL! NEW UNITS TRAIN VETERAN",
            4 => "PROMOTED TO 4-STAR GENERAL! +$600 & +25% BUILD SPEED",
            else => "PROMOTED TO 5-STAR GENERAL! ARMY HEALED & +12% DMG!",
        };
    }
};

pub const PowerKind = enum {
    SpySatellite,
    EmergencyRepair,
    FactionStrike,
};

pub const ActiveRepairPulse = struct {
    x: f32,
    y: f32,
    radius: f32,
    timer: f32,
    max_timer: f32,
    is_active: bool,
};

pub const ActiveReveal = struct {
    x: f32,
    y: f32,
    radius: f32,
    timer: f32,
    max_timer: f32,
    is_active: bool,
};

pub const ActiveStrike = struct {
    x: f32,
    y: f32,
    faction: types.Faction,
    timer: f32,
    max_timer: f32,
    tick_timer: f32,
    is_active: bool,
};

pub const PowerStrikeEvent = struct {
    x: f32,
    y: f32,
    radius: f32,
    is_beam: bool,
    kills: u32,
    buildings_razed: u32,
};

pub const GeneralsPowers = struct {
    faction: types.Faction,
    spy_cooldown: f32,
    spy_max_cooldown: f32,
    repair_cooldown: f32,
    repair_max_cooldown: f32,
    strike_cooldown: f32,
    strike_max_cooldown: f32,
    targeting: ?PowerKind,
    reveal: ActiveReveal,
    repair_pulse: ActiveRepairPulse,
    strike: ActiveStrike,

    pub fn init(faction: types.Faction) GeneralsPowers {
        return .{
            .faction = faction,
            .spy_cooldown = 0.0, // Ready at start!
            .spy_max_cooldown = 30.0,
            .repair_cooldown = 10.0, // Available early for frontline micro!
            .repair_max_cooldown = 45.0,
            .strike_cooldown = 18.0, // Available quickly for exciting skirmishes
            .strike_max_cooldown = 60.0,
            .targeting = null,
            .reveal = .{ .x = 0, .y = 0, .radius = 380, .timer = 0, .max_timer = 15.0, .is_active = false },
            .repair_pulse = .{ .x = 0, .y = 0, .radius = 210, .timer = 0, .max_timer = 1.6, .is_active = false },
            .strike = .{ .x = 0, .y = 0, .faction = faction, .timer = 0, .max_timer = 4.0, .tick_timer = 0, .is_active = false },
        };
    }

    pub fn strikeName(self: *const GeneralsPowers) []const u8 {
        return switch (self.faction) {
            .USA => "PARTICLE BEAM",
            .China => "NUKE BARRAGE",
            .GLA => "SCUD AMBUSH",
        };
    }

    pub fn spyReady(self: *const GeneralsPowers) bool {
        return self.spy_cooldown <= 0.0;
    }

    pub fn repairReady(self: *const GeneralsPowers) bool {
        return self.repair_cooldown <= 0.0;
    }

    pub fn strikeReady(self: *const GeneralsPowers) bool {
        return self.strike_cooldown <= 0.0;
    }

    /// Reward aggressive combat by shaving cooldown off General's Strike
    pub fn onEnemyKilled(self: *GeneralsPowers, seconds: f32) void {
        self.strike_cooldown = @max(0.0, self.strike_cooldown - seconds);
    }

    pub fn beginTargeting(self: *GeneralsPowers, kind: PowerKind) bool {
        const ready = switch (kind) {
            .SpySatellite => self.spyReady(),
            .EmergencyRepair => self.repairReady(),
            .FactionStrike => self.strikeReady(),
        };
        if (!ready) return false;
        self.targeting = kind;
        return true;
    }

    pub fn cancelTargeting(self: *GeneralsPowers) void {
        self.targeting = null;
    }

    pub fn activateAt(
        self: *GeneralsPowers,
        world_x: f32,
        world_y: f32,
        unit_manager: *units.UnitManager,
    ) ?PowerKind {
        return self.activateWithBuildings(world_x, world_y, unit_manager, null);
    }

    pub fn activateWithBuildings(
        self: *GeneralsPowers,
        world_x: f32,
        world_y: f32,
        unit_manager: *units.UnitManager,
        building_manager: ?*buildings.BuildingManager,
    ) ?PowerKind {
        const kind = self.targeting orelse return null;
        const cx = std.math.clamp(world_x, 40.0, types.WORLD_WIDTH - 40.0);
        const cy = std.math.clamp(world_y, 40.0, types.WORLD_HEIGHT - 40.0);
        self.targeting = null;

        switch (kind) {
            .SpySatellite => {
                self.spy_cooldown = self.spy_max_cooldown;
                self.reveal = .{
                    .x = cx,
                    .y = cy,
                    .radius = 390.0,
                    .timer = 15.0,
                    .max_timer = 15.0,
                    .is_active = true,
                };
            },
            .EmergencyRepair => {
                self.repair_cooldown = self.repair_max_cooldown;
                const radius: f32 = 210.0;
                self.repair_pulse = .{
                    .x = cx,
                    .y = cy,
                    .radius = radius,
                    .timer = 1.6,
                    .max_timer = 1.6,
                    .is_active = true,
                };
                for (unit_manager.getUnits()) |*u| {
                    if (!u.is_alive or u.faction != self.faction) continue;
                    if (u.distanceToPoint(cx, cy) <= radius) {
                        u.health = @min(u.max_health, u.health + u.max_health * 0.65);
                    }
                }
                if (building_manager) |bm| {
                    for (bm.getBuildings()) |*b| {
                        if (!b.is_alive or b.faction != self.faction) continue;
                        if (b.distanceToPoint(cx, cy) <= radius) {
                            b.health = @min(b.max_health, b.health + b.max_health * 0.35);
                        }
                    }
                }
            },
            .FactionStrike => {
                self.strike_cooldown = self.strike_max_cooldown;
                const duration: f32 = switch (self.faction) {
                    .USA => 4.2,
                    .China => 2.6,
                    .GLA => 1.8,
                };
                self.strike = .{
                    .x = cx,
                    .y = cy,
                    .faction = self.faction,
                    .timer = duration,
                    .max_timer = duration,
                    .tick_timer = 0.01,
                    .is_active = true,
                };
                // GLA Rebel Ambush immediately drops 4 veteran Rebels into the target zone!
                if (self.faction == .GLA) {
                    const offsets = [_][2]f32{ .{ -28, -22 }, .{ 28, -22 }, .{ -28, 22 }, .{ 28, 22 } };
                    for (offsets) |off| {
                        var rebel = units.Unit.create(cx + off[0], cy + off[1], .GLA, .Infantry);
                        _ = rebel.addKill();
                        _ = rebel.addKill(); // Veteran Rebels!
                        _ = unit_manager.addUnit(rebel);
                    }
                }
            },
        }
        return kind;
    }

    pub fn applyRevealToFog(self: *const GeneralsPowers, fow: *fog.FogOfWar) void {
        if (self.reveal.is_active) {
            fow.revealArea(self.reveal.x, self.reveal.y, self.reveal.radius);
        }
        if (self.strike.is_active) {
            fow.revealArea(self.strike.x, self.strike.y, 240.0);
        }
    }

    pub fn update(
        self: *GeneralsPowers,
        dt: f32,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
    ) ?PowerStrikeEvent {
        return self.updateWithRate(dt, 1.0, unit_manager, building_manager);
    }

    pub fn updateWithRate(
        self: *GeneralsPowers,
        dt: f32,
        recharge_mult: f32,
        unit_manager: *units.UnitManager,
        building_manager: *buildings.BuildingManager,
    ) ?PowerStrikeEvent {
        if (self.spy_cooldown > 0) self.spy_cooldown = @max(0.0, self.spy_cooldown - dt * recharge_mult);
        if (self.repair_cooldown > 0) self.repair_cooldown = @max(0.0, self.repair_cooldown - dt * recharge_mult);
        if (self.strike_cooldown > 0) self.strike_cooldown = @max(0.0, self.strike_cooldown - dt * recharge_mult);

        if (self.reveal.is_active) {
            self.reveal.timer -= dt;
            if (self.reveal.timer <= 0) {
                self.reveal.is_active = false;
            }
        }
        if (self.repair_pulse.is_active) {
            self.repair_pulse.timer -= dt;
            if (self.repair_pulse.timer <= 0) {
                self.repair_pulse.is_active = false;
            }
        }

        if (!self.strike.is_active) return null;

        self.strike.timer -= dt;
        self.strike.tick_timer -= dt;
        if (self.strike.timer <= 0) {
            self.strike.is_active = false;
            return null;
        }

        if (self.strike.tick_timer > 0) return null;

        var ev: PowerStrikeEvent = .{
            .x = self.strike.x,
            .y = self.strike.y,
            .radius = 90.0,
            .is_beam = self.strike.faction == .USA,
            .kills = 0,
            .buildings_razed = 0,
        };

        switch (self.strike.faction) {
            .USA => {
                // Continuous sweeping Particle Cannon beam
                self.strike.tick_timer = 0.25;
                const progress = 1.0 - (self.strike.timer / self.strike.max_timer);
                ev.x = self.strike.x + @cos(progress * 6.28) * 32.0;
                ev.y = self.strike.y + @sin(progress * 6.28) * 24.0;
                ev.radius = 78.0;
                applyAreaDamage(ev.x, ev.y, ev.radius, 52.0, self.strike.faction, unit_manager, building_manager, &ev);
            },
            .China => {
                // Heavy Nuclear Artillery Barrage shells
                self.strike.tick_timer = 0.5;
                const idx: u32 = @intFromFloat((self.strike.max_timer - self.strike.timer) * 2.0);
                const ang = @as(f32, @floatFromInt(idx)) * 1.45;
                const rad: f32 = if (idx == 0) 0.0 else 58.0;
                ev.x = self.strike.x + @cos(ang) * rad;
                ev.y = self.strike.y + @sin(ang) * rad;
                ev.radius = 120.0;
                applyAreaDamage(ev.x, ev.y, ev.radius, 145.0, self.strike.faction, unit_manager, building_manager, &ev);
            },
            .GLA => {
                // Scud cluster explosions
                self.strike.tick_timer = 0.55;
                const idx: u32 = @intFromFloat((self.strike.max_timer - self.strike.timer) * 2.0);
                const ang = @as(f32, @floatFromInt(idx)) * 2.1;
                ev.x = self.strike.x + @cos(ang) * 48.0;
                ev.y = self.strike.y + @sin(ang) * 48.0;
                ev.radius = 105.0;
                applyAreaDamage(ev.x, ev.y, ev.radius, 115.0, self.strike.faction, unit_manager, building_manager, &ev);
            },
        }
        return ev;
    }
};

fn applyAreaDamage(
    cx: f32,
    cy: f32,
    radius: f32,
    max_damage: f32,
    source_faction: types.Faction,
    unit_manager: *units.UnitManager,
    building_manager: *buildings.BuildingManager,
    ev: *PowerStrikeEvent,
) void {
    for (unit_manager.getUnits()) |*u| {
        if (!u.is_alive or u.faction == source_faction) continue;
        const d = u.distanceToPoint(cx, cy);
        if (d <= radius) {
            const falloff = 1.0 - (d / radius) * 0.45;
            if (u.takeDamage(max_damage * falloff)) {
                ev.kills += 1;
            }
        }
    }
    for (building_manager.getBuildings()) |*b| {
        if (!b.is_alive or b.faction == source_faction) continue;
        const d = b.distanceToPoint(cx, cy);
        if (d <= radius) {
            const falloff = 1.0 - (d / radius) * 0.35;
            if (b.takeDamage(max_damage * 1.15 * falloff)) {
                ev.buildings_razed += 1;
            }
        }
    }
}

test "generals spy satellite reveals fog and particle cannon damages enemies" {
    var gp = GeneralsPowers.init(.USA);
    var fow = fog.FogOfWar.init();
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    try std.testing.expect(gp.beginTargeting(.SpySatellite));
    try std.testing.expectEqual(PowerKind.SpySatellite, gp.activateAt(1000, 700, &um).?);
    gp.applyRevealToFog(&fow);
    try std.testing.expect(fow.isVisible(1000, 700));

    gp.onEnemyKilled(30.0);
    try std.testing.expect(gp.strikeReady());
    const enemy_idx = um.addUnit(units.Unit.create(1000, 700, .China, .Infantry)).?;
    try std.testing.expect(gp.beginTargeting(.FactionStrike));
    _ = gp.activateAt(1000, 700, &um);

    var step: usize = 0;
    while (step < 20) : (step += 1) {
        _ = gp.update(0.2, &um, &bm);
    }
    try std.testing.expect(!um.units[enemy_idx].is_alive);
}

test "generals rank levels up cleanly and unlocks perks" {
    var gr = GeneralsRank.init();
    try std.testing.expectEqual(@as(u8, 1), gr.rank);
    try std.testing.expect(!gr.trainsVeterans());

    try std.testing.expectEqual(@as(?u8, null), gr.addXp(50));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), gr.progressToNext(), 0.01);

    try std.testing.expectEqual(@as(?u8, 2), gr.addXp(60));
    try std.testing.expect(gr.powerCooldownMult() > 1.0);

    try std.testing.expectEqual(@as(?u8, 3), gr.addXp(160));
    try std.testing.expect(gr.trainsVeterans());

    try std.testing.expectEqual(@as(?u8, 5), gr.addXp(600));
    try std.testing.expect(gr.productionSpeedMult() > 1.0);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), gr.progressToNext(), 0.01);
}

test "emergency repair power heals friendly units and buildings in zone while ignoring enemies" {
    var gp = GeneralsPowers.init(.USA);
    var um = units.UnitManager.init();
    var bm = buildings.BuildingManager.init();

    const ally_tank = um.addUnit(units.Unit.create(500, 500, .USA, .Crusader)).?;
    const enemy_tank = um.addUnit(units.Unit.create(520, 500, .China, .Battlemaster)).?;
    const ally_bld = bm.addBuilding(buildings.Building.create(480, 480, .WarFactory, .USA)).?;
    um.units[ally_tank].health = 30.0;
    um.units[enemy_tank].health = 30.0;
    bm.buildings[ally_bld].health = 400.0;

    gp.repair_cooldown = 0.0;
    try std.testing.expect(gp.beginTargeting(.EmergencyRepair));
    try std.testing.expectEqual(PowerKind.EmergencyRepair, gp.activateWithBuildings(500, 500, &um, &bm).?);
    try std.testing.expect(um.units[ally_tank].health > 140.0);
    try std.testing.expect(bm.buildings[ally_bld].health > 800.0);
    try std.testing.expectApproxEqAbs(@as(f32, 30.0), um.units[enemy_tank].health, 0.01);
    try std.testing.expect(gp.repair_pulse.is_active);
}
