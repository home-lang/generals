// C&C Generals Zero Hour - Zig Entry Point
// Main entry point that interfaces with the Objective-C/Metal rendering layer

const std = @import("std");
const game = @import("game/game.zig");

// Craft-style platform layer with type-safe Objective-C FFI
pub const macos = @import("platform/macos.zig");

// =============================================================================
// External C Functions (implemented in Objective-C)
// =============================================================================

const MacOSWindow = extern struct {
    ns_app: ?*anyopaque,
    ns_window: ?*anyopaque,
    should_close: bool,
    key_up: bool,
    key_down: bool,
    key_left: bool,
    key_right: bool,
    key_w: bool,
    key_a: bool,
    key_s: bool,
    key_d: bool,
    // Number keys (for unit groups)
    key_1: bool,
    key_2: bool,
    key_3: bool,
    key_4: bool,
    key_5: bool,
    key_6: bool,
    key_7: bool,
    key_8: bool,
    key_9: bool,
    key_0: bool,
    // Modifier keys
    key_ctrl: bool,
    key_shift: bool,
    key_alt: bool,
    // Number key pressed this frame
    number_key_pressed: i8,
    // One-shot action keys
    key_space_pressed: bool,
    key_escape_pressed: bool,
    key_tab_pressed: bool,
    key_delete_pressed: bool,
    key_p_pressed: bool,
    key_f_pressed: bool,
    key_m_pressed: bool,
    key_h_pressed: bool,
    key_g_pressed: bool,
    key_x_pressed: bool,
    key_r_pressed: bool,
    key_q_pressed: bool,
    key_e_pressed: bool,
    key_z_pressed: bool,
    key_c_pressed: bool,
    key_plus_pressed: bool,
    key_minus_pressed: bool,
    key_enter_pressed: bool,
    // Mouse button state
    mouse_left_down: bool,
    mouse_right_down: bool,
    mouse_middle_down: bool,
    mouse_left_clicked: bool,
    mouse_right_clicked: bool,
    mouse_left_double_clicked: bool,
    // Trackpad / wheel scroll deltas
    scroll_delta_x: f32,
    scroll_delta_y: f32,
    // Live content view size
    width: f32,
    height: f32,
};

extern fn macos_window_create(title: [*:0]const u8, width: u32, height: u32, resizable: bool) MacOSWindow;
extern fn macos_window_show(window: *MacOSWindow) void;
extern fn macos_window_poll_events(window: *MacOSWindow) bool;
extern fn macos_window_get_mouse_position(window: *MacOSWindow, x: *f32, y: *f32) void;
extern fn macos_window_get_keyboard_state(window: *MacOSWindow, up: *bool, down: *bool, left: *bool, right: *bool, w: *bool, a: *bool, s: *bool, d: *bool) void;
extern fn macos_window_get_mouse_button_state(window: *MacOSWindow, left_down: *bool, right_down: *bool, left_clicked: *bool, right_clicked: *bool) void;
extern fn macos_window_get_modifier_state(window: *MacOSWindow, ctrl: *bool, shift: *bool, number_pressed: *i8) void;
extern fn macos_window_get_size(window: *MacOSWindow, width: *f32, height: *f32) void;
extern fn macos_window_destroy(window: *MacOSWindow) void;

// Menu state functions
extern fn macos_window_should_new_game() bool;
extern fn macos_window_should_restart() bool;
extern fn macos_window_should_pause() bool;
extern fn macos_window_is_paused() bool;
extern fn macos_window_set_paused(paused: bool) void;
extern fn macos_window_get_game_speed() f32;
extern fn macos_window_set_game_speed(speed: f32) void;
extern fn macos_window_show_fog_of_war() bool;
extern fn macos_window_set_fog_of_war(enabled: bool) void;
extern fn macos_window_show_health_bars() bool;
extern fn macos_window_show_minimap() bool;
extern fn macos_window_should_select_all() bool;

// Audio Engine (macOS AVFoundation)
extern fn macos_audio_init() void;
extern fn macos_audio_set_muted(muted: bool) void;
extern fn macos_audio_is_muted() bool;
extern fn macos_audio_play_wav(filename: [*:0]const u8, volume: f32, cooldown_slot: u32, min_interval_sec: f32) void;
extern fn macos_audio_shutdown() void;

const AudioCue = enum {
    WeaponFire,
    Explosion,
    BuildingDestroyed,
    UnitReady,
    ConstructionComplete,
    UnitLost,
    BuildingLost,
    UnitSelect,
    UnitPromoted,
    BaseUnderAttack,
};

fn playAudioCue(cue: AudioCue, faction: game.Faction) void {
    switch (cue) {
        .WeaponFire => macos_audio_play_wav("idiufire.wav", 0.22, 0, 0.09),
        .Explosion => macos_audio_play_wav("santexpl.wav", 0.45, 1, 0.14),
        .BuildingDestroyed => macos_audio_play_wav("gbuidiea.wav", 0.65, 2, 0.25),
        .UnitReady => switch (faction) {
            .USA => macos_audio_play_wav("euunitr.wav", 0.6, 3, 1.5),
            .China => macos_audio_play_wav("ecunitr.wav", 0.6, 3, 1.5),
            .GLA => macos_audio_play_wav("egunitr.wav", 0.6, 3, 1.5),
        },
        .ConstructionComplete => switch (faction) {
            .USA => macos_audio_play_wav("euconst.wav", 0.65, 4, 1.5),
            .China => macos_audio_play_wav("ecconst.wav", 0.65, 4, 1.5),
            .GLA => macos_audio_play_wav("egconst.wav", 0.65, 4, 1.5),
        },
        .UnitLost => switch (faction) {
            .USA => macos_audio_play_wav("euunitl.wav", 0.55, 5, 3.0),
            .China => macos_audio_play_wav("ecunitl.wav", 0.55, 5, 3.0),
            .GLA => macos_audio_play_wav("egunitl.wav", 0.55, 5, 3.0),
        },
        .BuildingLost => switch (faction) {
            .USA => macos_audio_play_wav("eubuilo.wav", 0.65, 6, 3.0),
            .China => macos_audio_play_wav("ecbuilo.wav", 0.65, 6, 3.0),
            .GLA => macos_audio_play_wav("eubuilo.wav", 0.65, 6, 3.0),
        },
        .UnitSelect => macos_audio_play_wav("vconsela.wav", 0.35, 7, 0.45),
        .UnitPromoted => switch (faction) {
            .USA => macos_audio_play_wav("euunitp.wav", 0.65, 8, 2.0),
            .China => macos_audio_play_wav("ecunitp.wav", 0.65, 8, 2.0),
            .GLA => macos_audio_play_wav("egunitp.wav", 0.65, 8, 2.0),
        },
        .BaseUnderAttack => macos_audio_play_wav("ecbasun.wav", 0.65, 9, 5.0),
    }
}

// Sprite Renderer
const SpriteRenderer = extern struct {
    metal_device: ?*anyopaque,
    metal_command_queue: ?*anyopaque,
    metal_layer: ?*anyopaque,
    pipeline_state: ?*anyopaque,
    sampler_state: ?*anyopaque,
    vertex_buffer: ?*anyopaque,
    color_pipeline_state: ?*anyopaque,
    color_vertex_buffer: ?*anyopaque,
    viewport_width: f32,
    viewport_height: f32,
};

const RenderContext = extern struct {
    drawable: ?*anyopaque,
    command_buffer: ?*anyopaque,
    render_encoder: ?*anyopaque,
};

extern fn sprite_renderer_create(ns_window: ?*anyopaque) SpriteRenderer;
extern fn sprite_renderer_create_texture(renderer: *SpriteRenderer, width: u32, height: u32, data: [*]const u8) ?*anyopaque;
extern fn sprite_renderer_begin_frame(renderer: *SpriteRenderer) RenderContext;
extern fn sprite_renderer_end_frame(renderer: *SpriteRenderer, ctx: *RenderContext) void;
extern fn sprite_renderer_draw_rect(renderer: *SpriteRenderer, ctx: *RenderContext, x: f32, y: f32, width: f32, height: f32, r: f32, g: f32, b: f32, a: f32) void;
extern fn sprite_renderer_draw_line(renderer: *SpriteRenderer, ctx: *RenderContext, x1: f32, y1: f32, x2: f32, y2: f32, thickness: f32, r: f32, g: f32, b: f32, a: f32) void;
extern fn sprite_renderer_draw_filled_circle(renderer: *SpriteRenderer, ctx: *RenderContext, center_x: f32, center_y: f32, radius: f32, r: f32, g: f32, b: f32, a: f32) void;
extern fn sprite_renderer_draw_selection_circle(renderer: *SpriteRenderer, ctx: *RenderContext, center_x: f32, center_y: f32, radius: f32, r: f32, g: f32, b: f32, a: f32) void;
extern fn sprite_renderer_destroy_texture(texture: ?*anyopaque) void;
extern fn sprite_renderer_destroy(renderer: *SpriteRenderer) void;

// =============================================================================
// Game Constants
// =============================================================================

const GAME_TITLE = "Command & Conquer: Generals Zero Hour";
const GAME_VERSION = "1.04 (Home Reimplementation)";
const WINDOW_WIDTH: u32 = 1280;
const WINDOW_HEIGHT: u32 = 720;
const TARGET_FPS: f64 = 60.0;
const FRAME_TIME: f64 = 1.0 / TARGET_FPS;

// =============================================================================
// Visual Effects (keep in main for rendering purposes)
// =============================================================================

const Explosion = struct {
    x: f32,
    y: f32,
    radius: f32,
    max_radius: f32,
    lifetime: f32,
    max_lifetime: f32,
    is_active: bool,
};

const MuzzleFlash = struct {
    x: f32,
    y: f32,
    lifetime: f32,
    is_active: bool,
};

const OrderMarker = struct {
    x: f32,
    y: f32,
    lifetime: f32,
    max_lifetime: f32,
    is_attack: bool,
    is_active: bool,
};

// =============================================================================
// Main Game State (combines modules with rendering state)
// =============================================================================

// Unit group (stores unit indices)
const UnitGroup = struct {
    unit_indices: [game.MAX_UNITS]usize,
    count: usize,

    pub fn init() UnitGroup {
        return UnitGroup{
            .unit_indices = undefined,
            .count = 0,
        };
    }

    pub fn clear(self: *UnitGroup) void {
        self.count = 0;
    }

    pub fn add(self: *UnitGroup, idx: usize) void {
        if (self.count < game.MAX_UNITS) {
            self.unit_indices[self.count] = idx;
            self.count += 1;
        }
    }
};

const MainState = struct {
    // Game logic state (from module)
    game_state: game.GameState,

    // Visual effects (rendering only)
    explosions: [48]Explosion,
    explosion_count: usize,
    muzzle_flashes: [48]MuzzleFlash,
    muzzle_flash_count: usize,
    order_markers: [16]OrderMarker,
    order_marker_count: usize,

    // Combat system (projectiles, building combat, turrets, counters)
    combat_system: game.CombatSystem,

    // Attack-move targeting mode (toggled by G key)
    attack_move_mode: bool,

    // Selection box (drag selection)
    selection_start_x: f32,
    selection_start_y: f32,
    is_selecting: bool,
    selected_units: [game.MAX_UNITS]usize,
    selected_unit_count: usize,

    // Unit groups (1-9 hotkeys, index 0 = group 1, etc.)
    unit_groups: [10]UnitGroup,

    // Current mouse position (screen & world coordinates)
    current_mouse_x: f32,
    current_mouse_y: f32,
    last_mouse_x: f32,
    last_mouse_y: f32,
    viewport_w: f32,
    viewport_h: f32,
    is_minimap_dragging: bool,
    show_health_bars: bool,
    show_minimap: bool,

    // Fog of War
    fog_of_war: game.FogOfWar,
    fog_enabled: bool,

    // AI Controllers (for the 2 enemy factions)
    difficulty: game.Difficulty,
    ai_enemies: [2]game.AIController,
    ai_money: [2]i32,
    ai_production: [2]game.ProductionQueue,

    // Resource gathering
    supply_manager: game.SupplyManager,
    worker_manager: game.WorkerManager,

    // Construction
    construction_manager: game.ConstructionManager,

    // Victory conditions
    victory_checker: game.VictoryChecker,

    // Timing
    is_running: bool,
    frame_count: u64,

    pub fn init() MainState {
        var state = MainState{
            .game_state = game.GameState.init(),
            .explosions = undefined,
            .explosion_count = 0,
            .muzzle_flashes = undefined,
            .muzzle_flash_count = 0,
            .order_markers = undefined,
            .order_marker_count = 0,
            .combat_system = game.CombatSystem.init(),
            .attack_move_mode = false,
            .selection_start_x = 0,
            .selection_start_y = 0,
            .is_selecting = false,
            .selected_units = undefined,
            .selected_unit_count = 0,
            .unit_groups = @splat(UnitGroup.init()),
            .current_mouse_x = 0,
            .current_mouse_y = 0,
            .last_mouse_x = 0,
            .last_mouse_y = 0,
            .viewport_w = @floatFromInt(WINDOW_WIDTH),
            .viewport_h = @floatFromInt(WINDOW_HEIGHT),
            .is_minimap_dragging = false,
            .show_health_bars = true,
            .show_minimap = true,
            .fog_of_war = game.FogOfWar.init(),
            .fog_enabled = true,
            .difficulty = .Normal,
            .ai_enemies = .{ game.AIController.initWithDifficulty(.China, .Normal), game.AIController.initWithDifficulty(.GLA, .Normal) },
            .ai_money = .{ 2500, 2500 },
            .ai_production = .{ game.ProductionQueue.init(), game.ProductionQueue.init() },
            .supply_manager = game.SupplyManager.init(),
            .worker_manager = game.WorkerManager.init(),
            .construction_manager = game.ConstructionManager.init(),
            .victory_checker = game.VictoryChecker.init(),
            .is_running = true,
            .frame_count = 0,
        };

        state.setupMatch(.USA, .Normal);
        return state;
    }

    pub fn setupMatch(self: *MainState, faction: game.Faction, difficulty: game.Difficulty) void {
        self.difficulty = difficulty;
        self.game_state = game.GameState.init();
        self.game_state.startSkirmishWithFaction(faction);

        // Reset visual effects & combat
        self.explosion_count = 0;
        self.muzzle_flash_count = 0;
        self.order_marker_count = 0;
        self.combat_system = game.CombatSystem.init();
        self.attack_move_mode = false;

        // Reset selection & groups
        self.selection_start_x = 0;
        self.selection_start_y = 0;
        self.is_selecting = false;
        self.selected_unit_count = 0;
        for (0..10) |i| {
            self.unit_groups[i].clear();
        }

        // Reset fog of war
        self.fog_of_war = game.FogOfWar.init();

        // Setup 2 enemy AI factions dynamically
        const enemies = game.GameState.getEnemyFactions(faction);
        const start_money: i32 = switch (difficulty) {
            .Easy => 1800,
            .Normal => 2600,
            .Hard => 4000,
        };
        for (0..2) |i| {
            self.ai_enemies[i] = game.AIController.initWithDifficulty(enemies[i], difficulty);
            self.ai_money[i] = start_money;
            self.ai_production[i] = game.ProductionQueue.init();
        }

        // Supply piles across the 2000x1400 battlefield
        self.supply_manager = game.SupplyManager.init();
        self.worker_manager = game.WorkerManager.init();
        _ = self.supply_manager.addPile(game.SupplyPile.create(390, 450, 4500)); // Near player base
        _ = self.supply_manager.addPile(game.SupplyPile.create(980, 690, 6000)); // Contested center
        _ = self.supply_manager.addPile(game.SupplyPile.create(640, 1060, 4500)); // South-west expansion
        _ = self.supply_manager.addPile(game.SupplyPile.create(1340, 1140, 4500)); // Near enemy 0 base
        _ = self.supply_manager.addPile(game.SupplyPile.create(1350, 340, 4500)); // Near enemy 1 base

        // Starting workers for all 3 factions (auto-registered!)
        if (self.game_state.unit_manager.addUnit(game.Unit.create(280, 370, faction, .Worker))) |idx| {
            _ = self.worker_manager.registerWorker(idx);
        }
        if (self.game_state.unit_manager.addUnit(game.Unit.create(1450, 1020, enemies[0], .Worker))) |idx| {
            _ = self.worker_manager.registerWorker(idx);
        }
        if (self.game_state.unit_manager.addUnit(game.Unit.create(1450, 310, enemies[1], .Worker))) |idx| {
            _ = self.worker_manager.registerWorker(idx);
        }

        self.construction_manager = game.ConstructionManager.init();
        self.victory_checker = game.VictoryChecker.init();
        self.frame_count = 0;

        self.centerOnCommandCenter();
    }

    pub fn screenToWorldX(self: *const MainState, sx: f32) f32 {
        return sx + self.game_state.camera_x;
    }

    pub fn screenToWorldY(self: *const MainState, sy: f32) f32 {
        return sy + self.game_state.camera_y;
    }

    pub fn worldToScreenX(self: *const MainState, wx: f32) f32 {
        return wx - self.game_state.camera_x;
    }

    pub fn worldToScreenY(self: *const MainState, wy: f32) f32 {
        return wy - self.game_state.camera_y;
    }

    pub fn centerOnCommandCenter(self: *MainState) void {
        for (self.game_state.building_manager.getBuildings()) |b| {
            if (b.faction == self.game_state.player_faction and b.building_type == .CommandCenter and b.health > 0) {
                self.game_state.centerCameraOn(b.x + b.width * 0.5, b.y + b.height * 0.5, self.viewport_w, self.viewport_h);
                return;
            }
        }
        self.game_state.centerCameraOn(250, 250, self.viewport_w, self.viewport_h);
    }

    pub fn getMinimapRect(self: *const MainState) struct { x: f32, y: f32, w: f32, h: f32 } {
        const mw: f32 = 200;
        const mh: f32 = 140;
        return .{
            .x = self.viewport_w - mw - 10,
            .y = self.viewport_h - mh - 10,
            .w = mw,
            .h = mh,
        };
    }

    pub fn addExplosion(self: *MainState, x: f32, y: f32, max_radius: f32) void {
        if (self.explosion_count < 48) {
            self.explosions[self.explosion_count] = Explosion{
                .x = x,
                .y = y,
                .radius = 5,
                .max_radius = max_radius,
                .lifetime = 0.5,
                .max_lifetime = 0.5,
                .is_active = true,
            };
            self.explosion_count += 1;
        }
    }

    pub fn addMuzzleFlash(self: *MainState, x: f32, y: f32) void {
        if (self.muzzle_flash_count < 48) {
            self.muzzle_flashes[self.muzzle_flash_count] = MuzzleFlash{
                .x = x,
                .y = y,
                .lifetime = 0.1,
                .is_active = true,
            };
            self.muzzle_flash_count += 1;
        }
    }

    pub fn addOrderMarker(self: *MainState, x: f32, y: f32, is_attack: bool) void {
        if (self.order_marker_count < 16) {
            self.order_markers[self.order_marker_count] = OrderMarker{
                .x = x,
                .y = y,
                .lifetime = 0.55,
                .max_lifetime = 0.55,
                .is_attack = is_attack,
                .is_active = true,
            };
            self.order_marker_count += 1;
        }
    }

    // Clear multi-selection
    pub fn clearMultiSelection(self: *MainState) void {
        // Deselect all previously selected units
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                unit.selected = false;
            }
        }
        self.selected_unit_count = 0;
        self.game_state.selected_unit_index = null;
    }

    // Add a unit to multi-selection
    pub fn addToSelection(self: *MainState, unit_idx: usize) void {
        // Check if already selected
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (idx == unit_idx) return;
        }
        if (self.selected_unit_count < game.MAX_UNITS) {
            self.selected_units[self.selected_unit_count] = unit_idx;
            self.selected_unit_count += 1;
            if (self.game_state.unit_manager.getUnit(unit_idx)) |unit| {
                unit.selected = true;
            }
            // Set first selected as the main selection for UI purposes
            if (self.selected_unit_count == 1) {
                self.game_state.selected_unit_index = unit_idx;
            }
        }
    }

    // Select units in a rectangle
    pub fn selectUnitsInRect(self: *MainState, x1: f32, y1: f32, x2: f32, y2: f32) void {
        const min_x = @min(x1, x2);
        const max_x = @max(x1, x2);
        const min_y = @min(y1, y2);
        const max_y = @max(y1, y2);

        for (self.game_state.unit_manager.getUnits(), 0..) |*unit, i| {
            if (!unit.is_alive) continue;
            // Only select player's units
            if (unit.faction != self.game_state.player_faction) continue;

            if (unit.x >= min_x and unit.x <= max_x and
                unit.y >= min_y and unit.y <= max_y)
            {
                self.addToSelection(i);
            }
        }
    }

    // Move or attack-move all selected units in clean formation
    pub fn moveSelectedUnits(self: *MainState, target_x: f32, target_y: f32) void {
        self.commandSelectedUnits(target_x, target_y, false);
    }

    pub fn commandSelectedUnits(self: *MainState, target_x: f32, target_y: f32, attack_move: bool) void {
        if (self.selected_unit_count == 0) return;

        const spacing: f32 = 34.0;
        const count = self.selected_unit_count;
        const cols: usize = @max(1, @as(usize, @intFromFloat(@ceil(@sqrt(@as(f32, @floatFromInt(count)))))));
        const rows: usize = (count + cols - 1) / cols;

        var i: usize = 0;
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (!unit.is_alive) continue;
                const col = i % cols;
                const row = i / cols;
                const offset_x = (@as(f32, @floatFromInt(col)) - @as(f32, @floatFromInt(cols - 1)) * 0.5) * spacing;
                const offset_y = (@as(f32, @floatFromInt(row)) - @as(f32, @floatFromInt(rows - 1)) * 0.5) * spacing;
                if (attack_move and unit.unit_type != .Worker) {
                    unit.attackMoveTo(target_x + offset_x, target_y + offset_y);
                } else {
                    unit.moveTo(target_x + offset_x, target_y + offset_y);
                }
                i += 1;
            }
        }
        self.addOrderMarker(target_x, target_y, attack_move);
    }

    pub fn focusFireUnit(self: *MainState, enemy_idx: usize) void {
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive and unit.unit_type != .Worker) {
                    unit.setForcedTargetUnit(enemy_idx);
                }
            }
        }
        if (self.game_state.unit_manager.getUnitConst(enemy_idx)) |enemy| {
            self.addOrderMarker(enemy.x, enemy.y, true);
        }
    }

    pub fn focusFireBuilding(self: *MainState, bld_idx: usize) void {
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive and unit.unit_type != .Worker) {
                    unit.setForcedTargetBuilding(bld_idx);
                }
            }
        }
        if (self.game_state.building_manager.getBuildingConst(bld_idx)) |bld| {
            self.addOrderMarker(bld.centerX(), bld.centerY(), true);
        }
    }

    pub fn stopSelectedUnits(self: *MainState) void {
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive) unit.stop();
            }
        }
    }

    // Assign selected units to a group
    pub fn assignGroup(self: *MainState, group_num: usize) void {
        if (group_num >= 10) return;
        self.unit_groups[group_num].clear();
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            self.unit_groups[group_num].add(idx);
        }
        std.debug.print("[GROUP] Assigned {d} units to group {d}\n", .{ self.selected_unit_count, group_num + 1 });
    }

    // Recall a unit group
    pub fn recallGroup(self: *MainState, group_num: usize) void {
        if (group_num >= 10) return;
        const group = &self.unit_groups[group_num];
        if (group.count == 0) return;

        self.clearMultiSelection();
        for (group.unit_indices[0..group.count]) |idx| {
            // Verify unit is still alive
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive) {
                    self.addToSelection(idx);
                }
            }
        }
        std.debug.print("[GROUP] Recalled group {d} ({d} units)\n", .{ group_num + 1, self.selected_unit_count });
    }

    // Reset game to initial state (for New Game / Restart)
    pub fn reset(self: *MainState) void {
        self.setupMatch(self.game_state.player_faction, self.difficulty);
    }
};

// =============================================================================
// Input Handling
// =============================================================================

fn handleInput(state: *MainState, window: *MacOSWindow, dt: f32) void {
    var up: bool = false;
    var down: bool = false;
    var left: bool = false;
    var right: bool = false;
    var w: bool = false;
    var a: bool = false;
    var s: bool = false;
    var d: bool = false;
    macos_window_get_keyboard_state(window, &up, &down, &left, &right, &w, &a, &s, &d);

    var mouse_x: f32 = 0;
    var mouse_y: f32 = 0;
    macos_window_get_mouse_position(window, &mouse_x, &mouse_y);

    // Sync live viewport size
    macos_window_get_size(window, &state.viewport_w, &state.viewport_h);

    const prev_mouse_x = state.current_mouse_x;
    const prev_mouse_y = state.current_mouse_y;
    state.last_mouse_x = prev_mouse_x;
    state.last_mouse_y = prev_mouse_y;
    state.current_mouse_x = mouse_x;
    state.current_mouse_y = mouse_y;

    var left_down: bool = false;
    var right_down: bool = false;
    var left_clicked: bool = false;
    var right_clicked: bool = false;
    macos_window_get_mouse_button_state(window, &left_down, &right_down, &left_clicked, &right_clicked);

    // Get modifier keys and number key pressed
    var ctrl: bool = false;
    var shift: bool = false;
    var number_pressed: i8 = -1;
    macos_window_get_modifier_state(window, &ctrl, &shift, &number_pressed);
    const assign_mod = ctrl or window.key_alt;

    // Camera movement (WASD, Arrows, Trackpad scroll, Middle-mouse drag, Space/H home)
    const camera_speed: f32 = 520.0;
    var cam_dx: f32 = 0;
    var cam_dy: f32 = 0;
    if (up or w) cam_dy -= camera_speed * dt;
    if (down or s) cam_dy += camera_speed * dt;
    if (left or a) cam_dx -= camera_speed * dt;
    if (right or d) cam_dx += camera_speed * dt;
    // Two-finger trackpad / scroll wheel panning
    cam_dx -= window.scroll_delta_x * 6.0;
    cam_dy -= window.scroll_delta_y * 6.0;
    // Middle mouse grab-pan
    if (window.mouse_middle_down) {
        cam_dx -= (mouse_x - prev_mouse_x);
        cam_dy -= (mouse_y - prev_mouse_y);
    }
    state.game_state.moveCamera(cam_dx, cam_dy, state.viewport_w, state.viewport_h);

    if (window.key_space_pressed or window.key_h_pressed) {
        state.centerOnCommandCenter();
    }

    // Handle unit group hotkeys (1-9, 0)
    if (number_pressed >= 0 and number_pressed <= 9) {
        const group_idx: usize = @intCast(number_pressed);
        // Map: 1-9 -> groups 0-8, 0 -> group 9
        const actual_group = if (group_idx == 0) 9 else group_idx - 1;

        if (assign_mod) {
            // Ctrl+number or Option+number: Assign selected units to group
            state.assignGroup(actual_group);
        } else {
            // Number only: Recall group
            state.recallGroup(actual_group);
        }
    }

    // Minimap interaction (left click/drag pans camera, right click orders units)
    const mm = state.getMinimapRect();
    const in_minimap = state.show_minimap and
        mouse_x >= mm.x and mouse_x <= mm.x + mm.w and
        mouse_y >= mm.y and mouse_y <= mm.y + mm.h;

    if (!left_down) {
        state.is_minimap_dragging = false;
    }
    if (in_minimap and left_clicked) {
        state.is_minimap_dragging = true;
    }
    if (state.is_minimap_dragging and left_down) {
        const inner_x = std.math.clamp((mouse_x - (mm.x + 5.0)) / (mm.w - 10.0), 0.0, 1.0);
        const inner_y = std.math.clamp((mouse_y - (mm.y + 5.0)) / (mm.h - 10.0), 0.0, 1.0);
        state.game_state.centerCameraOn(inner_x * game.WORLD_WIDTH, inner_y * game.WORLD_HEIGHT, state.viewport_w, state.viewport_h);
        return;
    }
    if (in_minimap and right_clicked and state.selected_unit_count > 0) {
        const inner_x = std.math.clamp((mouse_x - (mm.x + 5.0)) / (mm.w - 10.0), 0.0, 1.0);
        const inner_y = std.math.clamp((mouse_y - (mm.y + 5.0)) / (mm.h - 10.0), 0.0, 1.0);
        state.moveSelectedUnits(inner_x * game.WORLD_WIDTH, inner_y * game.WORLD_HEIGHT);
        return;
    }

    const world_x = state.screenToWorldX(mouse_x);
    const world_y = state.screenToWorldY(mouse_y);
    const hud_top: f32 = state.viewport_h - 100.0;

    // Handle placement mode
    if (state.construction_manager.isPlacing()) {
        if (left_clicked and mouse_y > 40 and mouse_y < hud_top and !in_minimap) {
            // Confirm placement
            if (state.construction_manager.confirmPlacement()) |_| {
                std.debug.print("[BUILD] Placement confirmed, construction started\n", .{});
            }
        } else if (right_clicked or window.key_escape_pressed) {
            // Cancel placement, refund money
            if (state.construction_manager.current_placement) |placement| {
                const stats = game.types.getBuildingStats(placement.building_type);
                state.game_state.player_money += stats.cost;
            }
            state.construction_manager.cancelPlacement();
            std.debug.print("[BUILD] Placement cancelled\n", .{});
        }
        return; // Don't process other input while placing
    }

    // Attack-move mode (G) and Stop (X) and Cancel (Escape)
    if (window.key_x_pressed and state.selected_unit_count > 0) {
        state.stopSelectedUnits();
        state.attack_move_mode = false;
    }
    if (window.key_g_pressed and state.selected_unit_count > 0) {
        state.attack_move_mode = !state.attack_move_mode;
    }
    if (window.key_escape_pressed) {
        if (state.attack_move_mode) {
            state.attack_move_mode = false;
        } else if (state.selected_unit_count > 0 or state.game_state.selected_building_index != null) {
            state.clearMultiSelection();
            state.game_state.clearSelection();
        }
    }

    // Handle attack-move click
    if (state.attack_move_mode and left_clicked and mouse_y > 40 and mouse_y < hud_top and !in_minimap) {
        state.commandSelectedUnits(world_x, world_y, true);
        state.attack_move_mode = false;
        return;
    }

    // Tab: cycle to an idle worker or production building
    if (window.key_tab_pressed) {
        var found = false;
        for (state.game_state.unit_manager.getUnits(), 0..) |*u, idx| {
            if (!u.is_alive or u.faction != state.game_state.player_faction or u.unit_type != .Worker) continue;
            if (state.worker_manager.getWorkerData(idx)) |wd| {
                if (wd.state == .Idle) {
                    state.clearMultiSelection();
                    state.game_state.clearSelection();
                    state.addToSelection(idx);
                    state.game_state.centerCameraOn(u.x, u.y, state.viewport_w, state.viewport_h);
                    found = true;
                    break;
                }
            }
        }
        if (!found) {
            // Cycle player buildings
            const start = if (state.game_state.selected_building_index) |sel_b| sel_b + 1 else 0;
            const total = state.game_state.building_manager.count;
            var offset: usize = 0;
            while (offset < total) : (offset += 1) {
                const idx = (start + offset) % total;
                const b = &state.game_state.building_manager.buildings[idx];
                if (b.is_alive and b.faction == state.game_state.player_faction) {
                    state.clearMultiSelection();
                    state.game_state.clearSelection();
                    state.game_state.selectBuilding(idx);
                    state.game_state.centerCameraOn(b.centerX(), b.centerY(), state.viewport_w, state.viewport_h);
                    break;
                }
            }
        }
    }

    // Selected building hotkeys: Q/E/Z/C quick-build, R repair, Delete sell
    if (state.game_state.selected_building_index) |bld_idx| {
        if (state.game_state.building_manager.getBuilding(bld_idx)) |bld| {
            if (bld.is_alive and bld.faction == state.game_state.player_faction) {
                if (window.key_q_pressed) triggerBuildSlot(state, bld, bld_idx, 0);
                if (window.key_e_pressed) triggerBuildSlot(state, bld, bld_idx, 1);
                if (window.key_z_pressed) triggerBuildSlot(state, bld, bld_idx, 2);
                if (window.key_c_pressed) triggerBuildSlot(state, bld, bld_idx, 3);

                if (window.key_r_pressed and bld.health < bld.max_health) {
                    bld.is_repairing = !bld.is_repairing;
                }
                if (window.key_delete_pressed) {
                    const refund = bld.sellValue();
                    const queue_refund = state.game_state.production_queue.cancelForBuilding(bld_idx);
                    state.game_state.player_money += refund + queue_refund;
                    bld.is_alive = false;
                    bld.health = 0;
                    state.addExplosion(bld.centerX(), bld.centerY(), 28.0);
                    state.game_state.selected_building_index = null;
                }
            }
        }
    }

    // Right-click on production progress bar cancels last queued unit for full refund
    if (right_clicked and mouse_y >= hud_top and mouse_x >= 450 and mouse_x <= 580) {
        if (state.game_state.production_queue.cancelLast()) |refund| {
            state.game_state.player_money += refund;
        }
    }

    // Drag selection - start
    if (left_clicked and !state.is_selecting) {
        // Skip if clicking on UI area
        if (mouse_y < hud_top and mouse_y > 40 and !in_minimap) {
            // Check if clicking directly on a unit first
            var clicked_on_unit = false;
            for (state.game_state.unit_manager.getUnits(), 0..) |*unit, i| {
                if (!unit.is_alive) continue;
                // Only allow selecting your own units
                if (unit.faction != state.game_state.player_faction) continue;

                const ux = world_x - unit.x;
                const uy = world_y - unit.y;
                const dist_sq = ux * ux + uy * uy;
                const radius = @max(unit.size * 0.65, 16.0);
                if (dist_sq < radius * radius) {
                    if (window.mouse_left_double_clicked) {
                        // Double-click: select all friendly units of the same type currently visible in viewport
                        if (!shift) {
                            state.clearMultiSelection();
                            state.game_state.clearSelection();
                        }
                        const target_type = unit.unit_type;
                        for (state.game_state.unit_manager.getUnits(), 0..) |*other_unit, j| {
                            if (!other_unit.is_alive or other_unit.faction != state.game_state.player_faction) continue;
                            if (other_unit.unit_type != target_type) continue;
                            const sx2 = state.worldToScreenX(other_unit.x);
                            const sy2 = state.worldToScreenY(other_unit.y);
                            if (sx2 >= 0 and sx2 <= state.viewport_w and sy2 >= 40 and sy2 <= hud_top) {
                                state.addToSelection(j);
                            }
                        }
                    } else {
                        // Direct click on a unit - select just this one (unless shift)
                        if (!shift) {
                            state.clearMultiSelection();
                            state.game_state.clearSelection();
                        }
                        state.addToSelection(i);
                    }
                    clicked_on_unit = true;
                    playAudioCue(.UnitSelect, state.game_state.player_faction);
                    break;
                }
            }

            if (!clicked_on_unit) {
                // Check buildings
                var clicked_on_building = false;
                for (state.game_state.building_manager.getBuildings(), 0..) |building, i| {
                    if (building.faction != state.game_state.player_faction or building.health <= 0) continue;
                    if (world_x >= building.x and world_x < building.x + building.width and
                        world_y >= building.y and world_y < building.y + building.height)
                    {
                        state.clearMultiSelection();
                        state.game_state.clearSelection();
                        state.game_state.selectBuilding(i);
                        clicked_on_building = true;
                        break;
                    }
                }

                if (!clicked_on_building) {
                    // Start drag selection (stored in world coords so panning mid-drag still works)
                    state.selection_start_x = world_x;
                    state.selection_start_y = world_y;
                    state.is_selecting = true;
                    if (!shift) {
                        state.clearMultiSelection();
                        state.game_state.clearSelection();
                    }
                }
            }
        } else if (mouse_y >= hud_top) {
            // Check build buttons
            if (state.game_state.selected_building_index) |bld_idx| {
                if (state.game_state.building_manager.getBuilding(bld_idx)) |building| {
                    handleBuildButtonClick(state, building, bld_idx, mouse_x);
                }
            }
        }
    }

    // Drag selection - end
    if (!left_down and state.is_selecting) {
        state.is_selecting = false;
        // Select units in the world-space rectangle
        state.selectUnitsInRect(state.selection_start_x, state.selection_start_y, world_x, world_y);
    }

    // Unit commands & building rally point on right click
    if (right_clicked and mouse_y > 40 and mouse_y < hud_top and !in_minimap) {
        state.attack_move_mode = false;
        if (state.selected_unit_count > 0) {
            // Check if right-clicking an enemy unit (focus fire!)
            var target_enemy_unit: ?usize = null;
            for (state.game_state.unit_manager.getUnits(), 0..) |*u, i| {
                if (!u.is_alive or u.faction == state.game_state.player_faction) continue;
                if (state.fog_enabled and !state.fog_of_war.isVisible(u.x, u.y)) continue;
                const dx = world_x - u.x;
                const dy = world_y - u.y;
                const r = @max(u.size * 0.7, 18.0);
                if (dx * dx + dy * dy <= r * r) {
                    target_enemy_unit = i;
                    break;
                }
            }
            if (target_enemy_unit) |enemy_idx| {
                state.focusFireUnit(enemy_idx);
            } else {
                // Check if right-clicking an enemy building (focus fire building!)
                var target_enemy_bld: ?usize = null;
                for (state.game_state.building_manager.getBuildings(), 0..) |*bld, b_idx| {
                    if (!bld.is_alive or bld.faction == state.game_state.player_faction) continue;
                    if (world_x >= bld.x and world_x <= bld.x + bld.width and
                        world_y >= bld.y and world_y <= bld.y + bld.height)
                    {
                        target_enemy_bld = b_idx;
                        break;
                    }
                }
                if (target_enemy_bld) |b_idx| {
                    state.focusFireBuilding(b_idx);
                } else {
                    // Check if right-clicking a supply pile with workers selected
                    var clicked_pile: ?usize = null;
                    for (state.supply_manager.piles[0..state.supply_manager.count], 0..) |pile, p_idx| {
                        if (pile.is_depleted) continue;
                        const pdx = world_x - pile.x;
                        const pdy = world_y - pile.y;
                        if (pdx * pdx + pdy * pdy <= 38.0 * 38.0) {
                            clicked_pile = p_idx;
                            break;
                        }
                    }

                    if (clicked_pile) |p_idx| {
                        var assigned_worker = false;
                        for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
                            if (state.game_state.unit_manager.getUnit(u_idx)) |u| {
                                if (u.is_alive and u.unit_type == .Worker) {
                                    if (state.worker_manager.getWorkerData(u_idx)) |wd| {
                                        wd.target_pile = p_idx;
                                        wd.state = .MovingToSupply;
                                        assigned_worker = true;
                                    }
                                }
                            }
                        }
                        if (assigned_worker) {
                            const pile = state.supply_manager.piles[p_idx];
                            state.addOrderMarker(pile.x, pile.y, false);
                        } else {
                            state.commandSelectedUnits(world_x, world_y, shift);
                        }
                    } else {
                        // Manual move cancels worker auto-harvest loop until they finish moving
                        for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
                            if (state.worker_manager.getWorkerData(u_idx)) |wd| {
                                wd.state = .Idle;
                            }
                        }
                        // Normal move or Shift+Right-Click attack-move
                        state.commandSelectedUnits(world_x, world_y, shift);
                    }
                }
            }
        } else if (state.game_state.selected_building_index) |bld_idx| {
            // Set rally point for selected production building!
            if (state.game_state.building_manager.getBuilding(bld_idx)) |bld| {
                if (bld.is_alive and (bld.building_type == .Barracks or bld.building_type == .WarFactory or bld.building_type == .CommandCenter)) {
                    bld.setRallyPoint(world_x, world_y);
                    state.addOrderMarker(world_x, world_y, false);
                }
            }
        }
    }
}

fn getWarFactoryRoster(faction: game.Faction) [4]game.UnitType {
    return switch (faction) {
        .USA => .{ .Humvee, .Crusader, .Paladin, .Comanche },
        .China => .{ .Battlemaster, .QuadCannon, .Overlord, .Worker },
        .GLA => .{ .Technical, .Scorpion, .QuadCannon, .Worker },
    };
}

fn triggerBuildSlot(state: *MainState, building: *game.Building, bld_idx: usize, btn_i: usize) void {
    if (building.building_type == .Barracks) {
        if (btn_i == 0) {
            _ = state.game_state.queueProduction(.Infantry, bld_idx);
        } else if (btn_i == 1) {
            _ = state.game_state.queueProduction(.Worker, bld_idx);
        }
    } else if (building.building_type == .WarFactory) {
        const roster = getWarFactoryRoster(state.game_state.player_faction);
        if (btn_i < roster.len) {
            _ = state.game_state.queueProduction(roster[btn_i], bld_idx);
        }
    } else if (building.building_type == .CommandCenter) {
        const building_types = [_]game.BuildingType{ .PowerPlant, .Barracks, .WarFactory, .SupplyCenter, .DefenseTurret };
        if (btn_i < building_types.len) {
            const btype = building_types[btn_i];
            const cost = game.types.getBuildingStats(btype).cost;
            if (state.game_state.player_money >= cost) {
                state.game_state.player_money -= cost;
                state.construction_manager.startPlacement(btype, state.game_state.player_faction);
            }
        } else if (btn_i == 5) {
            _ = state.game_state.queueProduction(.Worker, bld_idx);
        }
    }
}

fn handleBuildButtonClick(state: *MainState, building: *game.Building, bld_idx: usize, mouse_x: f32) void {
    const btn_width: f32 = 64;
    const btn_spacing: f32 = 70;

    for (0..6) |btn_i| {
        const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * btn_spacing;
        if (mouse_x >= btn_x and mouse_x < btn_x + btn_width) {
            triggerBuildSlot(state, building, bld_idx, btn_i);
            break;
        }
    }
}

// =============================================================================
// Game Update
// =============================================================================

fn updateGame(state: *MainState, dt: f32) void {
    // Update all units
    for (state.game_state.unit_manager.getUnits()) |*unit| {
        unit.update(dt);
    }

    // Soft separation so units don't overlap into a single dot
    state.game_state.unit_manager.resolveSeparation(dt);

    // Prune dead units from current selection cleanly
    var write: usize = 0;
    for (0..state.selected_unit_count) |read| {
        const idx = state.selected_units[read];
        if (state.game_state.unit_manager.getUnitConst(idx)) |u| {
            if (u.is_alive) {
                state.selected_units[write] = idx;
                write += 1;
            }
        }
    }
    state.selected_unit_count = write;
    if (state.selected_unit_count == 0) {
        state.game_state.selected_unit_index = null;
    } else {
        state.game_state.selected_unit_index = state.selected_units[0];
    }

    // Combat system (units vs units, units vs buildings, defense turrets, projectiles)
    processCombat(state, dt);

    // Update production (player) & auto-register spawned workers!
    if (state.game_state.updateProduction(dt)) |spawned| {
        if (spawned.unit_type == .Worker) {
            _ = state.worker_manager.registerWorker(spawned.unit_idx);
        }
        playAudioCue(.UnitReady, state.game_state.player_faction);
    }

    // Update AI production queues & AI controllers
    updateAIProduction(state, dt);
    for (0..2) |i| {
        state.ai_enemies[i].update(
            dt,
            &state.game_state.unit_manager,
            &state.game_state.building_manager,
            &state.ai_production[i],
            &state.ai_money[i],
        );
    }

    // Update fog of war
    updateFogOfWar(state);

    // Update workers (resource gathering)
    updateWorkers(state, dt);

    // Update construction
    updateConstruction(state, dt);

    // Update victory conditions
    state.victory_checker.update(dt, &state.game_state.building_manager, &state.game_state.unit_manager, state.game_state.player_faction);

    // Update visual effects
    updateExplosions(state, dt);
    updateMuzzleFlashes(state, dt);
    updateOrderMarkers(state, dt);

    state.frame_count += 1;
}

fn updateAIProduction(state: *MainState, dt: f32) void {
    for (0..2) |i| {
        if (state.ai_production[i].update(dt)) |completed| {
            if (state.game_state.building_manager.getBuilding(completed.building_idx)) |building| {
                if (building.is_alive) {
                    const spawn = building.getSpawnPoint();
                    if (state.game_state.unit_manager.addUnit(game.Unit.create(spawn.x, spawn.y, state.ai_enemies[i].faction, completed.unit_type))) |u_idx| {
                        if (completed.unit_type == .Worker) {
                            _ = state.worker_manager.registerWorker(u_idx);
                        }
                    }
                }
            }
        }
    }
}

fn updateFogOfWar(state: *MainState) void {
    if (!state.fog_enabled) return;

    // Reset visibility to explored state
    state.fog_of_war.resetVisibility();

    // Reveal areas around player units using per-unit vision range
    for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count]) |unit| {
        if (unit.faction == state.game_state.player_faction and unit.is_alive) {
            state.fog_of_war.revealArea(unit.x, unit.y, unit.vision_range);
        }
    }

    // Reveal areas around alive player buildings
    for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count]) |building| {
        if (building.is_alive and building.faction == state.game_state.player_faction) {
            const stats = game.types.getBuildingStats(building.building_type);
            state.fog_of_war.revealArea(building.centerX(), building.centerY(), stats.vision);
        }
    }
}

fn findDropoffBuilding(state: *const MainState, faction: game.Faction, x: f32, y: f32) ?usize {
    var best_supply: ?usize = null;
    var best_supply_dist: f32 = 1e9;
    var best_cc: ?usize = null;
    var best_cc_dist: f32 = 1e9;

    for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count], 0..) |b, idx| {
        if (!b.is_alive or b.faction != faction) continue;
        const dx = b.centerX() - x;
        const dy = b.centerY() - y;
        const d = dx * dx + dy * dy;
        if (b.building_type == .SupplyCenter and d < best_supply_dist) {
            best_supply_dist = d;
            best_supply = idx;
        } else if (b.building_type == .CommandCenter and d < best_cc_dist) {
            best_cc_dist = d;
            best_cc = idx;
        }
    }
    return best_supply orelse best_cc;
}

fn updateWorkers(state: *MainState, dt: f32) void {
    const harvest_distance: f32 = 46.0;
    const dropoff_distance: f32 = 72.0;

    for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count], 0..) |*unit, unit_idx| {
        if (!unit.is_alive) continue;
        if (unit.unit_type != .Worker) continue;

        if (state.worker_manager.getWorkerData(unit_idx)) |worker| {
            switch (worker.state) {
                .Idle => {
                    // Only auto-start harvesting when worker isn't actively executing a manual move
                    if (!unit.isIdle()) continue;
                    if (state.supply_manager.findNearest(unit.x, unit.y)) |pile_idx| {
                        if (findDropoffBuilding(state, unit.faction, unit.x, unit.y)) |bld_idx| {
                            worker.target_pile = pile_idx;
                            worker.target_building = bld_idx;
                            worker.state = .MovingToSupply;
                        }
                    }
                },
                .MovingToSupply => {
                    if (worker.target_pile) |pile_idx| {
                        if (state.supply_manager.getPile(pile_idx)) |pile| {
                            if (pile.is_depleted) {
                                worker.reset();
                                continue;
                            }
                            const dx = pile.x - unit.x;
                            const dy = pile.y - unit.y;
                            const dist = @sqrt(dx * dx + dy * dy);

                            if (dist < harvest_distance) {
                                worker.state = .Harvesting;
                                worker.harvest_timer = worker.harvest_time;
                            } else {
                                unit.moveTo(pile.x, pile.y);
                            }
                        } else {
                            worker.reset();
                        }
                    } else {
                        worker.reset();
                    }
                },
                .Harvesting => {
                    worker.harvest_timer -= dt;
                    if (worker.harvest_timer <= 0) {
                        if (worker.target_pile) |pile_idx| {
                            if (state.supply_manager.getPile(pile_idx)) |pile| {
                                const harvested = pile.harvest(worker.max_carry);
                                worker.carried_resources = harvested;
                                if (worker.target_building == null) {
                                    worker.target_building = findDropoffBuilding(state, unit.faction, unit.x, unit.y);
                                }
                                if (harvested > 0 and worker.target_building != null) {
                                    worker.state = .ReturningToBase;
                                } else {
                                    worker.reset();
                                }
                            } else {
                                worker.reset();
                            }
                        } else {
                            worker.reset();
                        }
                    }
                },
                .ReturningToBase => {
                    // Ensure dropoff building is still alive
                    if (worker.target_building) |bld_idx| {
                        if (state.game_state.building_manager.getBuilding(bld_idx)) |b| {
                            if (!b.is_alive) {
                                worker.target_building = findDropoffBuilding(state, unit.faction, unit.x, unit.y);
                            }
                        }
                    }

                    if (worker.target_building) |bld_idx| {
                        if (state.game_state.building_manager.getBuilding(bld_idx)) |building| {
                            const center_x = building.centerX();
                            const center_y = building.centerY();
                            const dx = center_x - unit.x;
                            const dy = center_y - unit.y;
                            const dist = @sqrt(dx * dx + dy * dy);

                            if (dist < dropoff_distance) {
                                if (unit.faction == state.game_state.player_faction) {
                                    state.game_state.player_money += worker.carried_resources;
                                } else {
                                    for (0..2) |ai_i| {
                                        if (state.ai_enemies[ai_i].faction == unit.faction) {
                                            state.ai_money[ai_i] += worker.carried_resources;
                                            break;
                                        }
                                    }
                                }
                                worker.carried_resources = 0;

                                if (worker.target_pile) |pile_idx| {
                                    if (state.supply_manager.getPile(pile_idx)) |pile| {
                                        if (!pile.is_depleted) {
                                            worker.state = .MovingToSupply;
                                        } else if (state.supply_manager.findNearest(unit.x, unit.y)) |new_pile| {
                                            worker.target_pile = new_pile;
                                            worker.state = .MovingToSupply;
                                        } else {
                                            worker.reset();
                                        }
                                    } else {
                                        worker.reset();
                                    }
                                } else {
                                    worker.reset();
                                }
                            } else {
                                unit.moveTo(center_x, center_y);
                            }
                        } else {
                            worker.reset();
                        }
                    } else {
                        worker.reset();
                    }
                },
                .Building => {},
            }
        }
    }
}

fn updateConstruction(state: *MainState, dt: f32) void {
    // Nearby friendly workers boost construction speed up to 2.2x!
    var speed_mults: [game.MAX_CONSTRUCTION_SITES]f32 = @splat(1.0);
    for (state.construction_manager.sites[0..state.construction_manager.count], 0..) |site, s_idx| {
        if (!site.is_active) continue;
        var boost: f32 = 1.0;
        for (state.game_state.unit_manager.getUnits()) |u| {
            if (!u.is_alive or u.unit_type != .Worker or u.faction != site.faction) continue;
            const d = u.distanceToPoint(site.centerX(), site.centerY());
            if (d < 130.0) {
                boost = @min(2.2, boost + 0.6);
            }
        }
        speed_mults[s_idx] = boost;
    }

    // Update construction sites
    if (state.construction_manager.updateWithBoost(dt, speed_mults[0..state.construction_manager.count])) |completed_idx| {
        if (state.construction_manager.getSite(completed_idx)) |site| {
            _ = state.game_state.building_manager.addBuilding(
                game.Building.create(site.x, site.y, site.building_type, site.faction),
            );
            if (site.faction == state.game_state.player_faction) {
                playAudioCue(.ConstructionComplete, site.faction);
            }
        }
        state.construction_manager.removeSite(completed_idx);
    }

    // Active building repairs
    for (state.game_state.building_manager.getBuildings()) |*b| {
        if (!b.is_alive or !b.is_repairing) continue;
        if (b.health >= b.max_health) {
            b.health = b.max_health;
            b.is_repairing = false;
            continue;
        }
        if (b.faction == state.game_state.player_faction) {
            const repair_hp = 45.0 * dt;
            const repair_cost: i32 = @max(1, @as(i32, @intFromFloat(repair_hp * 0.35)));
            if (state.game_state.player_money >= repair_cost) {
                state.game_state.player_money -= repair_cost;
                b.health = @min(b.max_health, b.health + repair_hp);
            } else {
                b.is_repairing = false;
            }
        }
    }

    // Update placement position in world coordinates with full validation
    if (state.construction_manager.isPlacing()) {
        const fow_ptr: ?*const game.FogOfWar = if (state.fog_enabled) &state.fog_of_war else null;
        state.construction_manager.updatePlacementPosition(
            state.screenToWorldX(state.current_mouse_x),
            state.screenToWorldY(state.current_mouse_y),
            &state.game_state.building_manager,
            &state.supply_manager,
            fow_ptr,
        );
    }
}

fn processCombat(state: *MainState, dt: f32) void {
    state.combat_system.step(
        &state.game_state.unit_manager,
        &state.game_state.building_manager,
        dt,
        state.game_state.player_faction,
    );

    // Handle combat events (visual FX + audio cues + cleanup for destroyed buildings)
    for (state.combat_system.events[0..state.combat_system.event_count]) |ev| {
        const visible = !state.fog_enabled or ev.faction == state.game_state.player_faction or state.fog_of_war.isVisible(ev.x, ev.y);
        switch (ev.kind) {
            .WeaponFired => {
                state.addMuzzleFlash(ev.x, ev.y);
                if (visible) playAudioCue(.WeaponFire, state.game_state.player_faction);
            },
            .UnitHit => state.addExplosion(ev.x, ev.y, 10.0),
            .UnitDestroyed => {
                state.addExplosion(ev.x, ev.y, ev.radius);
                if (visible) playAudioCue(.Explosion, state.game_state.player_faction);
                if (ev.faction == state.game_state.player_faction) {
                    playAudioCue(.UnitLost, state.game_state.player_faction);
                }
            },
            .BuildingDestroyed => {
                state.addExplosion(ev.x, ev.y, ev.radius);
                if (visible) playAudioCue(.BuildingDestroyed, state.game_state.player_faction);
                if (ev.faction == state.game_state.player_faction) {
                    playAudioCue(.BuildingLost, state.game_state.player_faction);
                }
                if (state.game_state.selected_building_index) |sel_idx| {
                    if (state.game_state.building_manager.getBuildingConst(sel_idx)) |b| {
                        if (!b.is_alive) {
                            state.game_state.selected_building_index = null;
                        }
                    }
                }
            },
            .UnitPromoted => {
                state.addExplosion(ev.x, ev.y, 20.0);
                if (ev.faction == state.game_state.player_faction) {
                    playAudioCue(.UnitPromoted, state.game_state.player_faction);
                }
            },
            .BaseUnderAttack => {
                playAudioCue(.BaseUnderAttack, state.game_state.player_faction);
            },
        }
    }

    // Cancel queued items from destroyed buildings
    for (state.game_state.building_manager.getBuildings(), 0..) |b, b_idx| {
        if (!b.is_alive) {
            _ = state.game_state.production_queue.cancelForBuilding(b_idx);
            _ = state.ai_production[0].cancelForBuilding(b_idx);
            _ = state.ai_production[1].cancelForBuilding(b_idx);
        }
    }
}

fn updateOrderMarkers(state: *MainState, dt: f32) void {
    var idx: usize = 0;
    while (idx < state.order_marker_count) {
        var m = &state.order_markers[idx];
        if (m.is_active) {
            m.lifetime -= dt;
            if (m.lifetime <= 0) {
                m.is_active = false;
                if (idx < state.order_marker_count - 1) {
                    state.order_markers[idx] = state.order_markers[state.order_marker_count - 1];
                }
                state.order_marker_count -= 1;
                continue;
            }
        }
        idx += 1;
    }
}

fn updateExplosions(state: *MainState, dt: f32) void {
    var idx: usize = 0;
    while (idx < state.explosion_count) {
        var exp = &state.explosions[idx];
        if (exp.is_active) {
            exp.lifetime -= dt;
            const progress = 1.0 - (exp.lifetime / exp.max_lifetime);
            exp.radius = exp.max_radius * progress;

            if (exp.lifetime <= 0) {
                exp.is_active = false;
                if (idx < state.explosion_count - 1) {
                    state.explosions[idx] = state.explosions[state.explosion_count - 1];
                }
                state.explosion_count -= 1;
                continue;
            }
        }
        idx += 1;
    }
}

fn updateMuzzleFlashes(state: *MainState, dt: f32) void {
    var idx: usize = 0;
    while (idx < state.muzzle_flash_count) {
        var flash = &state.muzzle_flashes[idx];
        if (flash.is_active) {
            flash.lifetime -= dt;
            if (flash.lifetime <= 0) {
                flash.is_active = false;
                if (idx < state.muzzle_flash_count - 1) {
                    state.muzzle_flashes[idx] = state.muzzle_flashes[state.muzzle_flash_count - 1];
                }
                state.muzzle_flash_count -= 1;
                continue;
            }
        }
        idx += 1;
    }
}

// =============================================================================
// Rendering
// =============================================================================

fn drawDigit(renderer: *SpriteRenderer, ctx: *RenderContext, x: f32, y: f32, digit: u8, r: f32, g: f32, b: f32) void {
    const w_d: f32 = 8;
    const h: f32 = 14;
    const t: f32 = 2;

    const patterns = [10][7]bool{
        .{ true, true, true, true, true, true, false },
        .{ false, true, true, false, false, false, false },
        .{ true, true, false, true, true, false, true },
        .{ true, true, true, true, false, false, true },
        .{ false, true, true, false, false, true, true },
        .{ true, false, true, true, false, true, true },
        .{ true, false, true, true, true, true, true },
        .{ true, true, true, false, false, false, false },
        .{ true, true, true, true, true, true, true },
        .{ true, true, true, true, false, true, true },
    };

    const d = if (digit < 10) digit else 0;
    const p = patterns[d];

    if (p[0]) sprite_renderer_draw_rect(renderer, ctx, x, y, w_d, t, r, g, b, 1.0);
    if (p[1]) sprite_renderer_draw_rect(renderer, ctx, x + w_d - t, y, t, h / 2, r, g, b, 1.0);
    if (p[2]) sprite_renderer_draw_rect(renderer, ctx, x + w_d - t, y + h / 2, t, h / 2, r, g, b, 1.0);
    if (p[3]) sprite_renderer_draw_rect(renderer, ctx, x, y + h - t, w_d, t, r, g, b, 1.0);
    if (p[4]) sprite_renderer_draw_rect(renderer, ctx, x, y + h / 2, t, h / 2, r, g, b, 1.0);
    if (p[5]) sprite_renderer_draw_rect(renderer, ctx, x, y, t, h / 2, r, g, b, 1.0);
    if (p[6]) sprite_renderer_draw_rect(renderer, ctx, x, y + h / 2 - t / 2, w_d, t, r, g, b, 1.0);
}

fn drawNumber(renderer: *SpriteRenderer, ctx: *RenderContext, x: f32, y: f32, value: i32, r: f32, g: f32, b: f32) void {
    const digit_spacing: f32 = 10;
    const num: u32 = if (value >= 0) @intCast(value) else @intCast(-value);

    var digit_count: u32 = 0;
    var temp = num;
    while (temp > 0) : (temp /= 10) {
        digit_count += 1;
    }
    if (digit_count == 0) digit_count = 1;

    var pos_x = x + @as(f32, @floatFromInt(digit_count - 1)) * digit_spacing;
    var n = num;
    for (0..digit_count) |_| {
        const digit: u8 = @intCast(n % 10);
        drawDigit(renderer, ctx, pos_x, y, digit, r, g, b);
        n /= 10;
        pos_x -= digit_spacing;
    }
}

fn getFactionColors(faction: game.Faction) struct { r: f32, g: f32, b: f32 } {
    return switch (faction) {
        .USA => .{ .r = 0.2, .g = 0.4, .b = 0.8 },
        .China => .{ .r = 0.8, .g = 0.2, .b = 0.2 },
        .GLA => .{ .r = 0.7, .g = 0.5, .b = 0.2 },
    };
}

fn renderGame(renderer: *SpriteRenderer, state: *const MainState) void {
    var ctx = sprite_renderer_begin_frame(renderer);
    if (ctx.render_encoder == null) return;

    // Terrain
    renderTerrain(renderer, &ctx, state);

    // Supply piles
    renderSupplyPiles(renderer, &ctx, state);

    // Construction sites
    renderConstructionSites(renderer, &ctx, state);

    // Buildings (with fog check)
    renderBuildings(renderer, &ctx, state);

    // Units (with fog check)
    renderUnits(renderer, &ctx, state);

    // Selection box (if dragging)
    renderSelectionBox(renderer, &ctx, state);

    // Fog of War overlay
    renderFogOfWar(renderer, &ctx, state);

    // Effects
    renderEffects(renderer, &ctx, state);

    // Building placement ghost (render on top)
    renderPlacementGhost(renderer, &ctx, state);

    // UI
    renderUI(renderer, &ctx, state);

    // Game over overlay (render last, on top of everything)
    renderGameOverOverlay(renderer, &ctx, state);

    sprite_renderer_end_frame(renderer, &ctx);
}

fn renderFogOfWar(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    if (!state.fog_enabled) return;

    const tile_size = game.FOG_TILE_SIZE;
    const cam_x = state.game_state.camera_x;
    const cam_y = state.game_state.camera_y;

    // Cull to visible viewport tiles for blazing speed
    const start_tx: usize = if (cam_x > 0) @intFromFloat(@floor(cam_x / tile_size)) else 0;
    const end_tx: usize = @min(game.FOG_MAP_WIDTH, @as(usize, @intFromFloat(@ceil((cam_x + state.viewport_w) / tile_size))) + 1);
    const start_ty: usize = if (cam_y > 0) @intFromFloat(@floor(cam_y / tile_size)) else 0;
    const end_ty: usize = @min(game.FOG_MAP_HEIGHT, @as(usize, @intFromFloat(@ceil((cam_y + state.viewport_h) / tile_size))) + 1);

    for (start_ty..end_ty) |ty| {
        for (start_tx..end_tx) |tx| {
            const fog_state = state.fog_of_war.getState(tx, ty);
            const px = @as(f32, @floatFromInt(tx)) * tile_size - cam_x;
            const py = @as(f32, @floatFromInt(ty)) * tile_size - cam_y;

            switch (fog_state) {
                .Unexplored => {
                    sprite_renderer_draw_rect(renderer, ctx, px, py, tile_size, tile_size, 0.02, 0.02, 0.03, 0.96);
                },
                .Explored => {
                    sprite_renderer_draw_rect(renderer, ctx, px, py, tile_size, tile_size, 0.0, 0.0, 0.02, 0.55);
                },
                .Visible => {},
            }
        }
    }
}

fn renderSelectionBox(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    if (!state.is_selecting) return;

    const x1 = state.worldToScreenX(state.selection_start_x);
    const y1 = state.worldToScreenY(state.selection_start_y);
    const x2 = state.current_mouse_x;
    const y2 = state.current_mouse_y;

    const min_x = @min(x1, x2);
    const max_x = @max(x1, x2);
    const min_y = @min(y1, y2);
    const max_y = @max(y1, y2);
    const box_w = max_x - min_x;
    const box_h = max_y - min_y;

    const line_thickness: f32 = 2;
    sprite_renderer_draw_rect(renderer, ctx, min_x, min_y, box_w, line_thickness, 0.1, 1.0, 0.2, 0.9);
    sprite_renderer_draw_rect(renderer, ctx, min_x, max_y - line_thickness, box_w, line_thickness, 0.1, 1.0, 0.2, 0.9);
    sprite_renderer_draw_rect(renderer, ctx, min_x, min_y, line_thickness, box_h, 0.1, 1.0, 0.2, 0.9);
    sprite_renderer_draw_rect(renderer, ctx, max_x - line_thickness, min_y, line_thickness, box_h, 0.1, 1.0, 0.2, 0.9);
    sprite_renderer_draw_rect(renderer, ctx, min_x, min_y, box_w, box_h, 0.1, 1.0, 0.2, 0.14);
}

fn renderTerrain(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const cam_x = state.game_state.camera_x;
    const cam_y = state.game_state.camera_y;

    // Out-of-bounds background
    sprite_renderer_draw_rect(renderer, ctx, 0, 0, state.viewport_w, state.viewport_h, 0.12, 0.11, 0.09, 1.0);

    // Desert battlefield base
    const map_sx = -cam_x;
    const map_sy = -cam_y;
    sprite_renderer_draw_rect(renderer, ctx, map_sx, map_sy, game.WORLD_WIDTH, game.WORLD_HEIGHT, 0.62, 0.54, 0.36, 1.0);

    // Deterministic textured desert/scrub tiles (viewport-culled)
    const tile_size: f32 = 64;
    const total_cols: u32 = @intFromFloat(@ceil(game.WORLD_WIDTH / tile_size));
    const total_rows: u32 = @intFromFloat(@ceil(game.WORLD_HEIGHT / tile_size));
    const start_col: u32 = if (cam_x > 0) @intFromFloat(@floor(cam_x / tile_size)) else 0;
    const end_col: u32 = @min(total_cols, @as(u32, @intFromFloat(@ceil((cam_x + state.viewport_w) / tile_size))) + 1);
    const start_row: u32 = if (cam_y > 0) @intFromFloat(@floor(cam_y / tile_size)) else 0;
    const end_row: u32 = @min(total_rows, @as(u32, @intFromFloat(@ceil((cam_y + state.viewport_h) / tile_size))) + 1);

    var row: u32 = start_row;
    while (row < end_row) : (row += 1) {
        var col: u32 = start_col;
        while (col < end_col) : (col += 1) {
            const wx = @as(f32, @floatFromInt(col)) * tile_size;
            const wy = @as(f32, @floatFromInt(row)) * tile_size;
            const tw = @min(tile_size, game.WORLD_WIDTH - wx);
            const th = @min(tile_size, game.WORLD_HEIGHT - wy);
            const sx = wx - cam_x;
            const sy = wy - cam_y;

            // Deterministic hash for organic desert variation
            const h = (col *% 73856093) ^ (row *% 19349663);
            const shade = @as(f32, @floatFromInt(h & 31)) / 31.0;
            const is_scrub = ((h >> 5) & 7) == 0;
            const r = if (is_scrub) 0.44 + shade * 0.08 else 0.58 + shade * 0.09;
            const g = if (is_scrub) 0.50 + shade * 0.07 else 0.50 + shade * 0.08;
            const b = if (is_scrub) 0.30 + shade * 0.05 else 0.33 + shade * 0.06;
            sprite_renderer_draw_rect(renderer, ctx, sx, sy, tw, th, r, g, b, 1.0);
        }
    }

    // Tactical desert highways connecting the 3 bases through the center crossroads
    sprite_renderer_draw_line(renderer, ctx, 240 - cam_x, 240 - cam_y, 960 - cam_x, 680 - cam_y, 34.0, 0.34, 0.33, 0.31, 0.85);
    sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1580 - cam_x, 1020 - cam_y, 34.0, 0.34, 0.33, 0.31, 0.85);
    sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1560 - cam_x, 220 - cam_y, 30.0, 0.36, 0.34, 0.31, 0.80);
    // Dashed center stripes
    sprite_renderer_draw_line(renderer, ctx, 240 - cam_x, 240 - cam_y, 960 - cam_x, 680 - cam_y, 2.0, 0.72, 0.66, 0.38, 0.45);
    sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1580 - cam_x, 1020 - cam_y, 2.0, 0.72, 0.66, 0.38, 0.45);
    sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1560 - cam_x, 220 - cam_y, 2.0, 0.72, 0.66, 0.38, 0.45);

    // Concrete base aprons
    sprite_renderer_draw_rect(renderer, ctx, 90 - cam_x, 110 - cam_y, 380, 290, 0.45, 0.44, 0.41, 0.55);
    sprite_renderer_draw_rect(renderer, ctx, 1410 - cam_x, 860 - cam_y, 380, 290, 0.45, 0.42, 0.39, 0.55);
    sprite_renderer_draw_rect(renderer, ctx, 1440 - cam_x, 110 - cam_y, 320, 270, 0.47, 0.43, 0.36, 0.55);

    // Subtle map border
    sprite_renderer_draw_rect(renderer, ctx, map_sx, map_sy, game.WORLD_WIDTH, 4, 0.85, 0.65, 0.2, 0.7);
    sprite_renderer_draw_rect(renderer, ctx, map_sx, map_sy + game.WORLD_HEIGHT - 4, game.WORLD_WIDTH, 4, 0.85, 0.65, 0.2, 0.7);
    sprite_renderer_draw_rect(renderer, ctx, map_sx, map_sy, 4, game.WORLD_HEIGHT, 0.85, 0.65, 0.2, 0.7);
    sprite_renderer_draw_rect(renderer, ctx, map_sx + game.WORLD_WIDTH - 4, map_sy, 4, game.WORLD_HEIGHT, 0.85, 0.65, 0.2, 0.7);
}

fn renderSupplyPiles(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const pile_size: f32 = 50.0;

    for (state.supply_manager.piles[0..state.supply_manager.count]) |pile| {
        const sx = state.worldToScreenX(pile.x);
        const sy = state.worldToScreenY(pile.y);
        if (sx < -80 or sx > state.viewport_w + 80 or sy < -80 or sy > state.viewport_h + 80) continue;

        const percent = pile.getPercentRemaining();

        // Base platform (always visible)
        sprite_renderer_draw_rect(renderer, ctx, sx - pile_size / 2, sy - pile_size / 2, pile_size, pile_size, 0.4, 0.3, 0.2, 1.0);

        if (!pile.is_depleted) {
            const crate_size = pile_size * 0.7 * percent + pile_size * 0.2;
            const crate_offset = (pile_size - crate_size) / 2;

            sprite_renderer_draw_rect(renderer, ctx, sx - pile_size / 2 + crate_offset, sy - pile_size / 2 + crate_offset, crate_size, crate_size, 0.85, 0.7, 0.3, 1.0);
            sprite_renderer_draw_rect(renderer, ctx, sx - crate_size / 4, sy - crate_size / 2 + 2, crate_size / 2, 3, 0.5, 0.4, 0.2, 1.0);
            sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy - crate_size / 4, 3, crate_size / 2, 0.5, 0.4, 0.2, 1.0);

            const bar_width: f32 = 50.0;
            const bar_height: f32 = 7.0;
            sprite_renderer_draw_rect(renderer, ctx, sx - bar_width / 2, sy - pile_size / 2 - 14, bar_width, bar_height, 0.1, 0.1, 0.1, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, sx - bar_width / 2 + 1, sy - pile_size / 2 - 13, (bar_width - 2) * percent, bar_height - 2, 0.9, 0.8, 0.0, 1.0);
            drawNumber(renderer, ctx, sx - 20, sy - pile_size / 2 - 28, pile.resources, 0.9, 0.8, 0.0);
        } else {
            sprite_renderer_draw_rect(renderer, ctx, sx - 10, sy - 2, 20, 4, 0.5, 0.3, 0.2, 0.5);
            sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy - 10, 4, 20, 0.5, 0.3, 0.2, 0.5);
            sprite_renderer_draw_rect(renderer, ctx, sx - 20, sy - pile_size / 2 - 14, 40, 10, 0.5, 0.2, 0.2, 0.9);
        }
    }
}

fn renderConstructionSites(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    for (state.construction_manager.sites[0..state.construction_manager.count]) |site| {
        if (!site.is_active) continue;

        const stats = game.types.getBuildingStats(site.building_type);
        const w = stats.width;
        const h = stats.height;
        const sx = state.worldToScreenX(site.x);
        const sy = state.worldToScreenY(site.y);

        sprite_renderer_draw_rect(renderer, ctx, sx, sy, w, h, 0.4, 0.3, 0.2, 0.7);
        const built_h = h * site.progress;
        sprite_renderer_draw_rect(renderer, ctx, sx + 2, sy + h - built_h, w - 4, built_h, 0.5, 0.4, 0.3, 0.9);
        sprite_renderer_draw_rect(renderer, ctx, sx + w / 3, sy, 3, h, 0.6, 0.5, 0.3, 0.8);
        sprite_renderer_draw_rect(renderer, ctx, sx + 2 * w / 3, sy, 3, h, 0.6, 0.5, 0.3, 0.8);

        sprite_renderer_draw_rect(renderer, ctx, sx, sy - 12, w, 8, 0.2, 0.2, 0.2, 0.9);
        sprite_renderer_draw_rect(renderer, ctx, sx + 1, sy - 11, (w - 2) * site.progress, 6, 0.3, 0.7, 0.3, 1.0);
    }
}

fn renderPlacementGhost(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    if (!state.construction_manager.isPlacing()) return;

    if (state.construction_manager.getPlacement()) |placement| {
        const stats = game.types.getBuildingStats(placement.building_type);
        const w = stats.width;
        const h = stats.height;
        const sx = state.worldToScreenX(placement.x);
        const sy = state.worldToScreenY(placement.y);

        const r: f32 = if (placement.is_valid) 0.0 else 0.8;
        const g: f32 = if (placement.is_valid) 0.7 else 0.2;
        const b: f32 = if (placement.is_valid) 0.0 else 0.2;
        const a: f32 = 0.45;

        sprite_renderer_draw_rect(renderer, ctx, sx - w / 2, sy - h / 2, w, h, r, g, b, a);
        sprite_renderer_draw_rect(renderer, ctx, sx - w / 2, sy - h / 2, w, 2, r, g, b, 0.9);
        sprite_renderer_draw_rect(renderer, ctx, sx - w / 2, sy + h / 2 - 2, w, 2, r, g, b, 0.9);
        sprite_renderer_draw_rect(renderer, ctx, sx - w / 2, sy - h / 2, 2, h, r, g, b, 0.9);
        sprite_renderer_draw_rect(renderer, ctx, sx + w / 2 - 2, sy - h / 2, 2, h, r, g, b, 0.9);
    }
}

fn renderBuildings(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count], 0..) |building, i| {
        if (building.health <= 0) continue;
        // Enemy buildings hidden until explored
        if (state.fog_enabled and building.faction != state.game_state.player_faction) {
            if (!state.fog_of_war.isRectExplored(building.x, building.y, building.width, building.height)) continue;
        }

        const sx = state.worldToScreenX(building.x);
        const sy = state.worldToScreenY(building.y);
        if (sx + building.width < -20 or sx > state.viewport_w + 20 or sy + building.height < -20 or sy > state.viewport_h + 20) continue;

        const colors = getFactionColors(building.faction);
        const r = @min(1.0, colors.r + 0.1);
        const g = @min(1.0, colors.g + 0.1);
        const b = @max(0.0, colors.b - 0.1);

        // Ground shadow
        sprite_renderer_draw_rect(renderer, ctx, sx + 5, sy + 5, building.width, building.height, 0.0, 0.0, 0.0, 0.3);

        // Building body
        sprite_renderer_draw_rect(renderer, ctx, sx, sy, building.width, building.height, r, g, b, 1.0);

        // Border
        sprite_renderer_draw_rect(renderer, ctx, sx, sy, building.width, 3, r * 0.6, g * 0.6, b * 0.6, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, sx, sy + building.height - 3, building.width, 3, r * 0.6, g * 0.6, b * 0.6, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, sx, sy, 3, building.height, r * 0.6, g * 0.6, b * 0.6, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, sx + building.width - 3, sy, 3, building.height, r * 0.6, g * 0.6, b * 0.6, 1.0);

        // Building detail by type
        const cx = sx + building.width * 0.5;
        const cy = sy + building.height * 0.5;
        switch (building.building_type) {
            .CommandCenter => {
                // Landing pad + rotating radar dish
                sprite_renderer_draw_rect(renderer, ctx, sx + 10, sy + 10, building.width - 20, building.height - 20, r * 0.85, g * 0.85, b * 0.85, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, cx, cy, 18, 0.25, 0.27, 0.3, 1.0);
                const radar_ang = @as(f32, @floatFromInt(state.frame_count)) * 0.04;
                sprite_renderer_draw_line(renderer, ctx, cx, cy, cx + @cos(radar_ang) * 18, cy + @sin(radar_ang) * 18, 3.5, 0.9, 0.92, 0.95, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, cx, cy, 5, 0.95, 0.8, 0.2, 1.0);
            },
            .PowerPlant => {
                // Twin cooling towers + glowing power core
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.3, cy, 13, 0.28, 0.3, 0.33, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.7, cy, 13, 0.28, 0.3, 0.33, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.3, cy, 7, 0.2, 0.85, 0.95, 0.9);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.7, cy, 7, 0.2, 0.85, 0.95, 0.9);
            },
            .Barracks => {
                // Roof ridge + doorway
                sprite_renderer_draw_rect(renderer, ctx, sx + 10, sy + 12, building.width - 20, building.height - 24, @min(1.0, r * 1.2), @min(1.0, g * 1.2), @min(1.0, b * 1.2), 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx + building.width - 14, cy - 10, 11, 20, 0.12, 0.12, 0.14, 1.0);
            },
            .WarFactory => {
                // Vehicle bay + hazard stripes
                sprite_renderer_draw_rect(renderer, ctx, sx + 10, sy + 10, building.width * 0.55, building.height - 20, 0.24, 0.25, 0.28, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx + building.width * 0.68, sy + 14, building.width * 0.26, building.height - 28, 0.12, 0.12, 0.14, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx + building.width * 0.65, sy + 10, 4, building.height - 20, 0.95, 0.75, 0.1, 1.0);
            },
            .SupplyCenter => {
                // Loading dock + crates
                sprite_renderer_draw_rect(renderer, ctx, sx + 10, sy + 10, building.width - 20, 14, 0.25, 0.25, 0.28, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx + 14, sy + 30, 18, 18, 0.85, 0.7, 0.25, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx + 38, sy + 32, 18, 16, 0.8, 0.65, 0.2, 1.0);
            },
            .DefenseTurret => {
                // Fortified base + rotating weapon turret
                sprite_renderer_draw_filled_circle(renderer, ctx, cx, cy, 17, 0.22, 0.24, 0.26, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, cx, cy, 11, colors.r, colors.g, colors.b, 1.0);
                const barrel_len: f32 = 22.0;
                sprite_renderer_draw_line(
                    renderer,
                    ctx,
                    cx,
                    cy,
                    cx + @cos(building.turret_angle) * barrel_len,
                    cy + @sin(building.turret_angle) * barrel_len,
                    5.0,
                    0.82,
                    0.84,
                    0.88,
                    1.0,
                );
            },
        }

        // Smoke / fire pulse on heavily damaged buildings (< 45% HP)
        if (building.health < building.max_health * 0.45) {
            const pulse: f32 = 0.55 + 0.35 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.18 + building.x);
            sprite_renderer_draw_filled_circle(renderer, ctx, cx - 6, cy - 4, 12, 0.15, 0.14, 0.14, 0.55);
            sprite_renderer_draw_filled_circle(renderer, ctx, cx - 4, cy - 2, 7, 1.0, 0.45, 0.08, pulse);
        }

        // Health bar
        if (state.show_health_bars) {
            const health_pct = building.health / building.max_health;
            const hb_r: f32 = if (health_pct < 0.35) 0.9 else if (health_pct < 0.65) 0.9 else 0.1;
            const hb_g: f32 = if (health_pct < 0.35) 0.1 else if (health_pct < 0.65) 0.75 else 0.9;
            sprite_renderer_draw_rect(renderer, ctx, sx, sy - 10, building.width, 6, 0.1, 0.1, 0.1, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, sx + 1, sy - 9, (building.width - 2) * health_pct, 4, hb_r, hb_g, 0.0, 1.0);
        }

        // Selection highlight & Rally point line
        if (state.game_state.selected_building_index) |sel_idx| {
            if (sel_idx == i) {
                sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy - 2, building.width + 4, 2, 0.1, 1.0, 0.2, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy + building.height, building.width + 4, 2, 0.1, 1.0, 0.2, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy, 2, building.height, 0.1, 1.0, 0.2, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx + building.width, sy, 2, building.height, 0.1, 1.0, 0.2, 1.0);
                if (building.has_rally) {
                    const rx = state.worldToScreenX(building.rally_x);
                    const ry = state.worldToScreenY(building.rally_y);
                    sprite_renderer_draw_line(renderer, ctx, cx, cy, rx, ry, 2.0, 0.2, 0.95, 0.4, 0.7);
                    sprite_renderer_draw_filled_circle(renderer, ctx, rx, ry, 6.0, 0.2, 0.95, 0.4, 0.9);
                    sprite_renderer_draw_rect(renderer, ctx, rx - 1, ry - 18, 2, 18, 0.95, 0.95, 0.95, 0.95);
                    sprite_renderer_draw_rect(renderer, ctx, rx + 1, ry - 18, 10, 7, 0.2, 0.95, 0.3, 0.95);
                }
            }
        }
    }
}

fn renderUnits(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count], 0..) |unit, unit_idx| {
        if (!unit.is_alive) continue;

        if (state.fog_enabled and unit.faction != state.game_state.player_faction) {
            if (!state.fog_of_war.isVisible(unit.x, unit.y)) continue;
        }

        const sx = state.worldToScreenX(unit.x);
        const sy = state.worldToScreenY(unit.y);
        if (sx < -60 or sx > state.viewport_w + 60 or sy < -60 or sy > state.viewport_h + 60) continue;

        const half_size = unit.size / 2;
        const colors = getFactionColors(unit.faction);

        // Selection circle
        if (unit.selected) {
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, unit.size * 0.72, 0.1, 1.0, 0.2, 0.95);
        }

        // Shadow
        sprite_renderer_draw_rect(renderer, ctx, sx - half_size + 3, sy - half_size + 3, unit.size, unit.size, 0.0, 0.0, 0.0, 0.28);

        // Unit body
        sprite_renderer_draw_rect(renderer, ctx, sx - half_size, sy - half_size, unit.size, unit.size, colors.r, colors.g, colors.b, 1.0);

        // Border
        sprite_renderer_draw_rect(renderer, ctx, sx - half_size, sy - half_size, unit.size, 2, colors.r * 0.5, colors.g * 0.5, colors.b * 0.5, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, sx - half_size, sy + half_size - 2, unit.size, 2, colors.r * 0.5, colors.g * 0.5, colors.b * 0.5, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, sx - half_size, sy - half_size, 2, unit.size, colors.r * 0.5, colors.g * 0.5, colors.b * 0.5, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, sx + half_size - 2, sy - half_size, 2, unit.size, colors.r * 0.5, colors.g * 0.5, colors.b * 0.5, 1.0);

        // Unit type detail with directional turret / rifle / rotors
        const cos_a = @cos(unit.angle);
        const sin_a = @sin(unit.angle);
        if (unit.unit_type == .Infantry) {
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy - 2, 5.5, 0.92, 0.78, 0.62, 1.0);
            sprite_renderer_draw_line(renderer, ctx, sx, sy, sx + cos_a * 13.0, sy + sin_a * 13.0, 2.5, 0.18, 0.18, 0.2, 1.0);
        } else if (unit.unit_type == .Worker) {
            sprite_renderer_draw_rect(renderer, ctx, sx - half_size * 0.55, sy - half_size * 0.55, unit.size * 0.55, unit.size * 0.55, 0.95, 0.78, 0.15, 1.0);
            // Bulldozer blade oriented forward
            const bx = sx + cos_a * (half_size * 0.85);
            const by = sy + sin_a * (half_size * 0.85);
            sprite_renderer_draw_line(renderer, ctx, bx - sin_a * 9, by + cos_a * 9, bx + sin_a * 9, by - cos_a * 9, 4.5, 0.78, 0.78, 0.82, 1.0);
            // Golden supply cargo indicator when carrying supplies
            if (state.worker_manager.unit_to_worker[unit_idx]) |w_idx| {
                if (state.worker_manager.worker_data[w_idx].carried_resources > 0) {
                    sprite_renderer_draw_rect(renderer, ctx, sx - 6, sy - 6, 12, 12, 1.0, 0.88, 0.2, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, sx - 4, sy - 4, 8, 8, 0.85, 0.65, 0.1, 1.0);
                }
            }
        } else if (unit.unit_type == .Comanche) {
            // Attack helicopter fuselage + spinning rotor blades
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, half_size * 0.55, colors.r * 0.8, colors.g * 0.8, colors.b * 0.8, 1.0);
            const rotor = @as(f32, @floatFromInt(state.frame_count)) * 0.45;
            const rlen = half_size * 1.15;
            sprite_renderer_draw_line(renderer, ctx, sx - @cos(rotor) * rlen, sy - @sin(rotor) * rlen, sx + @cos(rotor) * rlen, sy + @sin(rotor) * rlen, 2.5, 0.15, 0.15, 0.18, 0.85);
            sprite_renderer_draw_line(renderer, ctx, sx + @sin(rotor) * rlen, sy - @cos(rotor) * rlen, sx - @sin(rotor) * rlen, sy + @cos(rotor) * rlen, 2.5, 0.15, 0.15, 0.18, 0.85);
        } else {
            // Armored vehicle / tank turret + directional barrel
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, half_size * 0.48, colors.r * 0.72, colors.g * 0.72, colors.b * 0.72, 1.0);
            const barrel_len = half_size * 1.15;
            const barrel_w: f32 = if (unit.unit_type == .Overlord or unit.unit_type == .Paladin) 5.0 else 3.5;
            sprite_renderer_draw_line(renderer, ctx, sx, sy, sx + cos_a * barrel_len, sy + sin_a * barrel_len, barrel_w, 0.22, 0.22, 0.25, 1.0);
            if (unit.unit_type == .Overlord) {
                // Twin-barrel Overlord cannon!
                const px_off = -sin_a * 4.5;
                const py_off = cos_a * 4.5;
                sprite_renderer_draw_line(renderer, ctx, sx + px_off, sy + py_off, sx + px_off + cos_a * barrel_len, sy + py_off + sin_a * barrel_len, 3.0, 0.18, 0.18, 0.2, 1.0);
                sprite_renderer_draw_line(renderer, ctx, sx - px_off, sy - py_off, sx - px_off + cos_a * barrel_len, sy - py_off + sin_a * barrel_len, 3.0, 0.18, 0.18, 0.2, 1.0);
            }
        }

        // Veterancy chevrons / stars (gold pips above health bar)
        if (unit.veterancy > 0) {
            var v: u8 = 0;
            while (v < unit.veterancy) : (v += 1) {
                const vx = sx - half_size + @as(f32, @floatFromInt(v)) * 7.0;
                const vy = sy - half_size - 16.0;
                const star_r: f32 = if (unit.veterancy >= 3) 1.0 else 0.95;
                const star_g: f32 = if (unit.veterancy >= 3) 0.3 else 0.82;
                sprite_renderer_draw_rect(renderer, ctx, vx, vy, 5, 5, star_r, star_g, 0.1, 1.0);
            }
        }

        // Health bar
        if (state.show_health_bars) {
            const health_pct = unit.health / unit.max_health;
            const bar_r: f32 = if (health_pct < 0.3) 0.9 else if (health_pct < 0.6) 0.9 else 0.0;
            const bar_g: f32 = if (health_pct < 0.3) 0.0 else if (health_pct < 0.6) 0.7 else 0.9;
            sprite_renderer_draw_rect(renderer, ctx, sx - half_size, sy - half_size - 10, unit.size, 6, 0.1, 0.1, 0.1, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, sx - half_size + 1, sy - half_size - 9, (unit.size - 2) * health_pct, 4, bar_r, bar_g, 0.0, 1.0);
        }
    }
}

fn renderEffects(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    // Order markers (green shrinking ring for move, red pulsing ring for attack)
    for (state.order_markers[0..state.order_marker_count]) |m| {
        if (!m.is_active) continue;
        const sx = state.worldToScreenX(m.x);
        const sy = state.worldToScreenY(m.y);
        const t = m.lifetime / m.max_lifetime;
        const radius = 6.0 + 22.0 * t;
        if (m.is_attack) {
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, radius, 1.0, 0.2, 0.15, t);
        } else {
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, radius, 0.15, 1.0, 0.35, t);
        }
    }

    // Flying projectiles (bullets, tank shells, rockets, lasers!)
    for (state.combat_system.projectiles[0..state.combat_system.projectile_count]) |p| {
        if (!p.is_active) continue;
        if (state.fog_enabled and p.faction != state.game_state.player_faction) {
            if (!state.fog_of_war.isVisible(p.x, p.y)) continue;
        }
        const sx = state.worldToScreenX(p.x);
        const sy = state.worldToScreenY(p.y);
        const psx = state.worldToScreenX(p.prev_x);
        const psy = state.worldToScreenY(p.prev_y);
        switch (p.kind) {
            .Bullet => {
                sprite_renderer_draw_line(renderer, ctx, psx, psy, sx, sy, 2.0, 1.0, 0.92, 0.45, 0.95);
            },
            .Shell => {
                sprite_renderer_draw_line(renderer, ctx, psx, psy, sx, sy, 3.5, 1.0, 0.65, 0.15, 0.9);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 3.5, 1.0, 0.85, 0.3, 1.0);
            },
            .Rocket => {
                sprite_renderer_draw_line(renderer, ctx, psx, psy, sx, sy, 4.0, 0.85, 0.85, 0.85, 0.55);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 4.2, 1.0, 0.4, 0.1, 1.0);
            },
            .Laser => {
                sprite_renderer_draw_line(renderer, ctx, psx, psy, sx, sy, 3.5, 0.2, 0.85, 1.0, 0.95);
                sprite_renderer_draw_line(renderer, ctx, psx, psy, sx, sy, 1.5, 0.9, 1.0, 1.0, 1.0);
            },
        }
    }

    // Explosions
    for (state.explosions[0..state.explosion_count]) |exp| {
        if (exp.is_active) {
            const sx = state.worldToScreenX(exp.x);
            const sy = state.worldToScreenY(exp.y);
            const alpha = exp.lifetime / exp.max_lifetime;
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, exp.radius * 0.65, 1.0, 0.65, 0.1, alpha * 0.75);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, exp.radius * 0.32, 1.0, 0.95, 0.6, alpha * 0.9);
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, exp.radius, 1.0, 0.45, 0.0, alpha);
        }
    }

    // Muzzle flashes
    for (state.muzzle_flashes[0..state.muzzle_flash_count]) |flash| {
        if (flash.is_active) {
            const sx = state.worldToScreenX(flash.x);
            const sy = state.worldToScreenY(flash.y);
            const alpha = flash.lifetime / 0.1;
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 7, 1.0, 0.9, 0.3, alpha);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 3.5, 1.0, 1.0, 0.95, alpha);
        }
    }
}

fn renderGameOverOverlay(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    if (!state.victory_checker.isGameOver()) return;

    const screen_width: f32 = state.viewport_w;
    const screen_height: f32 = state.viewport_h;

    // Semi-transparent dark overlay
    sprite_renderer_draw_rect(renderer, ctx, 0, 0, screen_width, screen_height, 0.0, 0.0, 0.0, 0.7);

    // Center box
    const box_width: f32 = 400;
    const box_height: f32 = 200;
    const box_x = (screen_width - box_width) / 2;
    const box_y = (screen_height - box_height) / 2;

    // Box background
    sprite_renderer_draw_rect(renderer, ctx, box_x, box_y, box_width, box_height, 0.15, 0.15, 0.2, 1.0);

    // Box border
    const border: f32 = 4;
    if (state.victory_checker.isVictory()) {
        // Victory - Gold border
        sprite_renderer_draw_rect(renderer, ctx, box_x - border, box_y - border, box_width + border * 2, border, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x - border, box_y + box_height, box_width + border * 2, border, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x - border, box_y, border, box_height, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width, box_y, border, box_height, 0.9, 0.7, 0.1, 1.0);

        // Victory text as colored bars (simulated text)
        // "VICTORY" - Large golden letters
        const text_y = box_y + 40;
        const letter_w: f32 = 30;
        const letter_h: f32 = 50;
        const gap: f32 = 10;
        var tx: f32 = box_x + (box_width - (letter_w + gap) * 7) / 2;

        // V
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w - 8, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w / 2 - 4, text_y + letter_h - 15, 8, 15, 0.9, 0.7, 0.1, 1.0);
        tx += letter_w + gap;

        // I
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w / 2 - 4, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        tx += letter_w + gap;

        // C
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h - 8, letter_w, 8, 0.9, 0.7, 0.1, 1.0);
        tx += letter_w + gap;

        // T
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w / 2 - 4, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        tx += letter_w + gap;

        // O
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w - 8, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h - 8, letter_w, 8, 0.9, 0.7, 0.1, 1.0);
        tx += letter_w + gap;

        // R
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w - 8, text_y, 8, letter_h / 2, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h / 2 - 4, letter_w, 8, 0.9, 0.7, 0.1, 1.0);
        tx += letter_w + gap;

        // Y
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h / 2, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w - 8, text_y, 8, letter_h / 2, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w / 2 - 4, text_y + letter_h / 2 - 4, 8, letter_h / 2 + 4, 0.9, 0.7, 0.1, 1.0);

        // Trophy icon
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width / 2 - 20, box_y + 110, 40, 30, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width / 2 - 10, box_y + 140, 20, 20, 0.9, 0.7, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width / 2 - 15, box_y + 160, 30, 8, 0.9, 0.7, 0.1, 1.0);
    } else {
        // Defeat - Red border
        sprite_renderer_draw_rect(renderer, ctx, box_x - border, box_y - border, box_width + border * 2, border, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x - border, box_y + box_height, box_width + border * 2, border, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x - border, box_y, border, box_height, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width, box_y, border, box_height, 0.8, 0.1, 0.1, 1.0);

        // Defeat text as colored bars
        const text_y = box_y + 40;
        const letter_w: f32 = 35;
        const letter_h: f32 = 50;
        const gap: f32 = 8;
        var tx: f32 = box_x + (box_width - (letter_w + gap) * 6) / 2;

        // D
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w - 8, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w - 8, text_y + 8, 8, letter_h - 16, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h - 8, letter_w - 8, 8, 0.8, 0.1, 0.1, 1.0);
        tx += letter_w + gap;

        // E
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h / 2 - 4, letter_w - 8, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h - 8, letter_w, 8, 0.8, 0.1, 0.1, 1.0);
        tx += letter_w + gap;

        // F
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h / 2 - 4, letter_w - 8, 8, 0.8, 0.1, 0.1, 1.0);
        tx += letter_w + gap;

        // E
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, 8, letter_h, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h / 2 - 4, letter_w - 8, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h - 8, letter_w, 8, 0.8, 0.1, 0.1, 1.0);
        tx += letter_w + gap;

        // A
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + 8, 8, letter_h - 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w - 8, text_y + 8, 8, letter_h - 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + 8, text_y, letter_w - 16, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y + letter_h / 2 - 4, letter_w, 8, 0.8, 0.1, 0.1, 1.0);
        tx += letter_w + gap;

        // T
        sprite_renderer_draw_rect(renderer, ctx, tx, text_y, letter_w, 8, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tx + letter_w / 2 - 4, text_y, 8, letter_h, 0.8, 0.1, 0.1, 1.0);

        // Skull icon (simplified X)
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width / 2 - 20, box_y + 110, 8, 50, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width / 2 + 12, box_y + 110, 8, 50, 0.8, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, box_x + box_width / 2 - 5, box_y + 125, 10, 20, 0.8, 0.1, 0.1, 1.0);
    }
}

fn renderUI(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const vw = state.viewport_w;
    const vh = state.viewport_h;

    // Top bar
    sprite_renderer_draw_rect(renderer, ctx, 0, 0, vw, 40, 0.09, 0.1, 0.14, 0.95);
    sprite_renderer_draw_rect(renderer, ctx, 0, 39, vw, 1, 0.35, 0.35, 0.42, 0.8);

    // Money
    sprite_renderer_draw_rect(renderer, ctx, 10, 8, 24, 24, 0.9, 0.8, 0.0, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, 14, 12, 16, 16, 0.7, 0.6, 0.0, 1.0);
    drawNumber(renderer, ctx, 40, 12, state.game_state.player_money, 0.9, 0.8, 0.0);

    // Power
    sprite_renderer_draw_rect(renderer, ctx, 150, 8, 24, 24, 0.0, 0.8, 0.9, 1.0);
    drawNumber(renderer, ctx, 180, 12, state.game_state.player_power, 0.0, 0.9, 0.9);

    // Control bar
    sprite_renderer_draw_rect(renderer, ctx, 0, vh - 100, vw, 100, 0.1, 0.11, 0.14, 0.95);
    sprite_renderer_draw_rect(renderer, ctx, 0, vh - 100, vw, 2, 0.35, 0.38, 0.45, 0.85);

    // Minimap (drawn above control bar corner)
    if (state.show_minimap) {
        renderMinimap(renderer, ctx, state);
    }

    // Build buttons
    renderBuildButtons(renderer, ctx, state);

    // Production progress
    if (state.game_state.production_queue.count > 0) {
        const progress = state.game_state.production_queue.getProgress();
        sprite_renderer_draw_rect(renderer, ctx, 450, vh - 85, 110, 14, 0.18, 0.18, 0.22, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, 452, vh - 83, 106 * progress, 10, 0.1, 0.85, 0.35, 1.0);
    }

    // Unit portrait
    sprite_renderer_draw_rect(renderer, ctx, 600, vh - 95, 90, 85, 0.18, 0.2, 0.25, 1.0);
    if (state.game_state.selected_unit_index) |idx| {
        if (state.game_state.unit_manager.getUnitConst(idx)) |unit| {
            if (unit.is_alive) {
                const px: f32 = 610;
                const py: f32 = vh - 85;
                if (unit.unit_type == .Infantry) {
                    sprite_renderer_draw_rect(renderer, ctx, px + 30, py + 10, 15, 15, 0.8, 0.7, 0.5, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, px + 25, py + 30, 25, 35, 0.2, 0.4, 0.8, 1.0);
                } else {
                    sprite_renderer_draw_rect(renderer, ctx, px + 10, py + 35, 55, 25, 0.2, 0.4, 0.8, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, px + 25, py + 15, 25, 22, 0.15, 0.35, 0.7, 1.0);
                }
                const hp_ratio = unit.health / unit.max_health;
                sprite_renderer_draw_rect(renderer, ctx, px, py + 65, 70, 8, 0.3, 0.1, 0.1, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, px + 1, py + 66, 68 * hp_ratio, 6, 0.1, 0.8, 0.1, 1.0);
            }
        }
    }
}

fn renderMinimap(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const mm = state.getMinimapRect();
    const mx = mm.x;
    const my = mm.y;
    const mw = mm.w;
    const mh = mm.h;

    // Frame & desert terrain background
    sprite_renderer_draw_rect(renderer, ctx, mx - 2, my - 2, mw + 4, mh + 4, 0.45, 0.48, 0.55, 0.95);
    sprite_renderer_draw_rect(renderer, ctx, mx, my, mw, mh, 0.05, 0.08, 0.06, 0.98);
    sprite_renderer_draw_rect(renderer, ctx, mx + 5, my + 5, mw - 10, mh - 10, 0.42, 0.38, 0.26, 1.0);

    const inner_w = mw - 10;
    const inner_h = mh - 10;
    const scale_x = inner_w / game.WORLD_WIDTH;
    const scale_y = inner_h / game.WORLD_HEIGHT;

    // Minimap fog overlay (coarse 2x2 tile sampling for crispness + speed)
    if (state.fog_enabled) {
        const cell_w = (game.FOG_TILE_SIZE * 2.0) * scale_x;
        const cell_h = (game.FOG_TILE_SIZE * 2.0) * scale_y;
        var ty: usize = 0;
        while (ty < game.FOG_MAP_HEIGHT) : (ty += 2) {
            var tx: usize = 0;
            while (tx < game.FOG_MAP_WIDTH) : (tx += 2) {
                const st = state.fog_of_war.getState(tx, ty);
                if (st == .Visible) continue;
                const fx = mx + 5 + @as(f32, @floatFromInt(tx)) * game.FOG_TILE_SIZE * scale_x;
                const fy = my + 5 + @as(f32, @floatFromInt(ty)) * game.FOG_TILE_SIZE * scale_y;
                const alpha: f32 = if (st == .Unexplored) 0.92 else 0.45;
                sprite_renderer_draw_rect(renderer, ctx, fx, fy, cell_w + 0.5, cell_h + 0.5, 0.02, 0.02, 0.03, alpha);
            }
        }
    }

    // Supply piles (gold squares)
    for (state.supply_manager.piles[0..state.supply_manager.count]) |pile| {
        if (pile.is_depleted) continue;
        const px = mx + 5 + pile.x * scale_x;
        const py = my + 5 + pile.y * scale_y;
        sprite_renderer_draw_rect(renderer, ctx, px - 2, py - 2, 4, 4, 0.95, 0.85, 0.2, 1.0);
    }

    // Buildings
    for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count]) |building| {
        if (building.health <= 0) continue;
        if (state.fog_enabled and building.faction != state.game_state.player_faction) {
            if (!state.fog_of_war.isRectExplored(building.x, building.y, building.width, building.height)) continue;
        }
        const bx = mx + 5 + (building.x + building.width * 0.5) * scale_x;
        const by = my + 5 + (building.y + building.height * 0.5) * scale_y;
        const colors = getFactionColors(building.faction);
        sprite_renderer_draw_rect(renderer, ctx, bx - 3, by - 3, 6, 6, colors.r, colors.g, colors.b, 1.0);
    }

    // Units
    for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count]) |unit| {
        if (!unit.is_alive) continue;
        if (state.fog_enabled and unit.faction != state.game_state.player_faction) {
            if (!state.fog_of_war.isVisible(unit.x, unit.y)) continue;
        }
        const ux = mx + 5 + unit.x * scale_x;
        const uy = my + 5 + unit.y * scale_y;
        const colors = getFactionColors(unit.faction);
        const dot_size: f32 = if (unit.selected) 4.5 else 3.0;
        sprite_renderer_draw_rect(renderer, ctx, ux - dot_size / 2, uy - dot_size / 2, dot_size, dot_size, @min(1.0, colors.r + 0.15), @min(1.0, colors.g + 0.15), @min(1.0, colors.b + 0.15), 1.0);
    }

    // White camera viewport rectangle on minimap
    const cam_rx = mx + 5 + std.math.clamp(state.game_state.camera_x, 0, game.WORLD_WIDTH) * scale_x;
    const cam_ry = my + 5 + std.math.clamp(state.game_state.camera_y, 0, game.WORLD_HEIGHT) * scale_y;
    const cam_rw = @min(inner_w, state.viewport_w * scale_x);
    const cam_rh = @min(inner_h, (state.viewport_h - 100.0) * scale_y);
    sprite_renderer_draw_rect(renderer, ctx, cam_rx, cam_ry, cam_rw, 1.5, 1.0, 1.0, 1.0, 0.9);
    sprite_renderer_draw_rect(renderer, ctx, cam_rx, cam_ry + cam_rh - 1.5, cam_rw, 1.5, 1.0, 1.0, 1.0, 0.9);
    sprite_renderer_draw_rect(renderer, ctx, cam_rx, cam_ry, 1.5, cam_rh, 1.0, 1.0, 1.0, 0.9);
    sprite_renderer_draw_rect(renderer, ctx, cam_rx + cam_rw - 1.5, cam_ry, 1.5, cam_rh, 1.0, 1.0, 1.0, 0.9);
}

fn renderBuildButtons(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const vh = state.viewport_h;
    if (state.game_state.selected_building_index) |bld_idx| {
        if (state.game_state.building_manager.getBuildingConst(bld_idx)) |building| {
            // Show building name indicator (colored bar at top of control panel)
            const name_bar_y: f32 = vh - 100;
            switch (building.building_type) {
                .CommandCenter => {
                    sprite_renderer_draw_rect(renderer, ctx, 0, name_bar_y, 450, 8, 0.9, 0.7, 0.1, 1.0);
                },
                .Barracks => {
                    sprite_renderer_draw_rect(renderer, ctx, 0, name_bar_y, 450, 8, 0.3, 0.7, 0.3, 1.0);
                },
                .WarFactory => {
                    sprite_renderer_draw_rect(renderer, ctx, 0, name_bar_y, 450, 8, 0.3, 0.4, 0.8, 1.0);
                },
                .SupplyCenter => {
                    sprite_renderer_draw_rect(renderer, ctx, 0, name_bar_y, 450, 8, 0.8, 0.5, 0.2, 1.0);
                },
                else => {},
            }

            if (building.building_type == .Barracks) {
                const bar_units = [_]game.UnitType{ .Infantry, .Worker };
                for (bar_units, 0..) |ut, btn_i| {
                    const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * 70;
                    const cost = game.types.getUnitStats(ut, state.game_state.player_faction).cost;
                    const can_afford = state.game_state.player_money >= cost;
                    const border_g: f32 = if (can_afford) 0.45 else 0.2;
                    sprite_renderer_draw_rect(renderer, ctx, btn_x, vh - 90, 64, 64, 0.25, border_g, 0.28, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, vh - 88, 60, 60, 0.13, 0.18, 0.15, 1.0);
                    if (ut == .Infantry) {
                        sprite_renderer_draw_filled_circle(renderer, ctx, btn_x + 32, vh - 72, 7, 0.9, 0.75, 0.6, 1.0);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 24, vh - 64, 16, 18, 0.25, 0.45, 0.85, 1.0);
                    } else {
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 18, vh - 74, 24, 20, 0.95, 0.78, 0.15, 1.0);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 42, vh - 76, 6, 24, 0.78, 0.78, 0.82, 1.0);
                    }
                    drawNumber(renderer, ctx, btn_x + 8, vh - 44, cost, if (can_afford) 0.95 else 0.7, if (can_afford) 0.82 else 0.25, 0.1);
                }
            } else if (building.building_type == .WarFactory) {
                const roster = getWarFactoryRoster(state.game_state.player_faction);
                for (roster, 0..) |ut, btn_i| {
                    const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * 70;
                    const cost = game.types.getUnitStats(ut, state.game_state.player_faction).cost;
                    const can_afford = state.game_state.player_money >= cost;
                    sprite_renderer_draw_rect(renderer, ctx, btn_x, vh - 90, 64, 64, 0.25, if (can_afford) 0.35 else 0.18, if (can_afford) 0.48 else 0.2, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, vh - 88, 60, 60, 0.13, 0.16, 0.22, 1.0);
                    if (ut == .Comanche) {
                        sprite_renderer_draw_filled_circle(renderer, ctx, btn_x + 32, vh - 66, 10, 0.3, 0.5, 0.85, 1.0);
                        sprite_renderer_draw_line(renderer, ctx, btn_x + 12, vh - 66, btn_x + 52, vh - 66, 3, 0.85, 0.88, 0.9, 1.0);
                    } else if (ut == .Worker) {
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 18, vh - 74, 24, 20, 0.95, 0.78, 0.15, 1.0);
                    } else {
                        const fcol = getFactionColors(state.game_state.player_faction);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 12, vh - 72, 40, 20, fcol.r, fcol.g, fcol.b, 1.0);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 22, vh - 80, 20, 14, fcol.r * 0.75, fcol.g * 0.75, fcol.b * 0.75, 1.0);
                    }
                    drawNumber(renderer, ctx, btn_x + 6, vh - 44, cost, if (can_afford) 0.95 else 0.7, if (can_afford) 0.82 else 0.25, 0.1);
                }
            } else if (building.building_type == .CommandCenter) {
                const btypes = [_]game.BuildingType{ .PowerPlant, .Barracks, .WarFactory, .SupplyCenter, .DefenseTurret };
                const colors = [_][3]f32{
                    .{ 0.85, 0.85, 0.25 }, // PowerPlant
                    .{ 0.3, 0.6, 0.3 }, // Barracks
                    .{ 0.4, 0.45, 0.6 }, // WarFactory
                    .{ 0.8, 0.55, 0.25 }, // SupplyCenter
                    .{ 0.75, 0.3, 0.3 }, // DefenseTurret
                };

                for (btypes, 0..) |bt, btn_i| {
                    const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * 70;
                    const col = colors[btn_i];
                    const cost = game.types.getBuildingStats(bt).cost;
                    const can_afford = state.game_state.player_money >= cost;

                    sprite_renderer_draw_rect(renderer, ctx, btn_x, vh - 90, 64, 64, if (can_afford) 0.35 else 0.22, 0.3, 0.35, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, vh - 88, 60, 60, 0.15, 0.16, 0.2, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 12, vh - 72, 40, 24, col[0], col[1], col[2], 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 18, vh - 81, 28, 11, col[0] * 0.8, col[1] * 0.8, col[2] * 0.8, 1.0);
                    drawNumber(renderer, ctx, btn_x + 6, vh - 44, cost, if (can_afford) 0.95 else 0.7, if (can_afford) 0.82 else 0.25, 0.1);
                }
                // Slot 5: Train Worker/Dozer directly from Command Center!
                const w_btn_x: f32 = 16 + 5 * 70;
                const w_cost = game.types.getUnitStats(.Worker, state.game_state.player_faction).cost;
                const w_afford = state.game_state.player_money >= w_cost;
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x, vh - 90, 64, 64, 0.35, 0.32, 0.2, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x + 2, vh - 88, 60, 60, 0.16, 0.15, 0.12, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x + 18, vh - 74, 24, 20, 0.95, 0.78, 0.15, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x + 42, vh - 76, 6, 24, 0.78, 0.78, 0.82, 1.0);
                drawNumber(renderer, ctx, w_btn_x + 6, vh - 44, w_cost, if (w_afford) 0.95 else 0.7, if (w_afford) 0.82 else 0.25, 0.1);
            }
        }
    }

    // Empty buttons
    for (0..6) |i| {
        const btn_x: f32 = 20 + @as(f32, @floatFromInt(i)) * 70;
        if (state.game_state.selected_building_index == null) {
            sprite_renderer_draw_rect(renderer, ctx, btn_x, vh - 90, 60, 60, 0.25, 0.25, 0.3, 1.0);
            sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, vh - 88, 56, 56, 0.15, 0.15, 0.2, 1.0);
        }
    }
}

// =============================================================================
// Main Entry Point
// =============================================================================

fn getMonotonicNs() u64 {
    var ts: std.c.timespec = undefined;
    _ = std.c.clock_gettime(std.c.CLOCK.UPTIME_RAW, &ts);
    return @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
}

fn sleepNs(ns: u64) void {
    const req = std.c.timespec{
        .sec = @intCast(ns / std.time.ns_per_s),
        .nsec = @intCast(ns % std.time.ns_per_s),
    };
    _ = std.c.nanosleep(&req, null);
}

pub fn main() !void {
    const print = std.debug.print;

    print("================================================================================\n", .{});
    print("  {s}\n", .{GAME_TITLE});
    print("  Version: {s}\n", .{GAME_VERSION});
    print("  Modular Architecture - Clean Code Refactor\n", .{});
    print("================================================================================\n\n", .{});

    // Create window
    print("Creating window...\n", .{});
    var window = macos_window_create(GAME_TITLE, WINDOW_WIDTH, WINDOW_HEIGHT, true);
    defer macos_window_destroy(&window);

    if (window.ns_window == null) {
        print("ERROR: Failed to create window\n", .{});
        return;
    }

    macos_window_show(&window);
    print("Window created and shown\n", .{});

    // Create renderer
    print("Creating Metal renderer...\n", .{});
    var renderer = sprite_renderer_create(window.ns_window);
    defer sprite_renderer_destroy(&renderer);

    if (renderer.metal_device == null) {
        print("ERROR: Failed to create renderer\n", .{});
        return;
    }
    print("Renderer created successfully\n", .{});

    // Initialize audio engine
    macos_audio_init();
    defer macos_audio_shutdown();

    // Initialize game state
    var state = MainState.init();
    print("Game state initialized (modular)\n", .{});

    print("\nStarting game loop...\n", .{});
    print("Controls:\n", .{});
    print("  - Arrow keys or WASD: Move camera\n", .{});
    print("  - Left click: Select unit/building\n", .{});
    print("  - Left drag: Box select multiple units\n", .{});
    print("  - Shift+click: Add to selection\n", .{});
    print("  - Right click: Move selected unit(s)\n", .{});
    print("  - Ctrl+1-9: Assign units to group\n", .{});
    print("  - 1-9: Recall unit group\n", .{});
    print("  - Click build buttons when building selected\n", .{});
    print("  - Cmd+Q: Quit\n\n", .{});

    // Game loop
    var last_ns: u64 = getMonotonicNs();

    while (state.is_running) {
        const current_ns = getMonotonicNs();
        const dt_ns = current_ns -| last_ns;
        const raw_dt: f32 = @as(f32, @floatFromInt(dt_ns)) / 1_000_000_000.0;
        const dt: f32 = @min(raw_dt, 0.05);
        last_ns = current_ns;

        if (!macos_window_poll_events(&window)) {
            state.is_running = false;
            break;
        }

        // Check for menu actions (New Game / Restart)
        if (macos_window_should_new_game() or macos_window_should_restart()) {
            state.reset();
        }

        // Sync menu toggles
        if (window.key_p_pressed) {
            macos_window_set_paused(!macos_window_is_paused());
        }
        if (window.key_f_pressed) {
            macos_window_set_fog_of_war(!macos_window_show_fog_of_war());
        }
        if (window.key_m_pressed) {
            macos_audio_set_muted(!macos_audio_is_muted());
        }
        if (window.key_plus_pressed) {
            const spd = macos_window_get_game_speed();
            macos_window_set_game_speed(@min(4.0, spd * 2.0));
        }
        if (window.key_minus_pressed) {
            const spd = macos_window_get_game_speed();
            macos_window_set_game_speed(@max(0.5, spd * 0.5));
        }
        state.fog_enabled = macos_window_show_fog_of_war();
        state.show_health_bars = macos_window_show_health_bars();
        state.show_minimap = macos_window_show_minimap();

        if (macos_window_should_select_all()) {
            state.clearMultiSelection();
            state.game_state.clearSelection();
            for (state.game_state.unit_manager.getUnits(), 0..) |unit, i| {
                if (unit.is_alive and unit.faction == state.game_state.player_faction and unit.unit_type != .Worker) {
                    state.addToSelection(i);
                }
            }
        }

        const is_paused = macos_window_is_paused();
        const game_speed = macos_window_get_game_speed();

        handleInput(&state, &window, dt);
        if (!is_paused and !state.victory_checker.isGameOver()) {
            updateGame(&state, dt * game_speed);
        }
        renderGame(&renderer, &state);

        // Frame rate limiting
        const frame_end_ns = getMonotonicNs();
        const frame_duration_ns = frame_end_ns -| current_ns;
        const target_ns: u64 = @intFromFloat(FRAME_TIME * 1_000_000_000.0);
        if (frame_duration_ns < target_ns) {
            sleepNs(target_ns - frame_duration_ns);
        }
    }

    print("\nGame shut down successfully. Frames rendered: {d}\n", .{state.frame_count});
}
