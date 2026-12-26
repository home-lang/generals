// Full Recursive SAGE INI Block Parser
// Handles EA C&C Generals: Zero Hour + TheSuperHackers Patch 1.04p + ZHE INI syntax:
//   - Top-level & arbitrarily nested `BlockType ... End` trees
//   - `Draw = Type Tag ... End`, `Behavior = Type Tag ... End`, `Body = Type Tag ... End`
//   - `ChildObject Name Parent`, `ObjectReskin Name Base`, `ReplaceModule Tag`, `RemoveModule Tag`, `AddModule`
//   - `#define NAME VALUE` macro substitution & `#include "path"` VFS expansion
//   - `;` and `//` comments (outside quoted strings)

const std = @import("std");
const vfs_mod = @import("../vfs/vfs.zig");

pub const Field = struct {
    key: []const u8,
    value: []const u8,
};

pub const Block = struct {
    kind: []const u8,
    /// Optional header remainder (e.g. "AmericaVehicleHumvee", "W3DTruckDraw ModuleTag_01", "REALLYDAMAGED").
    header: []const u8,
    fields: std.ArrayListUnmanaged(Field) = .empty,
    children: std.ArrayListUnmanaged(*Block) = .empty,

    pub fn firstWord(self: *const Block) []const u8 {
        var it = std.mem.tokenizeAny(u8, self.header, " \t=");
        return it.next() orelse "";
    }

    pub fn secondWord(self: *const Block) []const u8 {
        var it = std.mem.tokenizeAny(u8, self.header, " \t=");
        _ = it.next() orelse return "";
        return it.next() orelse "";
    }

    pub fn getField(self: *const Block, key: []const u8) ?[]const u8 {
        // Last assignment wins (SAGE override convention)
        var i = self.fields.items.len;
        while (i > 0) {
            i -= 1;
            if (std.ascii.eqlIgnoreCase(self.fields.items[i].key, key)) {
                return self.fields.items[i].value;
            }
        }
        return null;
    }
};

pub const Document = struct {
    blocks: std.ArrayListUnmanaged(*Block) = .empty,
    lines_parsed: usize = 0,
    macros_defined: usize = 0,
};

/// Sub-block openers that begin a nested `... End` scope inside another block.
fn isNestedBlockKeyword(word: []const u8) bool {
    const keywords = [_][]const u8{
        "Draw",
        "Body",
        "Behavior",
        "ClientUpdate",
        "ConditionState",
        "DefaultConditionState",
        "TransitionState",
        "AnimationState",
        "IdleAnimationState",
        "ModelConditionState",
        "DefaultModelConditionState",
        "WeaponSet",
        "ArmorSet",
        "Prerequisites",
        "UnitSpecificSounds",
        "UnitSpecificFX",
        "AddModule",
        "ReplaceModule",
        "InheritableModule",
        "OverrideableByLikeKind",
        "FlankingBonus",
        "EngineeringParameters",
        // FXList & ObjectCreationList & ParticleSystem nuggets
        "Sound",
        "ParticleSystem",
        "LightPulse",
        "ViewShake",
        "TerrainScorch",
        "FXListAtBonePos",
        "Tracer",
        "CreateObject",
        "CreateDebris",
        "DeliverPayload",
        "FireWeapon",
        "ApplyRandomForce",
        "Attack",
        "Nugget",
        // ParticleSystem sub-blocks
        "Alpha",
        "Color",
        "Volume",
        "Velocity",
        "BurstDelay",
        "BurstCount",
        "InitialDelay",
        "Lifetime",
        "Size",
        "StartSizeRate",
        "SizeRate",
        "SizeRateDamping",
        "AngleZ",
        "AngularRateZ",
        "AngularDamping",
        "VelocityDamping",
        "Gravity",
        "DriftVelocity",
        // ControlBar / UI sub-blocks
        "ImagePart",
        "AlternateImagePart",
        "BuildVariation",
        "LocomotorSet",
    };
    for (keywords) |kw| {
        if (std.ascii.eqlIgnoreCase(word, kw)) return true;
    }
    return false;
}

/// Some keywords like `ParticleSystem` or `Sound` can be EITHER a key=value field (`ParticleSystem = Foo`)
/// OR a nested sub-block (`ParticleSystem` with no `=` or `Draw = W3DTruckDraw ModuleTag_01`).
fn opensNestedBlock(first_word: []const u8, rest: []const u8) bool {
    if (!isNestedBlockKeyword(first_word)) return false;

    // Module declarations ALWAYS open a nested block even though they contain `=`:
    //   Draw = W3DTruckDraw ModuleTag_01
    //   Body = ActiveBody ModuleTag_02
    //   Behavior = AIUpdateInterface ModuleTag_03
    //   ClientUpdate = AnimatedParticleSysBoneClientUpdate ModuleTag_04
    //   ConditionState = REALLYDAMAGED WEAPONSET_PLAYER_UPGRADE
    //   TransitionState = TRANS_A TRANS_B
    //   AnimationState = MOVING
    //   ModelConditionState = DAMAGED
    const eq_block_openers = [_][]const u8{
        "Draw",
        "Body",
        "Behavior",
        "ClientUpdate",
        "ConditionState",
        "TransitionState",
        "AnimationState",
        "ModelConditionState",
    };
    for (eq_block_openers) |kw| {
        if (std.ascii.eqlIgnoreCase(first_word, kw)) return true;
    }

    // For all others (`WeaponSet`, `ArmorSet`, `Sound`, `ParticleSystem`, `CreateObject`, `AddModule`, `ReplaceModule`, etc.):
    // If there is an `=` right after the keyword (e.g. `Sound = Foo`, `Size = 10 20`), it's a scalar field, NOT a sub-block!
    const trimmed_rest = std.mem.trimStart(u8, rest, " \t");
    if (trimmed_rest.len > 0 and trimmed_rest[0] == '=') return false;
    return true;
}

pub fn stripComments(line: []const u8) []const u8 {
    var in_quotes = false;
    var i: usize = 0;
    while (i < line.len) : (i += 1) {
        if (line[i] == '"') {
            in_quotes = !in_quotes;
        } else if (!in_quotes) {
            if (line[i] == ';') return line[0..i];
            if (line[i] == '/' and i + 1 < line.len and line[i + 1] == '/') return line[0..i];
        }
    }
    return line;
}

pub fn parseInto(
    arena: std.mem.Allocator,
    doc: *Document,
    macros: *std.StringHashMapUnmanaged([]const u8),
    vfs: ?*const vfs_mod.Vfs,
    content: []const u8,
    depth: u8,
) !void {
    if (depth > 8) return;

    var stack: std.ArrayListUnmanaged(*Block) = .empty;
    defer stack.deinit(arena);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw_line| {
        doc.lines_parsed += 1;
        const no_comment = stripComments(raw_line);
        const line = std.mem.trim(u8, no_comment, " \t\r");
        if (line.len == 0) continue;

        // Preprocessor directives: #define / #include
        if (line[0] == '#') {
            var it = std.mem.tokenizeAny(u8, line, " \t");
            const dir = it.next() orelse continue;
            if (std.ascii.eqlIgnoreCase(dir, "#define")) {
                const name = it.next() orelse continue;
                const val = std.mem.trim(u8, it.rest(), " \t");
                try macros.put(arena, try arena.dupe(u8, name), try arena.dupe(u8, val));
                doc.macros_defined += 1;
            } else if (std.ascii.eqlIgnoreCase(dir, "#include")) {
                if (vfs) |fs| {
                    const inc_raw = std.mem.trim(u8, it.rest(), " \t\"'");
                    if (fs.readBigSlice(inc_raw)) |inc_bytes| {
                        try parseInto(arena, doc, macros, vfs, inc_bytes, depth + 1);
                    } else |_| {}
                }
            }
            continue;
        }

        // Split first token and remainder
        var split_idx: usize = 0;
        while (split_idx < line.len and line[split_idx] != ' ' and line[split_idx] != '\t' and line[split_idx] != '=') : (split_idx += 1) {}
        const first = line[0..split_idx];
        const rest = std.mem.trim(u8, line[split_idx..], " \t");

        // Block terminator: `End`
        if (std.ascii.eqlIgnoreCase(first, "End") and rest.len == 0) {
            if (stack.items.len > 0) {
                _ = stack.pop();
            }
            continue;
        }

        if (stack.items.len == 0) {
            // Top-level block opener (e.g. `Object AmericaVehicleHumvee`, `Weapon Foo`, `GameData`)
            const blk = try arena.create(Block);
            blk.* = .{
                .kind = try arena.dupe(u8, first),
                .header = try arena.dupe(u8, rest),
            };
            try doc.blocks.append(arena, blk);
            try stack.append(arena, blk);
            continue;
        }

        const cur = stack.items[stack.items.len - 1];

        // Check for nested sub-block
        if (opensNestedBlock(first, rest)) {
            const clean_hdr = if (rest.len > 0 and rest[0] == '=')
                std.mem.trim(u8, rest[1..], " \t")
            else
                rest;
            const child = try arena.create(Block);
            child.* = .{
                .kind = try arena.dupe(u8, first),
                .header = try arena.dupe(u8, clean_hdr),
            };
            try cur.children.append(arena, child);
            try stack.append(arena, child);
            continue;
        }

        // Key = Value (or space-separated directive like `RemoveModule ModuleTag_01`, `Scale 1.2`)
        var val_str = rest;
        if (val_str.len > 0 and val_str[0] == '=') {
            val_str = std.mem.trim(u8, val_str[1..], " \t");
        }

        // Resolve single-token `#define` macro if value matches a defined macro name
        const resolved = if (macros.get(val_str)) |mval| mval else val_str;

        try cur.fields.append(arena, .{
            .key = try arena.dupe(u8, first),
            .value = try arena.dupe(u8, resolved),
        });
    }
}

test "SAGE INI parser handles nested Object, Draw, ConditionState, #define, and ChildObject" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    var doc = Document{};
    var macros: std.StringHashMapUnmanaged([]const u8) = .empty;
    const src =
        \\#define HUMVEE_COST 700
        \\Object AmericaVehicleHumvee
        \\  Side = America
        \\  BuildCost = HUMVEE_COST
        \\  Draw = W3DTruckDraw ModuleTag_01
        \\    ConditionState = NONE
        \\      Model = AVHUMMER
        \\      Turret = Turret
        \\    End
        \\  End
        \\  Body = ActiveBody ModuleTag_02
        \\    MaxHealth = 240.0
        \\  End
        \\  WeaponSet
        \\    Conditions = None
        \\    Weapon = PRIMARY HumveeGun
        \\  End
        \\End
        \\ChildObject AirF_AmericaVehicleHumvee AmericaVehicleHumvee
        \\  BuildCost = 650
        \\End
    ;
    try parseInto(alloc, &doc, &macros, null, src, 0);

    try std.testing.expectEqual(@as(usize, 2), doc.blocks.items.len);
    const humvee = doc.blocks.items[0];
    try std.testing.expectEqualStrings("Object", humvee.kind);
    try std.testing.expectEqualStrings("AmericaVehicleHumvee", humvee.firstWord());
    try std.testing.expectEqualStrings("700", humvee.getField("BuildCost").?);
    try std.testing.expectEqual(@as(usize, 3), humvee.children.items.len);
    try std.testing.expectEqualStrings("Draw", humvee.children.items[0].kind);
    try std.testing.expectEqualStrings("AVHUMMER", humvee.children.items[0].children.items[0].getField("Model").?);

    const child = doc.blocks.items[1];
    try std.testing.expectEqualStrings("ChildObject", child.kind);
    try std.testing.expectEqualStrings("AirF_AmericaVehicleHumvee", child.firstWord());
    try std.testing.expectEqualStrings("AmericaVehicleHumvee", child.secondWord());
}
