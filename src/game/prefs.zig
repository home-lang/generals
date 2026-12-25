// Persistent Skirmish & Audio Preferences (~/.config/generals-zh/prefs.cfg)
const std = @import("std");
const types = @import("types.zig");
const victory = @import("victory.zig");

pub const Preferences = struct {
    faction: types.Faction = .USA,
    difficulty: types.Difficulty = .Normal,
    map: types.MapType = .DesertFury,
    victory_mode: victory.VictoryCondition = .DestroyAllEnemyCommandCenters,
    fog_enabled: bool = true,
    muted: bool = false,
    volume_pct: u8 = 100,

    pub fn serialize(self: *const Preferences, buf: []u8) []const u8 {
        return std.fmt.bufPrint(
            buf,
            "faction={d}\ndifficulty={d}\nmap={d}\nvictory={d}\nfog={d}\nmuted={d}\nvolume={d}\n",
            .{
                @intFromEnum(self.faction),
                @intFromEnum(self.difficulty),
                @intFromEnum(self.map),
                @intFromEnum(self.victory_mode),
                @as(u8, @intFromBool(self.fog_enabled)),
                @as(u8, @intFromBool(self.muted)),
                std.math.clamp(self.volume_pct, 0, 100),
            },
        ) catch "";
    }

    pub fn parse(data: []const u8) Preferences {
        var prefs = Preferences{};
        var it = std.mem.splitScalar(u8, data, '\n');
        while (it.next()) |line| {
            const trimmed = std.mem.trim(u8, line, " \r\t");
            if (trimmed.len == 0) continue;
            const eq = std.mem.indexOfScalar(u8, trimmed, '=') orelse continue;
            const key = trimmed[0..eq];
            const val_str = trimmed[eq + 1 ..];
            const val = std.fmt.parseInt(u32, val_str, 10) catch continue;

            if (std.mem.eql(u8, key, "faction")) {
                prefs.faction = switch (val) {
                    0 => .USA,
                    1 => .China,
                    2 => .GLA,
                    else => prefs.faction,
                };
            } else if (std.mem.eql(u8, key, "difficulty")) {
                prefs.difficulty = switch (val) {
                    0 => .Easy,
                    1 => .Normal,
                    2 => .Hard,
                    else => prefs.difficulty,
                };
            } else if (std.mem.eql(u8, key, "map")) {
                prefs.map = switch (val) {
                    0 => .DesertFury,
                    1 => .TwinRivers,
                    2 => .UrbanFortress,
                    else => prefs.map,
                };
            } else if (std.mem.eql(u8, key, "victory")) {
                prefs.victory_mode = switch (val) {
                    0 => .DestroyAllEnemyBuildings,
                    1 => .DestroyAllEnemyCommandCenters,
                    2 => .DestroyAllEnemyUnits,
                    else => prefs.victory_mode,
                };
            } else if (std.mem.eql(u8, key, "fog")) {
                prefs.fog_enabled = val != 0;
            } else if (std.mem.eql(u8, key, "muted")) {
                prefs.muted = val != 0;
            } else if (std.mem.eql(u8, key, "volume")) {
                prefs.volume_pct = @intCast(@min(val, 100));
            }
        }
        return prefs;
    }

    fn formatPathZ(buf: []u8, home: []const u8, suffix: []const u8) ?[:0]const u8 {
        if (buf.len < 2) return null;
        const s = std.fmt.bufPrint(buf[0 .. buf.len - 1], "{s}{s}", .{ home, suffix }) catch return null;
        buf[s.len] = 0;
        return buf[0..s.len :0];
    }

    pub fn load() Preferences {
        const home_ptr = std.c.getenv("HOME") orelse return Preferences{};
        const home = std.mem.span(home_ptr);
        var path_buf: [512]u8 = undefined;
        const path_z = formatPathZ(&path_buf, home, "/.config/generals-zh/prefs.cfg") orelse return Preferences{};

        const fp = std.c.fopen(path_z, "rb") orelse return Preferences{};
        defer _ = std.c.fclose(fp);

        var read_buf: [512]u8 = undefined;
        const n = std.c.fread(&read_buf, 1, read_buf.len, fp);
        return parse(read_buf[0..n]);
    }

    pub fn save(self: *const Preferences) void {
        const home_ptr = std.c.getenv("HOME") orelse return;
        const home = std.mem.span(home_ptr);

        var dir1_buf: [512]u8 = undefined;
        if (formatPathZ(&dir1_buf, home, "/.config")) |d1| {
            _ = std.c.mkdir(d1, 0o755);
        }

        var dir2_buf: [512]u8 = undefined;
        if (formatPathZ(&dir2_buf, home, "/.config/generals-zh")) |d2| {
            _ = std.c.mkdir(d2, 0o755);
        }

        var path_buf: [512]u8 = undefined;
        const path_z = formatPathZ(&path_buf, home, "/.config/generals-zh/prefs.cfg") orelse return;
        const fp = std.c.fopen(path_z, "wb") orelse return;
        defer _ = std.c.fclose(fp);

        var data_buf: [256]u8 = undefined;
        const out = self.serialize(&data_buf);
        _ = std.c.fwrite(out.ptr, 1, out.len, fp);
    }
};

test "preferences serialize and parse roundtrip cleanly" {
    const orig = Preferences{
        .faction = .GLA,
        .difficulty = .Hard,
        .map = .TwinRivers,
        .victory_mode = .DestroyAllEnemyBuildings,
        .fog_enabled = false,
        .muted = true,
        .volume_pct = 65,
    };
    var buf: [256]u8 = undefined;
    const text = orig.serialize(&buf);
    const parsed = Preferences.parse(text);
    try std.testing.expectEqual(orig.faction, parsed.faction);
    try std.testing.expectEqual(orig.difficulty, parsed.difficulty);
    try std.testing.expectEqual(orig.map, parsed.map);
    try std.testing.expectEqual(orig.victory_mode, parsed.victory_mode);
    try std.testing.expectEqual(orig.fog_enabled, parsed.fog_enabled);
    try std.testing.expectEqual(orig.muted, parsed.muted);
    try std.testing.expectEqual(orig.volume_pct, parsed.volume_pct);
}
