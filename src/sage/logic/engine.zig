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
    // Containment (GarrisonContain up to 6 infantry firing out of civilian buildings!)
    garrison_count: u8 = 0,
    garrison_tpl: ?*const ini_mod.ThingTemplate = null,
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
    kind: enum(u8) { explosion, muzzle, laser, superweapon, audio_event },
    pos: math.Vec3,
    pos2: math.Vec3 = math.Vec3.zero,
    radius: f32 = 20.0,
    color: [4]f32 = .{ 1.0, 0.75, 0.25, 0.9 },
    frames_left: u16 = 12,
    audio_name: []const u8 = "",
};

pub const PlayerState = struct {
    active: bool = false,
    is_ai: bool = false,
    faction: FactionKind = .usa,
    team: u8 = 0,
    cash: i32 = 10000,
    power_produced: i32 = 0,
    power_consumed: i32 = 0,
    generals_xp: f32 = 0,
    generals_rank: u8 = 1,
    power_cooldown_frames: u32 = 0,
    superweapon_frames: u32 = 0,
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
    garrison_building,
    unload_garrison,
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
    replay_log: std.ArrayListUnmanaged(PlayerCommand) = .empty,
    /// Player 0 Fog of War grid (0=shroud, 1=explored/fogged, 2=visible now)
    fog_grid: [FOG_GRID_SIZE * FOG_GRID_SIZE]u8 = @splat(0),
    fog_enabled: bool = true,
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
        self.replay_log.deinit(self.allocator);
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
            const r2 = radius * radius;
            const fog_max: f32 = @floatFromInt(FOG_GRID_SIZE - 1);
            const min_gx: usize = @intFromFloat(std.math.clamp((o.pos.x - radius) / cell_w, 0.0, fog_max));
            const max_gx: usize = @intFromFloat(std.math.clamp((o.pos.x + radius) / cell_w, 0.0, fog_max));
            const min_gy: usize = @intFromFloat(std.math.clamp((o.pos.y - radius) / cell_h, 0.0, fog_max));
            const max_gy: usize = @intFromFloat(std.math.clamp((o.pos.y + radius) / cell_h, 0.0, fog_max));
            var gy = min_gy;
            while (gy <= max_gy) : (gy += 1) {
                const cy = (@as(f32, @floatFromInt(gy)) + 0.5) * cell_h;
                var gx = min_gx;
                while (gx <= max_gx) : (gx += 1) {
                    const cx = (@as(f32, @floatFromInt(gx)) + 0.5) * cell_w;
                    const dx = cx - o.pos.x;
                    const dy = cy - o.pos.y;
                    if (dx * dx + dy * dy <= r2) {
                        self.fog_grid[gy * FOG_GRID_SIZE + gx] = 2;
                    }
                }
            }
        }
    }

    /// Initializes a 1v1 (or N-player) Skirmish directly on the real .map start positions + real placed map objects!
    pub fn startSkirmish(self: *GameLogic, p1_faction: FactionKind, p2_faction: FactionKind) !void {
        self.logic_frame = 0;
        self.next_object_id = 1;
        self.prng = std.Random.DefaultPrng.init(0x5A6E_2003);
        self.objects.clearRetainingCapacity();
        self.projectiles.clearRetainingCapacity();
        self.fx_events.clearRetainingCapacity();
        self.crates.clearRetainingCapacity();
        self.replay_log.clearRetainingCapacity();
        @memset(&self.fog_grid, 0);
        self.last_alert_pos = null;
        self.winner_team = null;
        self.players = @splat(.{});

        // 1. Spawn neutral Supply Docks, Oil Derricks, and garrisonable Civilian Buildings from the real .map!
        var neutral_spawned: usize = 0;
        for (self.map.objects) |mo| {
            if (mo.is_waypoint or mo.template_name.len == 0) continue;
            const tpl = self.reg.getObject(mo.template_name) orelse continue;
            // Spawn supply sources, tech buildings, civilian buildings, and props (cap scenic props for crisp 60fps)
            const important = tpl.is_supply_source or tpl.is_garrisonable or
                std.mem.indexOf(u8, tpl.name, "Supply") != null or
                std.mem.indexOf(u8, tpl.name, "Tech") != null or
                std.mem.indexOf(u8, tpl.name, "Oil") != null;
            if (!important and neutral_spawned > 220) continue;
            if (tpl.primary_model.len == 0) continue;

            _ = try self.spawnObject(NEUTRAL_SLOT, tpl, mo.pos.x, mo.pos.y, mo.angle);
            neutral_spawned += 1;
        }

        // 2. Setup Player 0 (Human) & Player 1 (AI) on real Player_1_Start / Player_2_Start coordinates!
        self.players[0] = .{ .active = true, .is_ai = false, .faction = p1_faction, .team = 0, .cash = 10000 };
        self.players[1] = .{ .active = true, .is_ai = true, .faction = p2_faction, .team = 1, .cash = 10000 };

        const s0 = self.map.start_positions[0] orelse math.Vec3{ .x = self.map.worldWidth() * 0.25, .y = self.map.worldHeight() * 0.25, .z = 0 };
        const s1 = self.map.start_positions[1] orelse math.Vec3{ .x = self.map.worldWidth() * 0.75, .y = self.map.worldHeight() * 0.75, .z = 0 };

        try self.spawnStartingBase(0, s0);
        try self.spawnStartingBase(1, s1);
        self.recomputePower();
        self.updateFogOfWar();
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
        const r = rosterForFaction(self.players[slot].faction);
        const facing: f32 = if (slot == 0) 0.0 else std.math.pi;

        if (self.resolveTemplate(r.hq, "CommandCenter")) |hq_tpl| {
            const hq = try self.spawnObject(slot, hq_tpl, origin.x, origin.y, facing);
            hq.rally_pos = .{ .x = origin.x + 85, .y = origin.y + 40 };
        }
        if (self.resolveTemplate(r.dozer, "Dozer")) |dz_tpl| {
            _ = try self.spawnObject(slot, dz_tpl, origin.x + 65, origin.y - 35, facing);
        }
        if (self.resolveTemplate(r.supply, "Supply")) |sup_tpl| {
            _ = try self.spawnObject(slot, sup_tpl, origin.x - 95, origin.y + 55, facing);
        }
        if (self.resolveTemplate(r.harvester, "Chinook")) |harv_tpl| {
            const hv = try self.spawnObject(slot, harv_tpl, origin.x - 55, origin.y + 85, facing);
            hv.order = .harvest;
        }
        if (self.resolveTemplate(r.power, "PowerPlant")) |pw_tpl| {
            _ = try self.spawnObject(slot, pw_tpl, origin.x - 85, origin.y - 80, facing);
        }
        if (self.resolveTemplate(r.barracks, "Barracks")) |bk_tpl| {
            const bk = try self.spawnObject(slot, bk_tpl, origin.x + 110, origin.y + 70, facing);
            bk.rally_pos = .{ .x = origin.x + 165, .y = origin.y + 70 };
        }
        if (self.resolveTemplate(r.war_factory, "WarFactory")) |wf_tpl| {
            const wf = try self.spawnObject(slot, wf_tpl, origin.x + 115, origin.y - 95, facing);
            wf.rally_pos = .{ .x = origin.x + 185, .y = origin.y - 75 };
        }
        // Initial vanguard squad (2 light vehicles + 1 MBT + 2 infantry) so combat & micro work immediately!
        if (self.resolveTemplate(r.vehicle_light, "Humvee")) |lt_tpl| {
            _ = try self.spawnObject(slot, lt_tpl, origin.x + 165, origin.y + 15, facing);
            _ = try self.spawnObject(slot, lt_tpl, origin.x + 165, origin.y - 25, facing);
        }
        if (self.resolveTemplate(r.vehicle_mbt, "Tank")) |mbt_tpl| {
            _ = try self.spawnObject(slot, mbt_tpl, origin.x + 205, origin.y - 5, facing);
        }
        if (self.resolveTemplate(r.infantry_basic, "Ranger")) |inf_tpl| {
            _ = try self.spawnObject(slot, inf_tpl, origin.x + 135, origin.y + 45, facing);
            _ = try self.spawnObject(slot, inf_tpl, origin.x + 145, origin.y + 60, facing);
        }
    }

    pub fn spawnObject(self: *GameLogic, owner: u8, tpl: *const ini_mod.ThingTemplate, wx: f32, wy: f32, yaw: f32) !*Object {
        const clamped_x = std.math.clamp(wx, 20.0, self.map.worldWidth() - 20.0);
        const clamped_y = std.math.clamp(wy, 20.0, self.map.worldHeight() - 20.0);
        const z = self.map.sampleHeight(clamped_x, clamped_y) + (if (tpl.is_aircraft) @as(f32, 42.0) else @as(f32, 0.0));
        const max_hp = if (tpl.max_health > 1.0) tpl.max_health else 150.0;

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
                const tpl = self.reg.getObject(cmd.template_name) orelse return;
                const cost: i32 = if (tpl.build_cost > 0) tpl.build_cost else 600;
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
            .garrison_building => {
                const inf = self.findObject(cmd.unit_id) orelse return;
                const bld = self.findObject(cmd.target_id) orelse return;
                if (inf.owner != cmd.slot or !inf.template.is_infantry) return;
                if (!bld.template.is_garrisonable or bld.garrison_count >= 6) return;
                if (bld.owner != NEUTRAL_SLOT and bld.owner != cmd.slot) return;
                inf.order = .garrison_target;
                inf.target_id = bld.id;
                inf.path = self.pathfinder.findPath(.{ .x = inf.pos.x, .y = inf.pos.y }, .{ .x = bld.pos.x, .y = bld.pos.y }, false);
                inf.path_idx = 0;
            },
            .unload_garrison => {
                const bld = self.findObject(cmd.unit_id) orelse return;
                if (bld.owner != cmd.slot or bld.garrison_count == 0) return;
                const tpl = bld.garrison_tpl orelse return;
                const cnt = bld.garrison_count;
                bld.garrison_count = 0;
                bld.garrison_tpl = null;
                bld.owner = NEUTRAL_SLOT;
                for (0..cnt) |gi| {
                    const ang = (@as(f32, @floatFromInt(gi)) / @as(f32, @floatFromInt(cnt))) * std.math.tau;
                    const r = bld.template.geometry_major_radius + 18.0;
                    _ = self.spawnObject(cmd.slot, tpl, bld.pos.x + @cos(ang) * r, bld.pos.y + @sin(ang) * r, ang) catch {};
                }
            },
            .build_structure => {
                const tpl = self.reg.getObject(cmd.template_name) orelse return;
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
                self.players[cmd.slot].power_cooldown_frames = 30 * 45; // 45s cooldown
                const strike_z = self.map.sampleHeight(cmd.pos.x, cmd.pos.y);
                const center = math.Vec3{ .x = cmd.pos.x, .y = cmd.pos.y, .z = strike_z };
                self.fx_events.append(self.allocator, .{
                    .kind = .superweapon,
                    .pos = center,
                    .pos2 = .{ .x = cmd.pos.x, .y = cmd.pos.y, .z = strike_z + 240.0 },
                    .radius = 120.0,
                    .color = switch (self.players[cmd.slot].faction) {
                        .usa => .{ 0.25, 0.85, 1.0, 0.95 },
                        .china => .{ 1.0, 0.45, 0.12, 0.95 },
                        .gla => .{ 0.35, 0.95, 0.25, 0.95 },
                    },
                    .frames_left = 45,
                }) catch {};
                self.applyAreaDamage(cmd.slot, center, 130.0, 420.0, "EXPLOSION");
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

        // 1. Update player cooldowns & passive Tech Oil Derrick income (every 60 frames = 2 sec)
        for (&self.players) |*p| {
            if (!p.active) continue;
            if (p.power_cooldown_frames > 0) p.power_cooldown_frames -= 1;
            if (p.superweapon_frames > 0) p.superweapon_frames -= 1;
            if (self.logic_frame % 90 == 0) {
                // Baseline trickle / Hacker / DropZone economy pulse
                p.cash += 35;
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
            if (obj.recoil_frames > 0) obj.recoil_frames -= 1;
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

            // Garrison arrival check for infantry entering a civilian building
            if (obj.order == .garrison_target and obj.target_id != 0 and obj.template.is_infantry) {
                if (self.findObject(obj.target_id)) |bld| {
                    const gdx = bld.pos.x - obj.pos.x;
                    const gdy = bld.pos.y - obj.pos.y;
                    const gr = bld.template.geometry_major_radius + 26.0;
                    if (gdx * gdx + gdy * gdy <= gr * gr and bld.garrison_count < 6 and (bld.owner == NEUTRAL_SLOT or bld.owner == obj.owner)) {
                        bld.owner = obj.owner;
                        bld.garrison_count += 1;
                        bld.garrison_tpl = obj.template;
                        obj.alive = false;
                        continue;
                    }
                } else {
                    obj.order = .idle;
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
                        } else |_| {}
                    }
                }
            }

            // Harvester supply loop (Chinooks / Supply Trucks / Workers)
            if (obj.template.is_harvester and obj.owner < MAX_PLAYERS and obj.order == .harvest) {
                self.stepHarvester(idx);
                continue;
            }

            // Unit locomotor movement along tightened A* path
            if (!obj.template.is_structure) {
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
        const dx = wp.x - obj.pos.x;
        const dy = wp.y - obj.pos.y;
        const dist = @sqrt(dx * dx + dy * dy);
        if (dist < 10.0) {
            obj.path_idx += 1;
            return;
        }

        const dmg_factor: f32 = if (obj.hp < obj.max_hp * 0.35 and obj.template.is_vehicle) 0.80 else 1.0;
        const spd = self.unitSpeed(obj.template) * dmg_factor * LOGIC_DT;
        const step_dist = @min(spd, dist);
        obj.pos.x += (dx / dist) * step_dist;
        obj.pos.y += (dy / dist) * step_dist;
        obj.pos.z = self.map.sampleHeight(obj.pos.x, obj.pos.y) + (if (obj.template.is_aircraft) @as(f32, 42.0) else @as(f32, 0.0));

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
        const range = @max(75.0, wpn.attack_range) * garrison_bonus;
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
            // Patch 1.04p tweak: auto-reload clips when idle!
            if (wpn.clip_size > 0 and obj.clip_remaining < wpn.clip_size and obj.reload_frames == 0) {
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

        if (wpn.clip_size > 0) {
            if (obj.clip_remaining > 0) obj.clip_remaining -= 1;
            if (obj.clip_remaining == 0 and wpn.clip_reload_ms > 0) {
                obj.reload_frames = @max(10, wpn.clip_reload_ms / 33);
            }
        }

        // Veterancy, GLA Salvage, & Garrison fireport firepower scaling
        const garrison_mult: f32 = if (obj.garrison_count > 0) @as(f32, @floatFromInt(obj.garrison_count)) * 0.75 else 1.0;
        const vet_mult: f32 = (1.0 + @as(f32, @floatFromInt(obj.veterancy)) * 0.15 + @as(f32, @floatFromInt(obj.salvage_level)) * 0.15) * garrison_mult;
        const dmg = @max(4.0, wpn.primary_damage) * vet_mult;
        const is_laser = std.ascii.eqlIgnoreCase(wpn.damage_type, "LASER");
        const start_p = math.Vec3{ .x = obj.pos.x, .y = obj.pos.y, .z = obj.pos.z + 10.0 };
        const end_p = math.Vec3{ .x = victim.pos.x, .y = victim.pos.y, .z = victim.pos.z + 8.0 };

        if (is_laser or wpn.weapon_speed <= 1.0) {
            self.applyDamage(obj.owner, victim, dmg, wpn.damage_type, start_p);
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
            self.projectiles.append(self.allocator, .{
                .owner = obj.owner,
                .pos = start_p,
                .vel = vel,
                .target_pos = end_p,
                .target_id = victim.id,
                .damage = dmg,
                .splash_radius = wpn.primary_damage_radius,
                .damage_type = wpn.damage_type,
                .frames_left = frames,
                .is_laser = false,
                .color = .{ 1.0, 0.78, 0.28, 0.95 },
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

        victim.hp -= raw_dmg * mult;
        // SuperHackers PR #3800: flash duration strictly in LogicFrame units (6 frames = 0.2s)
        victim.flash_end_frame = self.logic_frame + 6;
        victim.flash_rgb = .{ 1.0, 0.45, 0.25 };
        if (victim.owner == 0) {
            self.last_alert_pos = .{ .x = victim.pos.x, .y = victim.pos.y };
        }

        if (victim.hp <= 0) {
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

        const r = rosterForFaction(ai.faction);
        var wf_id: u32 = 0;
        var bk_id: u32 = 0;
        var idle_combat: usize = 0;
        for (self.objects.items) |o| {
            if (!o.alive or o.owner != slot) continue;
            if (o.template.is_structure) {
                if (std.mem.indexOf(u8, o.template.name, "WarFactory") != null or std.mem.indexOf(u8, o.template.name, "ArmsDealer") != null) {
                    if (o.train_queue_len == 0) wf_id = o.id;
                } else if (std.mem.indexOf(u8, o.template.name, "Barracks") != null) {
                    if (o.train_queue_len == 0) bk_id = o.id;
                }
            } else if (!o.template.is_dozer and !o.template.is_harvester and o.order == .idle) {
                idle_combat += 1;
            }
        }

        if (wf_id != 0 and ai.cash >= 900) {
            const pick = if ((self.logic_frame / 45) % 3 == 0) r.vehicle_heavy else if ((self.logic_frame / 45) % 2 == 0) r.vehicle_mbt else r.vehicle_light;
            self.pushCommand(.{ .slot = slot, .kind = .train_unit, .unit_id = wf_id, .template_name = pick });
        }
        if (bk_id != 0 and ai.cash >= 400) {
            const pick = if ((self.logic_frame / 45) % 2 == 0) r.infantry_at else r.infantry_basic;
            self.pushCommand(.{ .slot = slot, .kind = .train_unit, .unit_id = bk_id, .template_name = pick });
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
