// Battlefield supply, repair, and salvage crates
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");
const maps = @import("maps.zig");

pub const CrateKind = enum {
    Cash, // +$500 credits
    Repair, // Restores nearby friendly units to full HP
    Salvage, // Promotes the unit (+2 kills / rank-up) and heals it
};

pub const Crate = struct {
    x: f32,
    y: f32,
    kind: CrateKind,
    is_active: bool,
    age: f32,
};

pub const CratePickupEvent = struct {
    x: f32,
    y: f32,
    kind: CrateKind,
    faction: types.Faction,
};

pub const MAX_CRATES = 16;

pub const CrateManager = struct {
    crates: [MAX_CRATES]Crate,
    count: usize,
    spawn_timer: f32,
    spawn_seq: u32,

    pub fn init() CrateManager {
        return .{
            .crates = undefined,
            .count = 0,
            .spawn_timer = 12.0,
            .spawn_seq = 0,
        };
    }

    pub fn spawnCrate(self: *CrateManager, x: f32, y: f32, kind: CrateKind) bool {
        const cx = std.math.clamp(x, 60.0, types.WORLD_WIDTH - 60.0);
        const cy = std.math.clamp(y, 60.0, types.WORLD_HEIGHT - 60.0);
        if (self.count < MAX_CRATES) {
            self.crates[self.count] = .{ .x = cx, .y = cy, .kind = kind, .is_active = true, .age = 0 };
            self.count += 1;
            return true;
        }
        for (0..self.count) |i| {
            if (!self.crates[i].is_active) {
                self.crates[i] = .{ .x = cx, .y = cy, .kind = kind, .is_active = true, .age = 0 };
                return true;
            }
        }
        return false;
    }

    pub fn update(
        self: *CrateManager,
        dt: f32,
        unit_manager: *units.UnitManager,
        player_faction: types.Faction,
        player_money: *i32,
        ai_factions: [2]types.Faction,
        ai_money: *[2]i32,
    ) ?CratePickupEvent {
        return self.updateWithMap(dt, .DesertFury, unit_manager, player_faction, player_money, ai_factions, ai_money);
    }

    pub fn updateWithMap(
        self: *CrateManager,
        dt: f32,
        map_type: types.MapType,
        unit_manager: *units.UnitManager,
        player_faction: types.Faction,
        player_money: *i32,
        ai_factions: [2]types.Faction,
        ai_money: *[2]i32,
    ) ?CratePickupEvent {
        // Periodic contested-map crate drops (up to 6 active at once), always skipping obstacles/water
        self.spawn_timer -= dt;
        if (self.spawn_timer <= 0) {
            self.spawn_timer = 26.0;
            var active_count: usize = 0;
            for (self.crates[0..self.count]) |c| {
                if (c.is_active) active_count += 1;
            }
            if (active_count < 6) {
                const spots = [_][2]f32{
                    .{ 820, 685 }, .{ 1070, 740 }, .{ 560, 540 },
                    .{ 1120, 440 }, .{ 780, 1020 }, .{ 1240, 760 },
                };
                const kinds = [_]CrateKind{ .Cash, .Repair, .Salvage };
                var attempt: usize = 0;
                while (attempt < spots.len) : (attempt += 1) {
                    const idx = (self.spawn_seq + attempt) % spots.len;
                    const spot = spots[idx];
                    if (!maps.overlapsMapObstacle(map_type, spot[0] - 24.0, spot[1] - 24.0, 48.0, 48.0, 8.0)) {
                        const kind = kinds[self.spawn_seq % kinds.len];
                        self.spawn_seq += 1;
                        _ = self.spawnCrate(spot[0], spot[1], kind);
                        break;
                    }
                }
            }
        }

        // Age crates and check unit pickups
        var pickup_ev: ?CratePickupEvent = null;
        const pickup_dist_sq: f32 = 34.0 * 34.0;

        for (self.crates[0..self.count]) |*c| {
            if (!c.is_active) continue;
            c.age += dt;

            for (unit_manager.getUnits()) |*u| {
                if (!u.is_alive or u.is_aircraft) continue;
                const dx = u.x - c.x;
                const dy = u.y - c.y;
                if (dx * dx + dy * dy <= pickup_dist_sq) {
                    // Collected!
                    c.is_active = false;
                    switch (c.kind) {
                        .Cash => {
                            if (u.faction == player_faction) {
                                player_money.* += 500;
                            } else {
                                for (0..2) |ai_i| {
                                    if (ai_factions[ai_i] == u.faction) {
                                        ai_money[ai_i] += 500;
                                        break;
                                    }
                                }
                            }
                        },
                        .Repair => {
                            // Heal all friendly units within 160px
                            for (unit_manager.getUnits()) |*ally| {
                                if (!ally.is_alive or ally.faction != u.faction) continue;
                                if (ally.distanceToPoint(c.x, c.y) <= 160.0) {
                                    ally.health = ally.max_health;
                                }
                            }
                        },
                        .Salvage => {
                            _ = u.addKill();
                            _ = u.addKill();
                            u.health = u.max_health;
                        },
                    }
                    pickup_ev = .{ .x = c.x, .y = c.y, .kind = c.kind, .faction = u.faction };
                    break;
                }
            }
        }
        return pickup_ev;
    }
};

test "cash, repair, and salvage crates apply bonuses on unit pickup" {
    var cm = CrateManager.init();
    var um = units.UnitManager.init();
    var money: i32 = 1000;
    var ai_money = [2]i32{ 1000, 1000 };

    const u_idx = um.addUnit(units.Unit.create(500, 500, .USA, .Crusader)).?;
    um.units[u_idx].health = 40;

    try std.testing.expect(cm.spawnCrate(505, 500, .Cash));
    const ev1 = cm.update(0.1, &um, .USA, &money, .{ .China, .GLA }, &ai_money);
    try std.testing.expect(ev1 != null);
    try std.testing.expectEqual(@as(i32, 1500), money);

    try std.testing.expect(cm.spawnCrate(505, 500, .Repair));
    _ = cm.update(0.1, &um, .USA, &money, .{ .China, .GLA }, &ai_money);
    try std.testing.expectApproxEqAbs(um.units[u_idx].max_health, um.units[u_idx].health, 0.01);

    try std.testing.expect(cm.spawnCrate(505, 500, .Salvage));
    _ = cm.update(0.1, &um, .USA, &money, .{ .China, .GLA }, &ai_money);
    try std.testing.expect(um.units[u_idx].veterancy >= 1);
}

test "crate drops avoid water and terrain obstacles on all maps" {
    const all_maps = [_]types.MapType{ .DesertFury, .TwinRivers, .UrbanFortress, .AlpinePass };
    for (all_maps) |mp| {
        var cm = CrateManager.init();
        var um = units.UnitManager.init();
        var money: i32 = 0;
        var ai_money = [2]i32{ 0, 0 };
        for (0..6) |_| {
            cm.spawn_timer = 0.0;
            _ = cm.updateWithMap(0.1, mp, &um, .USA, &money, .{ .China, .GLA }, &ai_money);
        }
        try std.testing.expect(cm.count > 0);
        for (cm.crates[0..cm.count]) |c| {
            try std.testing.expect(!maps.overlapsMapObstacle(mp, c.x - 16.0, c.y - 16.0, 32.0, 32.0, 4.0));
        }
    }
}
