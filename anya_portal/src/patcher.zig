const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Fixed Virtual Address (ImageBase 0x00400000)
// ============================================================================

/// Branch inside `ACT5Q4_Callback13_PlayerStartedGame` (`0x0058B990`) that
/// skips setting `pQuestDataEx->bOpenPortalAfterDone (+0x89) = 1` when the
/// game creator has activated the Halls of Pain waypoint (`LEVEL_HALLSOFPAIN`,
/// Level ID 123) after completing Betrayal of Harrogath.
///
/// Original instruction at `0x0058B9D7`: `jnz 0x0058BAA2` (`0F 85 C5 00 00 00`).
/// Replacing it with 6x `nop` (`90`) lets execution fall through to `0x0058B9DD`
/// so Anya keeps opening the permanent red portal to Nihlathak's Temple.
pub const ADDR_ANYA_PORTAL_WP_JNZ: u32 = 0x0058B9D7;
pub const ORIG_ANYA_PORTAL_WP_JNZ_BYTES: [6]u8 = .{ 0x0F, 0x85, 0xC5, 0x00, 0x00, 0x00 };
pub const PATCHED_ANYA_PORTAL_WP_JNZ_BYTES: [6]u8 = .{ 0x90, 0x90, 0x90, 0x90, 0x90, 0x90 };

/// Verified, idempotent patch controller for the Anya Portal waypoint check
/// across a memory-protection seam.
pub const AnyaPortalPatch = struct {
    applied_by_us: bool = false,

    pub fn isAppliedByUs(self: *const AnyaPortalPatch) bool {
        return self.applied_by_us;
    }

    /// Idempotently NOP the Halls of Pain waypoint jump at
    /// `ADDR_ANYA_PORTAL_WP_JNZ`.
    /// - If already applied by this instance, returns true without touching memory.
    /// - If already patched externally (6x `0x90`), succeeds without writing and
    ///   keeps `applied_by_us = false` so uninstall will not undo an external patch.
    /// - If vanilla (`0F 85 C5 00 00 00`), writes 6x `0x90` and marks ownership.
    /// - If unrecognized bytes are present, refuses to write and returns false.
    pub fn install(self: *AnyaPortalPatch, mem: anytype) bool {
        if (self.applied_by_us) return true;

        var current: [6]u8 = undefined;
        if (!mem.read(ADDR_ANYA_PORTAL_WP_JNZ, &current)) return false;

        if (std.mem.eql(u8, &current, &PATCHED_ANYA_PORTAL_WP_JNZ_BYTES)) {
            return true;
        }
        if (!std.mem.eql(u8, &current, &ORIG_ANYA_PORTAL_WP_JNZ_BYTES)) {
            return false;
        }

        if (!mem.writeExecutable(ADDR_ANYA_PORTAL_WP_JNZ, &PATCHED_ANYA_PORTAL_WP_JNZ_BYTES)) {
            return false;
        }
        self.applied_by_us = true;
        return true;
    }

    /// Restore the original `0F 85 C5 00 00 00` bytes only if this instance
    /// applied the patch and our exact 6x `0x90` bytes are still present.
    /// - If not applied by us, returns true without touching memory.
    /// - If current bytes were modified externally, clears `applied_by_us = false`
    ///   and returns false without clobbering.
    /// - If `read` or `writeExecutable` fails, retains `applied_by_us = true`
    ///   and returns false so a retry can restore the original bytes.
    pub fn uninstall(self: *AnyaPortalPatch, mem: anytype) bool {
        if (!self.applied_by_us) return true;

        var current: [6]u8 = undefined;
        if (!mem.read(ADDR_ANYA_PORTAL_WP_JNZ, &current)) {
            return false;
        }
        if (!std.mem.eql(u8, &current, &PATCHED_ANYA_PORTAL_WP_JNZ_BYTES)) {
            self.applied_by_us = false;
            return false;
        }

        if (!mem.writeExecutable(ADDR_ANYA_PORTAL_WP_JNZ, &ORIG_ANYA_PORTAL_WP_JNZ_BYTES)) {
            return false;
        }
        self.applied_by_us = false;
        return true;
    }
};

// ============================================================================
// Host Unit Tests (In-Memory Adapter at the Memory-Protection Seam)
// ============================================================================

const FakeMemory = struct {
    bytes: [6]u8,
    read_ok: bool = true,
    write_ok: bool = true,
    read_count: usize = 0,
    write_count: usize = 0,

    fn initVanilla() FakeMemory {
        return .{ .bytes = ORIG_ANYA_PORTAL_WP_JNZ_BYTES };
    }

    pub fn read(self: *FakeMemory, addr: u32, out: []u8) bool {
        self.read_count += 1;
        if (!self.read_ok or addr != ADDR_ANYA_PORTAL_WP_JNZ or out.len != 6) return false;
        @memcpy(out, &self.bytes);
        return true;
    }

    pub fn writeExecutable(self: *FakeMemory, addr: u32, data: []const u8) bool {
        if (!self.write_ok or addr != ADDR_ANYA_PORTAL_WP_JNZ or data.len != 6) return false;
        @memcpy(&self.bytes, data);
        self.write_count += 1;
        return true;
    }
};

test "install patches vanilla jnz to 6x nop, reinstall is idempotent, and uninstall round-trips cleanly" {
    var mem = FakeMemory.initVanilla();
    var patch = AnyaPortalPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqualSlices(u8, &PATCHED_ANYA_PORTAL_WP_JNZ_BYTES, &mem.bytes);

    // Repeated install is a no-op and does not re-read or re-write memory.
    const reads_after_install = mem.read_count;
    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isAppliedByUs());
    try std.testing.expectEqual(reads_after_install, mem.read_count);
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    // Uninstall restores vanilla bytes cleanly.
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqualSlices(u8, &ORIG_ANYA_PORTAL_WP_JNZ_BYTES, &mem.bytes);

    // Repeated uninstall is a no-op without touching memory.
    const reads_after_uninstall = mem.read_count;
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(reads_after_uninstall, mem.read_count);
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
}

test "install is idempotent when already patched externally and uninstall leaves external bytes intact" {
    var mem = FakeMemory{ .bytes = PATCHED_ANYA_PORTAL_WP_JNZ_BYTES };
    var patch = AnyaPortalPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);

    const reads_before_uninstall = mem.read_count;
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(reads_before_uninstall, mem.read_count);
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    try std.testing.expectEqualSlices(u8, &PATCHED_ANYA_PORTAL_WP_JNZ_BYTES, &mem.bytes);
}

test "install refuses unrecognized bytes without modifying memory" {
    const unknown = [6]u8{ 0xE9, 0x11, 0x22, 0x33, 0x44, 0x90 };
    var mem = FakeMemory{ .bytes = unknown };
    var patch = AnyaPortalPatch{};

    try std.testing.expect(!patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    try std.testing.expectEqualSlices(u8, &unknown, &mem.bytes);
}

test "install handles read and write failures without claiming ownership" {
    var mem = FakeMemory.initVanilla();
    var patch = AnyaPortalPatch{};

    mem.read_ok = false;
    try std.testing.expect(!patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    try std.testing.expectEqualSlices(u8, &ORIG_ANYA_PORTAL_WP_JNZ_BYTES, &mem.bytes);

    mem.read_ok = true;
    mem.write_ok = false;
    try std.testing.expect(!patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    try std.testing.expectEqualSlices(u8, &ORIG_ANYA_PORTAL_WP_JNZ_BYTES, &mem.bytes);
}

test "uninstall does not clobber externally modified bytes" {
    var mem = FakeMemory.initVanilla();
    var patch = AnyaPortalPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isAppliedByUs());

    // Simulate another module overwriting the patched site before detach.
    const external = [6]u8{ 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC };
    mem.bytes = external;

    try std.testing.expect(!patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqualSlices(u8, &external, &mem.bytes);
}

test "uninstall retains ownership when read or write fails so a retry can restore vanilla bytes" {
    var mem = FakeMemory.initVanilla();
    var patch = AnyaPortalPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isAppliedByUs());

    // Simulate transient read failure on uninstall.
    mem.read_ok = false;
    try std.testing.expect(!patch.uninstall(&mem));
    try std.testing.expect(patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    // Simulate VirtualProtect/write failure on uninstall.
    mem.read_ok = true;
    mem.write_ok = false;
    try std.testing.expect(!patch.uninstall(&mem));
    try std.testing.expect(patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqualSlices(u8, &PATCHED_ANYA_PORTAL_WP_JNZ_BYTES, &mem.bytes);

    // Retry once memory write succeeds.
    mem.write_ok = true;
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqualSlices(u8, &ORIG_ANYA_PORTAL_WP_JNZ_BYTES, &mem.bytes);
}
