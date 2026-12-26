// SAGE Engine Root Module (C&C Generals: Zero Hour Native Port)
pub const math = @import("math.zig");
pub const config = @import("config.zig");
pub const vfs = struct {
    pub const big = @import("vfs/big.zig");
    pub const refpack = @import("vfs/refpack.zig");
    pub const fs = @import("vfs/vfs.zig");
    pub const Vfs = fs.Vfs;
    pub const BigArchive = big.BigArchive;
};
pub const ini = struct {
    pub const csf = @import("ini/csf.zig");
    pub const parser = @import("ini/parser.zig");
    pub const registry = @import("ini/registry.zig");
    pub const Registry = registry.Registry;
    pub const StringTable = csf.StringTable;
};
pub const map = struct {
    pub const reader = @import("map/reader.zig");
    pub const MapData = reader.MapData;
    pub const parse = reader.parse;
};
pub const gfx = struct {
    pub const w3d = @import("gfx/w3d.zig");
    pub const texture = @import("gfx/texture.zig");
    pub const camera = @import("gfx/camera.zig");
    pub const terrain_mesh = @import("gfx/terrain_mesh.zig");
    pub const asset_cache = @import("gfx/asset_cache.zig");
};
pub const audio = struct {
    pub const engine = @import("audio/engine.zig");
    pub const AudioEngine = engine.AudioEngine;
};
pub const logic = struct {
    pub const pathfinder = @import("logic/pathfinder.zig");
    pub const engine = @import("logic/engine.zig");
    pub const replay = @import("logic/replay.zig");
    pub const GameLogic = engine.GameLogic;
    pub const FactionKind = engine.FactionKind;
    pub const GeneralKind = engine.GeneralKind;
};
pub const ui = struct {
    pub const wnd_parser = @import("ui/wnd_parser.zig");
};
pub const net = struct {
    pub const lockstep = @import("net/lockstep.zig");
};

test {
    _ = math;
    _ = config;
    _ = vfs.big;
    _ = vfs.refpack;
    _ = vfs.fs;
    _ = ini.csf;
    _ = ini.parser;
    _ = map.reader;
    _ = gfx.w3d;
    _ = gfx.texture;
    _ = gfx.camera;
    _ = gfx.terrain_mesh;
    _ = logic.pathfinder;
    _ = logic.replay;
    _ = ui.wnd_parser;
    _ = net.lockstep;
}
