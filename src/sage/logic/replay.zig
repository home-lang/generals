// Compact Binary SAGE Replay Codec (.rep)
// Serializes the exact match header (map, 12-General selections, frame count, final LogicCRC)
// and deterministic PlayerCommand stream so any skirmish can be saved and bit-identically replayed!

const std = @import("std");
const engine = @import("engine.zig");

pub const MAGIC = [4]u8{ 'S', 'R', 'E', 'P' };
pub const VERSION: u16 = 1;

pub const ReplayHeader = struct {
    version: u16 = VERSION,
    map_path: []const u8 = "",
    p1_general: engine.GeneralKind = .usa_vanilla,
    p2_general: engine.GeneralKind = .china_vanilla,
    total_frames: u32 = 0,
    final_crc: u64 = 0,
};

pub const ReplayData = struct {
    arena: std.heap.ArenaAllocator,
    header: ReplayHeader,
    commands: []engine.PlayerCommand,

    pub fn deinit(self: *ReplayData) void {
        self.arena.deinit();
    }
};

fn appendInt(comptime T: type, list: *std.ArrayListUnmanaged(u8), allocator: std.mem.Allocator, val: T) !void {
    var buf: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &buf, val, .little);
    try list.appendSlice(allocator, &buf);
}

fn readInt(comptime T: type, data: []const u8, pos: *usize) !T {
    if (pos.* + @sizeOf(T) > data.len) return error.UnexpectedEof;
    const v = std.mem.readInt(T, data[pos.*..][0..@sizeOf(T)], .little);
    pos.* += @sizeOf(T);
    return v;
}

pub fn encodeAlloc(
    allocator: std.mem.Allocator,
    header: ReplayHeader,
    commands: []const engine.PlayerCommand,
) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator, &MAGIC);
    try appendInt(u16, &out, allocator, VERSION);
    const map_len: u16 = @intCast(@min(header.map_path.len, 65535));
    try appendInt(u16, &out, allocator, map_len);
    try out.appendSlice(allocator, header.map_path[0..map_len]);
    try out.append(allocator, @intFromEnum(header.p1_general));
    try out.append(allocator, @intFromEnum(header.p2_general));
    try appendInt(u32, &out, allocator, header.total_frames);
    try appendInt(u64, &out, allocator, header.final_crc);
    try appendInt(u32, &out, allocator, @intCast(commands.len));

    for (commands) |cmd| {
        try appendInt(u32, &out, allocator, cmd.logic_frame);
        try out.append(allocator, cmd.slot);
        try out.append(allocator, @intFromEnum(cmd.kind));
        try appendInt(u32, &out, allocator, cmd.unit_id);
        try appendInt(u32, &out, allocator, cmd.target_id);
        try appendInt(u32, &out, allocator, @bitCast(cmd.pos.x));
        try appendInt(u32, &out, allocator, @bitCast(cmd.pos.y));
        const tlen: u16 = @intCast(@min(cmd.template_name.len, 65535));
        try appendInt(u16, &out, allocator, tlen);
        try out.appendSlice(allocator, cmd.template_name[0..tlen]);
    }

    return out.toOwnedSlice(allocator);
}

pub fn decode(allocator: std.mem.Allocator, data: []const u8) !ReplayData {
    if (data.len < 24 or !std.mem.eql(u8, data[0..4], &MAGIC)) {
        return error.InvalidReplayMagic;
    }
    var arena = std.heap.ArenaAllocator.init(allocator);
    errdefer arena.deinit();
    const aa = arena.allocator();

    var pos: usize = 4;
    const version = try readInt(u16, data, &pos);
    if (version != VERSION) return error.UnsupportedReplayVersion;

    const map_len = try readInt(u16, data, &pos);
    if (pos + map_len + 18 > data.len) return error.UnexpectedEof;
    const map_path = try aa.dupe(u8, data[pos .. pos + map_len]);
    pos += map_len;

    const p1_raw = data[pos];
    pos += 1;
    const p2_raw = data[pos];
    pos += 1;
    const total_frames = try readInt(u32, data, &pos);
    const final_crc = try readInt(u64, data, &pos);
    const cmd_count = try readInt(u32, data, &pos);

    const p1_gen = std.enums.fromInt(engine.GeneralKind, p1_raw) orelse .usa_vanilla;
    const p2_gen = std.enums.fromInt(engine.GeneralKind, p2_raw) orelse .china_vanilla;

    const cmds = try aa.alloc(engine.PlayerCommand, cmd_count);
    for (0..cmd_count) |i| {
        const lframe = try readInt(u32, data, &pos);
        if (pos + 2 > data.len) return error.UnexpectedEof;
        const slot = data[pos];
        const kind_raw = data[pos + 1];
        pos += 2;
        const uid = try readInt(u32, data, &pos);
        const tid = try readInt(u32, data, &pos);
        const px: f32 = @bitCast(try readInt(u32, data, &pos));
        const py: f32 = @bitCast(try readInt(u32, data, &pos));
        const tlen = try readInt(u16, data, &pos);
        if (pos + tlen > data.len) return error.UnexpectedEof;
        const tname = if (tlen > 0) try aa.dupe(u8, data[pos .. pos + tlen]) else "";
        pos += tlen;

        cmds[i] = .{
            .logic_frame = lframe,
            .slot = slot,
            .kind = std.enums.fromInt(engine.CommandKind, kind_raw) orelse .stop,
            .unit_id = uid,
            .target_id = tid,
            .pos = .{ .x = px, .y = py },
            .template_name = tname,
        };
    }

    return .{
        .arena = arena,
        .header = .{
            .version = version,
            .map_path = map_path,
            .p1_general = p1_gen,
            .p2_general = p2_gen,
            .total_frames = total_frames,
            .final_crc = final_crc,
        },
        .commands = cmds,
    };
}

pub fn saveToFile(
    allocator: std.mem.Allocator,
    io: std.Io,
    path: []const u8,
    header: ReplayHeader,
    commands: []const engine.PlayerCommand,
) !void {
    const bytes = try encodeAlloc(allocator, header, commands);
    defer allocator.free(bytes);

    if (std.fs.path.dirname(path)) |parent| {
        std.Io.Dir.cwd().createDirPath(io, parent) catch {};
    }
    const file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    try file.writeStreamingAll(io, bytes);
}

pub fn loadFromFile(allocator: std.mem.Allocator, io: std.Io, path: []const u8) !ReplayData {
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    const stat = try file.stat(io);
    const size: usize = @intCast(@min(stat.size, 64 * 1024 * 1024));
    const buf = try allocator.alloc(u8, size);
    defer allocator.free(buf);
    const n = try file.readPositionalAll(io, buf, 0);
    return decode(allocator, buf[0..n]);
}

test "SREP binary replay encode and decode round-trip" {
    const cmds = [_]engine.PlayerCommand{
        .{
            .logic_frame = 10,
            .slot = 0,
            .kind = .attack_move,
            .unit_id = 42,
            .target_id = 0,
            .pos = .{ .x = 1234.5, .y = 678.25 },
            .template_name = "",
        },
        .{
            .logic_frame = 35,
            .slot = 0,
            .kind = .train_unit,
            .unit_id = 7,
            .target_id = 0,
            .pos = .{ .x = 0, .y = 0 },
            .template_name = "AirF_AmericaVehicleHumvee",
        },
    };
    const hdr = ReplayHeader{
        .map_path = "Maps/BarrenBadlands/BarrenBadlands.map",
        .p1_general = .usa_airforce,
        .p2_general = .china_nuke,
        .total_frames = 900,
        .final_crc = 0x1234_5678_9ABC_DEF0,
    };

    const bytes = try encodeAlloc(std.testing.allocator, hdr, &cmds);
    defer std.testing.allocator.free(bytes);

    var decoded = try decode(std.testing.allocator, bytes);
    defer decoded.deinit();

    try std.testing.expectEqualStrings(hdr.map_path, decoded.header.map_path);
    try std.testing.expectEqual(engine.GeneralKind.usa_airforce, decoded.header.p1_general);
    try std.testing.expectEqual(engine.GeneralKind.china_nuke, decoded.header.p2_general);
    try std.testing.expectEqual(@as(u32, 900), decoded.header.total_frames);
    try std.testing.expectEqual(@as(u64, 0x1234_5678_9ABC_DEF0), decoded.header.final_crc);
    try std.testing.expectEqual(@as(usize, 2), decoded.commands.len);
    try std.testing.expectEqual(engine.CommandKind.attack_move, decoded.commands[0].kind);
    try std.testing.expectEqual(@as(f32, 1234.5), decoded.commands[0].pos.x);
    try std.testing.expectEqualStrings("AirF_AmericaVehicleHumvee", decoded.commands[1].template_name);
}
