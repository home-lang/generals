// Layered Runtime Configuration for C&C Generals: Zero Hour Port
// Powered by ~/Code/Libraries/zig-config (JSON config + automatic typed GENERALS_* env overlays).

const std = @import("std");
const zig_config = @import("zig_config");

pub const GameConfig = struct {
    data_dir: []const u8 = "",
    no_fps_limit: bool = true,
    quickstart: bool = false,
    windowed: bool = true,
    xres: u32 = 1600,
    yres: u32 = 900,
    retail_104: bool = false,
    music_volume: f32 = 0.35,
    sfx_volume: f32 = 0.85,
    voice_volume: f32 = 0.90,
};

pub const LoadedConfig = struct {
    arena: std.heap.ArenaAllocator,
    config: GameConfig,

    pub fn deinit(self: *LoadedConfig) void {
        self.arena.deinit();
    }
};

/// Loads user config from ~/Library/Application Support/GeneralsZeroHour/config.json (if present)
/// and overlays GENERALS_* environment variables via zig-config.
pub fn load(
    allocator: std.mem.Allocator,
    io: std.Io,
    home_dir: ?[]const u8,
    environ: ?*const std.process.Environ.Map,
) LoadedConfig {
    var result = LoadedConfig{
        .arena = std.heap.ArenaAllocator.init(allocator),
        .config = .{},
    };
    const arena_alloc = result.arena.allocator();

    var json_slice: []const u8 = "{}";
    var buf: [16 * 1024]u8 = undefined;

    if (home_dir) |home| {
        if (std.fs.path.join(arena_alloc, &.{
            home,
            "Library/Application Support/GeneralsZeroHour/config.json",
        })) |cfg_path| {
            if (std.Io.Dir.openFileAbsolute(io, cfg_path, .{})) |file| {
                defer file.close(io);
                if (file.readPositionalAll(io, &buf, 0)) |n| {
                    if (n > 0) json_slice = buf[0..n];
                } else |_| {}
            } else |_| {}
        } else |_| {}
    }

    result.config = zig_config.decodeJson(GameConfig, arena_alloc, json_slice, .{
        .path = "config.json",
        .env_prefix = "GENERALS_",
        .environ = environ,
    }) catch GameConfig{};

    return result;
}

test "zig-config decodes GeneralsZeroHour config JSON" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const sample =
        \\{
        \\  "data_dir": "/Users/chris/Downloads/ZHE_BIG100a",
        \\  "no_fps_limit": true,
        \\  "xres": 2560,
        \\  "yres": 1440
        \\}
    ;
    const cfg = try zig_config.decodeJson(GameConfig, arena.allocator(), sample, .{
        .path = "test.json",
        .env_prefix = "GENERALS_",
    });
    try std.testing.expectEqualStrings("/Users/chris/Downloads/ZHE_BIG100a", cfg.data_dir);
    try std.testing.expectEqual(@as(u32, 2560), cfg.xres);
    try std.testing.expect(cfg.no_fps_limit);
}
