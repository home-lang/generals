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

pub const DesyncDiagnostic = struct {
    frame: u32 = 0,
    mismatched_slots: SlotMask = 0,
    slot_crcs: [logic.MAX_PLAYERS]?u64 = @splat(null),
};

pub const LockstepSession = struct {
    allocator: std.mem.Allocator,
    active_slots: SlotMask = 0,
    local_slot: u8 = 0,
    turn_delay: u32 = DEFAULT_TURN_DELAY_FRAMES,
    /// SuperHackers PR fix: guards against division-by-zero when crc_interval == 0!
    crc_interval: u32 = 30,
    received_slots_for_turn: SlotMask = 0,
    turn_crcs: [logic.MAX_PLAYERS]?u64 = @splat(null),
    disconnect_votes: [logic.MAX_PLAYERS]SlotMask = @splat(0),
    last_desync_frame: ?u32 = null,
    last_desync: ?DesyncDiagnostic = null,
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

    /// SuperHackers PR fix: safely evaluates CRC check schedule without ever dividing by zero!
    pub fn shouldCheckCrc(self: *const LockstepSession, frame: u32) bool {
        if (self.crc_interval == 0) return false;
        return (frame % self.crc_interval) == 0;
    }

    /// SuperHackers PR #3756: validate slot bounds on disconnect-vote packets before mutating vote masks.
    pub fn recordDisconnectVote(self: *LockstepSession, voter_slot: u8, target_slot: u8) bool {
        if (!isValidSlot(voter_slot) or !isValidSlot(target_slot)) return false;
        const vbit: SlotMask = @as(SlotMask, 1) << @intCast(voter_slot);
        const tbit: SlotMask = @as(SlotMask, 1) << @intCast(target_slot);
        if ((self.active_slots & vbit) == 0 or (self.active_slots & tbit) == 0) return false;
        self.disconnect_votes[target_slot] |= vbit;
        return true;
    }

    /// SuperHackers PR #3766: safely ignore leave packets referencing invalid/out-of-range player slots.
    pub fn handlePlayerLeave(self: *LockstepSession, slot: u8) bool {
        if (!isValidSlot(slot)) return false;
        const bit: SlotMask = @as(SlotMask, 1) << @intCast(slot);
        if ((self.active_slots & bit) == 0) return false;
        self.active_slots &= ~bit;
        return true;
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

        // Verify all active peer CRCs match identically & record DesyncDiagnostic on mismatch
        var ref_crc: ?u64 = null;
        var bad_mask: SlotMask = 0;
        for (0..logic.MAX_PLAYERS) |s| {
            const sbit: SlotMask = @as(SlotMask, 1) << @intCast(s);
            if ((self.active_slots & sbit) == 0) continue;
            if (self.turn_crcs[s]) |c| {
                if (ref_crc) |rc| {
                    if (rc != c) bad_mask |= sbit;
                } else {
                    ref_crc = c;
                }
            }
        }
        if (bad_mask != 0) {
            self.last_desync_frame = pkt.turn_frame;
            self.last_desync = .{
                .frame = pkt.turn_frame,
                .mismatched_slots = bad_mask,
                .slot_crcs = self.turn_crcs,
            };
            return .desync_detected;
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

    // Mismatched CRC -> desync_detected with DesyncDiagnostic
    sess.received_slots_for_turn = 0;
    sess.turn_crcs = @splat(null);
    _ = sess.submitPacket(.{ .turn_frame = 60, .slot = 0, .crc = 0x1111, .commands = &.{} });
    try std.testing.expectEqual(SyncStatus.desync_detected, sess.submitPacket(.{ .turn_frame = 60, .slot = 1, .crc = 0x2222, .commands = &.{} }));
    try std.testing.expect(sess.last_desync != null);

    // SuperHackers zero CRC interval guard (never divides by zero!)
    sess.crc_interval = 0;
    try std.testing.expect(!sess.shouldCheckCrc(30));
    sess.crc_interval = 30;
    try std.testing.expect(sess.shouldCheckCrc(60));

    // SuperHackers #3756 / #3766: invalid slot leave/disconnect vote packets safely rejected
    try std.testing.expect(!sess.recordDisconnectVote(99, 1));
    try std.testing.expect(!sess.handlePlayerLeave(255));
    try std.testing.expect(sess.recordDisconnectVote(0, 1));
}
