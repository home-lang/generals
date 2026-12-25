// C&C Generals Zero Hour - Zig Entry Point
// Main entry point that interfaces with the Objective-C/Metal rendering layer

const std = @import("std");
const game = @import("game/game.zig");
const font = @import("ui/font.zig");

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
    key_v_pressed: bool,
    key_b_pressed: bool,
    key_n_pressed: bool,
    key_k_pressed: bool,
    key_i_pressed: bool,
    key_t_pressed: bool,
    key_l_pressed: bool,
    key_u_pressed: bool,
    key_j_pressed: bool,
    key_slash_pressed: bool,
    key_f1_pressed: bool,
    key_f2_pressed: bool,
    key_f3_pressed: bool,
    key_f4_pressed: bool,
    key_plus_pressed: bool,
    key_minus_pressed: bool,
    key_lbracket_pressed: bool,
    key_rbracket_pressed: bool,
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
extern fn macos_audio_set_master_volume(vol: f32) void;
extern fn macos_audio_get_master_volume() f32;
extern fn macos_audio_set_music_duck(ducked: bool) void;
extern fn macos_audio_play_wav(filename: [*:0]const u8, volume: f32, cooldown_slot: u32, min_interval_sec: f32) void;
extern fn macos_audio_play_wav_spatial(filename: [*:0]const u8, volume: f32, pan: f32, rate: f32, cooldown_slot: u32, min_interval_sec: f32) void;
extern fn macos_audio_play_music(rel_path: [*:0]const u8, volume: f32, loop: bool) void;
extern fn macos_audio_stop_music() void;
extern fn macos_audio_shutdown() void;

const AudioCue = enum {
    WeaponFire,
    WeaponShell,
    WeaponRocket,
    WeaponLaser,
    Explosion,
    BuildingDestroyed,
    UnitReady,
    ConstructionComplete,
    UnitLost,
    BuildingLost,
    UnitSelect,
    UnitMove,
    UnitAttack,
    BuildStart,
    UnitPromoted,
    BaseUnderAttack,
    LowPower,
    AirRaid,
    SuperweaponImpact,
    RadarPing,
    InsufficientFunds,
    UpgradeComplete,
    BuildingCaptured,
    CashCrate,
};

var g_voice_cycle: u32 = 0;

fn playFactionMusic(faction: game.Faction, track_idx: u8) void {
    const usa_tracks = [_][*:0]const u8{
        "music/USA_01.mp3", "music/USA_02.mp3", "music/USA_03.mp3", "music/USA_04.mp3", "music/USA_05.mp3",
    };
    const chi_tracks = [_][*:0]const u8{
        "music/CHI_01.mp3", "music/CHI_02.mp3", "music/CHI_03.mp3", "music/CHI_04.mp3", "music/CHI_05.mp3",
    };
    const gla_tracks = [_][*:0]const u8{
        "music/GLA_01.mp3", "music/GLA_02.mp3", "music/GLA_03.mp3", "music/GLA_04.mp3", "music/GLA_05.mp3",
    };
    const idx = track_idx % 5;
    const track = switch (faction) {
        .USA => usa_tracks[idx],
        .China => chi_tracks[idx],
        .GLA => gla_tracks[idx],
    };
    macos_audio_play_music(track, 0.22, true);
}

fn playEndMusic(faction: game.Faction, victory: bool) void {
    const track: [*:0]const u8 = switch (faction) {
        .USA => if (victory) "music/End_USA.mp3" else "music/End_USAf.mp3",
        .China => if (victory) "music/End_Chi.mp3" else "music/End_Chif.mp3",
        .GLA => if (victory) "music/End_GLA.mp3" else "music/End_GLAf.mp3",
    };
    macos_audio_play_music(track, 0.3, false);
}

fn playAudioCueAt(cue: AudioCue, faction: game.Faction, world_x: f32, world_y: f32, state: *MainState) void {
    const sx = state.worldToScreenX(world_x);
    const sy = state.worldToScreenY(world_y);
    const vw = @max(1.0, state.viewport_w);
    const vh = @max(1.0, state.viewport_h);
    const pan = std.math.clamp((sx / vw) * 2.0 - 1.0, -0.85, 0.85);
    // Smooth distance attenuation for off-screen firefights
    const ox = if (sx < 0) -sx else if (sx > vw) sx - vw else 0.0;
    const oy = if (sy < 0) -sy else if (sy > vh) sy - vh else 0.0;
    const off_dist = @sqrt(ox * ox + oy * oy);
    const atten = std.math.clamp(1.0 - off_dist / 900.0, 0.30, 1.0);
    const rate = 0.94 + state.nextRandFloat() * 0.12;

    switch (cue) {
        .WeaponFire => {
            const lines = [_][*:0]const u8{ "iranweaa2.wav", "iranweab2.wav", "idiufire.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav_spatial(lines[g_voice_cycle % lines.len], 0.22 * atten, pan, rate, 0, 0.09);
        },
        .WeaponShell => {
            const lines = [_][*:0]const u8{ "vbatweaa.wav", "vbatweab.wav", "vbatweac.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav_spatial(lines[g_voice_cycle % lines.len], 0.34 * atten, pan, rate, 16, 0.12);
        },
        .WeaponRocket => {
            const lines = [_][*:0]const u8{ "vcomweaa.wav", "vcomweab.wav", "vrocweaa.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav_spatial(lines[g_voice_cycle % lines.len], 0.30 * atten, pan, rate, 17, 0.13);
        },
        .WeaponLaser => macos_audio_play_wav_spatial("iblasef.wav", 0.30 * atten, pan, rate, 18, 0.10),
        .Explosion => {
            const lines = [_][*:0]const u8{ "gexpfira.wav", "gexpfirb.wav", "gexpfirc.wav", "santexpl.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav_spatial(lines[g_voice_cycle % lines.len], 0.44 * atten, pan, rate, 1, 0.14);
        },
        .BuildingDestroyed => {
            const lines = [_][*:0]const u8{ "gbuidiea.wav", "gbuidieb.wav", "gbuidiec.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav_spatial(lines[g_voice_cycle % lines.len], 0.65 * atten, pan, 0.96 + state.nextRandFloat() * 0.08, 2, 0.25);
        },
        else => playAudioCue(cue, faction),
    }
}

fn playAudioCue(cue: AudioCue, faction: game.Faction) void {
    switch (cue) {
        .WeaponFire => {
            const lines = [_][*:0]const u8{ "iranweaa2.wav", "iranweab2.wav", "idiufire.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.22, 0, 0.09);
        },
        .WeaponShell => {
            const lines = [_][*:0]const u8{ "vbatweaa.wav", "vbatweab.wav", "vbatweac.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.34, 16, 0.12);
        },
        .WeaponRocket => {
            const lines = [_][*:0]const u8{ "vcomweaa.wav", "vcomweab.wav", "vrocweaa.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.30, 17, 0.13);
        },
        .WeaponLaser => macos_audio_play_wav("iblasef.wav", 0.30, 18, 0.10),
        .Explosion => {
            const lines = [_][*:0]const u8{ "gexpfira.wav", "gexpfirb.wav", "gexpfirc.wav", "santexpl.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.44, 1, 0.14);
        },
        .BuildingDestroyed => {
            const lines = [_][*:0]const u8{ "gbuidiea.wav", "gbuidieb.wav", "gbuidiec.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.65, 2, 0.25);
        },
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
        .UnitSelect => {
            const lines = [_][*:0]const u8{ "vconsea.wav", "vconseb.wav", "vconsec.wav", "vconsed.wav", "vconsef.wav", "vconseg.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.38, 7, 0.45);
        },
        .UnitMove => {
            const lines = [_][*:0]const u8{ "vconmoa.wav", "vconmob.wav", "vconmoc.wav", "vconmod.wav", "vconmoe.wav", "vconmof.wav", "vconmog.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.36, 15, 0.55);
        },
        .UnitAttack => macos_audio_play_wav("iangattb.wav", 0.42, 15, 0.55),
        .BuildStart => {
            const lines = [_][*:0]const u8{ "vconstaa.wav", "vconstab.wav" };
            g_voice_cycle +%= 1;
            macos_audio_play_wav(lines[g_voice_cycle % lines.len], 0.45, 7, 0.5);
        },
        .UnitPromoted => switch (faction) {
            .USA => macos_audio_play_wav("euunitp.wav", 0.65, 8, 2.0),
            .China => macos_audio_play_wav("ecunitp.wav", 0.65, 8, 2.0),
            .GLA => macos_audio_play_wav("egunitp.wav", 0.65, 8, 2.0),
        },
        .BaseUnderAttack => macos_audio_play_wav("ecbasun.wav", 0.65, 9, 5.0),
        .LowPower => {
            macos_audio_play_wav("gpowerdn.wav", 0.55, 10, 4.0);
            switch (faction) {
                .USA => macos_audio_play_wav("eupower.wav", 0.65, 11, 5.0),
                .China => macos_audio_play_wav("ecpower.wav", 0.65, 11, 5.0),
                .GLA => macos_audio_play_wav("egpower.wav", 0.65, 11, 5.0),
            }
        },
        .AirRaid => macos_audio_play_wav("gairraid.wav", 0.65, 12, 2.0),
        .SuperweaponImpact => switch (faction) {
            .USA => macos_audio_play_wav("gexparta.wav", 0.75, 13, 0.4),
            .China => macos_audio_play_wav("gexpnuka.wav", 0.78, 13, 0.4),
            .GLA => macos_audio_play_wav("gexpscu1.wav", 0.76, 13, 0.4),
        },
        .RadarPing => macos_audio_play_wav("uradarpi.wav", 0.55, 14, 1.0),
        .InsufficientFunds => switch (faction) {
            .USA => macos_audio_play_wav("eufunds.wav", 0.65, 19, 2.2),
            .China => macos_audio_play_wav("ecfunds.wav", 0.65, 19, 2.2),
            .GLA => macos_audio_play_wav("egfunds.wav", 0.65, 19, 2.2),
        },
        .UpgradeComplete => switch (faction) {
            .USA => macos_audio_play_wav("euupgra.wav", 0.68, 20, 1.5),
            .China => macos_audio_play_wav("ecupgra.wav", 0.68, 20, 1.5),
            .GLA => macos_audio_play_wav("egupgra.wav", 0.68, 20, 1.5),
        },
        .BuildingCaptured => switch (faction) {
            .USA => macos_audio_play_wav("eucapbui.wav", 0.68, 21, 1.5),
            .China => macos_audio_play_wav("eccapbui.wav", 0.68, 21, 1.5),
            .GLA => macos_audio_play_wav("eucapbui.wav", 0.68, 21, 1.5),
        },
        .CashCrate => macos_audio_play_wav("gcramona.wav", 0.62, 22, 0.8),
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

const Particle = struct {
    x: f32,
    y: f32,
    vx: f32,
    vy: f32,
    size: f32,
    r: f32,
    g: f32,
    b: f32,
    lifetime: f32,
    max_lifetime: f32,
    is_active: bool,
};

const FloatingText = struct {
    x: f32,
    y: f32,
    text: []const u8,
    r: f32,
    g: f32,
    b: f32,
    lifetime: f32,
    max_lifetime: f32,
    is_active: bool,
};

const MinimapPing = struct {
    x: f32,
    y: f32,
    timer: f32,
    is_active: bool,
};

const IncomingStrike = struct {
    x: f32,
    y: f32,
    radius: f32,
    countdown: f32,
    source_faction: game.Faction,
    is_active: bool,
};

const CraterDecal = struct {
    x: f32,
    y: f32,
    radius: f32,
    age: f32,
    max_age: f32,
    is_active: bool,
};

const RubbleDecal = struct {
    x: f32,
    y: f32,
    size: f32,
    age: f32,
    max_age: f32,
    is_active: bool,
};

const TreadDecal = struct {
    x: f32,
    y: f32,
    angle: f32,
    half_w: f32,
    age: f32,
    max_age: f32,
    is_active: bool,
};

const LaserBeam = struct {
    x1: f32,
    y1: f32,
    x2: f32,
    y2: f32,
    lifetime: f32,
    max_lifetime: f32,
    is_active: bool,
};

const BattleLogEntry = struct {
    text: []const u8,
    timer: f32,
    is_alert: bool,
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

const Formation = enum {
    Line,
    Wedge,
    Dispersed,

    pub fn label(self: Formation) []const u8 {
        return switch (self) {
            .Line => "LINE",
            .Wedge => "WEDGE",
            .Dispersed => "DISPERSED",
        };
    }

    pub fn next(self: Formation) Formation {
        return switch (self) {
            .Line => .Wedge,
            .Wedge => .Dispersed,
            .Dispersed => .Line,
        };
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
    particles: [320]Particle,
    particle_count: usize,
    floating_texts: [24]FloatingText,
    floating_text_count: usize,
    craters: [64]CraterDecal,
    crater_head: usize,
    crater_count: usize,
    rubble: [24]RubbleDecal,
    rubble_head: usize,
    rubble_count: usize,
    treads: [128]TreadDecal,
    tread_head: usize,
    tread_count: usize,
    laser_beams: [24]LaserBeam,
    laser_beam_count: usize,
    minimap_ping: MinimapPing,
    has_last_alert: bool,
    last_alert_x: f32,
    last_alert_y: f32,
    ai_strike: IncomingStrike,
    ai_strike_cooldown: f32,
    shake_timer: f32,
    shake_intensity: f32,
    shake_offset_x: f32,
    shake_offset_y: f32,
    rng_seed: u32,

    // Combat system (projectiles, building combat, turrets, counters)
    combat_system: game.CombatSystem,

    // Attack-move targeting mode, Patrol mode, Formation & Overlays
    attack_move_mode: bool,
    patrol_mode: bool,
    show_intel_overlay: bool,
    show_help_overlay: bool,
    formation: Formation,

    // Main menu, career stats & match stats
    in_main_menu: bool,
    menu_faction: game.Faction,
    menu_difficulty: game.Difficulty,
    menu_map: game.MapType,
    menu_victory_mode: game.VictoryCondition,
    menu_match_mode: game.MatchMode,
    active_match_mode: game.MatchMode,
    active_enemy_count: u8,
    current_map: game.MapType,
    match_time: f32,
    units_trained: u32,
    enemies_destroyed: u32,
    units_lost: u32,
    flank_hits: u32,
    kill_streak: u32,
    streak_timer: f32,
    buildings_destroyed: u32,
    total_earned: i32,
    new_record_set: bool,
    career_wins: u32,
    career_losses: u32,
    career_kills: u32,
    career_best_sec: u32,

    // EVA notification ticker, battle log & audio state
    eva_message: []const u8,
    eva_timer: f32,
    eva_is_alert: bool,
    battle_log: [4]BattleLogEntry,
    battle_log_count: usize,
    was_low_power: bool,
    played_end_music: bool,
    music_track: u8,

    // Selection box (drag selection)
    selection_start_x: f32,
    selection_start_y: f32,
    is_selecting: bool,
    selected_units: [game.MAX_UNITS]usize,
    selected_unit_count: usize,

    // Unit groups (1-9 hotkeys, index 0 = group 1, etc.)
    unit_groups: [10]UnitGroup,
    last_group_recalled: ?usize,
    last_group_recall_time: f32,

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

    // Resource gathering & capturable Oil Derricks
    supply_manager: game.SupplyManager,
    worker_manager: game.WorkerManager,
    derrick_manager: game.OilDerrickManager,

    // Construction
    construction_manager: game.ConstructionManager,

    // Victory conditions, Generals Powers, Generals Rank, Crates & A* NavGrid
    victory_checker: game.VictoryChecker,
    powers: game.GeneralsPowers,
    general_rank: game.GeneralsRank,
    crate_manager: game.CrateManager,
    nav_grid: game.NavGrid,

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
            .particles = undefined,
            .particle_count = 0,
            .floating_texts = undefined,
            .floating_text_count = 0,
            .craters = undefined,
            .crater_head = 0,
            .crater_count = 0,
            .rubble = undefined,
            .rubble_head = 0,
            .rubble_count = 0,
            .treads = undefined,
            .tread_head = 0,
            .tread_count = 0,
            .laser_beams = undefined,
            .laser_beam_count = 0,
            .minimap_ping = .{ .x = 0, .y = 0, .timer = 0, .is_active = false },
            .has_last_alert = false,
            .last_alert_x = 0,
            .last_alert_y = 0,
            .ai_strike = .{ .x = 0, .y = 0, .radius = 105, .countdown = 0, .source_faction = .China, .is_active = false },
            .ai_strike_cooldown = 75.0,
            .shake_timer = 0,
            .shake_intensity = 0,
            .shake_offset_x = 0,
            .shake_offset_y = 0,
            .rng_seed = 0x1337C0DE,
            .combat_system = game.CombatSystem.init(),
            .attack_move_mode = false,
            .patrol_mode = false,
            .show_intel_overlay = false,
            .show_help_overlay = false,
            .formation = .Line,
            .in_main_menu = true,
            .menu_faction = .USA,
            .menu_difficulty = .Normal,
            .menu_map = .DesertFury,
            .menu_victory_mode = .DestroyAllEnemyCommandCenters,
            .menu_match_mode = .FreeForAll,
            .active_match_mode = .FreeForAll,
            .active_enemy_count = 2,
            .current_map = .DesertFury,
            .match_time = 0,
            .units_trained = 0,
            .enemies_destroyed = 0,
            .units_lost = 0,
            .flank_hits = 0,
            .kill_streak = 0,
            .streak_timer = 0,
            .buildings_destroyed = 0,
            .total_earned = 0,
            .new_record_set = false,
            .career_wins = 0,
            .career_losses = 0,
            .career_kills = 0,
            .career_best_sec = 0,
            .eva_message = "",
            .eva_timer = 0,
            .eva_is_alert = false,
            .battle_log = undefined,
            .battle_log_count = 0,
            .was_low_power = false,
            .played_end_music = false,
            .music_track = 0,
            .selection_start_x = 0,
            .selection_start_y = 0,
            .is_selecting = false,
            .selected_units = undefined,
            .selected_unit_count = 0,
            .unit_groups = @splat(UnitGroup.init()),
            .last_group_recalled = null,
            .last_group_recall_time = 0,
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
            .derrick_manager = game.OilDerrickManager.init(),
            .construction_manager = game.ConstructionManager.init(),
            .victory_checker = game.VictoryChecker.init(),
            .powers = game.GeneralsPowers.init(.USA),
            .general_rank = game.GeneralsRank.init(),
            .crate_manager = game.CrateManager.init(),
            .nav_grid = game.NavGrid.buildFromMap(.DesertFury),
            .is_running = true,
            .frame_count = 0,
        };

        state.setupMatch(.USA, .Normal);
        return state;
    }

    pub fn rebuildNavGrid(self: *MainState) void {
        self.nav_grid = game.NavGrid.buildFromMapAndBuildings(self.current_map, &self.game_state.building_manager);
    }

    pub fn setupMatch(self: *MainState, faction: game.Faction, difficulty: game.Difficulty) void {
        self.difficulty = difficulty;
        self.current_map = self.menu_map;
        self.active_match_mode = self.menu_match_mode;
        self.active_enemy_count = self.active_match_mode.enemyCount();
        self.game_state = game.GameState.init();
        self.game_state.startSkirmishWithOptions(faction, self.active_enemy_count);
        self.rebuildNavGrid();

        // Reset visual effects & combat
        self.explosion_count = 0;
        self.muzzle_flash_count = 0;
        self.order_marker_count = 0;
        self.particle_count = 0;
        self.floating_text_count = 0;
        self.crater_head = 0;
        self.crater_count = 0;
        self.rubble_head = 0;
        self.rubble_count = 0;
        self.tread_head = 0;
        self.tread_count = 0;
        self.laser_beam_count = 0;
        self.minimap_ping = .{ .x = 0, .y = 0, .timer = 0, .is_active = false };
        self.has_last_alert = false;
        self.last_alert_x = 0;
        self.last_alert_y = 0;
        self.ai_strike = .{ .x = 0, .y = 0, .radius = 105, .countdown = 0, .source_faction = .China, .is_active = false };
        self.ai_strike_cooldown = 75.0;
        self.shake_timer = 0;
        self.shake_intensity = 0;
        self.shake_offset_x = 0;
        self.shake_offset_y = 0;
        self.combat_system = game.CombatSystem.init();
        self.attack_move_mode = false;
        self.patrol_mode = false;
        self.show_intel_overlay = false;
        self.show_help_overlay = false;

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
            self.ai_enemies[i].preferred_target_faction = faction;
            self.ai_enemies[i].allied_mode = self.active_match_mode.aiAllied();
            self.ai_money[i] = start_money;
            self.ai_production[i] = game.ProductionQueue.init();
        }

        // Supply piles & capturable Oil Derricks across the 2000x1400 battlefield
        self.supply_manager = game.SupplyManager.init();
        self.worker_manager = game.WorkerManager.init();
        self.derrick_manager = game.OilDerrickManager.init();
        self.derrick_manager.addDerrick(740, 210); // North tactical oil derrick
        self.derrick_manager.addDerrick(1140, 1180); // South tactical oil derrick
        _ = self.supply_manager.addPile(game.SupplyPile.create(390, 450, 4500)); // Near player base
        const center_supply_x: f32 = if (self.current_map == .TwinRivers) 815.0 else 980.0;
        _ = self.supply_manager.addPile(game.SupplyPile.create(center_supply_x, 690, 6000)); // Contested center (clear of river bridge!)
        _ = self.supply_manager.addPile(game.SupplyPile.create(640, 1060, 4500)); // South-west expansion
        _ = self.supply_manager.addPile(game.SupplyPile.create(1340, 1140, 4500)); // Near enemy 0 base
        _ = self.supply_manager.addPile(game.SupplyPile.create(1350, 340, 4500)); // Near enemy 1 base

        // Starting workers for all 3 factions (auto-registered!)
        if (self.game_state.unit_manager.addUnit(game.Unit.create(280, 370, faction, .Worker))) |idx| {
            _ = self.worker_manager.registerWorker(idx);
        }
        if (self.game_state.unit_manager.addUnit(game.Unit.create(1430, 1105, enemies[0], .Worker))) |idx| {
            _ = self.worker_manager.registerWorker(idx);
        }
        if (self.active_enemy_count >= 2) {
            if (self.game_state.unit_manager.addUnit(game.Unit.create(1430, 345, enemies[1], .Worker))) |idx| {
                _ = self.worker_manager.registerWorker(idx);
            }
        }

        self.construction_manager = game.ConstructionManager.init();
        self.victory_checker = game.VictoryChecker.init();
        self.victory_checker.victory_condition = self.menu_victory_mode;
        self.powers = game.GeneralsPowers.init(faction);
        self.general_rank = game.GeneralsRank.init();
        self.crate_manager = game.CrateManager.init();
        // Initial contested battlefield crates (clear of all map obstacles & river!)
        const center_crate_x: f32 = if (self.current_map == .TwinRivers) 1065.0 else 960.0;
        _ = self.crate_manager.spawnCrate(center_crate_x, 680, .Cash);
        _ = self.crate_manager.spawnCrate(560, 540, .Salvage);
        _ = self.crate_manager.spawnCrate(1160, 580, .Repair);
        self.match_time = 0;
        self.units_trained = 0;
        self.enemies_destroyed = 0;
        self.units_lost = 0;
        self.flank_hits = 0;
        self.kill_streak = 0;
        self.streak_timer = 0;
        self.buildings_destroyed = 0;
        self.total_earned = 0;
        self.new_record_set = false;
        self.eva_message = if (self.menu_victory_mode == .DestroyAllEnemyCommandCenters)
            "SKIRMISH STARTED - DESTROY ENEMY COMMAND CENTERS"
        else
            "TOTAL WAR - DESTROY ALL ENEMY STRUCTURES!";
        self.eva_timer = 4.5;
        self.eva_is_alert = false;
        self.battle_log_count = 0;
        self.was_low_power = false;
        self.played_end_music = false;
        self.frame_count = 0;
        macos_window_set_paused(false);
        playFactionMusic(faction, self.music_track);
        self.music_track +%= 1;

        self.centerOnCommandCenter();
    }

    pub fn savePreferences(self: *const MainState) void {
        const vol_pct: u8 = @intFromFloat(@round(std.math.clamp(macos_audio_get_master_volume(), 0.0, 1.0) * 100.0));
        const p = game.Preferences{
            .faction = self.menu_faction,
            .difficulty = self.menu_difficulty,
            .map = self.menu_map,
            .victory_mode = self.menu_victory_mode,
            .match_mode = self.menu_match_mode,
            .fog_enabled = macos_window_show_fog_of_war(),
            .muted = macos_audio_is_muted(),
            .volume_pct = vol_pct,
            .wins = self.career_wins,
            .losses = self.career_losses,
            .total_kills = self.career_kills,
            .best_win_sec = self.career_best_sec,
        };
        p.save();
    }

    pub fn notifyEva(self: *MainState, msg: []const u8, is_alert: bool) void {
        self.eva_message = msg;
        self.eva_timer = if (is_alert) 3.8 else 2.8;
        self.eva_is_alert = is_alert;
        // Record in fading Battle Event Log (deduplicate consecutive identical messages)
        if (self.battle_log_count > 0 and std.mem.eql(u8, self.battle_log[self.battle_log_count - 1].text, msg)) {
            self.battle_log[self.battle_log_count - 1].timer = 7.5;
            return;
        }
        if (self.battle_log_count == self.battle_log.len) {
            for (0..self.battle_log.len - 1) |i| {
                self.battle_log[i] = self.battle_log[i + 1];
            }
            self.battle_log_count -= 1;
        }
        self.battle_log[self.battle_log_count] = .{ .text = msg, .timer = 7.5, .is_alert = is_alert };
        self.battle_log_count += 1;
    }

    pub fn awardGeneralXp(self: *MainState, amount: u32) void {
        if (self.general_rank.addXp(amount)) |new_rank| {
            self.notifyEva(game.GeneralsRank.perkBanner(new_rank), false);
            playAudioCue(.UnitPromoted, self.game_state.player_faction);
            switch (new_rank) {
                2 => {
                    self.game_state.player_money += 300;
                    self.total_earned += 300;
                },
                4 => {
                    self.game_state.player_money += 600;
                    self.total_earned += 600;
                },
                5 => {
                    for (self.game_state.unit_manager.getUnits()) |*u| {
                        if (u.is_alive and u.faction == self.game_state.player_faction) {
                            u.health = u.max_health;
                            if (u.damage > 0) {
                                u.base_damage *= 1.12;
                                u.damage *= 1.12;
                            }
                        }
                    }
                },
                else => {},
            }
        }
    }

    pub fn screenToWorldX(self: *const MainState, sx: f32) f32 {
        return sx + self.game_state.camera_x;
    }

    pub fn screenToWorldY(self: *const MainState, sy: f32) f32 {
        return sy + self.game_state.camera_y;
    }

    pub fn worldToScreenX(self: *const MainState, wx: f32) f32 {
        return wx - self.game_state.camera_x + self.shake_offset_x;
    }

    pub fn worldToScreenY(self: *const MainState, wy: f32) f32 {
        return wy - self.game_state.camera_y + self.shake_offset_y;
    }

    pub fn triggerShake(self: *MainState, world_x: f32, world_y: f32, intensity: f32, duration: f32) void {
        const sx = world_x - self.game_state.camera_x;
        const sy = world_y - self.game_state.camera_y;
        if (sx < -250 or sx > self.viewport_w + 250 or sy < -250 or sy > self.viewport_h + 250) return;
        self.shake_intensity = @max(self.shake_intensity, intensity);
        self.shake_timer = @max(self.shake_timer, duration);
    }

    pub fn selectBuildingByType(self: *MainState, btype: game.BuildingType) void {
        const total = self.game_state.building_manager.count;
        if (total == 0) return;
        const cur = self.game_state.selected_building_index;
        const start: usize = if (cur) |c| (c + 1) % total else 0;
        var off: usize = 0;
        while (off < total) : (off += 1) {
            const idx = (start + off) % total;
            const b = &self.game_state.building_manager.buildings[idx];
            if (b.is_alive and b.faction == self.game_state.player_faction and b.building_type == btype) {
                const already_selected = cur != null and cur.? == idx;
                self.clearMultiSelection();
                self.game_state.clearSelection();
                self.game_state.selectBuilding(idx);
                if (already_selected) {
                    self.game_state.centerCameraOn(b.centerX(), b.centerY(), self.viewport_w, self.viewport_h);
                }
                return;
            }
        }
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

    pub const HudLayout = struct {
        hud_top: f32,
        queue_x: f32,
        queue_w: f32,
        insp_x: f32,
        insp_w: f32,
        pwr_x: f32,
        pwr_btn_w: f32,
        pwr_gap: f32,
        show_powers: bool,
    };

    pub fn getHudLayout(self: *const MainState) HudLayout {
        const vw = self.viewport_w;
        const mm_x = if (self.show_minimap) self.getMinimapRect().x else vw - 10.0;
        const compact = vw < 1180.0;
        const queue_x: f32 = 442.0;
        const queue_w: f32 = if (compact) 104.0 else 136.0;
        const pwr_btn_w: f32 = if (compact) 62.0 else 76.0;
        const pwr_gap: f32 = 4.0;
        const pwr_total = pwr_btn_w * 3.0 + pwr_gap * 2.0;
        const pwr_x = mm_x - pwr_total - 8.0;
        const insp_x = queue_x + queue_w + 8.0;
        const avail_insp = pwr_x - insp_x - 8.0;
        const show_powers = avail_insp >= 130.0;
        const insp_w = if (show_powers) @min(264.0, avail_insp) else @max(140.0, mm_x - insp_x - 10.0);
        return .{
            .hud_top = self.viewport_h - 104.0,
            .queue_x = queue_x,
            .queue_w = queue_w,
            .insp_x = insp_x,
            .insp_w = insp_w,
            .pwr_x = pwr_x,
            .pwr_btn_w = pwr_btn_w,
            .pwr_gap = pwr_gap,
            .show_powers = show_powers,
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

    pub fn nextRandFloat(self: *MainState) f32 {
        self.rng_seed = self.rng_seed *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt((self.rng_seed >> 8) & 0xFFFF)) / 65535.0;
    }

    pub fn spawnParticle(self: *MainState, x: f32, y: f32, vx: f32, vy: f32, size: f32, r: f32, g: f32, b: f32, lifetime: f32) void {
        if (self.particle_count < self.particles.len) {
            self.particles[self.particle_count] = .{
                .x = x,
                .y = y,
                .vx = vx,
                .vy = vy,
                .size = size,
                .r = r,
                .g = g,
                .b = b,
                .lifetime = lifetime,
                .max_lifetime = lifetime,
                .is_active = true,
            };
            self.particle_count += 1;
        }
    }

    pub fn spawnExplosionBurst(self: *MainState, x: f32, y: f32, count: usize) void {
        for (0..count) |_| {
            const ang = self.nextRandFloat() * std.math.pi * 2.0;
            const spd = 25.0 + self.nextRandFloat() * 110.0;
            const hot = self.nextRandFloat() > 0.35;
            self.spawnParticle(
                x,
                y,
                @cos(ang) * spd,
                @sin(ang) * spd,
                if (hot) 3.5 else 6.0,
                if (hot) 1.0 else 0.25,
                if (hot) 0.55 + self.nextRandFloat() * 0.4 else 0.23,
                if (hot) 0.1 else 0.22,
                0.35 + self.nextRandFloat() * 0.45,
            );
        }
    }

    pub fn addFloatingText(self: *MainState, x: f32, y: f32, text: []const u8, r: f32, g: f32, b: f32) void {
        if (self.floating_text_count < self.floating_texts.len) {
            self.floating_texts[self.floating_text_count] = .{
                .x = x,
                .y = y,
                .text = text,
                .r = r,
                .g = g,
                .b = b,
                .lifetime = 1.4,
                .max_lifetime = 1.4,
                .is_active = true,
            };
            self.floating_text_count += 1;
        }
    }

    pub fn triggerMinimapPing(self: *MainState, x: f32, y: f32) void {
        self.minimap_ping = .{ .x = x, .y = y, .timer = 4.5, .is_active = true };
        self.has_last_alert = true;
        self.last_alert_x = x;
        self.last_alert_y = y;
    }

    pub fn addCrater(self: *MainState, x: f32, y: f32, radius: f32) void {
        self.craters[self.crater_head] = .{
            .x = x,
            .y = y,
            .radius = radius,
            .age = 0.0,
            .max_age = 50.0,
            .is_active = true,
        };
        self.crater_head = (self.crater_head + 1) % self.craters.len;
        if (self.crater_count < self.craters.len) self.crater_count += 1;
    }

    pub fn addRubble(self: *MainState, x: f32, y: f32, size: f32) void {
        self.rubble[self.rubble_head] = .{
            .x = x,
            .y = y,
            .size = size,
            .age = 0.0,
            .max_age = 90.0,
            .is_active = true,
        };
        self.rubble_head = (self.rubble_head + 1) % self.rubble.len;
        if (self.rubble_count < self.rubble.len) self.rubble_count += 1;
    }

    pub fn addTread(self: *MainState, x: f32, y: f32, angle: f32, half_w: f32) void {
        self.treads[self.tread_head] = .{
            .x = x,
            .y = y,
            .angle = angle,
            .half_w = half_w,
            .age = 0.0,
            .max_age = 16.0,
            .is_active = true,
        };
        self.tread_head = (self.tread_head + 1) % self.treads.len;
        if (self.tread_count < self.treads.len) self.tread_count += 1;
    }

    pub fn addLaserBeam(self: *MainState, x1: f32, y1: f32, x2: f32, y2: f32) void {
        if (self.laser_beam_count < self.laser_beams.len) {
            self.laser_beams[self.laser_beam_count] = .{
                .x1 = x1,
                .y1 = y1,
                .x2 = x2,
                .y2 = y2,
                .lifetime = 0.22,
                .max_lifetime = 0.22,
                .is_active = true,
            };
            self.laser_beam_count += 1;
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

    /// Filter multi-unit squad selection by UnitType (exclude=false keeps only matching; exclude=true drops matching).
    pub fn filterSelectionByType(self: *MainState, target_type: game.UnitType, exclude: bool) void {
        var kept: [game.MAX_UNITS]usize = undefined;
        var kept_n: usize = 0;
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |u| {
                if (!u.is_alive) continue;
                const match = u.unit_type == target_type;
                if ((match and !exclude) or (!match and exclude)) {
                    kept[kept_n] = idx;
                    kept_n += 1;
                } else {
                    u.selected = false;
                }
            }
        }
        if (kept_n == 0) return;
        for (0..kept_n) |i| {
            self.selected_units[i] = kept[i];
            if (self.game_state.unit_manager.getUnit(kept[i])) |u| u.selected = true;
        }
        self.selected_unit_count = kept_n;
        self.game_state.selected_unit_index = kept[0];
    }

    // Smart combat-priority box select: if the box contains combat units, exclude workers/dozers!
    pub fn selectUnitsInRect(self: *MainState, x1: f32, y1: f32, x2: f32, y2: f32) void {
        const min_x = @min(x1, x2);
        const max_x = @max(x1, x2);
        const min_y = @min(y1, y2);
        const max_y = @max(y1, y2);

        var has_combat_in_box = false;
        for (self.game_state.unit_manager.getUnits()) |*unit| {
            if (!unit.is_alive or unit.faction != self.game_state.player_faction) continue;
            if (unit.x >= min_x and unit.x <= max_x and unit.y >= min_y and unit.y <= max_y) {
                if (unit.unit_type != .Worker) {
                    has_combat_in_box = true;
                    break;
                }
            }
        }

        for (self.game_state.unit_manager.getUnits(), 0..) |*unit, i| {
            if (!unit.is_alive or unit.faction != self.game_state.player_faction) continue;
            if (has_combat_in_box and unit.unit_type == .Worker) continue;
            if (unit.x >= min_x and unit.x <= max_x and unit.y >= min_y and unit.y <= max_y) {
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

        // Compute squad centroid to orient battle-line formation perpendicular to travel direction
        var sum_x: f32 = 0;
        var sum_y: f32 = 0;
        var alive_n: usize = 0;
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnitConst(idx)) |u| {
                if (u.is_alive) {
                    sum_x += u.x;
                    sum_y += u.y;
                    alive_n += 1;
                }
            }
        }
        if (alive_n == 0) return;

        const avg_x = sum_x / @as(f32, @floatFromInt(alive_n));
        const avg_y = sum_y / @as(f32, @floatFromInt(alive_n));
        const dx = target_x - avg_x;
        const dy = target_y - avg_y;
        const len = @sqrt(dx * dx + dy * dy);
        const fwd_x: f32 = if (len > 1.0) dx / len else 1.0;
        const fwd_y: f32 = if (len > 1.0) dy / len else 0.0;
        const right_x: f32 = -fwd_y;
        const right_y: f32 = fwd_x;

        const spacing: f32 = if (self.formation == .Dispersed) 58.0 else 34.0;
        const cols: usize = @max(1, @as(usize, @intFromFloat(@ceil(@sqrt(@as(f32, @floatFromInt(alive_n)) * 1.4)))));
        const rows: usize = (alive_n + cols - 1) / cols;

        var i: usize = 0;
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (!unit.is_alive) continue;
                var lateral: f32 = 0;
                var depth: f32 = 0;
                if (self.formation == .Wedge) {
                    // Classic armored V-spearhead formation pointing along travel direction!
                    if (i == 0) {
                        lateral = 0;
                        depth = spacing * 0.6;
                    } else {
                        const rank: usize = (i + 1) / 2;
                        const side: f32 = if (i % 2 == 1) -1.0 else 1.0;
                        lateral = side * @as(f32, @floatFromInt(rank)) * spacing * 0.9;
                        depth = spacing * 0.6 - @as(f32, @floatFromInt(rank)) * spacing * 0.85;
                    }
                } else {
                    const col = i % cols;
                    const row = i / cols;
                    lateral = (@as(f32, @floatFromInt(col)) - @as(f32, @floatFromInt(cols - 1)) * 0.5) * spacing;
                    depth = (@as(f32, @floatFromInt(rows - 1)) * 0.5 - @as(f32, @floatFromInt(row))) * spacing;
                }
                const dest_x = target_x + right_x * lateral + fwd_x * depth;
                const dest_y = target_y + right_y * lateral + fwd_y * depth;

                if (attack_move and unit.unit_type != .Worker) {
                    unit.moveToPath(&self.nav_grid, dest_x, dest_y, true);
                } else {
                    unit.moveToPath(&self.nav_grid, dest_x, dest_y, false);
                }
                i += 1;
            }
        }
        self.addOrderMarker(target_x, target_y, attack_move);
        playAudioCue(if (attack_move) .UnitAttack else .UnitMove, self.game_state.player_faction);
    }

    pub fn patrolSelectedUnits(self: *MainState, target_x: f32, target_y: f32) void {
        var idx_i: usize = 0;
        for (self.selected_units[0..self.selected_unit_count]) |unit_idx| {
            if (self.game_state.unit_manager.getUnit(unit_idx)) |u| {
                if (!u.is_alive or u.unit_type == .Worker) continue;
                const ox = @as(f32, @floatFromInt(@mod(@as(i32, @intCast(idx_i)), 4))) * 30.0 - 45.0;
                const oy = @as(f32, @floatFromInt(idx_i / 4)) * 30.0 - 15.0;
                u.patrolTo(&self.nav_grid, target_x + ox, target_y + oy);
                idx_i += 1;
            }
        }
        if (idx_i > 0) {
            self.addOrderMarker(target_x, target_y, false);
            playAudioCue(.UnitMove, self.game_state.player_faction);
        }
    }

    pub fn focusFireUnit(self: *MainState, enemy_idx: usize) void {
        const enemy_opt = self.game_state.unit_manager.getUnitConst(enemy_idx);
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive and unit.unit_type != .Worker) {
                    if (enemy_opt) |enemy| {
                        unit.moveToPath(&self.nav_grid, enemy.x, enemy.y, false);
                    }
                    unit.setForcedTargetUnit(enemy_idx);
                }
            }
        }
        if (enemy_opt) |enemy| {
            self.addOrderMarker(enemy.x, enemy.y, true);
        }
        playAudioCue(.UnitAttack, self.game_state.player_faction);
    }

    pub fn focusFireBuilding(self: *MainState, bld_idx: usize) void {
        const bld_opt = self.game_state.building_manager.getBuildingConst(bld_idx);
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive and unit.unit_type != .Worker) {
                    if (bld_opt) |bld| {
                        unit.moveToPath(&self.nav_grid, bld.centerX(), bld.centerY(), false);
                    }
                    unit.setForcedTargetBuilding(bld_idx);
                }
            }
        }
        if (bld_opt) |bld| {
            self.addOrderMarker(bld.centerX(), bld.centerY(), true);
        }
        playAudioCue(.UnitAttack, self.game_state.player_faction);
    }

    pub fn stopSelectedUnits(self: *MainState) void {
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive) unit.stop();
            }
        }
    }

    /// Classic RTS Scatter (T): radially disperse selected units to dodge artillery / superweapons!
    pub fn scatterSelectedUnits(self: *MainState) void {
        if (self.selected_unit_count == 0) return;
        var sum_x: f32 = 0;
        var sum_y: f32 = 0;
        var alive_n: usize = 0;
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnitConst(idx)) |u| {
                if (u.is_alive) {
                    sum_x += u.x;
                    sum_y += u.y;
                    alive_n += 1;
                }
            }
        }
        if (alive_n == 0) return;
        const cx = sum_x / @as(f32, @floatFromInt(alive_n));
        const cy = sum_y / @as(f32, @floatFromInt(alive_n));

        var i: usize = 0;
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (!unit.is_alive) continue;
                var dx = unit.x - cx;
                var dy = unit.y - cy;
                const d = @sqrt(dx * dx + dy * dy);
                if (d < 6.0) {
                    const ang = @as(f32, @floatFromInt(i)) * (std.math.pi * 2.0 / @as(f32, @floatFromInt(@max(1, alive_n))));
                    dx = @cos(ang);
                    dy = @sin(ang);
                } else {
                    dx /= d;
                    dy /= d;
                }
                const dest_x = std.math.clamp(unit.x + dx * 115.0, 28.0, game.WORLD_WIDTH - 28.0);
                const dest_y = std.math.clamp(unit.y + dy * 115.0, 28.0, game.WORLD_HEIGHT - 28.0);
                unit.moveToPath(&self.nav_grid, dest_x, dest_y, false);
                i += 1;
            }
        }
        self.addOrderMarker(cx, cy, false);
        playAudioCue(.UnitMove, self.game_state.player_faction);
    }

    // Tactical Retreat (R = full squad fallback to nearest repair/heal structure; Shift+R = extract wounded <50% HP only!)
    pub fn retreatSelectedUnits(self: *MainState, wounded_only: bool) usize {
        var cc_x: f32 = 220.0;
        var cc_y: f32 = 220.0;
        var found_cc = false;
        for (self.game_state.building_manager.getBuildings()) |b| {
            if (!b.is_alive or b.faction != self.game_state.player_faction) continue;
            if (b.building_type == .CommandCenter) {
                cc_x = b.centerX() + 75.0;
                cc_y = b.centerY() + 75.0;
                found_cc = true;
                break;
            }
            if (!found_cc and b.building_type == .SupplyCenter) {
                cc_x = b.centerX();
                cc_y = b.centerY() + 60.0;
                found_cc = true;
            }
        }
        var retreated: usize = 0;
        var marker_x: f32 = cc_x;
        var marker_y: f32 = cc_y;
        for (self.selected_units[0..self.selected_unit_count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |u| {
                if (!u.is_alive) continue;
                if (wounded_only and u.health >= u.max_health * 0.50) continue;
                // Route vehicles to nearest War Factory (+24 HP/s auto-repair) and infantry to Barracks (+16 HP/s heal)!
                const pref_type: game.BuildingType = if (u.unit_type == .Infantry)
                    .Barracks
                else if (u.unit_type == .Worker)
                    .CommandCenter
                else
                    .WarFactory;
                var home_x: f32 = cc_x;
                var home_y: f32 = cc_y;
                var best_d2: f32 = 1e12;
                for (self.game_state.building_manager.getBuildings()) |b| {
                    if (!b.is_alive or b.faction != self.game_state.player_faction or b.building_type != pref_type) continue;
                    const dx = b.centerX() - u.x;
                    const dy = b.centerY() - u.y;
                    const d2 = dx * dx + dy * dy;
                    if (d2 < best_d2) {
                        best_d2 = d2;
                        const sp = b.getSpawnPoint();
                        home_x = sp.x;
                        home_y = sp.y;
                    }
                }
                const off_x = @as(f32, @floatFromInt(@mod(@as(i32, @intCast(retreated)), 4))) * 28.0 - 42.0;
                const off_y = @as(f32, @floatFromInt(retreated / 4)) * 28.0 - 14.0;
                u.moveToPath(&self.nav_grid, home_x + off_x, home_y + off_y, false);
                if (retreated == 0) {
                    marker_x = home_x;
                    marker_y = home_y;
                }
                retreated += 1;
            }
        }
        if (retreated > 0) {
            self.addOrderMarker(marker_x, marker_y, false);
            playAudioCue(.UnitMove, self.game_state.player_faction);
        }
        return retreated;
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

    // Recall a unit group (double-tap within 0.4s centers camera on the group!)
    pub fn recallGroup(self: *MainState, group_num: usize) void {
        if (group_num >= 10) return;
        const group = &self.unit_groups[group_num];
        if (group.count == 0) return;

        self.clearMultiSelection();
        var sum_x: f32 = 0;
        var sum_y: f32 = 0;
        var alive_n: f32 = 0;
        for (group.unit_indices[0..group.count]) |idx| {
            if (self.game_state.unit_manager.getUnit(idx)) |unit| {
                if (unit.is_alive) {
                    self.addToSelection(idx);
                    sum_x += unit.x;
                    sum_y += unit.y;
                    alive_n += 1.0;
                }
            }
        }
        if (alive_n > 0) {
            const is_double = self.last_group_recalled != null and
                self.last_group_recalled.? == group_num and
                (self.match_time - self.last_group_recall_time) <= 0.45;
            if (is_double) {
                self.game_state.centerCameraOn(sum_x / alive_n, sum_y / alive_n, self.viewport_w, self.viewport_h);
            }
            self.last_group_recalled = group_num;
            self.last_group_recall_time = self.match_time;
        }
    }

    pub fn countAliveInGroup(self: *const MainState, group_num: usize) usize {
        if (group_num >= 10) return 0;
        const group = &self.unit_groups[group_num];
        var alive: usize = 0;
        for (group.unit_indices[0..group.count]) |idx| {
            if (self.game_state.unit_manager.getUnitConst(idx)) |u| {
                if (u.is_alive) alive += 1;
            }
        }
        return alive;
    }

    /// Dispatch nearest friendly worker/dozer to a newly placed construction site
    pub fn dispatchWorkerToSite(self: *MainState, site_x: f32, site_y: f32) void {
        var best_idx: ?usize = null;
        var best_dist: f32 = 1e9;
        for (self.game_state.unit_manager.getUnits(), 0..) |*u, idx| {
            if (!u.is_alive or u.faction != self.game_state.player_faction or u.unit_type != .Worker) continue;
            const d = u.distanceToPoint(site_x, site_y);
            if (d < best_dist) {
                best_dist = d;
                best_idx = idx;
            }
        }
        if (best_idx) |w_idx| {
            if (self.game_state.unit_manager.getUnit(w_idx)) |worker_u| {
                worker_u.moveToPath(&self.nav_grid, site_x, site_y, false);
                if (self.worker_manager.getWorkerData(w_idx)) |wd| {
                    wd.assignBuildSite(site_x, site_y);
                }
            }
        }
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

    // Main Menu interaction
    if (state.in_main_menu) {
        const cx = state.viewport_w * 0.5;
        const cy = state.viewport_h * 0.5;
        if (window.key_enter_pressed or window.key_space_pressed) {
            state.in_main_menu = false;
            state.savePreferences();
            state.setupMatch(state.menu_faction, state.menu_difficulty);
            playAudioCue(.UnitSelect, state.menu_faction);
            return;
        }
        if (left_clicked) {
            // 3 Faction cards: USA, CHINA, GLA
            const factions = [_]game.Faction{ .USA, .China, .GLA };
            const card_w: f32 = 210;
            const card_h: f32 = 120;
            const card_gap: f32 = 24;
            const total_w = card_w * 3 + card_gap * 2;
            const start_x = cx - total_w * 0.5;
            const card_y = cy - 115;
            for (factions, 0..) |fac, i| {
                const bx = start_x + @as(f32, @floatFromInt(i)) * (card_w + card_gap);
                if (mouse_x >= bx and mouse_x <= bx + card_w and mouse_y >= card_y and mouse_y <= card_y + card_h) {
                    state.menu_faction = fac;
                    playAudioCue(.UnitSelect, fac);
                }
            }
            // 3 Difficulty pills: EASY, NORMAL, HARD
            const diffs = [_]game.Difficulty{ .Easy, .Normal, .Hard };
            const pill_w: f32 = 140;
            const pill_h: f32 = 34;
            const pill_gap: f32 = 18;
            const d_start_x = cx - (pill_w * 3 + pill_gap * 2) * 0.5;
            const pill_y = cy + 32;
            for (diffs, 0..) |diff, i| {
                const bx = d_start_x + @as(f32, @floatFromInt(i)) * (pill_w + pill_gap);
                if (mouse_x >= bx and mouse_x <= bx + pill_w and mouse_y >= pill_y and mouse_y <= pill_y + pill_h) {
                    state.menu_difficulty = diff;
                    playAudioCue(.UnitSelect, state.menu_faction);
                }
            }
            // 4 Map selector pills: DESERT FURY, TWIN RIVERS, URBAN FORTRESS, ALPINE PASS
            const maps = [_]game.MapType{ .DesertFury, .TwinRivers, .UrbanFortress, .AlpinePass };
            const mp_w: f32 = 152;
            const mp_h: f32 = 34;
            const mp_gap: f32 = 10;
            const m_start_x = cx - (mp_w * 4 + mp_gap * 3) * 0.5;
            const mp_y = cy + 92;
            for (maps, 0..) |mp, i| {
                const bx = m_start_x + @as(f32, @floatFromInt(i)) * (mp_w + mp_gap);
                if (mouse_x >= bx and mouse_x <= bx + mp_w and mouse_y >= mp_y and mouse_y <= mp_y + mp_h) {
                    state.menu_map = mp;
                    playAudioCue(.UnitSelect, state.menu_faction);
                }
            }
            // Match Mode (1V1 DUEL / 1V1V1 FFA / 1V2 TEAM) & Victory Mode toggle pills on cy + 144
            const vm_y = cy + 144;
            if (mouse_y >= vm_y and mouse_y <= vm_y + 30) {
                if (mouse_x >= cx - 310 and mouse_x <= cx - 194) {
                    state.menu_match_mode = .Duel1v1;
                    playAudioCue(.UnitSelect, state.menu_faction);
                } else if (mouse_x >= cx - 186 and mouse_x <= cx - 70) {
                    state.menu_match_mode = .FreeForAll;
                    playAudioCue(.UnitSelect, state.menu_faction);
                } else if (mouse_x >= cx - 62 and mouse_x <= cx + 54) {
                    state.menu_match_mode = .Team2v1;
                    playAudioCue(.UnitSelect, state.menu_faction);
                } else if (mouse_x >= cx + 66 and mouse_x <= cx + 184) {
                    state.menu_victory_mode = .DestroyAllEnemyCommandCenters;
                    playAudioCue(.UnitSelect, state.menu_faction);
                } else if (mouse_x >= cx + 192 and mouse_x <= cx + 310) {
                    state.menu_victory_mode = .DestroyAllEnemyBuildings;
                    playAudioCue(.UnitSelect, state.menu_faction);
                }
            }
            // Launch Skirmish button
            const launch_w: f32 = 280;
            const launch_h: f32 = 50;
            const launch_x = cx - launch_w * 0.5;
            const launch_y = cy + 190;
            if (mouse_x >= launch_x and mouse_x <= launch_x + launch_w and mouse_y >= launch_y and mouse_y <= launch_y + launch_h) {
                state.in_main_menu = false;
                state.savePreferences();
                state.setupMatch(state.menu_faction, state.menu_difficulty);
                playAudioCue(.UnitSelect, state.menu_faction);
            }
        }
        return;
    }

    // Game Over overlay buttons (Play Again / Main Menu)
    if (state.victory_checker.isGameOver()) {
        if (window.key_enter_pressed) {
            state.reset();
            return;
        }
        if (left_clicked) {
            const cx = state.viewport_w * 0.5;
            const cy = state.viewport_h * 0.5;
            const btn_y = cy + 80;
            // Play Again button
            if (mouse_x >= cx - 190 and mouse_x <= cx - 15 and mouse_y >= btn_y and mouse_y <= btn_y + 44) {
                state.reset();
                return;
            }
            // Main Menu button
            if (mouse_x >= cx + 15 and mouse_x <= cx + 190 and mouse_y >= btn_y and mouse_y <= btn_y + 44) {
                state.in_main_menu = true;
                macos_audio_play_music("music/CCG_MTitleMetalRemix_BB.mp3", 0.25, true);
                return;
            }
        }
        return;
    }

    // Pause overlay buttons
    if (macos_window_is_paused()) {
        if (window.key_escape_pressed) {
            macos_window_set_paused(false);
            return;
        }
        if (left_clicked) {
            const cx = state.viewport_w * 0.5;
            const cy = state.viewport_h * 0.5;
            if (mouse_x >= cx - 110 and mouse_x <= cx + 110) {
                if (mouse_y >= cy - 20 and mouse_y <= cy + 20) {
                    macos_window_set_paused(false);
                } else if (mouse_y >= cy + 32 and mouse_y <= cy + 72) {
                    state.reset();
                } else if (mouse_y >= cy + 84 and mouse_y <= cy + 124) {
                    macos_window_set_paused(false);
                    state.in_main_menu = true;
                    macos_audio_play_music("music/CCG_MTitleMetalRemix_BB.mp3", 0.25, true);
                }
            }
        }
        return;
    }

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
    // Smooth edge-of-screen RTS camera scrolling (only while cursor is inside content view)
    if (!state.is_selecting and !state.is_minimap_dragging and
        mouse_x >= 0 and mouse_x <= state.viewport_w and
        mouse_y >= 0 and mouse_y <= state.viewport_h)
    {
        const edge: f32 = 12.0;
        const edge_speed: f32 = 420.0;
        if (mouse_x < edge) cam_dx -= edge_speed * dt;
        if (mouse_x > state.viewport_w - edge) cam_dx += edge_speed * dt;
        if (mouse_y < edge) cam_dy -= edge_speed * dt;
        if (mouse_y > state.viewport_h - edge) cam_dy += edge_speed * dt;
    }
    state.game_state.moveCamera(cam_dx, cam_dy, state.viewport_w, state.viewport_h);

    if (window.key_h_pressed) {
        state.centerOnCommandCenter();
    } else if (window.key_space_pressed) {
        if (state.has_last_alert) {
            state.game_state.centerCameraOn(state.last_alert_x, state.last_alert_y, state.viewport_w, state.viewport_h);
        } else {
            state.centerOnCommandCenter();
        }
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
    // Clickable Jump-to-Alert button above minimap when an attack ping is active
    if (state.show_minimap and state.minimap_ping.is_active and left_clicked and
        mouse_x >= mm.x and mouse_x <= mm.x + mm.w and
        mouse_y >= mm.y - 28 and mouse_y <= mm.y - 4)
    {
        state.game_state.centerCameraOn(state.minimap_ping.x, state.minimap_ping.y, state.viewport_w, state.viewport_h);
        return;
    }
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
    if (in_minimap and right_clicked) {
        const inner_x = std.math.clamp((mouse_x - (mm.x + 5.0)) / (mm.w - 10.0), 0.0, 1.0);
        const inner_y = std.math.clamp((mouse_y - (mm.y + 5.0)) / (mm.h - 10.0), 0.0, 1.0);
        const target_wx = inner_x * game.WORLD_WIDTH;
        const target_wy = inner_y * game.WORLD_HEIGHT;
        if (state.selected_unit_count > 0) {
            state.commandSelectedUnits(target_wx, target_wy, shift);
            return;
        } else if (state.game_state.selected_building_index) |bld_idx| {
            if (state.game_state.building_manager.getBuilding(bld_idx)) |bld| {
                if (bld.is_alive and (bld.building_type == .Barracks or bld.building_type == .WarFactory or bld.building_type == .CommandCenter)) {
                    bld.setRallyPoint(target_wx, target_wy);
                    state.addOrderMarker(target_wx, target_wy, false);
                    state.notifyEva("RALLY POINT SET", false);
                    return;
                }
            }
        }
    }

    const world_x = state.screenToWorldX(mouse_x);
    const world_y = state.screenToWorldY(mouse_y);
    const hud = state.getHudLayout();
    const hud_top: f32 = hud.hud_top;

    // Generals Powers hotkeys (V = Spy Satellite, B = Faction Strike) & N = Next Music Track
    if (window.key_n_pressed) {
        playFactionMusic(state.game_state.player_faction, state.music_track);
        state.music_track +%= 1;
        state.notifyEva("SWITCHED MUSIC TRACK", false);
    }
    if (window.key_v_pressed) {
        if (state.powers.beginTargeting(.SpySatellite)) {
            state.attack_move_mode = false;
            state.notifyEva("SPY SATELLITE: CLICK TARGET LOCATION", false);
        } else {
            state.notifyEva("SPY SATELLITE RECHARGING", true);
        }
    }
    if (window.key_u_pressed) {
        if (state.powers.beginTargeting(.EmergencyRepair)) {
            state.attack_move_mode = false;
            state.notifyEva("EMERGENCY REPAIR: CLICK TARGET ZONE", false);
        } else {
            state.notifyEva("EMERGENCY REPAIR RECHARGING", true);
        }
    }
    if (window.key_b_pressed) {
        if (state.powers.beginTargeting(.FactionStrike)) {
            state.attack_move_mode = false;
            state.notifyEva("GENERAL'S STRIKE: CLICK TARGET LOCATION", false);
        } else {
            state.notifyEva("GENERAL'S STRIKE RECHARGING", true);
        }
    }

    // Handle Patrol targeting mode (J + click anywhere or on minimap!)
    if (state.patrol_mode and state.selected_unit_count > 0) {
        if (right_clicked) {
            state.patrol_mode = false;
            return;
        }
        if (left_clicked) {
            var pwx = world_x;
            var pwy = world_y;
            var ok = mouse_y > 40 and mouse_y < hud_top and !in_minimap;
            if (in_minimap) {
                const inner_x = std.math.clamp((mouse_x - (mm.x + 5.0)) / (mm.w - 10.0), 0.0, 1.0);
                const inner_y = std.math.clamp((mouse_y - (mm.y + 5.0)) / (mm.h - 10.0), 0.0, 1.0);
                pwx = inner_x * game.WORLD_WIDTH;
                pwy = inner_y * game.WORLD_HEIGHT;
                ok = true;
            }
            if (ok) {
                state.patrolSelectedUnits(pwx, pwy);
                state.patrol_mode = false;
                state.notifyEva("SQUAD PATROLLING ROUTE", false);
                return;
            }
        }
    }

    // Handle General's Power targeting mode
    if (state.powers.targeting != null) {
        if (right_clicked or window.key_escape_pressed) {
            state.powers.cancelTargeting();
            return;
        }
        if (left_clicked) {
            var target_wx = world_x;
            var target_wy = world_y;
            var valid_click = mouse_y > 40 and mouse_y < hud_top and !in_minimap;
            if (in_minimap) {
                const inner_x = std.math.clamp((mouse_x - (mm.x + 5.0)) / (mm.w - 10.0), 0.0, 1.0);
                const inner_y = std.math.clamp((mouse_y - (mm.y + 5.0)) / (mm.h - 10.0), 0.0, 1.0);
                target_wx = inner_x * game.WORLD_WIDTH;
                target_wy = inner_y * game.WORLD_HEIGHT;
                valid_click = true;
            }
            if (valid_click) {
                if (state.powers.activateWithBuildings(target_wx, target_wy, &state.game_state.unit_manager, &state.game_state.building_manager)) |kind| {
                    switch (kind) {
                        .SpySatellite => {
                            state.notifyEva("SPY SATELLITE ONLINE!", false);
                            playAudioCue(.RadarPing, state.game_state.player_faction);
                        },
                        .EmergencyRepair => {
                            state.notifyEva("EMERGENCY FIELD REPAIR DEPLOYED!", false);
                            state.addFloatingText(target_wx, target_wy - 18, "+REPAIRED!", 0.25, 1.0, 0.45);
                            playAudioCue(.ConstructionComplete, state.game_state.player_faction);
                            state.addOrderMarker(target_wx, target_wy, false);
                        },
                        .FactionStrike => {
                            state.notifyEva("GENERAL'S STRIKE LAUNCHED!", true);
                            playAudioCue(.AirRaid, state.game_state.player_faction);
                            state.addOrderMarker(target_wx, target_wy, true);
                        },
                    }
                }
            }
        }
        return;
    }

    // Handle placement mode (hold Shift while clicking to chain-place multiple structures!)
    if (state.construction_manager.isPlacing()) {
        if (left_clicked and mouse_y > 40 and mouse_y < hud_top and !in_minimap) {
            const placed_type: ?game.BuildingType = if (state.construction_manager.current_placement) |p| p.building_type else null;
            if (state.construction_manager.confirmPlacement()) |site_idx| {
                if (state.construction_manager.getSite(site_idx)) |site| {
                    state.dispatchWorkerToSite(site.centerX(), site.centerY());
                }
                if (window.key_shift and placed_type != null) {
                    const next_btype = placed_type.?;
                    const next_cost = game.types.getBuildingStats(next_btype).cost;
                    if (state.game_state.player_money >= next_cost and state.construction_manager.count < game.MAX_CONSTRUCTION_SITES) {
                        state.game_state.player_money -= next_cost;
                        state.construction_manager.startPlacement(next_btype, state.game_state.player_faction);
                        state.notifyEva("SITE PLACED - SHIFT-CLICK NEXT OR R-CLICK TO CANCEL", false);
                    } else {
                        state.notifyEva("CONSTRUCTION STARTED - DOZER DISPATCHED", false);
                    }
                } else {
                    state.notifyEva("CONSTRUCTION STARTED - DOZER DISPATCHED", false);
                }
                playAudioCue(.BuildStart, state.game_state.player_faction);
            } else {
                state.notifyEva("CANNOT BUILD HERE", true);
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

    // Toggle Tactical Intel scoreboard (I) & In-Game Controls Cheat-Sheet (? / /) & Formation cycle (L)
    if (window.key_i_pressed) {
        state.show_intel_overlay = !state.show_intel_overlay;
        if (state.show_intel_overlay) state.show_help_overlay = false;
    }
    if (window.key_slash_pressed) {
        state.show_help_overlay = !state.show_help_overlay;
        if (state.show_help_overlay) state.show_intel_overlay = false;
    }
    if (window.key_l_pressed) {
        state.formation = state.formation.next();
        state.notifyEva(switch (state.formation) {
            .Line => "FORMATION: BATTLE LINE",
            .Wedge => "FORMATION: ARMORED WEDGE",
            .Dispersed => "FORMATION: DISPERSED (ANTI-ARTILLERY)",
        }, false);
    }

    // Attack-move mode (G), Stop (X), Hold Position (K), Scatter (T), and Cancel (Escape)
    if (window.key_x_pressed and state.selected_unit_count > 0) {
        state.stopSelectedUnits();
        state.attack_move_mode = false;
    }
    if (window.key_t_pressed and state.selected_unit_count > 0) {
        state.scatterSelectedUnits();
        state.attack_move_mode = false;
        state.notifyEva("SCATTERING SQUAD!", false);
    }
    if (window.key_r_pressed and state.selected_unit_count > 0 and state.game_state.selected_building_index == null) {
        const wounded_only = window.key_shift;
        const n = state.retreatSelectedUnits(wounded_only);
        state.attack_move_mode = false;
        if (n > 0) {
            state.notifyEva(if (wounded_only) "EXTRACTING WOUNDED UNITS!" else "TACTICAL RETREAT TO BASE!", false);
        } else if (wounded_only) {
            state.notifyEva("NO WOUNDED UNITS (<50% HP) SELECTED", false);
        }
    }
    if (window.key_k_pressed and state.selected_unit_count > 0) {
        var any_held = false;
        for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
            if (state.game_state.unit_manager.getUnit(u_idx)) |u| {
                if (u.is_alive and u.unit_type != .Worker) {
                    u.toggleHoldPosition();
                    if (u.hold_position) any_held = true;
                }
            }
        }
        state.notifyEva(if (any_held) "STANCE: HOLD POSITION" else "STANCE: GUARD", false);
    }
    if (window.key_g_pressed and state.selected_unit_count > 0) {
        state.attack_move_mode = !state.attack_move_mode;
        if (state.attack_move_mode) state.patrol_mode = false;
    }
    if (window.key_j_pressed and state.selected_unit_count > 0) {
        state.patrol_mode = !state.patrol_mode;
        if (state.patrol_mode) {
            state.attack_move_mode = false;
            state.notifyEva("PATROL MODE: CLICK DESTINATION TO LOOP GUARD", false);
        }
    }
    if (window.key_escape_pressed) {
        if (state.show_help_overlay) {
            state.show_help_overlay = false;
        } else if (state.show_intel_overlay) {
            state.show_intel_overlay = false;
        } else if (state.patrol_mode) {
            state.patrol_mode = false;
        } else if (state.attack_move_mode) {
            state.attack_move_mode = false;
        } else if (state.selected_unit_count > 0 or state.game_state.selected_building_index != null) {
            state.clearMultiSelection();
            state.game_state.clearSelection();
        } else {
            // Classic RTS muscle memory: Escape with nothing selected opens Pause menu!
            macos_window_set_paused(true);
        }
    }

    // Handle attack-move click
    if (state.attack_move_mode and left_clicked and mouse_y > 40 and mouse_y < hud_top and !in_minimap) {
        state.commandSelectedUnits(world_x, world_y, true);
        state.attack_move_mode = false;
        return;
    }

    // Quick-select production buildings without moving camera (press again to center!): F1=HQ, F2=BKS, F3=WARFAC, F4=SUPPLY
    if (window.key_f1_pressed) state.selectBuildingByType(.CommandCenter);
    if (window.key_f2_pressed) state.selectBuildingByType(.Barracks);
    if (window.key_f3_pressed) state.selectBuildingByType(.WarFactory);
    if (window.key_f4_pressed) state.selectBuildingByType(.SupplyCenter);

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
                if (window.key_q_pressed) triggerBuildSlot(state, bld, bld_idx, 0, shift);
                if (window.key_e_pressed) triggerBuildSlot(state, bld, bld_idx, 1, shift);
                if (window.key_z_pressed) triggerBuildSlot(state, bld, bld_idx, 2, shift);
                if (window.key_c_pressed) triggerBuildSlot(state, bld, bld_idx, 3, shift);

                if (window.key_r_pressed and bld.health < bld.max_health) {
                    bld.is_repairing = !bld.is_repairing;
                    state.notifyEva(if (bld.is_repairing) "REPAIRING BUILDING" else "REPAIR STOPPED", false);
                }
                if (window.key_delete_pressed) {
                    const refund = bld.sellValue();
                    const queue_refund = state.game_state.production_queue.cancelForBuilding(bld_idx);
                    state.game_state.player_money += refund + queue_refund;
                    bld.is_alive = false;
                    bld.health = 0;
                    state.rebuildNavGrid();
                    state.addExplosion(bld.centerX(), bld.centerY(), 28.0);
                    state.game_state.selected_building_index = null;
                    state.notifyEva("BUILDING SOLD", false);
                }
            }
        }
    }

    // Right-click on production progress bar cancels last queued unit for full refund
    if (right_clicked and mouse_y >= hud_top and mouse_x >= hud.queue_x and mouse_x <= hud.queue_x + hud.queue_w) {
        if (state.game_state.production_queue.cancelLast()) |refund| {
            state.game_state.player_money += refund;
            state.notifyEva("PRODUCTION CANCELLED - REFUNDED", false);
        }
    }

    // Clickable top bar controls (Army select, Dozer cycle, Intel, Pause & Audio Mute pills)
    if (left_clicked and mouse_y <= 40) {
        if (mouse_x >= 426 and mouse_x <= 526) {
            // Select all alive combat units
            state.clearMultiSelection();
            state.game_state.clearSelection();
            for (state.game_state.unit_manager.getUnits(), 0..) |u, idx| {
                if (u.is_alive and u.faction == state.game_state.player_faction and u.unit_type != .Worker) {
                    state.addToSelection(idx);
                }
            }
            if (state.selected_unit_count > 0) {
                playAudioCue(.UnitSelect, state.game_state.player_faction);
            }
            return;
        }
        if (mouse_x >= 534 and mouse_x <= 638) {
            // Cycle & jump to friendly Dozer / Worker
            const start = if (state.game_state.selected_unit_index) |su| su + 1 else 0;
            const total = state.game_state.unit_manager.count;
            var off: usize = 0;
            while (off < total) : (off += 1) {
                const idx = (start + off) % total;
                const u = &state.game_state.unit_manager.units[idx];
                if (u.is_alive and u.faction == state.game_state.player_faction and u.unit_type == .Worker) {
                    state.clearMultiSelection();
                    state.game_state.clearSelection();
                    state.addToSelection(idx);
                    state.game_state.centerCameraOn(u.x, u.y, state.viewport_w, state.viewport_h);
                    playAudioCue(.UnitSelect, state.game_state.player_faction);
                    break;
                }
            }
            return;
        }
        if (mouse_x >= state.viewport_w - 406 and mouse_x <= state.viewport_w - 318) {
            state.show_intel_overlay = !state.show_intel_overlay;
            return;
        }
        if (mouse_x >= state.viewport_w - 310 and mouse_x <= state.viewport_w - 220) {
            macos_window_set_paused(!macos_window_is_paused());
            return;
        }
        if (mouse_x >= state.viewport_w - 210 and mouse_x <= state.viewport_w - 115) {
            macos_audio_set_muted(!macos_audio_is_muted());
            state.savePreferences();
            state.notifyEva(if (macos_audio_is_muted()) "AUDIO MUTED" else "AUDIO ENABLED", false);
            return;
        }
        // Clickable Game Speed cycle pill (0.5X -> 1.0X -> 1.5X -> 2.0X) on far top-right
        if (mouse_x >= state.viewport_w - 108 and mouse_x <= state.viewport_w - 6) {
            const cur_spd = macos_window_get_game_speed();
            const next_spd: f32 = if (cur_spd < 0.75) 1.0 else if (cur_spd < 1.25) 1.5 else if (cur_spd < 1.75) 2.0 else 0.5;
            macos_window_set_game_speed(next_spd);
            state.notifyEva(if (next_spd < 0.75) "SPEED: 0.5X SLOW" else if (next_spd < 1.25) "SPEED: 1.0X NORMAL" else if (next_spd < 1.75) "SPEED: 1.5X FAST" else "SPEED: 2.0X TURBO", false);
            return;
        }
    }

    // Clickable Control Group tabs just above bottom HUD (y: hud_top - 24 .. hud_top)
    if (left_clicked and mouse_y >= hud_top - 26 and mouse_y < hud_top and mouse_x < 460) {
        var gx: f32 = 16;
        for (0..9) |g_idx| {
            if (state.countAliveInGroup(g_idx) == 0) continue;
            if (mouse_x >= gx and mouse_x <= gx + 46) {
                state.recallGroup(g_idx);
                return;
            }
            gx += 50;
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
            // Check clickable squad composition filter chips (Click = isolate type, Shift+Click = exclude type!)
            const insp_x = hud.insp_x;
            const insp_y = state.viewport_h - 96.0;
            if (state.selected_unit_count > 1 and mouse_x >= insp_x + 10.0 and mouse_x <= insp_x + hud.insp_w - 10.0 and mouse_y >= insp_y + 24.0 and mouse_y <= insp_y + 44.0) {
                var counts: [12]u16 = @splat(0);
                for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
                    if (state.game_state.unit_manager.getUnitConst(u_idx)) |u| {
                        if (u.is_alive) counts[@intFromEnum(u.unit_type)] += 1;
                    }
                }
                const chip_w: f32 = (hud.insp_w - 28.0) / 3.0;
                var slot_i: usize = 0;
                for (counts, 0..) |cnt, ti| {
                    if (cnt == 0 or slot_i >= 3) continue;
                    const cx0 = insp_x + 10.0 + @as(f32, @floatFromInt(slot_i)) * (chip_w + 4.0);
                    if (mouse_x >= cx0 and mouse_x <= cx0 + chip_w) {
                        const ut: game.UnitType = @enumFromInt(ti);
                        state.filterSelectionByType(ut, shift);
                        playAudioCue(.UnitSelect, state.game_state.player_faction);
                        return;
                    }
                    slot_i += 1;
                }
            }

            // Check clickable inspector action buttons (driven by shared HudLayout!)
            const insp_mid = insp_x + hud.insp_w * 0.5;
            const insp_btn_y: f32 = state.viewport_h - 46;
            if (mouse_x >= insp_x and mouse_x <= insp_x + hud.insp_w and mouse_y >= insp_btn_y and mouse_y <= insp_btn_y + 24) {
                if (state.selected_unit_count > 0) {
                    const third = hud.insp_w / 3.0;
                    if (mouse_x <= insp_x + third) {
                        state.attack_move_mode = !state.attack_move_mode;
                        state.notifyEva(if (state.attack_move_mode) "ATTACK-MOVE: CLICK TARGET" else "ATTACK-MOVE CANCELLED", false);
                    } else if (mouse_x <= insp_x + third * 2.0) {
                        var any_held = false;
                        for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
                            if (state.game_state.unit_manager.getUnit(u_idx)) |u| {
                                if (u.is_alive and u.unit_type != .Worker) {
                                    u.toggleHoldPosition();
                                    if (u.hold_position) any_held = true;
                                }
                            }
                        }
                        state.notifyEva(if (any_held) "STANCE: HOLD POSITION" else "STANCE: GUARD", false);
                    } else {
                        state.stopSelectedUnits();
                        state.attack_move_mode = false;
                    }
                    return;
                } else if (state.game_state.selected_building_index) |bld_idx| {
                    if (state.game_state.building_manager.getBuilding(bld_idx)) |bld| {
                        if (bld.is_alive and bld.faction == state.game_state.player_faction) {
                            if (mouse_x <= insp_mid) {
                                if (bld.health < bld.max_health) {
                                    bld.is_repairing = !bld.is_repairing;
                                    state.notifyEva(if (bld.is_repairing) "REPAIRING BUILDING" else "REPAIR STOPPED", false);
                                }
                            } else {
                                const refund = bld.sellValue();
                                const q_refund = state.game_state.production_queue.cancelForBuilding(bld_idx);
                                state.game_state.player_money += refund + q_refund;
                                bld.is_alive = false;
                                bld.health = 0;
                                state.rebuildNavGrid();
                                state.addExplosion(bld.centerX(), bld.centerY(), 28.0);
                                state.game_state.selected_building_index = null;
                                state.notifyEva("BUILDING SOLD", false);
                            }
                            return;
                        }
                    }
                }
            }

            // Check Generals Powers HUD buttons (3 buttons: [V] Spy, [U] Repair, [B] Strike!)
            const pwr_x = hud.pwr_x;
            const pwr_w = hud.pwr_btn_w;
            const pwr_2x = pwr_x + pwr_w + hud.pwr_gap;
            const pwr_3x = pwr_2x + pwr_w + hud.pwr_gap;
            if (hud.show_powers and mouse_x >= pwr_x and mouse_x <= pwr_x + pwr_w) {
                if (state.powers.beginTargeting(.SpySatellite)) {
                    state.notifyEva("SPY SATELLITE: CLICK TARGET", false);
                } else {
                    state.notifyEva("SPY SATELLITE RECHARGING", true);
                }
            } else if (hud.show_powers and mouse_x >= pwr_2x and mouse_x <= pwr_2x + pwr_w) {
                if (state.powers.beginTargeting(.EmergencyRepair)) {
                    state.notifyEva("EMERGENCY REPAIR: CLICK TARGET", false);
                } else {
                    state.notifyEva("EMERGENCY REPAIR RECHARGING", true);
                }
            } else if (hud.show_powers and mouse_x >= pwr_3x and mouse_x <= pwr_3x + pwr_w) {
                if (state.powers.beginTargeting(.FactionStrike)) {
                    state.notifyEva("GENERAL'S STRIKE: CLICK TARGET", false);
                } else {
                    state.notifyEva("GENERAL'S STRIKE RECHARGING", true);
                }
            } else if (state.game_state.selected_building_index) |bld_idx| {
                if (state.game_state.building_manager.getBuilding(bld_idx)) |building| {
                    handleBuildButtonClick(state, building, bld_idx, mouse_x, shift);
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
                    // Check if right-clicking an active construction site with workers selected
                    var clicked_site: ?usize = null;
                    for (state.construction_manager.sites[0..state.construction_manager.count], 0..) |site, s_idx| {
                        if (!site.is_active or site.faction != state.game_state.player_faction) continue;
                        if (world_x >= site.x - 10 and world_x <= site.x + site.getWidth() + 10 and
                            world_y >= site.y - 10 and world_y <= site.y + site.getHeight() + 10)
                        {
                            clicked_site = s_idx;
                            break;
                        }
                    }

                    if (clicked_site) |s_idx| {
                        const site = state.construction_manager.sites[s_idx];
                        var assigned_builder = false;
                        for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
                            if (state.game_state.unit_manager.getUnit(u_idx)) |u| {
                                if (u.is_alive and u.unit_type == .Worker) {
                                    if (state.worker_manager.getWorkerData(u_idx)) |wd| {
                                        wd.assignBuildSite(site.centerX(), site.centerY());
                                        u.moveToPath(&state.nav_grid, site.centerX(), site.centerY(), false);
                                        assigned_builder = true;
                                    }
                                }
                            }
                        }
                        if (assigned_builder) {
                            state.addOrderMarker(site.centerX(), site.centerY(), false);
                            return;
                        }
                    }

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
        } else {
            // Right-clicking an active friendly construction site with no units selected cancels it (75% refund!)
            var cancelled_site = false;
            for (state.construction_manager.sites[0..state.construction_manager.count], 0..) |site, s_idx| {
                if (!site.is_active or site.faction != state.game_state.player_faction) continue;
                if (world_x >= site.x - 8 and world_x <= site.x + site.getWidth() + 8 and
                    world_y >= site.y - 8 and world_y <= site.y + site.getHeight() + 8)
                {
                    const refund: i32 = @divTrunc(game.types.getBuildingStats(site.building_type).cost * 3, 4);
                    state.game_state.player_money += refund;
                    state.addExplosion(site.centerX(), site.centerY(), 22.0);
                    state.addFloatingText(site.centerX(), site.centerY() - 14, "CANCELLED +75%", 1.0, 0.85, 0.25);
                    state.construction_manager.removeSite(s_idx);
                    state.notifyEva("CONSTRUCTION CANCELLED - 75% REFUNDED", false);
                    cancelled_site = true;
                    break;
                }
            }
            if (!cancelled_site) {
                if (state.game_state.selected_building_index) |bld_idx| {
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
    }
}

fn getWarFactoryRoster(faction: game.Faction) [4]game.UnitType {
    return switch (faction) {
        .USA => .{ .Humvee, .Crusader, .Paladin, .Comanche },
        .China => .{ .Battlemaster, .QuadCannon, .Overlord, .Worker },
        .GLA => .{ .Technical, .Scorpion, .QuadCannon, .Worker },
    };
}

fn queueBatchUnits(state: *MainState, unit_type: game.UnitType, bld_idx: usize, batch: bool) void {
    const count: usize = if (batch) 5 else 1;
    var queued: usize = 0;
    for (0..count) |_| {
        if (state.game_state.queueProduction(unit_type, bld_idx)) {
            queued += 1;
        } else break;
    }
    if (queued == 0) {
        state.notifyEva("INSUFFICIENT FUNDS OR QUEUE FULL", true);
        playAudioCue(.InsufficientFunds, state.game_state.player_faction);
    }
}

fn triggerBuildSlot(state: *MainState, building: *game.Building, bld_idx: usize, btn_i: usize, shift_batch: bool) void {
    if (building.building_type == .Barracks) {
        const ut: ?game.UnitType = if (btn_i == 0) .Infantry else if (btn_i == 1) .Worker else null;
        if (ut) |unit_type| {
            queueBatchUnits(state, unit_type, bld_idx, shift_batch);
        }
    } else if (building.building_type == .WarFactory) {
        const roster = getWarFactoryRoster(state.game_state.player_faction);
        if (btn_i < roster.len) {
            queueBatchUnits(state, roster[btn_i], bld_idx, shift_batch);
        } else if (btn_i == 4) {
            if (state.game_state.purchaseArmorUpgrade()) {
                state.notifyEva("ARMOR UPGRADE COMPLETE! +25% UNIT HP", false);
                playAudioCue(.UpgradeComplete, state.game_state.player_faction);
            } else if (state.game_state.armor_upgraded) {
                state.notifyEva("ARMOR ALREADY UPGRADED", false);
            } else {
                state.notifyEva("INSUFFICIENT FUNDS ($1000)", true);
                playAudioCue(.InsufficientFunds, state.game_state.player_faction);
            }
        } else if (btn_i == 5) {
            if (state.game_state.purchaseWeaponUpgrade()) {
                state.notifyEva("WEAPON UPGRADE COMPLETE! +25% DAMAGE", false);
                playAudioCue(.UpgradeComplete, state.game_state.player_faction);
            } else if (state.game_state.weapon_upgraded) {
                state.notifyEva("WEAPONS ALREADY UPGRADED", false);
            } else {
                state.notifyEva("INSUFFICIENT FUNDS ($1200)", true);
                playAudioCue(.InsufficientFunds, state.game_state.player_faction);
            }
        }
    } else if (building.building_type == .CommandCenter) {
        const building_types = [_]game.BuildingType{ .PowerPlant, .Barracks, .WarFactory, .SupplyCenter, .DefenseTurret };
        if (btn_i < building_types.len) {
            const btype = building_types[btn_i];
            const cost = game.types.getBuildingStats(btype).cost;
            if (state.game_state.player_money >= cost) {
                state.game_state.player_money -= cost;
                state.construction_manager.startPlacement(btype, state.game_state.player_faction);
                state.notifyEva("SELECT BUILD LOCATION - RIGHT CLICK TO CANCEL", false);
            } else {
                state.notifyEva("INSUFFICIENT FUNDS", true);
                playAudioCue(.InsufficientFunds, state.game_state.player_faction);
            }
        } else if (btn_i == 5) {
            queueBatchUnits(state, .Worker, bld_idx, shift_batch);
        }
    } else if (building.building_type == .SupplyCenter) {
        if (btn_i == 0) {
            if (state.game_state.purchaseSupplyUpgrade()) {
                // Boost all active player workers to 420 carry (+40%) and faster 2.2s harvest!
                for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count], 0..) |u, u_idx| {
                    if (u.is_alive and u.faction == state.game_state.player_faction and u.unit_type == .Worker) {
                        if (state.worker_manager.getWorkerData(u_idx)) |wd| {
                            wd.max_carry = 420;
                            wd.harvest_time = 2.2;
                        }
                    }
                }
                const upg_msg: []const u8 = switch (state.game_state.player_faction) {
                    .USA => "SUPPLY LINES COMPLETE! +40% CARRY & +25% SPEED",
                    .China => "HEAVY CONVOY COMPLETE! +40% CARRY & +25% SPEED",
                    .GLA => "WORKER SHOES COMPLETE! +40% CARRY & +25% SPEED",
                };
                state.notifyEva(upg_msg, false);
                playAudioCue(.UpgradeComplete, state.game_state.player_faction);
            } else if (state.game_state.supply_upgraded) {
                state.notifyEva("SUPPLY LOGISTICS ALREADY UPGRADED", false);
            } else {
                state.notifyEva("INSUFFICIENT FUNDS ($900)", true);
                playAudioCue(.InsufficientFunds, state.game_state.player_faction);
            }
        }
    }
}

fn handleBuildButtonClick(state: *MainState, building: *game.Building, bld_idx: usize, mouse_x: f32, shift_batch: bool) void {
    const btn_width: f32 = 64;
    const btn_spacing: f32 = 70;

    for (0..6) |btn_i| {
        const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * btn_spacing;
        if (mouse_x >= btn_x and mouse_x < btn_x + btn_width) {
            triggerBuildSlot(state, building, bld_idx, btn_i, shift_batch);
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

    // Soft separation & building + map obstacle collision avoidance
    state.game_state.unit_manager.resolveSeparation(dt);
    var obs_buf: [game.MAX_BUILDINGS + 12]game.units.ObstacleRect = undefined;
    var obs_count: usize = 0;
    for (state.game_state.building_manager.getBuildings()) |b| {
        if (!b.is_alive) continue;
        obs_buf[obs_count] = .{ .x = b.x, .y = b.y, .width = b.width, .height = b.height };
        obs_count += 1;
    }
    for (game.maps.getMapObstacles(state.current_map)) |mo| {
        if (obs_count < obs_buf.len) {
            obs_buf[obs_count] = mo.toRect();
            obs_count += 1;
        }
    }
    state.game_state.unit_manager.resolveObstacleCollisions(obs_buf[0..obs_count]);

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

    // War Factory vehicle repair & Barracks field healing
    if (state.game_state.building_manager.supportNearbyUnits(&state.game_state.unit_manager, dt) > 0 and state.frame_count % 14 == 0) {
        for (state.game_state.unit_manager.getUnits()) |u| {
            if (!u.is_alive or u.faction != state.game_state.player_faction or u.health >= u.max_health) continue;
            for (state.game_state.building_manager.getBuildings()) |b| {
                if (!b.is_alive or b.faction != u.faction) continue;
                if (b.building_type != .WarFactory and b.building_type != .Barracks) continue;
                if (u.distanceToPoint(b.centerX(), b.centerY()) <= 130.0) {
                    state.spawnParticle(u.x, u.y - 6, (state.nextRandFloat() - 0.5) * 18.0, -24.0, 4.0, 0.2, 0.96, 0.42, 0.55);
                    break;
                }
            }
        }
    }

    // Combat system (units vs units, units vs buildings, defense turrets, projectiles)
    processCombat(state, dt);

    // Update parallel per-building production (Barracks, War Factories, and CC train simultaneously!)
    var spawned_buf: [game.buildings.MAX_QUEUE_ITEMS]game.GameState.SpawnedUnit = undefined;
    const spawned_n = state.game_state.updateProductionParallel(dt * state.general_rank.productionSpeedMult(), &spawned_buf);
    for (spawned_buf[0..spawned_n]) |spawned| {
        if (spawned.unit_type == .Worker) {
            if (state.worker_manager.registerWorker(spawned.unit_idx)) |w_idx| {
                if (state.game_state.supply_upgraded) {
                    state.worker_manager.worker_data[w_idx].max_carry = 420;
                    state.worker_manager.worker_data[w_idx].harvest_time = 2.2;
                }
            }
        } else if (state.game_state.unit_manager.getUnit(spawned.unit_idx)) |u| {
            if (state.general_rank.trainsVeterans()) {
                _ = u.addKill();
                _ = u.addKill();
            }
            if (u.attack_move) {
                u.moveToPath(&state.nav_grid, u.attack_move_x, u.attack_move_y, true);
            }
        }
        state.units_trained += 1;
        state.notifyEva("UNIT READY", false);
        playAudioCue(.UnitReady, state.game_state.player_faction);
    }

    // Update AI production queues & active AI controllers (1v1 Duel or 1v1v1 FFA!)
    updateAIProduction(state, dt);
    var ai_built_any = false;
    const ai_n: usize = @min(2, state.active_enemy_count);
    for (0..ai_n) |i| {
        if (state.ai_enemies[i].updateWithWorld(
            dt,
            state.current_map,
            &state.game_state.unit_manager,
            &state.game_state.building_manager,
            &state.ai_production[i],
            &state.ai_money[i],
            &state.nav_grid,
            &state.derrick_manager,
            &state.crate_manager,
        )) {
            ai_built_any = true;
        }
    }
    if (ai_built_any) state.rebuildNavGrid();

    // Update Generals Powers & Hard AI telegraphed tactical strikes
    if (state.powers.updateWithRate(dt, state.general_rank.powerCooldownMult(), &state.game_state.unit_manager, &state.game_state.building_manager)) |ev| {
        state.addExplosion(ev.x, ev.y, ev.radius * 0.85);
        state.addCrater(ev.x, ev.y, ev.radius * 0.45);
        state.triggerShake(ev.x, ev.y, 7.0, 0.28);
        playAudioCue(.SuperweaponImpact, state.game_state.player_faction);
        state.enemies_destroyed += ev.kills;
        state.buildings_destroyed += ev.buildings_razed;
        if (ev.kills > 0 or ev.buildings_razed > 0) {
            state.awardGeneralXp(ev.kills * 15 + ev.buildings_razed * 40);
        }
        if (ev.buildings_razed > 0) state.rebuildNavGrid();
    }
    updateHardAIStrike(state, dt);

    // Update fog of war
    updateFogOfWar(state);

    // Update workers (resource gathering)
    updateWorkers(state, dt);

    // Update construction
    updateConstruction(state, dt);

    // Update capturable Oil Derricks (capture progress & passive income)
    if (state.derrick_manager.update(
        dt,
        &state.game_state.unit_manager,
        state.game_state.player_faction,
        &state.game_state.player_money,
        .{ state.ai_enemies[0].faction, state.ai_enemies[1].faction },
        &state.ai_money,
    )) |oev| {
        if (oev.is_capture) {
            if (oev.faction == state.game_state.player_faction) {
                state.notifyEva("OIL DERRICK CAPTURED! +$250 + PASSIVE INCOME", false);
                state.addFloatingText(oev.x, oev.y - 22, "+$250 CAPTURED!", 1.0, 0.88, 0.2);
                playAudioCue(.BuildingCaptured, state.game_state.player_faction);
                state.total_earned += 250;
                state.awardGeneralXp(35);
            } else {
                state.notifyEva("ENEMY CAPTURED AN OIL DERRICK!", true);
            }
        } else if (oev.faction == state.game_state.player_faction) {
            state.total_earned += 60;
            state.addFloatingText(oev.x, oev.y - 18, "+$60", 0.98, 0.86, 0.25);
        }
    }

    // Update battlefield crates (periodic spawns & unit pickups, obstacle-safe!)
    if (state.crate_manager.updateWithMap(
        dt,
        state.current_map,
        &state.game_state.unit_manager,
        state.game_state.player_faction,
        &state.game_state.player_money,
        .{ state.ai_enemies[0].faction, state.ai_enemies[1].faction },
        &state.ai_money,
    )) |pickup| {
        if (pickup.faction == state.game_state.player_faction) {
            const msg: []const u8 = switch (pickup.kind) {
                .Cash => "SUPPLY CRATE COLLECTED: +$500!",
                .Repair => "REPAIR CRATE: SQUAD RESTORED!",
                .Salvage => "SALVAGE CRATE: UNIT PROMOTED!",
            };
            state.notifyEva(msg, false);
            if (pickup.kind == .Cash) state.total_earned += 500;
            playAudioCue(if (pickup.kind == .Cash) .CashCrate else .UnitPromoted, state.game_state.player_faction);
            state.addOrderMarker(pickup.x, pickup.y, false);
            const popup: []const u8 = switch (pickup.kind) {
                .Cash => "+$500",
                .Repair => "REPAIRED!",
                .Salvage => "PROMOTED!",
            };
            const col: [3]f32 = switch (pickup.kind) {
                .Cash => .{ 1.0, 0.86, 0.2 },
                .Repair => .{ 0.25, 0.96, 0.42 },
                .Salvage => .{ 0.96, 0.5, 1.0 },
            };
            state.addFloatingText(pickup.x, pickup.y - 12, popup, col[0], col[1], col[2]);
            state.spawnExplosionBurst(pickup.x, pickup.y, 10);
            state.awardGeneralXp(20);
        }
    }

    // Update victory conditions, career stats & end music
    state.victory_checker.update(dt, &state.game_state.building_manager, &state.game_state.unit_manager, state.game_state.player_faction);
    if (state.victory_checker.isGameOver() and !state.played_end_music) {
        state.played_end_music = true;
        state.career_kills +|= state.enemies_destroyed;
        if (state.victory_checker.isVictory()) {
            state.career_wins +|= 1;
            const elapsed: u32 = @max(1, @as(u32, @intFromFloat(state.match_time)));
            if (state.career_best_sec == 0 or elapsed < state.career_best_sec) {
                state.career_best_sec = elapsed;
                state.new_record_set = true;
            }
        } else {
            state.career_losses +|= 1;
        }
        state.savePreferences();
        playEndMusic(state.game_state.player_faction, state.victory_checker.isVictory());
    }

    // Low-power transition alert
    const is_low_pwr = state.game_state.player_faction != .GLA and state.game_state.player_power < 0;
    if (is_low_pwr and !state.was_low_power) {
        state.notifyEva("LOW POWER! BUILD POWER PLANT", true);
        playAudioCue(.LowPower, state.game_state.player_faction);
    }
    state.was_low_power = is_low_pwr;

    // Update visual effects & timers
    updateExplosions(state, dt);
    updateMuzzleFlashes(state, dt);
    updateOrderMarkers(state, dt);
    updateParticlesAndPopups(state, dt);
    if (state.minimap_ping.is_active) {
        state.minimap_ping.timer -= dt;
        if (state.minimap_ping.timer <= 0) state.minimap_ping.is_active = false;
    }
    if (state.shake_timer > 0) {
        state.shake_timer = @max(0.0, state.shake_timer - dt);
        const damp = @min(1.0, state.shake_timer * 3.5);
        state.shake_offset_x = (state.nextRandFloat() * 2.0 - 1.0) * state.shake_intensity * damp;
        state.shake_offset_y = (state.nextRandFloat() * 2.0 - 1.0) * state.shake_intensity * damp;
        if (state.shake_timer <= 0) {
            state.shake_intensity = 0;
            state.shake_offset_x = 0;
            state.shake_offset_y = 0;
        }
    }
    if (state.eva_timer > 0) {
        state.eva_timer = @max(0.0, state.eva_timer - dt);
    }
    var bl_i: usize = 0;
    while (bl_i < state.battle_log_count) {
        state.battle_log[bl_i].timer -= dt;
        if (state.battle_log[bl_i].timer <= 0) {
            for (bl_i..state.battle_log_count - 1) |k| {
                state.battle_log[k] = state.battle_log[k + 1];
            }
            state.battle_log_count -= 1;
            continue;
        }
        bl_i += 1;
    }
    state.match_time += dt;

    state.frame_count += 1;
}

fn updateHardAIStrike(state: *MainState, dt: f32) void {
    if (state.difficulty != .Hard) return;

    if (state.ai_strike.is_active) {
        state.ai_strike.countdown -= dt;
        if (state.ai_strike.countdown <= 0) {
            state.ai_strike.is_active = false;
            const st = state.ai_strike;
            state.addExplosion(st.x, st.y, st.radius);
            state.addCrater(st.x, st.y, st.radius * 0.55);
            state.spawnExplosionBurst(st.x, st.y, 32);
            state.triggerShake(st.x, st.y, 8.0, 0.35);
            playAudioCue(.SuperweaponImpact, state.game_state.player_faction);

            for (state.game_state.unit_manager.getUnits()) |*u| {
                if (!u.is_alive or u.faction == st.source_faction) continue;
                const d = u.distanceToPoint(st.x, st.y);
                if (d <= st.radius) {
                    const falloff = 1.0 - (d / st.radius) * 0.45;
                    if (u.takeDamage(135.0 * falloff)) {
                        state.addExplosion(u.x, u.y, u.size);
                    }
                }
            }
            var any_bld_razed = false;
            for (state.game_state.building_manager.getBuildings()) |*b| {
                if (!b.is_alive or b.faction == st.source_faction) continue;
                const d = b.distanceToPoint(st.x, st.y);
                if (d <= st.radius) {
                    if (b.takeDamage(160.0)) any_bld_razed = true;
                }
            }
            if (any_bld_razed) state.rebuildNavGrid();
        }
        return;
    }

    state.ai_strike_cooldown -= dt;
    if (state.ai_strike_cooldown > 0) return;
    state.ai_strike_cooldown = 75.0;

    // Verify at least one enemy Command Center is alive to call artillery
    var caller: ?game.Faction = null;
    for (state.game_state.building_manager.getBuildings()) |b| {
        if (b.is_alive and b.faction != state.game_state.player_faction and b.building_type == .CommandCenter) {
            caller = b.faction;
            break;
        }
    }
    const enemy_fac = caller orelse return;

    // Target a player combat unit (giving player 3.5s warning to dodge!)
    for (state.game_state.unit_manager.getUnits()) |u| {
        if (u.is_alive and u.faction == state.game_state.player_faction and u.unit_type != .Worker) {
            state.ai_strike = .{
                .x = u.x,
                .y = u.y,
                .radius = 105.0,
                .countdown = 3.5,
                .source_faction = enemy_fac,
                .is_active = true,
            };
            state.notifyEva("WARNING: ENEMY ARTILLERY INCOMING - EVADE!", true);
            state.triggerMinimapPing(u.x, u.y);
            playAudioCue(.AirRaid, state.game_state.player_faction);
            return;
        }
    }
}

fn updateAIProduction(state: *MainState, dt: f32) void {
    for (0..2) |i| {
        if (state.ai_production[i].update(dt)) |completed| {
            if (state.game_state.building_manager.getBuilding(completed.building_idx)) |building| {
                if (building.is_alive) {
                    const spawn = building.getSpawnPoint();
                    var new_u = game.Unit.create(spawn.x, spawn.y, state.ai_enemies[i].faction, completed.unit_type);
                    if (state.ai_enemies[i].armor_upgraded) {
                        new_u.max_health *= 1.25;
                        new_u.health = new_u.max_health;
                    }
                    if (state.ai_enemies[i].weapon_upgraded and new_u.damage > 0) {
                        new_u.base_damage *= 1.25;
                        new_u.damage *= 1.25;
                    }
                    if (state.game_state.unit_manager.addUnit(new_u)) |u_idx| {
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

    // Reveal active Spy Satellite / strike zones
    state.powers.applyRevealToFog(&state.fog_of_war);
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
                                worker.stuck_timer = 0;
                            } else {
                                const mdx = unit.x - worker.last_x;
                                const mdy = unit.y - worker.last_y;
                                if (mdx * mdx + mdy * mdy < 16.0) {
                                    worker.stuck_timer += dt;
                                } else {
                                    worker.stuck_timer = 0;
                                    worker.last_x = unit.x;
                                    worker.last_y = unit.y;
                                }
                                if ((unit.isIdle() and unit.waypoint_count == 0) or worker.stuck_timer >= 3.5) {
                                    worker.stuck_timer = 0;
                                    unit.moveToPath(&state.nav_grid, pile.x, pile.y, false);
                                }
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
                                const was_depleted = pile.is_depleted;
                                const harvested = pile.harvest(worker.max_carry);
                                if (!was_depleted and pile.is_depleted and unit.faction == state.game_state.player_faction) {
                                    state.notifyEva("SUPPLY PILE DEPLETED - EXPAND OR CAPTURE OIL!", true);
                                }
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
                                    state.total_earned += worker.carried_resources;
                                    state.addFloatingText(unit.x, unit.y - 16, "+$300", 1.0, 0.88, 0.22);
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
                                const mdx = unit.x - worker.last_x;
                                const mdy = unit.y - worker.last_y;
                                if (mdx * mdx + mdy * mdy < 16.0) {
                                    worker.stuck_timer += dt;
                                } else {
                                    worker.stuck_timer = 0;
                                    worker.last_x = unit.x;
                                    worker.last_y = unit.y;
                                }
                                if ((unit.isIdle() and unit.waypoint_count == 0) or worker.stuck_timer >= 3.5) {
                                    worker.stuck_timer = 0;
                                    unit.moveToPath(&state.nav_grid, center_x, center_y, false);
                                }
                            }
                        } else {
                            worker.reset();
                        }
                    } else {
                        worker.reset();
                    }
                },
                .Building => {
                    // Stay at construction site until it completes, emitting welding sparks!
                    var site_exists = false;
                    for (state.construction_manager.sites[0..state.construction_manager.count]) |site| {
                        if (!site.is_active or site.faction != unit.faction) continue;
                        const sdx = site.centerX() - worker.target_site_x;
                        const sdy = site.centerY() - worker.target_site_y;
                        if (sdx * sdx + sdy * sdy < 400.0) {
                            site_exists = true;
                            const dist = unit.distanceToPoint(site.centerX(), site.centerY());
                            if (dist > 70.0) {
                                if (unit.isIdle() and unit.waypoint_count == 0) {
                                    unit.moveToPath(&state.nav_grid, site.centerX(), site.centerY(), false);
                                }
                            } else {
                                unit.stop();
                                unit.facePoint(site.centerX(), site.centerY());
                                if (state.frame_count % 8 == 0) {
                                    state.spawnParticle(
                                        site.centerX() + (state.nextRandFloat() - 0.5) * 32.0,
                                        site.centerY() + (state.nextRandFloat() - 0.5) * 28.0,
                                        (state.nextRandFloat() - 0.5) * 45.0,
                                        -25.0 - state.nextRandFloat() * 35.0,
                                        3.0,
                                        0.45,
                                        0.92,
                                        1.0,
                                        0.35,
                                    );
                                }
                            }
                            break;
                        }
                    }
                    if (!site_exists) {
                        // Construction finished! Automatically resume harvesting
                        worker.state = .Idle;
                    }
                },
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
            const new_bld_idx = state.game_state.building_manager.addBuilding(
                game.Building.create(site.x, site.y, site.building_type, site.faction),
            );
            state.rebuildNavGrid();
            // Auto-rebalance friendly workers to use a closer newly built Supply Center!
            if (site.building_type == .SupplyCenter and new_bld_idx != null) {
                if (state.game_state.building_manager.getBuildingConst(new_bld_idx.?)) |new_sc| {
                    const sc_x = new_sc.centerX();
                    const sc_y = new_sc.centerY();
                    for (state.game_state.unit_manager.getUnits(), 0..) |*u, u_idx| {
                        if (!u.is_alive or u.faction != site.faction or u.unit_type != .Worker) continue;
                        if (state.worker_manager.getWorkerData(u_idx)) |wd| {
                            if (wd.state == .Building) continue;
                            const ref_x: f32 = if (wd.target_pile) |pi| (if (state.supply_manager.getPile(pi)) |p| p.x else u.x) else u.x;
                            const ref_y: f32 = if (wd.target_pile) |pi| (if (state.supply_manager.getPile(pi)) |p| p.y else u.y) else u.y;
                            const new_d2 = (sc_x - ref_x) * (sc_x - ref_x) + (sc_y - ref_y) * (sc_y - ref_y);
                            var old_d2: f32 = 1e12;
                            if (wd.target_building) |old_bi| {
                                if (state.game_state.building_manager.getBuildingConst(old_bi)) |ob| {
                                    if (ob.is_alive) {
                                        old_d2 = (ob.centerX() - ref_x) * (ob.centerX() - ref_x) + (ob.centerY() - ref_y) * (ob.centerY() - ref_y);
                                    }
                                }
                            }
                            if (new_d2 < old_d2) {
                                wd.target_building = new_bld_idx.?;
                            }
                        }
                    }
                }
            }
            if (site.faction == state.game_state.player_faction) {
                state.notifyEva("CONSTRUCTION COMPLETE", false);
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
                if (state.frame_count % 10 == 0) {
                    state.spawnParticle(
                        b.centerX() + (state.nextRandFloat() - 0.5) * b.width * 0.6,
                        b.centerY() + (state.nextRandFloat() - 0.5) * b.height * 0.5,
                        (state.nextRandFloat() - 0.5) * 20.0,
                        -25.0,
                        4.0,
                        0.2,
                        0.96,
                        0.45,
                        0.55,
                    );
                }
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
            state.current_map,
            &state.game_state.building_manager,
            &state.supply_manager,
            fow_ptr,
        );
    }
}

fn processCombat(state: *MainState, dt: f32) void {
    if (state.streak_timer > 0) {
        state.streak_timer = @max(0.0, state.streak_timer - dt);
        if (state.streak_timer == 0) state.kill_streak = 0;
    }
    state.combat_system.stepWithOptions(
        &state.game_state.unit_manager,
        &state.game_state.building_manager,
        dt,
        state.game_state.player_faction,
        &state.nav_grid,
        state.active_match_mode.aiAllied(),
    );

    // Handle combat events (visual FX + audio cues + cleanup for destroyed buildings)
    for (state.combat_system.events[0..state.combat_system.event_count]) |ev| {
        const visible = !state.fog_enabled or ev.faction == state.game_state.player_faction or state.fog_of_war.isVisible(ev.x, ev.y);
        switch (ev.kind) {
            .WeaponFired => {
                state.addMuzzleFlash(ev.x, ev.y);
                if (visible) {
                    const cue: AudioCue = switch (ev.projectile_kind) {
                        .Bullet => .WeaponFire,
                        .Shell => .WeaponShell,
                        .Rocket => .WeaponRocket,
                        .Laser => .WeaponLaser,
                    };
                    playAudioCueAt(cue, state.game_state.player_faction, ev.x, ev.y, state);
                }
            },
            .UnitHit => {
                state.addExplosion(ev.x, ev.y, 10.0);
                if (visible) state.spawnExplosionBurst(ev.x, ev.y, 4);
            },
            .FlankHit => {
                if (ev.faction == state.game_state.player_faction) {
                    state.flank_hits += 1;
                }
                if (visible) {
                    state.addFloatingText(ev.x, ev.y - 16, "FLANK!", 1.0, 0.72, 0.18);
                    for (0..6) |_| {
                        const ang = state.nextRandFloat() * std.math.pi * 2.0;
                        const spd = 45.0 + state.nextRandFloat() * 65.0;
                        state.spawnParticle(ev.x, ev.y, @cos(ang) * spd, @sin(ang) * spd, 3.2, 1.0, 0.78, 0.22, 0.35);
                    }
                }
            },
            .UnitDestroyed => {
                state.addExplosion(ev.x, ev.y, ev.radius);
                state.addCrater(ev.x, ev.y, ev.radius * 0.45);
                if (visible) {
                    state.spawnExplosionBurst(ev.x, ev.y, 14);
                    playAudioCueAt(.Explosion, state.game_state.player_faction, ev.x, ev.y, state);
                }
                if (ev.faction == state.game_state.player_faction) {
                    state.units_lost += 1;
                    playAudioCue(.UnitLost, state.game_state.player_faction);
                    state.triggerMinimapPing(ev.x, ev.y);
                } else {
                    state.enemies_destroyed += 1;
                    state.kill_streak += 1;
                    state.streak_timer = 4.0;
                    if (state.kill_streak == 2) {
                        state.addFloatingText(ev.x, ev.y - 26, "DOUBLE KILL!", 1.0, 0.85, 0.25);
                    } else if (state.kill_streak == 3) {
                        state.addFloatingText(ev.x, ev.y - 26, "TRIPLE KILL!", 1.0, 0.65, 0.18);
                    } else if (state.kill_streak >= 4 and state.kill_streak % 2 == 0) {
                        state.addFloatingText(ev.x, ev.y - 26, "UNSTOPPABLE!", 1.0, 0.32, 0.22);
                    }
                    state.powers.onEnemyKilled(2.5);
                    state.awardGeneralXp(15);
                    if (state.enemies_destroyed % 4 == 0) {
                        _ = state.crate_manager.spawnCrate(ev.x, ev.y, .Salvage);
                    }
                }
            },
            .BuildingDestroyed => {
                state.rebuildNavGrid();
                state.addExplosion(ev.x, ev.y, ev.radius);
                state.addCrater(ev.x, ev.y, ev.radius * 0.65);
                state.addRubble(ev.x, ev.y, ev.radius * 0.9);
                if (visible) {
                    state.spawnExplosionBurst(ev.x, ev.y, 26);
                    state.triggerShake(ev.x, ev.y, 6.0, 0.25);
                    playAudioCueAt(.BuildingDestroyed, state.game_state.player_faction, ev.x, ev.y, state);
                }
                if (ev.faction == state.game_state.player_faction) {
                    state.notifyEva("BUILDING LOST!", true);
                    state.triggerMinimapPing(ev.x, ev.y);
                    playAudioCue(.BuildingLost, state.game_state.player_faction);
                } else {
                    state.buildings_destroyed += 1;
                    state.powers.onEnemyKilled(6.0);
                    state.awardGeneralXp(40);
                    _ = state.crate_manager.spawnCrate(ev.x, ev.y, .Cash);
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
                    state.notifyEva("UNIT PROMOTED!", false);
                    state.addFloatingText(ev.x, ev.y - 18, "PROMOTED!", 1.0, 0.85, 0.2);
                    for (0..12) |_| {
                        const ang = state.nextRandFloat() * std.math.pi * 2.0;
                        const spd = 30.0 + state.nextRandFloat() * 75.0;
                        state.spawnParticle(ev.x, ev.y, @cos(ang) * spd, @sin(ang) * spd, 4.0, 1.0, 0.88, 0.2, 0.65);
                    }
                    playAudioCue(.UnitPromoted, state.game_state.player_faction);
                }
            },
            .BaseUnderAttack => {
                state.notifyEva("BASE UNDER ATTACK!", true);
                state.triggerMinimapPing(ev.x, ev.y);
                playAudioCue(.BaseUnderAttack, state.game_state.player_faction);
            },
            .LaserIntercept => {
                state.addLaserBeam(ev.x, ev.y, ev.x2, ev.y2);
                if (visible) {
                    state.spawnExplosionBurst(ev.x2, ev.y2, 6);
                    playAudioCueAt(.WeaponLaser, state.game_state.player_faction, ev.x, ev.y, state);
                }
            },
            .SalvageBonus => {
                if (ev.faction == state.game_state.player_faction) {
                    state.game_state.player_money += 45;
                    state.total_earned += 45;
                    state.addFloatingText(ev.x, ev.y - 16, "+$45 SCRAP", 0.96, 0.78, 0.25);
                } else {
                    for (0..2) |ai_i| {
                        if (state.ai_enemies[ai_i].faction == ev.faction) {
                            state.ai_money[ai_i] += 45;
                            break;
                        }
                    }
                }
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

fn updateParticlesAndPopups(state: *MainState, dt: f32) void {
    // Emit biome-tinted dust/snow puffs & tank tread tracks behind moving vehicles + smoke/sparks from damaged armor
    if (state.frame_count % 6 == 0) {
        const is_snow = state.current_map == .AlpinePass;
        const dust_r: f32 = if (is_snow) 0.88 else 0.68;
        const dust_g: f32 = if (is_snow) 0.94 else 0.58;
        const dust_b: f32 = if (is_snow) 0.98 else 0.4;
        for (state.game_state.unit_manager.getUnits()) |u| {
            if (!u.is_alive or u.is_aircraft or u.unit_type == .Infantry) continue;
            if (!u.isIdle()) {
                state.spawnParticle(
                    u.x - @cos(u.angle) * (u.size * 0.45),
                    u.y - @sin(u.angle) * (u.size * 0.45),
                    (state.nextRandFloat() - 0.5) * 14.0,
                    (state.nextRandFloat() - 0.5) * 14.0,
                    4.0,
                    dust_r,
                    dust_g,
                    dust_b,
                    0.45,
                );
                if (state.frame_count % 12 == 0) {
                    state.addTread(u.x - @cos(u.angle) * (u.size * 0.25), u.y - @sin(u.angle) * (u.size * 0.25), u.angle, u.size * 0.34);
                }
            }
            if (u.health < u.max_health * 0.4) {
                state.spawnParticle(u.x, u.y - 4, (state.nextRandFloat() - 0.5) * 10.0, -18.0, 5.2, 0.2, 0.19, 0.19, 0.72);
                if (state.frame_count % 18 == 0) {
                    state.spawnParticle(u.x, u.y - 3, (state.nextRandFloat() - 0.5) * 32.0, -24.0, 2.8, 1.0, 0.65, 0.16, 0.32);
                }
            }
        }
        for (state.game_state.building_manager.getBuildings()) |b| {
            if (!b.is_alive or b.health >= b.max_health * 0.45) continue;
            state.spawnParticle(
                b.centerX() + (state.nextRandFloat() - 0.5) * 20.0,
                b.centerY() - 8,
                (state.nextRandFloat() - 0.5) * 12.0,
                -22.0,
                7.5,
                0.2,
                0.19,
                0.19,
                0.95,
            );
        }
        // Bright welding sparks flying off active construction sites!
        for (state.construction_manager.sites[0..state.construction_manager.count]) |site| {
            if (!site.is_active) continue;
            state.spawnParticle(
                site.centerX() + (state.nextRandFloat() - 0.5) * site.getWidth() * 0.65,
                site.centerY() + (state.nextRandFloat() - 0.5) * site.getHeight() * 0.5,
                (state.nextRandFloat() - 0.5) * 48.0,
                -28.0 - state.nextRandFloat() * 22.0,
                3.0,
                1.0,
                0.86,
                0.28,
                0.34,
            );
        }
    }

    // Emit wispy smoke trails behind flying rockets
    if (state.frame_count % 2 == 0) {
        for (state.combat_system.projectiles[0..state.combat_system.projectile_count]) |p| {
            if (!p.is_active or p.kind != .Rocket) continue;
            state.spawnParticle(
                p.x,
                p.y,
                (state.nextRandFloat() - 0.5) * 8.0,
                (state.nextRandFloat() - 0.5) * 8.0,
                4.2,
                0.78,
                0.78,
                0.8,
                0.28,
            );
        }
    }

    // Age laser intercept beams
    var lb_idx: usize = 0;
    while (lb_idx < state.laser_beam_count) {
        var lb = &state.laser_beams[lb_idx];
        lb.lifetime -= dt;
        if (lb.lifetime <= 0) {
            if (lb_idx < state.laser_beam_count - 1) {
                state.laser_beams[lb_idx] = state.laser_beams[state.laser_beam_count - 1];
            }
            state.laser_beam_count -= 1;
            continue;
        }
        lb_idx += 1;
    }

    // Age battlefield scorch craters & razed building rubble
    for (state.craters[0..state.crater_count]) |*c| {
        if (!c.is_active) continue;
        c.age += dt;
        if (c.age >= c.max_age) c.is_active = false;
    }
    for (state.rubble[0..state.rubble_count]) |*rb| {
        if (!rb.is_active) continue;
        rb.age += dt;
        if (rb.age >= rb.max_age) rb.is_active = false;
    }
    for (state.treads[0..state.tread_count]) |*tr| {
        if (!tr.is_active) continue;
        tr.age += dt;
        if (tr.age >= tr.max_age) tr.is_active = false;
    }

    var p_idx: usize = 0;
    while (p_idx < state.particle_count) {
        var p = &state.particles[p_idx];
        p.lifetime -= dt;
        if (p.lifetime <= 0) {
            if (p_idx < state.particle_count - 1) {
                state.particles[p_idx] = state.particles[state.particle_count - 1];
            }
            state.particle_count -= 1;
            continue;
        }
        p.x += p.vx * dt;
        p.y += p.vy * dt;
        p.vx *= 0.94;
        p.vy *= 0.94;
        p_idx += 1;
    }

    var f_idx: usize = 0;
    while (f_idx < state.floating_text_count) {
        var ft = &state.floating_texts[f_idx];
        ft.lifetime -= dt;
        if (ft.lifetime <= 0) {
            if (f_idx < state.floating_text_count - 1) {
                state.floating_texts[f_idx] = state.floating_texts[state.floating_text_count - 1];
            }
            state.floating_text_count -= 1;
            continue;
        }
        ft.y -= 26.0 * dt;
        f_idx += 1;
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

const RGB = struct { r: f32, g: f32, b: f32 };

fn getFactionColors(faction: game.Faction) RGB {
    return switch (faction) {
        .USA => .{ .r = 0.2, .g = 0.4, .b = 0.8 },
        .China => .{ .r = 0.8, .g = 0.2, .b = 0.2 },
        .GLA => .{ .r = 0.7, .g = 0.5, .b = 0.2 },
    };
}

fn drawText(renderer: *SpriteRenderer, ctx: *RenderContext, x: f32, y: f32, text: []const u8, scale: f32, r: f32, g: f32, b: f32, a: f32) void {
    font.drawText(sprite_renderer_draw_rect, renderer, ctx, x, y, text, scale, r, g, b, a);
}

fn drawTextCentered(renderer: *SpriteRenderer, ctx: *RenderContext, center_x: f32, y: f32, text: []const u8, scale: f32, r: f32, g: f32, b: f32, a: f32) void {
    font.drawTextCentered(sprite_renderer_draw_rect, renderer, ctx, center_x, y, text, scale, r, g, b, a);
}

fn renderGame(renderer: *SpriteRenderer, state: *const MainState) void {
    var ctx = sprite_renderer_begin_frame(renderer);
    if (ctx.render_encoder == null) return;

    if (state.in_main_menu) {
        renderMainMenu(renderer, &ctx, state);
        sprite_renderer_end_frame(renderer, &ctx);
        return;
    }

    // Terrain & persistent battlefield scorch craters
    renderTerrain(renderer, &ctx, state);
    renderCraters(renderer, &ctx, state);

    // Supply piles, Oil Derricks & collectible crates
    renderSupplyPiles(renderer, &ctx, state);
    renderOilDerricks(renderer, &ctx, state);
    renderCrates(renderer, &ctx, state);

    // Construction sites
    renderConstructionSites(renderer, &ctx, state);

    // Buildings (with fog check)
    renderBuildings(renderer, &ctx, state);

    // Tactical command path lines for selected units (shows A* waypoints & focus-fire targets!)
    renderSelectedCommandPaths(renderer, &ctx, state);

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

    // Attack-move or General's Power targeting cursor
    if (state.powers.targeting) |kind| {
        const mx = state.current_mouse_x;
        const my = state.current_mouse_y;
        const pulse: f32 = 0.75 + 0.25 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.2);
        if (kind == .SpySatellite) {
            sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 42, 0.2, 0.85, 1.0, pulse);
            sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 16, 0.2, 0.85, 1.0, 0.95);
            sprite_renderer_draw_line(renderer, &ctx, mx - 50, my, mx + 50, my, 2.0, 0.2, 0.85, 1.0, 0.85);
            sprite_renderer_draw_line(renderer, &ctx, mx, my - 50, mx, my + 50, 2.0, 0.2, 0.85, 1.0, 0.85);
        } else if (kind == .EmergencyRepair) {
            sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 210, 0.2, 0.96, 0.45, pulse * 0.65);
            sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 36, 0.3, 1.0, 0.55, 0.95);
            sprite_renderer_draw_line(renderer, &ctx, mx - 18, my, mx + 18, my, 4.0, 0.25, 1.0, 0.5, 0.95);
            sprite_renderer_draw_line(renderer, &ctx, mx, my - 18, mx, my + 18, 4.0, 0.25, 1.0, 0.5, 0.95);
        } else {
            sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 72, 1.0, 0.22, 0.12, pulse);
            sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 28, 1.0, 0.75, 0.15, 0.95);
            sprite_renderer_draw_line(renderer, &ctx, mx - 82, my, mx + 82, my, 2.5, 1.0, 0.22, 0.12, 0.9);
            sprite_renderer_draw_line(renderer, &ctx, mx, my - 82, mx, my + 82, 2.5, 1.0, 0.22, 0.12, 0.9);
        }
    } else if (state.patrol_mode) {
        const mx = state.current_mouse_x;
        const my = state.current_mouse_y;
        sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 16, 0.2, 0.85, 1.0, 0.95);
        sprite_renderer_draw_line(renderer, &ctx, mx - 22, my, mx + 22, my, 2.0, 0.2, 0.85, 1.0, 0.95);
        sprite_renderer_draw_line(renderer, &ctx, mx, my - 22, mx, my + 22, 2.0, 0.2, 0.85, 1.0, 0.95);
    } else if (state.attack_move_mode) {
        const mx = state.current_mouse_x;
        const my = state.current_mouse_y;
        sprite_renderer_draw_selection_circle(renderer, &ctx, mx, my, 14, 1.0, 0.2, 0.15, 0.95);
        sprite_renderer_draw_line(renderer, &ctx, mx - 20, my, mx + 20, my, 2.0, 1.0, 0.2, 0.15, 0.95);
        sprite_renderer_draw_line(renderer, &ctx, mx, my - 20, mx, my + 20, 2.0, 1.0, 0.2, 0.15, 0.95);
    }

    // Context-sensitive battlefield hover reticles & world hover nameplate!
    if (state.powers.targeting == null and !state.attack_move_mode and state.current_mouse_y > 40 and state.current_mouse_y < state.viewport_h - 104) {
        if (state.selected_unit_count > 0) {
            renderHoverContextReticle(renderer, &ctx, state);
        }
        renderWorldHoverTag(renderer, &ctx, state);
    }

    // UI
    renderUI(renderer, &ctx, state);

    // Tactical Intel scoreboard overlay (I key) & Quick Controls Help overlay (? / /)
    if (state.show_help_overlay and !state.victory_checker.isGameOver()) {
        renderHelpOverlay(renderer, &ctx, state);
    } else if (state.show_intel_overlay and !state.victory_checker.isGameOver()) {
        renderIntelOverlay(renderer, &ctx, state);
    }

    // Pause overlay
    if (macos_window_is_paused() and !state.victory_checker.isGameOver()) {
        renderPauseOverlay(renderer, &ctx, state);
    }

    // Game over overlay (render last, on top of everything)
    renderGameOverOverlay(renderer, &ctx, state);

    sprite_renderer_end_frame(renderer, &ctx);
}

fn renderMainMenu(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const vw = state.viewport_w;
    const vh = state.viewport_h;
    const cx = vw * 0.5;
    const cy = vh * 0.5;

    // Dark tactical military backdrop with subtle grid
    sprite_renderer_draw_rect(renderer, ctx, 0, 0, vw, vh, 0.06, 0.07, 0.09, 1.0);
    var gx: f32 = 0;
    while (gx < vw) : (gx += 48) {
        sprite_renderer_draw_rect(renderer, ctx, gx, 0, 1, vh, 0.14, 0.17, 0.22, 0.35);
    }
    var gy: f32 = 0;
    while (gy < vh) : (gy += 48) {
        sprite_renderer_draw_rect(renderer, ctx, 0, gy, vw, 1, 0.14, 0.17, 0.22, 0.35);
    }

    // Live animated tactical radar rings & rotating sweep behind Main Menu!
    const sweep_a = @as(f32, @floatFromInt(state.frame_count)) * 0.014;
    const rad_r = @min(vw, vh) * 0.42;
    sprite_renderer_draw_selection_circle(renderer, ctx, cx, cy, rad_r, 0.25, 0.62, 0.85, 0.12);
    sprite_renderer_draw_selection_circle(renderer, ctx, cx, cy, rad_r * 0.66, 0.25, 0.62, 0.85, 0.1);
    sprite_renderer_draw_selection_circle(renderer, ctx, cx, cy, rad_r * 0.33, 0.25, 0.62, 0.85, 0.08);
    sprite_renderer_draw_line(renderer, ctx, cx, cy, cx + @cos(sweep_a) * rad_r, cy + @sin(sweep_a) * rad_r, 2.5, 0.92, 0.72, 0.18, 0.22);
    for (0..5) |bi| {
        const ba = sweep_a * 0.4 + @as(f32, @floatFromInt(bi)) * 1.25;
        const br = rad_r * (0.28 + @as(f32, @floatFromInt(bi)) * 0.14);
        const bx_p = cx + @cos(ba) * br;
        const by_p = cy + @sin(ba) * br;
        sprite_renderer_draw_filled_circle(renderer, ctx, bx_p, by_p, 3.2, 0.96, 0.76, 0.2, 0.35);
    }

    // Top military gold accent bar
    sprite_renderer_draw_rect(renderer, ctx, 0, 0, vw, 6, 0.92, 0.72, 0.14, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, 0, vh - 6, vw, 6, 0.92, 0.72, 0.14, 1.0);

    // Title Banner & Career Record
    drawTextCentered(renderer, ctx, cx, cy - 262, "COMMAND & CONQUER", 2.4, 0.85, 0.88, 0.92, 0.9);
    drawTextCentered(renderer, ctx, cx, cy - 230, "GENERALS: ZERO HOUR", 3.9, 0.96, 0.76, 0.16, 1.0);
    if (state.career_wins + state.career_losses > 0) {
        var crbuf: [84]u8 = undefined;
        const crstr = if (state.career_best_sec > 0)
            std.fmt.bufPrint(&crbuf, "CAREER: {d}W-{d}L  |  KILLS: {d}  |  BEST WIN: {d:0>2}:{d:0>2}", .{
                state.career_wins,
                state.career_losses,
                state.career_kills,
                state.career_best_sec / 60,
                state.career_best_sec % 60,
            }) catch "SKIRMISH COMMAND CENTER"
        else
            std.fmt.bufPrint(&crbuf, "CAREER: {d}W-{d}L  |  KILLS: {d}", .{
                state.career_wins,
                state.career_losses,
                state.career_kills,
            }) catch "SKIRMISH COMMAND CENTER";
        drawTextCentered(renderer, ctx, cx, cy - 182, crstr, 1.45, 0.65, 0.86, 0.96, 0.96);
    } else {
        drawTextCentered(renderer, ctx, cx, cy - 182, "SKIRMISH COMMAND CENTER", 1.75, 0.55, 0.68, 0.82, 0.95);
    }

    // Faction Selection Section
    drawTextCentered(renderer, ctx, cx, cy - 142, "SELECT YOUR FACTION", 1.8, 0.82, 0.85, 0.9, 1.0);
    const factions = [_]game.Faction{ .USA, .China, .GLA };
    const sub1 = [_][]const u8{ "HIGH-TECH ARMOR", "HEAVY TANKS &", "FAST GUERRILLA" };
    const sub2 = [_][]const u8{ "& COMANCHE AIR", "OVERLORD POWER", "NO POWER NEEDED" };
    const card_w: f32 = 210;
    const card_h: f32 = 120;
    const card_gap: f32 = 24;
    const total_w = card_w * 3 + card_gap * 2;
    const start_x = cx - total_w * 0.5;
    const card_y = cy - 115;

    for (factions, 0..) |fac, i| {
        const bx = start_x + @as(f32, @floatFromInt(i)) * (card_w + card_gap);
        const selected = state.menu_faction == fac;
        const hovered = state.current_mouse_x >= bx and state.current_mouse_x <= bx + card_w and
            state.current_mouse_y >= card_y and state.current_mouse_y <= card_y + card_h;
        const fcol = getFactionColors(fac);

        const border_a: f32 = if (selected) 1.0 else if (hovered) 0.7 else 0.35;
        const br: f32 = if (selected) 0.98 else fcol.r;
        const bg: f32 = if (selected) 0.8 else fcol.g;
        const bb: f32 = if (selected) 0.2 else fcol.b;

        sprite_renderer_draw_rect(renderer, ctx, bx - 3, card_y - 3, card_w + 6, card_h + 6, br, bg, bb, border_a);
        sprite_renderer_draw_rect(renderer, ctx, bx, card_y, card_w, card_h, 0.1, 0.12, 0.16, 0.96);
        sprite_renderer_draw_rect(renderer, ctx, bx, card_y, card_w, 30, fcol.r, fcol.g, fcol.b, 0.88);
        drawTextCentered(renderer, ctx, bx + card_w * 0.5, card_y + 8, fac.name(), 2.2, 1.0, 1.0, 1.0, 1.0);
        drawTextCentered(renderer, ctx, bx + card_w * 0.5, card_y + 52, sub1[i], 1.4, 0.84, 0.86, 0.9, 1.0);
        drawTextCentered(renderer, ctx, bx + card_w * 0.5, card_y + 72, sub2[i], 1.4, 0.72, 0.76, 0.82, 1.0);
        if (selected) {
            drawTextCentered(renderer, ctx, bx + card_w * 0.5, card_y + 98, "* SELECTED *", 1.3, 0.98, 0.82, 0.2, 1.0);
        }
    }

    // Difficulty Selection
    drawTextCentered(renderer, ctx, cx, cy + 12, "AI DIFFICULTY", 1.6, 0.82, 0.85, 0.9, 1.0);
    const diffs = [_]game.Difficulty{ .Easy, .Normal, .Hard };
    const pill_w: f32 = 140;
    const pill_h: f32 = 34;
    const pill_gap: f32 = 18;
    const d_start_x = cx - (pill_w * 3 + pill_gap * 2) * 0.5;
    const pill_y = cy + 32;
    for (diffs, 0..) |diff, i| {
        const bx = d_start_x + @as(f32, @floatFromInt(i)) * (pill_w + pill_gap);
        const selected = state.menu_difficulty == diff;
        const hovered = state.current_mouse_x >= bx and state.current_mouse_x <= bx + pill_w and
            state.current_mouse_y >= pill_y and state.current_mouse_y <= pill_y + pill_h;
        sprite_renderer_draw_rect(renderer, ctx, bx - 2, pill_y - 2, pill_w + 4, pill_h + 4, if (selected) 0.95 else 0.35, if (selected) 0.76 else 0.4, if (selected) 0.18 else 0.48, if (selected or hovered) 0.95 else 0.5);
        sprite_renderer_draw_rect(renderer, ctx, bx, pill_y, pill_w, pill_h, if (selected) 0.2 else 0.11, if (selected) 0.22 else 0.13, if (selected) 0.28 else 0.17, 1.0);
        drawTextCentered(renderer, ctx, bx + pill_w * 0.5, pill_y + 11, diff.label(), 1.75, if (selected) 0.98 else 0.78, if (selected) 0.85 else 0.8, if (selected) 0.3 else 0.85, 1.0);
    }

    // Battlefield Map Selection
    drawTextCentered(renderer, ctx, cx, cy + 73, "BATTLEFIELD MAP", 1.6, 0.82, 0.85, 0.9, 1.0);
    const maps = [_]game.MapType{ .DesertFury, .TwinRivers, .UrbanFortress, .AlpinePass };
    const mp_w: f32 = 152;
    const mp_h: f32 = 34;
    const mp_gap: f32 = 10;
    const m_start_x = cx - (mp_w * 4 + mp_gap * 3) * 0.5;
    const mp_y = cy + 92;
    for (maps, 0..) |mp, i| {
        const bx = m_start_x + @as(f32, @floatFromInt(i)) * (mp_w + mp_gap);
        const selected = state.menu_map == mp;
        const hovered = state.current_mouse_x >= bx and state.current_mouse_x <= bx + mp_w and
            state.current_mouse_y >= mp_y and state.current_mouse_y <= mp_y + mp_h;
        sprite_renderer_draw_rect(renderer, ctx, bx - 2, mp_y - 2, mp_w + 4, mp_h + 4, if (selected) 0.28 else 0.32, if (selected) 0.85 else 0.38, if (selected) 0.96 else 0.46, if (selected or hovered) 0.95 else 0.5);
        sprite_renderer_draw_rect(renderer, ctx, bx, mp_y, mp_w, mp_h, if (selected) 0.14 else 0.1, if (selected) 0.22 else 0.12, if (selected) 0.28 else 0.16, 1.0);
        // Mini tactical map thumbnail on the left side of each map pill!
        const tx = bx + 4;
        const ty = mp_y + 5;
        const tw: f32 = 26;
        const th: f32 = 24;
        switch (mp) {
            .DesertFury => {
                sprite_renderer_draw_rect(renderer, ctx, tx, ty, tw, th, 0.6, 0.52, 0.34, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 6, ty + 6, 5, 4, 0.45, 0.34, 0.22, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 15, ty + 14, 5, 4, 0.45, 0.34, 0.22, 1.0);
            },
            .TwinRivers => {
                sprite_renderer_draw_rect(renderer, ctx, tx, ty, tw, th, 0.28, 0.45, 0.24, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 11, ty, 4, th, 0.14, 0.48, 0.78, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 10, ty + 4, 6, 2, 0.76, 0.72, 0.52, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 10, ty + 11, 6, 2, 0.76, 0.72, 0.52, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 10, ty + 18, 6, 2, 0.76, 0.72, 0.52, 1.0);
            },
            .UrbanFortress => {
                sprite_renderer_draw_rect(renderer, ctx, tx, ty, tw, th, 0.35, 0.36, 0.4, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx, ty + 10, tw, 4, 0.2, 0.21, 0.23, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 11, ty, 4, th, 0.2, 0.21, 0.23, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 4, ty + 3, 5, 4, 0.48, 0.5, 0.55, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 17, ty + 17, 5, 4, 0.48, 0.5, 0.55, 1.0);
            },
            .AlpinePass => {
                sprite_renderer_draw_rect(renderer, ctx, tx, ty, tw, th, 0.76, 0.82, 0.88, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 4, ty + 4, 7, 4, 0.36, 0.44, 0.54, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 15, ty + 4, 7, 4, 0.36, 0.44, 0.54, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 4, ty + 16, 7, 4, 0.36, 0.44, 0.54, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tx + 15, ty + 16, 7, 4, 0.36, 0.44, 0.54, 1.0);
            },
        }
        drawTextCentered(renderer, ctx, bx + 33 + (mp_w - 36) * 0.5, mp_y + 12, mp.label(), 1.1, if (selected) 0.4 else 0.78, if (selected) 0.95 else 0.82, if (selected) 1.0 else 0.88, 1.0);
    }

    // Match Mode (1v1 Duel / 1v1v1 FFA / 1v2 Allied Team) & Victory Condition Toggle
    const vm_y = cy + 144;
    const is_duel = state.menu_match_mode == .Duel1v1;
    const is_ffa = state.menu_match_mode == .FreeForAll;
    const is_team = state.menu_match_mode == .Team2v1;
    const is_hq = state.menu_victory_mode == .DestroyAllEnemyCommandCenters;
    sprite_renderer_draw_rect(renderer, ctx, cx - 310, vm_y, 116, 30, if (is_duel) 0.18 else 0.11, if (is_duel) 0.36 else 0.13, if (is_duel) 0.24 else 0.17, 1.0);
    drawTextCentered(renderer, ctx, cx - 252, vm_y + 10, "1V1 DUEL", 1.15, if (is_duel) 0.4 else 0.68, if (is_duel) 1.0 else 0.72, if (is_duel) 0.55 else 0.78, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, cx - 186, vm_y, 116, 30, if (is_ffa) 0.22 else 0.11, if (is_ffa) 0.32 else 0.13, if (is_ffa) 0.48 else 0.17, 1.0);
    drawTextCentered(renderer, ctx, cx - 128, vm_y + 10, "1V1V1 FFA", 1.15, if (is_ffa) 0.45 else 0.68, if (is_ffa) 0.9 else 0.72, if (is_ffa) 1.0 else 0.78, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, cx - 62, vm_y, 116, 30, if (is_team) 0.52 else 0.11, if (is_team) 0.2 else 0.13, if (is_team) 0.32 else 0.17, 1.0);
    drawTextCentered(renderer, ctx, cx - 4, vm_y + 10, "1V2 TEAM", 1.15, if (is_team) 1.0 else 0.68, if (is_team) 0.55 else 0.72, if (is_team) 0.72 else 0.78, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, cx + 66, vm_y, 118, 30, if (is_hq) 0.28 else 0.11, if (is_hq) 0.3 else 0.13, if (is_hq) 0.38 else 0.17, 1.0);
    drawTextCentered(renderer, ctx, cx + 125, vm_y + 10, "HQ DESTROY", 1.1, if (is_hq) 0.98 else 0.68, if (is_hq) 0.85 else 0.72, if (is_hq) 0.3 else 0.78, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, cx + 192, vm_y, 118, 30, if (!is_hq) 0.45 else 0.11, if (!is_hq) 0.18 else 0.13, if (!is_hq) 0.18 else 0.17, 1.0);
    drawTextCentered(renderer, ctx, cx + 251, vm_y + 10, "TOTAL WAR", 1.1, if (!is_hq) 1.0 else 0.68, if (!is_hq) 0.65 else 0.72, if (!is_hq) 0.35 else 0.78, 1.0);

    // Launch Button
    const launch_w: f32 = 280;
    const launch_h: f32 = 50;
    const launch_x = cx - launch_w * 0.5;
    const launch_y = cy + 190;
    const launch_hover = state.current_mouse_x >= launch_x and state.current_mouse_x <= launch_x + launch_w and
        state.current_mouse_y >= launch_y and state.current_mouse_y <= launch_y + launch_h;
    sprite_renderer_draw_rect(renderer, ctx, launch_x - 3, launch_y - 3, launch_w + 6, launch_h + 6, 1.0, 0.84, 0.22, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, launch_x, launch_y, launch_w, launch_h, if (launch_hover) 0.2 else 0.14, if (launch_hover) 0.55 else 0.42, if (launch_hover) 0.24 else 0.18, 1.0);
    drawTextCentered(renderer, ctx, cx, launch_y + 17, "LAUNCH SKIRMISH", 2.3, 1.0, 1.0, 1.0, 1.0);

    // Controls quick hint footer
    drawTextCentered(renderer, ctx, cx, vh - 46, "WASD/ARROWS/TRACKPAD: PAN | L-CLICK/DRAG: SELECT | R-CLICK: MOVE/ATTACK | H: BASE | SPACE: ALERT", 1.25, 0.62, 0.68, 0.75, 0.9);
    drawTextCentered(renderer, ctx, cx, vh - 28, "G: ATK-MOVE | K: HOLD | X: STOP | Q/E/Z/C: BUILD | V/B: POWERS | R: REPAIR | DEL: SELL | P: PAUSE", 1.25, 0.52, 0.58, 0.65, 0.9);
}

fn renderHelpOverlay(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const cx = state.viewport_w * 0.5;
    const cy = state.viewport_h * 0.5;
    const w: f32 = 620;
    const h: f32 = 340;
    const x = cx - w * 0.5;
    const y = cy - h * 0.5;

    sprite_renderer_draw_rect(renderer, ctx, x - 3, y - 3, w + 6, h + 6, 0.95, 0.76, 0.18, 0.92);
    sprite_renderer_draw_rect(renderer, ctx, x, y, w, h, 0.07, 0.09, 0.13, 0.96);
    drawTextCentered(renderer, ctx, cx, y + 16, "TACTICAL COMMAND REFERENCE", 2.0, 0.98, 0.82, 0.22, 1.0);

    const left_col = [_][]const u8{
        "CAMERA & NAVIGATION",
        "WASD / ARROWS / EDGE   PAN MAP",
        "H / SPACE              HQ / LAST ALERT",
        "MINIMAP CLICK/R-CLICK  PAN / ORDER",
        "",
        "ARMY & TACTICS",
        "G / J                  ATTACK-MOVE / PATROL",
        "T / K / X / L          SCAT/HOLD/STOP/FORM",
        "R / SHIFT+R (UNITS)    RETREAT / WOUNDED",
        "CTRL+1-9 / 1-9 (2X)    GROUPS / CENTER",
    };
    const right_col = [_][]const u8{
        "BASE & PRODUCTION",
        "F1 / F2 / F3 / F4      HQ/BKS/FAC/SUP",
        "Q / E / Z / C          BUILD SLOTS 1-4",
        "SHIFT + CLICK CARD     QUEUE 5X UNITS",
        "R / DEL / R-CLK SITE   REPAIR/SELL/CANCEL",
        "",
        "POWERS & SYSTEM",
        "V / U / B              SPY/REPAIR/STRIKE",
        "I / ? / P / ESC        INTEL/HELP/PAUSE",
        "+ / - / M / [ / ] / N  SPEED / AUDIO",
    };
    for (left_col, 0..) |line, li| {
        const ly = y + 54 + @as(f32, @floatFromInt(li)) * 23.0;
        const is_hdr = li == 0 or li == 5;
        drawText(renderer, ctx, x + 22, ly, line, if (is_hdr) 1.25 else 1.1, if (is_hdr) 0.4 else 0.88, if (is_hdr) 0.9 else 0.9, if (is_hdr) 1.0 else 0.94, 1.0);
    }
    for (right_col, 0..) |line, ri| {
        const ry = y + 54 + @as(f32, @floatFromInt(ri)) * 23.0;
        const is_hdr = ri == 0 or ri == 6;
        drawText(renderer, ctx, cx + 10, ry, line, if (is_hdr) 1.25 else 1.1, if (is_hdr) 0.4 else 0.88, if (is_hdr) 0.9 else 0.9, if (is_hdr) 1.0 else 0.94, 1.0);
    }
    drawTextCentered(renderer, ctx, cx, y + h - 42, "TIP: REAR-ARMOR FLANK SHOTS DEAL +35% BONUS DAMAGE TO TANKS", 1.05, 0.98, 0.76, 0.22, 0.95);
    drawTextCentered(renderer, ctx, cx, y + h - 22, "PRESS [?] OR [ESC] TO CLOSE", 1.2, 0.62, 0.68, 0.75, 0.95);
}

fn renderIntelOverlay(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const cx = state.viewport_w * 0.5;
    const cy = state.viewport_h * 0.5;
    const w: f32 = 540;
    const h: f32 = 286;
    const x = cx - w * 0.5;
    const y = cy - h * 0.5;

    sprite_renderer_draw_rect(renderer, ctx, x - 3, y - 3, w + 6, h + 6, 0.28, 0.78, 0.95, 0.92);
    sprite_renderer_draw_rect(renderer, ctx, x, y, w, h, 0.07, 0.09, 0.13, 0.95);
    drawTextCentered(renderer, ctx, cx, y + 16, "TACTICAL INTEL & SCOREBOARD", 2.1, 0.4, 0.92, 1.0, 1.0);

    var mbuf: [72]u8 = undefined;
    const mstr = std.fmt.bufPrint(&mbuf, "MAP: {s}  |  AI: {s}", .{ state.current_map.label(), state.difficulty.label() }) catch "";
    drawTextCentered(renderer, ctx, cx, y + 42, mstr, 1.35, 0.78, 0.84, 0.9, 1.0);

    // Table header
    sprite_renderer_draw_rect(renderer, ctx, x + 20, y + 66, w - 40, 22, 0.14, 0.18, 0.25, 0.95);
    drawText(renderer, ctx, x + 30, y + 72, "FACTION", 1.3, 0.75, 0.82, 0.9, 1.0);
    drawText(renderer, ctx, x + 150, y + 72, "STATUS", 1.3, 0.75, 0.82, 0.9, 1.0);
    drawText(renderer, ctx, x + 280, y + 72, "UNITS", 1.3, 0.75, 0.82, 0.9, 1.0);
    drawText(renderer, ctx, x + 365, y + 72, "BLDGS", 1.3, 0.75, 0.82, 0.9, 1.0);
    drawText(renderer, ctx, x + 448, y + 72, "PWR", 1.3, 0.75, 0.82, 0.9, 1.0);

    const all_factions = [_]game.Faction{ .USA, .China, .GLA };
    for (all_factions, 0..) |fac, i| {
        const ry = y + 96 + @as(f32, @floatFromInt(i)) * 34.0;
        const fcol = getFactionColors(fac);
        const is_player = fac == state.game_state.player_faction;

        var u_cnt: usize = 0;
        for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count]) |u| {
            if (u.is_alive and u.faction == fac) u_cnt += 1;
        }
        var b_cnt: usize = 0;
        var has_cc = false;
        for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count]) |b| {
            if (b.is_alive and b.faction == fac) {
                b_cnt += 1;
                if (b.building_type == .CommandCenter) has_cc = true;
            }
        }
        const pwr = state.game_state.building_manager.calculatePower(fac);

        sprite_renderer_draw_rect(renderer, ctx, x + 20, ry - 4, w - 40, 28, if (is_player) 0.14 else 0.1, if (is_player) 0.2 else 0.12, if (is_player) 0.28 else 0.16, 0.92);
        sprite_renderer_draw_rect(renderer, ctx, x + 22, ry, 10, 20, fcol.r, fcol.g, fcol.b, 1.0);
        var fbuf: [24]u8 = undefined;
        const flbl = std.fmt.bufPrint(&fbuf, "{s}{s}", .{ fac.name(), if (is_player) " (YOU)" else "" }) catch fac.name();
        drawText(renderer, ctx, x + 38, ry + 5, flbl, 1.35, 0.96, 0.96, 0.98, 1.0);
        drawText(renderer, ctx, x + 150, ry + 5, if (has_cc) "ACTIVE" else "DEFEATED", 1.3, if (has_cc) 0.25 else 0.9, if (has_cc) 0.95 else 0.25, if (has_cc) 0.4 else 0.25, 1.0);

        var c1: [16]u8 = undefined;
        var c2: [16]u8 = undefined;
        var c3: [16]u8 = undefined;
        drawText(renderer, ctx, x + 292, ry + 5, std.fmt.bufPrint(&c1, "{d}", .{u_cnt}) catch "0", 1.35, 0.92, 0.94, 0.98, 1.0);
        drawText(renderer, ctx, x + 378, ry + 5, std.fmt.bufPrint(&c2, "{d}", .{b_cnt}) catch "0", 1.35, 0.92, 0.94, 0.98, 1.0);
        const p_str = if (fac == .GLA) "N/A" else std.fmt.bufPrint(&c3, "{d}", .{pwr.net}) catch "0";
        drawText(renderer, ctx, x + 452, ry + 5, p_str, 1.35, if (fac != .GLA and pwr.net < 0) 1.0 else 0.3, if (fac != .GLA and pwr.net < 0) 0.25 else 0.9, 0.92, 1.0);
    }

    // Player combat & tech summary
    var sbuf: [96]u8 = undefined;
    const sstr = std.fmt.bufPrint(&sbuf, "{s} ({d}XP) | K/D: {d}/{d} | FLANKS: {d} | RAZED: {d}", .{
        state.general_rank.title(),
        state.general_rank.xp,
        state.enemies_destroyed,
        state.units_lost,
        state.flank_hits,
        state.buildings_destroyed,
    }) catch "";
    drawTextCentered(renderer, ctx, cx, y + 210, sstr, 1.25, 0.96, 0.84, 0.28, 1.0);

    var ubuf: [96]u8 = undefined;
    const ustr = std.fmt.bufPrint(&ubuf, "ARMOR: {s} | WEAPONS: {s} | SUPPLY: {s}", .{
        if (state.game_state.armor_upgraded) "YES" else "NO",
        if (state.game_state.weapon_upgraded) "YES" else "NO",
        if (state.game_state.supply_upgraded) "YES" else "NO",
    }) catch "";
    drawTextCentered(renderer, ctx, cx, y + 234, ustr, 1.25, 0.68, 0.86, 0.96, 1.0);
    drawTextCentered(renderer, ctx, cx, y + 260, "PRESS [I] OR [ESC] TO CLOSE", 1.2, 0.6, 0.65, 0.72, 0.95);
}

fn renderPauseOverlay(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const vw = state.viewport_w;
    const vh = state.viewport_h;
    const cx = vw * 0.5;
    const cy = vh * 0.5;

    sprite_renderer_draw_rect(renderer, ctx, 0, 0, vw, vh, 0.0, 0.0, 0.0, 0.55);
    sprite_renderer_draw_rect(renderer, ctx, cx - 150, cy - 88, 300, 232, 0.1, 0.12, 0.16, 0.96);
    sprite_renderer_draw_rect(renderer, ctx, cx - 150, cy - 88, 300, 4, 0.95, 0.75, 0.18, 1.0);
    drawTextCentered(renderer, ctx, cx, cy - 64, "GAME PAUSED", 2.8, 0.98, 0.82, 0.22, 1.0);

    const labels = [_][]const u8{ "RESUME", "RESTART MATCH", "MAIN MENU" };
    const ys = [_]f32{ cy - 20, cy + 32, cy + 84 };
    for (labels, 0..) |lbl, i| {
        const hover = state.current_mouse_x >= cx - 110 and state.current_mouse_x <= cx + 110 and
            state.current_mouse_y >= ys[i] and state.current_mouse_y <= ys[i] + 40;
        sprite_renderer_draw_rect(renderer, ctx, cx - 110, ys[i], 220, 40, if (hover) 0.25 else 0.17, if (hover) 0.34 else 0.2, if (hover) 0.44 else 0.26, 1.0);
        drawTextCentered(renderer, ctx, cx, ys[i] + 13, lbl, 1.8, 0.95, 0.96, 0.98, 1.0);
    }
}

fn renderHoverContextReticle(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const wx = state.screenToWorldX(state.current_mouse_x);
    const wy = state.screenToWorldY(state.current_mouse_y);
    const pulse: f32 = 0.7 + 0.3 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.22);

    // Check if hovering a visible enemy unit -> Red target reticle!
    for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count]) |u| {
        if (!u.is_alive or u.faction == state.game_state.player_faction) continue;
        if (state.fog_enabled and !state.fog_of_war.isVisible(u.x, u.y)) continue;
        const dx = wx - u.x;
        const dy = wy - u.y;
        const r = @max(u.size * 0.7, 18.0);
        if (dx * dx + dy * dy <= r * r) {
            const sx = state.worldToScreenX(u.x);
            const sy = state.worldToScreenY(u.y);
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, u.size * 0.85, 1.0, 0.18, 0.14, pulse);
            sprite_renderer_draw_line(renderer, ctx, sx - 16, sy, sx - 7, sy, 2.0, 1.0, 0.2, 0.15, 0.95);
            sprite_renderer_draw_line(renderer, ctx, sx + 7, sy, sx + 16, sy, 2.0, 1.0, 0.2, 0.15, 0.95);
            return;
        }
    }

    // Check if hovering an enemy building -> Red target frame!
    for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count]) |b| {
        if (!b.is_alive or b.faction == state.game_state.player_faction) continue;
        if (state.fog_enabled and !state.fog_of_war.isRectExplored(b.x, b.y, b.width, b.height)) continue;
        if (wx >= b.x and wx <= b.x + b.width and wy >= b.y and wy <= b.y + b.height) {
            const sx = state.worldToScreenX(b.centerX());
            const sy = state.worldToScreenY(b.centerY());
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, @max(b.width, b.height) * 0.58, 1.0, 0.18, 0.14, pulse);
            return;
        }
    }

    // Check if any selected unit is a Worker hovering a supply pile or construction site
    var has_worker = false;
    for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
        if (state.game_state.unit_manager.getUnitConst(u_idx)) |u| {
            if (u.is_alive and u.unit_type == .Worker) {
                has_worker = true;
                break;
            }
        }
    }
    if (!has_worker) return;

    for (state.supply_manager.piles[0..state.supply_manager.count]) |pile| {
        if (pile.is_depleted) continue;
        const dx = wx - pile.x;
        const dy = wy - pile.y;
        if (dx * dx + dy * dy <= 38.0 * 38.0) {
            sprite_renderer_draw_selection_circle(renderer, ctx, state.worldToScreenX(pile.x), state.worldToScreenY(pile.y), 32.0, 1.0, 0.85, 0.2, pulse);
            return;
        }
    }
    for (state.construction_manager.sites[0..state.construction_manager.count]) |site| {
        if (!site.is_active or site.faction != state.game_state.player_faction) continue;
        if (wx >= site.x - 10 and wx <= site.x + site.getWidth() + 10 and wy >= site.y - 10 and wy <= site.y + site.getHeight() + 10) {
            sprite_renderer_draw_selection_circle(renderer, ctx, state.worldToScreenX(site.centerX()), state.worldToScreenY(site.centerY()), 42.0, 0.25, 0.9, 1.0, pulse);
            return;
        }
    }
}

fn renderWorldHoverTag(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const wx = state.screenToWorldX(state.current_mouse_x);
    const wy = state.screenToWorldY(state.current_mouse_y);
    var buf: [64]u8 = undefined;

    // Hovering any visible unit (friendly or enemy)
    for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count]) |u| {
        if (!u.is_alive) continue;
        if (state.fog_enabled and u.faction != state.game_state.player_faction and !state.fog_of_war.isVisible(u.x, u.y)) continue;
        const dx = wx - u.x;
        const dy = wy - u.y;
        const r = @max(u.size * 0.7, 16.0);
        if (dx * dx + dy * dy <= r * r) {
            const uname = game.types.getUnitName(u.unit_type, u.faction);
            const is_ally = u.faction == state.game_state.player_faction;
            // Live combat counter / flanking hint when hovering an enemy while combat units are selected!
            var suffix: []const u8 = "";
            if (!is_ally and state.selected_unit_count > 0) {
                for (state.selected_units[0..state.selected_unit_count]) |sel_i| {
                    if (state.game_state.unit_manager.getUnitConst(sel_i)) |su| {
                        if (!su.is_alive or su.damage <= 0) continue;
                        const flank_m = game.CombatSystem.getDirectionalArmorMultiplier(su.x, su.y, &u);
                        const dmg_m = game.CombatSystem.getDamageMultiplier(su.unit_type, u.unit_type);
                        if (flank_m > 1.05) {
                            suffix = " [FLANK +35%]";
                        } else if (dmg_m >= 1.20) {
                            suffix = " [STRONG]";
                        } else if (dmg_m <= 0.70) {
                            suffix = " [WEAK]";
                        }
                        break;
                    }
                }
            }
            const tag = std.fmt.bufPrint(&buf, "{s} {s} ({d:.0}/{d:.0}){s}", .{ u.faction.name(), uname, u.health, u.max_health, suffix }) catch uname;
            const tw = font.measureWidth(tag, 1.15) + 12.0;
            const sx = std.math.clamp(state.worldToScreenX(u.x), tw * 0.5 + 6.0, state.viewport_w - tw * 0.5 - 6.0);
            const sy = @max(46.0, state.worldToScreenY(u.y) - u.size * 0.5 - 32.0);
            sprite_renderer_draw_rect(renderer, ctx, sx - tw * 0.5, sy, tw, 17, 0.06, 0.08, 0.12, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, sx - tw * 0.5, sy, tw, 2, if (is_ally) 0.2 else 0.95, if (is_ally) 0.9 else 0.22, if (is_ally) 0.35 else 0.2, 0.95);
            drawTextCentered(renderer, ctx, sx, sy + 5, tag, 1.15, 0.96, 0.96, 0.98, 1.0);
            return;
        }
    }

    // Hovering any explored building
    for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count]) |b| {
        if (!b.is_alive) continue;
        if (state.fog_enabled and b.faction != state.game_state.player_faction and !state.fog_of_war.isRectExplored(b.x, b.y, b.width, b.height)) continue;
        if (wx >= b.x and wx <= b.x + b.width and wy >= b.y and wy <= b.y + b.height) {
            const bname = game.types.getBuildingName(b.building_type, b.faction);
            const tag = std.fmt.bufPrint(&buf, "{s} {s} ({d:.0}/{d:.0})", .{ b.faction.name(), bname, b.health, b.max_health }) catch bname;
            const tw = font.measureWidth(tag, 1.15) + 12.0;
            const sx = std.math.clamp(state.worldToScreenX(b.centerX()), tw * 0.5 + 6.0, state.viewport_w - tw * 0.5 - 6.0);
            const sy = @max(46.0, state.worldToScreenY(b.y) - 30.0);
            const is_ally = b.faction == state.game_state.player_faction;
            sprite_renderer_draw_rect(renderer, ctx, sx - tw * 0.5, sy, tw, 17, 0.06, 0.08, 0.12, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, sx - tw * 0.5, sy, tw, 2, if (is_ally) 0.2 else 0.95, if (is_ally) 0.9 else 0.22, if (is_ally) 0.35 else 0.2, 0.95);
            drawTextCentered(renderer, ctx, sx, sy + 5, tag, 1.15, 0.96, 0.96, 0.98, 1.0);
            return;
        }
    }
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

            // Deterministic hash for organic map-specific terrain variation
            const h = (col *% 73856093) ^ (row *% 19349663);
            const shade = @as(f32, @floatFromInt(h & 31)) / 31.0;
            const is_accent = ((h >> 5) & 7) == 0;
            var r: f32 = 0;
            var g: f32 = 0;
            var b: f32 = 0;
            switch (state.current_map) {
                .DesertFury => {
                    r = if (is_accent) 0.44 + shade * 0.08 else 0.58 + shade * 0.09;
                    g = if (is_accent) 0.50 + shade * 0.07 else 0.50 + shade * 0.08;
                    b = if (is_accent) 0.30 + shade * 0.05 else 0.33 + shade * 0.06;
                },
                .TwinRivers => {
                    r = if (is_accent) 0.46 + shade * 0.06 else 0.32 + shade * 0.08;
                    g = if (is_accent) 0.44 + shade * 0.07 else 0.48 + shade * 0.09;
                    b = if (is_accent) 0.28 + shade * 0.05 else 0.25 + shade * 0.06;
                },
                .UrbanFortress => {
                    r = if (is_accent) 0.33 + shade * 0.05 else 0.40 + shade * 0.06;
                    g = if (is_accent) 0.35 + shade * 0.05 else 0.41 + shade * 0.06;
                    b = if (is_accent) 0.37 + shade * 0.05 else 0.42 + shade * 0.06;
                },
                .AlpinePass => {
                    r = if (is_accent) 0.64 + shade * 0.06 else 0.76 + shade * 0.08;
                    g = if (is_accent) 0.71 + shade * 0.06 else 0.81 + shade * 0.07;
                    b = if (is_accent) 0.79 + shade * 0.06 else 0.87 + shade * 0.07;
                },
            }
            sprite_renderer_draw_rect(renderer, ctx, sx, sy, tw, th, r, g, b, 1.0);
        }
    }

    // Map-specific tactical landmarks (Highways, Rivers & Bridges, or Urban Plazas!)
    switch (state.current_map) {
        .DesertFury => {
            sprite_renderer_draw_line(renderer, ctx, 240 - cam_x, 240 - cam_y, 960 - cam_x, 680 - cam_y, 34.0, 0.34, 0.33, 0.31, 0.85);
            sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1580 - cam_x, 1020 - cam_y, 34.0, 0.34, 0.33, 0.31, 0.85);
            sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1560 - cam_x, 220 - cam_y, 30.0, 0.36, 0.34, 0.31, 0.80);
            sprite_renderer_draw_line(renderer, ctx, 240 - cam_x, 240 - cam_y, 960 - cam_x, 680 - cam_y, 2.0, 0.72, 0.66, 0.38, 0.45);
            sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1580 - cam_x, 1020 - cam_y, 2.0, 0.72, 0.66, 0.38, 0.45);
            sprite_renderer_draw_line(renderer, ctx, 960 - cam_x, 680 - cam_y, 1560 - cam_x, 220 - cam_y, 2.0, 0.72, 0.66, 0.38, 0.45);
        },
        .TwinRivers => {
            // Shimmering deep river segments matching exact collision geometry + flowing water currents + 3 steel bridges
            const shimmer: f32 = 0.04 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.08);
            const flow_off: f32 = @mod(state.match_time * 32.0, 48.0);
            for (game.maps.getMapObstacles(.TwinRivers)) |seg| {
                sprite_renderer_draw_rect(renderer, ctx, seg.x - 6 - cam_x, seg.y - cam_y, seg.width + 12, seg.height, 0.36, 0.34, 0.24, 0.8);
                sprite_renderer_draw_rect(renderer, ctx, seg.x - cam_x, seg.y - cam_y, seg.width, seg.height, 0.12, 0.38 + shimmer, 0.62 + shimmer, 0.94);
                sprite_renderer_draw_rect(renderer, ctx, seg.x + 12 - cam_x, seg.y - cam_y, seg.width - 24, seg.height, 0.18, 0.48 + shimmer, 0.72 + shimmer, 0.6);
                // Animated flowing current streaks
                var ry: f32 = seg.y + flow_off;
                while (ry < seg.y + seg.height - 16.0) : (ry += 48.0) {
                    sprite_renderer_draw_rect(renderer, ctx, seg.x + 18 - cam_x, ry - cam_y, 3.0, 14.0, 0.55, 0.82, 0.98, 0.32);
                    sprite_renderer_draw_rect(renderer, ctx, seg.x + 40 - cam_x, @min(seg.y + seg.height - 14.0, ry + 20.0) - cam_y, 2.5, 12.0, 0.55, 0.82, 0.98, 0.28);
                }
            }
            // Bridges at North, Center, and South crossings with steel guard rails
            const bridges = [_][4]f32{ .{ 895, 255, 130, 70 }, .{ 888, 645, 130, 80 }, .{ 915, 1035, 130, 70 } };
            for (bridges) |br| {
                sprite_renderer_draw_rect(renderer, ctx, br[0] - cam_x, br[1] - cam_y, br[2], br[3], 0.44, 0.43, 0.42, 0.98);
                sprite_renderer_draw_rect(renderer, ctx, br[0] - cam_x, br[1] - cam_y, br[2], 5, 0.75, 0.68, 0.25, 0.95);
                sprite_renderer_draw_rect(renderer, ctx, br[0] - cam_x, br[1] + br[3] - 5 - cam_y, br[2], 5, 0.75, 0.68, 0.25, 0.95);
            }
        },
        .UrbanFortress => {
            // Urban avenues + fortified central concrete square
            sprite_renderer_draw_rect(renderer, ctx, 0 - cam_x, 640 - cam_y, game.WORLD_WIDTH, 84, 0.24, 0.25, 0.27, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, 940 - cam_x, 0 - cam_y, 84, game.WORLD_HEIGHT, 0.24, 0.25, 0.27, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, 830 - cam_x, 540 - cam_y, 300, 280, 0.32, 0.33, 0.36, 0.92);
            sprite_renderer_draw_rect(renderer, ctx, 842 - cam_x, 552 - cam_y, 276, 256, 0.26, 0.27, 0.3, 0.9);
            // Indestructible urban concrete building blocks
            for (game.maps.getMapObstacles(.UrbanFortress)) |blk| {
                sprite_renderer_draw_rect(renderer, ctx, blk.x + 6 - cam_x, blk.y + 6 - cam_y, blk.width, blk.height, 0.0, 0.0, 0.0, 0.35);
                sprite_renderer_draw_rect(renderer, ctx, blk.x - cam_x, blk.y - cam_y, blk.width, blk.height, 0.34, 0.36, 0.4, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, blk.x + 8 - cam_x, blk.y + 8 - cam_y, blk.width - 16, blk.height - 16, 0.26, 0.28, 0.32, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, blk.x + 18 - cam_x, blk.y + 18 - cam_y, 24, 24, 0.42, 0.44, 0.48, 1.0);
            }
        },
        .AlpinePass => {
            // Packed icy convoy routes through central frozen basin & mountain passes
            sprite_renderer_draw_line(renderer, ctx, 240 - cam_x, 240 - cam_y, 950 - cam_x, 660 - cam_y, 32.0, 0.56, 0.63, 0.71, 0.85);
            sprite_renderer_draw_line(renderer, ctx, 950 - cam_x, 660 - cam_y, 1580 - cam_x, 1020 - cam_y, 32.0, 0.56, 0.63, 0.71, 0.85);
            sprite_renderer_draw_line(renderer, ctx, 950 - cam_x, 660 - cam_y, 1560 - cam_x, 220 - cam_y, 28.0, 0.58, 0.65, 0.72, 0.80);
            // Frozen glacial basin centerpiece
            sprite_renderer_draw_filled_circle(renderer, ctx, 940 - cam_x, 635 - cam_y, 115.0, 0.54, 0.74, 0.86, 0.35);
            sprite_renderer_draw_selection_circle(renderer, ctx, 940 - cam_x, 635 - cam_y, 115.0, 0.88, 0.94, 0.98, 0.5);
            // Sculpted snow-capped granite ridges
            for (game.maps.getMapObstacles(.AlpinePass)) |ridge| {
                sprite_renderer_draw_rect(renderer, ctx, ridge.x + 8 - cam_x, ridge.y + 8 - cam_y, ridge.width, ridge.height, 0.08, 0.14, 0.22, 0.32);
                sprite_renderer_draw_rect(renderer, ctx, ridge.x - cam_x, ridge.y - cam_y, ridge.width, ridge.height, 0.34, 0.41, 0.50, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, ridge.x + 12 - cam_x, ridge.y + 10 - cam_y, ridge.width - 24, ridge.height - 20, 0.48, 0.55, 0.64, 1.0);
                // Snow-capped summit crests
                sprite_renderer_draw_rect(renderer, ctx, ridge.x + 24 - cam_x, ridge.y + 18 - cam_y, ridge.width - 48, ridge.height * 0.34, 0.90, 0.95, 0.99, 0.95);
            }
        },
    }

    // Desert mesas
    if (state.current_map == .DesertFury) {
        for (game.maps.getMapObstacles(.DesertFury)) |rock| {
            sprite_renderer_draw_rect(renderer, ctx, rock.x + 5 - cam_x, rock.y + 5 - cam_y, rock.width, rock.height, 0.0, 0.0, 0.0, 0.28);
            sprite_renderer_draw_rect(renderer, ctx, rock.x - cam_x, rock.y - cam_y, rock.width, rock.height, 0.52, 0.41, 0.28, 1.0);
            sprite_renderer_draw_rect(renderer, ctx, rock.x + 10 - cam_x, rock.y + 8 - cam_y, rock.width - 20, rock.height - 16, 0.62, 0.5, 0.34, 1.0);
        }
    }

    // Concrete base aprons
    sprite_renderer_draw_rect(renderer, ctx, 90 - cam_x, 110 - cam_y, 380, 290, 0.45, 0.44, 0.41, 0.55);
    sprite_renderer_draw_rect(renderer, ctx, 1410 - cam_x, 860 - cam_y, 380, 290, 0.45, 0.42, 0.39, 0.55);
    sprite_renderer_draw_rect(renderer, ctx, 1440 - cam_x, 110 - cam_y, 320, 270, 0.47, 0.43, 0.36, 0.55);

    // Subtle map border
    sprite_renderer_draw_rect(renderer, ctx, map_sx, map_sy, game.WORLD_WIDTH, 4, 0.85, 0.65, 0.2, 0.7);
    sprite_renderer_draw_rect(renderer, ctx, map_sx, map_sy + game.WORLD_HEIGHT - 4, game.WORLD_WIDTH, 4, 0.85, 0.65, 0.2, 0.7);
    sprite_renderer_draw_rect(renderer, ctx, map_sx, map_sy, 4, game.WORLD_HEIGHT, 0.85, 0.65, 0.2, 0.7);
    sprite_renderer_draw_rect(renderer, ctx, map_sx + game.WORLD_WIDTH - 4, map_sy, 4, game.WORLD_HEIGHT, 0.85, 0.65, 0.2, 0.7);

    // Subtle drifting atmospheric cloud shadows across the battlefield
    const cloud_y = [_]f32{ 310.0, 740.0, 1140.0 };
    const cloud_r = [_]f32{ 130.0, 165.0, 115.0 };
    const cloud_spd = [_]f32{ 14.0, 10.5, 17.0 };
    for (0..3) |ci| {
        const cx_w = @mod(state.match_time * cloud_spd[ci] + @as(f32, @floatFromInt(ci)) * 730.0, game.WORLD_WIDTH + 340.0) - 170.0;
        const csx = cx_w - cam_x;
        const csy = cloud_y[ci] - cam_y;
        if (csx > -240 and csx < state.viewport_w + 240 and csy > -240 and csy < state.viewport_h + 240) {
            sprite_renderer_draw_filled_circle(renderer, ctx, csx, csy, cloud_r[ci], 0.0, 0.0, 0.04, 0.065);
            sprite_renderer_draw_filled_circle(renderer, ctx, csx + cloud_r[ci] * 0.45, csy - 18, cloud_r[ci] * 0.72, 0.0, 0.0, 0.04, 0.055);
        }
    }
}

fn renderCraters(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    // Persistent fading tank track treads on terrain
    const is_snow = state.current_map == .AlpinePass;
    const tr_r: f32 = if (is_snow) 0.42 else 0.22;
    const tr_g: f32 = if (is_snow) 0.50 else 0.19;
    const tr_b: f32 = if (is_snow) 0.60 else 0.15;
    for (state.treads[0..state.tread_count]) |tr| {
        if (!tr.is_active) continue;
        const sx = state.worldToScreenX(tr.x);
        const sy = state.worldToScreenY(tr.y);
        if (sx < -40 or sx > state.viewport_w + 40 or sy < -40 or sy > state.viewport_h + 40) continue;
        const fade = (1.0 - (tr.age / tr.max_age)) * (if (is_snow) @as(f32, 0.40) else @as(f32, 0.26));
        const cos_a = @cos(tr.angle);
        const sin_a = @sin(tr.angle);
        const px = -sin_a * tr.half_w;
        const py = cos_a * tr.half_w;
        const dx = cos_a * 4.5;
        const dy = sin_a * 4.5;
        sprite_renderer_draw_line(renderer, ctx, sx + px - dx, sy + py - dy, sx + px + dx, sy + py + dy, 3.0, tr_r, tr_g, tr_b, fade);
        sprite_renderer_draw_line(renderer, ctx, sx - px - dx, sy - py - dy, sx - px + dx, sy - py + dy, 3.0, tr_r, tr_g, tr_b, fade);
    }
    for (state.craters[0..state.crater_count]) |c| {
        if (!c.is_active) continue;
        const sx = state.worldToScreenX(c.x);
        const sy = state.worldToScreenY(c.y);
        if (sx < -60 or sx > state.viewport_w + 60 or sy < -60 or sy > state.viewport_h + 60) continue;
        const fade = 1.0 - (c.age / c.max_age);
        sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, c.radius, 0.12, 0.1, 0.08, 0.38 * fade);
        sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, c.radius * 0.52, 0.06, 0.05, 0.04, 0.48 * fade);
    }
    for (state.rubble[0..state.rubble_count]) |rb| {
        if (!rb.is_active) continue;
        const sx = state.worldToScreenX(rb.x);
        const sy = state.worldToScreenY(rb.y);
        if (sx < -80 or sx > state.viewport_w + 80 or sy < -80 or sy > state.viewport_h + 80) continue;
        const fade = @min(1.0, (1.0 - rb.age / rb.max_age) * 1.4);
        const hs = rb.size * 0.5;
        sprite_renderer_draw_rect(renderer, ctx, sx - hs, sy - hs * 0.85, rb.size, rb.size * 0.85, 0.16, 0.15, 0.14, 0.72 * fade);
        sprite_renderer_draw_rect(renderer, ctx, sx - hs * 0.7, sy - hs * 0.5, hs * 0.55, hs * 0.45, 0.28, 0.27, 0.25, 0.8 * fade);
        sprite_renderer_draw_rect(renderer, ctx, sx + hs * 0.1, sy + hs * 0.05, hs * 0.55, hs * 0.4, 0.25, 0.24, 0.22, 0.8 * fade);
        sprite_renderer_draw_line(renderer, ctx, sx - hs * 0.6, sy + hs * 0.3, sx + hs * 0.5, sy - hs * 0.4, 2.2, 0.1, 0.1, 0.1, 0.75 * fade);
    }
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
            var sbuf: [24]u8 = undefined;
            const s_str = std.fmt.bufPrint(&sbuf, "${d}", .{pile.resources}) catch "";
            drawTextCentered(renderer, ctx, sx, sy - pile_size / 2 - 26, s_str, 1.35, 0.98, 0.85, 0.2, 1.0);
        } else {
            sprite_renderer_draw_rect(renderer, ctx, sx - 10, sy - 2, 20, 4, 0.5, 0.3, 0.2, 0.5);
            sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy - 10, 4, 20, 0.5, 0.3, 0.2, 0.5);
            drawTextCentered(renderer, ctx, sx, sy - pile_size / 2 - 16, "EMPTY", 1.15, 0.75, 0.35, 0.3, 0.9);
        }
    }
}

fn renderOilDerricks(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const bob: f32 = @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.1) * 5.0;
    for (state.derrick_manager.derricks[0..state.derrick_manager.count]) |d| {
        const sx = state.worldToScreenX(d.x);
        const sy = state.worldToScreenY(d.y);
        if (sx < -80 or sx > state.viewport_w + 80 or sy < -80 or sy > state.viewport_h + 80) continue;

        // Concrete pad + capture radius ring
        sprite_renderer_draw_rect(renderer, ctx, sx - 26, sy - 24, 52, 48, 0.28, 0.28, 0.3, 0.95);
        const col: RGB = if (d.owner) |own| getFactionColors(own) else .{ .r = 0.55, .g = 0.55, .b = 0.58 };
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, 36.0, col.r, col.g, col.b, 0.45);

        // Steel derrick A-frame + animated pumpjack rocker arm
        sprite_renderer_draw_rect(renderer, ctx, sx - 16, sy - 16, 32, 32, col.r * 0.85, col.g * 0.85, col.b * 0.85, 1.0);
        sprite_renderer_draw_line(renderer, ctx, sx - 18, sy - 4 + bob, sx + 18, sy - 4 - bob, 5.0, 0.18, 0.18, 0.2, 1.0);
        sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 6.0, 0.95, 0.78, 0.18, 1.0);
        drawTextCentered(renderer, ctx, sx, sy - 36, "OIL", 1.25, 0.98, 0.84, 0.22, 1.0);

        // Capture progress bar when contested/capturing
        if (d.capture_progress > 0.01) {
            const ccol: RGB = if (d.capturing_faction) |cf| getFactionColors(cf) else .{ .r = 0.9, .g = 0.9, .b = 0.9 };
            sprite_renderer_draw_rect(renderer, ctx, sx - 26, sy + 28, 52, 7, 0.1, 0.1, 0.12, 0.92);
            sprite_renderer_draw_rect(renderer, ctx, sx - 25, sy + 29, 50 * d.capture_progress, 5, ccol.r, ccol.g, ccol.b, 1.0);
        }
    }
}

fn renderCrates(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const pulse: f32 = 0.65 + 0.35 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.14);
    for (state.crate_manager.crates[0..state.crate_manager.count]) |c| {
        if (!c.is_active) continue;
        if (state.fog_enabled and !state.fog_of_war.isExplored(c.x, c.y)) continue;

        const sx = state.worldToScreenX(c.x);
        const sy = state.worldToScreenY(c.y);
        if (sx < -40 or sx > state.viewport_w + 40 or sy < -40 or sy > state.viewport_h + 40) continue;

        const col: [3]f32 = switch (c.kind) {
            .Cash => .{ 1.0, 0.84, 0.18 },
            .Repair => .{ 0.2, 0.92, 0.38 },
            .Salvage => .{ 0.92, 0.38, 0.95 },
        };
        const glyph: []const u8 = switch (c.kind) {
            .Cash => "$",
            .Repair => "+",
            .Salvage => "*",
        };
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, 16.0, col[0], col[1], col[2], pulse * 0.75);
        sprite_renderer_draw_rect(renderer, ctx, sx - 10, sy - 10, 20, 20, col[0] * 0.45, col[1] * 0.45, col[2] * 0.45, 0.95);
        sprite_renderer_draw_rect(renderer, ctx, sx - 8, sy - 8, 16, 16, col[0], col[1], col[2], 1.0);
        drawTextCentered(renderer, ctx, sx, sy - 5, glyph, 1.4, 0.08, 0.08, 0.1, 1.0);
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

        // Tactical range preview ring when placing a Defense Turret!
        if (placement.building_type == .DefenseTurret) {
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, 250.0, r, g, 0.35, 0.55);
        }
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
        const flash_b: f32 = std.math.clamp(building.hit_flash / 0.13, 0.0, 1.0) * 0.55;
        const r = @min(1.0, colors.r + 0.1 + flash_b);
        const g = @min(1.0, colors.g + 0.1 + flash_b * 0.85);
        const b = @min(1.0, @max(0.0, colors.b - 0.1) + flash_b * 0.65);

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
                // Landing pad + rotating radar dish + live radar ring
                sprite_renderer_draw_rect(renderer, ctx, sx + 10, sy + 10, building.width - 20, building.height - 20, r * 0.85, g * 0.85, b * 0.85, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, cx, cy, 18, 0.25, 0.27, 0.3, 1.0);
                const radar_ang = @as(f32, @floatFromInt(state.frame_count)) * 0.04;
                sprite_renderer_draw_line(renderer, ctx, cx, cy, cx + @cos(radar_ang) * 18, cy + @sin(radar_ang) * 18, 3.5, 0.9, 0.92, 0.95, 1.0);
                if (building.faction == state.game_state.player_faction) {
                    sprite_renderer_draw_line(renderer, ctx, cx, cy, cx + @cos(radar_ang) * 32, cy + @sin(radar_ang) * 32, 2.0, 0.22, 0.92, 0.55, 0.38);
                    sprite_renderer_draw_selection_circle(renderer, ctx, cx, cy, 30, 0.22, 0.92, 0.55, 0.22);
                }
                sprite_renderer_draw_filled_circle(renderer, ctx, cx, cy, 5, 0.95, 0.8, 0.2, 1.0);
            },
            .PowerPlant => {
                // Twin cooling towers + dynamic pulsing power core (cyan when online, amber flicker on low power!)
                const pwr_ok = building.faction == .GLA or state.game_state.building_manager.calculatePower(building.faction).net >= 0;
                const core_pulse: f32 = 0.72 + 0.25 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.14 + building.x * 0.05);
                const cr: f32 = if (pwr_ok) 0.2 else 0.96;
                const cg: f32 = if (pwr_ok) 0.85 else 0.55;
                const cb: f32 = if (pwr_ok) 0.98 else 0.14;
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.3, cy, 13, 0.28, 0.3, 0.33, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.7, cy, 13, 0.28, 0.3, 0.33, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.3, cy, 7.5, cr, cg, cb, core_pulse);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + building.width * 0.7, cy, 7.5, cr, cg, cb, core_pulse);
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

        // Live green repair/medical tether beams from War Factory, Barracks & Command Center onto healing units!
        if (building.faction == state.game_state.player_faction and
            (building.building_type == .WarFactory or building.building_type == .Barracks or building.building_type == .CommandCenter))
        {
            const bwx = building.centerX();
            const bwy = building.centerY();
            const beam_pulse: f32 = 0.55 + 0.35 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.25);
            for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count]) |u| {
                if (!u.is_alive or u.faction != building.faction or u.health >= u.max_health) continue;
                const is_inf = u.unit_type == .Infantry or u.unit_type == .Worker;
                if (building.building_type == .CommandCenter and u.unit_type != .Worker) continue;
                if (building.building_type == .Barracks and !is_inf) continue;
                if (building.building_type == .WarFactory and is_inf) continue;
                if (u.distanceToPoint(bwx, bwy) <= 135.0) {
                    const ux = state.worldToScreenX(u.x);
                    const uy = state.worldToScreenY(u.y);
                    sprite_renderer_draw_line(renderer, ctx, cx, cy, ux, uy, 4.0, 0.16, 0.94, 0.42, 0.32 * beam_pulse);
                    sprite_renderer_draw_line(renderer, ctx, cx, cy, ux, uy, 1.8, 0.72, 1.0, 0.82, 0.85 * beam_pulse);
                    sprite_renderer_draw_filled_circle(renderer, ctx, ux, uy, 5.0, 0.25, 0.98, 0.48, 0.65 * beam_pulse);
                }
            }
        }

        // On-building live production progress bar for EVERY producing building simultaneously!
        if (building.faction == state.game_state.player_faction) {
            if (state.game_state.production_queue.getBuildingProgress(i)) |p| {
                sprite_renderer_draw_rect(renderer, ctx, sx, sy + building.height + 4, building.width, 5, 0.1, 0.12, 0.18, 0.9);
                sprite_renderer_draw_rect(renderer, ctx, sx + 1, sy + building.height + 5, (building.width - 2) * std.math.clamp(p, 0.0, 1.0), 3, 0.25, 0.88, 1.0, 1.0);
            }
        }

        // Health bar
        if (state.show_health_bars) {
            const health_pct = building.health / building.max_health;
            const hb_r: f32 = if (health_pct < 0.35) 0.9 else if (health_pct < 0.65) 0.9 else 0.1;
            const hb_g: f32 = if (health_pct < 0.35) 0.1 else if (health_pct < 0.65) 0.75 else 0.9;
            sprite_renderer_draw_rect(renderer, ctx, sx, sy - 10, building.width, 6, 0.1, 0.1, 0.1, 0.9);
            sprite_renderer_draw_rect(renderer, ctx, sx + 1, sy - 9, (building.width - 2) * health_pct, 4, hb_r, hb_g, 0.0, 1.0);
        }

        // Selection highlight, turret range ring & Rally point line
        if (state.game_state.selected_building_index) |sel_idx| {
            if (sel_idx == i) {
                sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy - 2, building.width + 4, 2, 0.1, 1.0, 0.2, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy + building.height, building.width + 4, 2, 0.1, 1.0, 0.2, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx - 2, sy, 2, building.height, 0.1, 1.0, 0.2, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, sx + building.width, sy, 2, building.height, 0.1, 1.0, 0.2, 1.0);
                if (building.building_type == .DefenseTurret) {
                    sprite_renderer_draw_selection_circle(renderer, ctx, cx, cy, 250.0, 0.25, 0.85, 1.0, 0.32);
                }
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

fn renderSelectedCommandPaths(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    if (state.selected_unit_count == 0) return;

    for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
        const unit = state.game_state.unit_manager.getUnitConst(u_idx) orelse continue;
        if (!unit.is_alive) continue;

        const is_forced_u = unit.forced_target_unit != null;
        const is_forced_b = unit.forced_target_building != null;
        const is_attack = unit.attack_move or is_forced_u or is_forced_b;

        const r: f32 = if (is_attack) 1.0 else 0.18;
        const g: f32 = if (is_attack) 0.28 else 0.95;
        const b: f32 = if (is_attack) 0.2 else 0.42;

        // If focus-firing a live enemy unit/building, draw line to it
        if (unit.forced_target_unit) |ftu| {
            if (state.game_state.unit_manager.getUnitConst(ftu)) |target| {
                if (target.is_alive) {
                    const ux = state.worldToScreenX(unit.x);
                    const uy = state.worldToScreenY(unit.y);
                    const tx = state.worldToScreenX(target.x);
                    const ty = state.worldToScreenY(target.y);
                    sprite_renderer_draw_line(renderer, ctx, ux, uy, tx, ty, 1.8, r, g, b, 0.55);
                    sprite_renderer_draw_selection_circle(renderer, ctx, tx, ty, target.size * 0.65, r, g, b, 0.65);
                    continue;
                }
            }
        }
        if (unit.forced_target_building) |ftb| {
            if (state.game_state.building_manager.getBuildingConst(ftb)) |tb| {
                if (tb.is_alive) {
                    const ux = state.worldToScreenX(unit.x);
                    const uy = state.worldToScreenY(unit.y);
                    const tx = state.worldToScreenX(tb.centerX());
                    const ty = state.worldToScreenY(tb.centerY());
                    sprite_renderer_draw_line(renderer, ctx, ux, uy, tx, ty, 1.8, r, g, b, 0.55);
                    sprite_renderer_draw_selection_circle(renderer, ctx, tx, ty, 24.0, r, g, b, 0.65);
                    continue;
                }
            }
        }

        if (unit.patrol_active) {
            const ax = state.worldToScreenX(unit.patrol_ax);
            const ay = state.worldToScreenY(unit.patrol_ay);
            const bx = state.worldToScreenX(unit.patrol_bx);
            const by = state.worldToScreenY(unit.patrol_by);
            sprite_renderer_draw_line(renderer, ctx, ax, ay, bx, by, 2.0, 0.22, 0.86, 1.0, 0.55);
            sprite_renderer_draw_selection_circle(renderer, ctx, ax, ay, 7.0, 0.22, 0.86, 1.0, 0.7);
            sprite_renderer_draw_selection_circle(renderer, ctx, bx, by, 7.0, 0.22, 0.86, 1.0, 0.7);
            continue;
        }

        if (unit.isIdle() and unit.waypoint_count == 0) continue;

        var prev_x = state.worldToScreenX(unit.x);
        var prev_y = state.worldToScreenY(unit.y);
        const cur_tx = state.worldToScreenX(unit.target_x);
        const cur_ty = state.worldToScreenY(unit.target_y);
        sprite_renderer_draw_line(renderer, ctx, prev_x, prev_y, cur_tx, cur_ty, 1.6, r, g, b, 0.48);
        prev_x = cur_tx;
        prev_y = cur_ty;

        if (unit.waypoint_count > 0) {
            var wi: usize = @as(usize, unit.waypoint_idx) + 1;
            while (wi < unit.waypoint_count) : (wi += 1) {
                const wx = state.worldToScreenX(unit.waypoints[wi][0]);
                const wy = state.worldToScreenY(unit.waypoints[wi][1]);
                sprite_renderer_draw_line(renderer, ctx, prev_x, prev_y, wx, wy, 1.6, r, g, b, 0.42);
                sprite_renderer_draw_filled_circle(renderer, ctx, wx, wy, 2.5, r, g, b, 0.55);
                prev_x = wx;
                prev_y = wy;
            }
        }
        sprite_renderer_draw_filled_circle(renderer, ctx, prev_x, prev_y, 3.5, r, g, b, 0.72);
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
        const base_colors = getFactionColors(unit.faction);
        const flash_u: f32 = std.math.clamp(unit.hit_flash / 0.13, 0.0, 1.0) * 0.6;
        const colors = RGB{
            .r = @min(1.0, base_colors.r + flash_u),
            .g = @min(1.0, base_colors.g + flash_u * 0.85),
            .b = @min(1.0, base_colors.b + flash_u * 0.65),
        };

        // Overlord Propaganda Aura ring, China Red-Star Horde Bonus ring, & Heroic Rank-3 Ace ring!
        if (unit.unit_type == .Overlord) {
            const aura_pulse: f32 = 0.2 + 0.12 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.1);
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, 135.0, 0.96, 0.36, 0.16, aura_pulse);
        } else if (unit.has_horde_bonus) {
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, unit.size * 0.64, 0.98, 0.22, 0.14, 0.55);
        }
        if (unit.veterancy >= 3) {
            const hero_pulse: f32 = 0.48 + 0.22 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.12);
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, unit.size * 0.80, 1.0, 0.82, 0.18, hero_pulse);
        }

        // Selection circle (+ subtle weapon range preview when single unit selected)
        if (unit.selected) {
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, unit.size * 0.72, 0.1, 1.0, 0.2, 0.95);
            if (state.selected_unit_count == 1 and unit.attack_range > 0) {
                sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, unit.attack_range, 0.2, 0.9, 0.4, 0.22);
            }
        }

        // Unit type silhouettes with directional hulls, treads, turrets, and elevated aircraft!
        const cos_a = @cos(unit.angle);
        const sin_a = @sin(unit.angle);
        const perp_x = -sin_a;
        const perp_y = cos_a;

        if (unit.unit_type == .Infantry) {
            // Compact soldier silhouette: shadow + shoulders + helmet + rifle
            sprite_renderer_draw_filled_circle(renderer, ctx, sx + 2, sy + 3, 7.0, 0.0, 0.0, 0.0, 0.3);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 7.5, colors.r, colors.g, colors.b, 1.0);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy - 1.5, 4.5, 0.92, 0.78, 0.62, 1.0);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy - 2.5, 4.0, colors.r * 0.75, colors.g * 0.75, colors.b * 0.75, 0.95);
            sprite_renderer_draw_line(renderer, ctx, sx + perp_x * 3.0, sy + perp_y * 3.0, sx + perp_x * 2.0 + cos_a * 13.5, sy + perp_y * 2.0 + sin_a * 13.5, 2.4, 0.16, 0.16, 0.19, 1.0);
        } else if (unit.unit_type == .Comanche) {
            // Airborne attack helicopter: offset ground shadow + sleek fuselage + tail boom + spinning twin rotors
            sprite_renderer_draw_filled_circle(renderer, ctx, sx + 11, sy + 14, half_size * 0.55, 0.0, 0.0, 0.0, 0.25);
            sprite_renderer_draw_line(renderer, ctx, sx + 11, sy + 14, sx + 11 - cos_a * half_size, sy + 14 - sin_a * half_size, 4.0, 0.0, 0.0, 0.0, 0.2);
            // Tail boom + tail stabilizer
            sprite_renderer_draw_line(renderer, ctx, sx, sy, sx - cos_a * (half_size * 1.15), sy - sin_a * (half_size * 1.15), 4.5, colors.r * 0.75, colors.g * 0.75, colors.b * 0.75, 1.0);
            const tx = sx - cos_a * (half_size * 1.15);
            const ty = sy - sin_a * (half_size * 1.15);
            sprite_renderer_draw_line(renderer, ctx, tx - perp_x * 6, ty - perp_y * 6, tx + perp_x * 6, ty + perp_y * 6, 3.0, colors.r * 0.6, colors.g * 0.6, colors.b * 0.6, 1.0);
            // Fuselage + cockpit canopy + side missile stub wings
            sprite_renderer_draw_line(renderer, ctx, sx - perp_x * 11, sy - perp_y * 11, sx + perp_x * 11, sy + perp_y * 11, 5.0, colors.r * 0.85, colors.g * 0.85, colors.b * 0.85, 1.0);
            sprite_renderer_draw_line(renderer, ctx, sx - cos_a * 7, sy - sin_a * 7, sx + cos_a * 11, sy + sin_a * 11, 11.0, colors.r, colors.g, colors.b, 1.0);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx + cos_a * 6, sy + sin_a * 6, 4.2, 0.28, 0.78, 0.95, 0.95);
            // Spinning main rotor blades
            const rotor = @as(f32, @floatFromInt(state.frame_count)) * 0.48;
            const rlen = half_size * 1.2;
            sprite_renderer_draw_line(renderer, ctx, sx - @cos(rotor) * rlen, sy - @sin(rotor) * rlen, sx + @cos(rotor) * rlen, sy + @sin(rotor) * rlen, 2.5, 0.14, 0.15, 0.18, 0.88);
            sprite_renderer_draw_line(renderer, ctx, sx + @sin(rotor) * rlen, sy - @cos(rotor) * rlen, sx - @sin(rotor) * rlen, sy + @cos(rotor) * rlen, 2.5, 0.14, 0.15, 0.18, 0.88);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 3.0, 0.82, 0.84, 0.88, 1.0);
        } else if (unit.unit_type == .Worker) {
            // Construction Dozer / Worker: shadow + tracks + yellow cab + steel dozer blade
            sprite_renderer_draw_rect(renderer, ctx, sx - half_size + 3, sy - half_size + 3, unit.size, unit.size, 0.0, 0.0, 0.0, 0.28);
            sprite_renderer_draw_rect(renderer, ctx, sx - half_size, sy - half_size, unit.size, unit.size, 0.18, 0.18, 0.2, 1.0);
            sprite_renderer_draw_rect(renderer, ctx, sx - half_size + 3, sy - half_size + 3, unit.size - 6, unit.size - 6, colors.r, colors.g, colors.b, 1.0);
            sprite_renderer_draw_rect(renderer, ctx, sx - half_size * 0.55, sy - half_size * 0.55, unit.size * 0.55, unit.size * 0.55, 0.95, 0.78, 0.15, 1.0);
            const bx = sx + cos_a * (half_size * 0.95);
            const by = sy + sin_a * (half_size * 0.95);
            sprite_renderer_draw_line(renderer, ctx, bx - sin_a * 10, by + cos_a * 10, bx + sin_a * 10, by - cos_a * 10, 4.8, 0.82, 0.82, 0.86, 1.0);
            if (state.worker_manager.unit_to_worker[unit_idx]) |w_idx| {
                if (state.worker_manager.worker_data[w_idx].carried_resources > 0) {
                    sprite_renderer_draw_rect(renderer, ctx, sx - 6, sy - 6, 12, 12, 1.0, 0.88, 0.2, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, sx - 4, sy - 4, 8, 8, 0.85, 0.65, 0.1, 1.0);
                }
            }
        } else if (unit.unit_type == .Humvee or unit.unit_type == .Technical) {
            // Fast recon truck: elongated directional chassis + windshield + roof turret
            const hl = half_size * 0.95;
            sprite_renderer_draw_line(renderer, ctx, sx + 3 - cos_a * hl, sy + 3 - sin_a * hl, sx + 3 + cos_a * hl, sy + 3 + sin_a * hl, unit.size * 0.72, 0.0, 0.0, 0.0, 0.28);
            sprite_renderer_draw_line(renderer, ctx, sx - cos_a * hl, sy - sin_a * hl, sx + cos_a * hl, sy + sin_a * hl, unit.size * 0.72, colors.r, colors.g, colors.b, 1.0);
            // Windshield cab
            const wx = sx + cos_a * (hl * 0.35);
            const wy = sy + sin_a * (hl * 0.35);
            sprite_renderer_draw_line(renderer, ctx, wx - perp_x * 6.5, wy - perp_y * 6.5, wx + perp_x * 6.5, wy + perp_y * 6.5, 4.0, 0.22, 0.34, 0.44, 0.95);
            // Roof machine gun
            sprite_renderer_draw_filled_circle(renderer, ctx, sx - cos_a * 2, sy - sin_a * 2, 4.5, 0.22, 0.23, 0.26, 1.0);
            sprite_renderer_draw_line(renderer, ctx, sx - cos_a * 2, sy - sin_a * 2, sx + cos_a * (hl * 1.15), sy + sin_a * (hl * 1.15), 2.8, 0.18, 0.18, 0.2, 1.0);
        } else {
            // Armored tanks & Quad Cannon: directional steel treads + hull + turret + faction signature details!
            const hl = half_size * 0.96;
            const tread_off = half_size * 0.68;
            // Ground shadow
            sprite_renderer_draw_line(renderer, ctx, sx + 3 - cos_a * hl, sy + 3 - sin_a * hl, sx + 3 + cos_a * hl, sy + 3 + sin_a * hl, unit.size * 0.95, 0.0, 0.0, 0.0, 0.28);
            // Left & right dark caterpillar treads
            sprite_renderer_draw_line(renderer, ctx, sx + perp_x * tread_off - cos_a * hl, sy + perp_y * tread_off - sin_a * hl, sx + perp_x * tread_off + cos_a * hl, sy + perp_y * tread_off + sin_a * hl, 5.5, 0.14, 0.14, 0.16, 1.0);
            sprite_renderer_draw_line(renderer, ctx, sx - perp_x * tread_off - cos_a * hl, sy - perp_y * tread_off - sin_a * hl, sx - perp_x * tread_off + cos_a * hl, sy - perp_y * tread_off + sin_a * hl, 5.5, 0.14, 0.14, 0.16, 1.0);
            // Main armored hull
            sprite_renderer_draw_line(renderer, ctx, sx - cos_a * (hl * 0.9), sy - sin_a * (hl * 0.9), sx + cos_a * (hl * 0.9), sy + sin_a * (hl * 0.9), unit.size * 0.72, colors.r, colors.g, colors.b, 1.0);
            // Turret body
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, half_size * 0.48, colors.r * 0.76, colors.g * 0.76, colors.b * 0.76, 1.0);

            const barrel_len = @max(6.0, half_size * 1.25 - unit.recoil * 5.5);
            const kick_x = sx - cos_a * (unit.recoil * 2.5);
            const kick_y = sy - sin_a * (unit.recoil * 2.5);
            if (unit.unit_type == .Overlord) {
                // Twin heavy Overlord cannons + glowing Propaganda Speaker dome!
                sprite_renderer_draw_line(renderer, ctx, kick_x + perp_x * 4.5, kick_y + perp_y * 4.5, kick_x + perp_x * 4.5 + cos_a * barrel_len, kick_y + perp_y * 4.5 + sin_a * barrel_len, 3.6, 0.18, 0.18, 0.22, 1.0);
                sprite_renderer_draw_line(renderer, ctx, kick_x - perp_x * 4.5, kick_y - perp_y * 4.5, kick_x - perp_x * 4.5 + cos_a * barrel_len, kick_y - perp_y * 4.5 + sin_a * barrel_len, 3.6, 0.18, 0.18, 0.22, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx - cos_a * 4, sy - sin_a * 4, 5.5, 0.96, 0.76, 0.18, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx - cos_a * 4, sy - sin_a * 4, 2.8, 0.95, 0.2, 0.15, 1.0);
            } else if (unit.unit_type == .QuadCannon) {
                // 4 parallel AA gun barrels!
                const offs = [_]f32{ -5.0, -1.8, 1.8, 5.0 };
                for (offs) |bo| {
                    sprite_renderer_draw_line(renderer, ctx, kick_x + perp_x * bo, kick_y + perp_y * bo, kick_x + perp_x * bo + cos_a * (barrel_len * 0.95), kick_y + perp_y * bo + sin_a * (barrel_len * 0.95), 1.8, 0.2, 0.2, 0.24, 1.0);
                }
            } else if (unit.unit_type == .Paladin) {
                // Heavy cannon + glowing cyan Point-Defense Laser emitter dome!
                sprite_renderer_draw_line(renderer, ctx, kick_x, kick_y, kick_x + cos_a * barrel_len, kick_y + sin_a * barrel_len, 4.6, 0.22, 0.24, 0.28, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx - cos_a * 3, sy - sin_a * 3, 4.2, 0.2, 0.88, 1.0, 0.95);
            } else if (unit.unit_type == .Scorpion) {
                // Main gun + side-mounted crimson rocket pod!
                sprite_renderer_draw_line(renderer, ctx, kick_x, kick_y, kick_x + cos_a * barrel_len, kick_y + sin_a * barrel_len, 3.5, 0.22, 0.22, 0.25, 1.0);
                sprite_renderer_draw_filled_circle(renderer, ctx, sx + perp_x * 6.5, sy + perp_y * 6.5, 3.6, 0.92, 0.38, 0.14, 1.0);
            } else {
                // Crusader / Battlemaster / standard main battle tank cannon
                sprite_renderer_draw_line(renderer, ctx, kick_x, kick_y, kick_x + cos_a * barrel_len, kick_y + sin_a * barrel_len, 3.8, 0.22, 0.22, 0.25, 1.0);
            }
        }

        // USA Orbiting Battle Repair Drone on Humvee, Crusader & Paladin!
        if (unit.faction == .USA and (unit.unit_type == .Humvee or unit.unit_type == .Crusader or unit.unit_type == .Paladin)) {
            const drone_ang = @as(f32, @floatFromInt(state.frame_count)) * 0.09 + @as(f32, @floatFromInt(unit_idx)) * 1.3;
            const dr_x = sx + @cos(drone_ang) * (half_size + 7.5);
            const dr_y = sy + @sin(drone_ang) * (half_size + 7.5);
            const repairing = unit.combat_idle_timer >= 3.0 and unit.health < unit.max_health;
            sprite_renderer_draw_filled_circle(renderer, ctx, dr_x, dr_y, 3.2, 0.78, 0.86, 0.94, 0.95);
            sprite_renderer_draw_filled_circle(renderer, ctx, dr_x, dr_y, 1.6, if (repairing) 0.2 else 0.3, if (repairing) 1.0 else 0.82, if (repairing) 0.45 else 1.0, 1.0);
            if (repairing) {
                sprite_renderer_draw_line(renderer, ctx, dr_x, dr_y, sx, sy, 1.6, 0.25, 0.96, 0.55, 0.75);
            }
        }

        // Veterancy chevrons / stars (gold pips above health bar) + Hold Position shield indicator
        if (unit.hold_position) {
            sprite_renderer_draw_filled_circle(renderer, ctx, sx + half_size, sy - half_size, 4.5, 0.25, 0.78, 1.0, 0.95);
        }
        if (unit.veterancy > 0) {
            var v: u8 = 0;
            while (v < unit.veterancy) : (v += 1) {
                const vx = sx - half_size + @as(f32, @floatFromInt(v)) * 7.5;
                const vy = sy - half_size - 17.0;
                const sr: f32 = if (unit.veterancy >= 3) 1.0 else if (unit.veterancy == 2) 0.45 else 0.98;
                const sg: f32 = if (unit.veterancy >= 3) 0.28 else if (unit.veterancy == 2) 0.92 else 0.82;
                const sb: f32 = if (unit.veterancy >= 3) 0.12 else if (unit.veterancy == 2) 1.0 else 0.16;
                sprite_renderer_draw_rect(renderer, ctx, vx - 1, vy - 1, 7, 7, 0.08, 0.08, 0.1, 0.9);
                sprite_renderer_draw_rect(renderer, ctx, vx, vy, 5, 5, sr, sg, sb, 1.0);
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

    // Paladin Point-Defense Laser intercept beams!
    for (state.laser_beams[0..state.laser_beam_count]) |lb| {
        if (!lb.is_active) continue;
        const a = lb.lifetime / lb.max_lifetime;
        const lx1 = state.worldToScreenX(lb.x1);
        const ly1 = state.worldToScreenY(lb.y1);
        const lx2 = state.worldToScreenX(lb.x2);
        const ly2 = state.worldToScreenY(lb.y2);
        sprite_renderer_draw_line(renderer, ctx, lx1, ly1, lx2, ly2, 5.0, 0.15, 0.85, 1.0, a * 0.55);
        sprite_renderer_draw_line(renderer, ctx, lx1, ly1, lx2, ly2, 2.0, 0.9, 1.0, 1.0, a);
        sprite_renderer_draw_filled_circle(renderer, ctx, lx2, ly2, 8.0 * a, 0.35, 0.95, 1.0, a);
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

    // Particles (dust, sparks, smoke plumes)
    for (state.particles[0..state.particle_count]) |p| {
        if (!p.is_active) continue;
        const sx = state.worldToScreenX(p.x);
        const sy = state.worldToScreenY(p.y);
        if (sx < -20 or sx > state.viewport_w + 20 or sy < -20 or sy > state.viewport_h + 20) continue;
        const alpha = (p.lifetime / p.max_lifetime) * 0.8;
        sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, p.size * 0.5, p.r, p.g, p.b, alpha);
    }

    // Floating popups (+$300, PROMOTED!, REPAIRED!)
    for (state.floating_texts[0..state.floating_text_count]) |ft| {
        if (!ft.is_active) continue;
        const sx = state.worldToScreenX(ft.x);
        const sy = state.worldToScreenY(ft.y);
        const alpha = @min(1.0, (ft.lifetime / ft.max_lifetime) * 1.6);
        drawTextCentered(renderer, ctx, sx + 1, sy + 1, ft.text, 1.45, 0.0, 0.0, 0.0, alpha * 0.8);
        drawTextCentered(renderer, ctx, sx, sy, ft.text, 1.45, ft.r, ft.g, ft.b, alpha);
    }

    // Telegraphed Hard AI Incoming Artillery Warning Zone
    if (state.ai_strike.is_active) {
        const st = state.ai_strike;
        const sx = state.worldToScreenX(st.x);
        const sy = state.worldToScreenY(st.y);
        const pulse: f32 = 0.65 + 0.35 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.3);
        const inner_r = st.radius * (1.0 - st.countdown / 3.5);
        sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, st.radius, 0.95, 0.12, 0.08, 0.16 * pulse);
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, st.radius, 1.0, 0.18, 0.1, pulse);
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, @max(6.0, inner_r), 1.0, 0.72, 0.15, 0.9);
        var tbuf: [24]u8 = undefined;
        const tstr = std.fmt.bufPrint(&tbuf, "INCOMING {d:.1}S", .{@max(0.0, st.countdown)}) catch "INCOMING!";
        drawTextCentered(renderer, ctx, sx, sy - 6, tstr, 1.45, 1.0, 0.92, 0.3, 1.0);
    }

    // Active Spy Satellite radar sweep ring
    if (state.powers.reveal.is_active) {
        const rev = state.powers.reveal;
        const sx = state.worldToScreenX(rev.x);
        const sy = state.worldToScreenY(rev.y);
        const sweep_ang = @as(f32, @floatFromInt(state.frame_count)) * 0.08;
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, rev.radius, 0.18, 0.82, 1.0, 0.55);
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, rev.radius * 0.5, 0.18, 0.82, 1.0, 0.3);
        sprite_renderer_draw_line(renderer, ctx, sx, sy, sx + @cos(sweep_ang) * rev.radius, sy + @sin(sweep_ang) * rev.radius, 3.0, 0.25, 0.95, 1.0, 0.7);
    }

    // Active Emergency Repair expanding green shockwave!
    if (state.powers.repair_pulse.is_active) {
        const rp = state.powers.repair_pulse;
        const prog = 1.0 - (rp.timer / rp.max_timer);
        const sx = state.worldToScreenX(rp.x);
        const sy = state.worldToScreenY(rp.y);
        const fade = 1.0 - prog;
        sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, rp.radius * (0.25 + prog * 0.75), 0.16, 0.94, 0.44, 0.18 * fade);
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, rp.radius * prog, 0.25, 1.0, 0.55, 0.95 * fade);
        sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, rp.radius, 0.22, 0.92, 0.45, 0.5 * fade);
    }

    // Active Faction Superweapon Strike visuals!
    if (state.powers.strike.is_active) {
        const st = state.powers.strike;
        const progress = 1.0 - (st.timer / st.max_timer);
        if (st.faction == .USA) {
            // Sweeping USA Particle Cannon orbital beam from the sky!
            const bx = state.worldToScreenX(st.x + @cos(progress * 6.28) * 32.0);
            const by = state.worldToScreenY(st.y + @sin(progress * 6.28) * 24.0);
            sprite_renderer_draw_line(renderer, ctx, bx, 0, bx, by, 32.0, 0.15, 0.72, 1.0, 0.45);
            sprite_renderer_draw_line(renderer, ctx, bx, 0, bx, by, 14.0, 0.65, 0.95, 1.0, 0.85);
            sprite_renderer_draw_line(renderer, ctx, bx, 0, bx, by, 5.0, 1.0, 1.0, 1.0, 1.0);
            sprite_renderer_draw_filled_circle(renderer, ctx, bx, by, 34.0, 0.3, 0.88, 1.0, 0.65);
            sprite_renderer_draw_filled_circle(renderer, ctx, bx, by, 16.0, 1.0, 1.0, 1.0, 0.95);
            sprite_renderer_draw_selection_circle(renderer, ctx, bx, by, 72.0, 0.35, 0.92, 1.0, 0.8);
        } else {
            // China Nuclear Barrage / GLA Scud Strike fiery shockwave zone
            const sx = state.worldToScreenX(st.x);
            const sy = state.worldToScreenY(st.y);
            const ring_r = 24.0 + @mod(progress * 4.0, 1.0) * 110.0;
            sprite_renderer_draw_selection_circle(renderer, ctx, sx, sy, ring_r, 1.0, 0.45, 0.1, 0.85);
            sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 38.0 * (1.0 - progress * 0.5), 1.0, 0.55, 0.1, 0.4);
        }
    }

    // Subtle biome ambient weather (Alpine snowfall flurries, Desert wind gusts, Twin Rivers water sparkles)
    const t_now = state.match_time;
    switch (state.current_map) {
        .AlpinePass => {
            var fi: u32 = 0;
            while (fi < 28) : (fi += 1) {
                const seed = @as(f32, @floatFromInt(fi));
                const fx = @mod(seed * 97.3 + t_now * (18.0 + @mod(seed, 5.0) * 4.0) + @sin(t_now * 1.4 + seed) * 14.0, state.viewport_w);
                const fy = @mod(seed * 63.7 + t_now * (34.0 + @mod(seed, 4.0) * 8.0), @max(120.0, state.viewport_h - 104.0));
                if (fy > 42.0) {
                    const fr: f32 = 1.6 + @mod(seed, 3.0) * 0.65;
                    sprite_renderer_draw_filled_circle(renderer, ctx, fx, fy, fr, 0.94, 0.97, 1.0, 0.55);
                }
            }
        },
        .DesertFury => {
            var gi: u32 = 0;
            while (gi < 9) : (gi += 1) {
                const seed = @as(f32, @floatFromInt(gi));
                const gx = @mod(seed * 211.0 + t_now * (95.0 + @mod(seed, 3.0) * 28.0), state.viewport_w + 120.0) - 60.0;
                const gy = 65.0 + @mod(seed * 119.0 + t_now * 14.0, @max(120.0, state.viewport_h - 190.0));
                sprite_renderer_draw_line(renderer, ctx, gx, gy, gx + 42.0, gy + 5.0, 1.6, 0.92, 0.80, 0.52, 0.16);
            }
        },
        .TwinRivers => {
            var si: u32 = 0;
            while (si < 8) : (si += 1) {
                const seed = @as(f32, @floatFromInt(si));
                const wx = 936.0 + @mod(seed * 19.0, 32.0);
                const wy = 40.0 + @mod(seed * 167.0 + t_now * 18.0, game.WORLD_HEIGHT - 80.0);
                const sx = state.worldToScreenX(wx);
                const sy = state.worldToScreenY(wy);
                if (sx > 0 and sx < state.viewport_w and sy > 42 and sy < state.viewport_h - 104) {
                    const gl = 0.25 + 0.45 * @abs(@sin(t_now * 2.8 + seed * 1.7));
                    sprite_renderer_draw_filled_circle(renderer, ctx, sx, sy, 2.2, 0.88, 0.96, 1.0, gl);
                }
            }
        },
        .UrbanFortress => {},
    }
}

fn renderGameOverOverlay(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    if (!state.victory_checker.isGameOver()) return;

    const screen_width: f32 = state.viewport_w;
    const screen_height: f32 = state.viewport_h;
    const cx = screen_width * 0.5;
    const cy = screen_height * 0.5;

    sprite_renderer_draw_rect(renderer, ctx, 0, 0, screen_width, screen_height, 0.0, 0.0, 0.0, 0.72);

    const box_w: f32 = 520;
    const box_h: f32 = 312;
    const box_x = cx - box_w * 0.5;
    const box_y = cy - box_h * 0.5;

    const is_win = state.victory_checker.isVictory();
    const ar: f32 = if (is_win) 0.96 else 0.88;
    const ag: f32 = if (is_win) 0.76 else 0.18;
    const ab: f32 = if (is_win) 0.14 else 0.18;

    sprite_renderer_draw_rect(renderer, ctx, box_x - 4, box_y - 4, box_w + 8, box_h + 8, ar, ag, ab, 1.0);
    sprite_renderer_draw_rect(renderer, ctx, box_x, box_y, box_w, box_h, 0.09, 0.11, 0.15, 0.98);

    drawTextCentered(renderer, ctx, cx, box_y + 20, if (is_win) "VICTORY!" else "DEFEAT", 4.1, ar, ag, ab, 1.0);
    const sub_msg: []const u8 = if (is_win)
        (if (state.victory_checker.victory_condition == .DestroyAllEnemyCommandCenters) "ALL ENEMY COMMAND CENTERS DESTROYED" else "ALL ENEMY STRUCTURES ANNIHILATED")
    else
        (if (state.victory_checker.victory_condition == .DestroyAllEnemyCommandCenters) "YOUR COMMAND CENTER WAS DESTROYED" else "ALL YOUR STRUCTURES WERE DESTROYED");
    drawTextCentered(renderer, ctx, cx, box_y + 62, sub_msg, 1.35, 0.82, 0.85, 0.9, 1.0);

    // Match debrief statistics
    var buf: [80]u8 = undefined;
    const mins: u32 = @as(u32, @intFromFloat(state.match_time)) / 60;
    const secs: u32 = @as(u32, @intFromFloat(state.match_time)) % 60;
    const time_str = std.fmt.bufPrint(&buf, "{s} | {s} | {s} | {d:0>2}:{d:0>2}", .{
        state.current_map.label(),
        state.active_match_mode.label(),
        state.difficulty.label(),
        mins,
        secs,
    }) catch "";
    drawTextCentered(renderer, ctx, cx, box_y + 92, time_str, 1.4, 0.72, 0.84, 0.94, 1.0);

    var buf2: [96]u8 = undefined;
    const kd: f32 = @as(f32, @floatFromInt(state.enemies_destroyed)) / @as(f32, @floatFromInt(@max(1, state.units_lost)));
    const grade: []const u8 = if (!is_win)
        (if (kd >= 1.5) "B" else "C")
    else if (kd >= 3.5 and state.match_time <= 360.0)
        "S+"
    else if (kd >= 2.2 or state.flank_hits >= 8)
        "S"
    else if (kd >= 1.3)
        "A"
    else
        "B";
    const stat_str = std.fmt.bufPrint(&buf2, "GRADE: {s} | K/D: {d}/{d} ({d:.1}) | FLANKS: {d}", .{
        grade,
        state.enemies_destroyed,
        state.units_lost,
        kd,
        state.flank_hits,
    }) catch "";
    drawTextCentered(renderer, ctx, cx, box_y + 122, stat_str, 1.45, 0.95, 0.86, 0.45, 1.0);

    var buf3: [96]u8 = undefined;
    const econ_str = std.fmt.bufPrint(&buf3, "{s} ({d} XP) | RAZED: {d} | EARNED: ${d}", .{
        state.general_rank.title(),
        state.general_rank.xp,
        state.buildings_destroyed,
        state.total_earned,
    }) catch "";
    drawTextCentered(renderer, ctx, cx, box_y + 150, econ_str, 1.35, 0.45, 0.94, 0.65, 1.0);

    if (state.new_record_set) {
        const pulse: f32 = 0.65 + 0.35 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.22);
        drawTextCentered(renderer, ctx, cx, box_y + 180, "* NEW FASTEST VICTORY RECORD! *", 1.45, 1.0, 0.88, 0.22, pulse);
    }

    // Play Again & Main Menu buttons
    const btn_y = cy + 80;
    const play_hover = state.current_mouse_x >= cx - 190 and state.current_mouse_x <= cx - 15 and
        state.current_mouse_y >= btn_y and state.current_mouse_y <= btn_y + 44;
    const menu_hover = state.current_mouse_x >= cx + 15 and state.current_mouse_x <= cx + 190 and
        state.current_mouse_y >= btn_y and state.current_mouse_y <= btn_y + 44;

    sprite_renderer_draw_rect(renderer, ctx, cx - 190, btn_y, 175, 44, if (play_hover) 0.22 else 0.16, if (play_hover) 0.58 else 0.44, if (play_hover) 0.26 else 0.2, 1.0);
    drawTextCentered(renderer, ctx, cx - 102.5, btn_y + 15, "PLAY AGAIN", 1.8, 1.0, 1.0, 1.0, 1.0);

    sprite_renderer_draw_rect(renderer, ctx, cx + 15, btn_y, 175, 44, if (menu_hover) 0.3 else 0.2, if (menu_hover) 0.34 else 0.22, if (menu_hover) 0.42 else 0.28, 1.0);
    drawTextCentered(renderer, ctx, cx + 102.5, btn_y + 15, "MAIN MENU", 1.8, 0.95, 0.95, 0.98, 1.0);
}

fn renderUI(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const vw = state.viewport_w;
    const vh = state.viewport_h;
    var buf: [64]u8 = undefined;

    // Top bar
    sprite_renderer_draw_rect(renderer, ctx, 0, 0, vw, 40, 0.08, 0.09, 0.13, 0.95);
    sprite_renderer_draw_rect(renderer, ctx, 0, 39, vw, 1, 0.38, 0.4, 0.48, 0.85);

    // Faction badge
    const fcol = getFactionColors(state.game_state.player_faction);
    sprite_renderer_draw_rect(renderer, ctx, 8, 7, 74, 26, fcol.r, fcol.g, fcol.b, 0.92);
    drawTextCentered(renderer, ctx, 45, 14, state.game_state.player_faction.name(), 1.8, 1.0, 1.0, 1.0, 1.0);

    // Money
    const money_str = std.fmt.bufPrint(&buf, "${d}", .{state.game_state.player_money}) catch "$0";
    drawText(renderer, ctx, 96, 13, money_str, 2.0, 0.98, 0.84, 0.18, 1.0);

    // Real Power Grid indicator
    const pwr = state.game_state.building_manager.calculatePower(state.game_state.player_faction);
    const low_power = state.game_state.player_faction != .GLA and pwr.net < 0;
    var pbuf: [48]u8 = undefined;
    const pwr_str = if (state.game_state.player_faction == .GLA)
        "PWR: N/A"
    else if (pwr.net >= 0)
        std.fmt.bufPrint(&pbuf, "PWR:+{d} ({d}/{d})", .{ pwr.net, pwr.produced, pwr.consumed }) catch "PWR"
    else
        std.fmt.bufPrint(&pbuf, "LOW PWR:{d}!", .{pwr.net}) catch "LOW PWR!";
    drawText(renderer, ctx, 215, 13, pwr_str, 1.8, if (low_power) 1.0 else 0.2, if (low_power) 0.25 else 0.92, if (low_power) 0.2 else 0.95, 1.0);

    // Clickable ARMY & DOZERS pills (pulsing border on DOZER pill if any worker is idle!)
    var combat_cnt: usize = 0;
    var worker_cnt: usize = 0;
    var has_idle_worker = false;
    for (state.game_state.unit_manager.units[0..state.game_state.unit_manager.count], 0..) |u, u_i| {
        if (!u.is_alive or u.faction != state.game_state.player_faction) continue;
        if (u.unit_type == .Worker) {
            worker_cnt += 1;
            if (state.worker_manager.unit_to_worker[u_i]) |w_i| {
                if (state.worker_manager.worker_data[w_i].state == .Idle and u.isIdle()) {
                    has_idle_worker = true;
                }
            }
        } else {
            combat_cnt += 1;
        }
    }
    var ubuf: [32]u8 = undefined;
    sprite_renderer_draw_rect(renderer, ctx, 426, 7, 100, 26, 0.16, 0.24, 0.34, 0.95);
    const units_str = std.fmt.bufPrint(&ubuf, "ARMY:{d}", .{combat_cnt}) catch "ARMY";
    drawTextCentered(renderer, ctx, 476, 14, units_str, 1.4, 0.78, 0.92, 1.0, 1.0);

    var dbuf: [32]u8 = undefined;
    if (has_idle_worker) {
        const dpulse: f32 = 0.55 + 0.45 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.22);
        sprite_renderer_draw_rect(renderer, ctx, 532, 5, 108, 30, 1.0, 0.82, 0.18, dpulse);
    }
    sprite_renderer_draw_rect(renderer, ctx, 534, 7, 104, 26, 0.26, 0.22, 0.12, 0.95);
    const dzr_str = std.fmt.bufPrint(&dbuf, "DOZER:{d}{s}", .{ worker_cnt, if (has_idle_worker) "!" else "" }) catch "DOZER";
    drawTextCentered(renderer, ctx, 586, 14, dzr_str, 1.4, 0.98, 0.84, 0.25, 1.0);

    // Generals Rank & Experience progress badge (hidden only on very narrow windows)
    if (vw >= 1180) {
        const rx: f32 = 646;
        const rw: f32 = 134;
        sprite_renderer_draw_rect(renderer, ctx, rx, 7, rw, 26, 0.15, 0.13, 0.19, 0.95);
        sprite_renderer_draw_rect(renderer, ctx, rx, 7, rw, 2, 0.96, 0.78, 0.2, 0.9);
        var rbuf: [24]u8 = undefined;
        const rstr = std.fmt.bufPrint(&rbuf, "* {s} *", .{state.general_rank.title()}) catch "RANK 1";
        drawTextCentered(renderer, ctx, rx + rw * 0.5, 11, rstr, 1.1, 0.98, 0.84, 0.24, 1.0);
        const xp_fill = state.general_rank.progressToNext();
        sprite_renderer_draw_rect(renderer, ctx, rx + 8, 25, rw - 16, 5, 0.08, 0.09, 0.12, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, rx + 9, 26, (rw - 18) * xp_fill, 3, 0.96, 0.76, 0.18, 1.0);
    }

    // Right side status: clickable INTEL, PAUSE, SFX & SPEED/TIMER pills + active foe count
    var active_foes: usize = 0;
    const foe_n: usize = @min(2, state.active_enemy_count);
    for (0..foe_n) |ai_i| {
        const ai_c = state.ai_enemies[ai_i];
        for (state.game_state.building_manager.buildings[0..state.game_state.building_manager.count]) |b| {
            if (!b.is_alive or b.faction != ai_c.faction) continue;
            if (state.victory_checker.victory_condition == .DestroyAllEnemyCommandCenters and b.building_type != .CommandCenter) continue;
            active_foes += 1;
            break;
        }
    }
    var ibuf: [24]u8 = undefined;
    const ilbl = std.fmt.bufPrint(&ibuf, "[I] FOE:{d}", .{active_foes}) catch "[I] INTEL";
    sprite_renderer_draw_rect(renderer, ctx, vw - 406, 7, 88, 26, if (state.show_intel_overlay) 0.2 else 0.16, if (state.show_intel_overlay) 0.55 else 0.22, if (state.show_intel_overlay) 0.72 else 0.3, 0.95);
    drawTextCentered(renderer, ctx, vw - 362, 14, ilbl, 1.3, 0.95, 0.96, 0.98, 1.0);

    const muted = macos_audio_is_muted();
    const paused_now = macos_window_is_paused();
    sprite_renderer_draw_rect(renderer, ctx, vw - 310, 7, 90, 26, if (paused_now) 0.85 else 0.18, if (paused_now) 0.55 else 0.22, 0.28, 0.95);
    drawTextCentered(renderer, ctx, vw - 265, 14, if (paused_now) "PAUSED" else "[P] PAUSE", 1.35, 0.95, 0.96, 0.98, 1.0);

    sprite_renderer_draw_rect(renderer, ctx, vw - 210, 7, 95, 26, if (muted) 0.5 else 0.16, if (muted) 0.16 else 0.34, if (muted) 0.16 else 0.24, 0.95);
    drawTextCentered(renderer, ctx, vw - 162.5, 14, if (muted) "SFX:OFF" else "SFX:ON", 1.35, 0.95, 0.96, 0.98, 1.0);

    var sbuf: [48]u8 = undefined;
    const spd = macos_window_get_game_speed();
    const mins: u32 = @as(u32, @intFromFloat(state.match_time)) / 60;
    const secs: u32 = @as(u32, @intFromFloat(state.match_time)) % 60;
    sprite_renderer_draw_rect(renderer, ctx, vw - 108, 7, 102, 26, 0.16, 0.19, 0.26, 0.95);
    const right_str = std.fmt.bufPrint(&sbuf, "{d:.1}X {d:0>2}:{d:0>2}", .{ spd, mins, secs }) catch "";
    drawTextCentered(renderer, ctx, vw - 57, 14, right_str, 1.35, 0.86, 0.92, 0.98, 1.0);

    // Top-bar hover tooltips (helpful discovery without visual clutter!)
    if (state.current_mouse_y <= 40) {
        var top_tip_buf: [96]u8 = undefined;
        var top_tip: ?[]const u8 = null;
        if (state.current_mouse_x >= 90 and state.current_mouse_x <= 210) {
            const per_min: i32 = if (state.match_time >= 5.0) @intFromFloat(@as(f32, @floatFromInt(state.total_earned)) * 60.0 / state.match_time) else 0;
            top_tip = std.fmt.bufPrint(&top_tip_buf, "EARNED THIS MATCH: ${d}  |  AVG INCOME: +${d}/MIN", .{ state.total_earned, per_min }) catch null;
        } else if (state.current_mouse_x >= 426 and state.current_mouse_x <= 526) {
            top_tip = "CLICK TO SELECT ALL COMBAT UNITS (CMD+A)";
        } else if (state.current_mouse_x >= 534 and state.current_mouse_x <= 638) {
            top_tip = "CLICK TO CYCLE & CENTER ON DOZERS / WORKERS (TAB)";
        } else if (vw >= 1180 and state.current_mouse_x >= 646 and state.current_mouse_x <= 780) {
            top_tip = std.fmt.bufPrint(&top_tip_buf, "GENERALS {s} ({d} XP) | KILLS & CAPTURES UNLOCK PERKS", .{ state.general_rank.title(), state.general_rank.xp }) catch null;
        } else if (state.current_mouse_x >= vw - 406 and state.current_mouse_x <= vw - 318) {
            top_tip = "TOGGLE TACTICAL INTEL SCOREBOARD [I]";
        } else if (state.current_mouse_x >= vw - 310 and state.current_mouse_x <= vw - 220) {
            top_tip = "PAUSE OR RESUME MATCH [P / ESC]";
        } else if (state.current_mouse_x >= vw - 210 and state.current_mouse_x <= vw - 115) {
            const vp: u32 = @intFromFloat(@round(macos_audio_get_master_volume() * 100.0));
            top_tip = std.fmt.bufPrint(&top_tip_buf, "TOGGLE AUDIO [M] | VOL {d}% ([ / ] TO ADJUST | N: NEXT TRACK)", .{vp}) catch null;
        } else if (state.current_mouse_x >= vw - 108 and state.current_mouse_x <= vw - 6) {
            top_tip = "CLICK TO CYCLE GAME SPEED (0.5X - 2.0X) OR USE +/-";
        }
        if (top_tip) |tt| {
            const tw = font.measureWidth(tt, 1.3) + 18.0;
            const tx = std.math.clamp(state.current_mouse_x - tw * 0.5, 10.0, vw - tw - 10.0);
            sprite_renderer_draw_rect(renderer, ctx, tx, 44, tw, 21, 0.06, 0.08, 0.12, 0.94);
            sprite_renderer_draw_rect(renderer, ctx, tx, 44, tw, 2, 0.95, 0.78, 0.2, 0.95);
            drawText(renderer, ctx, tx + 9, 50, tt, 1.3, 0.95, 0.96, 0.98, 1.0);
        }
    }

    // EVA Notification Ticker (top-center below top bar)
    if (state.eva_timer > 0 and state.eva_message.len > 0) {
        const alpha: f32 = @min(1.0, state.eva_timer);
        const tw = font.measureWidth(state.eva_message, 1.8) + 28.0;
        const tx = (vw - tw) * 0.5;
        sprite_renderer_draw_rect(renderer, ctx, tx, 48, tw, 28, if (state.eva_is_alert) 0.45 else 0.08, if (state.eva_is_alert) 0.08 else 0.15, if (state.eva_is_alert) 0.08 else 0.24, 0.88 * alpha);
        sprite_renderer_draw_rect(renderer, ctx, tx, 48, tw, 2, if (state.eva_is_alert) 1.0 else 0.3, if (state.eva_is_alert) 0.25 else 0.82, if (state.eva_is_alert) 0.2 else 0.95, alpha);
        drawTextCentered(renderer, ctx, vw * 0.5, 56, state.eva_message, 1.8, 1.0, if (state.eva_is_alert) 0.88 else 0.98, if (state.eva_is_alert) 0.82 else 1.0, alpha);
    }

    // Incoming Hard AI Artillery urgent Scatter hint below EVA bar!
    if (state.ai_strike.is_active) {
        const pulse: f32 = 0.65 + 0.35 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.3);
        const sw = font.measureWidth("INCOMING ARTILLERY! PRESS [T] TO SCATTER!", 1.5) + 24.0;
        const stx = (vw - sw) * 0.5;
        sprite_renderer_draw_rect(renderer, ctx, stx, 82, sw, 24, 0.72 * pulse, 0.12, 0.1, 0.92);
        drawTextCentered(renderer, ctx, vw * 0.5, 89, "INCOMING ARTILLERY! PRESS [T] TO SCATTER!", 1.5, 1.0, 0.92, 0.35, 1.0);
    }

    // Compact fading Battle Event Log (top-left below resource bar, never obscures combat!)
    for (state.battle_log[0..state.battle_log_count], 0..) |entry, li| {
        const a: f32 = @min(1.0, entry.timer * 0.7);
        const ly: f32 = 48.0 + @as(f32, @floatFromInt(li)) * 20.0;
        const bw = font.measureWidth(entry.text, 1.1) + 14.0;
        sprite_renderer_draw_rect(renderer, ctx, 10, ly, bw, 17, if (entry.is_alert) 0.34 else 0.06, if (entry.is_alert) 0.07 else 0.1, if (entry.is_alert) 0.07 else 0.16, 0.78 * a);
        sprite_renderer_draw_rect(renderer, ctx, 10, ly, 3, 17, if (entry.is_alert) 1.0 else 0.25, if (entry.is_alert) 0.25 else 0.82, if (entry.is_alert) 0.2 else 0.95, a);
        drawText(renderer, ctx, 17, ly + 5, entry.text, 1.1, 0.96, if (entry.is_alert) 0.88 else 0.96, if (entry.is_alert) 0.85 else 0.98, a);
    }

    // Clickable Control Group tabs just above bottom HUD
    var grp_x: f32 = 16;
    for (0..9) |g_idx| {
        const alive_in_grp = state.countAliveInGroup(g_idx);
        if (alive_in_grp == 0) continue;
        const g_y = vh - 128;
        sprite_renderer_draw_rect(renderer, ctx, grp_x, g_y, 46, 22, 0.14, 0.18, 0.25, 0.94);
        sprite_renderer_draw_rect(renderer, ctx, grp_x, g_y, 46, 2, 0.25, 0.82, 0.45, 0.95);
        var gbuf: [16]u8 = undefined;
        const gstr = std.fmt.bufPrint(&gbuf, "{d}:{d}", .{ g_idx + 1, alive_in_grp }) catch "";
        drawTextCentered(renderer, ctx, grp_x + 23, g_y + 7, gstr, 1.3, 0.95, 0.96, 0.98, 1.0);
        grp_x += 50;
    }

    // Bottom Control Bar (driven by shared responsive HudLayout!)
    const hud = state.getHudLayout();
    sprite_renderer_draw_rect(renderer, ctx, 0, hud.hud_top, vw, 104, 0.09, 0.1, 0.14, 0.96);
    sprite_renderer_draw_rect(renderer, ctx, 0, hud.hud_top, vw, 2, 0.38, 0.42, 0.5, 0.9);

    // Build buttons + tooltips
    renderBuildButtons(renderer, ctx, state);

    // Production Queue Panel with visual queued unit chips
    if (state.game_state.production_queue.count > 0) {
        const qx = hud.queue_x;
        const qw = hud.queue_w;
        const progress = state.game_state.production_queue.getProgress();
        const front = state.game_state.production_queue.items[0];
        const uname = game.types.getUnitName(front.unit_type, state.game_state.player_faction);
        var qbuf: [48]u8 = undefined;
        const qlabel = std.fmt.bufPrint(&qbuf, "{s} ({d}%)", .{ uname[0..@min(uname.len, 8)], @as(u32, @intFromFloat(progress * 100.0)) }) catch uname;
        drawText(renderer, ctx, qx, vh - 96, qlabel, 1.25, 0.88, 0.94, 1.0, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, qx, vh - 80, qw, 14, 0.18, 0.19, 0.24, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, qx + 2, vh - 78, (qw - 4) * progress, 10, 0.12, 0.86, 0.38, 1.0);

        // Mini chips for items in queue (fit cleanly within qw)
        const max_chips: usize = if (qw < 120) 3 else 4;
        const show_n = @min(state.game_state.production_queue.count, max_chips);
        for (0..show_n) |qi| {
            const chip_x = qx + @as(f32, @floatFromInt(qi)) * 34.0;
            const chip_ut = state.game_state.production_queue.items[qi].unit_type;
            const abbr: []const u8 = switch (chip_ut) {
                .Infantry => "INF",
                .Worker => "DZR",
                .Humvee => "HMV",
                .Crusader => "CRS",
                .Paladin => "PAL",
                .Comanche => "COM",
                .Battlemaster => "BTM",
                .Overlord => "OVL",
                .Technical => "TEC",
                .Scorpion => "SCP",
                .QuadCannon => "QAD",
                .Tank => "TNK",
            };
            sprite_renderer_draw_rect(renderer, ctx, chip_x, vh - 60, 31, 18, if (qi == 0) 0.18 else 0.14, if (qi == 0) 0.42 else 0.18, if (qi == 0) 0.28 else 0.24, 0.95);
            drawTextCentered(renderer, ctx, chip_x + 15.5, vh - 55, abbr, 1.05, 0.95, 0.96, 0.98, 1.0);
        }
        drawText(renderer, ctx, qx, vh - 36, "R-CLK CANCEL", 1.05, 0.65, 0.7, 0.76, 0.9);
    }

    // Selected Unit / Squad / Building Inspector Panel
    const insp_x: f32 = hud.insp_x;
    const insp_w: f32 = hud.insp_w;
    const insp_y: f32 = vh - 96;
    const half_btn_w: f32 = (insp_w - 28.0) * 0.5;
    const btn2_x: f32 = insp_x + 10.0 + half_btn_w + 8.0;
    const tri_btn_w: f32 = (insp_w - 30.0) / 3.0;
    const tri_x1: f32 = insp_x + 10.0;
    const tri_x2: f32 = tri_x1 + tri_btn_w + 5.0;
    const tri_x3: f32 = tri_x2 + tri_btn_w + 5.0;
    sprite_renderer_draw_rect(renderer, ctx, insp_x, insp_y, insp_w, 88, 0.13, 0.15, 0.2, 0.95);
    sprite_renderer_draw_rect(renderer, ctx, insp_x, insp_y, insp_w, 2, 0.35, 0.45, 0.6, 0.8);

    if (state.selected_unit_count > 1) {
        var sqbuf: [48]u8 = undefined;
        const sq_str = std.fmt.bufPrint(&sqbuf, "{d} UNITS [{s}]", .{ state.selected_unit_count, state.formation.label() }) catch "SQUAD";
        drawText(renderer, ctx, insp_x + 10, insp_y + 8, sq_str, 1.35, 0.3, 0.96, 0.45, 1.0);

        // Live squad composition breakdown & aggregate HP!
        var counts: [12]u16 = @splat(0);
        var sum_hp: f32 = 0;
        var sum_max_hp: f32 = 0;
        var any_holding = false;
        for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
            if (state.game_state.unit_manager.getUnitConst(u_idx)) |u| {
                if (!u.is_alive) continue;
                counts[@intFromEnum(u.unit_type)] += 1;
                sum_hp += u.health;
                sum_max_hp += u.max_health;
                if (u.hold_position) any_holding = true;
            }
        }
        const short_names = [_][]const u8{ "INF", "TNK", "HUM", "CRU", "PAL", "COM", "BTM", "OVL", "TEC", "SCP", "QAD", "DZR" };
        const chip_w: f32 = (insp_w - 28.0) / 3.0;
        var shown_types: usize = 0;
        var hovered_chip = false;
        for (counts, 0..) |cnt, ti| {
            if (cnt == 0 or shown_types >= 3) continue;
            const cx0 = insp_x + 10.0 + @as(f32, @floatFromInt(shown_types)) * (chip_w + 4.0);
            const cy0 = insp_y + 24.0;
            const is_hov = state.current_mouse_x >= cx0 and state.current_mouse_x <= cx0 + chip_w and
                state.current_mouse_y >= cy0 and state.current_mouse_y <= cy0 + 19.0;
            if (is_hov) hovered_chip = true;
            sprite_renderer_draw_rect(renderer, ctx, cx0, cy0, chip_w, 19.0, if (is_hov) 0.24 else 0.17, if (is_hov) 0.36 else 0.22, if (is_hov) 0.5 else 0.3, 0.96);
            sprite_renderer_draw_rect(renderer, ctx, cx0, cy0, chip_w, 2.0, if (is_hov) 0.96 else 0.35, if (is_hov) 0.78 else 0.72, if (is_hov) 0.2 else 0.92, 0.9);
            var cbuf: [16]u8 = undefined;
            const clbl = std.fmt.bufPrint(&cbuf, "{d}X{s}", .{ cnt, short_names[ti] }) catch "";
            drawTextCentered(renderer, ctx, cx0 + chip_w * 0.5, cy0 + 5.0, clbl, 1.05, 0.95, 0.96, 0.98, 1.0);
            shown_types += 1;
        }
        if (hovered_chip) {
            const tip = "CLICK CHIP: ISOLATE TYPE  |  SHIFT+CLICK: EXCLUDE";
            const tw = font.measureWidth(tip, 1.25) + 18.0;
            const tx = std.math.clamp(insp_x + insp_w * 0.5 - tw * 0.5, 16.0, vw - tw - 16.0);
            sprite_renderer_draw_rect(renderer, ctx, tx, vh - 128, tw, 21, 0.06, 0.08, 0.12, 0.94);
            sprite_renderer_draw_rect(renderer, ctx, tx, vh - 128, tw, 2, 0.96, 0.78, 0.2, 0.95);
            drawText(renderer, ctx, tx + 9, vh - 122, tip, 1.25, 0.95, 0.96, 0.98, 1.0);
        }

        // Clickable ATK, HOLD, STOP buttons
        sprite_renderer_draw_rect(renderer, ctx, tri_x1, vh - 46, tri_btn_w, 22, if (state.attack_move_mode) 0.78 else 0.25, if (state.attack_move_mode) 0.2 else 0.3, 0.22, 1.0);
        drawTextCentered(renderer, ctx, tri_x1 + tri_btn_w * 0.5, vh - 40, "[G]ATK", 1.1, 1.0, 0.95, 0.92, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tri_x2, vh - 46, tri_btn_w, 22, if (any_holding) 0.16 else 0.2, if (any_holding) 0.52 else 0.28, if (any_holding) 0.72 else 0.38, 1.0);
        drawTextCentered(renderer, ctx, tri_x2 + tri_btn_w * 0.5, vh - 40, "[K]HLD", 1.1, 0.92, 0.96, 1.0, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, tri_x3, vh - 46, tri_btn_w, 22, 0.25, 0.26, 0.34, 1.0);
        drawTextCentered(renderer, ctx, tri_x3 + tri_btn_w * 0.5, vh - 40, "[X]STP", 1.1, 0.95, 0.95, 0.98, 1.0);

        // Aggregate squad health bar
        const sq_ratio = if (sum_max_hp > 0) sum_hp / sum_max_hp else 0.0;
        sprite_renderer_draw_rect(renderer, ctx, insp_x + 10, vh - 20, insp_w - 20, 8, 0.24, 0.1, 0.1, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, insp_x + 11, vh - 19, (insp_w - 22) * sq_ratio, 6, 0.15, 0.88, 0.22, 1.0);
    } else if (state.game_state.selected_unit_index) |idx| {
        if (state.game_state.unit_manager.getUnitConst(idx)) |unit| {
            if (unit.is_alive) {
                const uname = game.types.getUnitName(unit.unit_type, unit.faction);
                drawText(renderer, ctx, insp_x + 10, insp_y + 8, uname, 1.55, 0.95, 0.95, 0.98, 1.0);
                var hpbuf: [48]u8 = undefined;
                const hp_str = std.fmt.bufPrint(&hpbuf, "HP:{d:.0}/{d:.0} DMG:{d:.0}", .{ unit.health, unit.max_health, unit.damage }) catch "";
                drawText(renderer, ctx, insp_x + 10, insp_y + 26, hp_str, 1.15, 0.4, 0.92, 0.45, 1.0);

                const rank_name: []const u8 = switch (unit.veterancy) {
                    1 => "VETERAN",
                    2 => "ELITE",
                    3 => "HEROIC",
                    else => "RECRUIT",
                };
                const stance_tag: []const u8 = if (unit.patrol_active) " [PTL]" else if (unit.hold_position) " [HLD]" else "";
                var vbuf: [48]u8 = undefined;
                const vet_str = std.fmt.bufPrint(&vbuf, "{s} K:{d}{s}", .{ rank_name, unit.kills, stance_tag }) catch "";
                drawText(renderer, ctx, insp_x + 10, insp_y + 40, vet_str, 1.1, 0.96, 0.82, 0.25, 1.0);

                // Clickable ATK, HOLD, STOP buttons
                sprite_renderer_draw_rect(renderer, ctx, tri_x1, vh - 46, tri_btn_w, 22, if (state.attack_move_mode) 0.78 else 0.25, if (state.attack_move_mode) 0.2 else 0.3, 0.22, 1.0);
                drawTextCentered(renderer, ctx, tri_x1 + tri_btn_w * 0.5, vh - 40, "[G]ATK", 1.1, 1.0, 0.95, 0.92, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tri_x2, vh - 46, tri_btn_w, 22, if (unit.hold_position) 0.16 else 0.2, if (unit.hold_position) 0.52 else 0.28, if (unit.hold_position) 0.72 else 0.38, 1.0);
                drawTextCentered(renderer, ctx, tri_x2 + tri_btn_w * 0.5, vh - 40, "[K]HLD", 1.1, 0.92, 0.96, 1.0, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, tri_x3, vh - 46, tri_btn_w, 22, 0.25, 0.26, 0.34, 1.0);
                drawTextCentered(renderer, ctx, tri_x3 + tri_btn_w * 0.5, vh - 40, "[X]STP", 1.1, 0.95, 0.95, 0.98, 1.0);

                const hp_ratio = unit.health / unit.max_health;
                sprite_renderer_draw_rect(renderer, ctx, insp_x + 10, vh - 20, insp_w - 20, 8, 0.24, 0.1, 0.1, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, insp_x + 11, vh - 19, (insp_w - 22) * hp_ratio, 6, 0.15, 0.88, 0.22, 1.0);
            }
        }
    } else if (state.game_state.selected_building_index) |bld_idx| {
        if (state.game_state.building_manager.getBuildingConst(bld_idx)) |bld| {
            if (bld.is_alive) {
                const bname = game.types.getBuildingName(bld.building_type, bld.faction);
                drawText(renderer, ctx, insp_x + 10, insp_y + 8, bname, 1.55, 0.96, 0.84, 0.25, 1.0);
                var hpbuf: [48]u8 = undefined;
                const hp_str = std.fmt.bufPrint(&hpbuf, "HP:{d:.0}/{d:.0}{s}", .{ bld.health, bld.max_health, if (bld.is_repairing) " [REP]" else "" }) catch "";
                drawText(renderer, ctx, insp_x + 10, insp_y + 28, hp_str, 1.2, 0.4, 0.92, 0.45, 1.0);

                // Clickable REPAIR & SELL buttons!
                const needs_rep = bld.health < bld.max_health;
                sprite_renderer_draw_rect(renderer, ctx, insp_x + 10, vh - 46, half_btn_w, 22, if (bld.is_repairing) 0.18 else if (needs_rep) 0.22 else 0.16, if (bld.is_repairing) 0.65 else if (needs_rep) 0.44 else 0.18, 0.24, 1.0);
                drawTextCentered(renderer, ctx, insp_x + 10 + half_btn_w * 0.5, vh - 40, if (bld.is_repairing) "REPAIR..." else "[R] REP", 1.1, 0.95, 0.98, 0.95, 1.0);

                var s_val_buf: [24]u8 = undefined;
                const s_lbl = std.fmt.bufPrint(&s_val_buf, "+${d}", .{bld.sellValue()}) catch "SELL";
                sprite_renderer_draw_rect(renderer, ctx, btn2_x, vh - 46, half_btn_w, 22, 0.52, 0.24, 0.16, 1.0);
                drawTextCentered(renderer, ctx, btn2_x + half_btn_w * 0.5, vh - 40, s_lbl, 1.1, 1.0, 0.9, 0.65, 1.0);

                const hp_ratio = bld.health / bld.max_health;
                sprite_renderer_draw_rect(renderer, ctx, insp_x + 10, vh - 20, insp_w - 20, 8, 0.24, 0.1, 0.1, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, insp_x + 11, vh - 19, (insp_w - 22) * hp_ratio, 6, 0.15, 0.88, 0.22, 1.0);
            }
        }
    } else {
        drawText(renderer, ctx, insp_x + 10, insp_y + 14, "SELECT UNITS OR BASE", 1.35, 0.72, 0.76, 0.84, 1.0);
        drawText(renderer, ctx, insp_x + 10, insp_y + 38, "H: BASE | SPACE: ALERT", 1.15, 0.58, 0.64, 0.72, 1.0);
        drawText(renderer, ctx, insp_x + 10, insp_y + 56, "P: PAUSE | F: FOG | M: SFX", 1.15, 0.58, 0.64, 0.72, 1.0);
    }

    // Generals Powers HUD Buttons (anchored responsively next to minimap!)
    const pwr_x: f32 = hud.pwr_x;
    const pwr_w: f32 = hud.pwr_btn_w;
    const pwr_y: f32 = vh - 96;
    if (hud.show_powers) {
        // Button 1: [V] Spy Satellite
        const spy_rdy = state.powers.spyReady();
        const spy_fill = 1.0 - (state.powers.spy_cooldown / state.powers.spy_max_cooldown);
        sprite_renderer_draw_rect(renderer, ctx, pwr_x, pwr_y, pwr_w, 88, if (spy_rdy) 0.2 else 0.22, if (spy_rdy) 0.78 else 0.25, if (spy_rdy) 0.95 else 0.3, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, pwr_x + 2, pwr_y + 2, pwr_w - 4, 84, 0.09, 0.14, 0.2, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, pwr_x + 2, pwr_y + 2 + 84 * (1.0 - spy_fill), pwr_w - 4, 84 * spy_fill, 0.1, 0.32, 0.45, 0.55);
        drawText(renderer, ctx, pwr_x + 6, pwr_y + 6, "V", 1.25, 0.5, 0.92, 1.0, 1.0);
        drawTextCentered(renderer, ctx, pwr_x + pwr_w * 0.5, pwr_y + 28, "SPY SAT", 1.2, 0.95, 0.98, 1.0, 1.0);
        drawTextCentered(renderer, ctx, pwr_x + pwr_w * 0.5, pwr_y + 44, "RECON", 1.1, 0.7, 0.85, 0.95, 1.0);
        if (spy_rdy) {
            drawTextCentered(renderer, ctx, pwr_x + pwr_w * 0.5, pwr_y + 66, "READY", 1.2, 0.25, 1.0, 0.45, 1.0);
        } else {
            var cd1: [16]u8 = undefined;
            const cd1_str = std.fmt.bufPrint(&cd1, "{d:.0}S", .{@ceil(state.powers.spy_cooldown)}) catch "";
            drawTextCentered(renderer, ctx, pwr_x + pwr_w * 0.5, pwr_y + 66, cd1_str, 1.25, 0.95, 0.75, 0.25, 1.0);
        }

        // Button 2: [U] Emergency Repair
        const rep_x = pwr_x + pwr_w + hud.pwr_gap;
        const rep_rdy = state.powers.repairReady();
        const rep_fill = 1.0 - (state.powers.repair_cooldown / state.powers.repair_max_cooldown);
        sprite_renderer_draw_rect(renderer, ctx, rep_x, pwr_y, pwr_w, 88, if (rep_rdy) 0.2 else 0.2, if (rep_rdy) 0.92 else 0.28, if (rep_rdy) 0.45 else 0.22, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, rep_x + 2, pwr_y + 2, pwr_w - 4, 84, 0.08, 0.16, 0.12, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, rep_x + 2, pwr_y + 2 + 84 * (1.0 - rep_fill), pwr_w - 4, 84 * rep_fill, 0.12, 0.44, 0.22, 0.55);
        drawText(renderer, ctx, rep_x + 6, pwr_y + 6, "U", 1.25, 0.35, 1.0, 0.55, 1.0);
        drawTextCentered(renderer, ctx, rep_x + pwr_w * 0.5, pwr_y + 28, "FIELD", 1.15, 0.92, 1.0, 0.94, 1.0);
        drawTextCentered(renderer, ctx, rep_x + pwr_w * 0.5, pwr_y + 44, "REPAIR", 1.1, 0.65, 0.96, 0.72, 1.0);
        if (rep_rdy) {
            drawTextCentered(renderer, ctx, rep_x + pwr_w * 0.5, pwr_y + 66, "READY", 1.2, 0.3, 1.0, 0.5, 1.0);
        } else {
            var cdr: [16]u8 = undefined;
            const cdr_str = std.fmt.bufPrint(&cdr, "{d:.0}S", .{@ceil(state.powers.repair_cooldown)}) catch "";
            drawTextCentered(renderer, ctx, rep_x + pwr_w * 0.5, pwr_y + 66, cdr_str, 1.25, 0.95, 0.75, 0.25, 1.0);
        }

        // Button 3: [B] Faction Strike
        const st_x = rep_x + pwr_w + hud.pwr_gap;
        const st_rdy = state.powers.strikeReady();
        const st_fill = 1.0 - (state.powers.strike_cooldown / state.powers.strike_max_cooldown);
        sprite_renderer_draw_rect(renderer, ctx, st_x, pwr_y, pwr_w, 88, if (st_rdy) 1.0 else 0.3, if (st_rdy) 0.45 else 0.22, if (st_rdy) 0.15 else 0.22, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, st_x + 2, pwr_y + 2, pwr_w - 4, 84, 0.18, 0.09, 0.09, 1.0);
        sprite_renderer_draw_rect(renderer, ctx, st_x + 2, pwr_y + 2 + 84 * (1.0 - st_fill), pwr_w - 4, 84 * st_fill, 0.48, 0.18, 0.1, 0.55);
        drawText(renderer, ctx, st_x + 6, pwr_y + 6, "B", 1.25, 1.0, 0.75, 0.3, 1.0);
        const st_l1: []const u8 = switch (state.game_state.player_faction) {
            .USA => "PARTICLE",
            .China => "NUKE",
            .GLA => "SCUD",
        };
        const st_l2: []const u8 = switch (state.game_state.player_faction) {
            .USA => "CANNON",
            .China => "BARRAGE",
            .GLA => "AMBUSH",
        };
        drawTextCentered(renderer, ctx, st_x + pwr_w * 0.5, pwr_y + 28, st_l1, 1.1, 1.0, 0.94, 0.86, 1.0);
        drawTextCentered(renderer, ctx, st_x + pwr_w * 0.5, pwr_y + 44, st_l2, 1.05, 0.98, 0.78, 0.45, 1.0);
        if (st_rdy) {
            drawTextCentered(renderer, ctx, st_x + pwr_w * 0.5, pwr_y + 66, "READY!", 1.2, 1.0, 0.85, 0.2, 1.0);
        } else {
            var cd2: [16]u8 = undefined;
            const cd2_str = std.fmt.bufPrint(&cd2, "{d:.0}S", .{@ceil(state.powers.strike_cooldown)}) catch "";
            drawTextCentered(renderer, ctx, st_x + pwr_w * 0.5, pwr_y + 66, cd2_str, 1.25, 0.95, 0.65, 0.25, 1.0);
        }

        // Hover tooltip for Generals Powers buttons!
        if (state.current_mouse_y >= pwr_y and state.current_mouse_y <= pwr_y + 88) {
            var ptip: ?[]const u8 = null;
            if (state.current_mouse_x >= pwr_x and state.current_mouse_x <= pwr_x + pwr_w) {
                ptip = "SPY SATELLITE [V]: REVEAL FOG IN TARGET ZONE FOR 15S";
            } else if (state.current_mouse_x >= rep_x and state.current_mouse_x <= rep_x + pwr_w) {
                ptip = "EMERGENCY REPAIR [U]: HEAL FRIENDLY UNITS (+65%) & BASES (+35%) IN ZONE";
            } else if (state.current_mouse_x >= st_x and state.current_mouse_x <= st_x + pwr_w) {
                ptip = switch (state.game_state.player_faction) {
                    .USA => "PARTICLE CANNON [B]: SWEEPING ORBITAL LASER BEAM",
                    .China => "NUKE BARRAGE [B]: DEVASTATING NUCLEAR ARTILLERY STRIKE",
                    .GLA => "SCUD AMBUSH [B]: SCUD BLAST + 4 VETERAN REBELS",
                };
            }
            if (ptip) |tip| {
                const tw = font.measureWidth(tip, 1.35) + 18.0;
                const tx = std.math.clamp(pwr_x + pwr_w - tw * 0.5, 16.0, vw - tw - 16.0);
                sprite_renderer_draw_rect(renderer, ctx, tx, vh - 130, tw, 22, 0.06, 0.08, 0.12, 0.94);
                sprite_renderer_draw_rect(renderer, ctx, tx, vh - 130, tw, 2, 0.35, 0.88, 1.0, 0.95);
                drawText(renderer, ctx, tx + 9, vh - 124, tip, 1.35, 0.95, 0.96, 0.98, 1.0);
            }
        }
    }

    // Minimap (drawn above control bar corner)
    if (state.show_minimap) {
        renderMinimap(renderer, ctx, state);
    }
}

fn renderMinimap(renderer: *SpriteRenderer, ctx: *RenderContext, state: *const MainState) void {
    const mm = state.getMinimapRect();
    const mx = mm.x;
    const my = mm.y;
    const mw = mm.w;
    const mh = mm.h;

    // Clickable Jump-to-Alert banner above minimap during attack ping!
    if (state.minimap_ping.is_active) {
        const pulse: f32 = 0.65 + 0.35 * @sin(@as(f32, @floatFromInt(state.frame_count)) * 0.28);
        sprite_renderer_draw_rect(renderer, ctx, mx, my - 28, mw, 22, 0.85 * pulse, 0.14, 0.12, 0.95);
        sprite_renderer_draw_rect(renderer, ctx, mx, my - 28, mw, 2, 1.0, 0.85, 0.2, 1.0);
        drawTextCentered(renderer, ctx, mx + mw * 0.5, my - 22, "! JUMP TO ALERT !", 1.25, 1.0, 0.96, 0.92, 1.0);
    }

    // Frame & map-themed terrain background
    sprite_renderer_draw_rect(renderer, ctx, mx - 2, my - 2, mw + 4, mh + 4, 0.45, 0.48, 0.55, 0.95);
    sprite_renderer_draw_rect(renderer, ctx, mx, my, mw, mh, 0.05, 0.08, 0.06, 0.98);
    const bg_col: RGB = switch (state.current_map) {
        .DesertFury => .{ .r = 0.44, .g = 0.39, .b = 0.27 },
        .TwinRivers => .{ .r = 0.25, .g = 0.38, .b = 0.22 },
        .UrbanFortress => .{ .r = 0.31, .g = 0.32, .b = 0.35 },
        .AlpinePass => .{ .r = 0.72, .g = 0.78, .b = 0.85 },
    };
    sprite_renderer_draw_rect(renderer, ctx, mx + 5, my + 5, mw - 10, mh - 10, bg_col.r, bg_col.g, bg_col.b, 1.0);

    const inner_w = mw - 10;
    const inner_h = mh - 10;
    const scale_x = inner_w / game.WORLD_WIDTH;
    const scale_y = inner_h / game.WORLD_HEIGHT;

    // Map-specific terrain features on minimap (rivers, bridges, avenues, mesas!)
    if (state.current_map == .UrbanFortress) {
        sprite_renderer_draw_rect(renderer, ctx, mx + 5, my + 5 + 640 * scale_y, inner_w, 84 * scale_y, 0.2, 0.21, 0.23, 0.9);
        sprite_renderer_draw_rect(renderer, ctx, mx + 5 + 940 * scale_x, my + 5, 84 * scale_x, inner_h, 0.2, 0.21, 0.23, 0.9);
    }
    for (game.maps.getMapObstacles(state.current_map)) |obs| {
        const ox = mx + 5 + obs.x * scale_x;
        const oy = my + 5 + obs.y * scale_y;
        const ow = @max(2.0, obs.width * scale_x);
        const oh = @max(2.0, obs.height * scale_y);
        const ocol: RGB = switch (obs.kind) {
            .DeepWater => .{ .r = 0.14, .g = 0.46, .b = 0.76 },
            .RockMesa => .{ .r = 0.56, .g = 0.44, .b = 0.29 },
            .CityBlock => .{ .r = 0.44, .g = 0.46, .b = 0.5 },
            .AlpineRidge => .{ .r = 0.32, .g = 0.40, .b = 0.52 },
        };
        sprite_renderer_draw_rect(renderer, ctx, ox, oy, ow, oh, ocol.r, ocol.g, ocol.b, 0.95);
    }
    if (state.current_map == .TwinRivers) {
        const bridges = [_][4]f32{ .{ 895, 255, 130, 70 }, .{ 888, 645, 130, 80 }, .{ 915, 1035, 130, 70 } };
        for (bridges) |br| {
            sprite_renderer_draw_rect(renderer, ctx, mx + 5 + br[0] * scale_x, my + 5 + br[1] * scale_y, br[2] * scale_x, br[3] * scale_y, 0.68, 0.65, 0.52, 0.95);
        }
    }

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

    // Supply piles & collectible crates on minimap
    for (state.supply_manager.piles[0..state.supply_manager.count]) |pile| {
        if (pile.is_depleted) continue;
        const px = mx + 5 + pile.x * scale_x;
        const py = my + 5 + pile.y * scale_y;
        sprite_renderer_draw_rect(renderer, ctx, px - 2, py - 2, 4, 4, 0.95, 0.85, 0.2, 1.0);
    }
    for (state.crate_manager.crates[0..state.crate_manager.count]) |c| {
        if (!c.is_active) continue;
        if (state.fog_enabled and !state.fog_of_war.isExplored(c.x, c.y)) continue;
        const cx_m = mx + 5 + c.x * scale_x;
        const cy_m = my + 5 + c.y * scale_y;
        sprite_renderer_draw_rect(renderer, ctx, cx_m - 2, cy_m - 2, 4, 4, 0.95, 0.45, 1.0, 1.0);
    }

    // Oil Derricks on minimap (distinct orange/faction diamonds)
    for (state.derrick_manager.derricks[0..state.derrick_manager.count]) |d| {
        const dx_m = mx + 5 + d.x * scale_x;
        const dy_m = my + 5 + d.y * scale_y;
        const col: RGB = if (d.owner) |own| getFactionColors(own) else .{ .r = 0.95, .g = 0.58, .b = 0.15 };
        sprite_renderer_draw_rect(renderer, ctx, dx_m - 3, dy_m - 3, 6, 6, col.r, col.g, col.b, 1.0);
    }

    // Minimap Attack Ping (pulsing red radar alert!)
    if (state.minimap_ping.is_active) {
        const px = mx + 5 + state.minimap_ping.x * scale_x;
        const py = my + 5 + state.minimap_ping.y * scale_y;
        const r = 4.0 + @mod(state.minimap_ping.timer * 3.0, 1.0) * 14.0;
        sprite_renderer_draw_selection_circle(renderer, ctx, px, py, r, 1.0, 0.2, 0.15, 0.95);
    }

    // Active Generals Powers & Incoming Artillery tactical rings on minimap!
    if (state.powers.reveal.is_active) {
        const rx = mx + 5 + state.powers.reveal.x * scale_x;
        const ry = my + 5 + state.powers.reveal.y * scale_y;
        sprite_renderer_draw_selection_circle(renderer, ctx, rx, ry, state.powers.reveal.radius * scale_x, 0.2, 0.88, 1.0, 0.85);
    }
    if (state.powers.repair_pulse.is_active) {
        const rx = mx + 5 + state.powers.repair_pulse.x * scale_x;
        const ry = my + 5 + state.powers.repair_pulse.y * scale_y;
        sprite_renderer_draw_selection_circle(renderer, ctx, rx, ry, state.powers.repair_pulse.radius * scale_x, 0.25, 1.0, 0.5, 0.9);
    }
    if (state.powers.strike.is_active) {
        const sx_m = mx + 5 + state.powers.strike.x * scale_x;
        const sy_m = my + 5 + state.powers.strike.y * scale_y;
        sprite_renderer_draw_selection_circle(renderer, ctx, sx_m, sy_m, 110.0 * scale_x, 1.0, 0.52, 0.14, 0.95);
    }
    if (state.ai_strike.is_active) {
        const ax_m = mx + 5 + state.ai_strike.x * scale_x;
        const ay_m = my + 5 + state.ai_strike.y * scale_y;
        sprite_renderer_draw_selection_circle(renderer, ctx, ax_m, ay_m, state.ai_strike.radius * scale_x, 1.0, 0.18, 0.12, 0.98);
    }

    // Selected patrolling units' guard routes on minimap
    for (state.selected_units[0..state.selected_unit_count]) |u_idx| {
        if (state.game_state.unit_manager.getUnitConst(u_idx)) |u| {
            if (!u.is_alive or !u.patrol_active) continue;
            sprite_renderer_draw_line(
                renderer,
                ctx,
                mx + 5 + u.patrol_ax * scale_x,
                my + 5 + u.patrol_ay * scale_y,
                mx + 5 + u.patrol_bx * scale_x,
                my + 5 + u.patrol_by * scale_y,
                1.5,
                0.22,
                0.88,
                1.0,
                0.75,
            );
        }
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

    // Selected production building rally point on minimap!
    if (state.game_state.selected_building_index) |sel_b| {
        if (state.game_state.building_manager.getBuildingConst(sel_b)) |bld| {
            if (bld.is_alive and bld.has_rally and bld.faction == state.game_state.player_faction) {
                const bx_m = mx + 5 + bld.centerX() * scale_x;
                const by_m = my + 5 + bld.centerY() * scale_y;
                const rx_m = mx + 5 + bld.rally_x * scale_x;
                const ry_m = my + 5 + bld.rally_y * scale_y;
                sprite_renderer_draw_line(renderer, ctx, bx_m, by_m, rx_m, ry_m, 1.4, 0.2, 0.98, 0.45, 0.8);
                sprite_renderer_draw_rect(renderer, ctx, rx_m - 2.5, ry_m - 2.5, 5, 5, 0.2, 1.0, 0.45, 0.95);
            }
        }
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
    const hotkeys = [_][]const u8{ "Q", "E", "Z", "C", "", "" };
    var tooltip_buf: [96]u8 = undefined;
    var tooltip_text: ?[]const u8 = null;

    if (state.game_state.selected_building_index) |bld_idx| {
        if (state.game_state.building_manager.getBuildingConst(bld_idx)) |building| {
            const name_bar_y: f32 = vh - 102;
            const bar_col: [3]f32 = switch (building.building_type) {
                .CommandCenter => .{ 0.92, 0.72, 0.14 },
                .Barracks => .{ 0.25, 0.72, 0.32 },
                .WarFactory => .{ 0.28, 0.48, 0.88 },
                .SupplyCenter => .{ 0.85, 0.55, 0.2 },
                .DefenseTurret => .{ 0.85, 0.28, 0.25 },
                .PowerPlant => .{ 0.2, 0.82, 0.9 },
            };
            sprite_renderer_draw_rect(renderer, ctx, 0, name_bar_y, 440, 4, bar_col[0], bar_col[1], bar_col[2], 1.0);

            if (building.building_type == .Barracks) {
                const bar_units = [_]game.UnitType{ .Infantry, .Worker };
                for (bar_units, 0..) |ut, btn_i| {
                    const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * 70;
                    const btn_y: f32 = vh - 92;
                    const stats = game.types.getUnitStats(ut, state.game_state.player_faction);
                    const can_afford = state.game_state.player_money >= stats.cost;
                    const hovered = state.current_mouse_x >= btn_x and state.current_mouse_x <= btn_x + 64 and
                        state.current_mouse_y >= btn_y and state.current_mouse_y <= btn_y + 78;

                    sprite_renderer_draw_rect(renderer, ctx, btn_x, btn_y, 64, 78, if (hovered) 0.95 else 0.28, if (hovered) 0.8 else if (can_afford) 0.5 else 0.2, 0.28, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, btn_y + 2, 60, 74, 0.12, 0.16, 0.15, 1.0);
                    if (ut == .Infantry) {
                        sprite_renderer_draw_filled_circle(renderer, ctx, btn_x + 32, btn_y + 22, 6.5, 0.9, 0.75, 0.6, 1.0);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 24, btn_y + 29, 16, 16, 0.25, 0.45, 0.85, 1.0);
                    } else {
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 18, btn_y + 18, 24, 18, 0.95, 0.78, 0.15, 1.0);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 42, btn_y + 16, 5, 22, 0.78, 0.78, 0.82, 1.0);
                    }
                    if (hotkeys[btn_i].len > 0) drawText(renderer, ctx, btn_x + 5, btn_y + 5, hotkeys[btn_i], 1.2, 0.7, 0.85, 1.0, 0.95);
                    const q_cnt = state.game_state.production_queue.countQueuedOfType(ut);
                    if (q_cnt > 0) {
                        var qnbuf: [12]u8 = undefined;
                        const qnstr = std.fmt.bufPrint(&qnbuf, "X{d}", .{q_cnt}) catch "";
                        drawText(renderer, ctx, btn_x + 42, btn_y + 5, qnstr, 1.15, 0.25, 0.95, 1.0, 1.0);
                    }
                    const short = if (ut == .Infantry) "INF" else "DOZER";
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 51, short, 1.15, 0.9, 0.92, 0.96, 1.0);
                    var cbuf: [16]u8 = undefined;
                    const cstr = std.fmt.bufPrint(&cbuf, "${d}", .{stats.cost}) catch "";
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 64, cstr, 1.15, if (can_afford) 0.96 else 0.9, if (can_afford) 0.84 else 0.25, 0.15, 1.0);

                    if (hovered) {
                        const uname = game.types.getUnitName(ut, state.game_state.player_faction);
                        tooltip_text = std.fmt.bufPrint(&tooltip_buf, "{s} | ${d} | HP {d:.0} | DMG {d:.0} | SHIFT+CLK: 5X", .{ uname, stats.cost, stats.health, stats.damage }) catch uname;
                    }
                }
            } else if (building.building_type == .WarFactory) {
                const roster = getWarFactoryRoster(state.game_state.player_faction);
                for (roster, 0..) |ut, btn_i| {
                    const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * 70;
                    const btn_y: f32 = vh - 92;
                    const stats = game.types.getUnitStats(ut, state.game_state.player_faction);
                    const can_afford = state.game_state.player_money >= stats.cost;
                    const hovered = state.current_mouse_x >= btn_x and state.current_mouse_x <= btn_x + 64 and
                        state.current_mouse_y >= btn_y and state.current_mouse_y <= btn_y + 78;

                    sprite_renderer_draw_rect(renderer, ctx, btn_x, btn_y, 64, 78, if (hovered) 0.95 else 0.25, if (hovered) 0.8 else if (can_afford) 0.4 else 0.18, if (can_afford) 0.55 else 0.22, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, btn_y + 2, 60, 74, 0.12, 0.15, 0.21, 1.0);
                    if (ut == .Comanche) {
                        sprite_renderer_draw_filled_circle(renderer, ctx, btn_x + 32, btn_y + 28, 9, 0.3, 0.55, 0.9, 1.0);
                        sprite_renderer_draw_line(renderer, ctx, btn_x + 12, btn_y + 28, btn_x + 52, btn_y + 28, 2.5, 0.88, 0.9, 0.94, 1.0);
                    } else if (ut == .Worker) {
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 18, btn_y + 18, 24, 18, 0.95, 0.78, 0.15, 1.0);
                    } else {
                        const fcol = getFactionColors(state.game_state.player_faction);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 12, btn_y + 22, 40, 18, fcol.r, fcol.g, fcol.b, 1.0);
                        sprite_renderer_draw_rect(renderer, ctx, btn_x + 22, btn_y + 14, 20, 12, fcol.r * 0.75, fcol.g * 0.75, fcol.b * 0.75, 1.0);
                    }
                    if (hotkeys[btn_i].len > 0) drawText(renderer, ctx, btn_x + 5, btn_y + 5, hotkeys[btn_i], 1.2, 0.7, 0.85, 1.0, 0.95);
                    const q_cnt = state.game_state.production_queue.countQueuedOfType(ut);
                    if (q_cnt > 0) {
                        var qnbuf: [12]u8 = undefined;
                        const qnstr = std.fmt.bufPrint(&qnbuf, "X{d}", .{q_cnt}) catch "";
                        drawText(renderer, ctx, btn_x + 42, btn_y + 5, qnstr, 1.15, 0.25, 0.95, 1.0, 1.0);
                    }
                    const uname = game.types.getUnitName(ut, state.game_state.player_faction);
                    const short = uname[0..@min(uname.len, 7)];
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 51, short, 1.1, 0.9, 0.92, 0.96, 1.0);
                    var cbuf: [16]u8 = undefined;
                    const cstr = std.fmt.bufPrint(&cbuf, "${d}", .{stats.cost}) catch "";
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 64, cstr, 1.15, if (can_afford) 0.96 else 0.9, if (can_afford) 0.84 else 0.25, 0.15, 1.0);

                    if (hovered) {
                        tooltip_text = std.fmt.bufPrint(&tooltip_buf, "{s} | ${d} | HP {d:.0} | DMG {d:.0} | SHIFT+CLK: 5X", .{ uname, stats.cost, stats.health, stats.damage }) catch uname;
                    }
                }
                // Slots 4 & 5: Faction Tech Upgrades (Armor +25% HP, Weapons +25% DMG)!
                const up_costs = [_]i32{ game.types.ARMOR_UPGRADE_COST, game.types.WEAPON_UPGRADE_COST };
                const up_done = [_]bool{ state.game_state.armor_upgraded, state.game_state.weapon_upgraded };
                const up_labels = [_][]const u8{ "ARMOR+", "WEAPN+" };
                for (0..2) |ui| {
                    const btn_x: f32 = 16 + @as(f32, @floatFromInt(4 + ui)) * 70;
                    const btn_y: f32 = vh - 92;
                    const done = up_done[ui];
                    const can_afford = !done and state.game_state.player_money >= up_costs[ui];
                    const hovered = state.current_mouse_x >= btn_x and state.current_mouse_x <= btn_x + 64 and
                        state.current_mouse_y >= btn_y and state.current_mouse_y <= btn_y + 78;
                    sprite_renderer_draw_rect(renderer, ctx, btn_x, btn_y, 64, 78, if (done) 0.2 else if (hovered) 0.98 else 0.55, if (done) 0.78 else 0.45, 0.2, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, btn_y + 2, 60, 74, if (done) 0.1 else 0.16, if (done) 0.22 else 0.14, 0.12, 1.0);
                    sprite_renderer_draw_filled_circle(renderer, ctx, btn_x + 32, btn_y + 24, 11, if (ui == 0) 0.3 else 0.95, if (ui == 0) 0.75 else 0.4, if (ui == 0) 0.95 else 0.15, 0.9);
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 20, if (ui == 0) "HP" else "AP", 1.15, 0.08, 0.08, 0.1, 1.0);
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 49, up_labels[ui], 1.1, 0.95, 0.92, 0.85, 1.0);
                    if (done) {
                        drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 64, "DONE", 1.15, 0.25, 1.0, 0.45, 1.0);
                    } else {
                        var ucbuf: [16]u8 = undefined;
                        const ucstr = std.fmt.bufPrint(&ucbuf, "${d}", .{up_costs[ui]}) catch "";
                        drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 64, ucstr, 1.1, if (can_afford) 0.96 else 0.9, if (can_afford) 0.84 else 0.25, 0.15, 1.0);
                    }
                    if (hovered) {
                        tooltip_text = if (ui == 0)
                            "COMPOSITE ARMOR UPGRADE ($1000) | +25% HP TO ALL UNITS"
                        else
                            "AP WEAPONS UPGRADE ($1200) | +25% DAMAGE TO ALL UNITS";
                    }
                }
            } else if (building.building_type == .CommandCenter) {
                const btypes = [_]game.BuildingType{ .PowerPlant, .Barracks, .WarFactory, .SupplyCenter, .DefenseTurret };
                const labels = [_][]const u8{ "POWER", "BKS", "WARFAC", "SUPPLY", "TURRET" };
                const colors = [_][3]f32{
                    .{ 0.85, 0.85, 0.25 },
                    .{ 0.3, 0.65, 0.3 },
                    .{ 0.38, 0.48, 0.72 },
                    .{ 0.85, 0.55, 0.22 },
                    .{ 0.85, 0.28, 0.26 },
                };

                for (btypes, 0..) |bt, btn_i| {
                    const btn_x: f32 = 16 + @as(f32, @floatFromInt(btn_i)) * 70;
                    const btn_y: f32 = vh - 92;
                    const col = colors[btn_i];
                    const stats = game.types.getBuildingStats(bt);
                    const can_afford = state.game_state.player_money >= stats.cost;
                    const hovered = state.current_mouse_x >= btn_x and state.current_mouse_x <= btn_x + 64 and
                        state.current_mouse_y >= btn_y and state.current_mouse_y <= btn_y + 78;

                    sprite_renderer_draw_rect(renderer, ctx, btn_x, btn_y, 64, 78, if (hovered) 0.95 else 0.35, if (hovered) 0.8 else 0.32, 0.38, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, btn_y + 2, 60, 74, 0.14, 0.15, 0.19, 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 12, btn_y + 22, 40, 20, col[0], col[1], col[2], 1.0);
                    sprite_renderer_draw_rect(renderer, ctx, btn_x + 18, btn_y + 13, 28, 10, col[0] * 0.8, col[1] * 0.8, col[2] * 0.8, 1.0);
                    if (hotkeys[btn_i].len > 0) drawText(renderer, ctx, btn_x + 5, btn_y + 5, hotkeys[btn_i], 1.2, 0.7, 0.85, 1.0, 0.95);
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 51, labels[btn_i], 1.1, 0.9, 0.92, 0.96, 1.0);
                    var cbuf: [16]u8 = undefined;
                    const cstr = std.fmt.bufPrint(&cbuf, "${d}", .{stats.cost}) catch "";
                    drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 64, cstr, 1.15, if (can_afford) 0.96 else 0.9, if (can_afford) 0.84 else 0.25, 0.15, 1.0);

                    if (hovered) {
                        const bname = game.types.getBuildingName(bt, state.game_state.player_faction);
                        tooltip_text = std.fmt.bufPrint(&tooltip_buf, "BUILD {s} | COST ${d} | PWR {d}", .{ bname, stats.cost, stats.power }) catch bname;
                    }
                }
                // Slot 5: Train Worker/Dozer directly from Command Center
                const w_btn_x: f32 = 16 + 5 * 70;
                const w_btn_y: f32 = vh - 92;
                const w_stats = game.types.getUnitStats(.Worker, state.game_state.player_faction);
                const w_afford = state.game_state.player_money >= w_stats.cost;
                const w_hover = state.current_mouse_x >= w_btn_x and state.current_mouse_x <= w_btn_x + 64 and
                    state.current_mouse_y >= w_btn_y and state.current_mouse_y <= w_btn_y + 78;
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x, w_btn_y, 64, 78, if (w_hover) 0.95 else 0.38, if (w_hover) 0.8 else 0.34, 0.22, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x + 2, w_btn_y + 2, 60, 74, 0.15, 0.14, 0.12, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x + 18, w_btn_y + 18, 24, 18, 0.95, 0.78, 0.15, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, w_btn_x + 42, w_btn_y + 16, 5, 22, 0.78, 0.78, 0.82, 1.0);
                drawTextCentered(renderer, ctx, w_btn_x + 32, w_btn_y + 51, "DOZER", 1.1, 0.92, 0.92, 0.96, 1.0);
                var wcbuf: [16]u8 = undefined;
                const wcstr = std.fmt.bufPrint(&wcbuf, "${d}", .{w_stats.cost}) catch "";
                drawTextCentered(renderer, ctx, w_btn_x + 32, w_btn_y + 64, wcstr, 1.15, if (w_afford) 0.96 else 0.9, if (w_afford) 0.84 else 0.25, 0.15, 1.0);
                if (w_hover) {
                    tooltip_text = std.fmt.bufPrint(&tooltip_buf, "TRAIN WORKER/DOZER | COST ${d} | HARVESTS & SPEEDS BUILD", .{w_stats.cost}) catch "";
                }
            } else if (building.building_type == .SupplyCenter) {
                // Slot 0 [Q]: Supply Center Logistics Upgrade (Supply Lines / Heavy Convoy / Worker Shoes)
                const btn_x: f32 = 16;
                const btn_y: f32 = vh - 92;
                const done = state.game_state.supply_upgraded;
                const can_afford = !done and state.game_state.player_money >= game.types.SUPPLY_UPGRADE_COST;
                const hovered = state.current_mouse_x >= btn_x and state.current_mouse_x <= btn_x + 64 and
                    state.current_mouse_y >= btn_y and state.current_mouse_y <= btn_y + 78;
                sprite_renderer_draw_rect(renderer, ctx, btn_x, btn_y, 64, 78, if (done) 0.2 else if (hovered) 0.95 else 0.72, if (done) 0.75 else if (hovered) 0.8 else 0.56, 0.16, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, btn_y + 2, 60, 74, 0.15, 0.13, 0.1, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, btn_x + 18, btn_y + 18, 28, 20, 0.95, 0.76, 0.18, 1.0);
                sprite_renderer_draw_rect(renderer, ctx, btn_x + 22, btn_y + 22, 20, 12, 0.72, 0.52, 0.1, 1.0);
                drawText(renderer, ctx, btn_x + 5, btn_y + 5, "Q", 1.2, 0.7, 0.85, 1.0, 0.95);
                const short_lbl: []const u8 = if (state.game_state.player_faction == .GLA) "SHOES" else "SUPPLY+";
                drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 51, short_lbl, 1.05, 0.96, 0.92, 0.78, 1.0);
                drawTextCentered(renderer, ctx, btn_x + 32, btn_y + 64, if (done) "DONE" else "$900", 1.15, if (done) 0.3 else if (can_afford) 0.96 else 0.9, if (done) 0.95 else if (can_afford) 0.84 else 0.25, 0.18, 1.0);
                if (hovered) {
                    const upg_name = game.types.getSupplyUpgradeName(state.game_state.player_faction);
                    tooltip_text = std.fmt.bufPrint(&tooltip_buf, "{s} ($900) | +40% CARRY (420) & +25% WORKER SPEED", .{upg_name}) catch upg_name;
                }
            }
        }
    }

    // Empty slots when no building selected
    if (state.game_state.selected_building_index == null) {
        for (0..6) |i| {
            const btn_x: f32 = 16 + @as(f32, @floatFromInt(i)) * 70;
            sprite_renderer_draw_rect(renderer, ctx, btn_x, vh - 92, 64, 78, 0.22, 0.24, 0.29, 0.8);
            sprite_renderer_draw_rect(renderer, ctx, btn_x + 2, vh - 90, 60, 74, 0.12, 0.13, 0.17, 0.9);
        }
    }

    // Hover Tooltip Bar right above control panel
    if (tooltip_text) |tt| {
        const tw = font.measureWidth(tt, 1.45) + 20.0;
        sprite_renderer_draw_rect(renderer, ctx, 16, vh - 130, tw, 22, 0.06, 0.08, 0.12, 0.94);
        sprite_renderer_draw_rect(renderer, ctx, 16, vh - 130, tw, 2, 0.95, 0.78, 0.2, 0.95);
        drawText(renderer, ctx, 26, vh - 124, tt, 1.45, 0.95, 0.96, 0.98, 1.0);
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

    // Initialize audio engine & main menu theme
    macos_audio_init();
    defer macos_audio_shutdown();

    // Initialize game state & restore saved preferences!
    var state = MainState.init();
    const saved_prefs = game.Preferences.load();
    state.menu_faction = saved_prefs.faction;
    state.menu_difficulty = saved_prefs.difficulty;
    state.menu_map = saved_prefs.map;
    state.menu_victory_mode = saved_prefs.victory_mode;
    state.menu_match_mode = saved_prefs.match_mode;
    state.career_wins = saved_prefs.wins;
    state.career_losses = saved_prefs.losses;
    state.career_kills = saved_prefs.total_kills;
    state.career_best_sec = saved_prefs.best_win_sec;
    macos_window_set_fog_of_war(saved_prefs.fog_enabled);
    macos_audio_set_master_volume(@as(f32, @floatFromInt(saved_prefs.volume_pct)) / 100.0);
    macos_audio_set_muted(saved_prefs.muted);
    macos_audio_play_music("music/CCG_MTitleMetalRemix_BB.mp3", 0.25, true);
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

        // Check for menu actions (New Game -> Main Menu / Restart -> Restart match)
        if (macos_window_should_new_game()) {
            macos_window_set_paused(false);
            state.in_main_menu = true;
            macos_audio_play_music("music/CCG_MTitleMetalRemix_BB.mp3", 0.25, true);
        }
        if (macos_window_should_restart()) {
            state.in_main_menu = false;
            state.reset();
        }

        // Sync menu toggles
        if (window.key_p_pressed and !state.in_main_menu) {
            macos_window_set_paused(!macos_window_is_paused());
        }
        if (window.key_f_pressed) {
            macos_window_set_fog_of_war(!macos_window_show_fog_of_war());
            state.savePreferences();
        }
        if (window.key_m_pressed) {
            macos_audio_set_muted(!macos_audio_is_muted());
            state.savePreferences();
            state.notifyEva(if (macos_audio_is_muted()) "AUDIO MUTED" else "AUDIO ENABLED", false);
        }
        if (window.key_lbracket_pressed) {
            const v = @max(0.0, macos_audio_get_master_volume() - 0.15);
            macos_audio_set_master_volume(v);
            state.savePreferences();
            state.notifyEva(if (v <= 0.01) "VOLUME: 0%" else if (v < 0.35) "VOLUME: LOW" else if (v < 0.7) "VOLUME: MEDIUM" else "VOLUME: HIGH", false);
        }
        if (window.key_rbracket_pressed) {
            const v = @min(1.0, macos_audio_get_master_volume() + 0.15);
            macos_audio_set_master_volume(v);
            if (macos_audio_is_muted()) macos_audio_set_muted(false);
            state.savePreferences();
            state.notifyEva(if (v >= 0.98) "VOLUME: 100%" else if (v >= 0.7) "VOLUME: HIGH" else "VOLUME: MEDIUM", false);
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

        if (macos_window_should_select_all() and !state.in_main_menu) {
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
        macos_audio_set_music_duck(is_paused);

        handleInput(&state, &window, dt);
        if (!state.in_main_menu and !is_paused and !state.victory_checker.isGameOver()) {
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
