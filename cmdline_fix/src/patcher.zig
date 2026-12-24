const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Fixed Virtual Address (ImageBase 0x00400000)
// ============================================================================

/// Blizzard's 256-byte command line assertion (`jl +0x1F` -> `jmp +0x1F`).
/// When multiple plugins are passed via `--loaddll`, the command line can
/// exceed 256 bytes and trigger a fatal halt before WinMain unless bypassed.
pub const ADDR_CMDLINE_ASSERT: u32 = 0x00405755;
pub const ORIG_CMDLINE_ASSERT_BYTES: [2]u8 = .{ 0x7C, 0x1F };
pub const PATCHED_CMDLINE_ASSERT_BYTES: [2]u8 = .{ 0xEB, 0x1F };

/// Verified, idempotent patch controller for Blizzard's 256-byte command line
/// assertion across a memory-protection seam.
pub const CmdlineAssertPatch = struct {
    applied_by_us: bool = false,

    pub fn isAppliedByUs(self: *const CmdlineAssertPatch) bool {
        return self.applied_by_us;
    }

    /// Idempotently bypass the assertion at `ADDR_CMDLINE_ASSERT`.
    /// - If already patched (`EB 1F`), succeeds without writing and does not
    ///   claim ownership (so uninstall will not undo another plugin's patch).
    /// - If vanilla (`7C 1F`), writes `EB 1F` and marks ownership.
    /// - If unrecognized bytes are present, refuses to write and returns false.
    pub fn install(self: *CmdlineAssertPatch, mem: anytype) bool {
        if (self.applied_by_us) return true;

        var current: [2]u8 = undefined;
        if (!mem.read(ADDR_CMDLINE_ASSERT, &current)) return false;

        if (std.mem.eql(u8, &current, &PATCHED_CMDLINE_ASSERT_BYTES)) {
            return true;
        }
        if (!std.mem.eql(u8, &current, &ORIG_CMDLINE_ASSERT_BYTES)) {
            return false;
        }

        if (!mem.writeExecutable(ADDR_CMDLINE_ASSERT, &PATCHED_CMDLINE_ASSERT_BYTES)) {
            return false;
        }
        self.applied_by_us = true;
        return true;
    }

    /// Restore the original `7C 1F` bytes only if this instance applied the
    /// patch and our exact `EB 1F` bytes are still present.
    /// - If not applied by us, returns true without touching memory.
    /// - If current bytes were modified externally, clears `applied_by_us = false`
    ///   and returns false without clobbering.
    /// - If `read` or `writeExecutable` fails, retains `applied_by_us = true`
    ///   and returns false so a retry can restore the original bytes.
    pub fn uninstall(self: *CmdlineAssertPatch, mem: anytype) bool {
        if (!self.applied_by_us) return true;

        var current: [2]u8 = undefined;
        if (!mem.read(ADDR_CMDLINE_ASSERT, &current)) {
            return false;
        }
        if (!std.mem.eql(u8, &current, &PATCHED_CMDLINE_ASSERT_BYTES)) {
            self.applied_by_us = false;
            return false;
        }

        if (!mem.writeExecutable(ADDR_CMDLINE_ASSERT, &ORIG_CMDLINE_ASSERT_BYTES)) {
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
    bytes: [2]u8,
    read_ok: bool = true,
    write_ok: bool = true,
    write_count: usize = 0,

    fn initVanilla() FakeMemory {
        return .{ .bytes = ORIG_CMDLINE_ASSERT_BYTES };
    }

    pub fn read(self: *FakeMemory, addr: u32, out: []u8) bool {
        if (!self.read_ok or addr != ADDR_CMDLINE_ASSERT or out.len != 2) return false;
        @memcpy(out, &self.bytes);
        return true;
    }

    pub fn writeExecutable(self: *FakeMemory, addr: u32, data: []const u8) bool {
        if (!self.write_ok or addr != ADDR_CMDLINE_ASSERT or data.len != 2) return false;
        @memcpy(&self.bytes, data);
        self.write_count += 1;
        return true;
    }
};

test "install patches vanilla 7C 1F to EB 1F and uninstall restores 7C 1F" {
    var mem = FakeMemory.initVanilla();
    var patch = CmdlineAssertPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqualSlices(u8, &PATCHED_CMDLINE_ASSERT_BYTES, &mem.bytes);

    // Repeated install is a no-op.
    try std.testing.expect(patch.install(&mem));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    // Uninstall restores vanilla bytes cleanly.
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqualSlices(u8, &ORIG_CMDLINE_ASSERT_BYTES, &mem.bytes);
}

test "install is idempotent when already patched externally and uninstall leaves it intact" {
    var mem = FakeMemory{ .bytes = PATCHED_CMDLINE_ASSERT_BYTES };
    var patch = CmdlineAssertPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);

    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    try std.testing.expectEqualSlices(u8, &PATCHED_CMDLINE_ASSERT_BYTES, &mem.bytes);
}

test "install refuses unrecognized bytes without modifying memory" {
    var mem = FakeMemory{ .bytes = .{ 0x90, 0x90 } };
    var patch = CmdlineAssertPatch{};

    try std.testing.expect(!patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x90, 0x90 }, &mem.bytes);
}

test "install and uninstall handle memory failures and external modification safely" {
    var mem = FakeMemory.initVanilla();
    var patch = CmdlineAssertPatch{};

    mem.read_ok = false;
    try std.testing.expect(!patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());

    mem.read_ok = true;
    mem.write_ok = false;
    try std.testing.expect(!patch.install(&mem));
    try std.testing.expect(!patch.isAppliedByUs());

    mem.write_ok = true;
    try std.testing.expect(patch.install(&mem));
    // Simulate another module overwriting the bytes before detach.
    mem.bytes = .{ 0xCC, 0xCC };
    try std.testing.expect(!patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xCC, 0xCC }, &mem.bytes);
}

test "uninstall retains ownership when read or write fails so a retry can restore vanilla bytes" {
    var mem = FakeMemory.initVanilla();
    var patch = CmdlineAssertPatch{};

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
    try std.testing.expectEqualSlices(u8, &PATCHED_CMDLINE_ASSERT_BYTES, &mem.bytes);

    // Retry once memory write succeeds.
    mem.write_ok = true;
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isAppliedByUs());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqualSlices(u8, &ORIG_CMDLINE_ASSERT_BYTES, &mem.bytes);
}
