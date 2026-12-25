// Resource gathering system
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");

// Supply pile (resource deposit on the map)
pub const SupplyPile = struct {
    x: f32,
    y: f32,
    resources: i32,
    max_resources: i32,
    is_depleted: bool,

    pub fn create(x: f32, y: f32, resources: i32) SupplyPile {
        return SupplyPile{
            .x = x,
            .y = y,
            .resources = resources,
            .max_resources = resources,
            .is_depleted = false,
        };
    }

    pub fn harvest(self: *SupplyPile, amount: i32) i32 {
        if (self.is_depleted) return 0;
        const harvested = @min(amount, self.resources);
        self.resources -= harvested;
        if (self.resources <= 0) {
            self.is_depleted = true;
        }
        return harvested;
    }

    pub fn getPercentRemaining(self: *const SupplyPile) f32 {
        if (self.max_resources == 0) return 0;
        return @as(f32, @floatFromInt(self.resources)) / @as(f32, @floatFromInt(self.max_resources));
    }
};

pub const MAX_SUPPLY_PILES = 16;

pub const SupplyManager = struct {
    piles: [MAX_SUPPLY_PILES]SupplyPile,
    count: usize,

    pub fn init() SupplyManager {
        return SupplyManager{
            .piles = undefined,
            .count = 0,
        };
    }

    pub fn addPile(self: *SupplyManager, pile: SupplyPile) ?usize {
        if (self.count >= MAX_SUPPLY_PILES) return null;
        self.piles[self.count] = pile;
        self.count += 1;
        return self.count - 1;
    }

    pub fn findNearest(self: *const SupplyManager, x: f32, y: f32) ?usize {
        var nearest: ?usize = null;
        var nearest_dist: f32 = 100000;

        for (0..self.count) |i| {
            const pile = &self.piles[i];
            if (pile.is_depleted) continue;

            const dx = pile.x - x;
            const dy = pile.y - y;
            const dist = @sqrt(dx * dx + dy * dy);
            if (dist < nearest_dist) {
                nearest_dist = dist;
                nearest = i;
            }
        }
        return nearest;
    }

    pub fn getPile(self: *SupplyManager, idx: usize) ?*SupplyPile {
        if (idx >= self.count) return null;
        return &self.piles[idx];
    }
};

// Worker state for resource gathering
pub const WorkerState = enum {
    Idle,
    MovingToSupply,
    Harvesting,
    ReturningToBase,
    Building, // For construction mode
};

// Worker extension data (stored separately from Unit)
pub const WorkerData = struct {
    state: WorkerState,
    target_pile: ?usize,
    target_building: ?usize, // Supply center to return to
    target_site_x: f32,
    target_site_y: f32,
    carried_resources: i32,
    max_carry: i32,
    harvest_timer: f32,
    harvest_time: f32, // Time to harvest one load
    stuck_timer: f32,
    last_x: f32,
    last_y: f32,

    pub fn init() WorkerData {
        return WorkerData{
            .state = .Idle,
            .target_pile = null,
            .target_building = null,
            .target_site_x = 0,
            .target_site_y = 0,
            .carried_resources = 0,
            .max_carry = 300, // Amount carried per trip
            .harvest_timer = 0,
            .harvest_time = 3.0, // 3 seconds to harvest
            .stuck_timer = 0,
            .last_x = 0,
            .last_y = 0,
        };
    }

    pub fn assignBuildSite(self: *WorkerData, x: f32, y: f32) void {
        self.state = .Building;
        self.target_site_x = x;
        self.target_site_y = y;
    }

    pub fn reset(self: *WorkerData) void {
        self.state = .Idle;
        self.target_pile = null;
        self.target_building = null;
        self.target_site_x = 0;
        self.target_site_y = 0;
        self.carried_resources = 0;
        self.harvest_timer = 0;
        self.stuck_timer = 0;
    }
};

pub const MAX_WORKERS = 64;

pub const WorkerManager = struct {
    // Maps unit index to worker data
    worker_data: [MAX_WORKERS]WorkerData,
    unit_to_worker: [units.MAX_UNITS]?usize,
    count: usize,

    pub fn init() WorkerManager {
        var wm = WorkerManager{
            .worker_data = undefined,
            .unit_to_worker = @splat(null),
            .count = 0,
        };
        for (0..MAX_WORKERS) |i| {
            wm.worker_data[i] = WorkerData.init();
        }
        return wm;
    }

    pub fn registerWorker(self: *WorkerManager, unit_idx: usize) ?usize {
        if (unit_idx >= units.MAX_UNITS) return null;
        if (self.unit_to_worker[unit_idx]) |existing| {
            self.worker_data[existing] = WorkerData.init();
            return existing;
        }
        if (self.count >= MAX_WORKERS) return null;

        const worker_idx = self.count;
        self.worker_data[worker_idx] = WorkerData.init();
        self.unit_to_worker[unit_idx] = worker_idx;
        self.count += 1;
        return worker_idx;
    }

    pub fn getWorkerData(self: *WorkerManager, unit_idx: usize) ?*WorkerData {
        if (unit_idx >= units.MAX_UNITS) return null;
        if (self.unit_to_worker[unit_idx]) |worker_idx| {
            return &self.worker_data[worker_idx];
        }
        return null;
    }

    pub fn isWorker(self: *const WorkerManager, unit_idx: usize) bool {
        if (unit_idx >= units.MAX_UNITS) return false;
        return self.unit_to_worker[unit_idx] != null;
    }
};

// Capturable neutral Oil Derrick tech structures (classic C&C Generals passive income!)
pub const MAX_OIL_DERRICKS = 4;

pub const OilDerrickEvent = struct {
    x: f32,
    y: f32,
    faction: types.Faction,
    is_capture: bool, // true = newly captured (+$250), false = income tick (+$60)
};

pub const OilDerrick = struct {
    x: f32,
    y: f32,
    owner: ?types.Faction,
    capturing_faction: ?types.Faction,
    capture_progress: f32, // 0.0..1.0
    income_timer: f32,

    pub fn create(x: f32, y: f32) OilDerrick {
        return .{
            .x = x,
            .y = y,
            .owner = null,
            .capturing_faction = null,
            .capture_progress = 0.0,
            .income_timer = 0.0,
        };
    }
};

pub const OilDerrickManager = struct {
    derricks: [MAX_OIL_DERRICKS]OilDerrick,
    count: usize,

    pub fn init() OilDerrickManager {
        return .{ .derricks = undefined, .count = 0 };
    }

    pub fn addDerrick(self: *OilDerrickManager, x: f32, y: f32) void {
        if (self.count < MAX_OIL_DERRICKS) {
            self.derricks[self.count] = OilDerrick.create(x, y);
            self.count += 1;
        }
    }

    pub fn update(
        self: *OilDerrickManager,
        dt: f32,
        unit_manager: *const units.UnitManager,
        player_faction: types.Faction,
        player_money: *i32,
        ai_factions: [2]types.Faction,
        ai_money: *[2]i32,
    ) ?OilDerrickEvent {
        var event: ?OilDerrickEvent = null;
        const cap_radius_sq: f32 = 95.0 * 95.0;

        for (self.derricks[0..self.count]) |*d| {
            // Check which factions have alive ground units within capture radius
            var usa_near = false;
            var chi_near = false;
            var gla_near = false;
            for (unit_manager.units[0..unit_manager.count]) |u| {
                if (!u.is_alive or u.is_aircraft) continue;
                const dx = u.x - d.x;
                const dy = u.y - d.y;
                if (dx * dx + dy * dy <= cap_radius_sq) {
                    switch (u.faction) {
                        .USA => usa_near = true,
                        .China => chi_near = true,
                        .GLA => gla_near = true,
                    }
                }
            }

            var just_captured = false;
            const present_count: u8 = @as(u8, @intFromBool(usa_near)) + @as(u8, @intFromBool(chi_near)) + @as(u8, @intFromBool(gla_near));
            if (present_count == 1) {
                const sole: types.Faction = if (usa_near) .USA else if (chi_near) .China else .GLA;
                if (d.owner == null or d.owner.? != sole) {
                    if (d.capturing_faction == null or d.capturing_faction.? != sole) {
                        d.capturing_faction = sole;
                        d.capture_progress = 0.0;
                    }
                    d.capture_progress += dt / 3.0;
                    if (d.capture_progress >= 1.0) {
                        d.owner = sole;
                        d.capturing_faction = null;
                        d.capture_progress = 0.0;
                        d.income_timer = 0.0;
                        just_captured = true;
                        creditFaction(sole, 250, player_faction, player_money, ai_factions, ai_money);
                        event = .{ .x = d.x, .y = d.y, .faction = sole, .is_capture = true };
                    }
                } else {
                    d.capturing_faction = null;
                    d.capture_progress = 0.0;
                }
            } else if (present_count == 0) {
                d.capture_progress = @max(0.0, d.capture_progress - dt * 0.25);
                if (d.capture_progress <= 0) d.capturing_faction = null;
            }

            // Passive income tick for owner (+$60 every 3 seconds)
            if (!just_captured) {
                if (d.owner) |own| {
                    d.income_timer += dt;
                    if (d.income_timer >= 3.0) {
                        d.income_timer -= 3.0;
                        creditFaction(own, 60, player_faction, player_money, ai_factions, ai_money);
                        if (event == null) {
                            event = .{ .x = d.x, .y = d.y, .faction = own, .is_capture = false };
                        }
                    }
                }
            }
        }
        return event;
    }

    fn creditFaction(
        faction: types.Faction,
        amount: i32,
        player_faction: types.Faction,
        player_money: *i32,
        ai_factions: [2]types.Faction,
        ai_money: *[2]i32,
    ) void {
        if (faction == player_faction) {
            player_money.* += amount;
        } else {
            for (0..2) |i| {
                if (ai_factions[i] == faction) {
                    ai_money[i] += amount;
                    break;
                }
            }
        }
    }
};

test "oil derrick captures when uncontested and yields passive income" {
    var odm = OilDerrickManager.init();
    odm.addDerrick(500, 500);
    var um = units.UnitManager.init();
    _ = um.addUnit(units.Unit.create(520, 500, .USA, .Infantry));
    var p_money: i32 = 0;
    var ai_money = [2]i32{ 0, 0 };

    // Capture takes 3 seconds -> grants +$250 bonus
    const ev1 = odm.update(3.1, &um, .USA, &p_money, .{ .China, .GLA }, &ai_money);
    try std.testing.expect(ev1 != null and ev1.?.is_capture);
    try std.testing.expectEqual(@as(i32, 250), p_money);

    // Next 3 seconds -> +$60 income tick
    const ev2 = odm.update(3.1, &um, .USA, &p_money, .{ .China, .GLA }, &ai_money);
    try std.testing.expect(ev2 != null and !ev2.?.is_capture);
    try std.testing.expectEqual(@as(i32, 310), p_money);
}
