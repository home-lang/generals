// EA SAGE Localization Loader: supports both .str (text) and .csf (binary UTF-16LE XOR-0xFF)
// Loads Data\generals.str (ZHE / Patch104p) and Data\English\generals.csf (Retail EnglishZH.big).

const std = @import("std");

pub const StringTable = struct {
    arena: std.heap.ArenaAllocator,
    entries: std.StringHashMapUnmanaged([]const u8) = .empty,

    pub fn init(backing: std.mem.Allocator) StringTable {
        return .{ .arena = std.heap.ArenaAllocator.init(backing) };
    }

    pub fn deinit(self: *StringTable) void {
        self.arena.deinit();
    }

    pub fn count(self: *const StringTable) usize {
        return self.entries.count();
    }

    pub fn get(self: *const StringTable, key: []const u8) ?[]const u8 {
        var buf: [256]u8 = undefined;
        if (key.len > buf.len) return null;
        for (key, 0..) |c, i| buf[i] = std.ascii.toLower(c);
        return self.entries.get(buf[0..key.len]);
    }

    fn putLower(self: *StringTable, key: []const u8, value: []const u8) !void {
        const alloc = self.arena.allocator();
        const k = try alloc.alloc(u8, key.len);
        for (key, 0..) |c, i| k[i] = std.ascii.toLower(c);
        const v = try alloc.dupe(u8, value);
        try self.entries.put(alloc, k, v);
    }

    /// Parses EA .str format:
    ///   LABEL:Key
    ///   "Display text with \"escaped\" quotes"
    ///   END
    pub fn parseStr(self: *StringTable, data: []const u8) !usize {
        var added: usize = 0;
        var current_key: ?[]const u8 = null;
        var lines = std.mem.splitScalar(u8, data, '\n');

        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0) continue;
            if (std.mem.startsWith(u8, line, "//") or line[0] == ';') continue;

            if (std.ascii.eqlIgnoreCase(line, "END")) {
                current_key = null;
                continue;
            }

            if (line[0] == '"') {
                if (current_key) |k| {
                    var val_buf: std.ArrayListUnmanaged(u8) = .empty;
                    defer val_buf.deinit(self.arena.allocator());

                    var i: usize = 1;
                    while (i < line.len) : (i += 1) {
                        if (line[i] == '\\' and i + 1 < line.len) {
                            i += 1;
                            switch (line[i]) {
                                'n' => try val_buf.append(self.arena.allocator(), '\n'),
                                't' => try val_buf.append(self.arena.allocator(), '\t'),
                                '"' => try val_buf.append(self.arena.allocator(), '"'),
                                '\\' => try val_buf.append(self.arena.allocator(), '\\'),
                                else => try val_buf.append(self.arena.allocator(), line[i]),
                            }
                        } else if (line[i] == '"') {
                            break;
                        } else {
                            try val_buf.append(self.arena.allocator(), line[i]);
                        }
                    }
                    try self.putLower(k, val_buf.items);
                    added += 1;
                    current_key = null;
                }
            } else {
                // Label token (first whitespace-delimited word)
                var end: usize = 0;
                while (end < line.len and line[end] != ' ' and line[end] != '\t' and line[end] != ';') : (end += 1) {}
                if (end > 0) current_key = line[0..end];
            }
        }
        return added;
    }

    /// Parses EA binary .csf format (" FSC" header + " LBL" + " STR"/"STRW" XOR-0xFF UTF-16LE).
    pub fn parseCsf(self: *StringTable, data: []const u8) !usize {
        if (data.len < 24 or !std.mem.eql(u8, data[0..4], " FSC")) return error.InvalidCsf;
        const num_labels = std.mem.readInt(u32, data[8..12], .little);
        var pos: usize = 24;
        var added: usize = 0;
        const alloc = self.arena.allocator();

        for (0..num_labels) |_| {
            if (pos + 12 > data.len) break;
            if (!std.mem.eql(u8, data[pos .. pos + 4], " LBL")) break;
            const num_pairs = std.mem.readInt(u32, data[pos + 4 ..][0..4], .little);
            const label_len = std.mem.readInt(u32, data[pos + 8 ..][0..4], .little);
            pos += 12;
            if (pos + label_len > data.len) break;
            const label = data[pos .. pos + label_len];
            pos += label_len;

            for (0..num_pairs) |p| {
                if (pos + 8 > data.len) break;
                const tag = data[pos .. pos + 4];
                const is_strw = std.mem.eql(u8, tag, "STRW");
                const is_str = std.mem.eql(u8, tag, " STR");
                if (!is_str and !is_strw) break;

                const char_count = std.mem.readInt(u32, data[pos + 4 ..][0..4], .little);
                pos += 8;
                const byte_len = @as(usize, char_count) * 2;
                if (pos + byte_len > data.len) break;

                if (p == 0) {
                    var utf8: std.ArrayListUnmanaged(u8) = .empty;
                    for (0..char_count) |ci| {
                        const lo = ~data[pos + ci * 2];
                        const hi = ~data[pos + ci * 2 + 1];
                        const code: u21 = @as(u21, lo) | (@as(u21, hi) << 8);
                        var tmp: [4]u8 = undefined;
                        const n = std.unicode.utf8Encode(code, &tmp) catch 0;
                        if (n > 0) try utf8.appendSlice(alloc, tmp[0..n]);
                    }
                    try self.putLower(label, utf8.items);
                    added += 1;
                }
                pos += byte_len;

                if (is_strw) {
                    if (pos + 4 > data.len) break;
                    const extra_len = std.mem.readInt(u32, data[pos..][0..4], .little);
                    pos += 4 + extra_len;
                }
            }
        }
        return added;
    }
};

test "StringTable parses EA .str format with escaped quotes" {
    var st = StringTable.init(std.testing.allocator);
    defer st.deinit();
    const src =
        \\OBJECT:Humvee
        \\"Humvee \"Scout\" Vehicle"
        \\END
    ;
    const n = try st.parseStr(src);
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqualStrings("Humvee \"Scout\" Vehicle", st.get("object:humvee").?);
}
