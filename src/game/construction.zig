// Building construction system
const std = @import("std");
const types = @import("types.zig");
const buildings = @import("buildings.zig");
const resources = @import("resources.zig");
const fog = @import("fog.zig");
const maps = @import("maps.zig");

// Construction state for buildings being built
pub const ConstructionState = enum {
    None,
    Placing, // Player is positioning the building
    Building, // Building is under construction
    Complete,
};

// Building placement data (x, y are center world coordinates)
pub const BuildPlacement = struct {
    building_type: types.BuildingType,
    x: f32,
    y: f32,
    is_valid: bool, // Can it be placed here?
    faction: types.Faction,

    pub fn init(btype: types.BuildingType, faction: types.Faction) BuildPlacement {
        return BuildPlacement{
            .building_type = btype,
            .x = 0,
            .y = 0,
            .is_valid = false,
            .faction = faction,
        };
    }

    pub fn topLeftX(self: *const BuildPlacement) f32 {
        const stats = types.getBuildingStats(self.building_type);
        return self.x - stats.width * 0.5;
    }

    pub fn topLeftY(self: *const BuildPlacement) f32 {
        const stats = types.getBuildingStats(self.building_type);
        return self.y - stats.height * 0.5;
    }

    pub fn updatePosition(
        self: *BuildPlacement,
        world_x: f32,
        world_y: f32,
        map_type: types.MapType,
        building_manager: *const buildings.BuildingManager,
        supply_manager: *const resources.SupplyManager,
        sites: []const ConstructionSite,
        fog_of_war: ?*const fog.FogOfWar,
    ) void {
        self.x = world_x;
        self.y = world_y;

        const stats = types.getBuildingStats(self.building_type);
        const tlx = world_x - stats.width * 0.5;
        const tly = world_y - stats.height * 0.5;

        // 1. Must stay inside world bounds
        if (tlx < 12.0 or tly < 12.0 or
            tlx + stats.width > types.WORLD_WIDTH - 12.0 or
            tly + stats.height > types.WORLD_HEIGHT - 12.0)
        {
            self.is_valid = false;
            return;
        }

        // 2. Must be in explored territory if fog of war is active
        if (fog_of_war) |fow| {
            if (!fow.isExplored(world_x, world_y)) {
                self.is_valid = false;
                return;
            }
        }

        // 3. Cannot overlap existing alive buildings or map obstacles (water/rock/city blocks)
        if (building_manager.overlapsRect(tlx, tly, stats.width, stats.height, 8.0) or
            maps.overlapsMapObstacle(map_type, tlx, tly, stats.width, stats.height, 6.0))
        {
            self.is_valid = false;
            return;
        }

        // 4. Cannot overlap other active construction sites
        for (sites) |site| {
            if (!site.is_active) continue;
            const sw = site.getWidth();
            const sh = site.getHeight();
            if (tlx - 8.0 < site.x + sw and tlx + stats.width + 8.0 > site.x and
                tly - 8.0 < site.y + sh and tly + stats.height + 8.0 > site.y)
            {
                self.is_valid = false;
                return;
            }
        }

        // 5. Cannot place directly on top of supply piles
        for (supply_manager.piles[0..supply_manager.count]) |pile| {
            const px = pile.x - 28.0;
            const py = pile.y - 28.0;
            if (tlx < px + 56.0 and tlx + stats.width > px and
                tly < py + 56.0 and tly + stats.height > py)
            {
                self.is_valid = false;
                return;
            }
        }

        self.is_valid = true;
    }
};

// Construction site - a building under construction (x, y are top-left world coordinates)
pub const ConstructionSite = struct {
    building_type: types.BuildingType,
    x: f32,
    y: f32,
    faction: types.Faction,
    progress: f32, // 0.0 to 1.0
    build_time: f32, // Total time to build
    is_active: bool,

    pub fn create(btype: types.BuildingType, top_left_x: f32, top_left_y: f32, faction: types.Faction) ConstructionSite {
        const stats = types.getBuildingStats(btype);
        return ConstructionSite{
            .building_type = btype,
            .x = top_left_x,
            .y = top_left_y,
            .faction = faction,
            .progress = 0,
            .build_time = @max(1.0, stats.build_time),
            .is_active = true,
        };
    }

    pub fn centerX(self: *const ConstructionSite) f32 {
        return self.x + self.getWidth() * 0.5;
    }

    pub fn centerY(self: *const ConstructionSite) f32 {
        return self.y + self.getHeight() * 0.5;
    }

    // Update construction progress (speed_mult boosted by nearby workers)
    pub fn update(self: *ConstructionSite, dt: f32, speed_mult: f32) bool {
        if (!self.is_active) return false;

        self.progress += (dt * speed_mult) / self.build_time;
        if (self.progress >= 1.0) {
            self.progress = 1.0;
            return true;
        }
        return false;
    }

    pub fn getWidth(self: *const ConstructionSite) f32 {
        return types.getBuildingStats(self.building_type).width;
    }

    pub fn getHeight(self: *const ConstructionSite) f32 {
        return types.getBuildingStats(self.building_type).height;
    }
};

pub const MAX_CONSTRUCTION_SITES = 12;

pub const ConstructionManager = struct {
    sites: [MAX_CONSTRUCTION_SITES]ConstructionSite,
    count: usize,

    // Current placement mode
    placement_mode: bool,
    current_placement: ?BuildPlacement,

    pub fn init() ConstructionManager {
        return ConstructionManager{
            .sites = undefined,
            .count = 0,
            .placement_mode = false,
            .current_placement = null,
        };
    }

    pub fn startPlacement(self: *ConstructionManager, btype: types.BuildingType, faction: types.Faction) void {
        self.placement_mode = true;
        self.current_placement = BuildPlacement.init(btype, faction);
    }

    pub fn cancelPlacement(self: *ConstructionManager) void {
        self.placement_mode = false;
        self.current_placement = null;
    }

    pub fn updatePlacementPosition(
        self: *ConstructionManager,
        world_x: f32,
        world_y: f32,
        map_type: types.MapType,
        building_manager: *const buildings.BuildingManager,
        supply_manager: *const resources.SupplyManager,
        fog_of_war: ?*const fog.FogOfWar,
    ) void {
        if (self.current_placement) |*placement| {
            placement.updatePosition(world_x, world_y, map_type, building_manager, supply_manager, self.sites[0..self.count], fog_of_war);
        }
    }

    // Confirm placement: stores exact top-left matching the centered ghost!
    pub fn confirmPlacement(self: *ConstructionManager) ?usize {
        if (self.current_placement) |placement| {
            if (!placement.is_valid) return null;
            if (self.count >= MAX_CONSTRUCTION_SITES) return null;

            self.sites[self.count] = ConstructionSite.create(
                placement.building_type,
                placement.topLeftX(),
                placement.topLeftY(),
                placement.faction,
            );
            self.count += 1;

            self.placement_mode = false;
            self.current_placement = null;

            return self.count - 1;
        }
        return null;
    }

    pub fn updateWithBoost(self: *ConstructionManager, dt: f32, speed_multipliers: []const f32) ?usize {
        for (self.sites[0..self.count], 0..) |*site, i| {
            const mult: f32 = if (i < speed_multipliers.len) speed_multipliers[i] else 1.0;
            if (site.is_active and site.update(dt, mult)) {
                return i;
            }
        }
        return null;
    }

    pub fn removeSite(self: *ConstructionManager, idx: usize) void {
        if (idx >= self.count) return;
        if (idx < self.count - 1) {
            self.sites[idx] = self.sites[self.count - 1];
        }
        self.count -= 1;
    }

    pub fn getSite(self: *ConstructionManager, idx: usize) ?*ConstructionSite {
        if (idx >= self.count) return null;
        return &self.sites[idx];
    }

    pub fn isPlacing(self: *const ConstructionManager) bool {
        return self.placement_mode;
    }

    pub fn getPlacement(self: *const ConstructionManager) ?*const BuildPlacement {
        if (self.current_placement) |*p| {
            return p;
        }
        return null;
    }
};

test "construction placement rejects overlaps and aligns ghost with site" {
    var cm = ConstructionManager.init();
    var bm = buildings.BuildingManager.init();
    var sm = resources.SupplyManager.init();
    _ = bm.addBuilding(buildings.Building.create(200, 200, .Barracks, .USA));

    cm.startPlacement(.PowerPlant, .USA);
    // Overlapping existing barracks should be invalid
    cm.updatePlacementPosition(220, 220, .DesertFury, &bm, &sm, null);
    try std.testing.expect(!cm.getPlacement().?.is_valid);

    // Building in Twin Rivers deep water should be invalid
    cm.updatePlacementPosition(950, 460, .TwinRivers, &bm, &sm, null);
    try std.testing.expect(!cm.getPlacement().?.is_valid);

    // Open area should be valid and confirm exact top-left
    cm.updatePlacementPosition(500, 500, .DesertFury, &bm, &sm, null);
    try std.testing.expect(cm.getPlacement().?.is_valid);
    const site_idx = cm.confirmPlacement().?;
    const stats = types.getBuildingStats(.PowerPlant);
    try std.testing.expectApproxEqAbs(500.0 - stats.width * 0.5, cm.sites[site_idx].x, 0.01);
    try std.testing.expectApproxEqAbs(500.0 - stats.height * 0.5, cm.sites[site_idx].y, 0.01);
}
