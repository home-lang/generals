// SAGE Engine Root Module (C&C Generals: Zero Hour Port)
pub const math = @import("math.zig");
pub const config = @import("config.zig");
pub const vfs = struct {
    pub const big = @import("vfs/big.zig");
    pub const refpack = @import("vfs/refpack.zig");
    pub const fs = @import("vfs/vfs.zig");
    pub const Vfs = fs.Vfs;
    pub const BigArchive = big.BigArchive;
};

test {
    _ = math;
    _ = config;
    _ = vfs.big;
    _ = vfs.refpack;
    _ = vfs.fs;
}
