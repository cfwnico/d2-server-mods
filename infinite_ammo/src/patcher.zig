const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Fixed Virtual Addresses (ImageBase 0x00400000)
// ============================================================================

/// Inside 0x0056C310 (ranged & skill quantity consumption helper called by 0x0056C3F0):
/// Vanilla:
///   0x0056C33D: 8B F8        mov edi, eax
///   0x0056C33F: 83 EF 01     sub edi, 1
///   0x0056C342: 79 09        jns 0x0056C34D
/// Patched:
///   0x0056C33D: 8B F8        mov edi, eax
///   0x0056C33F: 83 FF 00     cmp edi, 0
///   0x0056C342: 7F 09        jg  0x0056C34D
/// Preserves empty-stack rejection (qty <= 0) while keeping qty >= 1 unchanged
/// so 0x3E client stat sync, replenish timer scheduling, and durability reset
/// continue normally without decrementing or destroying the stack.
pub const ADDR_REMOTE_QTY_DECREMENT: u32 = 0x0056C33D;
pub const ORIG_REMOTE_QTY_DECREMENT_BYTES: [7]u8 = .{ 0x8B, 0xF8, 0x83, 0xEF, 0x01, 0x79, 0x09 };
pub const PATCHED_REMOTE_QTY_DECREMENT_BYTES: [7]u8 = .{ 0x8B, 0xF8, 0x83, 0xFF, 0x00, 0x7F, 0x09 };

/// Inside 0x0056C310 (normal return value when stack is non-empty):
/// Vanilla:
///   0x0056C3D7: 8D 47 01     lea eax, [edi + 1]
/// Patched:
///   0x0056C3D7: 8D 47 00     lea eax, [edi]
/// Since edi is no longer decremented, returning edi directly preserves exact
/// vanilla return-value semantics.
pub const ADDR_REMOTE_QTY_RETURN: u32 = 0x0056C3D7;
pub const ORIG_REMOTE_QTY_RETURN_BYTES: [3]u8 = .{ 0x8D, 0x47, 0x01 };
pub const PATCHED_REMOTE_QTY_RETURN_BYTES: [3]u8 = .{ 0x8D, 0x47, 0x00 };

/// Inside 0x00559E30 (melee durability & throwable hidden-quantity attrition):
/// Upstream branches already filter out armor (0x559E79) and non-throwable
/// weapons (0x559E83). Vanilla skips melee attrition for throwables only in
/// Classic (`pGame->bExpansion == 0`):
/// Vanilla:
///   0x00559E8B: 0F 84 E9 01 00 00   je  0x0055A07A
/// Patched:
///   0x00559E8B: E9 EA 01 00 00 90   jmp 0x0055A07A; nop
/// Unconditionally skips melee durability & quantity attrition for all
/// throwable weapons (including ethereal) without touching regular weapons or
/// armor.
pub const ADDR_MELEE_THROWABLE_SKIP: u32 = 0x00559E8B;
pub const ORIG_MELEE_THROWABLE_SKIP_BYTES: [6]u8 = .{ 0x0F, 0x84, 0xE9, 0x01, 0x00, 0x00 };
pub const PATCHED_MELEE_THROWABLE_SKIP_BYTES: [6]u8 = .{ 0xE9, 0xEA, 0x01, 0x00, 0x00, 0x90 };

pub const PatchSite = struct {
    addr: u32,
    orig: []const u8,
    patched: []const u8,
};

pub const PATCH_SITES = [_]PatchSite{
    .{
        .addr = ADDR_REMOTE_QTY_DECREMENT,
        .orig = &ORIG_REMOTE_QTY_DECREMENT_BYTES,
        .patched = &PATCHED_REMOTE_QTY_DECREMENT_BYTES,
    },
    .{
        .addr = ADDR_REMOTE_QTY_RETURN,
        .orig = &ORIG_REMOTE_QTY_RETURN_BYTES,
        .patched = &PATCHED_REMOTE_QTY_RETURN_BYTES,
    },
    .{
        .addr = ADDR_MELEE_THROWABLE_SKIP,
        .orig = &ORIG_MELEE_THROWABLE_SKIP_BYTES,
        .patched = &PATCHED_MELEE_THROWABLE_SKIP_BYTES,
    },
};

const MAX_PATCH_LEN: usize = blk: {
    var max_len: usize = 0;
    for (PATCH_SITES) |site| {
        if (site.orig.len > max_len) max_len = site.orig.len;
    }
    break :blk max_len;
};

comptime {
    for (PATCH_SITES) |site| {
        std.debug.assert(site.orig.len > 0);
        std.debug.assert(site.orig.len == site.patched.len);
        std.debug.assert(!std.mem.eql(u8, site.orig, site.patched));
    }

    // Verify relative jump target math at 0x0056C342 (jns/jg +0x09 -> 0x0056C34D).
    std.debug.assert((ADDR_REMOTE_QTY_DECREMENT + 5) + 2 + PATCHED_REMOTE_QTY_DECREMENT_BYTES[6] == 0x0056C34D);

    // Verify relative jump target math at 0x00559E8B (je/jmp -> 0x0055A07A).
    const vanilla_rel = std.mem.readInt(u32, ORIG_MELEE_THROWABLE_SKIP_BYTES[2..6], .little);
    const patched_rel = std.mem.readInt(u32, PATCHED_MELEE_THROWABLE_SKIP_BYTES[1..5], .little);
    std.debug.assert(ADDR_MELEE_THROWABLE_SKIP +% 6 +% vanilla_rel == 0x0055A07A);
    std.debug.assert(ADDR_MELEE_THROWABLE_SKIP +% 5 +% patched_rel == 0x0055A07A);
}

/// Verified, atomic, idempotent patch controller for 1.14d infinite ammo and
/// throwable melee-attrition immunity across a memory-protection seam.
pub const InfiniteAmmoPatch = struct {
    installed: bool = false,
    owned: [PATCH_SITES.len]bool = [_]bool{false} ** PATCH_SITES.len,

    pub fn isInstalled(self: *const InfiniteAmmoPatch) bool {
        return self.installed;
    }

    pub fn isOwnedByUs(self: *const InfiniteAmmoPatch, index: usize) bool {
        return index < PATCH_SITES.len and self.owned[index];
    }

    pub fn ownedCount(self: *const InfiniteAmmoPatch) usize {
        var count: usize = 0;
        for (self.owned) |is_owned| {
            if (is_owned) count += 1;
        }
        return count;
    }

    /// Two-phase atomic, idempotent install across all 3 patch sites:
    /// 1. Read and verify every site before writing anything. Only exact
    ///    vanilla bytes or exact target patched bytes are accepted.
    /// 2. Write only sites that currently hold vanilla bytes and record
    ///    ownership per site. If any write fails mid-way, roll back newly
    ///    written sites in reverse order, clear ownership, and return false.
    pub fn install(self: *InfiniteAmmoPatch, mem: anytype) bool {
        if (self.installed) return true;

        var needs_write: [PATCH_SITES.len]bool = [_]bool{false} ** PATCH_SITES.len;
        var buf: [MAX_PATCH_LEN]u8 = undefined;

        for (PATCH_SITES, 0..) |site, i| {
            const current = buf[0..site.orig.len];
            if (!mem.read(site.addr, current)) return false;

            if (std.mem.eql(u8, current, site.patched)) {
                needs_write[i] = false;
            } else if (std.mem.eql(u8, current, site.orig)) {
                needs_write[i] = true;
            } else {
                return false;
            }
        }

        for (PATCH_SITES, 0..) |site, i| {
            if (!needs_write[i]) continue;

            if (!mem.writeExecutable(site.addr, site.patched)) {
                self.rollback(mem, i);
                return false;
            }
            self.owned[i] = true;
        }

        self.installed = true;
        return true;
    }

    /// Restore only sites owned by this instance whose current bytes still
    /// match our exact patched bytes. Externally modified sites are left
    /// untouched, and ownership flags are always reset.
    pub fn uninstall(self: *InfiniteAmmoPatch, mem: anytype) bool {
        if (!self.installed and self.ownedCount() == 0) return true;

        var all_restored = true;
        var buf: [MAX_PATCH_LEN]u8 = undefined;

        var i: usize = PATCH_SITES.len;
        while (i > 0) {
            i -= 1;
            if (!self.owned[i]) continue;

            const site = PATCH_SITES[i];
            const current = buf[0..site.patched.len];
            const still_ours = mem.read(site.addr, current) and
                std.mem.eql(u8, current, site.patched);

            self.owned[i] = false;
            if (still_ours) {
                if (!mem.writeExecutable(site.addr, site.orig)) {
                    all_restored = false;
                }
            } else {
                all_restored = false;
            }
        }

        self.installed = false;
        return all_restored;
    }

    fn rollback(self: *InfiniteAmmoPatch, mem: anytype, up_to: usize) void {
        var i: usize = up_to;
        while (i > 0) {
            i -= 1;
            if (self.owned[i]) {
                _ = mem.writeExecutable(PATCH_SITES[i].addr, PATCH_SITES[i].orig);
                self.owned[i] = false;
            }
        }
        self.installed = false;
    }
};

// ============================================================================
// Host Unit Tests (In-Memory Adapter at the Memory-Protection Seam)
// ============================================================================

const EXPECTED_VANILLA_SITE_0 = [_]u8{ 0x8B, 0xF8, 0x83, 0xEF, 0x01, 0x79, 0x09 };
const EXPECTED_PATCHED_SITE_0 = [_]u8{ 0x8B, 0xF8, 0x83, 0xFF, 0x00, 0x7F, 0x09 };

const EXPECTED_VANILLA_SITE_1 = [_]u8{ 0x8D, 0x47, 0x01 };
const EXPECTED_PATCHED_SITE_1 = [_]u8{ 0x8D, 0x47, 0x00 };

const EXPECTED_VANILLA_SITE_2 = [_]u8{ 0x0F, 0x84, 0xE9, 0x01, 0x00, 0x00 };
const EXPECTED_PATCHED_SITE_2 = [_]u8{ 0xE9, 0xEA, 0x01, 0x00, 0x00, 0x90 };

const FakeSegment = struct {
    addr: u32,
    len: usize,
    data: [MAX_PATCH_LEN]u8 = [_]u8{0} ** MAX_PATCH_LEN,
    read_ok: bool = true,

    fn slice(self: *const FakeSegment) []const u8 {
        return self.data[0..self.len];
    }

    fn set(self: *FakeSegment, bytes: []const u8) void {
        std.debug.assert(bytes.len == self.len);
        @memcpy(self.data[0..self.len], bytes);
    }
};

const FakeMemory = struct {
    segments: [3]FakeSegment,
    write_count: usize = 0,
    fail_on_write_index: ?usize = null,
    write_log: [16]u32 = [_]u32{0} ** 16,
    write_log_len: usize = 0,

    fn initVanilla() FakeMemory {
        var mem = FakeMemory{
            .segments = .{
                .{ .addr = 0x0056C33D, .len = 7 },
                .{ .addr = 0x0056C3D7, .len = 3 },
                .{ .addr = 0x00559E8B, .len = 6 },
            },
        };
        mem.segments[0].set(&EXPECTED_VANILLA_SITE_0);
        mem.segments[1].set(&EXPECTED_VANILLA_SITE_1);
        mem.segments[2].set(&EXPECTED_VANILLA_SITE_2);
        return mem;
    }

    fn initPatched() FakeMemory {
        var mem = initVanilla();
        mem.segments[0].set(&EXPECTED_PATCHED_SITE_0);
        mem.segments[1].set(&EXPECTED_PATCHED_SITE_1);
        mem.segments[2].set(&EXPECTED_PATCHED_SITE_2);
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
        if (!seg.read_ok) return false;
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
        if (self.write_log_len < self.write_log.len) {
            self.write_log[self.write_log_len] = addr;
            self.write_log_len += 1;
        }
        self.write_count += 1;
        return true;
    }
};

test "install patches all 3 vanilla 1.14d sites, repeated install is no-op, and uninstall restores all bytes" {
    var mem = FakeMemory.initVanilla();
    var patch = InfiniteAmmoPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 3), patch.ownedCount());
    try std.testing.expect(patch.isOwnedByUs(0));
    try std.testing.expect(patch.isOwnedByUs(1));
    try std.testing.expect(patch.isOwnedByUs(2));
    try std.testing.expectEqual(@as(usize, 3), mem.write_count);

    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_0, mem.segments[0].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_1, mem.segments[1].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_2, mem.segments[2].slice());

    // Repeated install performs zero additional writes.
    try std.testing.expect(patch.install(&mem));
    try std.testing.expectEqual(@as(usize, 3), mem.write_count);

    // Uninstall cleanly restores all 3 sites to vanilla bytes.
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());
    try std.testing.expectEqual(@as(usize, 6), mem.write_count);

    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_0, mem.segments[0].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_1, mem.segments[1].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_2, mem.segments[2].slice());

    // Repeated uninstall is a no-op.
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expectEqual(@as(usize, 6), mem.write_count);
}

test "install is idempotent when all sites are externally patched and uninstall leaves them intact" {
    var mem = FakeMemory.initPatched();
    var patch = InfiniteAmmoPatch{};

    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);

    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_0, mem.segments[0].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_1, mem.segments[1].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_2, mem.segments[2].slice());
}

test "install claims ownership only for newly written sites when partially pre-patched externally" {
    var mem = FakeMemory.initVanilla();
    mem.segments[0].set(&EXPECTED_PATCHED_SITE_0);
    mem.segments[2].set(&EXPECTED_PATCHED_SITE_2);

    var patch = InfiniteAmmoPatch{};
    try std.testing.expect(patch.install(&mem));
    try std.testing.expect(patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 1), patch.ownedCount());
    try std.testing.expect(!patch.isOwnedByUs(0));
    try std.testing.expect(patch.isOwnedByUs(1));
    try std.testing.expect(!patch.isOwnedByUs(2));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_1, mem.segments[1].slice());

    // Uninstall restores only site 1 while keeping externally patched sites 0 and 2 intact.
    try std.testing.expect(patch.uninstall(&mem));
    try std.testing.expect(!patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_0, mem.segments[0].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_1, mem.segments[1].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_2, mem.segments[2].slice());
}

test "install refuses unrecognized bytes at any single site with zero writes" {
    for (0..3) |corrupt_idx| {
        var mem = FakeMemory.initVanilla();
        mem.segments[corrupt_idx].data[0] = 0x90;

        var patch = InfiniteAmmoPatch{};
        try std.testing.expect(!patch.install(&mem));
        try std.testing.expect(!patch.isInstalled());
        try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());
        try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    }
}

test "install refuses memory read failure at any single site with zero writes" {
    for (0..3) |fail_idx| {
        var mem = FakeMemory.initVanilla();
        mem.segments[fail_idx].read_ok = false;

        var patch = InfiniteAmmoPatch{};
        try std.testing.expect(!patch.install(&mem));
        try std.testing.expect(!patch.isInstalled());
        try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());
        try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    }
}

test "install rolls back earlier sites in reverse order if 2nd or 3rd write fails" {
    // Fail on 2nd write (site 1): site 0 must be rolled back.
    {
        var mem = FakeMemory.initVanilla();
        mem.fail_on_write_index = 1;

        var patch = InfiniteAmmoPatch{};
        try std.testing.expect(!patch.install(&mem));
        try std.testing.expect(!patch.isInstalled());
        try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());
        try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_0, mem.segments[0].slice());
        try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_1, mem.segments[1].slice());
        try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_2, mem.segments[2].slice());
    }

    // Fail on 3rd write (site 2): sites 1 then 0 must be rolled back in reverse order.
    {
        var mem = FakeMemory.initVanilla();
        mem.fail_on_write_index = 2;

        var patch = InfiniteAmmoPatch{};
        try std.testing.expect(!patch.install(&mem));
        try std.testing.expect(!patch.isInstalled());
        try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());
        try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_0, mem.segments[0].slice());
        try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_1, mem.segments[1].slice());
        try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_2, mem.segments[2].slice());

        // Write log: site 0 patched, site 1 patched, site 1 rolled back, site 0 rolled back.
        try std.testing.expectEqual(@as(usize, 4), mem.write_log_len);
        try std.testing.expectEqual(ADDR_REMOTE_QTY_DECREMENT, mem.write_log[0]);
        try std.testing.expectEqual(ADDR_REMOTE_QTY_RETURN, mem.write_log[1]);
        try std.testing.expectEqual(ADDR_REMOTE_QTY_RETURN, mem.write_log[2]);
        try std.testing.expectEqual(ADDR_REMOTE_QTY_DECREMENT, mem.write_log[3]);
    }
}

test "rollback preserves externally pre-patched sites while reverting only newly written sites" {
    var mem = FakeMemory.initVanilla();
    mem.segments[0].set(&EXPECTED_PATCHED_SITE_0); // externally pre-patched
    mem.fail_on_write_index = 1; // site 1 succeeds (write 0), site 2 fails (write 1)

    var patch = InfiniteAmmoPatch{};
    try std.testing.expect(!patch.install(&mem));
    try std.testing.expect(!patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());

    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_0, mem.segments[0].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_1, mem.segments[1].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_2, mem.segments[2].slice());
}

test "uninstall does not clobber externally tampered site, restores other owned sites, and clears state" {
    var mem = FakeMemory.initVanilla();
    var patch = InfiniteAmmoPatch{};
    try std.testing.expect(patch.install(&mem));

    // Another module overwrites site 1 after our install.
    const external_bytes = [_]u8{ 0xCC, 0xCC, 0xCC };
    mem.segments[1].set(&external_bytes);

    try std.testing.expect(!patch.uninstall(&mem));
    try std.testing.expect(!patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());

    // Untouched owned sites 0 and 2 are restored; tampered site 1 is left intact.
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_0, mem.segments[0].slice());
    try std.testing.expectEqualSlices(u8, &external_bytes, mem.segments[1].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_2, mem.segments[2].slice());
}

test "uninstall resets all ownership flags even if restore write fails" {
    var mem = FakeMemory.initVanilla();
    var patch = InfiniteAmmoPatch{};
    try std.testing.expect(patch.install(&mem));

    // Fail the first restore write during uninstall (site 2, write_count == 3).
    mem.fail_on_write_index = 3;
    try std.testing.expect(!patch.uninstall(&mem));
    try std.testing.expect(!patch.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), patch.ownedCount());

    // Sites 0 and 1 were still restored cleanly; site 2 remained patched due to write failure.
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_0, mem.segments[0].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_VANILLA_SITE_1, mem.segments[1].slice());
    try std.testing.expectEqualSlices(u8, &EXPECTED_PATCHED_SITE_2, mem.segments[2].slice());
}
