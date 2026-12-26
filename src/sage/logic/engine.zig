// Deterministic 30 Hz Headless SAGE GameLogic Engine (C&C Generals: Zero Hour)
// ZERO dependency on Metal, Cocoa, or Audio — compiles standalone for headless CI & replay verification!
// Driven 100% by real EA/ZHE INI templates (Registry) + real EA .map data (MapData).
//
// SuperHackers Improvements Integrated:
//   - Canonical ObjectID-sorted 30Hz step & per-frame LogicCRC (zero desyncs)
//   - ALL_SLOTS bitmask constants & slot range checks (PR #3769, #3766, #3756)
//   - Frame-rate-independent visual flash timers in LogicFrame units (PR #3800, #3790)
//   - PointDefenseLaserUpdate never targets dead objects (PR #3820)
//   - Deterministic transport/garrison containment (PR #3825, #3668)
//   - Patch 1.04p automatic idle clip reload
//   - Built-in compact .rep command stream recorder & replay verification

const std = @import("std");
const math = @import("../math.zig");
const ini_mod = @import("../ini/registry.zig");
const map_mod = @import("../map/reader.zig");
const pf_mod = @import("pathfinder.zig");

pub const LOGIC_HZ: u32 = 30;
pub const LOGIC_DT: f32 = 1.0 / 30.0;
pub const MAX_PLAYERS: usize = 8;
pub const NEUTRAL_SLOT: u8 = 8;
pub const ALL_SLOTS: u8 = 0xFF; // SuperHackers PR #3769

pub const FactionKind = enum(u8) {
    usa,
    china,
    gla,

    pub fn displayName(self: FactionKind) []const u8 {
        return switch (self) {
            .usa => "USA",
            .china => "China",
            .gla => "GLA",
        };
    }

    pub fn houseColor(self: FactionKind, slot: u8) [3]f32 {
        return switch (slot) {
            0 => .{ 0.22, 0.56, 0.96 }, // Classic Generals Blue
            1 => .{ 0.92, 0.24, 0.20 }, // Classic Generals Red
            2 => .{ 0.24, 0.80, 0.34 }, // Classic GLA Green
            3 => .{ 0.95, 0.78, 0.18 }, // Gold
            4 => .{ 0.78, 0.34, 0.92 }, // Purple
            5 => .{ 0.20, 0.85, 0.85 }, // Cyan
            6 => .{ 0.96, 0.52, 0.18 }, // Orange
            else => switch (self) {
                .usa => .{ 0.22, 0.56, 0.96 },
                .china => .{ 0.92, 0.24, 0.20 },
                .gla => .{ 0.24, 0.80, 0.34 },
            },
        };
    }
};

pub const GeneralKind = enum(u8) {
    usa_vanilla = 0,
    usa_airforce = 1,
    usa_laser = 2,
    usa_superweapon = 3,
    china_vanilla = 4,
    china_tank = 5,
    china_infantry = 6,
    china_nuke = 7,
    gla_vanilla = 8,
    gla_toxin = 9,
    gla_stealth = 10,
    gla_demo = 11,

    pub fn fromBaseFaction(f: FactionKind) GeneralKind {
        return switch (f) {
            .usa => .usa_vanilla,
            .china => .china_vanilla,
            .gla => .gla_vanilla,
        };
    }

    pub fn baseFaction(self: GeneralKind) FactionKind {
        return switch (self) {
            .usa_vanilla, .usa_airforce, .usa_laser, .usa_superweapon => .usa,
            .china_vanilla, .china_tank, .china_infantry, .china_nuke => .china,
            .gla_vanilla, .gla_toxin, .gla_stealth, .gla_demo => .gla,
        };
    }

    pub fn prefix(self: GeneralKind) []const u8 {
        return switch (self) {
            .usa_vanilla, .china_vanilla, .gla_vanilla => "",
            .usa_airforce => "AirF_",
            .usa_laser => "Lazr_",
            .usa_superweapon => "SupW_",
            .china_tank => "Tank_",
            .china_infantry => "Infa_",
            .china_nuke => "Nuke_",
            .gla_toxin => "Chem_",
            .gla_stealth => "Slth_",
            .gla_demo => "Demo_",
        };
    }

    pub fn displayName(self: GeneralKind) []const u8 {
        return switch (self) {
            .usa_vanilla => "USA",
            .usa_airforce => "USA AIR FORCE (GRANGER)",
            .usa_laser => "USA LASER (TOWNES)",
            .usa_superweapon => "USA SUPERWEAPON (ALEXANDER)",
            .china_vanilla => "CHINA",
            .china_tank => "CHINA TANK (KWAI)",
            .china_infantry => "CHINA INFANTRY (FAI)",
            .china_nuke => "CHINA NUKE (TAO)",
            .gla_vanilla => "GLA",
            .gla_toxin => "GLA TOXIN (THRAX)",
            .gla_stealth => "GLA STEALTH (KASSAD)",
            .gla_demo => "GLA DEMO (JUHZIZ)",
        };
    }

    pub fn nextInFaction(self: GeneralKind) GeneralKind {
        return switch (self) {
            .usa_vanilla => .usa_airforce,
            .usa_airforce => .usa_laser,
            .usa_laser => .usa_superweapon,
            .usa_superweapon => .usa_vanilla,
            .china_vanilla => .china_tank,
            .china_tank => .china_infantry,
            .china_infantry => .china_nuke,
            .china_nuke => .china_vanilla,
            .gla_vanilla => .gla_toxin,
            .gla_toxin => .gla_stealth,
            .gla_stealth => .gla_demo,
            .gla_demo => .gla_vanilla,
        };
    }
};

pub const BattlePlanKind = enum(u8) {
    none = 0,
    bombardment = 1,
    hold_the_line = 2,
    search_and_destroy = 3,

    pub fn displayName(self: BattlePlanKind) []const u8 {
        return switch (self) {
            .none => "NONE",
            .bombardment => "BOMBARDMENT (+20% DMG)",
            .hold_the_line => "HOLD THE LINE (+ARMOR/HEAL)",
            .search_and_destroy => "SEARCH & DESTROY (+20% RNG)",
        };
    }

    pub fn next(self: BattlePlanKind) BattlePlanKind {
        return switch (self) {
            .none => .bombardment,
            .bombardment => .hold_the_line,
            .hold_the_line => .search_and_destroy,
            .search_and_destroy => .bombardment,
        };
    }
};

pub const OrderKind = enum(u8) {
    idle,
    move,
    attack_move,
    attack_target,
    harvest,
    build_structure,
    patrol,
    hold_position,
    garrison_target,
    capture_target,
};

pub const SalvageCrate = struct {
    pos: math.Vec3,
    alive: bool = true,
    lifetime_frames: u32 = 30 * 60,
};

pub const Object = struct {
    id: u32,
    owner: u8, // 0..7 or NEUTRAL_SLOT
    template: *const ini_mod.ThingTemplate,
    pos: math.Vec3,
    prev_pos: math.Vec3,
    yaw: f32 = 0,
    prev_yaw: f32 = 0,
    turret_yaw: f32 = 0,
    hp: f32 = 100,
    max_hp: f32 = 100,
    alive: bool = true,
    is_rubble: bool = false,
    is_gla_hole: bool = false,
    gla_hole_rebuild_frames: u32 = 0,
    selected: bool = false,
    veterancy: u8 = 0, // 0=Regular, 1=Veteran, 2=Elite, 3=Heroic
    xp: f32 = 0,
    salvage_level: u8 = 0, // GLA salvage upgrades 0..2
    // Order & Pathing
    order: OrderKind = .idle,
    target_pos: math.Vec2 = .{},
    patrol_origin: math.Vec2 = .{},
    patrol_to_b: bool = true,
    target_id: u32 = 0,
    path: pf_mod.PathResult = .{},
    path_idx: usize = 0,
    // Combat (driven by real WeaponTemplate & ArmorTemplate!)
    weapon_cooldown_frames: u32 = 0,
    recoil_frames: u8 = 0,
    clip_remaining: u32 = 0,
    reload_frames: u32 = 0,
    // Economy / Harvesting
    cargo_cash: i32 = 0,
    harvest_timer_frames: u32 = 0,
    returning_to_base: bool = false,
    // Construction / Multi-Item Production Queue (up to 5 queued units!)
    under_construction: bool = false,
    repairing: bool = false,
    build_progress: f32 = 1.0,
    pending_build_tpl: ?*const ini_mod.ThingTemplate = null,
    train_queue: [5]?*const ini_mod.ThingTemplate = @splat(null),
    train_queue_len: u8 = 0,
    train_frames_left: u32 = 0,
    train_frames_total: u32 = 0,
    rally_pos: math.Vec2 = .{},
    // Containment (GarrisonContain up to 6 infantry firing out of civilian buildings,
    // AND OpenContain combat transports: Humvee / BattleBus / Helix / Overlord fireports!)
    garrison_count: u8 = 0,
    garrison_tpl: ?*const ini_mod.ThingTemplate = null,
    is_battle_bus_bunker: bool = false,
    // Point Defense Laser (Paladin / Avenger) & EMP Disable timer
    pdl_cooldown_frames: u32 = 0,
    emp_disabled_frames: u32 = 0,
    // Stealth & Detection (Zero Hour Stealth General Kassad, Stealth Fighters, Comanches, Snipers)
    cloaked: bool = false,
    stealth_reveal_frames: u32 = 0,
    last_fired_frame: u32 = 0,
    // SuperHackers PR #3800 & #3790: frame-rate-independent flash timer in LogicFrame units
    flash_end_frame: u32 = 0,
    flash_rgb: [3]f32 = .{ 1, 1, 1 },
    // Supply dock remaining cash
    supply_remaining: i32 = 30000,
};

pub const Projectile = struct {
    owner: u8,
    pos: math.Vec3,
    vel: math.Vec3,
    target_pos: math.Vec3,
    target_id: u32,
    damage: f32,
    splash_radius: f32,
    damage_type: []const u8,
    frames_left: u32,
    is_laser: bool,
    color: [4]f32,
};

pub const FxEvent = struct {
    kind: enum(u8) { explosion, muzzle, laser, repair_beam, spy_scan, superweapon, audio_event },
    pos: math.Vec3,
    pos2: math.Vec3 = math.Vec3.zero,
    radius: f32 = 20.0,
    color: [4]f32 = .{ 1.0, 0.75, 0.25, 0.9 },
    frames_left: u16 = 12,
    audio_name: []const u8 = "",
};

pub const SpyRevealZone = struct {
    pos: math.Vec2,
    radius: f32,
    frames_left: u32,
};

pub const ScorchDecal = struct {
    pos: math.Vec3,
    radius: f32,
};

pub const PlayerState = struct {
    active: bool = false,
    is_ai: bool = false,
    faction: FactionKind = .usa,
    general: GeneralKind = .usa_vanilla,
    team: u8 = 0,
    cash: i32 = 10000,
    power_produced: i32 = 0,
    power_consumed: i32 = 0,
    generals_xp: f32 = 0,
    generals_rank: u8 = 1,
    spy_cooldown_frames: u32 = 0,
    repair_cooldown_frames: u32 = 0,
    power_cooldown_frames: u32 = 0,
    superweapon_frames: u32 = 0,
    battle_plan: BattlePlanKind = .none,
    last_eva_attack_frame: u32 = 0,
    last_eva_power_frame: u32 = 0,
    // Authentic GLA Global Tunnel Network shared underground garrison pool (up to 8 units!)
    tunnel_cargo: [8]?*const ini_mod.ThingTemplate = @splat(null),
    tunnel_cargo_len: u8 = 0,
    kills: u32 = 0,
    losses: u32 = 0,
    buildings_built: u32 = 0,
    ai_timer_frames: u32 = 0,
    ai_wave_size: u32 = 4,

    pub fn isLowPower(self: *const PlayerState) bool {
        if (self.faction == .gla) return false; // Authentic GLA: zero power requirement!
        return self.power_consumed > self.power_produced;
    }
};

pub const CommandKind = enum(u8) {
    move,
    attack_move,
    attack_target,
    patrol,
    hold_position,
    scatter,
    stop,
    train_unit,
    cancel_train,
    build_structure,
    sell_structure,
    repair_or_retreat,
    set_rally,
    garrison_building,
    unload_garrison,
    capture_building,
    set_battle_plan,
    train_hero,
    spy_satellite,
    emergency_repair,
    generals_power,
};

pub const PlayerCommand = struct {
    logic_frame: u32 = 0,
    slot: u8 = 0,
    kind: CommandKind = .stop,
    unit_id: u32 = 0,
    target_id: u32 = 0,
    pos: math.Vec2 = .{},
    template_name: []const u8 = "",
};

pub const FactionRoster = struct {
    hq: []const u8,
    dozer: []const u8,
    power: []const u8,
    supply: []const u8,
    barracks: []const u8,
    war_factory: []const u8,
    infantry_basic: []const u8,
    infantry_at: []const u8,
    vehicle_light: []const u8,
    vehicle_mbt: []const u8,
    vehicle_heavy: []const u8,
    harvester: []const u8,
};

pub fn rosterForFaction(f: FactionKind) FactionRoster {
    return switch (f) {
        .usa => .{
            .hq = "AmericaCommandCenter",
            .dozer = "AmericaVehicleDozer",
            .power = "AmericaPowerPlant",
            .supply = "AmericaSupplyCenter",
            .barracks = "AmericaBarracks",
            .war_factory = "AmericaWarFactory",
            .infantry_basic = "AmericaInfantryRanger",
            .infantry_at = "AmericaInfantryMissileDefender",
            .vehicle_light = "AmericaVehicleHumvee",
            .vehicle_mbt = "AmericaTankCrusader",
            .vehicle_heavy = "AmericaTankPaladin",
            .harvester = "AmericaVehicleChinook",
        },
        .china => .{
            .hq = "ChinaCommandCenter",
            .dozer = "ChinaVehicleDozer",
            .power = "ChinaPowerPlant",
            .supply = "ChinaSupplyCenter",
            .barracks = "ChinaBarracks",
            .war_factory = "ChinaWarFactory",
            .infantry_basic = "ChinaInfantryRedGuard",
            .infantry_at = "ChinaInfantryTankHunter",
            .vehicle_light = "ChinaTankGattling",
            .vehicle_mbt = "ChinaTankBattleMaster",
            .vehicle_heavy = "ChinaTankOverlord",
            .harvester = "ChinaVehicleSupplyTruck",
        },
        .gla => .{
            .hq = "GLACommandCenter",
            .dozer = "GLAInfantryWorker",
            .power = "GLATunnelNetwork",
            .supply = "GLASupplyStash",
            .barracks = "GLABarracks",
            .war_factory = "GLAArmsDealer",
            .infantry_basic = "GLAInfantryRebel",
            .infantry_at = "GLAInfantryRPG",
            .vehicle_light = "GLAVehicleTechnical",
            .vehicle_mbt = "GLATankScorpion",
            .vehicle_heavy = "GLATankMarauder",
            .harvester = "GLAInfantryWorker",
        },
    };
}

pub const FOG_GRID_SIZE: usize = 64;

pub const GameLogic = struct {
    allocator: std.mem.Allocator,
    reg: *const ini_mod.Registry,
    map: *const map_mod.MapData,
    pathfinder: pf_mod.Pathfinder,
    logic_frame: u32 = 0,
    next_object_id: u32 = 1,
    prng: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x5A6E_2003),
    players: [MAX_PLAYERS]PlayerState = @splat(.{}),
    objects: std.ArrayListUnmanaged(Object) = .empty,
    projectiles: std.ArrayListUnmanaged(Projectile) = .empty,
    fx_events: std.ArrayListUnmanaged(FxEvent) = .empty,
    crates: std.ArrayListUnmanaged(SalvageCrate) = .empty,
    spy_zones: std.ArrayListUnmanaged(SpyRevealZone) = .empty,
    scorches: std.ArrayListUnmanaged(ScorchDecal) = .empty,
    replay_log: std.ArrayListUnmanaged(PlayerCommand) = .empty,
    /// Player 0 Fog of War grid (0=shroud, 1=explored/fogged, 2=visible now)
    fog_grid: [FOG_GRID_SIZE * FOG_GRID_SIZE]u8 = @splat(0),
    fog_enabled: bool = true,
    /// SuperHackers Patch 1.04p gameplay fixes toggle (set false via --retail-104)
    patch_104p_enabled: bool = true,
    last_alert_pos: ?math.Vec2 = null,
    winner_team: ?u8 = null,

    pub fn init(allocator: std.mem.Allocator, reg: *const ini_mod.Registry, map: *const map_mod.MapData) !GameLogic {
        return .{
            .allocator = allocator,
            .reg = reg,
            .map = map,
            .pathfinder = try pf_mod.Pathfinder.initFromMap(allocator, map),
        };
    }

    pub fn deinit(self: *GameLogic) void {
        self.pathfinder.deinit();
        self.objects.deinit(self.allocator);
        self.projectiles.deinit(self.allocator);
        self.fx_events.deinit(self.allocator);
        self.crates.deinit(self.allocator);
        self.spy_zones.deinit(self.allocator);
        self.scorches.deinit(self.allocator);
        self.replay_log.deinit(self.allocator);
    }

    /// Validates whether a structure footprint can legally be placed on the 3D terrain.
    pub fn canPlaceBuilding(self: *const GameLogic, wx: f32, wy: f32, radius: f32) bool {
        if (wx < 40.0 or wy < 40.0 or wx > self.map.worldWidth() - 40.0 or wy > self.map.worldHeight() - 40.0) return false;
        const cx: i32 = @intFromFloat(wx / map_mod.CELL_SIZE);
        const cy: i32 = @intFromFloat(wy / map_mod.CELL_SIZE);
        const r_cells: i32 = @max(1, @as(i32, @intFromFloat(@ceil(radius / map_mod.CELL_SIZE))));
        var dy: i32 = -r_cells;
        while (dy <= r_cells) : (dy += 1) {
            var dx: i32 = -r_cells;
            while (dx <= r_cells) : (dx += 1) {
                const nx = cx + dx;
                const ny = cy + dy;
                if (nx < 0 or ny < 0 or nx >= @as(i32, @intCast(self.pathfinder.width)) or ny >= @as(i32, @intCast(self.pathfinder.height))) return false;
                if (!self.pathfinder.cells[@as(usize, @intCast(ny)) * self.pathfinder.width + @as(usize, @intCast(nx))].isGroundPassable()) return false;
            }
        }
        return true;
    }

    pub fn isVisibleToPlayer0(self: *const GameLogic, wx: f32, wy: f32) bool {
        if (!self.fog_enabled) return true;
        const gx: usize = @min(FOG_GRID_SIZE - 1, @as(usize, @intFromFloat(std.math.clamp(wx / @max(1.0, self.map.worldWidth()), 0.0, 0.999) * @as(f32, FOG_GRID_SIZE))));
        const gy: usize = @min(FOG_GRID_SIZE - 1, @as(usize, @intFromFloat(std.math.clamp(wy / @max(1.0, self.map.worldHeight()), 0.0, 0.999) * @as(f32, FOG_GRID_SIZE))));
        return self.fog_grid[gy * FOG_GRID_SIZE + gx] == 2;
    }

    pub fn fogStateAtCell(self: *const GameLogic, gx: usize, gy: usize) u8 {
        if (!self.fog_enabled) return 2;
        if (gx >= FOG_GRID_SIZE or gy >= FOG_GRID_SIZE) return 0;
        return self.fog_grid[gy * FOG_GRID_SIZE + gx];
    }

    fn updateFogOfWar(self: *GameLogic) void {
        // Demote currently-visible (2) -> explored/fogged (1)
        for (&self.fog_grid) |*c| {
            if (c.* == 2) c.* = 1;
        }
        const mw = @max(1.0, self.map.worldWidth());
        const mh = @max(1.0, self.map.worldHeight());
        const cell_w = mw / @as(f32, FOG_GRID_SIZE);
        const cell_h = mh / @as(f32, FOG_GRID_SIZE);

        for (self.objects.items) |o| {
            if (!o.alive or o.owner != 0) continue;
            const radius = @max(220.0, @max(o.template.vision_range, o.template.shroud_clearing_range));
            self.revealFogCircle(o.pos.x, o.pos.y, radius, cell_w, cell_h);
        }
        for (self.spy_zones.items) |sz| {
            self.revealFogCircle(sz.pos.x, sz.pos.y, sz.radius, cell_w, cell_h);
        }
    }

    fn revealFogCircle(self: *GameLogic, wx: f32, wy: f32, radius: f32, cell_w: f32, cell_h: f32) void {
        const r2 = radius * radius;
        const fog_max: f32 = @floatFromInt(FOG_GRID_SIZE - 1);
        const min_gx: usize = @intFromFloat(std.math.clamp((wx - radius) / cell_w, 0.0, fog_max));
        const max_gx: usize = @intFromFloat(std.math.clamp((wx + radius) / cell_w, 0.0, fog_max));
        const min_gy: usize = @intFromFloat(std.math.clamp((wy - radius) / cell_h, 0.0, fog_max));
        const max_gy: usize = @intFromFloat(std.math.clamp((wy + radius) / cell_h, 0.0, fog_max));
        var gy = min_gy;
        while (gy <= max_gy) : (gy += 1) {
            const cy = (@as(f32, @floatFromInt(gy)) + 0.5) * cell_h;
            var gx = min_gx;
            while (gx <= max_gx) : (gx += 1) {
                const cx = (@as(f32, @floatFromInt(gx)) + 0.5) * cell_w;
                const dx = cx - wx;
                const dy = cy - wy;
                if (dx * dx + dy * dy <= r2) {
                    self.fog_grid[gy * FOG_GRID_SIZE + gx] = 2;
                }
            }
        }
    }

    /// True for neutral or contestable Tech Oil Derricks & Tech Structures.
    pub fn isCapturableTech(tpl: *const ini_mod.ThingTemplate) bool {
        if (!tpl.is_structure or tpl.is_command_center) return false;
        return std.mem.indexOf(u8, tpl.name, "Oil") != null or
            std.mem.indexOf(u8, tpl.name, "Derrick") != null or
            std.mem.indexOf(u8, tpl.name, "TechBuilding") != null;
    }

    /// True for OpenContain combat transports (Humvee, BattleBus, Helix, Overlord Bunker).
    pub fn isCombatTransport(tpl: *const ini_mod.ThingTemplate) bool {
        if (!tpl.is_vehicle and !tpl.is_aircraft) return false;
        return std.mem.indexOf(u8, tpl.name, "Humvee") != null or
            std.mem.indexOf(u8, tpl.name, "BattleBus") != null or
            std.mem.indexOf(u8, tpl.name, "Helix") != null or
            std.mem.indexOf(u8, tpl.name, "Overlord") != null;
    }

    pub fn hasPointDefenseLaser(tpl: *const ini_mod.ThingTemplate) bool {
        return std.mem.indexOf(u8, tpl.name, "Paladin") != null or
            std.mem.indexOf(u8, tpl.name, "Avenger") != null;
    }

    pub fn heroTemplateForFaction(f: FactionKind) []const u8 {
        return switch (f) {
            .usa => "AmericaInfantryColonelBurton",
            .china => "ChinaInfantryBlackLotus",
            .gla => "GLAInfantryJarmenKell",
        };
    }

    pub fn isStealthCapable(self: *const GameLogic, o: *const Object) bool {
        if (o.template.is_stealth) return true;
        if (std.mem.indexOf(u8, o.template.name, "ColonelBurton") != null or
            std.mem.indexOf(u8, o.template.name, "BlackLotus") != null or
            std.mem.indexOf(u8, o.template.name, "JarmenKell") != null)
        {
            return true;
        }
        if (o.owner < MAX_PLAYERS and self.players[o.owner].general == .gla_stealth) {
            return !o.template.is_command_center;
        }
        return false;
    }

    /// Initializes a 1v1 Skirmish with base factions (backwards-compatible wrapper).
    pub fn startSkirmish(self: *GameLogic, p1_faction: FactionKind, p2_faction: FactionKind) !void {
        try self.startSkirmishWithGenerals(GeneralKind.fromBaseFaction(p1_faction), GeneralKind.fromBaseFaction(p2_faction));
    }

    /// Initializes a 1v1 Skirmish with any of the 12 playable Zero Hour Generals (3 base + 9 Sub-Generals)!
    pub fn startSkirmishWithGenerals(self: *GameLogic, p1_gen: GeneralKind, p2_gen: GeneralKind) !void {
        self.logic_frame = 0;
        self.next_object_id = 1;
        self.prng = std.Random.DefaultPrng.init(0x5A6E_2003);
        self.objects.clearRetainingCapacity();
        self.projectiles.clearRetainingCapacity();
        self.fx_events.clearRetainingCapacity();
        self.crates.clearRetainingCapacity();
        self.spy_zones.clearRetainingCapacity();
        self.scorches.clearRetainingCapacity();
        self.replay_log.clearRetainingCapacity();
        @memset(&self.fog_grid, 0);
        self.last_alert_pos = null;
        self.winner_team = null;
        self.players = @splat(.{});

        // 1. Spawn neutral Supply Docks, Oil Derricks, and garrisonable Civilian Buildings from the real .map!
        var neutral_spawned: usize = 0;
        var oil_count: usize = 0;
        for (self.map.objects) |mo| {
            if (mo.is_waypoint or mo.template_name.len == 0) continue;
            const tpl = self.reg.getObject(mo.template_name) orelse continue;
            const is_oil = isCapturableTech(tpl);
            // Spawn supply sources, tech buildings, civilian buildings, and props (cap scenic props for crisp 60fps)
            const important = tpl.is_supply_source or tpl.is_garrisonable or is_oil or
                std.mem.indexOf(u8, tpl.name, "Supply") != null or
                std.mem.indexOf(u8, tpl.name, "Tech") != null;
            if (!important and neutral_spawned > 220) continue;
            if (tpl.primary_model.len == 0) continue;

            _ = try self.spawnObject(NEUTRAL_SLOT, tpl, mo.pos.x, mo.pos.y, mo.angle);
            neutral_spawned += 1;
            if (is_oil) oil_count += 1;
        }

        // Ensure contestable Tech Oil Derricks exist on every skirmish map if the map lacked them
        if (oil_count == 0) {
            if (self.resolveTemplate("TechOilDerrick", "OilDerrick")) |oil_tpl| {
                const mw = self.map.worldWidth();
                const mh = self.map.worldHeight();
                _ = try self.spawnObject(NEUTRAL_SLOT, oil_tpl, mw * 0.35, mh * 0.65, 0.0);
                _ = try self.spawnObject(NEUTRAL_SLOT, oil_tpl, mw * 0.65, mh * 0.35, 0.0);
            }
        }

        // 2. Setup Player 0 (Human) & Player 1 (AI) with exact Zero Hour Generals on real Player_1_Start / Player_2_Start!
        self.players[0] = .{ .active = true, .is_ai = false, .faction = p1_gen.baseFaction(), .general = p1_gen, .team = 0, .cash = 10000 };
        self.players[1] = .{ .active = true, .is_ai = true, .faction = p2_gen.baseFaction(), .general = p2_gen, .team = 1, .cash = 10000 };

        const s0 = self.map.start_positions[0] orelse math.Vec3{ .x = self.map.worldWidth() * 0.25, .y = self.map.worldHeight() * 0.25, .z = 0 };
        const s1 = self.map.start_positions[1] orelse math.Vec3{ .x = self.map.worldWidth() * 0.75, .y = self.map.worldHeight() * 0.75, .z = 0 };

        try self.spawnStartingBase(0, s0);
        try self.spawnStartingBase(1, s1);
        self.recomputePower();
        self.updateFogOfWar();
    }

    fn resolveGeneralTemplate(self: *const GameLogic, gen: GeneralKind, preferred: []const u8, fallback_substr: []const u8) ?*const ini_mod.ThingTemplate {
        const pfx = gen.prefix();
        if (pfx.len > 0) {
            var pbuf: [160]u8 = undefined;
            if (std.fmt.bufPrint(&pbuf, "{s}{s}", .{ pfx, preferred })) |prefixed| {
                if (self.reg.getObject(prefixed)) |t| {
                    if (t.primary_model.len > 0) return t;
                }
            } else |_| {}
        }
        return self.resolveTemplate(preferred, fallback_substr);
    }

    fn resolveTemplate(self: *const GameLogic, preferred: []const u8, fallback_substr: []const u8) ?*const ini_mod.ThingTemplate {
        if (self.reg.getObject(preferred)) |t| return t;
        var it = self.reg.objects.valueIterator();
        while (it.next()) |tp| {
            if (std.mem.indexOf(u8, tp.*.name, fallback_substr) != null and tp.*.primary_model.len > 0) {
                return tp.*;
            }
        }
        return null;
    }

    fn spawnStartingBase(self: *GameLogic, slot: u8, origin: math.Vec3) !void {
        const gen = self.players[slot].general;
        const r = rosterForFaction(self.players[slot].faction);
        const facing: f32 = if (slot == 0) 0.0 else std.math.pi;

        if (self.resolveGeneralTemplate(gen, r.hq, "CommandCenter")) |hq_tpl| {
            const hq = try self.spawnObject(slot, hq_tpl, origin.x, origin.y, facing);
            hq.rally_pos = .{ .x = origin.x + 85, .y = origin.y + 40 };
        }
        if (self.resolveGeneralTemplate(gen, r.dozer, "Dozer")) |dz_tpl| {
            _ = try self.spawnObject(slot, dz_tpl, origin.x + 65, origin.y - 35, facing);
        }
        if (self.resolveGeneralTemplate(gen, r.supply, "Supply")) |sup_tpl| {
            _ = try self.spawnObject(slot, sup_tpl, origin.x - 95, origin.y + 55, facing);
        }
        if (self.resolveGeneralTemplate(gen, r.harvester, "Chinook")) |harv_tpl| {
            const hv = try self.spawnObject(slot, harv_tpl, origin.x - 55, origin.y + 85, facing);
            hv.order = .harvest;
        }
        if (self.resolveGeneralTemplate(gen, r.power, "PowerPlant")) |pw_tpl| {
            _ = try self.spawnObject(slot, pw_tpl, origin.x - 85, origin.y - 80, facing);
        }
        if (self.resolveGeneralTemplate(gen, r.barracks, "Barracks")) |bk_tpl| {
            const bk = try self.spawnObject(slot, bk_tpl, origin.x + 110, origin.y + 70, facing);
            bk.rally_pos = .{ .x = origin.x + 165, .y = origin.y + 70 };
        }
        if (self.resolveGeneralTemplate(gen, r.war_factory, "WarFactory")) |wf_tpl| {
            const wf = try self.spawnObject(slot, wf_tpl, origin.x + 115, origin.y - 95, facing);
            wf.rally_pos = .{ .x = origin.x + 185, .y = origin.y - 75 };
        }
        // Initial vanguard squad (2 light vehicles + 1 MBT + 2 infantry) using authentic Sub-General variants!
        if (self.resolveGeneralTemplate(gen, r.vehicle_light, "Humvee")) |lt_tpl| {
            _ = try self.spawnObject(slot, lt_tpl, origin.x + 165, origin.y + 15, facing);
            _ = try self.spawnObject(slot, lt_tpl, origin.x + 165, origin.y - 25, facing);
        }
        if (self.resolveGeneralTemplate(gen, r.vehicle_mbt, "Tank")) |mbt_tpl| {
            _ = try self.spawnObject(slot, mbt_tpl, origin.x + 205, origin.y - 5, facing);
        }
        if (self.resolveGeneralTemplate(gen, r.infantry_basic, "Ranger")) |inf_tpl| {
            _ = try self.spawnObject(slot, inf_tpl, origin.x + 135, origin.y + 45, facing);
            _ = try self.spawnObject(slot, inf_tpl, origin.x + 145, origin.y + 60, facing);
        }
        // Air Force General Granger starts with an authentic Comanche gunship vanguard!
        if (gen == .usa_airforce) {
            if (self.resolveGeneralTemplate(gen, "AmericaJetComanche", "Comanche")) |com_tpl| {
                _ = try self.spawnObject(slot, com_tpl, origin.x + 175, origin.y + 55, facing);
            }
        }
    }

    pub fn spawnObject(self: *GameLogic, owner: u8, tpl: *const ini_mod.ThingTemplate, wx: f32, wy: f32, yaw: f32) !*Object {
        const clamped_x = std.math.clamp(wx, 20.0, self.map.worldWidth() - 20.0);
        const clamped_y = std.math.clamp(wy, 20.0, self.map.worldHeight() - 20.0);
        const z = self.map.sampleHeight(clamped_x, clamped_y) + (if (tpl.is_aircraft) @as(f32, 42.0) else @as(f32, 0.0));
        var max_hp = if (tpl.max_health > 1.0) tpl.max_health else 150.0;
        var start_vet: u8 = 0;
        if (owner < MAX_PLAYERS) {
            const gen = self.players[owner].general;
            if (gen == .china_tank and tpl.is_vehicle) {
                start_vet = 1;
                max_hp *= 1.15;
            } else if (gen == .china_infantry and tpl.is_infantry) {
                start_vet = 1;
                max_hp *= 1.15;
            }
        }

        const id = self.next_object_id;
        self.next_object_id += 1;

        var clip_sz: u32 = 0;
        if (tpl.weapon_primary.len > 0) {
            if (self.reg.getWeapon(tpl.weapon_primary)) |w| clip_sz = w.clip_size;
        }

        try self.objects.append(self.allocator, .{
            .id = id,
            .owner = owner,
            .template = tpl,
            .pos = .{ .x = clamped_x, .y = clamped_y, .z = z },
            .prev_pos = .{ .x = clamped_x, .y = clamped_y, .z = z },
            .yaw = yaw,
            .prev_yaw = yaw,
            .turret_yaw = yaw,
            .hp = max_hp,
            .max_hp = max_hp,
            .veterancy = start_vet,
            .clip_remaining = clip_sz,
            .rally_pos = .{ .x = clamped_x + 65, .y = clamped_y },
        });

        if (tpl.is_structure) {
            self.pathfinder.setBuildingFootprint(clamped_x, clamped_y, @max(14.0, tpl.geometry_major_radius), true);
        }
        return &self.objects.items[self.objects.items.len - 1];
    }

    pub fn findObject(self: *GameLogic, id: u32) ?*Object {
        for (self.objects.items) |*o| {
            if (o.alive and o.id == id) return o;
        }
        return null;
    }

    pub fn pushCommand(self: *GameLogic, cmd: PlayerCommand) void {
        // SuperHackers PR #3766: ignore invalid player slots safely
        if (cmd.slot >= MAX_PLAYERS or !self.players[cmd.slot].active) return;

        var stamped = cmd;
        stamped.logic_frame = self.logic_frame;
        self.replay_log.append(self.allocator, stamped) catch {};

        switch (cmd.kind) {
            .move, .attack_move, .patrol => {
                const obj = self.findObject(cmd.unit_id) orelse return;
                if (obj.owner != cmd.slot or obj.template.is_structure) return;
                obj.order = switch (cmd.kind) {
                    .move => .move,
                    .attack_move => .attack_move,
                    .patrol => .patrol,
                    else => .move,
                };
                obj.target_pos = cmd.pos;
                obj.patrol_origin = .{ .x = obj.pos.x, .y = obj.pos.y };
                obj.patrol_to_b = true;
                obj.target_id = 0;
                obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, cmd.pos, obj.template.is_aircraft);
                obj.path_idx = 0;
                if (obj.template.voice_move.len > 0 and cmd.slot == 0) {
                    self.emitAudio(obj.template.voice_move, obj.pos);
                }
            },
            .attack_target => {
                const obj = self.findObject(cmd.unit_id) orelse return;
                if (obj.owner != cmd.slot) return;
                obj.order = .attack_target;
                obj.target_id = cmd.target_id;
                if (obj.template.voice_attack.len > 0 and cmd.slot == 0) {
                    self.emitAudio(obj.template.voice_attack, obj.pos);
                }
            },
            .stop => {
                const obj = self.findObject(cmd.unit_id) orelse return;
                if (obj.owner != cmd.slot) return;
                obj.order = .idle;
                obj.target_id = 0;
                obj.path.count = 0;
            },
            .hold_position => {
                const obj = self.findObject(cmd.unit_id) orelse return;
                if (obj.owner != cmd.slot or obj.template.is_structure) return;
                obj.order = .hold_position;
                obj.path.count = 0;
            },
            .scatter => {
                const obj = self.findObject(cmd.unit_id) orelse return;
                if (obj.owner != cmd.slot or obj.template.is_structure) return;
                const ang = self.prng.random().float(f32) * std.math.tau;
                const dst = math.Vec2{
                    .x = std.math.clamp(obj.pos.x + @cos(ang) * 70.0, 40.0, self.map.worldWidth() - 40.0),
                    .y = std.math.clamp(obj.pos.y + @sin(ang) * 70.0, 40.0, self.map.worldHeight() - 40.0),
                };
                obj.order = .move;
                obj.target_pos = dst;
                obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, dst, obj.template.is_aircraft);
                obj.path_idx = 0;
            },
            .train_unit => {
                const bld = self.findObject(cmd.unit_id) orelse return;
                if (bld.owner != cmd.slot or !bld.template.is_structure or bld.train_queue_len >= 5) return;
                const gen = self.players[cmd.slot].general;
                const tpl = self.resolveGeneralTemplate(gen, cmd.template_name, cmd.template_name) orelse return;
                var cost: i32 = if (tpl.build_cost > 0) tpl.build_cost else 600;
                if ((gen == .china_tank and tpl.is_vehicle) or (gen == .china_infantry and tpl.is_infantry)) {
                    cost = @divTrunc(cost * 85, 100);
                }
                if (self.players[cmd.slot].cash < cost) return;
                self.players[cmd.slot].cash -= cost;
                bld.train_queue[bld.train_queue_len] = tpl;
                if (bld.train_queue_len == 0) {
                    const base_sec: f32 = if (tpl.build_time > 0.5) tpl.build_time else 6.0;
                    const penalty: f32 = if (self.players[cmd.slot].isLowPower()) 2.0 else 1.0;
                    const frames: u32 = @max(15, @as(u32, @intFromFloat(base_sec * penalty * @as(f32, @floatFromInt(LOGIC_HZ)))));
                    bld.train_frames_left = frames;
                    bld.train_frames_total = frames;
                }
                bld.train_queue_len += 1;
            },
            .cancel_train => {
                const bld = self.findObject(cmd.unit_id) orelse return;
                if (bld.owner != cmd.slot or bld.train_queue_len == 0) return;
                bld.train_queue_len -= 1;
                if (bld.train_queue[bld.train_queue_len]) |tpl| {
                    const cost: i32 = if (tpl.build_cost > 0) tpl.build_cost else 600;
                    self.players[cmd.slot].cash += cost;
                }
                bld.train_queue[bld.train_queue_len] = null;
                if (bld.train_queue_len == 0) {
                    bld.train_frames_left = 0;
                    bld.train_frames_total = 0;
                }
            },
            .sell_structure => {
                const bld = self.findObject(cmd.unit_id) orelse return;
                if (bld.owner != cmd.slot or !bld.template.is_structure) return;
                const cost: i32 = if (bld.template.build_cost > 0) bld.template.build_cost else 800;
                self.players[cmd.slot].cash += @divTrunc(cost, 2);
                bld.alive = false;
                self.pathfinder.setBuildingFootprint(bld.pos.x, bld.pos.y, @max(14.0, bld.template.geometry_major_radius), false);
                self.recomputePower();
            },
            .repair_or_retreat => {
                const obj = self.findObject(cmd.unit_id) orelse return;
                if (obj.owner != cmd.slot) return;
                if (obj.template.is_structure) {
                    if (obj.hp < obj.max_hp) obj.repairing = true;
                } else {
                    // Smart Tactical Retreat to nearest friendly War Factory / Barracks / HQ!
                    var best_pos: ?math.Vec2 = null;
                    var best_d2: f32 = 1e18;
                    for (self.objects.items) |other| {
                        if (!other.alive or other.owner != cmd.slot or !other.template.is_structure) continue;
                        const dx = other.pos.x - obj.pos.x;
                        const dy = other.pos.y - obj.pos.y;
                        const d2 = dx * dx + dy * dy;
                        if (d2 < best_d2) {
                            best_d2 = d2;
                            best_pos = .{ .x = other.pos.x, .y = other.pos.y };
                        }
                    }
                    if (best_pos) |bp| {
                        obj.order = .move;
                        obj.target_pos = bp;
                        obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, bp, obj.template.is_aircraft);
                        obj.path_idx = 0;
                    }
                }
            },
            .set_rally => {
                const bld = self.findObject(cmd.unit_id) orelse return;
                if (bld.owner != cmd.slot or !bld.template.is_structure) return;
                bld.rally_pos = cmd.pos;
            },
            .garrison_building => {
                const unit = self.findObject(cmd.unit_id) orelse return;
                const bld = self.findObject(cmd.target_id) orelse return;
                if (unit.owner != cmd.slot or unit.template.is_structure) return;
                const is_tunnel = std.mem.indexOf(u8, bld.template.name, "Tunnel") != null;
                if (is_tunnel and bld.owner == cmd.slot and self.players[cmd.slot].tunnel_cargo_len < 8) {
                    unit.order = .garrison_target;
                    unit.target_id = bld.id;
                    unit.path = self.pathfinder.findPath(.{ .x = unit.pos.x, .y = unit.pos.y }, .{ .x = bld.pos.x, .y = bld.pos.y }, unit.template.is_aircraft);
                    unit.path_idx = 0;
                    return;
                }
                // Authentic Zero Hour OpenContain combat transports (Humvee / BattleBus / Helix / Overlord)!
                if (unit.template.is_infantry and isCombatTransport(bld.template) and bld.owner == cmd.slot and bld.garrison_count < 5) {
                    unit.order = .garrison_target;
                    unit.target_id = bld.id;
                    unit.path = self.pathfinder.findPath(.{ .x = unit.pos.x, .y = unit.pos.y }, .{ .x = bld.pos.x, .y = bld.pos.y }, false);
                    unit.path_idx = 0;
                    return;
                }
                if (!unit.template.is_infantry or !bld.template.is_garrisonable or bld.garrison_count >= 6) return;
                if (bld.owner != NEUTRAL_SLOT and bld.owner != cmd.slot) return;
                unit.order = .garrison_target;
                unit.target_id = bld.id;
                unit.path = self.pathfinder.findPath(.{ .x = unit.pos.x, .y = unit.pos.y }, .{ .x = bld.pos.x, .y = bld.pos.y }, false);
                unit.path_idx = 0;
            },
            .unload_garrison => {
                const bld = self.findObject(cmd.unit_id) orelse return;
                if (bld.owner != cmd.slot) return;
                // Authentic GLA Tunnel Network: unload shared global tunnel pool at ANY friendly Tunnel Network!
                if (std.mem.indexOf(u8, bld.template.name, "Tunnel") != null and self.players[cmd.slot].tunnel_cargo_len > 0) {
                    const cnt = self.players[cmd.slot].tunnel_cargo_len;
                    for (0..cnt) |ti| {
                        if (self.players[cmd.slot].tunnel_cargo[ti]) |utpl| {
                            const ang = (@as(f32, @floatFromInt(ti)) / @as(f32, @floatFromInt(cnt))) * std.math.tau;
                            const r = bld.template.geometry_major_radius + 22.0;
                            _ = self.spawnObject(cmd.slot, utpl, bld.pos.x + @cos(ang) * r, bld.pos.y + @sin(ang) * r, ang) catch {};
                        }
                        self.players[cmd.slot].tunnel_cargo[ti] = null;
                    }
                    self.players[cmd.slot].tunnel_cargo_len = 0;
                    return;
                }
                if (bld.garrison_count == 0) return;
                const tpl = bld.garrison_tpl orelse return;
                const cnt = bld.garrison_count;
                bld.garrison_count = 0;
                bld.garrison_tpl = null;
                // Civilian buildings return to NEUTRAL_SLOT; Combat Transports (Humvee/Helix/BattleBus/Overlord, SuperHackers #3825) stay owned!
                if (bld.template.is_structure and !isCombatTransport(bld.template)) {
                    bld.owner = NEUTRAL_SLOT;
                }
                for (0..cnt) |gi| {
                    const ang = (@as(f32, @floatFromInt(gi)) / @as(f32, @floatFromInt(cnt))) * std.math.tau;
                    const r = bld.template.geometry_major_radius + 18.0;
                    _ = self.spawnObject(cmd.slot, tpl, bld.pos.x + @cos(ang) * r, bld.pos.y + @sin(ang) * r, ang) catch {};
                }
            },
            .set_battle_plan => {
                // Authentic USA Strategy Center Battle Plan (Bombardment / Hold the Line / Search & Destroy)
                self.players[cmd.slot].battle_plan = self.players[cmd.slot].battle_plan.next();
            },
            .train_hero => {
                // Authentic Zero Hour Faction Hero Unit (Colonel Burton / Black Lotus / Jarmen Kell — max 1 alive!)
                const hero_name = heroTemplateForFaction(self.players[cmd.slot].faction);
                for (self.objects.items) |o| {
                    if (o.alive and o.owner == cmd.slot and std.mem.eql(u8, o.template.name, hero_name)) return;
                }
                if (self.players[cmd.slot].cash < 1500) return;
                const htpl = self.resolveGeneralTemplate(self.players[cmd.slot].general, hero_name, "Infantry") orelse return;
                for (self.objects.items) |*o| {
                    if (!o.alive or o.owner != cmd.slot or !o.template.is_structure) continue;
                    if (std.mem.indexOf(u8, o.template.name, "Barracks") != null or o.template.is_command_center) {
                        self.players[cmd.slot].cash -= 1500;
                        const sx = o.pos.x + @cos(o.yaw) * (o.template.geometry_major_radius + 24.0);
                        const sy = o.pos.y + @sin(o.yaw) * (o.template.geometry_major_radius + 24.0);
                        if (self.spawnObject(cmd.slot, htpl, sx, sy, o.yaw)) |hero| {
                            hero.veterancy = 1;
                            if (cmd.slot == 0) self.emitAudio("Eva_UnitReady", hero.pos);
                        } else |_| {}
                        break;
                    }
                }
            },
            .capture_building => {
                const unit = self.findObject(cmd.unit_id) orelse return;
                const bld = self.findObject(cmd.target_id) orelse return;
                if (unit.owner != cmd.slot or !unit.template.is_infantry) return;
                if (!isCapturableTech(bld.template) or bld.owner == cmd.slot) return;
                unit.order = .capture_target;
                unit.target_id = bld.id;
                unit.path = self.pathfinder.findPath(.{ .x = unit.pos.x, .y = unit.pos.y }, .{ .x = bld.pos.x, .y = bld.pos.y }, false);
                unit.path_idx = 0;
            },
            .spy_satellite => {
                if (self.players[cmd.slot].spy_cooldown_frames > 0) return;
                const cd: u32 = if (self.players[cmd.slot].general == .usa_superweapon) 30 * 16 else 30 * 25;
                self.players[cmd.slot].spy_cooldown_frames = cd;
                self.spy_zones.append(self.allocator, .{
                    .pos = cmd.pos,
                    .radius = 480.0,
                    .frames_left = 30 * 15, // 15s reveal
                }) catch {};
                const sz = self.map.sampleHeight(cmd.pos.x, cmd.pos.y);
                self.fx_events.append(self.allocator, .{
                    .kind = .spy_scan,
                    .pos = .{ .x = cmd.pos.x, .y = cmd.pos.y, .z = sz },
                    .radius = 460.0,
                    .color = .{ 0.20, 0.88, 1.0, 0.78 },
                    .frames_left = 90,
                }) catch {};
                self.updateFogOfWar();
            },
            .emergency_repair => {
                if (self.players[cmd.slot].repair_cooldown_frames > 0) return;
                const cd: u32 = if (self.players[cmd.slot].general == .usa_superweapon) 30 * 20 else 30 * 30;
                self.players[cmd.slot].repair_cooldown_frames = cd;
                const rz = self.map.sampleHeight(cmd.pos.x, cmd.pos.y);
                const center = math.Vec3{ .x = cmd.pos.x, .y = cmd.pos.y, .z = rz };
                self.fx_events.append(self.allocator, .{
                    .kind = .explosion,
                    .pos = center,
                    .radius = 180.0,
                    .color = .{ 0.22, 0.96, 0.42, 0.92 },
                    .frames_left = 36,
                }) catch {};
                for (self.objects.items) |*o| {
                    if (!o.alive or o.owner != cmd.slot) continue;
                    const dx = o.pos.x - cmd.pos.x;
                    const dy = o.pos.y - cmd.pos.y;
                    if (dx * dx + dy * dy <= 180.0 * 180.0) {
                        const heal_pct: f32 = if (o.template.is_structure) 0.35 else 0.65;
                        o.hp = @min(o.max_hp, o.hp + o.max_hp * heal_pct);
                        o.flash_end_frame = self.logic_frame + 12;
                        o.flash_rgb = .{ 0.25, 1.0, 0.45 };
                    }
                }
            },
            .build_structure => {
                const tpl = self.reg.getObject(cmd.template_name) orelse return;
                if (!self.canPlaceBuilding(cmd.pos.x, cmd.pos.y, @max(14.0, tpl.geometry_major_radius))) return;
                const cost: i32 = if (tpl.build_cost > 0) tpl.build_cost else 800;
                if (self.players[cmd.slot].cash < cost) return;
                self.players[cmd.slot].cash -= cost;
                const b = self.spawnObject(cmd.slot, tpl, cmd.pos.x, cmd.pos.y, 0.0) catch return;
                b.under_construction = true;
                b.build_progress = 0.05;
                b.hp = @max(20.0, b.max_hp * 0.15);
                self.players[cmd.slot].buildings_built += 1;
            },
            .generals_power => {
                if (self.players[cmd.slot].power_cooldown_frames > 0) return;
                const cd: u32 = if (self.players[cmd.slot].general == .usa_superweapon) 30 * 28 else 30 * 45;
                self.players[cmd.slot].power_cooldown_frames = cd;
                const strike_z = self.map.sampleHeight(cmd.pos.x, cmd.pos.y);
                const center = math.Vec3{ .x = cmd.pos.x, .y = cmd.pos.y, .z = strike_z };
                const fac = self.players[cmd.slot].faction;
                if (fac == .gla) {
                    // Authentic GLA SCUD Storm: 5 parabolic anthrax-tipped missiles!
                    for (0..5) |mi| {
                        const ang = (@as(f32, @floatFromInt(mi)) / 5.0) * std.math.tau;
                        const ox = cmd.pos.x + @cos(ang) * 48.0;
                        const oy = cmd.pos.y + @sin(ang) * 48.0;
                        const oz = self.map.sampleHeight(ox, oy);
                        const start_p = math.Vec3{ .x = ox - 180.0, .y = oy - 120.0, .z = oz + 240.0 };
                        const end_p = math.Vec3{ .x = ox, .y = oy, .z = oz + 2.0 };
                        const flight_s: f32 = 1.0 + @as(f32, @floatFromInt(mi)) * 0.14;
                        var vel = end_p.sub(start_p).scale(1.0 / flight_s);
                        vel.z += 0.5 * 95.0 * flight_s;
                        self.projectiles.append(self.allocator, .{
                            .owner = cmd.slot,
                            .pos = start_p,
                            .vel = vel,
                            .target_pos = end_p,
                            .target_id = 0,
                            .damage = 165.0,
                            .splash_radius = 85.0,
                            .damage_type = "POISON",
                            .frames_left = @intFromFloat(flight_s * 30.0),
                            .is_laser = false,
                            .color = .{ 0.35, 0.96, 0.24, 0.96 },
                        }) catch {};
                    }
                } else {
                    self.fx_events.append(self.allocator, .{
                        .kind = .superweapon,
                        .pos = center,
                        .pos2 = .{ .x = cmd.pos.x, .y = cmd.pos.y, .z = strike_z + 280.0 },
                        .radius = if (fac == .china) 170.0 else 125.0,
                        .color = if (fac == .usa) .{ 0.25, 0.85, 1.0, 0.95 } else .{ 1.0, 0.48, 0.12, 0.95 },
                        .frames_left = 55,
                    }) catch {};
                    self.applyAreaDamage(cmd.slot, center, if (fac == .china) 175.0 else 130.0, if (fac == .china) 520.0 else 440.0, if (fac == .usa) "LASER" else "RADIATION");
                    if (self.scorches.items.len < 64) {
                        self.scorches.append(self.allocator, .{ .pos = center, .radius = 48.0 }) catch {};
                    }
                }
            },
        }
    }

    fn emitAudio(self: *GameLogic, ev: []const u8, pos: math.Vec3) void {
        self.fx_events.append(self.allocator, .{
            .kind = .audio_event,
            .pos = pos,
            .frames_left = 1,
            .audio_name = ev,
        }) catch {};
    }

    fn recomputePower(self: *GameLogic) void {
        for (&self.players) |*p| {
            p.power_produced = 0;
            p.power_consumed = 0;
        }
        for (self.objects.items) |o| {
            if (!o.alive or o.owner >= MAX_PLAYERS or o.under_construction) continue;
            const ep = o.template.energy_production;
            if (ep > 0) {
                self.players[o.owner].power_produced += ep;
            } else if (ep < 0) {
                self.players[o.owner].power_consumed += -ep;
            }
        }
    }

    /// Steps the entire simulation by exactly 1 deterministic 30Hz SAGE LogicFrame.
    pub fn step(self: *GameLogic) void {
        self.logic_frame += 1;

        // 1. Update player cooldowns, spy reveal zones, & passive income
        for (&self.players) |*p| {
            if (!p.active) continue;
            if (p.spy_cooldown_frames > 0) p.spy_cooldown_frames -= 1;
            if (p.repair_cooldown_frames > 0) p.repair_cooldown_frames -= 1;
            if (p.power_cooldown_frames > 0) p.power_cooldown_frames -= 1;
            if (p.superweapon_frames > 0) p.superweapon_frames -= 1;
            if (self.logic_frame % 90 == 0) {
                p.cash += 35;
            }
        }
        var si: usize = 0;
        while (si < self.spy_zones.items.len) {
            if (self.spy_zones.items[si].frames_left <= 1) {
                _ = self.spy_zones.swapRemove(si);
            } else {
                self.spy_zones.items[si].frames_left -= 1;
                si += 1;
            }
        }

        // 2. Step all objects in canonical ObjectID order
        const obj_count = self.objects.items.len;
        for (0..obj_count) |idx| {
            const obj = &self.objects.items[idx];
            if (!obj.alive) continue;

            obj.prev_pos = obj.pos;
            obj.prev_yaw = obj.yaw;

            if (obj.weapon_cooldown_frames > 0) obj.weapon_cooldown_frames -= 1;
            if (obj.pdl_cooldown_frames > 0) obj.pdl_cooldown_frames -= 1;
            if (obj.recoil_frames > 0) obj.recoil_frames -= 1;
            // EMP Disable stun: pauses movement, production, and combat while stunned!
            if (obj.emp_disabled_frames > 0) {
                obj.emp_disabled_frames -= 1;
                if (obj.emp_disabled_frames % 12 == 0) {
                    obj.flash_end_frame = self.logic_frame + 5;
                    obj.flash_rgb = .{ 0.22, 0.85, 1.0 };
                }
                continue;
            }
            // Hold the Line Battle Plan passive armor repair!
            if (obj.owner < MAX_PLAYERS and self.players[obj.owner].battle_plan == .hold_the_line and obj.hp < obj.max_hp and self.logic_frame % 30 == 0) {
                obj.hp = @min(obj.max_hp, obj.hp + obj.max_hp * 0.015);
            }
            // Authentic Point Defense Laser (Paladin Tank / Avenger) — SuperHackers PR #3820 safe!
            if (obj.owner < MAX_PLAYERS and obj.pdl_cooldown_frames == 0 and hasPointDefenseLaser(obj.template)) {
                const my_team = self.players[obj.owner].team;
                var pi_pdl: usize = 0;
                while (pi_pdl < self.projectiles.items.len) : (pi_pdl += 1) {
                    const proj = self.projectiles.items[pi_pdl];
                    if (proj.frames_left == 0 or proj.owner >= MAX_PLAYERS) continue;
                    if (self.players[proj.owner].team == my_team) continue;
                    const pdx = proj.pos.x - obj.pos.x;
                    const pdy = proj.pos.y - obj.pos.y;
                    if (pdx * pdx + pdy * pdy <= 135.0 * 135.0) {
                        self.fx_events.append(self.allocator, .{
                            .kind = .laser,
                            .pos = .{ .x = obj.pos.x, .y = obj.pos.y, .z = obj.pos.z + 12.0 },
                            .pos2 = proj.pos,
                            .color = .{ 0.30, 0.96, 1.0, 0.98 },
                            .frames_left = 6,
                        }) catch {};
                        _ = self.projectiles.swapRemove(pi_pdl);
                        obj.pdl_cooldown_frames = 45;
                        break;
                    }
                }
            }
            if (obj.reload_frames > 0) {
                obj.reload_frames -= 1;
                if (obj.reload_frames == 0 and obj.template.weapon_primary.len > 0) {
                    if (self.reg.getWeapon(obj.template.weapon_primary)) |w| {
                        obj.clip_remaining = w.clip_size;
                    }
                }
            }

            // Authentic GLA Hole auto-reconstruction!
            if (obj.is_gla_hole) {
                if (obj.gla_hole_rebuild_frames > 0) {
                    obj.gla_hole_rebuild_frames -= 1;
                } else {
                    obj.is_gla_hole = false;
                    obj.under_construction = true;
                    obj.build_progress = 0.15;
                    obj.hp = @max(25.0, obj.max_hp * 0.20);
                }
                continue;
            }

            // Structure self-repair (costs small cash trickle while repairing)
            if (obj.template.is_structure and obj.repairing and obj.owner < MAX_PLAYERS) {
                if (obj.hp < obj.max_hp and self.players[obj.owner].cash >= 2) {
                    if (self.logic_frame % 6 == 0) {
                        self.players[obj.owner].cash -= 2;
                        obj.hp = @min(obj.max_hp, obj.hp + obj.max_hp * 0.015);
                    }
                } else {
                    obj.repairing = false;
                }
            }

            // Tech Oil Derrick arrival & capture (+$1000 instant bounty + $25/2s trickle!)
            if (obj.order == .capture_target and obj.target_id != 0) {
                if (self.findObject(obj.target_id)) |bld| {
                    const cdx = bld.pos.x - obj.pos.x;
                    const cdy = bld.pos.y - obj.pos.y;
                    const cr = bld.template.geometry_major_radius + 32.0;
                    if (cdx * cdx + cdy * cdy <= cr * cr) {
                        if (bld.owner != obj.owner) {
                            bld.owner = obj.owner;
                            bld.flash_end_frame = self.logic_frame + 16;
                            bld.flash_rgb = .{ 0.25, 0.98, 0.45 };
                            self.players[obj.owner].cash += 1000;
                            self.fx_events.append(self.allocator, .{
                                .kind = .explosion,
                                .pos = bld.pos,
                                .radius = 45.0,
                                .color = .{ 0.25, 0.98, 0.45, 0.92 },
                                .frames_left = 18,
                            }) catch {};
                        }
                        obj.order = .idle;
                        obj.target_id = 0;
                        obj.path.count = 0;
                    }
                } else {
                    obj.order = .idle;
                }
            }

            // Owned Tech Oil Derricks generate $25 every 60 frames (2 sec)!
            if (obj.owner < MAX_PLAYERS and isCapturableTech(obj.template) and self.logic_frame % 60 == 0) {
                self.players[obj.owner].cash += 25;
            }

            // Stealth & Detection update (GLA Stealth General Kassad, Stealth Fighters, Comanches, Snipers)
            if (obj.owner < MAX_PLAYERS and self.isStealthCapable(obj)) {
                if (obj.stealth_reveal_frames > 0) obj.stealth_reveal_frames -= 1;
                if (self.logic_frame % 10 == 0) {
                    const my_team = self.players[obj.owner].team;
                    var detected = false;
                    for (self.objects.items) |other| {
                        if (!other.alive or other.owner >= MAX_PLAYERS) continue;
                        if (self.players[other.owner].team == my_team) continue;
                        if (!other.template.is_detector and !other.template.is_command_center) continue;
                        const ddx = other.pos.x - obj.pos.x;
                        const ddy = other.pos.y - obj.pos.y;
                        const det_rad: f32 = if (self.players[other.owner].battle_plan == .search_and_destroy) 325.0 else 240.0;
                        if (ddx * ddx + ddy * ddy <= det_rad * det_rad) {
                            detected = true;
                            break;
                        }
                    }
                    if (!detected and obj.owner != 0) {
                        for (self.spy_zones.items) |sz| {
                            const sdx = sz.pos.x - obj.pos.x;
                            const sdy = sz.pos.y - obj.pos.y;
                            if (sdx * sdx + sdy * sdy <= sz.radius * sz.radius) {
                                detected = true;
                                break;
                            }
                        }
                    }
                    if (detected) {
                        obj.stealth_reveal_frames = 30;
                        obj.cloaked = false;
                    } else if (obj.stealth_reveal_frames == 0 and !obj.under_construction and self.logic_frame >= obj.last_fired_frame + 60) {
                        obj.cloaked = true;
                    }
                }
            }

            // Garrison / GLA Tunnel Network arrival check
            if (obj.order == .garrison_target and obj.target_id != 0) {
                if (self.findObject(obj.target_id)) |bld| {
                    const gdx = bld.pos.x - obj.pos.x;
                    const gdy = bld.pos.y - obj.pos.y;
                    const gr = bld.template.geometry_major_radius + 28.0;
                    if (gdx * gdx + gdy * gdy <= gr * gr) {
                        if (std.mem.indexOf(u8, bld.template.name, "Tunnel") != null and bld.owner == obj.owner and self.players[obj.owner].tunnel_cargo_len < 8) {
                            const p = &self.players[obj.owner];
                            p.tunnel_cargo[p.tunnel_cargo_len] = obj.template;
                            p.tunnel_cargo_len += 1;
                            obj.alive = false;
                            continue;
                        } else if (obj.template.is_infantry and isCombatTransport(bld.template) and bld.owner == obj.owner and bld.garrison_count < 5) {
                            bld.garrison_count += 1;
                            bld.garrison_tpl = obj.template;
                            obj.alive = false;
                            continue;
                        } else if (obj.template.is_infantry and bld.garrison_count < 6 and (bld.owner == NEUTRAL_SLOT or bld.owner == obj.owner)) {
                            bld.owner = obj.owner;
                            bld.garrison_count += 1;
                            bld.garrison_tpl = obj.template;
                            obj.alive = false;
                            continue;
                        }
                    }
                } else {
                    obj.order = .idle;
                }
            }

            // Friendly War Factory / Barracks nearby vehicle/infantry auto-repair aura with green repair beam!
            if (obj.template.is_structure and !obj.under_construction and obj.owner < MAX_PLAYERS and self.logic_frame % 15 == 0) {
                const is_wf = std.mem.indexOf(u8, obj.template.name, "WarFactory") != null or std.mem.indexOf(u8, obj.template.name, "ArmsDealer") != null;
                const is_bk = std.mem.indexOf(u8, obj.template.name, "Barracks") != null;
                if (is_wf or is_bk) {
                    for (self.objects.items) |*ally| {
                        if (!ally.alive or ally.owner != obj.owner or ally.template.is_structure or ally.hp >= ally.max_hp) continue;
                        if ((is_wf and !ally.template.is_vehicle) or (is_bk and !ally.template.is_infantry)) continue;
                        const adx = ally.pos.x - obj.pos.x;
                        const ady = ally.pos.y - obj.pos.y;
                        if (adx * adx + ady * ady <= 115.0 * 115.0) {
                            ally.hp = @min(ally.max_hp, ally.hp + ally.max_hp * 0.035);
                            self.fx_events.append(self.allocator, .{
                                .kind = .repair_beam,
                                .pos = .{ .x = obj.pos.x, .y = obj.pos.y, .z = obj.pos.z + 18.0 },
                                .pos2 = .{ .x = ally.pos.x, .y = ally.pos.y, .z = ally.pos.z + 8.0 },
                                .color = .{ 0.25, 0.96, 0.45, 0.85 },
                                .frames_left = 10,
                            }) catch {};
                            break;
                        }
                    }
                }
            }

            // Heroic auto-heal & friendly War Factory / Barracks nearby repair aura!
            if (obj.veterancy >= 3 and obj.hp < obj.max_hp and self.logic_frame % 15 == 0) {
                obj.hp = @min(obj.max_hp, obj.hp + obj.max_hp * 0.02);
            }

            // Construction progress
            if (obj.under_construction) {
                const build_sec: f32 = if (obj.template.build_time > 1.0) obj.template.build_time else 8.0;
                obj.build_progress += LOGIC_DT / build_sec;
                obj.hp = @min(obj.max_hp, obj.hp + (obj.max_hp * 0.85) * (LOGIC_DT / build_sec));
                if (obj.build_progress >= 1.0) {
                    obj.under_construction = false;
                    obj.build_progress = 1.0;
                    obj.hp = obj.max_hp;
                    self.recomputePower();
                    if (obj.owner == 0) self.emitAudio("Eva_BuildingComplete", obj.pos);
                }
                continue;
            }

            // Structure multi-item production queue (up to 5 queued units!)
            if (obj.template.is_structure) {
                if (obj.train_queue_len > 0) {
                    if (obj.train_frames_left > 0) {
                        obj.train_frames_left -= 1;
                    } else if (obj.train_queue[0]) |ttpl| {
                        const sx = obj.pos.x + @cos(obj.yaw) * (obj.template.geometry_major_radius + 26.0);
                        const sy = obj.pos.y + @sin(obj.yaw) * (obj.template.geometry_major_radius + 26.0);
                        const owner = obj.owner;
                        const rally = obj.rally_pos;
                        // Shift queue left
                        for (0..4) |qi| obj.train_queue[qi] = obj.train_queue[qi + 1];
                        obj.train_queue[4] = null;
                        obj.train_queue_len -= 1;
                        if (obj.train_queue_len > 0) {
                            if (obj.train_queue[0]) |next_tpl| {
                                const base_sec: f32 = if (next_tpl.build_time > 0.5) next_tpl.build_time else 6.0;
                                const penalty: f32 = if (self.players[owner].isLowPower()) 2.0 else 1.0;
                                const frames: u32 = @max(15, @as(u32, @intFromFloat(base_sec * penalty * @as(f32, @floatFromInt(LOGIC_HZ)))));
                                obj.train_frames_left = frames;
                                obj.train_frames_total = frames;
                            }
                        } else {
                            obj.train_frames_left = 0;
                            obj.train_frames_total = 0;
                        }
                        if (self.spawnObject(owner, ttpl, sx, sy, obj.yaw)) |spawned| {
                            spawned.order = .attack_move;
                            spawned.target_pos = rally;
                            spawned.path = self.pathfinder.findPath(.{ .x = spawned.pos.x, .y = spawned.pos.y }, rally, spawned.template.is_aircraft);
                            spawned.path_idx = 0;
                            if (owner == 0) self.emitAudio("Eva_UnitReady", spawned.pos);
                        } else |_| {}
                    }
                }
            }

            // Harvester supply loop (Chinooks / Supply Trucks / Workers)
            if (obj.template.is_harvester and obj.owner < MAX_PLAYERS and obj.order == .harvest) {
                self.stepHarvester(idx);
                continue;
            }

            // Unit locomotor movement along tightened A* path (Battle Bus Bunkers are stationary!)
            if (!obj.template.is_structure and !obj.is_battle_bus_bunker) {
                self.stepMovement(idx);
            }

            // Weapon acquisition & firing (including garrisoned civilian buildings firing out!)
            if (obj.owner < MAX_PLAYERS and (obj.template.weapon_primary.len > 0 or obj.garrison_count > 0)) {
                self.stepCombat(idx);
            }
        }

        // 2b. Salvage Crate pickup (GLA vehicles upgrade firepower+HP, others gain +$200 bounty!)
        var ci: usize = 0;
        while (ci < self.crates.items.len) {
            const cr = &self.crates.items[ci];
            if (!cr.alive or cr.lifetime_frames == 0) {
                _ = self.crates.swapRemove(ci);
                continue;
            }
            cr.lifetime_frames -= 1;
            var picked = false;
            for (self.objects.items) |*o| {
                if (!o.alive or o.owner >= MAX_PLAYERS or o.template.is_structure) continue;
                const dx = o.pos.x - cr.pos.x;
                const dy = o.pos.y - cr.pos.y;
                if (dx * dx + dy * dy <= 28.0 * 28.0) {
                    if (self.players[o.owner].faction == .gla and o.template.is_vehicle and o.salvage_level < 2) {
                        o.salvage_level += 1;
                        o.max_hp *= 1.20;
                        o.hp = o.max_hp;
                        o.flash_end_frame = self.logic_frame + 12;
                        o.flash_rgb = .{ 1.0, 0.88, 0.25 };
                    } else {
                        self.players[o.owner].cash += 200;
                    }
                    cr.alive = false;
                    picked = true;
                    break;
                }
            }
            if (!picked) ci += 1;
        }

        // 3. Step ballistic projectiles with realistic gravity arcs & impact damage
        var pi: usize = 0;
        while (pi < self.projectiles.items.len) {
            const p = &self.projectiles.items[pi];
            p.vel.z -= 95.0 * LOGIC_DT; // Parabolic ballistic arc!
            p.pos = p.pos.add(p.vel.scale(LOGIC_DT));
            if (p.frames_left > 0) p.frames_left -= 1;
            const dist = p.pos.sub(p.target_pos).len();
            if (p.frames_left == 0 or dist < 12.0) {
                if (p.splash_radius > 4.0) {
                    self.applyAreaDamage(p.owner, p.target_pos, p.splash_radius, p.damage, p.damage_type);
                } else if (self.findObject(p.target_id)) |victim| {
                    self.applyDamage(p.owner, victim, p.damage, p.damage_type, p.pos);
                }
                self.fx_events.append(self.allocator, .{
                    .kind = .explosion,
                    .pos = p.target_pos,
                    .radius = @max(10.0, p.splash_radius),
                    .color = p.color,
                    .frames_left = 10,
                }) catch {};
                _ = self.projectiles.swapRemove(pi);
            } else {
                pi += 1;
            }
        }

        // 4. Decay FX events
        var fi: usize = 0;
        while (fi < self.fx_events.items.len) {
            if (self.fx_events.items[fi].frames_left <= 1) {
                _ = self.fx_events.swapRemove(fi);
            } else {
                self.fx_events.items[fi].frames_left -= 1;
                fi += 1;
            }
        }

        // 5. Step Skirmish AI players
        for (0..MAX_PLAYERS) |slot| {
            if (self.players[slot].active and self.players[slot].is_ai) {
                self.stepSkirmishAI(@intCast(slot));
            }
        }

        // 6. Update Fog of War every 10 frames (3x/sec) & check victory every 30 frames (1x/sec)
        if (self.logic_frame % 10 == 0) self.updateFogOfWar();
        if (self.logic_frame % 30 == 0 and self.winner_team == null) {
            self.checkVictory();
        }

        // 7. SuperHackers frame-end PathfindCellInfo recycling!
        self.pathfinder.endFrameRecycle();
    }

    fn unitSpeed(self: *const GameLogic, tpl: *const ini_mod.ThingTemplate) f32 {
        if (tpl.locomotor_name.len > 0) {
            if (self.reg.getLocomotor(tpl.locomotor_name)) |l| {
                if (l.speed > 5.0) return l.speed;
            }
        }
        if (tpl.is_aircraft) return 110.0;
        if (tpl.is_vehicle) return 46.0;
        return 24.0;
    }

    fn stepMovement(self: *GameLogic, idx: usize) void {
        const obj = &self.objects.items[idx];
        if (obj.path.count == 0 or obj.path_idx >= obj.path.count) {
            if (obj.order == .patrol) {
                const next_goal = if (obj.patrol_to_b) obj.patrol_origin else obj.target_pos;
                obj.patrol_to_b = !obj.patrol_to_b;
                obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, next_goal, obj.template.is_aircraft);
                obj.path_idx = 0;
            } else if (obj.order == .move) {
                obj.order = .idle;
            }
            return;
        }

        const wp = obj.path.points[obj.path_idx];
        // SuperHackers dynamic ally/building repath check when next cell becomes blocked!
        if (!obj.template.is_aircraft and self.logic_frame % 20 == 0 and !self.pathfinder.isWorldPassable(wp.x, wp.y, false)) {
            obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, obj.target_pos, false);
            obj.path_idx = 0;
            return;
        }
        const dx = wp.x - obj.pos.x;
        const dy = wp.y - obj.pos.y;
        const dist = @sqrt(dx * dx + dy * dy);
        if (dist < 10.0) {
            obj.path_idx += 1;
            return;
        }

        const dmg_factor: f32 = if (obj.hp < obj.max_hp * 0.35 and obj.template.is_vehicle) 0.80 else 1.0;
        const gen_spd: f32 = if (obj.owner < MAX_PLAYERS) switch (self.players[obj.owner].general) {
            .china_nuke => if (obj.template.is_vehicle) @as(f32, 1.20) else @as(f32, 1.0),
            .usa_airforce => if (obj.template.is_aircraft) @as(f32, 1.18) else @as(f32, 1.0),
            else => 1.0,
        } else 1.0;
        const spd = self.unitSpeed(obj.template) * dmg_factor * gen_spd * LOGIC_DT;
        const step_dist = @min(spd, dist);
        obj.pos.x += (dx / dist) * step_dist;
        obj.pos.y += (dy / dist) * step_dist;
        obj.pos.z = self.map.sampleHeight(obj.pos.x, obj.pos.y) + (if (obj.template.is_aircraft) @as(f32, 42.0) else @as(f32, 0.0));

        // Authentic Zero Hour Heavy Vehicle Infantry Crushing (tracked tanks crush enemy infantry on contact!)
        if (obj.owner < MAX_PLAYERS and obj.template.is_vehicle and !obj.template.is_aircraft and obj.max_hp >= 350.0) {
            const my_team = self.players[obj.owner].team;
            for (self.objects.items) |*inf| {
                if (!inf.alive or !inf.template.is_infantry or inf.owner >= MAX_PLAYERS) continue;
                if (self.players[inf.owner].team == my_team) continue;
                const cdx = inf.pos.x - obj.pos.x;
                const cdy = inf.pos.y - obj.pos.y;
                if (cdx * cdx + cdy * cdy <= 16.0 * 16.0) {
                    self.applyDamage(obj.owner, inf, inf.max_hp * 2.5, "CRUSH", obj.pos);
                }
            }
        }

        // Unit-vs-unit soft separation so friendly squads spread into clean combat lines instead of overlapping
        if (!obj.template.is_aircraft) {
            var sep_x: f32 = 0;
            var sep_y: f32 = 0;
            const my_r = @max(8.0, obj.template.geometry_major_radius * 0.75);
            for (self.objects.items) |other| {
                if (!other.alive or other.id == obj.id or other.template.is_structure or other.template.is_aircraft) continue;
                const sdx = obj.pos.x - other.pos.x;
                const sdy = obj.pos.y - other.pos.y;
                const min_d = my_r + @max(8.0, other.template.geometry_major_radius * 0.75);
                const d2 = sdx * sdx + sdy * sdy;
                if (d2 > 0.01 and d2 < min_d * min_d) {
                    const d = @sqrt(d2);
                    const push = (min_d - d) * 0.18;
                    sep_x += (sdx / d) * push;
                    sep_y += (sdy / d) * push;
                }
            }
            if (sep_x != 0 or sep_y != 0) {
                obj.pos.x = std.math.clamp(obj.pos.x + sep_x, 20.0, self.map.worldWidth() - 20.0);
                obj.pos.y = std.math.clamp(obj.pos.y + sep_y, 20.0, self.map.worldHeight() - 20.0);
                obj.pos.z = self.map.sampleHeight(obj.pos.x, obj.pos.y);
            }
        }

        const target_yaw = std.math.atan2(dy, dx);
        obj.yaw = smoothAngle(obj.yaw, target_yaw, 5.5 * LOGIC_DT);
        if (obj.target_id == 0) {
            obj.turret_yaw = smoothAngle(obj.turret_yaw, obj.yaw, 4.5 * LOGIC_DT);
        }
    }

    fn stepHarvester(self: *GameLogic, idx: usize) void {
        const obj = &self.objects.items[idx];
        if (obj.harvest_timer_frames > 0) {
            obj.harvest_timer_frames -= 1;
            return;
        }

        if (obj.returning_to_base) {
            // Find nearest friendly Supply Center or Command Center
            var best_pos: ?math.Vec2 = null;
            var best_d2: f32 = 1e18;
            for (self.objects.items) |other| {
                if (!other.alive or other.owner != obj.owner or !other.template.is_structure) continue;
                if (std.mem.indexOf(u8, other.template.name, "Supply") == null and !other.template.is_command_center) continue;
                const dx = other.pos.x - obj.pos.x;
                const dy = other.pos.y - obj.pos.y;
                const d2 = dx * dx + dy * dy;
                if (d2 < best_d2) {
                    best_d2 = d2;
                    best_pos = .{ .x = other.pos.x, .y = other.pos.y };
                }
            }
            if (best_pos) |bp| {
                if (best_d2 < 65.0 * 65.0) {
                    self.players[obj.owner].cash += obj.cargo_cash;
                    obj.cargo_cash = 0;
                    obj.returning_to_base = false;
                    obj.harvest_timer_frames = 20;
                    obj.path.count = 0;
                } else if (obj.path.count == 0 or obj.path_idx >= obj.path.count) {
                    obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, bp, obj.template.is_aircraft);
                    obj.path_idx = 0;
                } else {
                    self.stepMovement(idx);
                }
            }
        } else {
            // Find nearest neutral Supply Dock with remaining cash
            var best_idx: ?usize = null;
            var best_d2: f32 = 1e18;
            for (self.objects.items, 0..) |other, oi| {
                if (!other.alive or other.owner != NEUTRAL_SLOT or other.supply_remaining <= 0) continue;
                if (!other.template.is_supply_source and std.mem.indexOf(u8, other.template.name, "Supply") == null) continue;
                const dx = other.pos.x - obj.pos.x;
                const dy = other.pos.y - obj.pos.y;
                const d2 = dx * dx + dy * dy;
                if (d2 < best_d2) {
                    best_d2 = d2;
                    best_idx = oi;
                }
            }
            if (best_idx) |si| {
                const dock = &self.objects.items[si];
                if (best_d2 < 60.0 * 60.0) {
                    const take = @min(300, dock.supply_remaining);
                    dock.supply_remaining -= take;
                    obj.cargo_cash = take;
                    obj.returning_to_base = true;
                    obj.harvest_timer_frames = 25;
                    obj.path.count = 0;
                } else if (obj.path.count == 0 or obj.path_idx >= obj.path.count) {
                    obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, .{ .x = dock.pos.x, .y = dock.pos.y }, obj.template.is_aircraft);
                    obj.path_idx = 0;
                } else {
                    self.stepMovement(idx);
                }
            }
        }
    }

    fn stepCombat(self: *GameLogic, idx: usize) void {
        const obj = &self.objects.items[idx];
        const wpn_name = if (obj.template.weapon_primary.len > 0)
            obj.template.weapon_primary
        else if (obj.garrison_tpl) |gt|
            gt.weapon_primary
        else
            return;
        const wpn = self.reg.getWeapon(wpn_name) orelse return;
        const garrison_bonus: f32 = if (obj.garrison_count > 0) 1.35 else 1.0;
        const plan_range_bonus: f32 = if (self.players[obj.owner].battle_plan == .search_and_destroy) 1.20 else 1.0;
        const range = @max(75.0, wpn.attack_range) * garrison_bonus * plan_range_bonus;
        const range_sq = range * range;
        const team = self.players[obj.owner].team;

        // SuperHackers PR #3820: clear dead targets immediately
        var target_idx: ?usize = null;
        if (obj.target_id != 0) {
            for (self.objects.items, 0..) |other, oi| {
                if (other.alive and other.id == obj.target_id) {
                    target_idx = oi;
                    break;
                }
            }
            if (target_idx == null) obj.target_id = 0;
        }

        // Auto-acquire nearest enemy within scan range when idle / attack-moving / patrolling
        if (target_idx == null and obj.order != .move) {
            const scan = @max(range * 1.25, obj.template.vision_range);
            var best_d2 = scan * scan;
            for (self.objects.items, 0..) |other, oi| {
                if (!other.alive or other.owner >= MAX_PLAYERS) continue;
                if (self.players[other.owner].team == team) continue;
                if (other.cloaked) continue; // Cloaked stealth units cannot be auto-targeted until detected!
                const dx = other.pos.x - obj.pos.x;
                const dy = other.pos.y - obj.pos.y;
                const d2 = dx * dx + dy * dy;
                if (d2 < best_d2) {
                    best_d2 = d2;
                    target_idx = oi;
                }
            }
        }

        const ti = target_idx orelse {
            // Patch 1.04p tweak: auto-reload clips when idle (respects --retail-104 toggle!)
            if (self.patch_104p_enabled and wpn.clip_size > 0 and obj.clip_remaining < wpn.clip_size and obj.reload_frames == 0) {
                obj.reload_frames = @max(15, wpn.clip_reload_ms / 33);
            }
            return;
        };

        const victim = &self.objects.items[ti];
        const dx = victim.pos.x - obj.pos.x;
        const dy = victim.pos.y - obj.pos.y;
        const d2 = dx * dx + dy * dy;

        // Rotate turret smoothly toward enemy
        const aim_yaw = std.math.atan2(dy, dx);
        obj.turret_yaw = smoothAngle(obj.turret_yaw, aim_yaw, 8.0 * LOGIC_DT);

        if (d2 > range_sq) {
            // Chase target if ordered to attack_target (never chase if holding position!)
            if (obj.order == .attack_target and obj.order != .hold_position and !obj.template.is_structure and (obj.path.count == 0 or self.logic_frame % 30 == 0)) {
                obj.path = self.pathfinder.findPath(.{ .x = obj.pos.x, .y = obj.pos.y }, .{ .x = victim.pos.x, .y = victim.pos.y }, obj.template.is_aircraft);
                obj.path_idx = 0;
            }
            return;
        }

        // Stop moving while firing during attack_move / attack_target
        if (obj.order == .attack_move or obj.order == .attack_target) {
            obj.path.count = 0;
        }

        if (obj.weapon_cooldown_frames > 0 or obj.reload_frames > 0) return;

        // Compute fire rate with China Horde Bonus (+25% ROF when 5+ nearby friendlies!)
        var delay_ms = @max(@as(u32, 160), wpn.delay_between_shots_ms);
        if (self.players[obj.owner].faction == .china) {
            var nearby: usize = 0;
            for (self.objects.items) |ally| {
                if (!ally.alive or ally.owner != obj.owner or ally.template.is_structure) continue;
                const adx = ally.pos.x - obj.pos.x;
                const ady = ally.pos.y - obj.pos.y;
                if (adx * adx + ady * ady <= 140.0 * 140.0) nearby += 1;
            }
            if (nearby >= 5) delay_ms = (delay_ms * 4) / 5;
        }
        obj.weapon_cooldown_frames = @max(5, delay_ms / 33);
        obj.recoil_frames = 5;
        obj.last_fired_frame = self.logic_frame;
        obj.cloaked = false; // Firing temporarily breaks stealth!

        if (wpn.clip_size > 0) {
            if (obj.clip_remaining > 0) obj.clip_remaining -= 1;
            if (obj.clip_remaining == 0 and wpn.clip_reload_ms > 0) {
                obj.reload_frames = @max(10, wpn.clip_reload_ms / 33);
            }
        }

        // Veterancy, GLA Salvage, Garrison/OpenContain fireports, Battle Plans, & Sub-General weapon doctrines!
        const gen = self.players[obj.owner].general;
        const garrison_mult: f32 = if (obj.garrison_count > 0)
            (if (obj.template.is_structure) @as(f32, @floatFromInt(obj.garrison_count)) * 0.75 else 1.0 + @as(f32, @floatFromInt(obj.garrison_count)) * 0.45)
        else
            1.0;
        const plan_dmg_mult: f32 = if (self.players[obj.owner].battle_plan == .bombardment) 1.20 else 1.0;
        const gen_dmg_mult: f32 = switch (gen) {
            .usa_laser => 1.10,
            .china_nuke => if (obj.template.is_vehicle) 1.15 else 1.0,
            .gla_toxin => 1.18,
            else => 1.0,
        };
        const vet_mult: f32 = (1.0 + @as(f32, @floatFromInt(obj.veterancy)) * 0.15 + @as(f32, @floatFromInt(obj.salvage_level)) * 0.15) * garrison_mult * gen_dmg_mult * plan_dmg_mult;
        var dmg = @max(4.0, wpn.primary_damage) * vet_mult;
        // Hero specials: Jarmen Kell snipes enemy tank pilots; Black Lotus steals enemy supply cash!
        if (std.mem.indexOf(u8, obj.template.name, "JarmenKell") != null and victim.template.is_vehicle and victim.hp < victim.max_hp * 0.45) {
            victim.owner = NEUTRAL_SLOT;
            victim.order = .idle;
            victim.path.count = 0;
            victim.flash_end_frame = self.logic_frame + 16;
            victim.flash_rgb = .{ 1.0, 0.85, 0.20 };
            return;
        } else if (std.mem.indexOf(u8, obj.template.name, "BlackLotus") != null and victim.template.is_structure and std.mem.indexOf(u8, victim.template.name, "Supply") != null) {
            self.players[obj.owner].cash += 250;
            dmg *= 1.5;
        }
        const eff_damage_type: []const u8 = switch (gen) {
            .usa_laser => if (obj.template.is_vehicle or obj.template.is_structure) "LASER" else wpn.damage_type,
            .gla_toxin => "POISON",
            .china_nuke => if (obj.template.is_vehicle) "RADIATION" else wpn.damage_type,
            else => wpn.damage_type,
        };
        const is_laser = std.ascii.eqlIgnoreCase(eff_damage_type, "LASER");
        const start_p = math.Vec3{ .x = obj.pos.x, .y = obj.pos.y, .z = obj.pos.z + 10.0 };
        const end_p = math.Vec3{ .x = victim.pos.x, .y = victim.pos.y, .z = victim.pos.z + 8.0 };

        if (is_laser or wpn.weapon_speed <= 1.0) {
            self.applyDamage(obj.owner, victim, dmg, eff_damage_type, start_p);
            self.fx_events.append(self.allocator, .{
                .kind = .laser,
                .pos = start_p,
                .pos2 = end_p,
                .color = if (is_laser) .{ 0.25, 0.85, 1.0, 0.95 } else .{ 1.0, 0.92, 0.55, 0.85 },
                .frames_left = 5,
            }) catch {};
        } else {
            const delta = end_p.sub(start_p);
            const dist = @max(1.0, delta.len());
            const spd = @max(180.0, wpn.weapon_speed);
            const flight_s = dist / spd;
            const frames: u32 = @max(2, @as(u32, @intFromFloat(flight_s * @as(f32, @floatFromInt(LOGIC_HZ)))));
            var vel = delta.scale(spd / dist);
            vel.z += 0.5 * 95.0 * flight_s; // Compensate upward for parabolic gravity arc!
            const proj_col: [4]f32 = switch (gen) {
                .gla_toxin => .{ 0.32, 0.96, 0.24, 0.95 },
                .china_nuke => .{ 0.98, 0.52, 0.14, 0.95 },
                else => .{ 1.0, 0.78, 0.28, 0.95 },
            };
            self.projectiles.append(self.allocator, .{
                .owner = obj.owner,
                .pos = start_p,
                .vel = vel,
                .target_pos = end_p,
                .target_id = victim.id,
                .damage = dmg,
                .splash_radius = wpn.primary_damage_radius,
                .damage_type = eff_damage_type,
                .frames_left = frames,
                .is_laser = false,
                .color = proj_col,
            }) catch {};
        }

        if (wpn.fire_sound.len > 0) {
            self.emitAudio(wpn.fire_sound, obj.pos);
        }
    }

    fn applyDamage(self: *GameLogic, attacker_slot: u8, victim: *Object, raw_dmg: f32, damage_type: []const u8, from_pos: math.Vec3) void {
        if (!victim.alive) return;
        var mult: f32 = 1.0;
        if (victim.template.armor_name.len > 0) {
            if (self.reg.getArmor(victim.template.armor_name)) |arm| {
                mult = @max(0.10, arm.multiplierFor(damage_type));
            }
        }
        // Directional rear-armor flanking (+25% damage vs rear of vehicles)
        if (victim.template.is_vehicle) {
            const atk_dir = math.Vec2{ .x = from_pos.x - victim.pos.x, .y = from_pos.y - victim.pos.y };
            const fwd = math.Vec2{ .x = @cos(victim.yaw), .y = @sin(victim.yaw) };
            if (atk_dir.dot(fwd) < -0.35 * atk_dir.len()) mult *= 1.25;
        }

        // Hold the Line Battle Plan armor bonus (-15% incoming damage!)
        if (victim.owner < MAX_PLAYERS and self.players[victim.owner].battle_plan == .hold_the_line) {
            mult *= 0.85;
        }
        // EMP weapon stun on vehicles & structures
        if (std.ascii.eqlIgnoreCase(damage_type, "EMP") and (victim.template.is_vehicle or victim.template.is_structure)) {
            victim.emp_disabled_frames = 90;
        }

        victim.hp -= raw_dmg * mult;
        // SuperHackers PR #3800: flash duration strictly in LogicFrame units (6 frames = 0.2s)
        victim.flash_end_frame = self.logic_frame + 6;
        victim.flash_rgb = .{ 1.0, 0.45, 0.25 };
        if (victim.owner == 0) {
            self.last_alert_pos = .{ .x = victim.pos.x, .y = victim.pos.y };
            if (victim.template.is_structure and self.logic_frame >= self.players[0].last_eva_attack_frame + 300) {
                self.players[0].last_eva_attack_frame = self.logic_frame;
                self.emitAudio("Eva_BaseUnderAttack", victim.pos);
            }
        }

        if (victim.hp <= 0) {
            // Authentic Zero Hour GLA Battle Bus Bunker Conversion!
            if (std.mem.indexOf(u8, victim.template.name, "BattleBus") != null and !victim.is_battle_bus_bunker and victim.garrison_count > 0) {
                victim.is_battle_bus_bunker = true;
                victim.hp = victim.max_hp * 0.75;
                victim.order = .hold_position;
                victim.path.count = 0;
                victim.flash_end_frame = self.logic_frame + 12;
                victim.flash_rgb = .{ 0.96, 0.72, 0.22 };
                return;
            }
            // Authentic GLA Hole mechanic: destroyed GLA structures collapse into a rebuildable hole!
            if (victim.template.is_structure and !victim.is_gla_hole and victim.owner < MAX_PLAYERS and self.players[victim.owner].faction == .gla) {
                victim.is_gla_hole = true;
                victim.gla_hole_rebuild_frames = 30 * 12; // 12 seconds to auto-rebuild unless destroyed
                victim.hp = @max(60.0, victim.max_hp * 0.22);
                self.recomputePower();
                return;
            }
            // Drop Salvage Crate when vehicles are destroyed!
            if (victim.template.is_vehicle) {
                self.crates.append(self.allocator, .{ .pos = victim.pos }) catch {};
            }
            victim.alive = false;
            victim.hp = 0;
            // GLA Demolition General Juhziz: destroyed units & buildings detonate with explosive AoE!
            if (victim.owner < MAX_PLAYERS and self.players[victim.owner].general == .gla_demo) {
                self.applyAreaDamage(victim.owner, victim.pos, 75.0, 120.0, "EXPLOSION");
            }
            if (victim.template.is_structure) {
                victim.is_rubble = victim.template.rubble_model.len > 0;
                self.pathfinder.setBuildingFootprint(victim.pos.x, victim.pos.y, @max(14.0, victim.template.geometry_major_radius), false);
                self.recomputePower();
            }
            if (victim.owner < MAX_PLAYERS) self.players[victim.owner].losses += 1;
            if (attacker_slot < MAX_PLAYERS) {
                self.players[attacker_slot].kills += 1;
                self.players[attacker_slot].generals_xp += 65.0;
                const new_rank: u8 = @min(5, 1 + @as(u8, @intFromFloat(self.players[attacker_slot].generals_xp / 300.0)));
                self.players[attacker_slot].generals_rank = new_rank;
                // Promote attacking squad members near attacker!
                for (self.objects.items) |*ally| {
                    if (!ally.alive or ally.owner != attacker_slot or ally.template.is_structure) continue;
                    const dx = ally.pos.x - from_pos.x;
                    const dy = ally.pos.y - from_pos.y;
                    if (dx * dx + dy * dy <= 25.0 * 25.0) {
                        ally.xp += 100.0;
                        ally.veterancy = @min(3, @as(u8, @intFromFloat(ally.xp / 180.0)));
                    }
                }
            }
            self.fx_events.append(self.allocator, .{
                .kind = .explosion,
                .pos = victim.pos,
                .radius = @max(18.0, victim.template.geometry_major_radius * 1.4),
                .color = .{ 1.0, 0.55, 0.15, 0.95 },
                .frames_left = 18,
            }) catch {};
            if (self.scorches.items.len < 64) {
                self.scorches.append(self.allocator, .{
                    .pos = victim.pos,
                    .radius = @max(12.0, victim.template.geometry_major_radius * 0.95),
                }) catch {};
            }
        }
    }

    fn applyAreaDamage(self: *GameLogic, attacker_slot: u8, center: math.Vec3, radius: f32, damage: f32, damage_type: []const u8) void {
        const r2 = radius * radius;
        const team = if (attacker_slot < MAX_PLAYERS) self.players[attacker_slot].team else 255;
        for (self.objects.items) |*o| {
            if (!o.alive or o.owner >= MAX_PLAYERS) continue;
            if (self.players[o.owner].team == team) continue;
            const dx = o.pos.x - center.x;
            const dy = o.pos.y - center.y;
            const d2 = dx * dx + dy * dy;
            if (d2 <= r2) {
                const falloff = 1.0 - 0.5 * (@sqrt(d2) / @max(1.0, radius));
                self.applyDamage(attacker_slot, o, damage * falloff, damage_type, center);
            }
        }
    }

    fn stepSkirmishAI(self: *GameLogic, slot: u8) void {
        const ai = &self.players[slot];
        if (ai.ai_timer_frames > 0) {
            ai.ai_timer_frames -= 1;
            return;
        }
        ai.ai_timer_frames = 45; // Re-evaluate every 1.5s

        // AI activates a USA Strategy Center Battle Plan if playing USA
        if (ai.faction == .usa and ai.battle_plan == .none) {
            ai.battle_plan = .bombardment;
        }

        const r = rosterForFaction(ai.faction);
        var wf_id: u32 = 0;
        var bk_id: u32 = 0;
        var has_wf = false;
        var has_bk = false;
        var hq_pos: ?math.Vec2 = null;
        var idle_combat: usize = 0;
        var idle_inf_id: u32 = 0;
        var enemy_tanks: usize = 0;
        var enemy_inf: usize = 0;
        for (self.objects.items) |o| {
            if (!o.alive) continue;
            if (o.owner == slot) {
                if (o.template.is_structure) {
                    if (o.template.is_command_center) hq_pos = .{ .x = o.pos.x, .y = o.pos.y };
                    if (std.mem.indexOf(u8, o.template.name, "WarFactory") != null or std.mem.indexOf(u8, o.template.name, "ArmsDealer") != null) {
                        has_wf = true;
                        if (o.train_queue_len == 0) wf_id = o.id;
                    } else if (std.mem.indexOf(u8, o.template.name, "Barracks") != null) {
                        has_bk = true;
                        if (o.train_queue_len == 0) bk_id = o.id;
                    }
                } else if (!o.template.is_dozer and !o.template.is_harvester and o.order == .idle) {
                    idle_combat += 1;
                    if (o.template.is_infantry and idle_inf_id == 0) idle_inf_id = o.id;
                }
            } else if (o.owner < MAX_PLAYERS and self.players[o.owner].team != ai.team) {
                if (o.template.is_vehicle) enemy_tanks += 1 else if (o.template.is_infantry) enemy_inf += 1;
            }
        }

        // AI rebuilds lost Power / Barracks / WarFactory near HQ!
        if (hq_pos) |hp| {
            if (ai.isLowPower() and ai.cash >= 800) {
                self.pushCommand(.{ .slot = slot, .kind = .build_structure, .pos = .{ .x = hp.x - 90, .y = hp.y - 90 }, .template_name = r.power });
            } else if (!has_bk and ai.cash >= 600) {
                self.pushCommand(.{ .slot = slot, .kind = .build_structure, .pos = .{ .x = hp.x + 100, .y = hp.y + 80 }, .template_name = r.barracks });
            } else if (!has_wf and ai.cash >= 2000) {
                self.pushCommand(.{ .slot = slot, .kind = .build_structure, .pos = .{ .x = hp.x + 110, .y = hp.y - 95 }, .template_name = r.war_factory });
            }
        }

        // AI captures nearby neutral Tech Oil Derricks with idle infantry!
        if (idle_inf_id != 0) {
            for (self.objects.items) |o| {
                if (o.alive and o.owner == NEUTRAL_SLOT and isCapturableTech(o.template)) {
                    self.pushCommand(.{ .slot = slot, .kind = .capture_building, .unit_id = idle_inf_id, .target_id = o.id });
                    break;
                }
            }
        }

        // Counter-unit production: favor AT infantry vs enemy tanks, light anti-infantry vs enemy infantry
        if (wf_id != 0 and ai.cash >= 900) {
            const pick = if (enemy_inf > enemy_tanks + 2)
                r.vehicle_light
            else if ((self.logic_frame / 45) % 3 == 0)
                r.vehicle_heavy
            else
                r.vehicle_mbt;
            self.pushCommand(.{ .slot = slot, .kind = .train_unit, .unit_id = wf_id, .template_name = pick });
        }
        if (bk_id != 0 and ai.cash >= 400) {
            const pick = if (enemy_tanks >= enemy_inf) r.infantry_at else r.infantry_basic;
            self.pushCommand(.{ .slot = slot, .kind = .train_unit, .unit_id = bk_id, .template_name = pick });
        }

        // AI deploys Generals Superweapon on enemy structures when charged (after 60s)!
        if (self.logic_frame > 30 * 60 and ai.power_cooldown_frames == 0) {
            for (self.objects.items) |o| {
                if (!o.alive or o.owner >= MAX_PLAYERS) continue;
                if (self.players[o.owner].team != ai.team and o.template.is_structure) {
                    self.pushCommand(.{ .slot = slot, .kind = .generals_power, .pos = .{ .x = o.pos.x, .y = o.pos.y } });
                    break;
                }
            }
        }

        // Launch attack wave toward enemy HQ when enough units are staged
        if (idle_combat >= ai.ai_wave_size) {
            var target_pos: ?math.Vec2 = null;
            for (self.objects.items) |o| {
                if (!o.alive or o.owner >= MAX_PLAYERS) continue;
                if (self.players[o.owner].team != ai.team and o.template.is_structure) {
                    target_pos = .{ .x = o.pos.x, .y = o.pos.y };
                    break;
                }
            }
            if (target_pos) |tp| {
                for (self.objects.items) |o| {
                    if (!o.alive or o.owner != slot or o.template.is_structure or o.template.is_dozer or o.template.is_harvester) continue;
                    if (o.order == .idle) {
                        self.pushCommand(.{ .slot = slot, .kind = .attack_move, .unit_id = o.id, .pos = tp });
                    }
                }
                ai.ai_wave_size = @min(10, ai.ai_wave_size + 1);
            }
        }
    }

    fn checkVictory(self: *GameLogic) void {
        var alive_teams: u8 = 0;
        var last_team: u8 = 0;
        for (0..MAX_PLAYERS) |slot| {
            if (!self.players[slot].active) continue;
            var has_asset = false;
            for (self.objects.items) |o| {
                if (o.alive and o.owner == slot and (o.template.is_structure or o.template.is_dozer)) {
                    has_asset = true;
                    break;
                }
            }
            if (has_asset) {
                const mask: u8 = @as(u8, 1) << @intCast(self.players[slot].team);
                if ((alive_teams & mask) == 0) {
                    alive_teams |= mask;
                    last_team = self.players[slot].team;
                }
            }
        }
        if (@popCount(alive_teams) == 1) {
            self.winner_team = last_team;
        }
    }

    /// Canonical per-frame LogicCRC (zero desync lockstep verification).
    pub fn computeLogicCRC(self: *const GameLogic) u64 {
        var h: u64 = 0xcbf29ce484222325;
        const mix = struct {
            fn f(acc: *u64, v: u64) void {
                acc.* ^= v;
                acc.* *%= 0x100000001b3;
            }
        }.f;

        mix(&h, self.logic_frame);
        for (self.players) |p| {
            if (!p.active) continue;
            mix(&h, @bitCast(@as(i64, p.cash)));
            mix(&h, p.kills);
            mix(&h, p.losses);
        }
        for (self.objects.items) |o| {
            if (!o.alive) continue;
            mix(&h, o.id);
            mix(&h, @as(u32, @bitCast(o.pos.x)));
            mix(&h, @as(u32, @bitCast(o.pos.y)));
            mix(&h, @as(u32, @bitCast(o.hp)));
        }
        return h;
    }
};

fn smoothAngle(cur: f32, target: f32, max_delta: f32) f32 {
    var diff = target - cur;
    while (diff > std.math.pi) diff -= std.math.tau;
    while (diff < -std.math.pi) diff += std.math.tau;
    if (@abs(diff) <= max_delta) return target;
    return cur + (if (diff > 0) max_delta else -max_delta);
}
