const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Fixed Virtual Addresses (ImageBase 0x00400000)
// ============================================================================

/// Blizzard's 256-byte command line assertion (`jl +0x1F` -> `jmp +0x1F`).
pub const ADDR_CMDLINE_ASSERT: u32 = 0x00405755;
pub const ORIG_CMDLINE_ASSERT_BYTES: [2]u8 = .{ 0x7C, 0x1F };
pub const PATCHED_CMDLINE_ASSERT_BYTES: [2]u8 = .{ 0xEB, 0x1F };

/// Call site inside 0x00594140 (Cow Portal Handler): `call 0x0065C310 (testQuestBit)`.
pub const ADDR_COW_PORTAL_CHECK_CALL: u32 = 0x00594174;
/// Call site inside 0x00593E40 (Cow Level Party Notification): `call 0x0065C360 (setQuestBit)`.
pub const ADDR_COW_KING_PARTY_SET_CALL: u32 = 0x00593E5E;
/// Call site inside 0x00593E70 (Cow King Killer Death Callback): `call 0x0065C360 (setQuestBit)`.
pub const ADDR_COW_KING_KILLER_SET_CALL: u32 = 0x00593EF6;

/// Vanilla 1.14d quest bit helpers (`__stdcall(pQuestData, questId, bit)`).
pub const ADDR_TEST_QUEST_BIT: u32 = 0x0065C310;
pub const ADDR_SET_QUEST_BIT: u32 = 0x0065C360;
pub const ADDR_CLEAR_QUEST_BIT: u32 = 0x0065C3A0;

/// Encode a 32-bit x86 `CALL rel32` instruction using wrapping unsigned
/// arithmetic so high DLL base addresses (>= 0x80000000 under Wine/LAA) never
/// overflow under `ReleaseSafe`.
pub fn encodeRel32Call(call_site: u32, target: u32) [5]u8 {
    const rel: u32 = target -% call_site -% 5;
    var out: [5]u8 = undefined;
    out[0] = 0xE8;
    std.mem.writeInt(u32, out[1..5], rel, .little);
    return out;
}

/// Decode the target virtual address of a 5-byte x86 `CALL rel32` instruction.
pub fn decodeRel32CallTarget(call_site: u32, instr: [5]u8) ?u32 {
    if (instr[0] != 0xE8) return null;
    const rel = std.mem.readInt(u32, instr[1..5], .little);
    return call_site +% 5 +% rel;
}

comptime {
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_COW_PORTAL_CHECK_CALL, ADDR_TEST_QUEST_BIT), &[_]u8{ 0xE8, 0x97, 0x81, 0x0C, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_COW_KING_PARTY_SET_CALL, ADDR_SET_QUEST_BIT), &[_]u8{ 0xE8, 0xFD, 0x84, 0x0C, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_COW_KING_KILLER_SET_CALL, ADDR_SET_QUEST_BIT), &[_]u8{ 0xE8, 0x65, 0x84, 0x0C, 0x00 }));
}

/// Idempotently bypass Blizzard's 256-byte command line assertion at 0x00405755.
/// Succeeds without rewriting if another plugin already patched it; refuses to
/// modify unrecognized bytes.
pub fn patchCommandLineAssert(mem: anytype) bool {
    var current: [2]u8 = undefined;
    if (!mem.read(ADDR_CMDLINE_ASSERT, &current)) return false;
    if (std.mem.eql(u8, &current, &PATCHED_CMDLINE_ASSERT_BYTES)) return true;
    if (!std.mem.eql(u8, &current, &ORIG_CMDLINE_ASSERT_BYTES)) return false;
    return mem.writeExecutable(ADDR_CMDLINE_ASSERT, &PATCHED_CMDLINE_ASSERT_BYTES);
}

pub const HookTargets = struct {
    check_hook: u32,
    set_hook: u32,
};

const CallSiteSpec = struct {
    addr: u32,
    expected_vanilla_target: u32,
};

const CALL_SITE_SPECS = [_]CallSiteSpec{
    .{ .addr = ADDR_COW_PORTAL_CHECK_CALL, .expected_vanilla_target = ADDR_TEST_QUEST_BIT },
    .{ .addr = ADDR_COW_KING_PARTY_SET_CALL, .expected_vanilla_target = ADDR_SET_QUEST_BIT },
    .{ .addr = ADDR_COW_KING_KILLER_SET_CALL, .expected_vanilla_target = ADDR_SET_QUEST_BIT },
};

const HookSlot = struct {
    addr: u32 = 0,
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    installed: bool = false,
};

/// Manages installation, rollback, and safe restoration of all 3 Cow Portal
/// call-site hooks across a memory-protection seam.
pub const CowPortalHooks = struct {
    slots: [CALL_SITE_SPECS.len]HookSlot = [_]HookSlot{.{}} ** CALL_SITE_SPECS.len,
    installed_count: usize = 0,

    pub fn isInstalled(self: *const CowPortalHooks) bool {
        return self.installed_count == CALL_SITE_SPECS.len;
    }

    /// Two-phase install:
    /// 1. Verify all 3 call sites match vanilla 1.14d bytes before writing anything.
    /// 2. Patch all 3 sites; if any write fails, roll back already-patched sites.
    pub fn install(self: *CowPortalHooks, mem: anytype, targets: HookTargets) bool {
        if (self.isInstalled()) return true;
        if (self.installed_count != 0) return false;

        const hook_addrs = [CALL_SITE_SPECS.len]u32{
            targets.check_hook,
            targets.set_hook,
            targets.set_hook,
        };

        var captured: [CALL_SITE_SPECS.len][5]u8 = undefined;
        for (CALL_SITE_SPECS, 0..) |spec, i| {
            if (!mem.read(spec.addr, &captured[i])) return false;
            const expected = encodeRel32Call(spec.addr, spec.expected_vanilla_target);
            if (!std.mem.eql(u8, &captured[i], &expected)) return false;
        }

        var written: usize = 0;
        for (CALL_SITE_SPECS, 0..) |spec, i| {
            const patched = encodeRel32Call(spec.addr, hook_addrs[i]);
            if (!mem.writeExecutable(spec.addr, &patched)) {
                self.rollback(mem, written);
                return false;
            }
            self.slots[i] = .{
                .addr = spec.addr,
                .orig_bytes = captured[i],
                .patched_bytes = patched,
                .installed = true,
            };
            written += 1;
        }

        self.installed_count = written;
        return true;
    }

    /// Restore each installed call site only if our exact patched bytes are
    /// still present (prevents clobbering hooks chained by other plugins).
    /// Slots whose restore write fails remain marked installed so a retry can
    /// restore them.
    pub fn uninstall(self: *CowPortalHooks, mem: anytype) bool {
        if (self.installed_count == 0) return true;

        var all_restored = true;
        var remaining_installed: usize = 0;
        var i: usize = CALL_SITE_SPECS.len;
        while (i > 0) {
            i -= 1;
            if (!self.slots[i].installed) continue;

            var current: [5]u8 = undefined;
            const still_ours = mem.read(self.slots[i].addr, &current) and
                std.mem.eql(u8, &current, &self.slots[i].patched_bytes);

            if (still_ours) {
                if (mem.writeExecutable(self.slots[i].addr, &self.slots[i].orig_bytes)) {
                    self.slots[i].installed = false;
                } else {
                    all_restored = false;
                    remaining_installed += 1;
                }
            } else {
                // Another plugin modified this site after us; do not clobber it.
                all_restored = false;
                self.slots[i].installed = false;
            }
        }

        self.installed_count = remaining_installed;
        return all_restored;
    }

    fn rollback(self: *CowPortalHooks, mem: anytype, count: usize) void {
        var i: usize = count;
        while (i > 0) {
            i -= 1;
            if (self.slots[i].installed) {
                _ = mem.writeExecutable(self.slots[i].addr, &self.slots[i].orig_bytes);
                self.slots[i].installed = false;
            }
        }
        self.installed_count = 0;
    }
};

// ============================================================================
// Host Unit Tests (In-Memory Adapter at the Memory-Protection Seam)
// ============================================================================

const FakeSegment = struct {
    addr: u32,
    len: usize,
    data: [5]u8 = [_]u8{0} ** 5,
};

const FakeMemory = struct {
    segments: [4]FakeSegment,
    write_count: usize = 0,
    fail_on_write_index: ?usize = null,

    fn initVanilla() FakeMemory {
        var mem = FakeMemory{
            .segments = .{
                .{ .addr = ADDR_CMDLINE_ASSERT, .len = 2 },
                .{ .addr = ADDR_COW_PORTAL_CHECK_CALL, .len = 5 },
                .{ .addr = ADDR_COW_KING_PARTY_SET_CALL, .len = 5 },
                .{ .addr = ADDR_COW_KING_KILLER_SET_CALL, .len = 5 },
            },
        };
        @memcpy(mem.segments[0].data[0..2], &ORIG_CMDLINE_ASSERT_BYTES);
        mem.segments[1].data = encodeRel32Call(ADDR_COW_PORTAL_CHECK_CALL, ADDR_TEST_QUEST_BIT);
        mem.segments[2].data = encodeRel32Call(ADDR_COW_KING_PARTY_SET_CALL, ADDR_SET_QUEST_BIT);
        mem.segments[3].data = encodeRel32Call(ADDR_COW_KING_KILLER_SET_CALL, ADDR_SET_QUEST_BIT);
        return mem;
    }

    fn find(self: *FakeMemory, addr: u32, len: usize) ?*FakeSegment {
        for (&self.segments) |*seg| {
            if (seg.addr == addr and seg.len == len) return seg;
        }
        return null;
    }

    pub fn read(self: *FakeMemory, addr: u32, out: []u8) bool {
        const seg = self.find(addr, out.len) orelse return false;
        @memcpy(out, seg.data[0..out.len]);
        return true;
    }

    pub fn writeExecutable(self: *FakeMemory, addr: u32, bytes: []const u8) bool {
        if (self.fail_on_write_index) |fail_idx| {
            if (self.write_count == fail_idx) {
                self.write_count += 1;
                return false;
            }
        }
        const seg = self.find(addr, bytes.len) orelse return false;
        @memcpy(seg.data[0..bytes.len], bytes);
        self.write_count += 1;
        return true;
    }
};

test "encodeRel32Call handles high addresses above 0x80000000 without overflow" {
    const cases = [_]struct { site: u32, target: u32 }{
        .{ .site = ADDR_COW_PORTAL_CHECK_CALL, .target = 0x80100000 }, // previously panicked in ReleaseSafe
        .{ .site = ADDR_COW_PORTAL_CHECK_CALL, .target = 0xFFFF_FFF0 },
        .{ .site = ADDR_COW_KING_PARTY_SET_CALL, .target = 0x0040_0000 },
        .{ .site = ADDR_COW_KING_KILLER_SET_CALL, .target = 0x7FFF_FFFF },
    };

    for (cases) |c| {
        const encoded = encodeRel32Call(c.site, c.target);
        try std.testing.expectEqual(@as(?u32, c.target), decodeRel32CallTarget(c.site, encoded));
    }
}

test "patchCommandLineAssert is idempotent and refuses mismatched bytes" {
    var mem = FakeMemory.initVanilla();

    try std.testing.expect(patchCommandLineAssert(&mem));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqualSlices(u8, &PATCHED_CMDLINE_ASSERT_BYTES, mem.segments[0].data[0..2]);

    // Second call (or another plugin already patched it) performs zero writes.
    try std.testing.expect(patchCommandLineAssert(&mem));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    // Unrecognized bytes are rejected without touching memory.
    mem.segments[0].data[0] = 0x90;
    mem.segments[0].data[1] = 0x90;
    try std.testing.expect(!patchCommandLineAssert(&mem));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
}

test "CowPortalHooks install and uninstall round-trip cleanly and are idempotent" {
    var mem = FakeMemory.initVanilla();
    var hooks = CowPortalHooks{};

    const targets = HookTargets{
        .check_hook = 0x80123450,
        .set_hook = 0x80123490,
    };

    try std.testing.expect(hooks.install(&mem, targets));
    try std.testing.expect(hooks.isInstalled());
    try std.testing.expectEqual(@as(usize, 3), mem.write_count);

    try std.testing.expectEqual(@as(?u32, targets.check_hook), decodeRel32CallTarget(ADDR_COW_PORTAL_CHECK_CALL, mem.segments[1].data));
    try std.testing.expectEqual(@as(?u32, targets.set_hook), decodeRel32CallTarget(ADDR_COW_KING_PARTY_SET_CALL, mem.segments[2].data));
    try std.testing.expectEqual(@as(?u32, targets.set_hook), decodeRel32CallTarget(ADDR_COW_KING_KILLER_SET_CALL, mem.segments[3].data));

    // Re-installing is a no-op.
    try std.testing.expect(hooks.install(&mem, targets));
    try std.testing.expectEqual(@as(usize, 3), mem.write_count);

    // Uninstall restores all vanilla targets.
    try std.testing.expect(hooks.uninstall(&mem));
    try std.testing.expect(!hooks.isInstalled());
    try std.testing.expectEqual(@as(?u32, ADDR_TEST_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_PORTAL_CHECK_CALL, mem.segments[1].data));
    try std.testing.expectEqual(@as(?u32, ADDR_SET_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_KING_PARTY_SET_CALL, mem.segments[2].data));
    try std.testing.expectEqual(@as(?u32, ADDR_SET_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_KING_KILLER_SET_CALL, mem.segments[3].data));

    // Second uninstall does nothing.
    const writes_after_uninstall = mem.write_count;
    try std.testing.expect(hooks.uninstall(&mem));
    try std.testing.expectEqual(writes_after_uninstall, mem.write_count);
}

test "CowPortalHooks install rejects byte mismatch before modifying any site" {
    var mem = FakeMemory.initVanilla();
    mem.segments[3].data[0] = 0x90; // Corrupt 3rd site

    var hooks = CowPortalHooks{};
    try std.testing.expect(!hooks.install(&mem, .{ .check_hook = 0x10001000, .set_hook = 0x10002000 }));
    try std.testing.expect(!hooks.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
}

test "CowPortalHooks rolls back earlier writes if a later call-site write fails" {
    var mem = FakeMemory.initVanilla();
    mem.fail_on_write_index = 2; // Fail on the 3rd write (0-indexed)

    var hooks = CowPortalHooks{};
    try std.testing.expect(!hooks.install(&mem, .{ .check_hook = 0x10001000, .set_hook = 0x10002000 }));
    try std.testing.expect(!hooks.isInstalled());

    // Sites 1 and 2 must be rolled back to vanilla targets.
    try std.testing.expectEqual(@as(?u32, ADDR_TEST_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_PORTAL_CHECK_CALL, mem.segments[1].data));
    try std.testing.expectEqual(@as(?u32, ADDR_SET_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_KING_PARTY_SET_CALL, mem.segments[2].data));
    try std.testing.expectEqual(@as(?u32, ADDR_SET_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_KING_KILLER_SET_CALL, mem.segments[3].data));
}

test "CowPortalHooks uninstall skips sites modified by another plugin without clobbering" {
    var mem = FakeMemory.initVanilla();
    var hooks = CowPortalHooks{};

    try std.testing.expect(hooks.install(&mem, .{ .check_hook = 0x10001000, .set_hook = 0x10002000 }));

    // Simulate another plugin chaining onto the party set call site after us.
    const other_plugin_bytes = encodeRel32Call(ADDR_COW_KING_PARTY_SET_CALL, 0x20009999);
    mem.segments[2].data = other_plugin_bytes;

    try std.testing.expect(!hooks.uninstall(&mem));
    try std.testing.expect(!hooks.isInstalled());

    // Unmodified sites are cleanly restored; other plugin's site is preserved.
    try std.testing.expectEqual(@as(?u32, ADDR_TEST_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_PORTAL_CHECK_CALL, mem.segments[1].data));
    try std.testing.expectEqualSlices(u8, &other_plugin_bytes, &mem.segments[2].data);
    try std.testing.expectEqual(@as(?u32, ADDR_SET_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_KING_KILLER_SET_CALL, mem.segments[3].data));
}

test "CowPortalHooks uninstall retains failed slot state so retry restores it" {
    var mem = FakeMemory.initVanilla();
    var hooks = CowPortalHooks{};

    try std.testing.expect(hooks.install(&mem, .{ .check_hook = 0x10001000, .set_hook = 0x10002000 }));
    try std.testing.expectEqual(@as(usize, 3), mem.write_count);

    // Fail the 2nd uninstall write (write_count == 4, i.e., slot 1 = party set call site).
    mem.fail_on_write_index = 4;
    try std.testing.expect(!hooks.uninstall(&mem));
    try std.testing.expectEqual(@as(usize, 1), hooks.installed_count);
    try std.testing.expect(!hooks.isInstalled());
    // Refuses fresh install while a slot is still left installed.
    try std.testing.expect(!hooks.install(&mem, .{ .check_hook = 0x10001000, .set_hook = 0x10002000 }));

    // Retrying uninstall clears the remaining failed slot cleanly.
    mem.fail_on_write_index = null;
    try std.testing.expect(hooks.uninstall(&mem));
    try std.testing.expectEqual(@as(usize, 0), hooks.installed_count);
    try std.testing.expectEqual(@as(?u32, ADDR_SET_QUEST_BIT), decodeRel32CallTarget(ADDR_COW_KING_PARTY_SET_CALL, mem.segments[2].data));
}
