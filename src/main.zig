// Command & Conquer: Generals - Zero Hour (Native macOS Port)
// Grounded in EA SAGE (electronicarts/CnC_Generals_Zero_Hour) + TheSuperHackers/GeneralsGameCode.
// Mounts genuine retail / ZHE .big archives directly (zero fallback prototypes or placeholder assets).

const std = @import("std");
const sage = @import("sage");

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

    // Parse -dataDir / --data-dir and repeatable -mod flags (TheSuperHackers #3534 & #3796)
    const args = try init.minimal.args.toSlice(allocator);
    defer allocator.free(args);

    var data_dirs: std.ArrayListUnmanaged([]const u8) = .empty;
    defer data_dirs.deinit(allocator);
    var mods: std.ArrayListUnmanaged([]const u8) = .empty;
    defer mods.deinit(allocator);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if ((std.mem.eql(u8, args[i], "-dataDir") or std.mem.eql(u8, args[i], "--data-dir")) and i + 1 < args.len) {
            i += 1;
            try data_dirs.append(allocator, args[i]);
        } else if ((std.mem.eql(u8, args[i], "-mod") or std.mem.eql(u8, args[i], "--mod")) and i + 1 < args.len) {
            i += 1;
            try mods.append(allocator, args[i]);
        }
    }

    var vfs = sage.vfs.Vfs.init(allocator, io);
    defer vfs.deinit();

    vfs.mountStandard(
        .{
            .mod_archives = mods.items,
            .data_dirs = data_dirs.items,
        },
        home,
        env_data_dir,
        if (loaded_cfg.config.data_dir.len > 0) loaded_cfg.config.data_dir else null,
    ) catch |err| {
        if (err == sage.vfs.fs.Error.NoBigArchivesFound) {
            try out.print(
                \\Command & Conquer: Generals - Zero Hour (Native SAGE Port)
                \\
                \\ERROR: No Zero Hour .big archives found.
                \\Run:
                \\  ./scripts/setup-data.sh ~/Downloads/ZHE_BIG100a
                \\or download official Steam Zero Hour files (App ID 2732960):
                \\  ./scripts/setup-data.sh --steam YOUR_STEAM_USERNAME
                \\
            , .{});
            try out.flush();
            return;
        }
        return err;
    };

    try out.print(
        \\Command & Conquer: Generals - Zero Hour (Native SAGE Port)
        \\Mounted {d} .big archives ({d} indexed files: {d} INI, {d} W3D, {d} DDS, {d} MAP, {d} WAV/MP3)
        \\
    , .{
        vfs.stats.archives_mounted,
        vfs.stats.total_files,
        vfs.stats.ini_files,
        vfs.stats.w3d_files,
        vfs.stats.dds_files,
        vfs.stats.map_files,
        vfs.stats.wav_files + vfs.stats.mp3_files,
    });
    for (vfs.mounted_dirs.items) |d| {
        try out.print("Data directory: {s}\n", .{d});
    }
    try out.flush();
}
