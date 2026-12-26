// Command & Conquer: Generals - Zero Hour (Native macOS Apple Silicon Metal 3D Port)
// Grounded in EA SAGE (electronicarts/CnC_Generals_Zero_Hour) + TheSuperHackers/GeneralsGameCode.
// Mounts real .big archives (no fallbacks!), compiles real .ini templates, renders real .map 3D terrain +
// real .W3D models (damaged/rubble states, rotating turrets/rotors/recoil) + real .DDS/.TGA textures +
// real HD MappedImage cameos + shaded-relief radar minimap + 3D particles + zig-audio CoreAudio 3D SFX.

const std = @import("std");
const sage = @import("sage");
const font = @import("ui/font.zig");

const gfx = sage.gfx.asset_cache;
const logic = sage.logic.engine;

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
    key_ctrl: bool,
    key_shift: bool,
    key_alt: bool,
    number_key_pressed: i8,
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
    key_y_pressed: bool,
    key_o_pressed: bool,
    key_slash_pressed: bool,
    key_f1_pressed: bool,
    key_f2_pressed: bool,
    key_f3_pressed: bool,
    key_f4_pressed: bool,
    key_f5_pressed: bool,
    key_f6_pressed: bool,
    key_f7_pressed: bool,
    key_plus_pressed: bool,
    key_minus_pressed: bool,
    key_lbracket_pressed: bool,
    key_rbracket_pressed: bool,
    key_enter_pressed: bool,
    mouse_left_down: bool,
    mouse_right_down: bool,
    mouse_middle_down: bool,
    mouse_left_clicked: bool,
    mouse_right_clicked: bool,
    mouse_left_double_clicked: bool,
    scroll_delta_x: f32,
    scroll_delta_y: f32,
    width: f32,
    height: f32,
};

extern "c" fn macos_window_create(title: [*:0]const u8, width: u32, height: u32, resizable: bool) MacOSWindow;
extern "c" fn macos_window_show(window: *MacOSWindow) void;
extern "c" fn macos_window_poll_events(window: *MacOSWindow) bool;
extern "c" fn macos_window_get_mouse_position(window: *MacOSWindow, x: *f32, y: *f32) void;
extern "c" fn macos_window_destroy(window: *MacOSWindow) void;

const TerrainGpuBatch = struct {
    mesh_id: u32,
    tex_id: u32,
};

const Particle3D = struct {
    active: bool = false,
    pos: sage.math.Vec3 = sage.math.Vec3.zero,
    vel: sage.math.Vec3 = sage.math.Vec3.zero,
    size: f32 = 4.0,
    grow: f32 = 4.0,
    life: f32 = 0.0,
    max_life: f32 = 1.0,
    color: [4]f32 = .{ 1, 1, 1, 1 },
};

const OrderMarker3D = struct {
    active: bool = false,
    pos: sage.math.Vec3 = sage.math.Vec3.zero,
    life: f32 = 0.0,
    max_life: f32 = 0.65,
    color: [4]f32 = .{ 0.28, 0.98, 0.42, 0.92 },
};

const OFFICIAL_MAP_ROTATION = [_][]const u8{
    "Maps/BarrenBadlands/BarrenBadlands.map",
    "Maps/Alpine Assault/Alpine Assault.map",
    "Maps/Bitter Winter/Bitter Winter.map",
    "Maps/ArmoredFury/ArmoredFury.map",
    "Maps/Bridge Busters/Bridge Busters.map",
};

fn drawHudText(x: f32, y: f32, scale: f32, text: []const u8, r: f32, g: f32, b: f32, a: f32) void {
    var cx = x;
    for (text) |ch| {
        const glyph = font.getGlyph(ch);
        for (glyph, 0..) |row_bits, ry| {
            var rx: usize = 0;
            while (rx < 5) : (rx += 1) {
                const mask = @as(u5, 1) << @intCast(4 - rx);
                if ((row_bits & mask) != 0) {
                    gfx.metal3d_push_hud_rect(
                        cx + @as(f32, @floatFromInt(rx)) * scale,
                        y + @as(f32, @floatFromInt(ry)) * scale,
                        scale,
                        scale,
                        r, g, b, a,
                    );
                }
            }
        }
        cx += 6.0 * scale;
    }
}

fn push3DDisc(center: sage.math.Vec3, radius: f32, col: [4]f32) void {
    const segs: usize = 12;
    const z = center.z + 0.6;
    for (0..segs) |i| {
        const a0 = (@as(f32, @floatFromInt(i)) / @as(f32, segs)) * std.math.tau;
        const a1 = (@as(f32, @floatFromInt(i + 1)) / @as(f32, segs)) * std.math.tau;
        gfx.metal3d_push_fx3d_tri(
            center.x, center.y, z,
            center.x + @cos(a0) * radius, center.y + @sin(a0) * radius, z,
            center.x + @cos(a1) * radius, center.y + @sin(a1) * radius, z,
            col[0], col[1], col[2], col[3],
        );
    }
}

fn push3DRing(center: sage.math.Vec3, radius: f32, thickness: f32, col: [4]f32) void {
    const segs: usize = 20;
    const z = center.z + 1.4;
    for (0..segs) |i| {
        const a0 = (@as(f32, @floatFromInt(i)) / @as(f32, segs)) * std.math.tau;
        const a1 = (@as(f32, @floatFromInt(i + 1)) / @as(f32, segs)) * std.math.tau;
        const r_in = @max(1.0, radius - thickness);
        const r_out = radius;
        const c0 = @cos(a0);
        const s0 = @sin(a0);
        const c1 = @cos(a1);
        const s1 = @sin(a1);
        gfx.metal3d_push_fx3d_tri(
            center.x + c0 * r_in, center.y + s0 * r_in, z,
            center.x + c0 * r_out, center.y + s0 * r_out, z,
            center.x + c1 * r_out, center.y + s1 * r_out, z,
            col[0], col[1], col[2], col[3],
        );
        gfx.metal3d_push_fx3d_tri(
            center.x + c0 * r_in, center.y + s0 * r_in, z,
            center.x + c1 * r_out, center.y + s1 * r_out, z,
            center.x + c1 * r_in, center.y + s1 * r_in, z,
            col[0], col[1], col[2], col[3],
        );
    }
}

fn push3DBeam(a: sage.math.Vec3, b: sage.math.Vec3, half_w: f32, col: [4]f32) void {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const len = @max(0.01, @sqrt(dx * dx + dy * dy));
    const px = (-dy / len) * half_w;
    const py = (dx / len) * half_w;
    gfx.metal3d_push_fx3d_tri(
        a.x - px, a.y - py, a.z,
        a.x + px, a.y + py, a.z,
        b.x + px, b.y + py, b.z,
        col[0], col[1], col[2], col[3],
    );
    gfx.metal3d_push_fx3d_tri(
        a.x - px, a.y - py, a.z,
        b.x + px, b.y + py, b.z,
        b.x - px, b.y - py, b.z,
        col[0], col[1], col[2], col[3],
    );
}

fn push3DBillboard(pos: sage.math.Vec3, half_sz: f32, col: [4]f32) void {
    // Crossed upright quads so 3D smoke/explosion puffs look volumetric from any camera orbit angle!
    gfx.metal3d_push_fx3d_tri(pos.x - half_sz, pos.y, pos.z - half_sz, pos.x + half_sz, pos.y, pos.z - half_sz, pos.x + half_sz, pos.y, pos.z + half_sz, col[0], col[1], col[2], col[3]);
    gfx.metal3d_push_fx3d_tri(pos.x - half_sz, pos.y, pos.z - half_sz, pos.x + half_sz, pos.y, pos.z + half_sz, pos.x - half_sz, pos.y, pos.z + half_sz, col[0], col[1], col[2], col[3]);
    gfx.metal3d_push_fx3d_tri(pos.x, pos.y - half_sz, pos.z - half_sz, pos.x, pos.y + half_sz, pos.z - half_sz, pos.x, pos.y + half_sz, pos.z + half_sz, col[0], col[1], col[2], col[3]);
    gfx.metal3d_push_fx3d_tri(pos.x, pos.y - half_sz, pos.z - half_sz, pos.x, pos.y + half_sz, pos.z + half_sz, pos.x, pos.y - half_sz, pos.z + half_sz, col[0], col[1], col[2], col[3]);
}

fn push3DHealthBar(pos: sage.math.Vec3, half_w: f32, hp_ratio: f32, vet: u8, garrison_count: u8) void {
    const z = pos.z + 24.0;
    const h: f32 = 2.6;
    const fill_w = half_w * 2.0 * std.math.clamp(hp_ratio, 0.0, 1.0);
    gfx.metal3d_push_fx3d_tri(pos.x - half_w, pos.y, z, pos.x + half_w, pos.y, z, pos.x + half_w, pos.y, z + h, 0.05, 0.05, 0.06, 0.85);
    gfx.metal3d_push_fx3d_tri(pos.x - half_w, pos.y, z, pos.x + half_w, pos.y, z + h, pos.x - half_w, pos.y, z + h, 0.05, 0.05, 0.06, 0.85);
    const r: f32 = if (hp_ratio < 0.35) 0.95 else if (hp_ratio < 0.65) 0.95 else 0.22;
    const g: f32 = if (hp_ratio < 0.35) 0.20 else if (hp_ratio < 0.65) 0.80 else 0.90;
    const b: f32 = 0.20;
    const x0 = pos.x - half_w;
    const x1 = x0 + fill_w;
    gfx.metal3d_push_fx3d_tri(x0, pos.y - 0.3, z + 0.3, x1, pos.y - 0.3, z + 0.3, x1, pos.y - 0.3, z + h - 0.3, r, g, b, 0.95);
    gfx.metal3d_push_fx3d_tri(x0, pos.y - 0.3, z + 0.3, x1, pos.y - 0.3, z + h - 0.3, x0, pos.y - 0.3, z + h - 0.3, r, g, b, 0.95);

    // Floating gold Veterancy chevrons (1..3 stars)
    for (0..vet) |vi| {
        const vx = pos.x - 4.0 * @as(f32, @floatFromInt(vet)) + @as(f32, @floatFromInt(vi)) * 6.0;
        const vz = z + 5.0;
        gfx.metal3d_push_fx3d_tri(vx, pos.y, vz, vx + 3.5, pos.y, vz, vx + 1.75, pos.y, vz + 3.8, 1.0, 0.85, 0.20, 0.98);
    }
    // Garrison pips for occupied civilian buildings
    for (0..garrison_count) |gi| {
        const gx = pos.x - half_w + @as(f32, @floatFromInt(gi)) * 4.2;
        const gz = z + 5.2;
        gfx.metal3d_push_fx3d_tri(gx, pos.y, gz, gx + 3.0, pos.y, gz, gx + 3.0, pos.y, gz + 3.0, 0.30, 0.82, 1.0, 0.95);
    }
}

fn spawnParticle(pool: []Particle3D, cursor: *usize, p: Particle3D) void {
    pool[cursor.* % pool.len] = p;
    cursor.* += 1;
}

fn uploadTerrainToGpu(
    allocator: std.mem.Allocator,
    renderer: *gfx.Metal3DRenderer,
    cache: *gfx.AssetCache,
    map_data: *const sage.map.MapData,
    terrain_gpu: *std.ArrayListUnmanaged(TerrainGpuBatch),
) !void {
    terrain_gpu.clearRetainingCapacity();
    var terrain_geom = try sage.gfx.terrain_mesh.buildTerrainMesh(allocator, map_data);
    defer terrain_geom.deinit();
    for (terrain_geom.batches) |tb| {
        const mid = gfx.metal3d_upload_mesh(
            renderer,
            tb.vertices.ptr,
            @intCast(tb.vertices.len),
            tb.indices.ptr,
            @intCast(tb.indices.len),
        );
        if (mid == 0) continue;
        const tid = cache.getTerrainClassTexture(tb.texture_class_name);
        try terrain_gpu.append(allocator, .{ .mesh_id = mid, .tex_id = tid });
    }
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const io = init.io;
    const home = init.environ_map.get("HOME");
    const env_data_dir = init.environ_map.get("GENERALS_DATA_DIR");

    var out_buf: [4096]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(io, &out_buf);
    const out = &fw.interface;

    var loaded_cfg = sage.config.load(allocator, io, home, init.environ_map);
    defer loaded_cfg.deinit();

    const args = try init.minimal.args.toSlice(allocator);
    defer allocator.free(args);

    var data_dirs: std.ArrayListUnmanaged([]const u8) = .empty;
    defer data_dirs.deinit(allocator);
    var mods: std.ArrayListUnmanaged([]const u8) = .empty;
    defer mods.deinit(allocator);
    var map_idx: usize = 0;
    var map_arg: []const u8 = OFFICIAL_MAP_ROTATION[0];
    var smoke_frames: u32 = 0;
    var retail_104: bool = loaded_cfg.config.retail_104;
    var replay_path_arg: ?[]const u8 = null;
    var save_at_frame: u32 = 0;
    var save_to_path: ?[]const u8 = null;

    var ai: usize = 1;
    while (ai < args.len) : (ai += 1) {
        if ((std.mem.eql(u8, args[ai], "-dataDir") or std.mem.eql(u8, args[ai], "--data-dir")) and ai + 1 < args.len) {
            ai += 1;
            try data_dirs.append(allocator, args[ai]);
        } else if ((std.mem.eql(u8, args[ai], "-mod") or std.mem.eql(u8, args[ai], "--mod")) and ai + 1 < args.len) {
            ai += 1;
            try mods.append(allocator, args[ai]);
        } else if (std.mem.eql(u8, args[ai], "--map") and ai + 1 < args.len) {
            ai += 1;
            map_arg = args[ai];
        } else if ((std.mem.eql(u8, args[ai], "-replay") or std.mem.eql(u8, args[ai], "--replay")) and ai + 1 < args.len) {
            ai += 1;
            replay_path_arg = args[ai];
        } else if ((std.mem.eql(u8, args[ai], "-saveatframe") or std.mem.eql(u8, args[ai], "--save-at-frame")) and ai + 1 < args.len) {
            ai += 1;
            save_at_frame = std.fmt.parseInt(u32, args[ai], 10) catch 0;
        } else if ((std.mem.eql(u8, args[ai], "-saveto") or std.mem.eql(u8, args[ai], "--save-to")) and ai + 1 < args.len) {
            ai += 1;
            save_to_path = args[ai];
        } else if (std.mem.eql(u8, args[ai], "--retail-104")) {
            retail_104 = true;
        } else if (std.mem.eql(u8, args[ai], "--smoke-test") and ai + 1 < args.len) {
            ai += 1;
            smoke_frames = std.fmt.parseInt(u32, args[ai], 10) catch 60;
        }
    }

    // Optional live .rep Observer Playback mode (--replay <file.rep>)!
    var loaded_replay: ?sage.logic.replay.ReplayData = null;
    defer if (loaded_replay) |*lr| lr.deinit();
    if (replay_path_arg) |rp| {
        loaded_replay = sage.logic.replay.loadFromFile(allocator, io, rp) catch null;
        if (loaded_replay) |lr| {
            if (lr.header.map_path.len > 0) map_arg = lr.header.map_path;
        }
    }

    // 1. Mount authentic Zero Hour .big archives (strict zero-fallback!)
    var vfs = sage.vfs.Vfs.init(allocator, io);
    defer vfs.deinit();
    vfs.mountStandard(
        .{ .mod_archives = mods.items, .data_dirs = data_dirs.items },
        home,
        env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    ) catch |err| {
        if (err == sage.vfs.fs.Error.NoBigArchivesFound) {
            try out.print(
                \\Command & Conquer: Generals - Zero Hour (Native Metal 3D Port)
                \\ERROR: No retail Zero Hour .big archives found.
                \\Run: ./scripts/setup-data.sh ~/Downloads/ZHE_BIG100a
                \\Or:  ./scripts/setup-data.sh --steam YOUR_STEAM_USERNAME
                \\
            , .{});
            try out.flush();
            return;
        }
        return err;
    };

    // 2. Compile ALL .ini templates & .str/.csf strings from the .big archives
    var reg = sage.ini.Registry.init(allocator);
    defer reg.deinit();
    try reg.loadFromVfs(allocator, &vfs);

    // Verify authentic ControlBar.wnd from .big
    if (vfs.readBigSlice("window/controlbar.wnd")) |wnd_bytes| {
        if (sage.ui.wnd_parser.parse(allocator, wnd_bytes)) |lay_const| {
            var lay = lay_const;
            defer lay.deinit();
        } else |_| {}
    } else |_| {}

    // 3. Load real .map binary terrain & placed objects
    const map_raw = vfs.readBigSlice(map_arg) catch blk: {
        const all_maps = try vfs.listMatching(allocator, "", ".map");
        defer allocator.free(all_maps);
        if (all_maps.len == 0) return error.NoMapsInBigArchives;
        map_arg = all_maps[0];
        break :blk try vfs.readBigSlice(map_arg);
    };
    var map_data = try sage.map.parse(allocator, map_raw);
    defer map_data.deinit();

    // 4. Boot deterministic 30 Hz GameLogic on the real map (supporting all 12 Zero Hour Generals & Patch 1.04p switch!)
    var sim = try logic.GameLogic.init(allocator, &reg, &map_data);
    defer sim.deinit();
    sim.patch_104p_enabled = !retail_104;
    var p1_general: logic.GeneralKind = if (loaded_replay) |lr| lr.header.p1_general else .usa_vanilla;
    var p2_general: logic.GeneralKind = if (loaded_replay) |lr| lr.header.p2_general else .china_vanilla;
    try sim.startSkirmishWithGenerals(p1_general, p2_general);
    if (loaded_replay != null) sim.fog_enabled = false; // Observer Mode reveals full battlefield!
    var replay_cursor: usize = 0;

    // 5. Boot native Cocoa Window + Apple Silicon Metal 3D Renderer
    const win_w: u32 = if (loaded_cfg.config.xres >= 800) loaded_cfg.config.xres else 1440;
    const win_h: u32 = if (loaded_cfg.config.yres >= 600) loaded_cfg.config.yres else 900;
    var win = macos_window_create("Command & Conquer: Generals - Zero Hour (Metal 3D)", win_w, win_h, true);
    macos_window_show(&win);

    var renderer = gfx.metal3d_create(win.ns_window);
    if (renderer.device == null) {
        try out.print("ERROR: Failed to initialize Metal 3D device\n", .{});
        try out.flush();
        macos_window_destroy(&win);
        return;
    }

    var cache = gfx.AssetCache.init(allocator, &renderer, &vfs, &reg);
    defer cache.deinit();

    var terrain_gpu: std.ArrayListUnmanaged(TerrainGpuBatch) = .empty;
    defer terrain_gpu.deinit(allocator);
    try uploadTerrainToGpu(allocator, &renderer, &cache, &map_data, &terrain_gpu);
    var minimap_tex_id: u32 = cache.buildMinimapTexture(&map_data);
    const fog_tex_id: u32 = cache.createFogTexture();
    cache.updateFogTexture(fog_tex_id, &sim.fog_grid);

    // 6. Boot zig-audio + CoreAudio 3D spatial sound engine
    var audio_eng = sage.audio.AudioEngine.init(allocator, &vfs, &reg);
    defer audio_eng.deinit();
    if (smoke_frames == 0) {
        audio_eng.startOutput();
        audio_eng.playEvent("MusicTrack_USA_01", null, true);
    }

    // 7. Setup authentic GameData.ini 3D RTS perspective camera focused on Player 1 HQ
    const init_h = @max(240.0, reg.game_data.camera_height);
    var cam = sage.gfx.camera.RtsCamera{
        .height = init_h,
        .desired_height = init_h,
        .pitch_deg = 52.0,
    };
    if (map_data.start_positions[0]) |p1s| {
        cam.snapTo(.{ .x = p1s.x, .y = p1s.y, .z = map_data.sampleHeight(p1s.x, p1s.y) });
    } else {
        cam.snapTo(.{ .x = map_data.worldWidth() * 0.5, .y = map_data.worldHeight() * 0.5, .z = 10.0 });
    }

    try out.print(
        \\=== Generals Zero Hour Metal 3D Booted ===
        \\Archives:  {d} .big ({d} files) | INIs: {d} ({d} objects, {d} weapons)
        \\Map:       {s} ({d}x{d}, {d} terrain batches, {d} live objects, radar_tex={d})
        \\
    , .{
        vfs.stats.archives_mounted,
        vfs.stats.total_files,
        reg.stats.ini_files_loaded,
        reg.stats.objects,
        reg.stats.weapons,
        map_arg,
        map_data.width,
        map_data.height,
        terrain_gpu.items.len,
        sim.objects.items.len,
        minimap_tex_id,
    });
    try out.flush();

    // 8. Main Decoupled Render (60-120 Hz) + Fixed 30 Hz GameLogic Loop
    var paused = false;
    var show_pause_menu = false;
    var show_help = false;
    var show_intel = false;
    var show_profiler = false;
    var game_speed: u32 = 1; // 1x..3x live, 1x..8x in --replay Observer Mode!
    var attack_move_mode = false;
    var pending_build_slot: ?u8 = null;
    var drag_selecting = false;
    var drag_start_x: f32 = 0;
    var drag_start_y: f32 = 0;
    var last_mid_x: f32 = 0;
    var sim_accum: f32 = 0.0;
    var anim_time: f32 = 0.0;
    var rendered_frames: u32 = 0;
    var control_groups: [10][64]u32 = @splat(@splat(0));
    var control_group_lens: [10]usize = @splat(0);
    var particles: [256]Particle3D = @splat(.{});
    var particle_cursor: usize = 0;
    var order_markers: [16]OrderMarker3D = @splat(.{});
    var marker_cursor: usize = 0;
    var idle_worker_cycle: usize = 0;
    var toast_buf: [128]u8 = undefined;
    var toast_len: usize = 0;
    var toast_timer: f32 = 0.0;
    var saved_auto_replay = false;
    const identity_mat: [16]f32 = @bitCast(sage.math.Mat4.identity.cols);

    while (!win.should_close) {
        if (!macos_window_poll_events(&win)) break;
        if (win.key_escape_pressed) {
            if (pending_build_slot != null) {
                pending_build_slot = null;
            } else if (show_help or show_intel) {
                show_help = false;
                show_intel = false;
            } else {
                show_pause_menu = !show_pause_menu;
                paused = show_pause_menu;
            }
        }
        if (win.key_p_pressed) {
            paused = !paused;
            show_pause_menu = false;
        }
        if (win.key_l_pressed) {
            const max_spd: u32 = if (loaded_replay != null) 8 else 3;
            game_speed = if (game_speed >= max_spd) 1 else game_speed + 1;
        }
        if (win.key_f5_pressed) {
            sim.pushCommand(.{ .slot = 0, .kind = .set_battle_plan });
            const msg = std.fmt.bufPrint(&toast_buf, "BATTLE PLAN: {s}", .{sim.players[0].battle_plan.displayName()}) catch "BATTLE PLAN";
            toast_len = msg.len;
            toast_timer = 3.0;
        }
        if (win.key_f6_pressed) {
            sim.pushCommand(.{ .slot = 0, .kind = .train_hero });
            const msg = std.fmt.bufPrint(&toast_buf, "TRAINING FACTION HERO ($1500)", .{}) catch "HERO";
            toast_len = msg.len;
            toast_timer = 2.8;
        }
        if (win.key_f7_pressed) {
            show_profiler = !show_profiler;
        }
        if (win.key_slash_pressed) show_help = !show_help;
        if (win.key_i_pressed) show_intel = !show_intel;
        if (win.key_m_pressed) audio_eng.muted = !audio_eng.muted;
        if (win.key_f_pressed) sim.fog_enabled = !sim.fog_enabled;
        if (win.key_g_pressed) attack_move_mode = !attack_move_mode;
        if (win.key_tab_pressed) {
            for (sim.objects.items) |*o| {
                o.selected = (o.alive and o.owner == 0 and !o.template.is_structure and !o.template.is_dozer and !o.template.is_harvester);
            }
        }
        if (win.key_space_pressed) {
            if (sim.last_alert_pos) |ap| {
                cam.focusOn(ap.x, ap.y);
            }
        }
        // [Y] Cycle through idle friendly Dozers / Workers & focus camera!
        if (win.key_y_pressed) {
            var worker_ids: [16]u32 = undefined;
            var wcnt: usize = 0;
            for (sim.objects.items) |o| {
                if (o.alive and o.owner == 0 and o.template.is_dozer and wcnt < 16) {
                    worker_ids[wcnt] = o.id;
                    wcnt += 1;
                }
            }
            if (wcnt > 0) {
                const pick_id = worker_ids[idle_worker_cycle % wcnt];
                idle_worker_cycle += 1;
                for (sim.objects.items) |*o| o.selected = (o.id == pick_id);
                if (sim.findObject(pick_id)) |wk| {
                    cam.focusOn(wk.pos.x, wk.pos.y);
                }
            }
        }
        // [O] Save compact binary .rep match replay!
        if (win.key_o_pressed) {
            var rpath_buf: [512]u8 = undefined;
            const rpath = if (home) |h|
                std.fmt.bufPrint(&rpath_buf, "{s}/Library/Application Support/GeneralsZeroHour/Replays/last_match.rep", .{h}) catch "last_match.rep"
            else
                "last_match.rep";
            if (sage.logic.replay.saveToFile(allocator, io, rpath, .{
                .map_path = map_arg,
                .p1_general = p1_general,
                .p2_general = p2_general,
                .total_frames = sim.logic_frame,
                .final_crc = sim.computeLogicCRC(),
            }, sim.replay_log.items)) |_| {
                const msg = std.fmt.bufPrint(&toast_buf, "REPLAY SAVED ({d} FRAMES, {d} CMDS)", .{ sim.logic_frame, sim.replay_log.items.len }) catch "REPLAY SAVED";
                toast_len = msg.len;
                toast_timer = 3.5;
            } else |_| {
                const msg = std.fmt.bufPrint(&toast_buf, "REPLAY SAVE FAILED", .{}) catch "REPLAY FAILED";
                toast_len = msg.len;
                toast_timer = 3.0;
            }
        }

        // Control Groups: Ctrl+1..9 assign, 1..9 recall
        if (win.number_key_pressed >= 1 and win.number_key_pressed <= 9) {
            const gidx: usize = @intCast(win.number_key_pressed);
            if (win.key_ctrl or win.key_alt) {
                var cnt: usize = 0;
                for (sim.objects.items) |o| {
                    if (o.alive and o.owner == 0 and o.selected and cnt < 64) {
                        control_groups[gidx][cnt] = o.id;
                        cnt += 1;
                    }
                }
                control_group_lens[gidx] = cnt;
            } else if (control_group_lens[gidx] > 0) {
                for (sim.objects.items) |*o| o.selected = false;
                for (control_groups[gidx][0..control_group_lens[gidx]]) |uid| {
                    if (sim.findObject(uid)) |obj| obj.selected = true;
                }
            }
        }

        const vw: f32 = if (win.width > 100) win.width else 1440.0;
        const vh: f32 = if (win.height > 100) win.height else 900.0;
        const hud_h: f32 = 132.0;

        var mx: f32 = 0;
        var my: f32 = 0;
        macos_window_get_mouse_position(&win, &mx, &my);

        // Camera controls: WASD / Arrows / Edge-scroll / Scroll zoom / Middle-drag orbit / H jump HQ
        const pan_spd: f32 = 11.0;
        var pan_r: f32 = 0;
        var pan_f: f32 = 0;
        if (win.key_d or win.key_right) pan_r += pan_spd;
        if (win.key_a or win.key_left) pan_r -= pan_spd;
        if (win.key_w or win.key_up) pan_f += pan_spd;
        if (win.key_s or win.key_down) pan_f -= pan_spd;
        if (smoke_frames == 0 and mx > 0 and my > 0 and mx < vw and my < vh) {
            if (mx < 10.0) pan_r -= pan_spd * 0.8;
            if (mx > vw - 10.0) pan_r += pan_spd * 0.8;
            if (my < 10.0) pan_f += pan_spd * 0.8;
            if (my > vh - 10.0) pan_f -= pan_spd * 0.8;
        }
        if (pan_r != 0 or pan_f != 0) {
            cam.pan(pan_r, pan_f, 40.0, map_data.worldWidth() - 40.0, map_data.worldHeight() - 40.0);
        }
        if (win.scroll_delta_y != 0) cam.zoom(-win.scroll_delta_y * 12.0);
        if (win.key_plus_pressed) cam.zoom(-35.0);
        if (win.key_minus_pressed) cam.zoom(35.0);
        if (win.key_lbracket_pressed) cam.orbit(-0.22);
        if (win.key_rbracket_pressed) cam.orbit(0.22);
        if (win.mouse_middle_down) {
            if (last_mid_x != 0) cam.orbit((mx - last_mid_x) * 0.006);
            last_mid_x = mx;
        } else {
            last_mid_x = 0;
        }
        if (win.key_h_pressed) {
            if (map_data.start_positions[0]) |p1s| {
                cam.focusOn(p1s.x, p1s.y);
            }
        }
        cam.updateDamping(1.0 / 60.0);
        cam.target.z = map_data.sampleHeight(cam.target.x, cam.target.y);
        audio_eng.setListener(cam.target, cam.yaw_rad);

        // All 12 Zero Hour Generals cycling: F1 cycles 4 USA Generals, F2 cycles 4 China Generals, F3 cycles 4 GLA Generals!
        // F4 switches official Zero Hour maps live!
        if (win.key_f1_pressed or win.key_f2_pressed or win.key_f3_pressed) {
            if (win.key_f1_pressed) {
                p1_general = if (p1_general.baseFaction() == .usa) p1_general.nextInFaction() else .usa_vanilla;
                p2_general = .china_nuke;
            } else if (win.key_f2_pressed) {
                p1_general = if (p1_general.baseFaction() == .china) p1_general.nextInFaction() else .china_vanilla;
                p2_general = .gla_stealth;
            } else {
                p1_general = if (p1_general.baseFaction() == .gla) p1_general.nextInFaction() else .gla_vanilla;
                p2_general = .usa_laser;
            }
            try sim.startSkirmishWithGenerals(p1_general, p2_general);
            cache.updateFogTexture(fog_tex_id, &sim.fog_grid);
            if (smoke_frames == 0) audio_eng.playFactionMusic(p1_general.baseFaction().displayName());
            const msg = std.fmt.bufPrint(&toast_buf, "GENERAL: {s}", .{p1_general.displayName()}) catch "GENERAL SWITCHED";
            toast_len = msg.len;
            toast_timer = 3.2;
        } else if (win.key_f4_pressed) {
            map_idx = (map_idx + 1) % OFFICIAL_MAP_ROTATION.len;
            const next_map_path = OFFICIAL_MAP_ROTATION[map_idx];
            if (vfs.readBigSlice(next_map_path)) |next_raw| {
                if (sage.map.parse(allocator, next_raw)) |new_map| {
                    sim.deinit();
                    map_data.deinit();
                    map_data = new_map;
                    map_arg = next_map_path;
                    sim = try logic.GameLogic.init(allocator, &reg, &map_data);
                    try sim.startSkirmishWithGenerals(p1_general, p2_general);
                    try uploadTerrainToGpu(allocator, &renderer, &cache, &map_data, &terrain_gpu);
                    minimap_tex_id = cache.buildMinimapTexture(&map_data);
                    cache.updateFogTexture(fog_tex_id, &sim.fog_grid);
                    if (map_data.start_positions[0]) |p1s| {
                        cam.snapTo(.{ .x = p1s.x, .y = p1s.y, .z = map_data.sampleHeight(p1s.x, p1s.y) });
                    }
                } else |_| {}
            } else |_| {}
        }

        const mm_x: f32 = 12.0;
        const mm_y: f32 = vh - hud_h + 8.0;
        const mm_sz: f32 = 116.0;
        const on_minimap = (mx >= mm_x and mx <= mm_x + mm_sz and my >= mm_y and my <= mm_y + mm_sz);

        // Tactical hotkeys for selected units/buildings
        if (win.key_x_pressed or win.key_k_pressed or win.key_t_pressed or win.key_r_pressed or win.key_delete_pressed or win.key_u_pressed) {
            const cmd_kind: logic.CommandKind = if (win.key_x_pressed)
                .stop
            else if (win.key_k_pressed)
                .hold_position
            else if (win.key_t_pressed)
                .scatter
            else if (win.key_r_pressed)
                .repair_or_retreat
            else if (win.key_delete_pressed)
                .sell_structure
            else
                .unload_garrison;
            for (sim.objects.items) |o| {
                if (o.alive and o.owner == 0 and o.selected) {
                    sim.pushCommand(.{ .slot = 0, .kind = cmd_kind, .unit_id = o.id });
                }
            }
        }

        // Quick production hotkeys (Q/E/Z/C train real INI faction units; Shift queues 5x!)
        const roster = logic.rosterForFaction(p1_general.baseFaction());
        const train_names = [4][]const u8{ roster.infantry_basic, roster.vehicle_light, roster.vehicle_mbt, roster.vehicle_heavy };
        const build_names = [4][]const u8{ roster.power, roster.supply, roster.barracks, roster.war_factory };

        if (win.key_q_pressed or win.key_e_pressed or win.key_z_pressed or win.key_c_pressed) {
            const slot_i: usize = if (win.key_q_pressed) 0 else if (win.key_e_pressed) 1 else if (win.key_z_pressed) 2 else 3;
            const reps: usize = if (win.key_shift) 5 else 1;
            const want_barracks = (slot_i == 0);
            for (sim.objects.items) |o| {
                if (!o.alive or o.owner != 0 or !o.template.is_structure) continue;
                const is_bk = std.mem.indexOf(u8, o.template.name, "Barracks") != null;
                const is_wf = std.mem.indexOf(u8, o.template.name, "WarFactory") != null or std.mem.indexOf(u8, o.template.name, "ArmsDealer") != null;
                if ((want_barracks and is_bk) or (!want_barracks and is_wf)) {
                    for (0..reps) |_| {
                        sim.pushCommand(.{ .slot = 0, .kind = .train_unit, .unit_id = o.id, .template_name = train_names[slot_i] });
                    }
                    break;
                }
            }
        }

        // 3 Authentic Generals Powers at cursor: [V] Spy Satellite, [N] Emergency Repair, [B] Superweapon Strike!
        if (win.key_v_pressed or win.key_n_pressed or win.key_b_pressed) {
            if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                const pkind: logic.CommandKind = if (win.key_v_pressed)
                    .spy_satellite
                else if (win.key_n_pressed)
                    .emergency_repair
                else
                    .generals_power;
                sim.pushCommand(.{ .slot = 0, .kind = pkind, .pos = .{ .x = gp.x, .y = gp.y } });
            }
        }

        // Interactive Pause Menu button clicks (Resume / Restart / Switch Map / Quit)
        if (show_pause_menu and win.mouse_left_clicked) {
            const pm_x = vw * 0.5 - 150.0;
            const pm_y = vh * 0.28;
            if (mx >= pm_x + 20 and mx <= pm_x + 280) {
                if (my >= pm_y + 54 and my <= pm_y + 92) {
                    show_pause_menu = false;
                    paused = false;
                } else if (my >= pm_y + 104 and my <= pm_y + 142) {
                    try sim.startSkirmishWithGenerals(p1_general, p2_general);
                    cache.updateFogTexture(fog_tex_id, &sim.fog_grid);
                    show_pause_menu = false;
                    paused = false;
                } else if (my >= pm_y + 154 and my <= pm_y + 192) {
                    win.key_f4_pressed = true;
                    show_pause_menu = false;
                    paused = false;
                } else if (my >= pm_y + 204 and my <= pm_y + 242) {
                    break;
                }
            }
        }

        // Clickable Bottom Control Bar buttons (Train 4 slots w/ HD Cameos + Build 4 slots w/ HD Cameos)
        const btn_y_row1 = vh - hud_h + 10.0;
        const btn_y_row2 = vh - hud_h + 68.0;
        const btn_w: f32 = 132.0;
        const btn_h: f32 = 52.0;
        const btn_base_x: f32 = 142.0;
        const btn_gap: f32 = 8.0;

        if ((win.mouse_left_clicked or win.mouse_right_clicked) and my >= vh - hud_h and !on_minimap) {
            for (0..4) |bi| {
                const bx = btn_base_x + @as(f32, @floatFromInt(bi)) * (btn_w + btn_gap);
                if (mx >= bx and mx <= bx + btn_w and my >= btn_y_row1 and my <= btn_y_row1 + btn_h) {
                    const want_bk = (bi == 0);
                    for (sim.objects.items) |o| {
                        if (!o.alive or o.owner != 0 or !o.template.is_structure) continue;
                        const is_bk = std.mem.indexOf(u8, o.template.name, "Barracks") != null;
                        const is_wf = std.mem.indexOf(u8, o.template.name, "WarFactory") != null or std.mem.indexOf(u8, o.template.name, "ArmsDealer") != null;
                        if ((want_bk and is_bk) or (!want_bk and is_wf)) {
                            if (win.mouse_right_clicked) {
                                sim.pushCommand(.{ .slot = 0, .kind = .cancel_train, .unit_id = o.id });
                            } else {
                                const reps: usize = if (win.key_shift) 5 else 1;
                                for (0..reps) |_| {
                                    sim.pushCommand(.{ .slot = 0, .kind = .train_unit, .unit_id = o.id, .template_name = train_names[bi] });
                                }
                            }
                            break;
                        }
                    }
                }
            }
            if (win.mouse_left_clicked) {
                for (0..4) |bi| {
                    const bx = btn_base_x + @as(f32, @floatFromInt(bi)) * (btn_w + btn_gap);
                    if (mx >= bx and mx <= bx + btn_w and my >= btn_y_row2 and my <= btn_y_row2 + btn_h) {
                        pending_build_slot = @intCast(bi);
                    }
                }
            }
        }

        // Left-click build placement on 3D terrain if pending_build_slot is active
        if (pending_build_slot) |bslot| {
            if (win.mouse_right_clicked) {
                pending_build_slot = null;
            } else if (win.mouse_left_clicked and my < vh - hud_h) {
                if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                    sim.pushCommand(.{
                        .slot = 0,
                        .kind = .build_structure,
                        .pos = .{ .x = gp.x, .y = gp.y },
                        .template_name = build_names[bslot],
                    });
                    if (!win.key_shift) pending_build_slot = null;
                }
            }
        }

        // Minimap click-jump or battlefield mouse selection/orders
        if (on_minimap and win.mouse_left_down) {
            const nx = (mx - mm_x) / mm_sz;
            const ny = 1.0 - (my - mm_y) / mm_sz;
            cam.focusOn(nx * map_data.worldWidth(), ny * map_data.worldHeight());
        } else if (my < vh - hud_h and pending_build_slot == null) {
            if (win.mouse_left_double_clicked) {
                if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                    var picked_tpl: ?*const sage.ini.registry.ThingTemplate = null;
                    var best_d2: f32 = 55.0 * 55.0;
                    for (sim.objects.items) |o| {
                        if (!o.alive or o.owner != 0) continue;
                        const d2 = (o.pos.x - gp.x) * (o.pos.x - gp.x) + (o.pos.y - gp.y) * (o.pos.y - gp.y);
                        if (d2 < best_d2) {
                            best_d2 = d2;
                            picked_tpl = o.template;
                        }
                    }
                    if (picked_tpl) |pt| {
                        for (sim.objects.items) |*o| {
                            if (o.alive and o.owner == 0 and o.template == pt) {
                                const cd2 = (o.pos.x - cam.target.x) * (o.pos.x - cam.target.x) + (o.pos.y - cam.target.y) * (o.pos.y - cam.target.y);
                                if (cd2 <= 900.0 * 900.0) o.selected = true;
                            }
                        }
                    }
                }
            } else if (win.mouse_left_clicked) {
                drag_selecting = true;
                drag_start_x = mx;
                drag_start_y = my;
            }
            if (drag_selecting and !win.mouse_left_down) {
                drag_selecting = false;
                const ddx = @abs(mx - drag_start_x);
                const ddy = @abs(my - drag_start_y);
                if (!win.key_shift) {
                    for (sim.objects.items) |*o| o.selected = false;
                }
                if (ddx < 8 and ddy < 8) {
                    if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                        var best_idx: ?usize = null;
                        var best_d2: f32 = 55.0 * 55.0;
                        for (sim.objects.items, 0..) |o, oi| {
                            if (!o.alive or o.owner != 0) continue;
                            const d2 = (o.pos.x - gp.x) * (o.pos.x - gp.x) + (o.pos.y - gp.y) * (o.pos.y - gp.y);
                            if (d2 < best_d2) {
                                best_d2 = d2;
                                best_idx = oi;
                            }
                        }
                        if (best_idx) |bi| {
                            sim.objects.items[bi].selected = true;
                            if (sim.objects.items[bi].template.voice_select.len > 0) {
                                audio_eng.playEvent(sim.objects.items[bi].template.voice_select, null, false);
                            }
                        }
                    }
                } else {
                    const p0 = cam.screenToGround(@min(drag_start_x, mx), @min(drag_start_y, my), vw, vh, cam.target.z);
                    const p1 = cam.screenToGround(@max(drag_start_x, mx), @max(drag_start_y, my), vw, vh, cam.target.z);
                    if (p0 != null and p1 != null) {
                        const min_x = @min(p0.?.x, p1.?.x);
                        const max_x = @max(p0.?.x, p1.?.x);
                        const min_y = @min(p0.?.y, p1.?.y);
                        const max_y = @max(p0.?.y, p1.?.y);
                        for (sim.objects.items) |*o| {
                            if (!o.alive or o.owner != 0 or o.template.is_structure) continue;
                            if (o.pos.x >= min_x and o.pos.x <= max_x and o.pos.y >= min_y and o.pos.y <= max_y) {
                                o.selected = true;
                            }
                        }
                    }
                }
            }

            // Right-click orders: Capture Tech Oil Derrick / Attack Enemy / Garrison Civilian Building / Move / Attack-Move / Patrol
            if (win.mouse_right_clicked) {
                if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                    var enemy_id: u32 = 0;
                    var garrison_bld_id: u32 = 0;
                    var capture_bld_id: u32 = 0;
                    var best_d2: f32 = 55.0 * 55.0;
                    for (sim.objects.items) |o| {
                        if (!o.alive) continue;
                        if (o.owner != 0 and o.cloaked) continue;
                        const d2 = (o.pos.x - gp.x) * (o.pos.x - gp.x) + (o.pos.y - gp.y) * (o.pos.y - gp.y);
                        if (d2 >= best_d2) continue;
                        if (logic.GameLogic.isCapturableTech(o.template) and o.owner != 0) {
                            best_d2 = d2;
                            capture_bld_id = o.id;
                            enemy_id = 0;
                            garrison_bld_id = 0;
                        } else if (o.owner < logic.MAX_PLAYERS and o.owner != 0) {
                            best_d2 = d2;
                            enemy_id = o.id;
                            garrison_bld_id = 0;
                            capture_bld_id = 0;
                        } else if ((o.template.is_garrisonable and (o.owner == logic.NEUTRAL_SLOT or o.owner == 0)) or
                            (o.owner == 0 and (std.mem.indexOf(u8, o.template.name, "Tunnel") != null or logic.GameLogic.isCombatTransport(o.template))))
                        {
                            best_d2 = d2;
                            garrison_bld_id = o.id;
                            enemy_id = 0;
                            capture_bld_id = 0;
                        }
                    }

                    // Spawn crisp 3D tactical order confirmation marker on terrain!
                    const mcol: [4]f32 = if (enemy_id != 0)
                        .{ 0.98, 0.25, 0.22, 0.95 }
                    else if (capture_bld_id != 0 or garrison_bld_id != 0)
                        .{ 0.25, 0.88, 1.0, 0.95 }
                    else
                        .{ 0.28, 0.98, 0.42, 0.92 };
                    order_markers[marker_cursor % order_markers.len] = .{
                        .active = true,
                        .pos = .{ .x = gp.x, .y = gp.y, .z = map_data.sampleHeight(gp.x, gp.y) },
                        .life = 0.0,
                        .max_life = 0.65,
                        .color = mcol,
                    };
                    marker_cursor += 1;

                    var k: usize = 0;
                    for (sim.objects.items) |o| {
                        if (!o.alive or o.owner != 0 or !o.selected) continue;
                        if (o.template.is_structure) {
                            sim.pushCommand(.{ .slot = 0, .kind = .set_rally, .unit_id = o.id, .pos = .{ .x = gp.x, .y = gp.y } });
                            continue;
                        }
                        if (capture_bld_id != 0 and o.template.is_infantry) {
                            sim.pushCommand(.{ .slot = 0, .kind = .capture_building, .unit_id = o.id, .target_id = capture_bld_id });
                        } else if (garrison_bld_id != 0) {
                            sim.pushCommand(.{ .slot = 0, .kind = .garrison_building, .unit_id = o.id, .target_id = garrison_bld_id });
                        } else {
                            const ord: logic.CommandKind = if (enemy_id != 0)
                                .attack_target
                            else if (win.key_j_pressed)
                                .patrol
                            else if (attack_move_mode or win.key_shift)
                                .attack_move
                            else
                                .move;
                            const col = @as(f32, @floatFromInt(k % 4)) - 1.5;
                            const row = @as(f32, @floatFromInt(k / 4)) - 1.0;
                            sim.pushCommand(.{
                                .slot = 0,
                                .kind = ord,
                                .unit_id = o.id,
                                .target_id = enemy_id,
                                .pos = .{ .x = gp.x + col * 24.0, .y = gp.y + row * 24.0 },
                            });
                        }
                        k += 1;
                    }
                    attack_move_mode = false;
                }
            }
        }

        // Fixed 30 Hz GameLogic tick (decoupled from render framerate, scaled by game_speed 1x-3x!)
        const frame_dt: f32 = 1.0 / 60.0;
        anim_time += frame_dt;
        if (toast_timer > 0.0) toast_timer = @max(0.0, toast_timer - frame_dt);
        if (!paused) {
            sim_accum += frame_dt * @as(f32, @floatFromInt(game_speed));
            while (sim_accum >= logic.LOGIC_DT) {
                // Feed recorded commands when playing back a .rep file in Observer Mode!
                if (loaded_replay) |lr| {
                    while (replay_cursor < lr.commands.len and lr.commands[replay_cursor].logic_frame == sim.logic_frame) : (replay_cursor += 1) {
                        if (lr.commands[replay_cursor].slot == 0) {
                            sim.pushCommand(lr.commands[replay_cursor]);
                        }
                    }
                    if (sim.logic_frame >= lr.header.total_frames) {
                        paused = true;
                        break;
                    }
                }
                sim.step();
                sim_accum -= logic.LOGIC_DT;
                // SuperHackers -saveatframe / -saveto automated regression replay export!
                if (!saved_auto_replay and save_at_frame > 0 and sim.logic_frame >= save_at_frame) {
                    saved_auto_replay = true;
                    const out_rep = save_to_path orelse "auto_save.rep";
                    sage.logic.replay.saveToFile(allocator, io, out_rep, .{
                        .map_path = map_arg,
                        .p1_general = p1_general,
                        .p2_general = p2_general,
                        .total_frames = sim.logic_frame,
                        .final_crc = sim.computeLogicCRC(),
                    }, sim.replay_log.items) catch {};
                }
                if (sim.logic_frame % 10 == 0) {
                    cache.updateFogTexture(fog_tex_id, &sim.fog_grid);
                }
                // Spawn 3D explosion fireballs & trigger spatial audio events
                for (sim.fx_events.items) |ev| {
                    if (ev.kind == .audio_event and ev.audio_name.len > 0) {
                        audio_eng.playEvent(ev.audio_name, ev.pos, false);
                    } else if (ev.kind == .explosion and ev.frames_left >= 9) {
                        spawnParticle(&particles, &particle_cursor, .{
                            .active = true,
                            .pos = .{ .x = ev.pos.x, .y = ev.pos.y, .z = ev.pos.z + 5.0 },
                            .vel = .{ .x = 0, .y = 0, .z = 26.0 },
                            .size = ev.radius * 0.45,
                            .grow = 24.0,
                            .life = 0,
                            .max_life = 0.65,
                            .color = .{ ev.color[0], ev.color[1], ev.color[2], 0.88 },
                        });
                    }
                }
                // Emit rising smoke plumes on damaged units/buildings (<50% HP) & dust trails behind moving vehicles!
                // SuperHackers PR fix: NEVER emit damage smoke/dust particles for cloaked or fogged enemy units!
                if (sim.logic_frame % 6 == 0) {
                    for (sim.objects.items) |o| {
                        if (!o.alive or o.owner >= logic.MAX_PLAYERS) continue;
                        if (o.owner != 0 and (o.cloaked or !sim.isVisibleToPlayer0(o.pos.x, o.pos.y))) continue;
                        if (o.hp < o.max_hp * 0.50) {
                            spawnParticle(&particles, &particle_cursor, .{
                                .active = true,
                                .pos = .{ .x = o.pos.x, .y = o.pos.y, .z = o.pos.z + 12.0 },
                                .vel = .{ .x = 3.5, .y = 2.0, .z = 16.0 },
                                .size = 4.5,
                                .grow = 9.0,
                                .life = 0,
                                .max_life = 1.15,
                                .color = .{ 0.16, 0.16, 0.18, 0.62 },
                            });
                        } else if (o.template.is_vehicle and !o.template.is_aircraft and o.path.count > 0 and o.path_idx < o.path.count) {
                            spawnParticle(&particles, &particle_cursor, .{
                                .active = true,
                                .pos = .{ .x = o.pos.x - @cos(o.yaw) * 10.0, .y = o.pos.y - @sin(o.yaw) * 10.0, .z = o.pos.z + 2.5 },
                                .vel = .{ .x = 0, .y = 0, .z = 4.5 },
                                .size = 3.2,
                                .grow = 6.5,
                                .life = 0,
                                .max_life = 0.55,
                                .color = .{ 0.68, 0.60, 0.46, 0.34 },
                            });
                        }
                    }
                }
            }
        }
        // Step 3D particles smoothly at render FPS
        for (&particles) |*pt| {
            if (!pt.active) continue;
            pt.life += frame_dt;
            if (pt.life >= pt.max_life) {
                pt.active = false;
                continue;
            }
            pt.pos = pt.pos.add(pt.vel.scale(frame_dt));
            pt.size += pt.grow * frame_dt;
        }
        for (&order_markers) |*om| {
            if (!om.active) continue;
            om.life += frame_dt;
            if (om.life >= om.max_life) om.active = false;
        }
        const interp_alpha = std.math.clamp(sim_accum / logic.LOGIC_DT, 0.0, 1.0);

        // Begin Metal 3D Frame (Pass 1: Real 2048x2048 Directional Sun Shadow Map -> Pass 2: Main 3D Color + 3x3 PCF Shadows!)
        if (gfx.metal3d_begin_frame(&renderer, win.ns_window, 0.55, 0.64, 0.74)) {
            const vp_mat = cam.viewProj(vw, vh);
            const vp_flat: [16]f32 = @bitCast(vp_mat.cols);
            const eye = cam.eyePosition();
            const sun_raw = map_data.lighting.direction.normalize();
            const sun_vec = (sage.math.Vec3{ .x = -sun_raw.x, .y = -sun_raw.y, .z = @abs(sun_raw.z) + 0.35 }).normalize();
            gfx.metal3d_set_frame_camera(
                &vp_flat,
                eye.x, eye.y, eye.z,
                sun_vec.x, sun_vec.y, sun_vec.z,
                @max(0.75, map_data.lighting.diffuse.x), @max(0.72, map_data.lighting.diffuse.y), @max(0.65, map_data.lighting.diffuse.z),
                @max(0.36, map_data.lighting.ambient.x), @max(0.36, map_data.lighting.ambient.y), @max(0.34, map_data.lighting.ambient.z),
            );

            // Pass 1: Real 2048x2048 Depth32Float Directional Sun Shadow Pass centered on the active battlefield
            const light_eye = cam.target.add(sun_vec.scale(950.0));
            const light_up = if (@abs(sun_vec.z) > 0.95) sage.math.Vec3{ .x = 0, .y = 1, .z = 0 } else sage.math.Vec3.unit_z;
            const light_vp = sage.math.Mat4.orthoMetal(-680.0, 680.0, -680.0, 680.0, 50.0, 2200.0)
                .mul(sage.math.Mat4.lookAt(light_eye, cam.target, light_up));
            const light_vp_flat: [16]f32 = @bitCast(light_vp.cols);
            gfx.metal3d_begin_shadow_pass(&renderer, &light_vp_flat);
            for (sim.objects.items) |o| {
                if (!o.alive and !o.is_rubble) continue;
                if (o.owner < logic.MAX_PLAYERS and o.owner != 0 and (o.cloaked or !sim.isVisibleToPlayer0(o.pos.x, o.pos.y))) continue;
                const draw_pos = o.prev_pos.lerp(o.pos, interp_alpha);
                const cdx = draw_pos.x - cam.target.x;
                const cdy = draw_pos.y - cam.target.y;
                if (cdx * cdx + cdy * cdy > 760.0 * 760.0) continue;
                const model_name = if (o.is_rubble and o.template.rubble_model.len > 0)
                    o.template.rubble_model
                else if (o.hp < o.max_hp * 0.50 and o.template.damaged_model.len > 0)
                    o.template.damaged_model
                else
                    o.template.primary_model;
                if (model_name.len == 0) continue;
                const gm = cache.getModel(model_name) orelse cache.getModel(o.template.primary_model) orelse continue;
                const build_scale: f32 = if (o.is_gla_hole)
                    0.30
                else if (o.under_construction)
                    (0.35 + 0.65 * o.build_progress)
                else
                    1.0;
                cache.drawModelShadow(gm, draw_pos, o.yaw, o.turret_yaw - o.yaw, build_scale, anim_time);
            }
            gfx.metal3d_end_shadow_pass(&renderer, 0.55, 0.64, 0.74);

            gfx.metal3d_set_frame_fog(fog_tex_id, map_data.worldWidth(), map_data.worldHeight(), sim.fog_enabled, anim_time);

            // 1. Render Real 3D Heightmap Terrain with real .dds/.tga texture batches + live GPU Fog/Shroud + 3x3 PCF Shadows!
            for (terrain_gpu.items) |tb| {
                gfx.metal3d_draw_mesh(&renderer, tb.mesh_id, tb.tex_id, &identity_mat, true, 1, 1, 1, 0, 0, 0, 0, 0, 1.0);
            }

            // 1b. Render Blast Scorch Craters on Terrain
            for (sim.scorches.items) |sc| {
                push3DDisc(sc.pos, sc.radius, .{ 0.05, 0.04, 0.03, 0.48 });
            }

            // 2. Render Real 3D Animated Water Polygons from PolygonTriggers
            const wave = 0.04 * @sin(anim_time * 2.2);
            for (map_data.water_polygons) |wp| {
                if (wp.points.len < 3) continue;
                const p0 = wp.points[0];
                var wi: usize = 1;
                while (wi + 1 < wp.points.len) : (wi += 1) {
                    const p1 = wp.points[wi];
                    const p2 = wp.points[wi + 1];
                    gfx.metal3d_push_fx3d_tri(
                        p0.x, p0.y, p0.z + 0.5,
                        p1.x, p1.y, p1.z + 0.5,
                        p2.x, p2.y, p2.z + 0.5,
                        0.12 + wave, 0.42 + wave, 0.58 + wave, 0.72,
                    );
                }
            }

            // 3. Render Real 3D .W3D Models (with Damaged/Rubble states, Stealth Translucent Cloaking, Real Sun Shadows, Turrets, Rotors & Recoil!)
            for (sim.objects.items) |o| {
                if (!o.alive and !o.is_rubble) continue;
                // Hide fogged or cloaked enemy units when Fog of War / Stealth is active
                if (o.owner < logic.MAX_PLAYERS and o.owner != 0 and (o.cloaked or !sim.isVisibleToPlayer0(o.pos.x, o.pos.y))) continue;

                const draw_pos = o.prev_pos.lerp(o.pos, interp_alpha);
                const cdx = draw_pos.x - cam.target.x;
                const cdy = draw_pos.y - cam.target.y;
                if (cdx * cdx + cdy * cdy > 1650.0 * 1650.0) continue;

                const model_name = if (o.is_rubble and o.template.rubble_model.len > 0)
                    o.template.rubble_model
                else if (o.hp < o.max_hp * 0.50 and o.template.damaged_model.len > 0)
                    o.template.damaged_model
                else
                    o.template.primary_model;
                if (model_name.len == 0) continue;

                const gm = cache.getModel(model_name) orelse cache.getModel(o.template.primary_model) orelse continue;
                const hc: [3]f32 = if (o.owner < logic.MAX_PLAYERS)
                    sim.players[o.owner].faction.houseColor(o.owner)
                else
                    .{ 0.85, 0.85, 0.85 };

                // SuperHackers PR #3800 / #3790: frame-rate-independent flash blend strictly from LogicFrame!
                const flash_blend: f32 = if (sim.logic_frame < o.flash_end_frame) 0.55 else 0.0;
                const build_scale: f32 = if (o.is_gla_hole)
                    0.30
                else if (o.under_construction)
                    (0.35 + 0.65 * o.build_progress)
                else
                    1.0;
                const recoil = @as(f32, @floatFromInt(o.recoil_frames)) / 5.0;

                // Soft grounded contact shadow disc underneath every 3D unit & structure
                const ground_pos = sage.math.Vec3{ .x = draw_pos.x, .y = draw_pos.y, .z = map_data.sampleHeight(draw_pos.x, draw_pos.y) };
                if (!o.cloaked) {
                    push3DDisc(ground_pos, @max(8.0, gm.radius * 0.92 * build_scale), .{ 0.02, 0.02, 0.03, 0.30 });
                }
                if (o.owner == logic.NEUTRAL_SLOT and logic.GameLogic.isCapturableTech(o.template)) {
                    push3DRing(ground_pos, @max(18.0, gm.radius * 1.15), 2.2, .{ 0.98, 0.80, 0.22, 0.72 });
                }

                const alpha_mult: f32 = if (o.cloaked) 0.42 else 1.0;
                cache.drawModel(
                    gm,
                    draw_pos,
                    o.yaw,
                    o.turret_yaw - o.yaw,
                    build_scale,
                    hc,
                    o.flash_rgb,
                    flash_blend,
                    anim_time,
                    recoil,
                    alpha_mult,
                );

                if (o.alive) {
                    if (o.selected) {
                        push3DRing(ground_pos, @max(12.0, gm.radius * 1.15), 2.2, .{ 0.25, 1.0, 0.35, 0.92 });
                        // 3D Waypoint order path lines for moving units, or Golden Rally Line for selected production buildings!
                        if (o.template.is_structure) {
                            const rz = map_data.sampleHeight(o.rally_pos.x, o.rally_pos.y) + 2.0;
                            const rp = sage.math.Vec3{ .x = o.rally_pos.x, .y = o.rally_pos.y, .z = rz };
                            push3DBeam(.{ .x = draw_pos.x, .y = draw_pos.y, .z = draw_pos.z + 4.0 }, rp, 1.4, .{ 0.98, 0.84, 0.24, 0.85 });
                            push3DRing(rp, 8.0, 2.0, .{ 0.98, 0.84, 0.24, 0.92 });
                        } else if (o.path.count > 0 and o.path_idx < o.path.count) {
                            var prev = sage.math.Vec3{ .x = draw_pos.x, .y = draw_pos.y, .z = draw_pos.z + 2.5 };
                            const line_col: [4]f32 = if (o.order == .attack_move)
                                .{ 1.0, 0.36, 0.24, 0.78 }
                            else if (o.order == .patrol)
                                .{ 0.24, 0.86, 1.0, 0.78 }
                            else
                                .{ 0.30, 0.95, 0.45, 0.72 };
                            var pi = o.path_idx;
                            while (pi < o.path.count) : (pi += 1) {
                                const wp = o.path.points[pi];
                                const cur = sage.math.Vec3{ .x = wp.x, .y = wp.y, .z = map_data.sampleHeight(wp.x, wp.y) + 2.5 };
                                push3DBeam(prev, cur, 1.1, line_col);
                                prev = cur;
                            }
                            push3DRing(prev, 6.0, 1.6, line_col);
                        }
                    }
                    if (o.owner < logic.MAX_PLAYERS and (o.selected or o.hp < o.max_hp or o.veterancy > 0 or o.garrison_count > 0)) {
                        push3DHealthBar(draw_pos, @max(10.0, gm.radius * 0.85), o.hp / @max(1.0, o.max_hp), o.veterancy, o.garrison_count);
                    }
                }
            }

            // 4. Render Real 3D .W3D Building Placement Ghost (Green = Valid, Red = Blocked!)
            if (pending_build_slot) |bslot| {
                if (my < vh - hud_h) {
                    if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                        const gz = map_data.sampleHeight(gp.x, gp.y);
                        const gpos = sage.math.Vec3{ .x = gp.x, .y = gp.y, .z = gz };
                        const btpl = reg.getObject(build_names[bslot]);
                        const rad: f32 = if (btpl) |bt| @max(14.0, bt.geometry_major_radius) else 24.0;
                        const valid = sim.canPlaceBuilding(gp.x, gp.y, rad);
                        const ring_col: [4]f32 = if (valid) .{ 0.25, 0.98, 0.42, 0.92 } else .{ 0.98, 0.24, 0.22, 0.92 };
                        push3DRing(gpos, rad * 1.15, 3.0, ring_col);
                        if (btpl) |bt| {
                            if (cache.getModel(bt.primary_model)) |bgm| {
                                cache.drawModel(
                                    bgm,
                                    gpos,
                                    0,
                                    0,
                                    1.0,
                                    if (valid) .{ 0.25, 0.95, 0.45 } else .{ 0.98, 0.25, 0.22 },
                                    if (valid) .{ 0.20, 0.95, 0.40 } else .{ 0.98, 0.18, 0.18 },
                                    0.45,
                                    anim_time,
                                    0,
                                    0.62,
                                );
                            }
                        }
                    }
                }
            }

            // 4b. Render 3D Salvage Crates, Projectiles, Lasers, Repair Beams, Spy Scans, Superweapons & 3D Particles!
            for (sim.crates.items) |cr| {
                if (!cr.alive) continue;
                push3DRing(cr.pos, 9.0 + 1.5 * @sin(anim_time * 5.0), 2.4, .{ 1.0, 0.85, 0.20, 0.95 });
                push3DBillboard(.{ .x = cr.pos.x, .y = cr.pos.y, .z = cr.pos.z + 5.0 }, 4.5, .{ 0.96, 0.78, 0.18, 0.95 });
            }
            for (sim.projectiles.items) |p| {
                const tail = p.pos.sub(p.vel.scale(0.03));
                push3DBeam(tail, p.pos, 1.8, p.color);
            }
            for (sim.fx_events.items) |ev| {
                switch (ev.kind) {
                    .laser, .repair_beam => push3DBeam(ev.pos, ev.pos2, 1.8, ev.color),
                    .spy_scan => push3DRing(ev.pos, ev.radius * (0.25 + 0.75 * @abs(@sin(anim_time * 2.5))), 5.0, ev.color),
                    .explosion => push3DRing(ev.pos, ev.radius * (1.2 - @as(f32, @floatFromInt(ev.frames_left)) * 0.05), 4.5, ev.color),
                    .superweapon => {
                        push3DBeam(ev.pos, ev.pos2, 14.0, ev.color);
                        push3DRing(ev.pos, ev.radius, 8.0, ev.color);
                    },
                    else => {},
                }
            }
            for (particles) |pt| {
                if (!pt.active) continue;
                const alpha = pt.color[3] * (1.0 - pt.life / pt.max_life);
                push3DBillboard(pt.pos, pt.size * 0.5, .{ pt.color[0], pt.color[1], pt.color[2], alpha });
            }
            for (order_markers) |om| {
                if (!om.active) continue;
                const t = om.life / om.max_life;
                const alpha = om.color[3] * (1.0 - t);
                push3DRing(om.pos, 6.0 + t * 22.0, 2.2, .{ om.color[0], om.color[1], om.color[2], alpha });
            }

            // 5. Render Authentic Generals Top Bar + Bottom Control Bar (w/ Real HD Cameos & Shaded Radar Minimap!)
            gfx.metal3d_push_hud_rect(0, 0, vw, 30, 0.05, 0.07, 0.10, 0.88);
            var top_buf: [240]u8 = undefined;
            const p0 = sim.players[0];
            const top_str = std.fmt.bufPrint(&top_buf, "{s}  |  CASH ${d}  |  PWR {d}/{d}  |  RANK {d}  |  KILLS {d}  |  {d}X  |  FOG:{s}  |  [?] HELP", .{
                p0.general.displayName(),
                p0.cash,
                p0.power_produced,
                p0.power_consumed,
                p0.generals_rank,
                p0.kills,
                game_speed,
                if (sim.fog_enabled) "ON" else "OFF",
            }) catch "GENERALS ZERO HOUR";
            drawHudText(14, 9, 1.9, top_str, 0.96, 0.84, 0.38, 1.0);
            if (toast_timer > 0.0 and toast_len > 0) {
                const tw = @max(220.0, @as(f32, @floatFromInt(toast_len)) * 11.5 + 32.0);
                gfx.metal3d_push_hud_rect(vw * 0.5 - tw * 0.5, 40, tw, 34, 0.06, 0.09, 0.13, 0.92);
                gfx.metal3d_push_hud_rect(vw * 0.5 - tw * 0.5, 40, tw, 2, 0.30, 0.90, 0.50, 0.95);
                drawHudText(vw * 0.5 - tw * 0.5 + 16, 50, 1.8, toast_buf[0..toast_len], 0.96, 0.94, 0.72, 1.0);
            }
            // SuperHackers Observer HUD when playing back a .rep file (--replay)
            if (loaded_replay) |lr| {
                const p1_obs = sim.players[1];
                gfx.metal3d_push_hud_rect(14, 38, 490, 58, 0.05, 0.07, 0.10, 0.90);
                gfx.metal3d_push_hud_rect(14, 38, 490, 2, 0.30, 0.78, 1.0, 0.95);
                var ob0: [120]u8 = undefined;
                var ob1: [120]u8 = undefined;
                const o0 = std.fmt.bufPrint(&ob0, "OBS P1 {s}: ${d}  K:{d}  L:{d}  FRAME {d}/{d} ({d}X)", .{ p0.general.displayName(), p0.cash, p0.kills, p0.losses, sim.logic_frame, lr.header.total_frames, game_speed }) catch "";
                const o1 = std.fmt.bufPrint(&ob1, "OBS P2 {s}: ${d}  K:{d}  L:{d}", .{ p1_obs.general.displayName(), p1_obs.cash, p1_obs.kills, p1_obs.losses }) catch "";
                drawHudText(24, 46, 1.4, o0, 0.42, 0.78, 1.0, 1.0);
                drawHudText(24, 68, 1.4, o1, 0.98, 0.46, 0.42, 1.0);
            }
            // SuperHackers-Style Engine Telemetry / Performance Profiler Overlay ([F7])
            if (show_profiler) {
                const px = vw - 350.0;
                gfx.metal3d_push_hud_rect(px, 38, 336, 114, 0.04, 0.06, 0.09, 0.90);
                gfx.metal3d_push_hud_rect(px, 38, 336, 2, 0.25, 0.92, 0.55, 0.95);
                var pf0: [96]u8 = undefined;
                var pf1: [96]u8 = undefined;
                var pf2: [96]u8 = undefined;
                var pf3: [96]u8 = undefined;
                const s0 = std.fmt.bufPrint(&pf0, "ENGINE: METAL 3D 2048PCF  {s}", .{if (sim.patch_104p_enabled) "PATCH 1.04P" else "RETAIL 1.04"}) catch "";
                const s1 = std.fmt.bufPrint(&pf1, "SIM: FR {d}  OBJS {d}  PROJ {d}", .{ sim.logic_frame, sim.objects.items.len, sim.projectiles.items.len }) catch "";
                const s2 = std.fmt.bufPrint(&pf2, "GPU: MODELS {d}  TEX {d}  PLAN {s}", .{ cache.models_loaded, cache.textures_loaded, p0.battle_plan.displayName() }) catch "";
                const s3 = std.fmt.bufPrint(&pf3, "CRC: 0x{x:0>16}", .{sim.computeLogicCRC()}) catch "";
                drawHudText(px + 12, 48, 1.35, s0, 0.38, 0.95, 0.62, 1.0);
                drawHudText(px + 12, 70, 1.35, s1, 0.88, 0.92, 0.98, 1.0);
                drawHudText(px + 12, 92, 1.35, s2, 0.86, 0.88, 0.72, 1.0);
                drawHudText(px + 12, 114, 1.35, s3, 0.65, 0.84, 0.96, 1.0);
            }

            // Bottom Control Bar backing
            gfx.metal3d_push_hud_rect(0, vh - hud_h, vw, hud_h, 0.06, 0.08, 0.11, 0.92);
            gfx.metal3d_push_hud_rect(0, vh - hud_h, vw, 2, 0.86, 0.68, 0.24, 0.95);

            // Live Shaded-Relief Radar Minimap Texture + Live Fog/Shroud Overlay!
            if (minimap_tex_id != 0) {
                gfx.metal3d_draw_hud_textured(&renderer, minimap_tex_id, mm_x, mm_y, mm_sz, mm_sz, 0, 0, 1, 1, 1, 1, 1, 1);
                if (sim.fog_enabled and fog_tex_id != 0) {
                    // Overlay live shroud alpha mask (v flipped so north=top matches minimap)
                    gfx.metal3d_draw_hud_textured(&renderer, fog_tex_id, mm_x, mm_y, mm_sz, mm_sz, 0, 1, 1, 0, 0.02, 0.03, 0.05, 1.0);
                }
            } else {
                gfx.metal3d_push_hud_rect(mm_x, mm_y, mm_sz, mm_sz, 0.13, 0.14, 0.11, 0.96);
            }
            const inv_mw = mm_sz / @max(1.0, map_data.worldWidth());
            const inv_mh = mm_sz / @max(1.0, map_data.worldHeight());
            for (sim.objects.items) |o| {
                if (!o.alive or o.owner >= logic.MAX_PLAYERS) continue;
                if (o.owner != 0 and (o.cloaked or !sim.isVisibleToPlayer0(o.pos.x, o.pos.y))) continue;
                const dot_x = mm_x + o.pos.x * inv_mw;
                const dot_y = mm_y + (mm_sz - o.pos.y * inv_mh);
                const hc = sim.players[o.owner].faction.houseColor(o.owner);
                const sz: f32 = if (o.template.is_structure) 4.2 else 2.6;
                gfx.metal3d_push_hud_rect(dot_x - sz * 0.5, dot_y - sz * 0.5, sz, sz, hc[0], hc[1], hc[2], 1.0);
            }
            for (sim.crates.items) |cr| {
                if (!cr.alive) continue;
                gfx.metal3d_push_hud_rect(mm_x + cr.pos.x * inv_mw - 1.5, mm_y + (mm_sz - cr.pos.y * inv_mh) - 1.5, 3, 3, 1.0, 0.88, 0.20, 1.0);
            }
            const cam_mx = mm_x + cam.target.x * inv_mw;
            const cam_my = mm_y + (mm_sz - cam.target.y * inv_mh);
            gfx.metal3d_push_hud_rect(cam_mx - 9, cam_my - 6, 18, 1.5, 1, 1, 1, 0.92);
            gfx.metal3d_push_hud_rect(cam_mx - 9, cam_my + 5, 18, 1.5, 1, 1, 1, 0.92);
            gfx.metal3d_push_hud_rect(cam_mx - 9, cam_my - 6, 1.5, 12, 1, 1, 1, 0.92);
            gfx.metal3d_push_hud_rect(cam_mx + 8, cam_my - 6, 1.5, 12, 1, 1, 1, 0.92);

            // Interactive Command Grid with REAL HD Zero Hour MappedImage Cameo Icons!
            const train_labels = [4][]const u8{ "[Q] INF", "[E] LGT", "[Z] MBT", "[C] HVY" };
            const build_labels = [4][]const u8{ "POWER", "SUPPLY", "BARRACKS", "FACTORY" };
            for (0..4) |bi| {
                const bx = btn_base_x + @as(f32, @floatFromInt(bi)) * (btn_w + btn_gap);
                gfx.metal3d_push_hud_rect(bx, btn_y_row1, btn_w, btn_h, 0.12, 0.17, 0.24, 0.95);
                if (reg.getObject(train_names[bi])) |tt| {
                    if (cache.getCameo(tt.button_image)) |cm| {
                        gfx.metal3d_draw_hud_textured(&renderer, cm.tex_id, bx + 3, btn_y_row1 + 3, 46, 46, cm.u0, cm.v0, cm.u1, cm.v1, 1, 1, 1, 1);
                    }
                    var cbuf: [24]u8 = undefined;
                    const cost_s = std.fmt.bufPrint(&cbuf, "${d}", .{if (tt.build_cost > 0) tt.build_cost else 600}) catch "$600";
                    drawHudText(bx + 54, btn_y_row1 + 28, 1.5, cost_s, 0.96, 0.84, 0.36, 1.0);
                }
                gfx.metal3d_push_hud_rect(bx, btn_y_row1, btn_w, 2, 0.45, 0.72, 0.96, 0.95);
                drawHudText(bx + 54, btn_y_row1 + 8, 1.5, train_labels[bi], 0.94, 0.97, 1.0, 1.0);

                const is_placing = (pending_build_slot != null and pending_build_slot.? == bi);
                gfx.metal3d_push_hud_rect(bx, btn_y_row2, btn_w, btn_h, if (is_placing) 0.34 else 0.14, if (is_placing) 0.28 else 0.15, 0.13, 0.95);
                if (reg.getObject(build_names[bi])) |bt| {
                    if (cache.getCameo(bt.button_image)) |cm| {
                        gfx.metal3d_draw_hud_textured(&renderer, cm.tex_id, bx + 3, btn_y_row2 + 3, 46, 46, cm.u0, cm.v0, cm.u1, cm.v1, 1, 1, 1, 1);
                    }
                    var bcbuf: [24]u8 = undefined;
                    const bcost = std.fmt.bufPrint(&bcbuf, "${d}", .{if (bt.build_cost > 0) bt.build_cost else 800}) catch "$800";
                    drawHudText(bx + 54, btn_y_row2 + 28, 1.5, bcost, 0.96, 0.84, 0.36, 1.0);
                }
                gfx.metal3d_push_hud_rect(bx, btn_y_row2, btn_w, 2, 0.92, 0.72, 0.26, 0.95);
                drawHudText(bx + 54, btn_y_row2 + 8, 1.4, build_labels[bi], 0.96, 0.88, 0.62, 1.0);
            }

            // Right-side Selected Unit / Building Inspector w/ Real HD SelectPortrait & Localized generals.str Name!
            const insp_x = btn_base_x + 4.0 * (btn_w + btn_gap) + 12.0;
            if (vw > insp_x + 240.0) {
                gfx.metal3d_push_hud_rect(insp_x, btn_y_row1, vw - insp_x - 12.0, hud_h - 18.0, 0.09, 0.11, 0.15, 0.94);
                var first_sel: ?*const logic.Object = null;
                var sel_count: usize = 0;
                for (sim.objects.items) |*o| {
                    if (o.alive and o.owner == 0 and o.selected) {
                        if (first_sel == null) first_sel = o;
                        sel_count += 1;
                    }
                }
                if (first_sel) |so| {
                    var tx_off: f32 = 12.0;
                    if (cache.getCameo(so.template.select_portrait) orelse cache.getCameo(so.template.button_image)) |pm| {
                        gfx.metal3d_draw_hud_textured(&renderer, pm.tex_id, insp_x + 8, btn_y_row1 + 8, 72, 72, pm.u0, pm.v0, pm.u1, pm.v1, 1, 1, 1, 1);
                        tx_off = 90.0;
                    }
                    const disp = if (so.template.display_name.len > 0) reg.localizedName(so.template.display_name) else so.template.name;
                    var ibuf: [128]u8 = undefined;
                    const title_line = std.fmt.bufPrint(&ibuf, "{s} (x{d})", .{ disp, sel_count }) catch disp;
                    drawHudText(insp_x + tx_off, btn_y_row1 + 10, 1.7, title_line, 0.98, 0.86, 0.42, 1.0);
                    var hbuf: [128]u8 = undefined;
                    const stat_line = std.fmt.bufPrint(&hbuf, "HP {d:.0}/{d:.0}  VET:{d}  SALV:{d}  WPN:{s}", .{
                        so.hp, so.max_hp, so.veterancy, so.salvage_level, if (so.template.weapon_primary.len > 0) so.template.weapon_primary else "NONE",
                    }) catch "READY";
                    drawHudText(insp_x + tx_off, btn_y_row1 + 36, 1.4, stat_line, 0.80, 0.90, 0.96, 0.95);
                    if (so.train_queue_len > 0 and so.train_frames_total > 0) {
                        const prog = 1.0 - (@as(f32, @floatFromInt(so.train_frames_left)) / @as(f32, @floatFromInt(so.train_frames_total)));
                        gfx.metal3d_push_hud_rect(insp_x + tx_off, btn_y_row1 + 64, 210, 12, 0.05, 0.06, 0.08, 0.95);
                        gfx.metal3d_push_hud_rect(insp_x + tx_off, btn_y_row1 + 64, 210 * prog, 12, 0.25, 0.88, 0.42, 1.0);
                        var qbuf: [32]u8 = undefined;
                        const qstr = std.fmt.bufPrint(&qbuf, "QUEUE x{d}", .{so.train_queue_len}) catch "QUEUE";
                        drawHudText(insp_x + tx_off + 218, btn_y_row1 + 64, 1.4, qstr, 0.95, 0.88, 0.45, 1.0);
                    } else {
                        drawHudText(insp_x + tx_off, btn_y_row1 + 66, 1.4, "[R] REPAIR/RETREAT  [DEL] SELL  [K] HOLD  [T] SCATTER  [U] UNLOAD", 0.65, 0.75, 0.84, 0.90);
                    }
                } else {
                    drawHudText(insp_x + 12, btn_y_row1 + 12, 1.5, "F1/F2/F3:CYCLE 12 GENERALS  F4:MAP  Y:DOZER  O:SAVE REPLAY", 0.82, 0.88, 0.94, 0.95);
                    drawHudText(insp_x + 12, btn_y_row1 + 38, 1.4, "WASD/EDGE:PAN  SCROLL:ZOOM  MMB:ORBIT  SPACE:ALERT  F:FOG", 0.68, 0.76, 0.84, 0.90);
                    var cbuf: [140]u8 = undefined;
                    const spy_s = p0.spy_cooldown_frames / logic.LOGIC_HZ;
                    const rep_s = p0.repair_cooldown_frames / logic.LOGIC_HZ;
                    const sup_s = p0.power_cooldown_frames / logic.LOGIC_HZ;
                    const pstr = std.fmt.bufPrint(&cbuf, "POWERS: [V] SPY({d}S)  [N] REPAIR({d}S)  [B] STRIKE({d}S)", .{ spy_s, rep_s, sup_s }) catch "POWERS READY";
                    drawHudText(insp_x + 12, btn_y_row1 + 68, 1.45, pstr, if (sup_s == 0) 0.35 else 0.90, if (sup_s == 0) 0.96 else 0.72, 0.38, 1.0);
                }
            }

            // Overlays: Tactical Help [?], Intel Scoreboard [I], Pause [P], Victory/Defeat
            if (show_help) {
                gfx.metal3d_push_hud_rect(vw * 0.5 - 320, vh * 0.18, 640, 310, 0.05, 0.07, 0.10, 0.94);
                gfx.metal3d_push_hud_rect(vw * 0.5 - 320, vh * 0.18, 640, 3, 0.88, 0.70, 0.25, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 18, 2.2, "TACTICAL CONTROLS (? TO CLOSE)", 0.98, 0.84, 0.35, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 56, 1.6, "CAMERA:  WASD/ARROWS/EDGE PAN  |  SCROLL ZOOM  |  MMB ORBIT  |  H HQ  |  SPACE ALERT", 0.88, 0.92, 0.96, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 90, 1.6, "SELECT:  LMB / DRAG BOX / DOUBLE-CLICK TYPE / TAB ARMY / CTRL+1-9 GROUPS", 0.88, 0.92, 0.96, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 124, 1.6, "ORDERS:  RMB MOVE/ATK/GARRISON  |  G ATK-MOVE  |  J PATROL  |  K HOLD  |  T SCATTER", 0.88, 0.92, 0.96, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 158, 1.6, "BASE:    Q/E/Z/C TRAIN (SHIFT=5X, RMB=CANCEL)  |  R REPAIR/RETREAT  |  DEL SELL", 0.88, 0.92, 0.96, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 192, 1.6, "POWERS:  V SPY SAT  |  N REPAIR  |  B SUPERWEAPON  |  U UNLOAD  |  F FOG  |  M MUTE", 0.88, 0.92, 0.96, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 226, 1.6, "MATCH:   F1-F3 12 GENERALS | F4 MAP | F5 BATTLE PLAN | F6 HERO | F7 PROFILER", 0.88, 0.92, 0.96, 1.0);
                drawHudText(vw * 0.5 - 296, vh * 0.18 + 264, 1.6, "EXTRA:   Y IDLE DOZER | O SAVE .REP | I INTEL | L SPEED | P PAUSE | ESC MENU", 0.72, 0.84, 0.94, 1.0);
            } else if (show_intel) {
                gfx.metal3d_push_hud_rect(vw * 0.5 - 270, vh * 0.22, 540, 210, 0.05, 0.07, 0.10, 0.94);
                gfx.metal3d_push_hud_rect(vw * 0.5 - 270, vh * 0.22, 540, 3, 0.35, 0.78, 0.98, 1.0);
                drawHudText(vw * 0.5 - 246, vh * 0.22 + 18, 2.2, "BATTLEFIELD INTEL (I TO CLOSE)", 0.96, 0.84, 0.38, 1.0);
                var s0buf: [128]u8 = undefined;
                var s1buf: [128]u8 = undefined;
                const l0 = std.fmt.bufPrint(&s0buf, "YOU ({s}):  CASH ${d}  KILLS {d}  LOSSES {d}  RANK {d}", .{ p0.general.displayName(), p0.cash, p0.kills, p0.losses, p0.generals_rank }) catch "";
                const p1 = sim.players[1];
                const l1 = std.fmt.bufPrint(&s1buf, "AI  ({s}):  CASH ${d}  KILLS {d}  LOSSES {d}  RANK {d}", .{ p1.general.displayName(), p1.cash, p1.kills, p1.losses, p1.generals_rank }) catch "";
                drawHudText(vw * 0.5 - 246, vh * 0.22 + 64, 1.7, l0, 0.45, 0.78, 1.0, 1.0);
                drawHudText(vw * 0.5 - 246, vh * 0.22 + 102, 1.7, l1, 0.98, 0.45, 0.42, 1.0);
                var cbuf: [128]u8 = undefined;
                const crc_l = std.fmt.bufPrint(&cbuf, "FRAME {d}  |  REPLAY CMDS {d}  |  CRC 0x{x:0>16}", .{ sim.logic_frame, sim.replay_log.items.len, sim.computeLogicCRC() }) catch "";
                drawHudText(vw * 0.5 - 246, vh * 0.22 + 150, 1.5, crc_l, 0.74, 0.86, 0.78, 1.0);
            }

            if (show_pause_menu) {
                const pm_x = vw * 0.5 - 150.0;
                const pm_y = vh * 0.28;
                gfx.metal3d_push_hud_rect(pm_x, pm_y, 300, 264, 0.05, 0.07, 0.10, 0.95);
                gfx.metal3d_push_hud_rect(pm_x, pm_y, 300, 3, 0.88, 0.70, 0.25, 1.0);
                drawHudText(pm_x + 68, pm_y + 18, 2.2, "COMMAND MENU", 0.98, 0.84, 0.35, 1.0);
                const mlabels = [4][]const u8{ "RESUME BATTLE", "RESTART MATCH", "NEXT OFFICIAL MAP", "EXIT TO MACOS" };
                for (0..4) |mi| {
                    const by = pm_y + 54.0 + @as(f32, @floatFromInt(mi)) * 50.0;
                    const hov = (mx >= pm_x + 20 and mx <= pm_x + 280 and my >= by and my <= by + 38);
                    gfx.metal3d_push_hud_rect(pm_x + 20, by, 260, 38, if (hov) 0.22 else 0.12, if (hov) 0.28 else 0.16, if (hov) 0.36 else 0.22, 0.96);
                    drawHudText(pm_x + 48, by + 12, 1.8, mlabels[mi], 0.95, 0.96, 1.0, 1.0);
                }
            } else if (paused) {
                gfx.metal3d_push_hud_rect(vw * 0.5 - 140, 56, 280, 42, 0.06, 0.08, 0.11, 0.92);
                drawHudText(vw * 0.5 - 98, 69, 2.2, "PAUSED (P)", 0.98, 0.84, 0.35, 1.0);
            }

            if (sim.winner_team) |wt| {
                const msg = if (wt == 0) "VICTORY - ENEMY FORCES DEFEATED" else "DEFEAT - COMMAND CENTER LOST";
                drawHudText(vw * 0.5 - 240, vh * 0.42, 3.0, msg, 1.0, 0.86, 0.30, 1.0);
            }

            // Selection box overlay
            if (drag_selecting) {
                const bx = @min(drag_start_x, mx);
                const by = @min(drag_start_y, my);
                const bw = @abs(mx - drag_start_x);
                const bh = @abs(my - drag_start_y);
                gfx.metal3d_push_hud_rect(bx, by, bw, bh, 0.25, 0.95, 0.45, 0.16);
                gfx.metal3d_push_hud_rect(bx, by, bw, 1.5, 0.30, 1.0, 0.50, 0.9);
                gfx.metal3d_push_hud_rect(bx, by + bh, bw, 1.5, 0.30, 1.0, 0.50, 0.9);
            }

            gfx.metal3d_end_frame(&renderer);
        }

        rendered_frames += 1;
        if (smoke_frames > 0 and rendered_frames >= smoke_frames) {
            try out.print(
                \\SMOKE_TEST_PASSED frames={d} logic_frame={d} gpu_models={d} gpu_textures={d} radar_tex={d} crc=0x{x:0>16}
                \\
            , .{
                rendered_frames,
                sim.logic_frame,
                cache.models_loaded,
                cache.textures_loaded,
                minimap_tex_id,
                sim.computeLogicCRC(),
            });
            try out.flush();
            break;
        }
    }

    macos_window_destroy(&win);
}
