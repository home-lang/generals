// SAGE Virtual File System (BIGF/BIG4 + Loose Overrides + Case-Insensitive Cache)
// Incorporates TheSuperHackers/GeneralsGameCode improvements:
//   - Multiple -mod .big files loaded BEFORE base game .big files (PR #3796)
//   - Multiple -dataDir directory overrides (PR #3534)
//   - Priority-ordered archive registration where higher-priority entries win (PR #3571)
//   - O(1) case-insensitive normalized path & basename existence hash cache (macOS/Linux)
//   - Zero fallback placeholders: fails fast if no authentic .big archives are mounted.

const std = @import("std");
const big = @import("big.zig");
const refpack = @import("refpack.zig");

pub const BigArchive = big.BigArchive;
pub const BigEntry = big.Entry;

pub const Error = error{
    NoBigArchivesFound,
    FileNotFound,
    InvalidPath,
    OutOfMemory,
};

pub const FileSource = union(enum) {
    big_entry: struct {
        archive_index: u32,
        entry_index: u32,
    },
    loose_file: []u8,
};

pub const AssetStats = struct {
    archives_mounted: usize = 0,
    total_files: usize = 0,
    ini_files: usize = 0,
    w3d_files: usize = 0,
    dds_files: usize = 0,
    tga_files: usize = 0,
    map_files: usize = 0,
    wav_files: usize = 0,
    mp3_files: usize = 0,
    wnd_files: usize = 0,
    csf_files: usize = 0,
    str_files: usize = 0,
    other_files: usize = 0,
};

pub const MountOptions = struct {
    /// Explicit -mod .big archive paths (loaded BEFORE base directory .big files per SuperHackers #3796).
    mod_archives: []const []const u8 = &.{},
    /// Explicit -dataDir / --data-dir directories scanned in priority order (SuperHackers #3534).
    data_dirs: []const []const u8 = &.{},
    /// Optional loose override directory (e.g. Patch104pZH unpacked folder).
    loose_override_dirs: []const []const u8 = &.{},
};

pub const Vfs = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    archives: std.ArrayListUnmanaged(BigArchive) = .empty,
    /// Normalized lowercase forward-slash full path -> FileSource (first registered wins).
    path_index: std.StringHashMapUnmanaged(FileSource) = .empty,
    /// Normalized lowercase basename (e.g. "avhummer.w3d") -> FileSource for fast W3D/texture lookup.
    basename_index: std.StringHashMapUnmanaged(FileSource) = .empty,
    /// Owned normalized keys for deterministic cleanup.
    owned_keys: std.ArrayListUnmanaged([]u8) = .empty,
    /// Owned loose file paths for cleanup.
    owned_loose_paths: std.ArrayListUnmanaged([]u8) = .empty,
    /// Directories that actually contributed .big archives.
    mounted_dirs: std.ArrayListUnmanaged([]u8) = .empty,
    stats: AssetStats = .{},

    pub fn init(allocator: std.mem.Allocator, io: std.Io) Vfs {
        return .{
            .allocator = allocator,
            .io = io,
        };
    }

    pub fn deinit(self: *Vfs) void {
        for (self.archives.items) |*a| a.deinit();
        self.archives.deinit(self.allocator);
        for (self.owned_keys.items) |k| self.allocator.free(k);
        self.owned_keys.deinit(self.allocator);
        for (self.owned_loose_paths.items) |p| self.allocator.free(p);
        self.owned_loose_paths.deinit(self.allocator);
        for (self.mounted_dirs.items) |d| self.allocator.free(d);
        self.mounted_dirs.deinit(self.allocator);
        self.path_index.deinit(self.allocator);
        self.basename_index.deinit(self.allocator);
    }

    /// Normalize SAGE path: backslash -> forward slash, trim leading slashes, ASCII lowercase.
    pub fn normalizePathAlloc(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
        var start: usize = 0;
        while (start < raw.len and (raw[start] == '/' or raw[start] == '\\')) : (start += 1) {}
        const trimmed = raw[start..];
        const out = try allocator.alloc(u8, trimmed.len);
        for (trimmed, 0..) |ch, i| {
            out[i] = if (ch == '\\') '/' else std.ascii.toLower(ch);
        }
        return out;
    }

    fn normalizeIntoBuf(buf: []u8, raw: []const u8) ?[]const u8 {
        var start: usize = 0;
        while (start < raw.len and (raw[start] == '/' or raw[start] == '\\')) : (start += 1) {}
        const trimmed = raw[start..];
        if (trimmed.len > buf.len) return null;
        for (trimmed, 0..) |ch, i| {
            buf[i] = if (ch == '\\') '/' else std.ascii.toLower(ch);
        }
        return buf[0..trimmed.len];
    }

    fn basenameOf(norm_path: []const u8) []const u8 {
        if (std.mem.lastIndexOfScalar(u8, norm_path, '/')) |slash| {
            return norm_path[slash + 1 ..];
        }
        return norm_path;
    }

    fn countExtension(self: *Vfs, norm_path: []const u8) void {
        self.stats.total_files += 1;
        if (std.mem.endsWith(u8, norm_path, ".ini")) {
            self.stats.ini_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".w3d")) {
            self.stats.w3d_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".dds")) {
            self.stats.dds_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".tga")) {
            self.stats.tga_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".map")) {
            self.stats.map_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".wav")) {
            self.stats.wav_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".mp3")) {
            self.stats.mp3_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".wnd")) {
            self.stats.wnd_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".csf")) {
            self.stats.csf_files += 1;
        } else if (std.mem.endsWith(u8, norm_path, ".str")) {
            self.stats.str_files += 1;
        } else {
            self.stats.other_files += 1;
        }
    }

    fn registerEntry(self: *Vfs, raw_path: []const u8, source: FileSource) !void {
        const norm = try normalizePathAlloc(self.allocator, raw_path);
        const gop = try self.path_index.getOrPut(self.allocator, norm);
        if (gop.found_existing) {
            // Higher-priority archive already registered this path (SuperHackers #3571 / #3796)
            self.allocator.free(norm);
            return;
        }
        gop.value_ptr.* = source;
        try self.owned_keys.append(self.allocator, norm);
        self.countExtension(norm);

        const base = basenameOf(norm);
        if (base.len > 0) {
            const bgop = try self.basename_index.getOrPut(self.allocator, base);
            if (!bgop.found_existing) {
                bgop.value_ptr.* = source;
            }
        }
    }

    /// Mount a single .big archive file. Earlier calls take higher override priority.
    pub fn mountBigArchive(self: *Vfs, big_path: []const u8) !usize {
        var archive = try BigArchive.openFile(self.allocator, self.io, big_path);
        errdefer archive.deinit();

        const arch_idx: u32 = @intCast(self.archives.items.len);
        const count = archive.entries.len;
        try self.archives.append(self.allocator, archive);
        self.stats.archives_mounted += 1;

        const stored = &self.archives.items[arch_idx];
        for (stored.entries, 0..) |entry, eidx| {
            try self.registerEntry(entry.raw_path, .{
                .big_entry = .{
                    .archive_index = arch_idx,
                    .entry_index = @intCast(eidx),
                },
            });
        }
        return count;
    }

    /// Scan a directory for all *.big files sorted alphabetically (matching SAGE Win32BIGFileSystem).
    /// Returns number of .big archives mounted from `dir_path`.
    pub fn mountBigDirectory(self: *Vfs, dir_path: []const u8) !usize {
        var dir = std.Io.Dir.openDirAbsolute(self.io, dir_path, .{ .iterate = true }) catch |err| switch (err) {
            error.FileNotFound, error.NotDir, error.AccessDenied => return 0,
            else => return err,
        };
        defer dir.close(self.io);

        var names: std.ArrayListUnmanaged([]u8) = .empty;
        defer {
            for (names.items) |n| self.allocator.free(n);
            names.deinit(self.allocator);
        }

        var it = dir.iterate();
        while (try it.next(self.io)) |ent| {
            if (ent.kind != .file and ent.kind != .sym_link) continue;
            if (ent.name.len < 4) continue;
            const ext = ent.name[ent.name.len - 4 ..];
            if (std.ascii.eqlIgnoreCase(ext, ".big")) {
                try names.append(self.allocator, try self.allocator.dupe(u8, ent.name));
            }
        }

        if (names.items.len == 0) return 0;

        // Sort case-insensitively ascending so '!' mod archives (!ZHE8*, !Patch*) load BEFORE base archives.
        std.mem.sort([]u8, names.items, {}, struct {
            fn lessThan(_: void, a: []u8, b: []u8) bool {
                return std.ascii.lessThanIgnoreCase(a, b);
            }
        }.lessThan);

        var mounted: usize = 0;
        for (names.items) |name| {
            const full = try std.fs.path.join(self.allocator, &.{ dir_path, name });
            defer self.allocator.free(full);
            _ = self.mountBigArchive(full) catch continue;
            mounted += 1;
        }

        if (mounted > 0) {
            try self.mounted_dirs.append(self.allocator, try self.allocator.dupe(u8, dir_path));
        }
        return mounted;
    }

    /// Auto-discover and mount Zero Hour .big archives from explicit options or well-known macOS locations.
    pub fn mountStandard(
        self: *Vfs,
        opts: MountOptions,
        home_dir: ?[]const u8,
        env_data_dir: ?[]const u8,
        saved_config_dir: ?[]const u8,
    ) !void {
        // 1. Explicit -mod .big archives always take highest priority (SuperHackers #3796).
        for (opts.mod_archives) |mod_path| {
            _ = try self.mountBigArchive(mod_path);
        }

        // 2. Explicit --data-dir / -dataDir directories (SuperHackers #3534).
        for (opts.data_dirs) |d| {
            _ = try self.mountBigDirectory(d);
        }

        // 3. GENERALS_DATA_DIR environment variable.
        if (env_data_dir) |d| {
            if (d.len > 0) _ = try self.mountBigDirectory(d);
        }

        // 4. Saved user config data_dir (if nothing mounted yet).
        if (self.stats.archives_mounted == 0) {
            if (saved_config_dir) |d| {
                if (d.len > 0) _ = try self.mountBigDirectory(d);
            }
        }

        // 5. Well-known macOS default locations (only scan until first valid Zero Hour directory is found).
        if (self.stats.archives_mounted == 0) {
            if (home_dir) |home| {
                const suffixes = [_][]const u8{
                    "Library/Application Support/Steam/steamapps/common/Command & Conquer Generals - Zero Hour",
                    "Library/Application Support/GeneralsZeroHour/Data",
                    "Downloads/ZHE_BIG100a",
                    "Games/GeneralsZH",
                };
                for (suffixes) |rel| {
                    const cand = try std.fs.path.join(self.allocator, &.{ home, rel });
                    defer self.allocator.free(cand);
                    const count = try self.mountBigDirectory(cand);
                    if (count > 0) break;
                }
            }
        }

        if (self.stats.archives_mounted == 0) {
            return Error.NoBigArchivesFound;
        }
    }

    pub fn exists(self: *const Vfs, path: []const u8) bool {
        var buf: [512]u8 = undefined;
        const norm = normalizeIntoBuf(&buf, path) orelse return false;
        return self.path_index.contains(norm) or self.basename_index.contains(basenameOf(norm));
    }

    /// Zero-copy slice into an mmap'd .big archive entry (exact normalized path first, then basename fallback).
    pub fn readBigSlice(self: *const Vfs, path: []const u8) Error![]const u8 {
        var buf: [512]u8 = undefined;
        const norm = normalizeIntoBuf(&buf, path) orelse return Error.InvalidPath;
        const src = self.path_index.get(norm) orelse
            self.basename_index.get(basenameOf(norm)) orelse
            return Error.FileNotFound;

        return switch (src) {
            .big_entry => |be| {
                const arch = &self.archives.items[be.archive_index];
                return arch.entryBytes(arch.entries[be.entry_index]);
            },
            .loose_file => Error.FileNotFound,
        };
    }

    /// Reads an entry and automatically decompresses EA "EAR\0" RefPack payloads if present.
    /// Caller owns the returned slice.
    pub fn readAlloc(self: *const Vfs, allocator: std.mem.Allocator, path: []const u8) ![]u8 {
        const raw = try self.readBigSlice(path);
        if (refpack.isEarCompressed(raw)) {
            return refpack.decompressEar(allocator, raw);
        }
        return allocator.dupe(u8, raw);
    }

    /// Returns a deterministically sorted list of normalized paths matching `prefix` and `ext` (both lowercase).
    /// Returned slices point into Vfs-owned keys; caller frees only the outer slice.
    pub fn listMatching(
        self: *const Vfs,
        allocator: std.mem.Allocator,
        prefix: []const u8,
        ext: []const u8,
    ) ![][]const u8 {
        var list: std.ArrayListUnmanaged([]const u8) = .empty;
        errdefer list.deinit(allocator);

        for (self.owned_keys.items) |key| {
            if (prefix.len > 0 and !std.mem.startsWith(u8, key, prefix)) continue;
            if (ext.len > 0 and !std.mem.endsWith(u8, key, ext)) continue;
            try list.append(allocator, key);
        }

        std.mem.sort([]const u8, list.items, {}, struct {
            fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                return std.mem.order(u8, a, b) == .lt;
            }
        }.lessThan);

        return list.toOwnedSlice(allocator);
    }
};

test "Vfs path normalization is case-insensitive and slash-agnostic" {
    const a = try Vfs.normalizePathAlloc(std.testing.allocator, "\\Data\\INI\\Object\\AmericaVehicle.INI");
    defer std.testing.allocator.free(a);
    try std.testing.expectEqualStrings("data/ini/object/americavehicle.ini", a);
}
