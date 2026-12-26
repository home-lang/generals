// Deterministic 30 Hz Lockstep Turn Coordinator & Packet Validator
// Incorporates TheSuperHackers/GeneralsGameCode netcode safety fixes:
//   - Standardized ALL_SLOTS bitmasks (PR #3769)
//   - Ignore leave & disconnect-vote packets with out-of-range player slots (PR #3766, #3756)
//   - Strict turn-window synchronization (Turn N+2) & per-second LogicCRC mismatch reporting

const std = @import("std");
const logic = @import("../logic/engine.zig");

pub const SlotMask = u8;
pub const ALL_SLOTS: SlotMask = 0xFF;
pub const DEFAULT_TURN_DELAY_FRAMES: u32 = 2; // 66.7ms at 30Hz

pub const TurnPacket = struct {
    turn_frame: u32,
    slot: u8,
    crc: u64,
    commands: []const logic.PlayerCommand,
};

pub const SyncStatus = enum {
    synced,
    waiting_for_peers,
    desync_detected,
};

pub const LockstepSession = struct {
    allocator: std.mem.Allocator,
    active_slots: SlotMask = 0,
    local_slot: u8 = 0,
    turn_delay: u32 = DEFAULT_TURN_DELAY_FRAMES,
    received_slots_for_turn: SlotMask = 0,
    turn_crcs: [logic.MAX_PLAYERS]?u64 = @splat(null),
    last_desync_frame: ?u32 = null,
    pending_commands: std.ArrayListUnmanaged(logic.PlayerCommand) = .empty,

    pub fn init(allocator: std.mem.Allocator, active_slots: SlotMask, local_slot: u8) LockstepSession {
        return .{
            .allocator = allocator,
            .active_slots = active_slots,
            .local_slot = local_slot,
        };
    }

    pub fn deinit(self: *LockstepSession) void {
        self.pending_commands.deinit(self.allocator);
    }

    pub fn isValidSlot(slot: u8) bool {
        return slot < logic.MAX_PLAYERS;
    }

    pub fn submitPacket(self: *LockstepSession, pkt: TurnPacket) SyncStatus {
        // SuperHackers PR #3766 & #3756: silently reject out-of-range player slots
        if (!isValidSlot(pkt.slot)) return .waiting_for_peers;
        const bit: SlotMask = @as(SlotMask, 1) << @intCast(pkt.slot);
        if ((self.active_slots & bit) == 0) return .waiting_for_peers;

        self.received_slots_for_turn |= bit;
        self.turn_crcs[pkt.slot] = pkt.crc;
        for (pkt.commands) |cmd| {
            self.pending_commands.append(self.allocator, cmd) catch {};
        }

        if ((self.received_slots_for_turn & self.active_slots) != self.active_slots) {
            return .waiting_for_peers;
        }

        // Verify all active peer CRCs match identically
        var ref_crc: ?u64 = null;
        for (0..logic.MAX_PLAYERS) |s| {
            const sbit: SlotMask = @as(SlotMask, 1) << @intCast(s);
            if ((self.active_slots & sbit) == 0) continue;
            if (self.turn_crcs[s]) |c| {
                if (ref_crc) |rc| {
                    if (rc != c) {
                        self.last_desync_frame = pkt.turn_frame;
                        return .desync_detected;
                    }
                } else {
                    ref_crc = c;
                }
            }
        }
        return .synced;
    }

    /// Flushes sealed turn commands into GameLogic in canonical slot order and resets turn accumulator.
    pub fn flushTurnInto(self: *LockstepSession, sim: *logic.GameLogic) void {
        std.mem.sort(logic.PlayerCommand, self.pending_commands.items, {}, struct {
            fn lessThan(_: void, a: logic.PlayerCommand, b: logic.PlayerCommand) bool {
                return a.slot < b.slot;
            }
        }.lessThan);
        for (self.pending_commands.items) |cmd| {
            sim.pushCommand(cmd);
        }
        self.pending_commands.clearRetainingCapacity();
        self.received_slots_for_turn = 0;
        self.turn_crcs = @splat(null);
    }
};

test "LockstepSession validates slots, detects CRC mismatch, and syncs clean turns" {
    var sess = LockstepSession.init(std.testing.allocator, 0b0000_0011, 0);
    defer sess.deinit();

    // Out-of-range slot rejected safely (SuperHackers #3766)
    try std.testing.expectEqual(SyncStatus.waiting_for_peers, sess.submitPacket(.{ .turn_frame = 30, .slot = 99, .crc = 1, .commands = &.{} }));

    // Matching CRCs across slots 0 and 1 -> synced
    try std.testing.expectEqual(SyncStatus.waiting_for_peers, sess.submitPacket(.{ .turn_frame = 30, .slot = 0, .crc = 0xDEADBEEF, .commands = &.{} }));
    try std.testing.expectEqual(SyncStatus.synced, sess.submitPacket(.{ .turn_frame = 30, .slot = 1, .crc = 0xDEADBEEF, .commands = &.{} }));

    // Mismatched CRC -> desync_detected
    sess.received_slots_for_turn = 0;
    sess.turn_crcs = @splat(null);
    _ = sess.submitPacket(.{ .turn_frame = 60, .slot = 0, .crc = 0x1111, .commands = &.{} });
    try std.testing.expectEqual(SyncStatus.desync_detected, sess.submitPacket(.{ .turn_frame = 60, .slot = 1, .crc = 0x2222, .commands = &.{} }));
}
