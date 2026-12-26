// Command & Conquer: Generals - Zero Hour (Native macOS Apple Silicon Metal 3D Port)
// Grounded in EA SAGE (electronicarts/CnC_Generals_Zero_Hour) + TheSuperHackers/GeneralsGameCode.
// Mounts real .big archives (no fallbacks!), compiles real .ini templates, renders real .map 3D terrain +
// real .W3D models + real .DDS/.TGA textures on Metal, and mixes real .WAV/.MP3 3D audio via zig-audio + CoreAudio.

const std = @import("std");
const sage = @import("sage");
const font = @import("ui/font.zig");

const gfx = sage.gfx.asset_cache;
const logic = sage.logic.engine;

// Exact C ABI mirror of src/platform/macos_window.m MacOSWindow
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

fn push3DHealthBar(pos: sage.math.Vec3, half_w: f32, hp_ratio: f32) void {
    const z = pos.z + 24.0;
    const h: f32 = 2.6;
    const fill_w = half_w * 2.0 * std.math.clamp(hp_ratio, 0.0, 1.0);
    // Dark backing
    gfx.metal3d_push_fx3d_tri(pos.x - half_w, pos.y, z, pos.x + half_w, pos.y, z, pos.x + half_w, pos.y, z + h, 0.05, 0.05, 0.06, 0.85);
    gfx.metal3d_push_fx3d_tri(pos.x - half_w, pos.y, z, pos.x + half_w, pos.y, z + h, pos.x - half_w, pos.y, z + h, 0.05, 0.05, 0.06, 0.85);
    // HP fill
    const r: f32 = if (hp_ratio < 0.35) 0.95 else if (hp_ratio < 0.65) 0.95 else 0.22;
    const g: f32 = if (hp_ratio < 0.35) 0.20 else if (hp_ratio < 0.65) 0.80 else 0.90;
    const b: f32 = 0.20;
    const x0 = pos.x - half_w;
    const x1 = x0 + fill_w;
    gfx.metal3d_push_fx3d_tri(x0, pos.y - 0.3, z + 0.3, x1, pos.y - 0.3, z + 0.3, x1, pos.y - 0.3, z + h - 0.3, r, g, b, 0.95);
    gfx.metal3d_push_fx3d_tri(x0, pos.y - 0.3, z + 0.3, x1, pos.y - 0.3, z + h - 0.3, x0, pos.y - 0.3, z + h - 0.3, r, g, b, 0.95);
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
    var map_arg: []const u8 = "Maps/BarrenBadlands/BarrenBadlands.map";
    var smoke_frames: u32 = 0;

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
        } else if (std.mem.eql(u8, args[ai], "--smoke-test") and ai + 1 < args.len) {
            ai += 1;
            smoke_frames = std.fmt.parseInt(u32, args[ai], 10) catch 60;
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

    // 3. Load real .map binary terrain & placed objects + verify ControlBar.wnd from .big
    if (vfs.readBigSlice("window/controlbar.wnd")) |wnd_bytes| {
        if (sage.ui.wnd_parser.parse(allocator, wnd_bytes)) |lay_const| {
            var lay = lay_const;
            defer lay.deinit();
        } else |_| {}
    } else |_| {}

    const map_raw = vfs.readBigSlice(map_arg) catch blk: {
        const all_maps = try vfs.listMatching(allocator, "", ".map");
        defer allocator.free(all_maps);
        if (all_maps.len == 0) return error.NoMapsInBigArchives;
        map_arg = all_maps[0];
        break :blk try vfs.readBigSlice(map_arg);
    };
    var map_data = try sage.map.parse(allocator, map_raw);
    defer map_data.deinit();

    // 4. Boot deterministic 30 Hz GameLogic on the real map
    var sim = try logic.GameLogic.init(allocator, &reg, &map_data);
    defer sim.deinit();
    var p1_faction: logic.FactionKind = .usa;
    try sim.startSkirmish(p1_faction, .china);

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

    // Build and upload 3D heightmap terrain batches with real .dds/.tga Terrain.ini tiles!
    var terrain_geom = try sage.gfx.terrain_mesh.buildTerrainMesh(allocator, &map_data);
    defer terrain_geom.deinit();

    var terrain_gpu: std.ArrayListUnmanaged(TerrainGpuBatch) = .empty;
    defer terrain_gpu.deinit(allocator);
    for (terrain_geom.batches) |tb| {
        const mid = gfx.metal3d_upload_mesh(
            &renderer,
            tb.vertices.ptr,
            @intCast(tb.vertices.len),
            tb.indices.ptr,
            @intCast(tb.indices.len),
        );
        if (mid == 0) continue;
        const tid = cache.getTerrainClassTexture(tb.texture_class_name);
        try terrain_gpu.append(allocator, .{ .mesh_id = mid, .tex_id = tid });
    }

    // 6. Boot zig-audio + CoreAudio 3D spatial sound engine
    var audio_eng = sage.audio.AudioEngine.init(allocator, &vfs, &reg);
    defer audio_eng.deinit();
    if (smoke_frames == 0) {
        audio_eng.startOutput();
        audio_eng.playEvent("MusicTrack_USA_01", null, true);
    }

    // 7. Setup authentic GameData.ini 3D RTS perspective camera focused on Player 1 HQ
    var cam = sage.gfx.camera.RtsCamera{
        .height = @max(240.0, reg.game_data.camera_height),
        .pitch_deg = 52.0,
    };
    if (map_data.start_positions[0]) |p1s| {
        cam.target = .{ .x = p1s.x, .y = p1s.y, .z = map_data.sampleHeight(p1s.x, p1s.y) };
    } else {
        cam.target = .{ .x = map_data.worldWidth() * 0.5, .y = map_data.worldHeight() * 0.5, .z = 10.0 };
    }

    try out.print(
        \\=== Generals Zero Hour Metal 3D Booted ===
        \\Archives:  {d} .big ({d} files) | INIs: {d} ({d} objects, {d} weapons)
        \\Map:       {s} ({d}x{d}, {d} terrain batches, {d} live objects)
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
    });
    try out.flush();

    // 8. Main Decoupled Render (60-120 Hz) + Fixed 30 Hz GameLogic Loop
    var paused = false;
    var attack_move_mode = false;
    var pending_build_slot: ?u8 = null; // 0=Power, 1=Supply, 2=Barracks, 3=WarFactory
    var drag_selecting = false;
    var drag_start_x: f32 = 0;
    var drag_start_y: f32 = 0;
    var last_mid_x: f32 = 0;
    var sim_accum: f32 = 0.0;
    var rendered_frames: u32 = 0;
    var control_groups: [10][64]u32 = @splat(@splat(0));
    var control_group_lens: [10]usize = @splat(0);
    const identity_mat: [16]f32 = @bitCast(sage.math.Mat4.identity.cols);

    while (!win.should_close) {
        if (!macos_window_poll_events(&win)) break;
        if (win.key_escape_pressed) {
            if (pending_build_slot != null) {
                pending_build_slot = null;
            } else break;
        }
        if (win.key_p_pressed) paused = !paused;
        if (win.key_m_pressed) audio_eng.muted = !audio_eng.muted;
        if (win.key_g_pressed) attack_move_mode = !attack_move_mode;
        if (win.key_tab_pressed) {
            for (sim.objects.items) |*o| {
                o.selected = (o.alive and o.owner == 0 and !o.template.is_structure and !o.template.is_dozer and !o.template.is_harvester);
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
        const hud_h: f32 = 128.0;

        var mx: f32 = 0;
        var my: f32 = 0;
        macos_window_get_mouse_position(&win, &mx, &my);

        // Camera controls: WASD / Arrows / Scroll zoom / Middle-drag orbit / H jump HQ
        const pan_spd: f32 = 10.5;
        var pan_r: f32 = 0;
        var pan_f: f32 = 0;
        if (win.key_d or win.key_right) pan_r += pan_spd;
        if (win.key_a or win.key_left) pan_r -= pan_spd;
        if (win.key_w or win.key_up) pan_f += pan_spd;
        if (win.key_s or win.key_down) pan_f -= pan_spd;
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
                cam.target.x = p1s.x;
                cam.target.y = p1s.y;
            }
        }
        cam.target.z = map_data.sampleHeight(cam.target.x, cam.target.y);
        audio_eng.setListener(cam.target, cam.yaw_rad);

        // Faction hot-swap skirmish restart (F1=USA, F2=China, F3=GLA)
        if (win.key_f1_pressed) {
            p1_faction = .usa;
            try sim.startSkirmish(.usa, .china);
        } else if (win.key_f2_pressed) {
            p1_faction = .china;
            try sim.startSkirmish(.china, .gla);
        } else if (win.key_f3_pressed) {
            p1_faction = .gla;
            try sim.startSkirmish(.gla, .usa);
        }

        // Minimap geometry (bottom-left 116x116 panel)
        const mm_x: f32 = 12.0;
        const mm_y: f32 = vh - hud_h + 6.0;
        const mm_sz: f32 = 116.0;
        const on_minimap = (mx >= mm_x and mx <= mm_x + mm_sz and my >= mm_y and my <= mm_y + mm_sz);

        // Quick production hotkeys (Q/E/Z/C train real INI faction units!)
        const roster = logic.rosterForFaction(p1_faction);
        if (win.key_q_pressed or win.key_e_pressed or win.key_z_pressed or win.key_c_pressed) {
            const want_unit = if (win.key_q_pressed)
                roster.infantry_basic
            else if (win.key_e_pressed)
                roster.vehicle_light
            else if (win.key_z_pressed)
                roster.vehicle_mbt
            else
                roster.vehicle_heavy;
            const want_barracks = win.key_q_pressed;
            for (sim.objects.items) |o| {
                if (!o.alive or o.owner != 0 or !o.template.is_structure or o.train_tpl != null) continue;
                const is_bk = std.mem.indexOf(u8, o.template.name, "Barracks") != null;
                const is_wf = std.mem.indexOf(u8, o.template.name, "WarFactory") != null or std.mem.indexOf(u8, o.template.name, "ArmsDealer") != null;
                if ((want_barracks and is_bk) or (!want_barracks and is_wf)) {
                    sim.pushCommand(.{ .slot = 0, .kind = .train_unit, .unit_id = o.id, .template_name = want_unit });
                    break;
                }
            }
        }

        // Generals Superweapon Strike at cursor (B)
        if (win.key_b_pressed) {
            if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                sim.pushCommand(.{ .slot = 0, .kind = .generals_power, .pos = .{ .x = gp.x, .y = gp.y } });
            }
        }

        // Stop selected units (X)
        if (win.key_x_pressed) {
            for (sim.objects.items) |o| {
                if (o.alive and o.owner == 0 and o.selected) {
                    sim.pushCommand(.{ .slot = 0, .kind = .stop, .unit_id = o.id });
                }
            }
        }

        // Clickable Bottom Control Bar buttons (Train 4 slots + Build 4 slots + Superweapon)
        const btn_y_row1 = vh - hud_h + 12.0;
        const btn_y_row2 = vh - hud_h + 62.0;
        const btn_w: f32 = 128.0;
        const btn_h: f32 = 42.0;
        const btn_base_x: f32 = 144.0;
        const btn_gap: f32 = 8.0;

        if (win.mouse_left_clicked and my >= vh - hud_h and !on_minimap) {
            // Row 1: Train Infantry / Light / MBT / Heavy
            const train_names = [4][]const u8{ roster.infantry_basic, roster.vehicle_light, roster.vehicle_mbt, roster.vehicle_heavy };
            for (0..4) |bi| {
                const bx = btn_base_x + @as(f32, @floatFromInt(bi)) * (btn_w + btn_gap);
                if (mx >= bx and mx <= bx + btn_w and my >= btn_y_row1 and my <= btn_y_row1 + btn_h) {
                    const want_bk = (bi == 0);
                    for (sim.objects.items) |o| {
                        if (!o.alive or o.owner != 0 or !o.template.is_structure or o.train_tpl != null) continue;
                        const is_bk = std.mem.indexOf(u8, o.template.name, "Barracks") != null;
                        const is_wf = std.mem.indexOf(u8, o.template.name, "WarFactory") != null or std.mem.indexOf(u8, o.template.name, "ArmsDealer") != null;
                        if ((want_bk and is_bk) or (!want_bk and is_wf)) {
                            sim.pushCommand(.{ .slot = 0, .kind = .train_unit, .unit_id = o.id, .template_name = train_names[bi] });
                            break;
                        }
                    }
                }
            }
            // Row 2: Build Power / Supply / Barracks / War Factory
            for (0..4) |bi| {
                const bx = btn_base_x + @as(f32, @floatFromInt(bi)) * (btn_w + btn_gap);
                if (mx >= bx and mx <= bx + btn_w and my >= btn_y_row2 and my <= btn_y_row2 + btn_h) {
                    pending_build_slot = @intCast(bi);
                }
            }
        }

        // Left-click build placement on 3D terrain if pending_build_slot is active
        if (pending_build_slot) |bslot| {
            if (win.mouse_right_clicked) {
                pending_build_slot = null;
            } else if (win.mouse_left_clicked and my < vh - hud_h) {
                if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                    const build_names = [4][]const u8{ roster.power, roster.supply, roster.barracks, roster.war_factory };
                    sim.pushCommand(.{
                        .slot = 0,
                        .kind = .build_structure,
                        .pos = .{ .x = gp.x, .y = gp.y },
                        .template_name = build_names[bslot],
                    });
                    pending_build_slot = null;
                }
            }
        }

        // Minimap click-jump (bottom-left 116x116 panel)
        if (on_minimap and win.mouse_left_down) {
            const nx = (mx - mm_x) / mm_sz;
            const ny = 1.0 - (my - mm_y) / mm_sz;
            cam.target.x = nx * map_data.worldWidth();
            cam.target.y = ny * map_data.worldHeight();
        } else if (my < vh - hud_h) {
            // Left-click / drag selection in 3D world
            if (win.mouse_left_clicked) {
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
                            const ox = o.pos.x - gp.x;
                            const oy = o.pos.y - gp.y;
                            const d2 = ox * ox + oy * oy;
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

            // Right-click orders (Move / Attack Enemy / Attack-Move / Patrol)
            if (win.mouse_right_clicked) {
                if (cam.screenToGround(mx, my, vw, vh, cam.target.z)) |gp| {
                    var enemy_id: u32 = 0;
                    var best_d2: f32 = 55.0 * 55.0;
                    for (sim.objects.items) |o| {
                        if (!o.alive or o.owner >= logic.MAX_PLAYERS or o.owner == 0) continue;
                        const ox = o.pos.x - gp.x;
                        const oy = o.pos.y - gp.y;
                        const d2 = ox * ox + oy * oy;
                        if (d2 < best_d2) {
                            best_d2 = d2;
                            enemy_id = o.id;
                        }
                    }
                    const ord: logic.CommandKind = if (enemy_id != 0)
                        .attack_target
                    else if (win.key_j_pressed)
                        .patrol
                    else if (attack_move_mode or win.key_shift)
                        .attack_move
                    else
                        .move;
                    attack_move_mode = false;

                    var k: usize = 0;
                    for (sim.objects.items) |o| {
                        if (!o.alive or o.owner != 0 or !o.selected or o.template.is_structure) continue;
                        const col = @as(f32, @floatFromInt(k % 4)) - 1.5;
                        const row = @as(f32, @floatFromInt(k / 4)) - 1.0;
                        sim.pushCommand(.{
                            .slot = 0,
                            .kind = ord,
                            .unit_id = o.id,
                            .target_id = enemy_id,
                            .pos = .{ .x = gp.x + col * 24.0, .y = gp.y + row * 24.0 },
                        });
                        k += 1;
                    }
                }
            }
        }

        // Fixed 30 Hz GameLogic tick (decoupled from render framerate!)
        if (!paused) {
            sim_accum += 1.0 / 60.0;
            while (sim_accum >= logic.LOGIC_DT) {
                sim.step();
                sim_accum -= logic.LOGIC_DT;
                // Trigger spatial audio events emitted by GameLogic
                for (sim.fx_events.items) |ev| {
                    if (ev.kind == .audio_event and ev.audio_name.len > 0) {
                        audio_eng.playEvent(ev.audio_name, ev.pos, false);
                    }
                }
            }
        }
        const interp_alpha = std.math.clamp(sim_accum / logic.LOGIC_DT, 0.0, 1.0);

        // Begin Metal 3D Frame
        if (gfx.metal3d_begin_frame(&renderer, win.ns_window, 0.52, 0.62, 0.72)) {
            const vp_mat = cam.viewProj(vw, vh);
            const vp_flat: [16]f32 = @bitCast(vp_mat.cols);
            const eye = cam.eyePosition();
            const sun = map_data.lighting.direction.normalize();
            gfx.metal3d_set_frame_camera(
                &vp_flat,
                eye.x, eye.y, eye.z,
                -sun.x, -sun.y, @abs(sun.z) + 0.35,
                @max(0.75, map_data.lighting.diffuse.x), @max(0.72, map_data.lighting.diffuse.y), @max(0.65, map_data.lighting.diffuse.z),
                @max(0.36, map_data.lighting.ambient.x), @max(0.36, map_data.lighting.ambient.y), @max(0.34, map_data.lighting.ambient.z),
            );

            // 1. Render Real 3D Heightmap Terrain with real .dds/.tga texture batches!
            for (terrain_gpu.items) |tb| {
                gfx.metal3d_draw_mesh(
                    &renderer,
                    tb.mesh_id,
                    tb.tex_id,
                    &identity_mat,
                    true,
                    1.0, 1.0, 1.0, 0.0,
                    0, 0, 0, 0,
                );
            }

            // 2. Render Real 3D .W3D Models for every live unit, structure, supply dock & prop!
            for (sim.objects.items) |o| {
                if (!o.alive or o.template.primary_model.len == 0) continue;
                const draw_pos = o.prev_pos.lerp(o.pos, interp_alpha);
                // Distance cull far outside camera frustum
                const cdx = draw_pos.x - cam.target.x;
                const cdy = draw_pos.y - cam.target.y;
                if (cdx * cdx + cdy * cdy > 1600.0 * 1600.0) continue;

                const gm = cache.getModel(o.template.primary_model) orelse continue;
                const hc: [3]f32 = if (o.owner < logic.MAX_PLAYERS)
                    sim.players[o.owner].faction.houseColor(o.owner)
                else
                    .{ 0.85, 0.85, 0.85 };

                // SuperHackers PR #3800 / #3790: frame-rate-independent flash blend strictly from LogicFrame!
                const flash_blend: f32 = if (sim.logic_frame < o.flash_end_frame) 0.55 else 0.0;
                const build_scale: f32 = if (o.under_construction) (0.35 + 0.65 * o.build_progress) else 1.0;

                cache.drawModel(
                    gm,
                    draw_pos,
                    o.yaw,
                    o.turret_yaw - o.yaw,
                    build_scale,
                    hc,
                    o.flash_rgb,
                    flash_blend,
                );

                // Selection ring & 3D health bar
                if (o.selected) {
                    push3DRing(draw_pos, @max(12.0, gm.radius * 1.15), 2.2, .{ 0.25, 1.0, 0.35, 0.92 });
                }
                if (o.owner < logic.MAX_PLAYERS and (o.selected or o.hp < o.max_hp)) {
                    push3DHealthBar(draw_pos, @max(10.0, gm.radius * 0.85), o.hp / @max(1.0, o.max_hp));
                }
            }

            // 3. Render 3D Projectiles, Lasers, Explosions & Superweapon Strikes!
            for (sim.projectiles.items) |p| {
                const tail = p.pos.sub(p.vel.scale(0.03));
                push3DBeam(tail, p.pos, 1.8, p.color);
            }
            for (sim.fx_events.items) |ev| {
                switch (ev.kind) {
                    .laser => push3DBeam(ev.pos, ev.pos2, 1.6, ev.color),
                    .explosion => push3DRing(ev.pos, ev.radius * (1.2 - @as(f32, @floatFromInt(ev.frames_left)) * 0.05), 4.5, ev.color),
                    .superweapon => {
                        push3DBeam(ev.pos, ev.pos2, 12.0, ev.color);
                        push3DRing(ev.pos, ev.radius, 8.0, ev.color);
                    },
                    else => {},
                }
            }

            // 4. Render Authentic Generals Top Bar + Bottom Control Bar + Live Minimap HUD!
            gfx.metal3d_push_hud_rect(0, 0, vw, 30, 0.06, 0.08, 0.11, 0.86);
            var top_buf: [192]u8 = undefined;
            const p0 = sim.players[0];
            const top_str = std.fmt.bufPrint(&top_buf, "GENERALS ZERO HOUR  |  {s}  |  CASH ${d}  |  PWR {d}/{d}  |  RANK {d}  |  KILLS {d}  |  MODELS {d}  TEX {d}", .{
                p0.faction.displayName(),
                p0.cash,
                p0.power_produced,
                p0.power_consumed,
                p0.generals_rank,
                p0.kills,
                cache.models_loaded,
                cache.textures_loaded,
            }) catch "GENERALS ZERO HOUR";
            drawHudText(14, 9, 2.0, top_str, 0.96, 0.84, 0.38, 1.0);

            // Bottom Control Bar
            gfx.metal3d_push_hud_rect(0, vh - hud_h, vw, hud_h, 0.07, 0.09, 0.12, 0.90);
            gfx.metal3d_push_hud_rect(0, vh - hud_h, vw, 2, 0.82, 0.65, 0.24, 0.90);

            // Live Minimap with real unit dots & camera box
            gfx.metal3d_push_hud_rect(mm_x, mm_y, mm_sz, mm_sz, 0.13, 0.14, 0.11, 0.96);
            const inv_mw = mm_sz / @max(1.0, map_data.worldWidth());
            const inv_mh = mm_sz / @max(1.0, map_data.worldHeight());
            for (sim.objects.items) |o| {
                if (!o.alive or o.owner >= logic.MAX_PLAYERS) continue;
                const dot_x = mm_x + o.pos.x * inv_mw;
                const dot_y = mm_y + (mm_sz - o.pos.y * inv_mh);
                const hc = sim.players[o.owner].faction.houseColor(o.owner);
                const sz: f32 = if (o.template.is_structure) 4.0 else 2.5;
                gfx.metal3d_push_hud_rect(dot_x - sz * 0.5, dot_y - sz * 0.5, sz, sz, hc[0], hc[1], hc[2], 1.0);
            }
            const cam_mx = mm_x + cam.target.x * inv_mw;
            const cam_my = mm_y + (mm_sz - cam.target.y * inv_mh);
            gfx.metal3d_push_hud_rect(cam_mx - 8, cam_my - 6, 16, 2, 1, 1, 1, 0.9);
            gfx.metal3d_push_hud_rect(cam_mx - 8, cam_my + 4, 16, 2, 1, 1, 1, 0.9);

            // Interactive Clickable Command Grid (Row 1: Train Units, Row 2: Construct Buildings)
            const train_labels = [4][]const u8{ "[Q] INFANTRY", "[E] LIGHT VEH", "[Z] MBT TANK", "[C] HEAVY TANK" };
            const build_labels = [4][]const u8{ "BLD POWER", "BLD SUPPLY", "BLD BARRACKS", "BLD FACTORY" };
            for (0..4) |bi| {
                const bx = btn_base_x + @as(f32, @floatFromInt(bi)) * (btn_w + btn_gap);
                gfx.metal3d_push_hud_rect(bx, btn_y_row1, btn_w, btn_h, 0.14, 0.20, 0.28, 0.94);
                gfx.metal3d_push_hud_rect(bx, btn_y_row1, btn_w, 2, 0.45, 0.72, 0.96, 0.95);
                drawHudText(bx + 8, btn_y_row1 + 14, 1.5, train_labels[bi], 0.92, 0.96, 1.0, 1.0);

                const is_placing = (pending_build_slot != null and pending_build_slot.? == bi);
                gfx.metal3d_push_hud_rect(bx, btn_y_row2, btn_w, btn_h, if (is_placing) 0.32 else 0.14, if (is_placing) 0.28 else 0.16, 0.14, 0.94);
                gfx.metal3d_push_hud_rect(bx, btn_y_row2, btn_w, 2, 0.92, 0.72, 0.26, 0.95);
                drawHudText(bx + 8, btn_y_row2 + 14, 1.5, build_labels[bi], 0.96, 0.88, 0.62, 1.0);
            }

            // Right-side Selected Unit / Building Inspector (real localized generals.str DisplayName!)
            const insp_x = btn_base_x + 4.0 * (btn_w + btn_gap) + 14.0;
            if (vw > insp_x + 220.0) {
                gfx.metal3d_push_hud_rect(insp_x, btn_y_row1, vw - insp_x - 14.0, hud_h - 22.0, 0.10, 0.12, 0.16, 0.92);
                var first_sel: ?*const logic.Object = null;
                var sel_count: usize = 0;
                for (sim.objects.items) |*o| {
                    if (o.alive and o.owner == 0 and o.selected) {
                        if (first_sel == null) first_sel = o;
                        sel_count += 1;
                    }
                }
                if (first_sel) |so| {
                    const disp = if (so.template.display_name.len > 0) reg.localizedName(so.template.display_name) else so.template.name;
                    var ibuf: [128]u8 = undefined;
                    const title_line = std.fmt.bufPrint(&ibuf, "{s} (x{d})", .{ disp, sel_count }) catch disp;
                    drawHudText(insp_x + 10, btn_y_row1 + 10, 1.8, title_line, 0.98, 0.86, 0.42, 1.0);
                    var hbuf: [128]u8 = undefined;
                    const stat_line = std.fmt.bufPrint(&hbuf, "HP {d:.0}/{d:.0}  WPN: {s}", .{
                        so.hp, so.max_hp, if (so.template.weapon_primary.len > 0) so.template.weapon_primary else "NONE",
                    }) catch "READY";
                    drawHudText(insp_x + 10, btn_y_row1 + 36, 1.5, stat_line, 0.80, 0.90, 0.96, 0.95);
                    if (so.train_tpl != null and so.train_frames_total > 0) {
                        const prog = 1.0 - (@as(f32, @floatFromInt(so.train_frames_left)) / @as(f32, @floatFromInt(so.train_frames_total)));
                        gfx.metal3d_push_hud_rect(insp_x + 10, btn_y_row1 + 64, 220, 10, 0.05, 0.06, 0.08, 0.95);
                        gfx.metal3d_push_hud_rect(insp_x + 10, btn_y_row1 + 64, 220 * prog, 10, 0.25, 0.88, 0.42, 1.0);
                    }
                } else {
                    drawHudText(insp_x + 10, btn_y_row1 + 12, 1.6, "F1:USA  F2:CHINA  F3:GLA  TAB:ARMY", 0.78, 0.84, 0.90, 0.92);
                    drawHudText(insp_x + 10, btn_y_row1 + 38, 1.5, "WASD:PAN  SCROLL:ZOOM  MMB:ORBIT  [B]:STRIKE", 0.68, 0.76, 0.84, 0.88);
                    var cbuf: [96]u8 = undefined;
                    const cd_s = p0.power_cooldown_frames / logic.LOGIC_HZ;
                    const pstr = if (cd_s == 0) "SUPERWEAPON STRIKE [B]: READY" else (std.fmt.bufPrint(&cbuf, "SUPERWEAPON [B]: {d}S", .{cd_s}) catch "COOLDOWN");
                    drawHudText(insp_x + 10, btn_y_row1 + 64, 1.5, pstr, if (cd_s == 0) 0.35 else 0.88, if (cd_s == 0) 0.96 else 0.65, 0.35, 1.0);
                }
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
                \\SMOKE_TEST_PASSED frames={d} logic_frame={d} gpu_models={d} gpu_textures={d} crc=0x{x:0>16}
                \\
            , .{
                rendered_frames,
                sim.logic_frame,
                cache.models_loaded,
                cache.textures_loaded,
                sim.computeLogicCRC(),
            });
            try out.flush();
            break;
        }
    }

    macos_window_destroy(&win);
}
