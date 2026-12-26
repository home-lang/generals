// Crisp 5x7 Bitmap Pixel Font Renderer (zero allocations, GPU-batch friendly)
const std = @import("std");

/// Each glyph is 7 rows of 5-bit masks (MSB = leftmost pixel, bit 4..0)
pub fn getGlyph(c: u8) [7]u5 {
    const ch: u8 = if (c >= 'a' and c <= 'z') c - 32 else c;
    return switch (ch) {
        'A' => .{ 0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001 },
        'B' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110 },
        'C' => .{ 0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110 },
        'D' => .{ 0b11100, 0b10010, 0b10001, 0b10001, 0b10001, 0b10010, 0b11100 },
        'E' => .{ 0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111 },
        'F' => .{ 0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000 },
        'G' => .{ 0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01110 },
        'H' => .{ 0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001 },
        'I' => .{ 0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110 },
        'J' => .{ 0b00111, 0b00010, 0b00010, 0b00010, 0b10010, 0b10010, 0b01100 },
        'K' => .{ 0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001 },
        'L' => .{ 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111 },
        'M' => .{ 0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001 },
        'N' => .{ 0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001 },
        'O' => .{ 0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110 },
        'P' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000 },
        'Q' => .{ 0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101 },
        'R' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001 },
        'S' => .{ 0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110 },
        'T' => .{ 0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100 },
        'U' => .{ 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110 },
        'V' => .{ 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100 },
        'W' => .{ 0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b11011, 0b10001 },
        'X' => .{ 0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001 },
        'Y' => .{ 0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100 },
        'Z' => .{ 0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111 },
        '0' => .{ 0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110 },
        '1' => .{ 0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110 },
        '2' => .{ 0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111 },
        '3' => .{ 0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110 },
        '4' => .{ 0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010 },
        '5' => .{ 0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110 },
        '6' => .{ 0b01110, 0b10000, 0b11110, 0b10001, 0b10001, 0b10001, 0b01110 },
        '7' => .{ 0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000 },
        '8' => .{ 0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110 },
        '9' => .{ 0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110 },
        '$' => .{ 0b00100, 0b01111, 0b10100, 0b01110, 0b00101, 0b11110, 0b00100 },
        ':' => .{ 0b00000, 0b00100, 0b00100, 0b00000, 0b00100, 0b00100, 0b00000 },
        '/' => .{ 0b00001, 0b00010, 0b00010, 0b00100, 0b01000, 0b01000, 0b10000 },
        '-' => .{ 0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000 },
        '+' => .{ 0b00000, 0b00100, 0b00100, 0b11111, 0b00100, 0b00100, 0b00000 },
        '!' => .{ 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00000, 0b00100 },
        '.' => .{ 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b01100, 0b01100 },
        ',' => .{ 0b00000, 0b00000, 0b00000, 0b00000, 0b00100, 0b00100, 0b01000 },
        '[' => .{ 0b01110, 0b01000, 0b01000, 0b01000, 0b01000, 0b01000, 0b01110 },
        ']' => .{ 0b01110, 0b00010, 0b00010, 0b00010, 0b00010, 0b00010, 0b01110 },
        '(' => .{ 0b00010, 0b00100, 0b01000, 0b01000, 0b01000, 0b00100, 0b00010 },
        ')' => .{ 0b01000, 0b00100, 0b00010, 0b00010, 0b00010, 0b00100, 0b01000 },
        '%' => .{ 0b11001, 0b11010, 0b00010, 0b00100, 0b01000, 0b01011, 0b10011 },
        '&' => .{ 0b01100, 0b10010, 0b10100, 0b01000, 0b10101, 0b10010, 0b01101 },
        '*' => .{ 0b00000, 0b10101, 0b01110, 0b11111, 0b01110, 0b10101, 0b00000 },
        '>' => .{ 0b10000, 0b01000, 0b00100, 0b00010, 0b00100, 0b01000, 0b10000 },
        '<' => .{ 0b00001, 0b00010, 0b00100, 0b01000, 0b00100, 0b00010, 0b00001 },
        '=' => .{ 0b00000, 0b00000, 0b11111, 0b00000, 0b11111, 0b00000, 0b00000 },
        '\'' => .{ 0b00100, 0b00100, 0b01000, 0b00000, 0b00000, 0b00000, 0b00000 },
        '"' => .{ 0b01010, 0b01010, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000 },
        '_' => .{ 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b11111 },
        '#' => .{ 0b01010, 0b11111, 0b01010, 0b01010, 0b11111, 0b01010, 0b00000 },
        '?' => .{ 0b01110, 0b10001, 0b00010, 0b00100, 0b00100, 0b00000, 0b00100 },
        '|' => .{ 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100 },
        else => .{ 0, 0, 0, 0, 0, 0, 0 },
    };
}

pub fn measureWidth(text: []const u8, scale: f32) f32 {
    if (text.len == 0) return 0;
    return @as(f32, @floatFromInt(text.len)) * 6.0 * scale - scale;
}

pub fn drawText(
    comptime drawRect: anytype,
    renderer: anytype,
    ctx: anytype,
    x: f32,
    y: f32,
    text: []const u8,
    scale: f32,
    r: f32,
    g: f32,
    b: f32,
    a: f32,
) void {
    var cursor_x = x;
    const advance = 6.0 * scale;
    for (text) |ch| {
        if (ch != ' ') {
            const rows = getGlyph(ch);
            for (rows, 0..) |row_bits, row_i| {
                if (row_bits == 0) continue;
                const py = y + @as(f32, @floatFromInt(row_i)) * scale;
                // Merge horizontal contiguous runs into a single quad for extra speed!
                var col: u3 = 0;
                while (col < 5) {
                    const mask: u5 = @as(u5, 1) << (4 - col);
                    if ((row_bits & mask) != 0) {
                        const start_col = col;
                        while (col < 5) {
                            const m2: u5 = @as(u5, 1) << (4 - col);
                            if ((row_bits & m2) == 0) break;
                            col += 1;
                        }
                        const run_len = col - start_col;
                        const px = cursor_x + @as(f32, @floatFromInt(start_col)) * scale;
                        drawRect(renderer, ctx, px, py, @as(f32, @floatFromInt(run_len)) * scale, scale, r, g, b, a);
                    } else {
                        col += 1;
                    }
                }
            }
        }
        cursor_x += advance;
    }
}

pub fn drawTextCentered(
    comptime drawRect: anytype,
    renderer: anytype,
    ctx: anytype,
    center_x: f32,
    y: f32,
    text: []const u8,
    scale: f32,
    r: f32,
    g: f32,
    b: f32,
    a: f32,
) void {
    const w = measureWidth(text, scale);
    drawText(drawRect, renderer, ctx, center_x - w * 0.5, y, text, scale, r, g, b, a);
}

test "bitmap font measures widths and handles lowercase" {
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), measureWidth("", 2.0), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 34.0), measureWidth("USA", 2.0), 0.01);
    try std.testing.expectEqual(getGlyph('A'), getGlyph('a'));
    // Punctuation like apostrophe and equals must render non-empty pixels
    try std.testing.expect(getGlyph('\'')[0] != 0);
    try std.testing.expect(getGlyph('=')[2] != 0);
}
