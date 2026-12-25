// Building and production module
const std = @import("std");
const types = @import("types.zig");
const units = @import("units.zig");

pub const Building = struct {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    building_type: types.BuildingType,
    faction: types.Faction,
    health: f32,
    max_health: f32,
    is_alive: bool,
    is_repairing: bool,
    has_rally: bool,
    rally_x: f32,
    rally_y: f32,
    turret_angle: f32,
    attack_timer: f32,
    hit_flash: f32,

    pub fn create(x: f32, y: f32, building_type: types.BuildingType, faction: types.Faction) Building {
        const stats = types.getBuildingStats(building_type);
        const clamped_x = std.math.clamp(x, 10.0, types.WORLD_WIDTH - stats.width - 10.0);
        const clamped_y = std.math.clamp(y, 10.0, types.WORLD_HEIGHT - stats.height - 10.0);
        return Building{
            .x = clamped_x,
            .y = clamped_y,
            .width = stats.width,
            .height = stats.height,
            .building_type = building_type,
            .faction = faction,
            .health = stats.health,
            .max_health = stats.health,
            .is_alive = true,
            .is_repairing = false,
            .has_rally = false,
            .rally_x = clamped_x + stats.width + 35.0,
            .rally_y = clamped_y + stats.height * 0.5,
            .turret_angle = 0.0,
            .attack_timer = 0.0,
            .hit_flash = 0.0,
        };
    }

    pub fn centerX(self: *const Building) f32 {
        return self.x + self.width * 0.5;
    }

    pub fn centerY(self: *const Building) f32 {
        return self.y + self.height * 0.5;
    }

    pub fn distanceToPoint(self: *const Building, px: f32, py: f32) f32 {
        // Distance from point to closest point on building rectangle
        const cx = std.math.clamp(px, self.x, self.x + self.width);
        const cy = std.math.clamp(py, self.y, self.y + self.height);
        const dx = px - cx;
        const dy = py - cy;
        return @sqrt(dx * dx + dy * dy);
    }

    pub fn takeDamage(self: *Building, dmg: f32) bool {
        if (!self.is_alive) return false;
        self.health -= dmg;
        self.hit_flash = 0.13;
        if (self.health <= 0) {
            self.health = 0;
            self.is_alive = false;
            self.is_repairing = false;
            return true; // destroyed
        }
        return false;
    }

    pub fn setRallyPoint(self: *Building, wx: f32, wy: f32) void {
        self.has_rally = true;
        self.rally_x = std.math.clamp(wx, 20.0, types.WORLD_WIDTH - 20.0);
        self.rally_y = std.math.clamp(wy, 20.0, types.WORLD_HEIGHT - 20.0);
    }

    pub fn sellValue(self: *const Building) i32 {
        const stats = types.getBuildingStats(self.building_type);
        const hp_ratio = if (self.max_health > 0) self.health / self.max_health else 0.0;
        return @intFromFloat(@as(f32, @floatFromInt(stats.cost)) * 0.5 * @max(0.25, hp_ratio));
    }

    pub fn canProduce(self: *const Building, unit_type: types.UnitType) bool {
        if (!self.is_alive) return false;
        return switch (self.building_type) {
            .CommandCenter => unit_type == .Worker,
            .Barracks => unit_type == .Infantry or unit_type == .Worker,
            .WarFactory => unit_type == .Crusader or unit_type == .Paladin or
                unit_type == .Humvee or unit_type == .Comanche or
                unit_type == .Battlemaster or unit_type == .Overlord or
                unit_type == .Technical or unit_type == .Scorpion or
                unit_type == .QuadCannon,
            else => false,
        };
    }

    pub fn getSpawnPoint(self: *const Building) struct { x: f32, y: f32 } {
        const sx = if (self.x + self.width + 26.0 < types.WORLD_WIDTH - 24.0)
            self.x + self.width + 26.0
        else
            self.x - 26.0;
        return .{
            .x = std.math.clamp(sx, 24.0, types.WORLD_WIDTH - 24.0),
            .y = std.math.clamp(self.y + self.height * 0.5, 24.0, types.WORLD_HEIGHT - 24.0),
        };
    }
};

// Production queue item (tracks its own source building!)
pub const ProductionItem = struct {
    unit_type: types.UnitType,
    building_idx: usize,
    progress: f32, // 0.0 to 1.0
    build_time: f32,
    cost: i32,
};

pub const CompletedProduction = struct {
    unit_type: types.UnitType,
    building_idx: usize,
};

pub const MAX_QUEUE_ITEMS = 16;

// Production queue (supports simultaneous parallel production across distinct buildings!)
pub const ProductionQueue = struct {
    items: [MAX_QUEUE_ITEMS]ProductionItem,
    count: usize,
    building_idx: usize, // Legacy alias to front item's building_idx

    pub fn init() ProductionQueue {
        return ProductionQueue{
            .items = undefined,
            .count = 0,
            .building_idx = 0,
        };
    }

    pub fn queueUnit(self: *ProductionQueue, unit_type: types.UnitType, faction: types.Faction, building_idx: usize) bool {
        if (self.count >= MAX_QUEUE_ITEMS) return false;

        const stats = types.getUnitStats(unit_type, faction);
        self.items[self.count] = ProductionItem{
            .unit_type = unit_type,
            .building_idx = building_idx,
            .progress = 0.0,
            .build_time = stats.build_time,
            .cost = stats.cost,
        };
        self.count += 1;
        self.building_idx = self.items[0].building_idx;
        return true;
    }

    pub fn update(self: *ProductionQueue, dt: f32) ?CompletedProduction {
        var out: [MAX_QUEUE_ITEMS]CompletedProduction = undefined;
        const n = self.updateParallel(dt, &out);
        if (n > 0) return out[0];
        return null;
    }

    /// Advances the earliest queued item for EACH distinct building in parallel!
    /// Returns the number of completed items written into `out`.
    pub fn updateParallel(self: *ProductionQueue, dt: f32, out: []CompletedProduction) usize {
        if (self.count == 0) return 0;

        var seen_buildings: [MAX_QUEUE_ITEMS]usize = undefined;
        var seen_count: usize = 0;

        for (0..self.count) |i| {
            const b_idx = self.items[i].building_idx;
            var already_seen = false;
            for (seen_buildings[0..seen_count]) |sb| {
                if (sb == b_idx) {
                    already_seen = true;
                    break;
                }
            }
            if (!already_seen) {
                seen_buildings[seen_count] = b_idx;
                seen_count += 1;
                self.items[i].progress += dt / self.items[i].build_time;
            }
        }

        // Collect all items that reached 100% progress and compact the queue preserving order
        var completed_count: usize = 0;
        var write: usize = 0;
        for (0..self.count) |read| {
            if (self.items[read].progress >= 1.0 and completed_count < out.len) {
                out[completed_count] = .{
                    .unit_type = self.items[read].unit_type,
                    .building_idx = self.items[read].building_idx,
                };
                completed_count += 1;
            } else {
                self.items[write] = self.items[read];
                write += 1;
            }
        }
        self.count = write;
        self.building_idx = if (self.count > 0) self.items[0].building_idx else 0;
        return completed_count;
    }

    pub fn getBuildingProgress(self: *const ProductionQueue, bld_idx: usize) ?f32 {
        for (self.items[0..self.count]) |item| {
            if (item.building_idx == bld_idx) return item.progress;
        }
        return null;
    }

    pub fn cancelLast(self: *ProductionQueue) ?i32 {
        if (self.count == 0) return null;
        self.count -= 1;
        return self.items[self.count].cost;
    }

    pub fn cancelForBuilding(self: *ProductionQueue, bld_idx: usize) i32 {
        var refund: i32 = 0;
        var write: usize = 0;
        for (0..self.count) |read| {
            if (self.items[read].building_idx == bld_idx) {
                refund += self.items[read].cost;
            } else {
                self.items[write] = self.items[read];
                write += 1;
            }
        }
        self.count = write;
        self.building_idx = if (self.count > 0) self.items[0].building_idx else 0;
        return refund;
    }

    pub fn getProgress(self: *const ProductionQueue) f32 {
        if (self.count == 0) return 0;
        return self.items[0].progress;
    }

    pub fn countQueuedOfType(self: *const ProductionQueue, unit_type: types.UnitType) usize {
        var n: usize = 0;
        for (self.items[0..self.count]) |item| {
            if (item.unit_type == unit_type) n += 1;
        }
        return n;
    }

    pub fn getCost(unit_type: types.UnitType, faction: types.Faction) i32 {
        return types.getUnitStats(unit_type, faction).cost;
    }
};

pub const MAX_BUILDINGS = 64;

pub const BuildingManager = struct {
    buildings: [MAX_BUILDINGS]Building,
    count: usize,

    pub fn init() BuildingManager {
        return BuildingManager{
            .buildings = undefined,
            .count = 0,
        };
    }

    pub fn addBuilding(self: *BuildingManager, building: Building) ?usize {
        if (self.count < MAX_BUILDINGS) {
            self.buildings[self.count] = building;
            self.count += 1;
            return self.count - 1;
        }
        for (0..self.count) |i| {
            if (!self.buildings[i].is_alive) {
                self.buildings[i] = building;
                return i;
            }
        }
        return null;
    }

    pub fn getBuilding(self: *BuildingManager, idx: usize) ?*Building {
        if (idx >= self.count) return null;
        return &self.buildings[idx];
    }

    pub fn getBuildingConst(self: *const BuildingManager, idx: usize) ?*const Building {
        if (idx >= self.count) return null;
        return &self.buildings[idx];
    }

    pub fn getBuildings(self: *BuildingManager) []Building {
        return self.buildings[0..self.count];
    }

    pub fn calculatePower(self: *const BuildingManager, faction: types.Faction) struct { produced: i32, consumed: i32, net: i32 } {
        var produced: i32 = 0;
        var consumed: i32 = 0;
        for (self.buildings[0..self.count]) |b| {
            if (!b.is_alive or b.faction != faction) continue;
            const p = types.getBuildingStats(b.building_type).power;
            if (p >= 0) {
                produced += p;
            } else {
                consumed += -p;
            }
        }
        return .{ .produced = produced, .consumed = consumed, .net = produced - consumed };
    }

    pub fn overlapsRect(self: *const BuildingManager, x: f32, y: f32, w: f32, h: f32, pad: f32) bool {
        for (self.buildings[0..self.count]) |b| {
            if (!b.is_alive) continue;
            if (x - pad < b.x + b.width and x + w + pad > b.x and
                y - pad < b.y + b.height and y + h + pad > b.y)
            {
                return true;
            }
        }
        return false;
    }

    /// Classic C&C Generals base support: War Factories auto-repair nearby friendly vehicles,
    /// Barracks heal nearby friendly infantry & workers, and Command Centers repair nearby workers.
    pub fn supportNearbyUnits(self: *const BuildingManager, unit_manager: *units.UnitManager, dt: f32) usize {
        var healed_count: usize = 0;
        const radius: f32 = 135.0;
        for (self.buildings[0..self.count]) |b| {
            if (!b.is_alive) continue;
            if (b.building_type != .WarFactory and b.building_type != .Barracks and b.building_type != .CommandCenter) continue;
            const cx = b.centerX();
            const cy = b.centerY();

            for (unit_manager.getUnits()) |*u| {
                if (!u.is_alive or u.faction != b.faction or u.health >= u.max_health) continue;
                const is_inf = u.unit_type == .Infantry or u.unit_type == .Worker;
                if (b.building_type == .CommandCenter and u.unit_type != .Worker) continue;
                if (b.building_type == .Barracks and !is_inf) continue;
                if (b.building_type == .WarFactory and is_inf) continue;

                if (u.distanceToPoint(cx, cy) <= radius) {
                    const rate: f32 = if (b.building_type == .WarFactory) 24.0 else 16.0;
                    u.health = @min(u.max_health, u.health + rate * dt);
                    healed_count += 1;
                }
            }
        }
        return healed_count;
    }
};

test "production queue preserves per-building indices, trains in parallel, and cancels cleanly" {
    var q = ProductionQueue.init();
    try std.testing.expect(q.queueUnit(.Infantry, .USA, 1));
    try std.testing.expect(q.queueUnit(.Crusader, .USA, 2));
    // After 5.0s, Infantry (4s) finishes AND Crusader (9s) has progressed > 50% simultaneously!
    const done1 = q.update(5.0);
    try std.testing.expect(done1 != null);
    try std.testing.expectEqual(@as(usize, 1), done1.?.building_idx);
    try std.testing.expectEqual(types.UnitType.Infantry, done1.?.unit_type);
    try std.testing.expect(q.getBuildingProgress(2).? > 0.5);
    const refund = q.cancelForBuilding(2);
    try std.testing.expectEqual(@as(i32, 800), refund);
    try std.testing.expectEqual(@as(usize, 0), q.count);
}

test "building power calculation reflects alive structures" {
    var bm = BuildingManager.init();
    _ = bm.addBuilding(Building.create(100, 100, .PowerPlant, .USA));
    const idx = bm.addBuilding(Building.create(200, 100, .WarFactory, .USA)).?;
    const p1 = bm.calculatePower(.USA);
    try std.testing.expectEqual(@as(i32, 10), p1.produced);
    try std.testing.expectEqual(@as(i32, 3), p1.consumed);
    try std.testing.expectEqual(@as(i32, 7), p1.net);
    try std.testing.expect(bm.buildings[idx].takeDamage(9999));
    const p2 = bm.calculatePower(.USA);
    try std.testing.expectEqual(@as(i32, 10), p2.net);
}

test "war factory repairs nearby vehicles and barracks heals infantry" {
    var bm = BuildingManager.init();
    var um = units.UnitManager.init();
    _ = bm.addBuilding(Building.create(100, 100, .WarFactory, .USA));
    _ = bm.addBuilding(Building.create(300, 100, .Barracks, .USA));

    const tank_idx = um.addUnit(units.Unit.create(200, 140, .USA, .Crusader)).?;
    const inf_idx = um.addUnit(units.Unit.create(340, 180, .USA, .Infantry)).?;
    um.units[tank_idx].health = 50;
    um.units[inf_idx].health = 20;

    const healed = bm.supportNearbyUnits(&um, 1.0);
    try std.testing.expectEqual(@as(usize, 2), healed);
    try std.testing.expect(um.units[tank_idx].health > 50);
    try std.testing.expect(um.units[inf_idx].health > 20);
}
