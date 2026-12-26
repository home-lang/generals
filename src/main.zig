// Command & Conquer: Generals - Zero Hour (Native macOS Port)
// Grounded in EA SAGE (electronicarts/CnC_Generals_Zero_Hour) + TheSuperHackers/GeneralsGameCode.
// Requires authentic retail Zero Hour .big archives (no fallback prototypes or placeholder assets).

const std = @import("std");

pub const REQUIRED_ZH_ARCHIVES = [_][]const u8{
    "INIZH.big",
    "W3DZH.big",
    "TexturesZH.big",
    "TerrainZH.big",
    "MapsZH.big",
    "AudioZH.big",
    "SpeechZH.big",
    "MusicZH.big",
    "EnglishZH.big",
    "WindowZH.big",
};

pub fn main() void {
    std.debug.print(
        \\Command & Conquer: Generals - Zero Hour (Native SAGE Port)
        \\
        \\Requires genuine retail Zero Hour .big archives (no fallback assets).
        \\Obtain the game via C&C The Ultimate Collection on Steam (https://store.steampowered.com/bundle/39394)
        \\or EA App, as documented in TheSuperHackers/GeneralsGameCode, and point GENERALS_DATA_DIR
        \\(or --data-dir) to the folder containing INIZH.big, W3DZH.big, TexturesZH.big, etc.
        \\
    , .{});
}
