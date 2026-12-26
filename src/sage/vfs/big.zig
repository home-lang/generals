// Pure-Zig EA .big Archive Reader (BIGF / BIG4)
// Reference: electronicarts/CnC_Generals_Zero_Hour & TheSuperHackers/GeneralsGameCode (Win32BIGFileSystem)
//
// Format:
//   [0..4]   magic: "BIGF" or "BIG4"
//   [4..8]   archive_size: u32 little-endian
//   [8..12]  file_count:   u32 big-endian
//   [12..16] first_offset: u32 big-endian
//   Entries (repeated file_count times):
//     offset: u32 big-endian
//     size:   u32 big-endian
//     path:   null-terminated ASCII string

const std = @import("std");

pub const Error = error{
    InvalidMagic,
    TruncatedHeader,
    TruncatedTable,
    EntryOutOfBounds,
    OpenFailed,
    MmapFailed,
    OutOfMemory,
};

pub const Entry = struct {
    /// Original path stored inside the .big header (e.g. "Data\\INI\\Weapon.ini").
    raw_path: []const u8,
    offset: u32,
    size: u32,
};

pub const BigArchive = struct {
    allocator: std.mem.Allocator,
    source_path: []u8,
    mapped: []align(std.heap.page_size_min) const u8,
    is_mmap: bool,
    magic: [4]u8,
    archive_size: u32,
    entries: []Entry,

    pub fn openFile(allocator: std.mem.Allocator, io: std.Io, path: []const u8) Error!BigArchive {
        const file = std.Io.Dir.openFileAbsolute(io, path, .{}) catch return Error.OpenFailed;
        defer file.close(io);

        const stat = file.stat(io) catch return Error.OpenFailed;
        if (stat.size < 16) return Error.TruncatedHeader;
        const size: usize = @intCast(stat.size);

        const mapped = std.posix.mmap(
            null,
            size,
            .{ .READ = true },
            .{ .TYPE = .PRIVATE },
            file.handle,
            0,
        ) catch return Error.MmapFailed;
        errdefer std.posix.munmap(mapped);

        const owned_path = try allocator.dupe(u8, path);
        errdefer allocator.free(owned_path);

        return parseSlice(allocator, owned_path, mapped, true);
    }

    /// Parses an in-memory .big buffer (useful for unit tests).
    pub fn fromOwnedBytes(allocator: std.mem.Allocator, label: []const u8, bytes: []align(std.heap.page_size_min) const u8) Error!BigArchive {
        const owned_path = try allocator.dupe(u8, label);
        errdefer allocator.free(owned_path);
        return parseSlice(allocator, owned_path, bytes, false);
    }

    fn parseSlice(
        allocator: std.mem.Allocator,
        owned_path: []u8,
        data: []align(std.heap.page_size_min) const u8,
        is_mmap: bool,
    ) Error!BigArchive {
        if (data.len < 16) return Error.TruncatedHeader;
        const magic = data[0..4].*;
        if (!std.mem.eql(u8, &magic, "BIGF") and !std.mem.eql(u8, &magic, "BIG4")) {
            return Error.InvalidMagic;
        }

        const archive_size = std.mem.readInt(u32, data[4..8], .little);
        const file_count = std.mem.readInt(u32, data[8..12], .big);
        _ = std.mem.readInt(u32, data[12..16], .big); // first_offset

        const entries = try allocator.alloc(Entry, file_count);
        errdefer allocator.free(entries);

        var pos: usize = 16;
        for (0..file_count) |i| {
            if (pos + 9 > data.len) return Error.TruncatedTable;
            const offset = std.mem.readInt(u32, data[pos..][0..4], .big);
            const size = std.mem.readInt(u32, data[pos + 4 ..][0..4], .big);
            pos += 8;

            const nul_rel = std.mem.indexOfScalar(u8, data[pos..], 0) orelse return Error.TruncatedTable;
            const raw_path = data[pos .. pos + nul_rel];
            pos += nul_rel + 1;

            const end = @as(u64, offset) + @as(u64, size);
            if (end > data.len) return Error.EntryOutOfBounds;

            entries[i] = .{
                .raw_path = raw_path,
                .offset = offset,
                .size = size,
            };
        }

        return .{
            .allocator = allocator,
            .source_path = owned_path,
            .mapped = data,
            .is_mmap = is_mmap,
            .magic = magic,
            .archive_size = archive_size,
            .entries = entries,
        };
    }

    pub fn entryBytes(self: *const BigArchive, entry: Entry) []const u8 {
        return self.mapped[entry.offset .. entry.offset + entry.size];
    }

    pub fn deinit(self: *BigArchive) void {
        self.allocator.free(self.entries);
        self.allocator.free(self.source_path);
        if (self.is_mmap) {
            std.posix.munmap(self.mapped);
        }
    }
};

test "BigArchive parses BIGF header and big-endian entry table" {
    const allocator = std.testing.allocator;
    const payload = "Object AmericaTankCrusader\nEnd\n";
    const name = "Data\\INI\\Test.ini";
    const header_len: usize = 16 + 8 + name.len + 1;
    const total_len: usize = header_len + payload.len;

    const buf = try allocator.alignedAlloc(u8, .fromByteUnits(std.heap.page_size_min), total_len);
    defer allocator.free(buf);
    @memset(buf, 0);

    @memcpy(buf[0..4], "BIGF");
    std.mem.writeInt(u32, buf[4..8], @intCast(total_len), .little);
    std.mem.writeInt(u32, buf[8..12], 1, .big);
    std.mem.writeInt(u32, buf[12..16], @intCast(header_len), .big);
    std.mem.writeInt(u32, buf[16..20], @intCast(header_len), .big);
    std.mem.writeInt(u32, buf[20..24], @intCast(payload.len), .big);
    @memcpy(buf[24 .. 24 + name.len], name);
    buf[24 + name.len] = 0;
    @memcpy(buf[header_len .. header_len + payload.len], payload);

    var archive = try BigArchive.fromOwnedBytes(allocator, "test.big", buf);
    defer archive.deinit();

    try std.testing.expectEqual(@as(usize, 1), archive.entries.len);
    try std.testing.expectEqualStrings(name, archive.entries[0].raw_path);
    try std.testing.expectEqualStrings(payload, archive.entryBytes(archive.entries[0]));
}
