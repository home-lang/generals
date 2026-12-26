// Pure-Zig EA RefPack / EAR LZ77 Decompressor
// Used by compressed C&C Generals: Zero Hour .map files ("EAR\x00" header) and compressed assets.

const std = @import("std");

pub const Error = error{
    InvalidHeader,
    CorruptStream,
    OutputOverflow,
    OutOfMemory,
};

pub fn isEarCompressed(data: []const u8) bool {
    return data.len >= 8 and std.mem.eql(u8, data[0..4], "EAR\x00");
}

/// Decompresses an "EAR\x00"-prefixed payload into a newly allocated buffer.
pub fn decompressEar(allocator: std.mem.Allocator, data: []const u8) Error![]u8 {
    if (!isEarCompressed(data)) return Error.InvalidHeader;
    const expected_len = std.mem.readInt(u32, data[4..8], .little);
    return decompressRefPack(allocator, data[8..], expected_len);
}

/// Decompresses a raw EA RefPack (0x10FB / 0x90FB) stream.
pub fn decompressRefPack(allocator: std.mem.Allocator, src: []const u8, expected_hint: ?usize) Error![]u8 {
    if (src.len < 5) return Error.InvalidHeader;
    var pos: usize = 0;

    const flags = src[pos];
    pos += 1;
    const sig = src[pos];
    pos += 1;
    if (sig != 0xFB) return Error.InvalidHeader;

    const has_large_size = (flags & 0x80) != 0;
    const has_compressed_size = (flags & 0x01) != 0;
    const size_bytes: usize = if (has_large_size) 4 else 3;

    if (has_compressed_size) {
        if (pos + size_bytes > src.len) return Error.CorruptStream;
        pos += size_bytes;
    }

    if (pos + size_bytes > src.len) return Error.CorruptStream;
    var out_size: usize = 0;
    for (0..size_bytes) |_| {
        out_size = (out_size << 8) | src[pos];
        pos += 1;
    }

    if (expected_hint) |hint| {
        if (hint > out_size) out_size = hint;
    }

    const out = try allocator.alloc(u8, out_size);
    errdefer allocator.free(out);
    var out_pos: usize = 0;

    while (pos < src.len) {
        const b0 = src[pos];
        pos += 1;

        var literal_len: usize = 0;
        var copy_len: usize = 0;
        var copy_offset: usize = 0;
        var stop = false;

        if ((b0 & 0x80) == 0) {
            // 2-byte command: 0DDRRRRR DDDDDDDD
            if (pos >= src.len) return Error.CorruptStream;
            const b1 = src[pos];
            pos += 1;
            literal_len = b0 & 0x03;
            copy_len = ((b0 & 0x1C) >> 2) + 3;
            copy_offset = (@as(usize, b0 & 0x60) << 3) + b1 + 1;
        } else if ((b0 & 0x40) == 0) {
            // 3-byte command: 10RRRRRR LLDDDDDD DDDDDDDD
            if (pos + 2 > src.len) return Error.CorruptStream;
            const b1 = src[pos];
            const b2 = src[pos + 1];
            pos += 2;
            literal_len = (b1 >> 6) & 0x03;
            copy_len = (b0 & 0x3F) + 4;
            copy_offset = (@as(usize, b1 & 0x3F) << 8) + b2 + 1;
        } else if ((b0 & 0x20) == 0) {
            // 4-byte command: 110DRRLL DDDDDDDD DDDDDDDD RRRRRRRR
            if (pos + 3 > src.len) return Error.CorruptStream;
            const b1 = src[pos];
            const b2 = src[pos + 1];
            const b3 = src[pos + 2];
            pos += 3;
            literal_len = b0 & 0x03;
            copy_len = (@as(usize, b0 & 0x0C) << 6) + b3 + 5;
            copy_offset = (@as(usize, b0 & 0x10) << 12) + (@as(usize, b1) << 8) + b2 + 1;
        } else if (b0 < 0xFC) {
            // 1-byte literal run: 111LLLLL -> (L + 1) * 4 bytes
            literal_len = (@as(usize, b0 & 0x1F) + 1) * 4;
            copy_len = 0;
        } else {
            // Stop command: 111111LL -> 0..3 trailing literals
            literal_len = b0 & 0x03;
            copy_len = 0;
            stop = true;
        }

        if (pos + literal_len > src.len) return Error.CorruptStream;
        if (out_pos + literal_len > out.len) return Error.OutputOverflow;
        @memcpy(out[out_pos .. out_pos + literal_len], src[pos .. pos + literal_len]);
        pos += literal_len;
        out_pos += literal_len;

        if (copy_len > 0) {
            if (copy_offset == 0 or copy_offset > out_pos) return Error.CorruptStream;
            if (out_pos + copy_len > out.len) return Error.OutputOverflow;
            var i: usize = 0;
            while (i < copy_len) : (i += 1) {
                out[out_pos] = out[out_pos - copy_offset];
                out_pos += 1;
            }
        }

        if (stop) break;
    }

    if (out_pos == out.len) return out;
    return allocator.realloc(out, out_pos);
}

test "EAR RefPack decompresses literals and back-references" {
    // Uncompressed: "CkMpCkMp!" (9 bytes)
    // Header: "EAR\0" + len(9 LE) + RefPack(0x10, 0xFB, 0x00, 0x00, 0x09)
    // Cmd 1: 0xE0 -> 4 literals ("CkMp")
    // Cmd 2: 2-byte copy len=4 ((4-3)<<2 = 0x04), offset=4 (b1=3), lit=0 -> 0x04, 0x03
    // Cmd 3: stop + 1 literal ('!') -> 0xFD, '!'
    const payload = [_]u8{
        'E', 'A', 'R', 0x00,
        9,   0,   0,   0,
        0x10, 0xFB, 0x00, 0x00, 0x09,
        0xE0, 'C', 'k', 'M', 'p',
        0x04, 0x03,
        0xFD, '!',
    };
    const out = try decompressEar(std.testing.allocator, &payload);
    defer std.testing.allocator.free(out);
    try std.testing.expectEqualStrings("CkMpCkMp!", out);
}
