// Compiled SAGE INI Game Registry
// Compiles ALL .ini files from the mounted VFS (.big archives) into typed, arena-allocated runtime templates:
//   GameData, ThingTemplates (with ChildObject/ObjectReskin inheritance), Weapons, Armors, Locomotors,
//   PlayerTemplates (all 3 base factions + 9 Zero Hour Sub-Generals + Boss General), CommandButtons,
//   CommandSets, MappedImages, TerrainTextures, AudioEvents, Upgrades, Sciences, SpecialPowers.

const std = @import("std");
const vfs_mod = @import("../vfs/vfs.zig");
const parser = @import("parser.zig");
const csf = @import("csf.zig");

pub const GameData = struct {
    shell_map_name: []const u8 = "Maps\\ShellMapMD\\ShellMapMD.map",
    camera_pitch: f32 = 37.5,
    camera_height: f32 = 310.0,
    max_camera_height: f32 = 350.0,
    min_camera_height: f32 = 120.0,
    gravity: f32 = -0.98,
    water_position_z: f32 = 7.0,
};

pub const ThingTemplate = struct {
    name: []const u8,
    parent_name: []const u8 = "",
    display_name: []const u8 = "",
    side: []const u8 = "",
    editor_sorting: []const u8 = "",
    build_cost: i32 = 0,
    build_time: f32 = 0,
    vision_range: f32 = 150.0,
    shroud_clearing_range: f32 = 200.0,
    max_health: f32 = 100.0,
    geometry_major_radius: f32 = 10.0,
    geometry_minor_radius: f32 = 10.0,
    geometry_height: f32 = 15.0,
    energy_production: i32 = 0,
    transport_slot_count: u8 = 0,
    primary_model: []const u8 = "",
    damaged_model: []const u8 = "",
    rubble_model: []const u8 = "",
    turret_bone: []const u8 = "",
    command_set: []const u8 = "",
    select_portrait: []const u8 = "",
    button_image: []const u8 = "",
    weapon_primary: []const u8 = "",
    weapon_secondary: []const u8 = "",
    armor_name: []const u8 = "",
    locomotor_name: []const u8 = "",
    voice_select: []const u8 = "",
    voice_move: []const u8 = "",
    voice_attack: []const u8 = "",
    is_structure: bool = false,
    is_vehicle: bool = false,
    is_infantry: bool = false,
    is_aircraft: bool = false,
    is_dozer: bool = false,
    is_harvester: bool = false,
    is_command_center: bool = false,
    is_supply_source: bool = false,
    is_garrisonable: bool = false,
    is_stealth: bool = false,
    is_detector: bool = false,
    is_bridge: bool = false,
};

pub const WeaponTemplate = struct {
    name: []const u8,
    primary_damage: f32 = 0,
    primary_damage_radius: f32 = 0,
    attack_range: f32 = 100.0,
    weapon_speed: f32 = 400.0,
    delay_between_shots_ms: u32 = 1000,
    clip_size: u32 = 0,
    clip_reload_ms: u32 = 0,
    scatter_vs_infantry: f32 = 0,
    damage_type: []const u8 = "SMALL_ARMS",
    projectile_object: []const u8 = "",
    fire_sound: []const u8 = "",
    fire_fx: []const u8 = "",
};

pub const ArmorTemplate = struct {
    name: []const u8,
    default_pct: f32 = 100.0,
    small_arms_pct: f32 = 100.0,
    armor_piercing_pct: f32 = 100.0,
    explosion_pct: f32 = 100.0,
    flame_pct: f32 = 100.0,
    poison_pct: f32 = 100.0,
    radiation_pct: f32 = 100.0,
    laser_pct: f32 = 100.0,
    sniper_pct: f32 = 100.0,
    gattling_pct: f32 = 100.0,
    jet_missiles_pct: f32 = 100.0,
    emp_pct: f32 = 100.0,

    pub fn multiplierFor(self: *const ArmorTemplate, damage_type: []const u8) f32 {
        const pct = if (std.ascii.eqlIgnoreCase(damage_type, "SMALL_ARMS"))
            self.small_arms_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "ARMOR_PIERCING"))
            self.armor_piercing_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "EXPLOSION"))
            self.explosion_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "FLAME"))
            self.flame_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "POISON"))
            self.poison_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "RADIATION"))
            self.radiation_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "LASER"))
            self.laser_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "SNIPER"))
            self.sniper_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "GATTLING"))
            self.gattling_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "JET_MISSILES"))
            self.jet_missiles_pct
        else if (std.ascii.eqlIgnoreCase(damage_type, "EMP"))
            self.emp_pct
        else
            self.default_pct;
        return pct * 0.01;
    }
};

pub const LocomotorTemplate = struct {
    name: []const u8,
    surfaces: []const u8 = "GROUND",
    speed: f32 = 30.0,
    speed_damaged: f32 = 20.0,
    turn_rate: f32 = 120.0,
    acceleration: f32 = 60.0,
    braking: f32 = 60.0,
    appearance: []const u8 = "TWO_LEGS",
    preferred_height: f32 = 0.0,
};

pub const PlayerTemplate = struct {
    name: []const u8,
    side: []const u8 = "",
    base_side: []const u8 = "",
    display_name: []const u8 = "",
    starting_building: []const u8 = "",
    starting_unit_0: []const u8 = "",
    starting_money: i32 = 10000,
    playable_side: bool = false,
};

pub const CommandButton = struct {
    name: []const u8,
    command: []const u8 = "",
    object_name: []const u8 = "",
    upgrade_name: []const u8 = "",
    special_power: []const u8 = "",
    button_image: []const u8 = "",
    text_label: []const u8 = "",
};

pub const CommandSet = struct {
    name: []const u8,
    slots: [18][]const u8 = @splat(""),
};

pub const MappedImage = struct {
    name: []const u8,
    texture: []const u8 = "",
    texture_width: u32 = 512,
    texture_height: u32 = 512,
    left: u32 = 0,
    top: u32 = 0,
    right: u32 = 0,
    bottom: u32 = 0,
};

pub const TerrainTexture = struct {
    name: []const u8,
    texture: []const u8 = "",
    class_name: []const u8 = "",
    restrict_construction: bool = false,
};

pub const AudioEvent = struct {
    name: []const u8,
    sounds: []const []const u8 = &.{},
    volume: f32 = 100.0,
    min_range: f32 = 175.0,
    max_range: f32 = 800.0,
    loop: bool = false,
};

pub const CompileStats = struct {
    ini_files_loaded: usize = 0,
    total_lines: usize = 0,
    total_blocks: usize = 0,
    objects: usize = 0,
    child_objects_resolved: usize = 0,
    weapons: usize = 0,
    armors: usize = 0,
    locomotors: usize = 0,
    player_templates: usize = 0,
    playable_generals: usize = 0,
    command_buttons: usize = 0,
    command_sets: usize = 0,
    mapped_images: usize = 0,
    terrain_textures: usize = 0,
    audio_events: usize = 0,
    upgrades: usize = 0,
    sciences: usize = 0,
    special_powers: usize = 0,
    localized_strings: usize = 0,
};

pub const Registry = struct {
    arena: std.heap.ArenaAllocator,
    game_data: GameData = .{},
    strings: csf.StringTable,
    objects: std.StringHashMapUnmanaged(*ThingTemplate) = .empty,
    weapons: std.StringHashMapUnmanaged(*WeaponTemplate) = .empty,
    armors: std.StringHashMapUnmanaged(*ArmorTemplate) = .empty,
    locomotors: std.StringHashMapUnmanaged(*LocomotorTemplate) = .empty,
    players: std.StringHashMapUnmanaged(*PlayerTemplate) = .empty,
    command_buttons: std.StringHashMapUnmanaged(*CommandButton) = .empty,
    command_sets: std.StringHashMapUnmanaged(*CommandSet) = .empty,
    mapped_images: std.StringHashMapUnmanaged(*MappedImage) = .empty,
    terrain_textures: std.StringHashMapUnmanaged(*TerrainTexture) = .empty,
    audio_events: std.StringHashMapUnmanaged(*AudioEvent) = .empty,
    upgrades: std.StringHashMapUnmanaged([]const u8) = .empty,
    sciences: std.StringHashMapUnmanaged([]const u8) = .empty,
    special_powers: std.StringHashMapUnmanaged([]const u8) = .empty,
    stats: CompileStats = .{},

    pub fn init(backing: std.mem.Allocator) Registry {
        return .{
            .arena = std.heap.ArenaAllocator.init(backing),
            .strings = csf.StringTable.init(backing),
        };
    }

    pub fn deinit(self: *Registry) void {
        self.strings.deinit();
        self.arena.deinit();
    }

    fn lowerKey(alloc: std.mem.Allocator, s: []const u8) ![]u8 {
        const out = try alloc.alloc(u8, s.len);
        for (s, 0..) |c, i| out[i] = std.ascii.toLower(c);
        return out;
    }

    fn lookupMap(comptime V: type, map: *const std.StringHashMapUnmanaged(V), name: []const u8) ?V {
        var buf: [256]u8 = undefined;
        if (name.len > buf.len) return null;
        for (name, 0..) |c, i| buf[i] = std.ascii.toLower(c);
        return map.get(buf[0..name.len]);
    }

    pub fn getObject(self: *const Registry, name: []const u8) ?*ThingTemplate {
        return lookupMap(*ThingTemplate, &self.objects, name);
    }
    pub fn getWeapon(self: *const Registry, name: []const u8) ?*WeaponTemplate {
        return lookupMap(*WeaponTemplate, &self.weapons, name);
    }
    pub fn getArmor(self: *const Registry, name: []const u8) ?*ArmorTemplate {
        return lookupMap(*ArmorTemplate, &self.armors, name);
    }
    pub fn getLocomotor(self: *const Registry, name: []const u8) ?*LocomotorTemplate {
        return lookupMap(*LocomotorTemplate, &self.locomotors, name);
    }
    pub fn getPlayerTemplate(self: *const Registry, name: []const u8) ?*PlayerTemplate {
        return lookupMap(*PlayerTemplate, &self.players, name);
    }
    pub fn getTerrainTexture(self: *const Registry, name: []const u8) ?*TerrainTexture {
        return lookupMap(*TerrainTexture, &self.terrain_textures, name);
    }
    pub fn getAudioEvent(self: *const Registry, name: []const u8) ?*AudioEvent {
        return lookupMap(*AudioEvent, &self.audio_events, name);
    }
    pub fn getMappedImage(self: *const Registry, name: []const u8) ?*MappedImage {
        return lookupMap(*MappedImage, &self.mapped_images, name);
    }
    pub fn getCommandSet(self: *const Registry, name: []const u8) ?*CommandSet {
        return lookupMap(*CommandSet, &self.command_sets, name);
    }
    pub fn getCommandButton(self: *const Registry, name: []const u8) ?*CommandButton {
        return lookupMap(*CommandButton, &self.command_buttons, name);
    }

    pub fn localizedName(self: *const Registry, label: []const u8) []const u8 {
        return self.strings.get(label) orelse label;
    }

    fn parseFloat(s: []const u8, fallback: f32) f32 {
        var it = std.mem.tokenizeAny(u8, s, " \t%");
        const tok = it.next() orelse return fallback;
        return std.fmt.parseFloat(f32, tok) catch fallback;
    }

    fn parseInt(s: []const u8, fallback: i32) i32 {
        var it = std.mem.tokenizeAny(u8, s, " \t%");
        const tok = it.next() orelse return fallback;
        return std.fmt.parseInt(i32, tok, 10) catch @intFromFloat(std.fmt.parseFloat(f32, tok) catch return fallback);
    }

    fn parseBool(s: []const u8) bool {
        var it = std.mem.tokenizeAny(u8, s, " \t");
        const tok = it.next() orelse return false;
        return std.ascii.eqlIgnoreCase(tok, "Yes") or std.ascii.eqlIgnoreCase(tok, "True") or std.mem.eql(u8, tok, "1");
    }

    fn applyObjectBlock(alloc: std.mem.Allocator, tpl: *ThingTemplate, blk: *const parser.Block) !void {
        for (blk.fields.items) |f| {
            if (std.ascii.eqlIgnoreCase(f.key, "DisplayName")) {
                tpl.display_name = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "Side")) {
                tpl.side = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "EditorSorting")) {
                tpl.editor_sorting = try alloc.dupe(u8, f.value);
                if (std.ascii.eqlIgnoreCase(f.value, "STRUCTURE")) tpl.is_structure = true;
                if (std.ascii.eqlIgnoreCase(f.value, "VEHICLE")) tpl.is_vehicle = true;
                if (std.ascii.eqlIgnoreCase(f.value, "INFANTRY")) tpl.is_infantry = true;
            } else if (std.ascii.eqlIgnoreCase(f.key, "BuildCost")) {
                tpl.build_cost = parseInt(f.value, tpl.build_cost);
            } else if (std.ascii.eqlIgnoreCase(f.key, "BuildTime")) {
                tpl.build_time = parseFloat(f.value, tpl.build_time);
            } else if (std.ascii.eqlIgnoreCase(f.key, "VisionRange")) {
                tpl.vision_range = parseFloat(f.value, tpl.vision_range);
            } else if (std.ascii.eqlIgnoreCase(f.key, "ShroudClearingRange")) {
                tpl.shroud_clearing_range = parseFloat(f.value, tpl.shroud_clearing_range);
            } else if (std.ascii.eqlIgnoreCase(f.key, "GeometryMajorRadius")) {
                tpl.geometry_major_radius = parseFloat(f.value, tpl.geometry_major_radius);
            } else if (std.ascii.eqlIgnoreCase(f.key, "GeometryMinorRadius")) {
                tpl.geometry_minor_radius = parseFloat(f.value, tpl.geometry_minor_radius);
            } else if (std.ascii.eqlIgnoreCase(f.key, "GeometryHeight")) {
                tpl.geometry_height = parseFloat(f.value, tpl.geometry_height);
            } else if (std.ascii.eqlIgnoreCase(f.key, "EnergyProduction")) {
                tpl.energy_production = parseInt(f.value, tpl.energy_production);
            } else if (std.ascii.eqlIgnoreCase(f.key, "TransportSlotCount")) {
                tpl.transport_slot_count = @intCast(@max(0, @min(255, parseInt(f.value, 0))));
            } else if (std.ascii.eqlIgnoreCase(f.key, "CommandSet")) {
                tpl.command_set = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "SelectPortrait")) {
                tpl.select_portrait = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "ButtonImage")) {
                tpl.button_image = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "Locomotor")) {
                var it = std.mem.tokenizeAny(u8, f.value, " \t");
                const set_or_name = it.next() orelse "";
                const loco = it.next() orelse set_or_name;
                if (loco.len > 0) tpl.locomotor_name = try alloc.dupe(u8, loco);
            } else if (std.ascii.eqlIgnoreCase(f.key, "VoiceSelect")) {
                tpl.voice_select = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "VoiceMove")) {
                tpl.voice_move = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "VoiceAttack")) {
                tpl.voice_attack = try alloc.dupe(u8, f.value);
            } else if (std.ascii.eqlIgnoreCase(f.key, "KindOf")) {
                var it = std.mem.tokenizeAny(u8, f.value, " \t+");
                while (it.next()) |tok| {
                    if (std.ascii.eqlIgnoreCase(tok, "STRUCTURE")) tpl.is_structure = true;
                    if (std.ascii.eqlIgnoreCase(tok, "VEHICLE")) tpl.is_vehicle = true;
                    if (std.ascii.eqlIgnoreCase(tok, "INFANTRY")) tpl.is_infantry = true;
                    if (std.ascii.eqlIgnoreCase(tok, "AIRCRAFT")) tpl.is_aircraft = true;
                    if (std.ascii.eqlIgnoreCase(tok, "DOZER")) tpl.is_dozer = true;
                    if (std.ascii.eqlIgnoreCase(tok, "HARVESTER")) tpl.is_harvester = true;
                    if (std.ascii.eqlIgnoreCase(tok, "COMMANDCENTER")) tpl.is_command_center = true;
                    if (std.ascii.eqlIgnoreCase(tok, "SUPPLY_SOURCE")) tpl.is_supply_source = true;
                    if (std.ascii.eqlIgnoreCase(tok, "BRIDGE")) tpl.is_bridge = true;
                }
            }
        }

        // Inspect nested Draw, Body, WeaponSet, ArmorSet, Behavior blocks
        for (blk.children.items) |ch| {
            if (std.ascii.eqlIgnoreCase(ch.kind, "Body")) {
                if (ch.getField("MaxHealth")) |mh| tpl.max_health = parseFloat(mh, tpl.max_health);
            } else if (std.ascii.eqlIgnoreCase(ch.kind, "Draw")) {
                for (ch.children.items) |cs| {
                    if (std.ascii.eqlIgnoreCase(cs.kind, "ConditionState") or
                        std.ascii.eqlIgnoreCase(cs.kind, "DefaultConditionState") or
                        std.ascii.eqlIgnoreCase(cs.kind, "ModelConditionState") or
                        std.ascii.eqlIgnoreCase(cs.kind, "DefaultModelConditionState"))
                    {
                        const cond = cs.header;
                        if (cs.getField("Model")) |m| {
                            if (cond.len == 0 or std.ascii.eqlIgnoreCase(cond, "NONE")) {
                                if (tpl.primary_model.len == 0) tpl.primary_model = try alloc.dupe(u8, m);
                            } else if (std.mem.indexOf(u8, cond, "RUBBLE") != null) {
                                tpl.rubble_model = try alloc.dupe(u8, m);
                            } else if (std.mem.indexOf(u8, cond, "DAMAGED") != null) {
                                if (tpl.damaged_model.len == 0) tpl.damaged_model = try alloc.dupe(u8, m);
                            } else if (tpl.primary_model.len == 0) {
                                tpl.primary_model = try alloc.dupe(u8, m);
                            }
                        }
                        if (cs.getField("Turret")) |tb| {
                            if (tpl.turret_bone.len == 0) tpl.turret_bone = try alloc.dupe(u8, tb);
                        }
                    }
                }
            } else if (std.ascii.eqlIgnoreCase(ch.kind, "WeaponSet")) {
                for (ch.fields.items) |wf| {
                    if (std.ascii.eqlIgnoreCase(wf.key, "Weapon")) {
                        var it = std.mem.tokenizeAny(u8, wf.value, " \t");
                        const slot = it.next() orelse "";
                        const wname = it.next() orelse "";
                        if (wname.len > 0) {
                            if (std.ascii.eqlIgnoreCase(slot, "PRIMARY") and tpl.weapon_primary.len == 0) {
                                tpl.weapon_primary = try alloc.dupe(u8, wname);
                            } else if (std.ascii.eqlIgnoreCase(slot, "SECONDARY") and tpl.weapon_secondary.len == 0) {
                                tpl.weapon_secondary = try alloc.dupe(u8, wname);
                            }
                        }
                    }
                }
            } else if (std.ascii.eqlIgnoreCase(ch.kind, "ArmorSet")) {
                if (ch.getField("Armor")) |an| {
                    if (tpl.armor_name.len == 0) tpl.armor_name = try alloc.dupe(u8, an);
                }
            } else if (std.ascii.eqlIgnoreCase(ch.kind, "Behavior")) {
                const mod_type = ch.firstWord();
                if (std.mem.indexOf(u8, mod_type, "GarrisonContain") != null) tpl.is_garrisonable = true;
                if (std.mem.indexOf(u8, mod_type, "StealthUpdate") != null) tpl.is_stealth = true;
                if (std.mem.indexOf(u8, mod_type, "StealthDetectorUpdate") != null) tpl.is_detector = true;
                if (std.mem.indexOf(u8, mod_type, "SupplyTruckAIUpdate") != null or
                    std.mem.indexOf(u8, mod_type, "ChinookAIUpdate") != null or
                    std.mem.indexOf(u8, mod_type, "WorkerAIUpdate") != null)
                {
                    tpl.is_harvester = true;
                }
            }
        }
    }

    /// Loads all .str/.csf strings and compiles ALL .ini files from the mounted VFS.
    pub fn loadFromVfs(self: *Registry, backing: std.mem.Allocator, vfs: *const vfs_mod.Vfs) !void {
        // 1. Load localization (.str and .csf)
        const str_paths = try vfs.listMatching(backing, "", ".str");
        defer backing.free(str_paths);
        for (str_paths) |p| {
            if (vfs.readBigSlice(p)) |bytes| {
                self.stats.localized_strings += self.strings.parseStr(bytes) catch 0;
            } else |_| {}
        }

        const csf_paths = try vfs.listMatching(backing, "", ".csf");
        defer backing.free(csf_paths);
        for (csf_paths) |p| {
            if (vfs.readBigSlice(p)) |bytes| {
                self.stats.localized_strings += self.strings.parseCsf(bytes) catch 0;
            } else |_| {}
        }

        // 2. Parse ALL data/ini/**/*.ini into a temporary parse arena, then compile into typed Registry
        var parse_arena = std.heap.ArenaAllocator.init(backing);
        defer parse_arena.deinit();
        const palloc = parse_arena.allocator();

        var doc = parser.Document{};
        var macros: std.StringHashMapUnmanaged([]const u8) = .empty;

        const ini_paths = try vfs.listMatching(backing, "data/ini/", ".ini");
        defer backing.free(ini_paths);

        for (ini_paths) |p| {
            const bytes = vfs.readBigSlice(p) catch continue;
            try parser.parseInto(palloc, &doc, &macros, vfs, bytes, 0);
            self.stats.ini_files_loaded += 1;
        }

        self.stats.total_lines = doc.lines_parsed;
        self.stats.total_blocks = doc.blocks.items.len;

        const alloc = self.arena.allocator();

        // Pass 1: Compile all non-child blocks
        var pending_children: std.ArrayListUnmanaged(*parser.Block) = .empty;
        defer pending_children.deinit(palloc);

        for (doc.blocks.items) |blk| {
            if (std.ascii.eqlIgnoreCase(blk.kind, "GameData")) {
                if (blk.getField("ShellMapName")) |v| self.game_data.shell_map_name = try alloc.dupe(u8, v);
                if (blk.getField("CameraPitch")) |v| self.game_data.camera_pitch = parseFloat(v, self.game_data.camera_pitch);
                if (blk.getField("CameraHeight")) |v| self.game_data.camera_height = parseFloat(v, self.game_data.camera_height);
                if (blk.getField("MaxCameraHeight")) |v| self.game_data.max_camera_height = parseFloat(v, self.game_data.max_camera_height);
                if (blk.getField("MinCameraHeight")) |v| self.game_data.min_camera_height = parseFloat(v, self.game_data.min_camera_height);
                if (blk.getField("Gravity")) |v| self.game_data.gravity = parseFloat(v, self.game_data.gravity);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "Object")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const tpl = try alloc.create(ThingTemplate);
                tpl.* = .{ .name = try alloc.dupe(u8, name) };
                try applyObjectBlock(alloc, tpl, blk);
                try self.objects.put(alloc, try lowerKey(alloc, name), tpl);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "ChildObject") or std.ascii.eqlIgnoreCase(blk.kind, "ObjectReskin")) {
                try pending_children.append(palloc, blk);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "Weapon")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const w = try alloc.create(WeaponTemplate);
                w.* = .{ .name = try alloc.dupe(u8, name) };
                if (blk.getField("PrimaryDamage")) |v| w.primary_damage = parseFloat(v, 0);
                if (blk.getField("PrimaryDamageRadius")) |v| w.primary_damage_radius = parseFloat(v, 0);
                if (blk.getField("AttackRange")) |v| w.attack_range = parseFloat(v, 100);
                if (blk.getField("WeaponSpeed")) |v| w.weapon_speed = parseFloat(v, 400);
                if (blk.getField("DelayBetweenShots")) |v| w.delay_between_shots_ms = @intCast(@max(0, parseInt(v, 1000)));
                if (blk.getField("ClipSize")) |v| w.clip_size = @intCast(@max(0, parseInt(v, 0)));
                if (blk.getField("ClipReloadTime")) |v| w.clip_reload_ms = @intCast(@max(0, parseInt(v, 0)));
                if (blk.getField("ScatterRadiusVsInfantry")) |v| w.scatter_vs_infantry = parseFloat(v, 0);
                if (blk.getField("DamageType")) |v| w.damage_type = try alloc.dupe(u8, v);
                if (blk.getField("ProjectileObject")) |v| w.projectile_object = try alloc.dupe(u8, v);
                if (blk.getField("FireSound")) |v| w.fire_sound = try alloc.dupe(u8, v);
                if (blk.getField("FireFX")) |v| w.fire_fx = try alloc.dupe(u8, v);
                try self.weapons.put(alloc, try lowerKey(alloc, name), w);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "Armor")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const a = try alloc.create(ArmorTemplate);
                a.* = .{ .name = try alloc.dupe(u8, name) };
                for (blk.fields.items) |f| {
                    if (!std.ascii.eqlIgnoreCase(f.key, "Armor")) continue;
                    var it = std.mem.tokenizeAny(u8, f.value, " \t=");
                    const dtype = it.next() orelse continue;
                    const pct_str = it.next() orelse continue;
                    const pct = parseFloat(pct_str, 100.0);
                    if (std.ascii.eqlIgnoreCase(dtype, "DEFAULT")) a.default_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "SMALL_ARMS")) a.small_arms_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "ARMOR_PIERCING")) a.armor_piercing_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "EXPLOSION")) a.explosion_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "FLAME")) a.flame_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "POISON")) a.poison_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "RADIATION")) a.radiation_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "LASER")) a.laser_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "SNIPER")) a.sniper_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "GATTLING")) a.gattling_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "JET_MISSILES")) a.jet_missiles_pct = pct else if (std.ascii.eqlIgnoreCase(dtype, "EMP")) a.emp_pct = pct;
                }
                try self.armors.put(alloc, try lowerKey(alloc, name), a);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "Locomotor")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const l = try alloc.create(LocomotorTemplate);
                l.* = .{ .name = try alloc.dupe(u8, name) };
                if (blk.getField("Surfaces")) |v| l.surfaces = try alloc.dupe(u8, v);
                if (blk.getField("Speed")) |v| l.speed = parseFloat(v, 30);
                if (blk.getField("SpeedDamaged")) |v| l.speed_damaged = parseFloat(v, 20);
                if (blk.getField("TurnRate")) |v| l.turn_rate = parseFloat(v, 120);
                if (blk.getField("Acceleration")) |v| l.acceleration = parseFloat(v, 60);
                if (blk.getField("Braking")) |v| l.braking = parseFloat(v, 60);
                if (blk.getField("Appearance")) |v| l.appearance = try alloc.dupe(u8, v);
                if (blk.getField("PreferredHeight")) |v| l.preferred_height = parseFloat(v, 0);
                try self.locomotors.put(alloc, try lowerKey(alloc, name), l);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "PlayerTemplate")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const pt = try alloc.create(PlayerTemplate);
                pt.* = .{ .name = try alloc.dupe(u8, name) };
                if (blk.getField("Side")) |v| pt.side = try alloc.dupe(u8, v);
                if (blk.getField("BaseSide")) |v| pt.base_side = try alloc.dupe(u8, v);
                if (blk.getField("DisplayName")) |v| pt.display_name = try alloc.dupe(u8, v);
                if (blk.getField("StartingBuilding")) |v| pt.starting_building = try alloc.dupe(u8, v);
                if (blk.getField("StartingUnit0")) |v| pt.starting_unit_0 = try alloc.dupe(u8, v);
                if (blk.getField("StartingMoney")) |v| pt.starting_money = parseInt(v, 10000);
                if (blk.getField("PlayableSide")) |v| pt.playable_side = parseBool(v);
                try self.players.put(alloc, try lowerKey(alloc, name), pt);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "CommandButton")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const cb = try alloc.create(CommandButton);
                cb.* = .{ .name = try alloc.dupe(u8, name) };
                if (blk.getField("Command")) |v| cb.command = try alloc.dupe(u8, v);
                if (blk.getField("Object")) |v| cb.object_name = try alloc.dupe(u8, v);
                if (blk.getField("Upgrade")) |v| cb.upgrade_name = try alloc.dupe(u8, v);
                if (blk.getField("SpecialPower")) |v| cb.special_power = try alloc.dupe(u8, v);
                if (blk.getField("ButtonImage")) |v| cb.button_image = try alloc.dupe(u8, v);
                if (blk.getField("TextLabel")) |v| cb.text_label = try alloc.dupe(u8, v);
                try self.command_buttons.put(alloc, try lowerKey(alloc, name), cb);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "CommandSet")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const cs = try alloc.create(CommandSet);
                cs.* = .{ .name = try alloc.dupe(u8, name) };
                for (blk.fields.items) |f| {
                    const slot_num = std.fmt.parseInt(usize, f.key, 10) catch continue;
                    if (slot_num >= 1 and slot_num <= 18) {
                        cs.slots[slot_num - 1] = try alloc.dupe(u8, f.value);
                    }
                }
                try self.command_sets.put(alloc, try lowerKey(alloc, name), cs);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "MappedImage")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const mi = try alloc.create(MappedImage);
                mi.* = .{ .name = try alloc.dupe(u8, name) };
                if (blk.getField("Texture")) |v| mi.texture = try alloc.dupe(u8, v);
                if (blk.getField("TextureWidth")) |v| mi.texture_width = @intCast(@max(1, parseInt(v, 512)));
                if (blk.getField("TextureHeight")) |v| mi.texture_height = @intCast(@max(1, parseInt(v, 512)));
                if (blk.getField("Coords")) |v| {
                    var it = std.mem.tokenizeAny(u8, v, " \t");
                    while (it.next()) |tok| {
                        if (std.mem.indexOfScalar(u8, tok, ':')) |colon| {
                            const k = tok[0..colon];
                            const num = std.fmt.parseInt(u32, tok[colon + 1 ..], 10) catch 0;
                            if (std.ascii.eqlIgnoreCase(k, "Left")) mi.left = num else if (std.ascii.eqlIgnoreCase(k, "Top")) mi.top = num else if (std.ascii.eqlIgnoreCase(k, "Right")) mi.right = num else if (std.ascii.eqlIgnoreCase(k, "Bottom")) mi.bottom = num;
                        }
                    }
                }
                try self.mapped_images.put(alloc, try lowerKey(alloc, name), mi);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "Terrain")) {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const tt = try alloc.create(TerrainTexture);
                tt.* = .{ .name = try alloc.dupe(u8, name) };
                if (blk.getField("Texture")) |v| tt.texture = try alloc.dupe(u8, v);
                if (blk.getField("Class")) |v| tt.class_name = try alloc.dupe(u8, v);
                if (blk.getField("RestrictConstruction")) |v| tt.restrict_construction = parseBool(v);
                try self.terrain_textures.put(alloc, try lowerKey(alloc, name), tt);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "AudioEvent") or
                std.ascii.eqlIgnoreCase(blk.kind, "DialogEvent") or
                std.ascii.eqlIgnoreCase(blk.kind, "MusicTrack"))
            {
                const name = blk.firstWord();
                if (name.len == 0) continue;
                const ae = try alloc.create(AudioEvent);
                ae.* = .{ .name = try alloc.dupe(u8, name) };
                if (blk.getField("Volume")) |v| ae.volume = parseFloat(v, 100.0);
                if (blk.getField("MinRange")) |v| ae.min_range = parseFloat(v, 175.0);
                if (blk.getField("MaxRange")) |v| ae.max_range = parseFloat(v, 800.0);
                if (blk.getField("Control")) |v| ae.loop = std.mem.indexOf(u8, v, "loop") != null;
                const sound_field = blk.getField("Sounds") orelse blk.getField("Filename");
                if (sound_field) |sf| {
                    var slist: std.ArrayListUnmanaged([]const u8) = .empty;
                    var it = std.mem.tokenizeAny(u8, sf, " \t");
                    while (it.next()) |s| try slist.append(alloc, try alloc.dupe(u8, s));
                    ae.sounds = try slist.toOwnedSlice(alloc);
                }
                try self.audio_events.put(alloc, try lowerKey(alloc, name), ae);
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "Upgrade")) {
                const name = blk.firstWord();
                if (name.len > 0) try self.upgrades.put(alloc, try lowerKey(alloc, name), try alloc.dupe(u8, name));
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "Science")) {
                const name = blk.firstWord();
                if (name.len > 0) try self.sciences.put(alloc, try lowerKey(alloc, name), try alloc.dupe(u8, name));
            } else if (std.ascii.eqlIgnoreCase(blk.kind, "SpecialPower")) {
                const name = blk.firstWord();
                if (name.len > 0) try self.special_powers.put(alloc, try lowerKey(alloc, name), try alloc.dupe(u8, name));
            }
        }

        // Pass 2: Resolve ChildObject & ObjectReskin inheritance chains (up to 4 inheritance hops)
        for (0..4) |_| {
            var remaining: std.ArrayListUnmanaged(*parser.Block) = .empty;
            for (pending_children.items) |blk| {
                const name = blk.firstWord();
                const parent_name = blk.secondWord();
                if (name.len == 0) continue;

                const tpl = try alloc.create(ThingTemplate);
                if (parent_name.len > 0) {
                    if (self.getObject(parent_name)) |parent| {
                        tpl.* = parent.*;
                        tpl.name = try alloc.dupe(u8, name);
                        tpl.parent_name = try alloc.dupe(u8, parent_name);
                        try applyObjectBlock(alloc, tpl, blk);
                        try self.objects.put(alloc, try lowerKey(alloc, name), tpl);
                        self.stats.child_objects_resolved += 1;
                        continue;
                    } else {
                        try remaining.append(palloc, blk);
                        continue;
                    }
                }
                tpl.* = .{ .name = try alloc.dupe(u8, name) };
                try applyObjectBlock(alloc, tpl, blk);
                try self.objects.put(alloc, try lowerKey(alloc, name), tpl);
            }
            if (remaining.items.len == 0 or remaining.items.len == pending_children.items.len) {
                // Any unresolved orphans still register standalone
                for (remaining.items) |blk| {
                    const name = blk.firstWord();
                    const tpl = try alloc.create(ThingTemplate);
                    tpl.* = .{ .name = try alloc.dupe(u8, name), .parent_name = try alloc.dupe(u8, blk.secondWord()) };
                    try applyObjectBlock(alloc, tpl, blk);
                    try self.objects.put(alloc, try lowerKey(alloc, name), tpl);
                }
                break;
            }
            pending_children = remaining;
        }

        // Finalize stats
        self.stats.objects = self.objects.count();
        self.stats.weapons = self.weapons.count();
        self.stats.armors = self.armors.count();
        self.stats.locomotors = self.locomotors.count();
        self.stats.player_templates = self.players.count();
        var pit = self.players.valueIterator();
        while (pit.next()) |pt| {
            if (pt.*.playable_side) self.stats.playable_generals += 1;
        }
        self.stats.command_buttons = self.command_buttons.count();
        self.stats.command_sets = self.command_sets.count();
        self.stats.mapped_images = self.mapped_images.count();
        self.stats.terrain_textures = self.terrain_textures.count();
        self.stats.audio_events = self.audio_events.count();
        self.stats.upgrades = self.upgrades.count();
        self.stats.sciences = self.sciences.count();
        self.stats.special_powers = self.special_powers.count();
    }
};
