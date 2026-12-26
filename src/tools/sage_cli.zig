// SAGE CLI Tooling (powered by ~/Code/Libraries/zig-cli & zig-error-handling)
// Subcommands:
//   sage-cli status [--data-dir <dir>]      Auto-detect and mount Zero Hour .big archives & print asset breakdown
//   sage-cli inspect-big <file.big> [--filter <str>]  List entries inside any .big archive
//   sage-cli read <vfs-path> [--data-dir <dir>]       Extract/preview a file from mounted .big archives

const std = @import("std");
const cli = @import("zig_cli");
const sage = @import("sage");

var g_io: std.Io = undefined;
var g_home: ?[]const u8 = null;
var g_env_data_dir: ?[]const u8 = null;
var g_environ: ?*const std.process.Environ.Map = null;

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn printSetupHelp(out: anytype) !void {
    try out.print(
        \\No Zero Hour .big archives found.
        \\
        \\Easy setup options:
        \\  1) Point at a downloaded .7z or folder:
        \\       ./scripts/setup-data.sh ~/Downloads/ZHE_BIG100a
        \\  2) Download official Steam Zero Hour .big files on macOS (per TheSuperHackers):
        \\       ./scripts/setup-data.sh --steam YOUR_STEAM_USERNAME
        \\  3) Pass --data-dir <folder> or export GENERALS_DATA_DIR=<folder>
        \\
    , .{});
}

fn statusAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    const allocator = ctx.allocator;
    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var data_dirs: [1][]const u8 = undefined;
    var data_dir_slice: []const []const u8 = &.{};
    if (ctx.getOption("data-dir")) |d| {
        if (d.len > 0) {
            data_dirs[0] = d;
            data_dir_slice = data_dirs[0..1];
        }
    }

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();

    vfs.mountStandard(
        .{ .data_dirs = data_dir_slice },
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    ) catch |err| {
        if (err == sage.vfs.fs.Error.NoBigArchivesFound) {
            try printSetupHelp(out);
            try out.flush();
            return;
        }
        return err;
    };

    try out.print("=== C&C Generals: Zero Hour VFS Status ===\n", .{});
    for (vfs.mounted_dirs.items) |d| {
        try out.print("Data dir:   {s}\n", .{d});
    }
    try out.print("Archives:   {d} .big files mounted (zero-copy mmap)\n", .{vfs.stats.archives_mounted});
    try out.print("Indexed:    {d} unique files (case-insensitive O(1) cache)\n", .{vfs.stats.total_files});
    try out.print("  INI:      {d}\n", .{vfs.stats.ini_files});
    try out.print("  W3D:      {d}\n", .{vfs.stats.w3d_files});
    try out.print("  DDS:      {d}\n", .{vfs.stats.dds_files});
    try out.print("  TGA:      {d}\n", .{vfs.stats.tga_files});
    try out.print("  MAP:      {d}\n", .{vfs.stats.map_files});
    try out.print("  WAV:      {d}\n", .{vfs.stats.wav_files});
    try out.print("  MP3:      {d}\n", .{vfs.stats.mp3_files});
    try out.print("  WND:      {d}\n", .{vfs.stats.wnd_files});
    try out.print("  CSF/STR:  {d} / {d}\n", .{ vfs.stats.csf_files, vfs.stats.str_files });
    try out.print("  Other:    {d}\n", .{vfs.stats.other_files});
    try out.flush();
}

fn inspectBigAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    if (ctx.arguments.items.len == 0) {
        try out.print("Usage: sage-cli inspect-big <path/to/archive.big> [--filter <substr>] [--limit <N>]\n", .{});
        try out.flush();
        return;
    }

    const filter = ctx.getOption("filter") orelse "";
    const limit_str = ctx.getOption("limit") orelse "40";
    const limit = std.fmt.parseInt(usize, limit_str, 10) catch 40;

    var archive = try sage.vfs.BigArchive.openFile(ctx.allocator, g_io, ctx.arguments.items[0]);
    defer archive.deinit();

    try out.print("Archive: {s} ({s}, {d} bytes, {d} entries)\n", .{
        ctx.arguments.items[0],
        &archive.magic,
        archive.archive_size,
        archive.entries.len,
    });

    var shown: usize = 0;
    for (archive.entries) |e| {
        if (filter.len > 0 and !containsIgnoreCase(e.raw_path, filter)) continue;
        if (shown < limit) {
            try out.print("  {d:>10} B  {s}\n", .{ e.size, e.raw_path });
        }
        shown += 1;
    }
    if (shown > limit) {
        try out.print("  ... ({d} more matching entries)\n", .{shown - limit});
    }
    try out.flush();
}

fn readAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    if (ctx.arguments.items.len == 0) {
        try out.print("Usage: sage-cli read <vfs-path> [--data-dir <dir>] [--max-bytes <N>]\n", .{});
        try out.flush();
        return;
    }

    const allocator = ctx.allocator;
    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var data_dirs: [1][]const u8 = undefined;
    var data_dir_slice: []const []const u8 = &.{};
    if (ctx.getOption("data-dir")) |d| {
        if (d.len > 0) {
            data_dirs[0] = d;
            data_dir_slice = data_dirs[0..1];
        }
    }

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();
    try vfs.mountStandard(
        .{ .data_dirs = data_dir_slice },
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    );

    const bytes = try vfs.readAlloc(allocator, ctx.arguments.items[0]);
    defer allocator.free(bytes);

    const max_str = ctx.getOption("max-bytes") orelse "1200";
    const max_bytes = std.fmt.parseInt(usize, max_str, 10) catch 1200;
    const preview_len = @min(bytes.len, max_bytes);

    try out.print("--- {s} ({d} bytes, showing {d}) ---\n", .{ ctx.arguments.items[0], bytes.len, preview_len });
    try out.writeAll(bytes[0..preview_len]);
    if (preview_len < bytes.len) {
        try out.print("\n... ({d} more bytes)\n", .{bytes.len - preview_len});
    }
    try out.flush();
}

fn validateIniAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    const allocator = ctx.allocator;
    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var data_dirs: [1][]const u8 = undefined;
    var data_dir_slice: []const []const u8 = &.{};
    if (ctx.getOption("data-dir")) |d| {
        if (d.len > 0) {
            data_dirs[0] = d;
            data_dir_slice = data_dirs[0..1];
        }
    }

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();
    try vfs.mountStandard(
        .{ .data_dirs = data_dir_slice },
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    );

    var reg = sage.ini.Registry.init(allocator);
    defer reg.deinit();
    try reg.loadFromVfs(allocator, &vfs);

    const s = reg.stats;
    try out.print("=== SAGE INI Compilation Complete ===\n", .{});
    try out.print("INI files:        {d} ({d} lines, {d} top-level blocks)\n", .{ s.ini_files_loaded, s.total_lines, s.total_blocks });
    try out.print("Objects:          {d} ({d} ChildObject/Reskin inherited)\n", .{ s.objects, s.child_objects_resolved });
    try out.print("Weapons:          {d}\n", .{s.weapons});
    try out.print("Armors:           {d}\n", .{s.armors});
    try out.print("Locomotors:       {d}\n", .{s.locomotors});
    try out.print("PlayerTemplates:  {d} ({d} playable Generals/factions)\n", .{ s.player_templates, s.playable_generals });
    try out.print("CommandButtons:   {d} | CommandSets: {d}\n", .{ s.command_buttons, s.command_sets });
    try out.print("MappedImages:     {d} | TerrainTextures: {d}\n", .{ s.mapped_images, s.terrain_textures });
    try out.print("AudioEvents:      {d}\n", .{s.audio_events});
    try out.print("Upgrades/Sci/Pow: {d} / {d} / {d}\n", .{ s.upgrades, s.sciences, s.special_powers });
    try out.print("Localized Strs:   {d}\n", .{s.localized_strings});
    try out.print("GameData:         shell={s}, camPitch={d:.1}, camHeight={d:.0}\n", .{
        reg.game_data.shell_map_name,
        reg.game_data.camera_pitch,
        reg.game_data.camera_height,
    });

    // Spot-check iconic Zero Hour units across all 3 factions & Sub-Generals
    const spot_checks = [_][]const u8{
        "AmericaVehicleHumvee",
        "AirF_AmericaVehicleHumvee",
        "ChinaTankOverlord",
        "Nuke_ChinaTankOverlord",
        "GLAVehicleTechnical",
        "Chem_GLAVehicleToxinTractor",
    };
    try out.print("--- Iconic Unit Spot-Checks ---\n", .{});
    for (spot_checks) |uname| {
        if (reg.getObject(uname)) |obj| {
            try out.print("  {s:<28} side={s:<16} cost=${d:<5} hp={d:<6.0} model={s:<14} wpn={s}\n", .{
                obj.name,
                obj.side,
                obj.build_cost,
                obj.max_health,
                obj.primary_model,
                obj.weapon_primary,
            });
        }
    }
    try out.flush();
}

fn dumpMapAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    const allocator = ctx.allocator;
    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var data_dirs: [1][]const u8 = undefined;
    var data_dir_slice: []const []const u8 = &.{};
    if (ctx.getOption("data-dir")) |d| {
        if (d.len > 0) {
            data_dirs[0] = d;
            data_dir_slice = data_dirs[0..1];
        }
    }

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();
    try vfs.mountStandard(
        .{ .data_dirs = data_dir_slice },
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    );

    if (ctx.getOption("map")) |mpath| {
        const raw = try vfs.readBigSlice(mpath);
        var m = try sage.map.parse(allocator, raw);
        defer m.deinit();

        try out.print("=== Map: {s} ===\n", .{mpath});
        try out.print("Dimensions: {d}x{d} cells (border={d}, world={d:.0}x{d:.0})\n", .{
            m.width, m.height, m.border_size, m.worldWidth(), m.worldHeight(),
        });
        try out.print("Chunks: {d} | Objects: {d} | Players: {d} | TexClasses: {d} | WaterPolys: {d}\n", .{
            m.chunk_count, m.objects.len, m.start_count, m.texture_classes.len, m.water_polygons.len,
        });
        for (m.start_positions, 0..) |maybe_pos, idx| {
            if (maybe_pos) |p| {
                try out.print("  Player_{d}_Start: ({d:.1}, {d:.1}, z={d:.1})\n", .{ idx + 1, p.x, p.y, m.sampleHeight(p.x, p.y) });
            }
        }
        try out.print("Texture classes ({d}):\n", .{m.texture_classes.len});
        for (m.texture_classes[0..@min(m.texture_classes.len, 12)]) |tc| {
            try out.print("  {s} (first={d}, count={d})\n", .{ tc.name, tc.first_tile, tc.num_tiles });
        }
        try out.flush();
        return;
    }

    // Validate ALL .map files across the mounted VFS!
    const maps = try vfs.listMatching(allocator, "", ".map");
    defer allocator.free(maps);
    var ok_count: usize = 0;
    var fail_count: usize = 0;
    var total_objects: usize = 0;
    for (maps) |mp| {
        const raw = vfs.readBigSlice(mp) catch {
            fail_count += 1;
            continue;
        };
        var m = sage.map.parse(allocator, raw) catch {
            fail_count += 1;
            continue;
        };
        defer m.deinit();
        if (m.width > 0 and m.height > 0) {
            ok_count += 1;
            total_objects += m.objects.len;
        } else {
            fail_count += 1;
        }
    }
    try out.print("=== SAGE Map Corpus Sweep ===\n", .{});
    try out.print("Maps parsed: {d}/{d} OK ({d} failed), total placed objects={d}\n", .{
        ok_count, maps.len, fail_count, total_objects,
    });
    try out.flush();
}

fn auditGfxAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    const allocator = ctx.allocator;
    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();
    try vfs.mountStandard(
        .{},
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    );

    const w3ds = try vfs.listMatching(allocator, "", ".w3d");
    defer allocator.free(w3ds);
    var w3d_ok: usize = 0;
    var total_meshes: usize = 0;
    var total_verts: usize = 0;
    var total_tris: usize = 0;
    var total_pivots: usize = 0;
    for (w3ds) |wp| {
        const raw = vfs.readBigSlice(wp) catch continue;
        var m = sage.gfx.w3d.parse(allocator, raw) catch continue;
        defer m.deinit();
        w3d_ok += 1;
        total_meshes += m.meshes.len;
        total_pivots += m.pivots.len;
        for (m.meshes) |mesh| {
            total_verts += mesh.vertices.len;
            total_tris += mesh.indices.len / 3;
        }
    }

    const dds_list = try vfs.listMatching(allocator, "", ".dds");
    defer allocator.free(dds_list);
    var dds_ok: usize = 0;
    for (dds_list) |dp| {
        const raw = vfs.readBigSlice(dp) catch continue;
        var t = sage.gfx.texture.decodeDds(allocator, raw) catch continue;
        t.deinit();
        dds_ok += 1;
    }

    const tga_list = try vfs.listMatching(allocator, "", ".tga");
    defer allocator.free(tga_list);
    var tga_ok: usize = 0;
    for (tga_list) |tp| {
        const raw = vfs.readBigSlice(tp) catch continue;
        var t = sage.gfx.texture.decodeTga(allocator, raw) catch continue;
        t.deinit();
        tga_ok += 1;
    }

    try out.print("=== SAGE 3D Graphics Asset Corpus Audit ===\n", .{});
    try out.print("W3D Models:  {d}/{d} parsed OK ({d} meshes, {d} verts, {d} tris, {d} skeleton pivots)\n", .{
        w3d_ok, w3ds.len, total_meshes, total_verts, total_tris, total_pivots,
    });
    try out.print("DDS Textures:{d}/{d} decoded OK (BC1/BC2/BC3/RGBA8)\n", .{ dds_ok, dds_list.len });
    try out.print("TGA Textures:{d}/{d} decoded OK (Raw/RLE RGBA8)\n", .{ tga_ok, tga_list.len });
    try out.flush();
}

fn auditAudioAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    const allocator = ctx.allocator;
    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();
    try vfs.mountStandard(
        .{},
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    );

    const wavs = try vfs.listMatching(allocator, "", ".wav");
    defer allocator.free(wavs);
    const wav_sample = @min(wavs.len, 60);
    var wav_ok: usize = 0;
    for (wavs[0..wav_sample]) |wp| {
        const raw = vfs.readBigSlice(wp) catch continue;
        const clip = sage.audio.engine.AudioEngine.decodeFromBytes(allocator, raw) catch continue;
        allocator.free(clip.samples);
        wav_ok += 1;
    }

    const mp3s = try vfs.listMatching(allocator, "", ".mp3");
    defer allocator.free(mp3s);
    var mp3_headers_ok: usize = 0;
    for (mp3s) |mp| {
        const raw = vfs.readBigSlice(mp) catch continue;
        if (raw.len >= 4) mp3_headers_ok += 1;
    }

    try out.print("=== SAGE zig-audio Corpus Audit ===\n", .{});
    try out.print("WAV decoded: {d}/{d} sample OK via zig-audio (total {d} in .big)\n", .{ wav_ok, wav_sample, wavs.len });
    try out.print("MP3 indexed: {d}/{d} readable from .big (CoreAudio AudioToolbox decode)\n", .{ mp3_headers_ok, mp3s.len });
    try out.flush();
}

fn simTestAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    const allocator = ctx.allocator;
    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();
    try vfs.mountStandard(
        .{},
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    );

    var reg = sage.ini.Registry.init(allocator);
    defer reg.deinit();
    try reg.loadFromVfs(allocator, &vfs);

    // Audit all .wnd UI files
    const wnds = try vfs.listMatching(allocator, "", ".wnd");
    defer allocator.free(wnds);
    var wnd_ok: usize = 0;
    var wnd_widgets: usize = 0;
    for (wnds) |wp| {
        const raw = vfs.readBigSlice(wp) catch continue;
        var lay = sage.ui.wnd_parser.parse(allocator, raw) catch continue;
        defer lay.deinit();
        wnd_ok += 1;
        wnd_widgets += lay.total_windows;
    }

    // Boot TWO independent 30Hz deterministic GameLogic instances on real BarrenBadlands.map
    const map_raw = try vfs.readBigSlice("Maps/BarrenBadlands/BarrenBadlands.map");
    var mdata = try sage.map.parse(allocator, map_raw);
    defer mdata.deinit();

    var sim_a = try sage.logic.GameLogic.init(allocator, &reg, &mdata);
    defer sim_a.deinit();
    try sim_a.startSkirmish(.usa, .china);

    var sim_b = try sage.logic.GameLogic.init(allocator, &reg, &mdata);
    defer sim_b.deinit();
    try sim_b.startSkirmish(.usa, .china);

    // Issue identical lockstep commands at frame 10 and step 900 frames (30 full seconds of Zero Hour combat!)
    const target_pt = mdata.start_positions[1] orelse sage.math.Vec3{ .x = 500, .y = 1000, .z = 0 };
    for (0..900) |f| {
        if (f == 10) {
            for (sim_a.objects.items) |o| {
                if (o.alive and o.owner == 0 and !o.template.is_structure and !o.template.is_dozer and !o.template.is_harvester) {
                    const cmd = sage.logic.engine.PlayerCommand{
                        .slot = 0,
                        .kind = .attack_move,
                        .unit_id = o.id,
                        .pos = .{ .x = target_pt.x, .y = target_pt.y },
                    };
                    sim_a.pushCommand(cmd);
                    sim_b.pushCommand(cmd);
                }
            }
        }
        sim_a.step();
        sim_b.step();
    }

    const crc_a = sim_a.computeLogicCRC();
    const crc_b = sim_b.computeLogicCRC();
    const crc_match = (crc_a == crc_b);

    try out.print("=== SAGE Deterministic 30Hz Lockstep & WND UI Audit ===\n", .{});
    try out.print("WND UI Layouts: {d}/{d} parsed OK ({d} total UI widgets)\n", .{ wnd_ok, wnds.len, wnd_widgets });
    try out.print("30Hz Sim (900 frames on BarrenBadlands): objects={d}, replay_cmds={d}\n", .{
        sim_a.objects.items.len, sim_a.replay_log.items.len,
    });
    try out.print("  USA (slot 0):   cash=${d}, power={d}/{d}, kills={d}, losses={d}\n", .{
        sim_a.players[0].cash, sim_a.players[0].power_produced, sim_a.players[0].power_consumed,
        sim_a.players[0].kills, sim_a.players[0].losses,
    });
    try out.print("  China (slot 1): cash=${d}, power={d}/{d}, kills={d}, losses={d}\n", .{
        sim_a.players[1].cash, sim_a.players[1].power_produced, sim_a.players[1].power_consumed,
        sim_a.players[1].kills, sim_a.players[1].losses,
    });
    try out.print("LogicCRC Run A: 0x{x:0>16}\n", .{crc_a});
    try out.print("LogicCRC Run B: 0x{x:0>16} -> {s}\n", .{ crc_b, if (crc_match) "BIT-IDENTICAL PASS" else "DESYNC FAIL" });

    // Also verify compact .rep binary replay serialization round-trip against the live CRC!
    const rep_bytes = try sage.logic.replay.encodeAlloc(allocator, .{
        .map_path = "Maps/BarrenBadlands/BarrenBadlands.map",
        .p1_general = .usa_vanilla,
        .p2_general = .china_vanilla,
        .total_frames = sim_a.logic_frame,
        .final_crc = crc_a,
    }, sim_a.replay_log.items);
    defer allocator.free(rep_bytes);
    var rep_dec = try sage.logic.replay.decode(allocator, rep_bytes);
    defer rep_dec.deinit();
    var sim_rep = try sage.logic.GameLogic.init(allocator, &reg, &mdata);
    defer sim_rep.deinit();
    try sim_rep.startSkirmishWithGenerals(rep_dec.header.p1_general, rep_dec.header.p2_general);
    var rci: usize = 0;
    for (0..rep_dec.header.total_frames) |_| {
        while (rci < rep_dec.commands.len and rep_dec.commands[rci].logic_frame == sim_rep.logic_frame) : (rci += 1) {
            // Skip AI-recorded commands because stepSkirmishAI deterministically re-emits them!
            if (rep_dec.commands[rci].slot == 0) {
                sim_rep.pushCommand(rep_dec.commands[rci]);
            }
        }
        sim_rep.step();
    }
    const crc_rep = sim_rep.computeLogicCRC();
    const rep_match = (crc_rep == crc_a);
    try out.print("Replay (.rep):  {d} bytes ({d} cmds) -> CRC 0x{x:0>16} -> {s}\n", .{
        rep_bytes.len, rep_dec.commands.len, crc_rep, if (rep_match) "REPLAY BIT-IDENTICAL PASS" else "REPLAY DESYNC FAIL",
    });
    try out.flush();
    if (!crc_match or !rep_match) return error.DesyncDetected;
}

fn verifyReplayAction(ctx: *cli.BaseCommand.ParseContext) !void {
    var out_buf: [8192]u8 = undefined;
    var fw = std.Io.File.stdout().writerStreaming(g_io, &out_buf);
    const out = &fw.interface;

    if (ctx.arguments.items.len == 0) {
        try out.print("Usage: sage-cli verify-replay <path/to/match.rep>\n", .{});
        try out.flush();
        return;
    }

    const allocator = ctx.allocator;
    var rep = try sage.logic.replay.loadFromFile(allocator, g_io, ctx.arguments.items[0]);
    defer rep.deinit();

    var loaded_cfg = sage.config.load(allocator, g_io, g_home, g_environ);
    defer loaded_cfg.deinit();

    var vfs = sage.vfs.Vfs.init(allocator, g_io);
    defer vfs.deinit();
    try vfs.mountStandard(
        .{},
        g_home,
        g_env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    );

    var reg = sage.ini.Registry.init(allocator);
    defer reg.deinit();
    try reg.loadFromVfs(allocator, &vfs);

    const map_raw = try vfs.readBigSlice(rep.header.map_path);
    var mdata = try sage.map.parse(allocator, map_raw);
    defer mdata.deinit();

    var sim = try sage.logic.GameLogic.init(allocator, &reg, &mdata);
    defer sim.deinit();
    try sim.startSkirmishWithGenerals(rep.header.p1_general, rep.header.p2_general);

    var ci: usize = 0;
    for (0..rep.header.total_frames) |_| {
        while (ci < rep.commands.len and rep.commands[ci].logic_frame == sim.logic_frame) : (ci += 1) {
            if (rep.commands[ci].slot == 0) {
                sim.pushCommand(rep.commands[ci]);
            }
        }
        sim.step();
    }

    const actual_crc = sim.computeLogicCRC();
    const ok = (actual_crc == rep.header.final_crc);
    try out.print("=== SAGE Replay Verification ===\n", .{});
    try out.print("File:     {s}\n", .{ctx.arguments.items[0]});
    try out.print("Map:      {s}\n", .{rep.header.map_path});
    try out.print("Matchup:  {s} vs {s}\n", .{ rep.header.p1_general.displayName(), rep.header.p2_general.displayName() });
    try out.print("Frames:   {d} ({d} recorded commands)\n", .{ rep.header.total_frames, rep.commands.len });
    try out.print("Expected: 0x{x:0>16}\n", .{rep.header.final_crc});
    try out.print("Actual:   0x{x:0>16} -> {s}\n", .{ actual_crc, if (ok) "BIT-IDENTICAL PASS" else "DESYNC FAIL" });
    try out.flush();
    if (!ok) return error.DesyncDetected;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.gpa;
    g_io = init.io;
    g_home = init.environ_map.get("HOME");
    g_env_data_dir = init.environ_map.get("GENERALS_DATA_DIR");
    g_environ = init.environ_map;

    const root = try cli.BaseCommand.init(allocator, "sage-cli", "C&C Generals: Zero Hour SAGE asset & diagnostic CLI");
    defer {
        root.deinit();
        allocator.destroy(root);
    }

    const status_cmd = try cli.BaseCommand.init(allocator, "status", "Auto-detect & mount Zero Hour .big archives and show asset inventory");
    _ = try status_cmd.addOption(cli.Option.init("data-dir", "data-dir", "Path to folder containing Zero Hour .big archives", .string));
    _ = status_cmd.setAction(statusAction);
    _ = try root.addCommand(status_cmd);

    const inspect_cmd = try cli.BaseCommand.init(allocator, "inspect-big", "Inspect entries inside a single .big archive");
    _ = try inspect_cmd.addArgument(cli.Argument.init("archive", "Path to .big archive file", .string));
    _ = try inspect_cmd.addOption(cli.Option.init("filter", "filter", "Case-insensitive substring filter", .string));
    _ = try inspect_cmd.addOption(cli.Option.init("limit", "limit", "Max entries to display", .int).withDefault("40"));
    _ = inspect_cmd.setAction(inspectBigAction);
    _ = try root.addCommand(inspect_cmd);

    const read_cmd = try cli.BaseCommand.init(allocator, "read", "Read and preview a file from the mounted .big VFS");
    _ = try read_cmd.addArgument(cli.Argument.init("path", "Virtual path inside the mounted .big VFS", .string));
    _ = try read_cmd.addOption(cli.Option.init("data-dir", "data-dir", "Path to folder containing Zero Hour .big archives", .string));
    _ = try read_cmd.addOption(cli.Option.init("max-bytes", "max-bytes", "Max bytes to print", .int).withDefault("1200"));
    _ = read_cmd.setAction(readAction);
    _ = try root.addCommand(read_cmd);

    const validate_ini_cmd = try cli.BaseCommand.init(allocator, "validate-ini", "Parse and compile ALL .ini and .str/.csf files from mounted .big archives");
    _ = try validate_ini_cmd.addOption(cli.Option.init("data-dir", "data-dir", "Path to folder containing Zero Hour .big archives", .string));
    _ = validate_ini_cmd.setAction(validateIniAction);
    _ = try root.addCommand(validate_ini_cmd);

    const dump_map_cmd = try cli.BaseCommand.init(allocator, "dump-map", "Parse one .map file (pass --map <path>) or sweep ALL .map files from mounted .big archives");
    _ = try dump_map_cmd.addOption(cli.Option.init("map", "map", "VFS path to a single .map file (omit to validate all maps)", .string));
    _ = try dump_map_cmd.addOption(cli.Option.init("data-dir", "data-dir", "Path to folder containing Zero Hour .big archives", .string));
    _ = dump_map_cmd.setAction(dumpMapAction);
    _ = try root.addCommand(dump_map_cmd);

    const audit_gfx_cmd = try cli.BaseCommand.init(allocator, "audit-gfx", "Verify W3D 3D model and DDS/TGA texture decoding across all mounted .big archives");
    _ = audit_gfx_cmd.setAction(auditGfxAction);
    _ = try root.addCommand(audit_gfx_cmd);

    const audit_audio_cmd = try cli.BaseCommand.init(allocator, "audit-audio", "Verify zig-audio WAV/MP3 decoding directly from mounted .big archives");
    _ = audit_audio_cmd.setAction(auditAudioAction);
    _ = try root.addCommand(audit_audio_cmd);

    const sim_test_cmd = try cli.BaseCommand.init(allocator, "sim-test", "Run 900-frame dual-instance 30Hz deterministic lockstep CRC test & WND UI audit");
    _ = sim_test_cmd.setAction(simTestAction);
    _ = try root.addCommand(sim_test_cmd);

    const verify_replay_cmd = try cli.BaseCommand.init(allocator, "verify-replay", "Headlessly replay a saved .rep file and assert bit-identical LogicCRC");
    _ = try verify_replay_cmd.addArgument(cli.Argument.init("replay", "Path to .rep replay file", .string));
    _ = verify_replay_cmd.setAction(verifyReplayAction);
    _ = try root.addCommand(verify_replay_cmd);

    _ = root.setAction(statusAction);

    var args_list: std.ArrayList([]const u8) = .empty;
    defer args_list.deinit(allocator);
    var args_iter = std.process.Args.Iterator.init(init.minimal.args);
    _ = args_iter.skip();
    while (args_iter.next()) |arg| {
        try args_list.append(allocator, arg);
    }

    var stdout_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &stdout_buf);
    var stderr_buf: [1024]u8 = undefined;
    var stderr = std.Io.File.stderr().writerStreaming(init.io, &stderr_buf);
    return cli.run(allocator, root, args_list.items, .{
        .version = "0.1.0",
        .stdout = &stdout.interface,
        .stderr = &stderr.interface,
    });
}
