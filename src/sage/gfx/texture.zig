// Pure-Zig DDS (BC1/DXT1, BC2/DXT3, BC3/DXT5, RGBA8) & TGA (Raw/RLE) Texture Decoder
// Uploads DDS block-compressed mip chains natively to Apple Silicon Metal with zero CPU decompression,
// and decodes uncompressed/RLE TGA files into RGBA8 cleanly.

const std = @import("std");

pub const PixelFormat = enum(u32) {
    rgba8 = 0,
    bc1_rgba = 1, // DXT1
    bc2_rgba = 2, // DXT3
    bc3_rgba = 3, // DXT5
};

pub const TextureData = struct {
    width: u32,
    height: u32,
    mipmap_count: u32,
    format: PixelFormat,
    /// Raw pixel/block payload for mip 0 (and subsequent mips if mipmap_count > 1).
    /// Owned by `allocator` when `owned == true`.
    pixels: []u8,
    allocator: std.mem.Allocator,

    pub fn deinit(self: *TextureData) void {
        self.allocator.free(self.pixels);
    }

    /// Bytes per row for mip 0 (needed by Metal replaceRegion).
    pub fn bytesPerRow(self: *const TextureData) u32 {
        return switch (self.format) {
            .rgba8 => self.width * 4,
            .bc1_rgba => @max(1, (self.width + 3) / 4) * 8,
            .bc2_rgba, .bc3_rgba => @max(1, (self.width + 3) / 4) * 16,
        };
    }
};

pub const Error = error{
    InvalidFormat,
    UnsupportedCompression,
    TruncatedData,
    OutOfMemory,
};

pub fn decodeAuto(allocator: std.mem.Allocator, data: []const u8) Error!TextureData {
    if (data.len >= 128 and std.mem.eql(u8, data[0..4], "DDS ")) {
        return decodeDds(allocator, data);
    }
    return decodeTga(allocator, data);
}

pub fn decodeDds(allocator: std.mem.Allocator, data: []const u8) Error!TextureData {
    if (data.len < 128 or !std.mem.eql(u8, data[0..4], "DDS ")) return Error.InvalidFormat;

    const height = std.mem.readInt(u32, data[12..16], .little);
    const width = std.mem.readInt(u32, data[16..20], .little);
    const raw_mips = std.mem.readInt(u32, data[28..32], .little);
    const pf_flags = std.mem.readInt(u32, data[80..84], .little);
    const fourcc = data[84..88];
    const rgb_bits = std.mem.readInt(u32, data[88..92], .little);
    const r_mask = std.mem.readInt(u32, data[92..96], .little);

    if (width == 0 or height == 0 or width > 8192 or height > 8192) return Error.InvalidFormat;

    // DDPF_FOURCC = 0x4
    if ((pf_flags & 0x4) != 0) {
        const fmt: PixelFormat = if (std.mem.eql(u8, fourcc, "DXT1"))
            .bc1_rgba
        else if (std.mem.eql(u8, fourcc, "DXT3"))
            .bc2_rgba
        else if (std.mem.eql(u8, fourcc, "DXT5"))
            .bc3_rgba
        else
            return Error.UnsupportedCompression;

        const block_bytes: usize = if (fmt == .bc1_rgba) 8 else 16;
        const mip0_bytes = @max(1, (@as(usize, width) + 3) / 4) * @max(1, (@as(usize, height) + 3) / 4) * block_bytes;
        if (128 + mip0_bytes > data.len) return Error.TruncatedData;

        const out = try allocator.dupe(u8, data[128..]);
        return .{
            .width = width,
            .height = height,
            .mipmap_count = @max(1, raw_mips),
            .format = fmt,
            .pixels = out,
            .allocator = allocator,
        };
    }

    // Uncompressed RGB/RGBA DDS
    if (rgb_bits == 32 or rgb_bits == 24) {
        const bpp: usize = rgb_bits / 8;
        const px_count: usize = @as(usize, width) * @as(usize, height);
        if (128 + px_count * bpp > data.len) return Error.TruncatedData;
        const out = try allocator.alloc(u8, px_count * 4);
        const src = data[128..];
        const is_bgr = (r_mask == 0x00FF0000);
        for (0..px_count) |i| {
            const s = i * bpp;
            if (is_bgr) {
                out[i * 4 + 0] = src[s + 2];
                out[i * 4 + 1] = src[s + 1];
                out[i * 4 + 2] = src[s + 0];
            } else {
                out[i * 4 + 0] = src[s + 0];
                out[i * 4 + 1] = src[s + 1];
                out[i * 4 + 2] = src[s + 2];
            }
            out[i * 4 + 3] = if (bpp == 4) src[s + 3] else 255;
        }
        return .{
            .width = width,
            .height = height,
            .mipmap_count = 1,
            .format = .rgba8,
            .pixels = out,
            .allocator = allocator,
        };
    }

    return Error.UnsupportedCompression;
}

pub fn decodeTga(allocator: std.mem.Allocator, data: []const u8) Error!TextureData {
    if (data.len < 18) return Error.InvalidFormat;

    const id_len = data[0];
    const color_map_type = data[1];
    const img_type = data[2];
    const width = std.mem.readInt(u16, data[12..14], .little);
    const height = std.mem.readInt(u16, data[14..16], .little);
    const bpp = data[16];
    const desc = data[17];

    if (color_map_type != 0 or width == 0 or height == 0) return Error.InvalidFormat;
    if (img_type != 2 and img_type != 10) return Error.UnsupportedCompression;
    if (bpp != 24 and bpp != 32) return Error.UnsupportedCompression;

    const bytes_per_px: usize = bpp / 8;
    const px_count: usize = @as(usize, width) * @as(usize, height);
    const out = try allocator.alloc(u8, px_count * 4);
    errdefer allocator.free(out);

    var pos: usize = 18 + @as(usize, id_len);
    if (pos > data.len) return Error.TruncatedData;

    if (img_type == 2) {
        if (pos + px_count * bytes_per_px > data.len) return Error.TruncatedData;
        for (0..px_count) |i| {
            const s = pos + i * bytes_per_px;
            out[i * 4 + 0] = data[s + 2];
            out[i * 4 + 1] = data[s + 1];
            out[i * 4 + 2] = data[s + 0];
            out[i * 4 + 3] = if (bytes_per_px == 4) data[s + 3] else 255;
        }
    } else {
        // RLE-compressed TGA (type 10)
        var px_idx: usize = 0;
        while (px_idx < px_count and pos < data.len) {
            const hdr = data[pos];
            pos += 1;
            const run_len: usize = @as(usize, hdr & 0x7F) + 1;
            if ((hdr & 0x80) != 0) {
                if (pos + bytes_per_px > data.len) return Error.TruncatedData;
                const r = data[pos + 2];
                const g = data[pos + 1];
                const b = data[pos + 0];
                const a: u8 = if (bytes_per_px == 4) data[pos + 3] else 255;
                pos += bytes_per_px;
                for (0..run_len) |_| {
                    if (px_idx >= px_count) break;
                    out[px_idx * 4 + 0] = r;
                    out[px_idx * 4 + 1] = g;
                    out[px_idx * 4 + 2] = b;
                    out[px_idx * 4 + 3] = a;
                    px_idx += 1;
                }
            } else {
                if (pos + run_len * bytes_per_px > data.len) return Error.TruncatedData;
                for (0..run_len) |_| {
                    if (px_idx >= px_count) break;
                    out[px_idx * 4 + 0] = data[pos + 2];
                    out[px_idx * 4 + 1] = data[pos + 1];
                    out[px_idx * 4 + 2] = data[pos + 0];
                    out[px_idx * 4 + 3] = if (bytes_per_px == 4) data[pos + 3] else 255;
                    pos += bytes_per_px;
                    px_idx += 1;
                }
            }
        }
    }

    // Flip vertically if origin is bottom-left (bit 5 == 0)
    const top_left = (desc & 0x20) != 0;
    if (!top_left) {
        const row_bytes = @as(usize, width) * 4;
        var y: usize = 0;
        while (y < height / 2) : (y += 1) {
            const top_row = out[y * row_bytes ..][0..row_bytes];
            const bot_row = out[(height - 1 - y) * row_bytes ..][0..row_bytes];
            for (0..row_bytes) |k| {
                const tmp = top_row[k];
                top_row[k] = bot_row[k];
                bot_row[k] = tmp;
            }
        }
    }

    return .{
        .width = width,
        .height = height,
        .mipmap_count = 1,
        .format = .rgba8,
        .pixels = out,
        .allocator = allocator,
    };
}
