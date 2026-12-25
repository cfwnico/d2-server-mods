const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Verified Virtual Addresses (ImageBase 0x00400000)
// All 18 call sites (13 core + 5 NHD) directly disassembled & verified against Game.exe.
// ============================================================================

// Core Runeword lookup & creation targets
pub const ADDR_ITEMS_FIND_RUNEWORD_TXT: u32 = 0x0062BED0;
pub const ADDR_ITEMS_CREATE_RUNEWORD: u32 = 0x006600A0;

// Core Runeword call sites (lazy Runes table init, personalization, safe downgrade)
pub const ADDR_CALL_LOAD_CHAR_RUNEWORD: u32 = 0x0053379A; // E8 31 87 0F 00 -> call 0x0062BED0
pub const ADDR_CALL_LOAD_ITEM_RUNEWORD: u32 = 0x0056AD78; // E8 53 11 0C 00 -> call 0x0062BED0
pub const ADDR_CALL_SOCKET_CHECK_RUNEWORD: u32 = 0x00562802; // E8 C9 96 0C 00 -> call 0x0062BED0
pub const ADDR_CALL_SOCKET_CREATE_RUNEWORD: u32 = 0x00562823; // E8 78 D8 0F 00 -> call 0x006600A0

// Assassin Charge Preservation targets
pub const ADDR_SKILLS_RELEASE_PROGRESSIVE: u32 = 0x005D5220;
pub const ADDR_REMOVE_STATLIST_FROM_UNIT: u32 = 0x006277E0;
pub const ADDR_STATLIST_FREE: u32 = 0x00626CD0;
pub const ADDR_STATES_CLEAR_PROGRESSIVE: u32 = 0x0063A2D0;

// All 6 call sites of SKILLS_ReleaseProgressiveCharges (covering all 5 Assassin finishers)
pub const ADDR_CALL_RELEASE_NORMAL_ATK: u32 = 0x0056F1CE; // E8 4D 60 06 00
pub const ADDR_CALL_RELEASE_DRAGON_TALON: u32 = 0x005D5A8C; // E8 8F F7 FF FF
pub const ADDR_CALL_RELEASE_DRAGON_CLAW_1: u32 = 0x005D6399; // E8 82 EE FF FF
pub const ADDR_CALL_RELEASE_DRAGON_CLAW_2: u32 = 0x005D63E1; // E8 3A EE FF FF
pub const ADDR_CALL_RELEASE_DRAGON_TAIL: u32 = 0x005D71F2; // E8 29 E0 FF FF
pub const ADDR_CALL_RELEASE_DRAGON_FLIGHT: u32 = 0x005D79DF; // E8 3C D8 FF FF

// Internal charge-clearing call sites inside SKILLS_ReleaseProgressiveCharges
pub const ADDR_CALL_PROGRESSIVE_REMOVE: u32 = 0x005D5472; // E8 69 23 05 00 -> call 0x006277E0
pub const ADDR_CALL_PROGRESSIVE_FREE: u32 = 0x005D5478; // E8 53 18 05 00 -> call 0x00626CD0
pub const ADDR_CALL_PROGRESSIVE_CLEAR_STATES: u32 = 0x005D5498; // E8 33 4E 06 00 -> call 0x0063A2D0

// Independent NHD targets (optional, enabled when FixAssassinNHD = 1)
pub const ADDR_NHD_APPLY_FUNC: u32 = 0x005ADB00;
pub const ADDR_STATES_CHECK_STATE: u32 = 0x00639DF0;

// Independent NHD call sites (3 apply callers + 2 check call sites)
pub const ADDR_CALL_NHD_APPLY_1: u32 = 0x005AE07A; // E8 81 FA FF FF -> call 0x005ADB00
pub const ADDR_CALL_NHD_APPLY_2: u32 = 0x005AE0EE; // E8 0D FA FF FF -> call 0x005ADB00
pub const ADDR_CALL_NHD_APPLY_3: u32 = 0x005B02BB; // E8 40 D8 FF FF -> call 0x005ADB00
pub const ADDR_CALL_NHD_CHECK_1: u32 = 0x005A8764; // E8 87 16 09 00 -> call 0x00639DF0
pub const ADDR_CALL_NHD_CHECK_2: u32 = 0x005ADF90; // E8 5B BE 08 00 -> call 0x00639DF0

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
    // Verified byte-for-byte against local Game.exe (1.14d, 3,618,792 bytes)
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_LOAD_CHAR_RUNEWORD, ADDR_ITEMS_FIND_RUNEWORD_TXT), &[_]u8{ 0xE8, 0x31, 0x87, 0x0F, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_LOAD_ITEM_RUNEWORD, ADDR_ITEMS_FIND_RUNEWORD_TXT), &[_]u8{ 0xE8, 0x53, 0x11, 0x0C, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_SOCKET_CHECK_RUNEWORD, ADDR_ITEMS_FIND_RUNEWORD_TXT), &[_]u8{ 0xE8, 0xC9, 0x96, 0x0C, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_SOCKET_CREATE_RUNEWORD, ADDR_ITEMS_CREATE_RUNEWORD), &[_]u8{ 0xE8, 0x78, 0xD8, 0x0F, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_RELEASE_NORMAL_ATK, ADDR_SKILLS_RELEASE_PROGRESSIVE), &[_]u8{ 0xE8, 0x4D, 0x60, 0x06, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_RELEASE_DRAGON_TALON, ADDR_SKILLS_RELEASE_PROGRESSIVE), &[_]u8{ 0xE8, 0x8F, 0xF7, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_RELEASE_DRAGON_CLAW_1, ADDR_SKILLS_RELEASE_PROGRESSIVE), &[_]u8{ 0xE8, 0x82, 0xEE, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_RELEASE_DRAGON_CLAW_2, ADDR_SKILLS_RELEASE_PROGRESSIVE), &[_]u8{ 0xE8, 0x3A, 0xEE, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_RELEASE_DRAGON_TAIL, ADDR_SKILLS_RELEASE_PROGRESSIVE), &[_]u8{ 0xE8, 0x29, 0xE0, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_RELEASE_DRAGON_FLIGHT, ADDR_SKILLS_RELEASE_PROGRESSIVE), &[_]u8{ 0xE8, 0x3C, 0xD8, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_PROGRESSIVE_REMOVE, ADDR_REMOVE_STATLIST_FROM_UNIT), &[_]u8{ 0xE8, 0x69, 0x23, 0x05, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_PROGRESSIVE_FREE, ADDR_STATLIST_FREE), &[_]u8{ 0xE8, 0x53, 0x18, 0x05, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_PROGRESSIVE_CLEAR_STATES, ADDR_STATES_CLEAR_PROGRESSIVE), &[_]u8{ 0xE8, 0x33, 0x4E, 0x06, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_NHD_APPLY_1, ADDR_NHD_APPLY_FUNC), &[_]u8{ 0xE8, 0x81, 0xFA, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_NHD_APPLY_2, ADDR_NHD_APPLY_FUNC), &[_]u8{ 0xE8, 0x0D, 0xFA, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_NHD_APPLY_3, ADDR_NHD_APPLY_FUNC), &[_]u8{ 0xE8, 0x40, 0xD8, 0xFF, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_NHD_CHECK_1, ADDR_STATES_CHECK_STATE), &[_]u8{ 0xE8, 0x87, 0x16, 0x09, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CALL_NHD_CHECK_2, ADDR_STATES_CHECK_STATE), &[_]u8{ 0xE8, 0x5B, 0xBE, 0x08, 0x00 }));
}

pub const CoreHookTargets = struct {
    load_check_runeword: u32,
    socket_check_runeword: u32,
    create_runeword: u32,
    release_progressive: u32,
    progressive_remove: u32,
    progressive_free: u32,
    progressive_clear_states: u32,
};

pub const NhdHookTargets = struct {
    nhd_apply: u32,
    nhd_check_1: u32,
    nhd_check_2: u32,
};

pub const CallSiteSpec = struct {
    addr: u32,
    vanilla_target: u32,
};

pub const CORE_SPECS = [_]CallSiteSpec{
    .{ .addr = ADDR_CALL_LOAD_CHAR_RUNEWORD, .vanilla_target = ADDR_ITEMS_FIND_RUNEWORD_TXT },
    .{ .addr = ADDR_CALL_LOAD_ITEM_RUNEWORD, .vanilla_target = ADDR_ITEMS_FIND_RUNEWORD_TXT },
    .{ .addr = ADDR_CALL_SOCKET_CHECK_RUNEWORD, .vanilla_target = ADDR_ITEMS_FIND_RUNEWORD_TXT },
    .{ .addr = ADDR_CALL_SOCKET_CREATE_RUNEWORD, .vanilla_target = ADDR_ITEMS_CREATE_RUNEWORD },
    .{ .addr = ADDR_CALL_RELEASE_NORMAL_ATK, .vanilla_target = ADDR_SKILLS_RELEASE_PROGRESSIVE },
    .{ .addr = ADDR_CALL_RELEASE_DRAGON_TALON, .vanilla_target = ADDR_SKILLS_RELEASE_PROGRESSIVE },
    .{ .addr = ADDR_CALL_RELEASE_DRAGON_CLAW_1, .vanilla_target = ADDR_SKILLS_RELEASE_PROGRESSIVE },
    .{ .addr = ADDR_CALL_RELEASE_DRAGON_CLAW_2, .vanilla_target = ADDR_SKILLS_RELEASE_PROGRESSIVE },
    .{ .addr = ADDR_CALL_RELEASE_DRAGON_TAIL, .vanilla_target = ADDR_SKILLS_RELEASE_PROGRESSIVE },
    .{ .addr = ADDR_CALL_RELEASE_DRAGON_FLIGHT, .vanilla_target = ADDR_SKILLS_RELEASE_PROGRESSIVE },
    .{ .addr = ADDR_CALL_PROGRESSIVE_REMOVE, .vanilla_target = ADDR_REMOVE_STATLIST_FROM_UNIT },
    .{ .addr = ADDR_CALL_PROGRESSIVE_FREE, .vanilla_target = ADDR_STATLIST_FREE },
    .{ .addr = ADDR_CALL_PROGRESSIVE_CLEAR_STATES, .vanilla_target = ADDR_STATES_CLEAR_PROGRESSIVE },
};

pub const NHD_SPECS = [_]CallSiteSpec{
    .{ .addr = ADDR_CALL_NHD_APPLY_1, .vanilla_target = ADDR_NHD_APPLY_FUNC },
    .{ .addr = ADDR_CALL_NHD_APPLY_2, .vanilla_target = ADDR_NHD_APPLY_FUNC },
    .{ .addr = ADDR_CALL_NHD_APPLY_3, .vanilla_target = ADDR_NHD_APPLY_FUNC },
    .{ .addr = ADDR_CALL_NHD_CHECK_1, .vanilla_target = ADDR_STATES_CHECK_STATE },
    .{ .addr = ADDR_CALL_NHD_CHECK_2, .vanilla_target = ADDR_STATES_CHECK_STATE },
};

pub const InstallError = enum {
    ok,
    already_installed,
    already_patched_externally,
    read_failed,
    byte_mismatch,
    write_failed,

    pub fn isOk(self: InstallError) bool {
        return switch (self) {
            .ok, .already_installed, .already_patched_externally => true,
            .read_failed, .byte_mismatch, .write_failed => false,
        };
    }
};

pub const InstallResult = struct {
    status: InstallError,
    failed_addr: u32 = 0,
};

const HookSlot = struct {
    addr: u32 = 0,
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    owned: bool = false,
};

/// Generic transactional multi-call-site hook group with strict vanilla byte
/// validation, rollback on partial write failure, ownership isolation, and
/// retry-safe restoration on `uninstall`.
pub fn HookGroup(comptime specs: []const CallSiteSpec) type {
    return struct {
        const Self = @This();
        slots: [specs.len]HookSlot = [_]HookSlot{.{}} ** specs.len,
        active: bool = false,

        pub fn isInstalled(self: *const Self) bool {
            return self.active;
        }

        pub fn install(self: *Self, mem: anytype, targets: [specs.len]u32) InstallResult {
            if (self.active) return .{ .status = .already_installed };

            var captured: [specs.len][5]u8 = undefined;
            var already_matching: [specs.len]bool = [_]bool{false} ** specs.len;

            // Phase 1: verify all sites before mutating any byte.
            for (specs, 0..) |spec, i| {
                if (!mem.read(spec.addr, &captured[i])) {
                    return .{ .status = .read_failed, .failed_addr = spec.addr };
                }
                const target_bytes = encodeRel32Call(spec.addr, targets[i]);
                if (std.mem.eql(u8, &captured[i], &target_bytes)) {
                    already_matching[i] = true;
                    continue;
                }
                const expected = encodeRel32Call(spec.addr, spec.vanilla_target);
                if (!std.mem.eql(u8, &captured[i], &expected)) {
                    return .{ .status = .byte_mismatch, .failed_addr = spec.addr };
                }
            }

            // Phase 2: patch all non-prepatched sites; roll back on write failure.
            var any_owned = false;
            for (specs, 0..) |spec, i| {
                if (already_matching[i]) {
                    self.slots[i] = .{ .addr = spec.addr, .owned = false };
                    continue;
                }
                const patched = encodeRel32Call(spec.addr, targets[i]);
                if (!mem.writeExecutable(spec.addr, &patched)) {
                    self.rollback(mem, i);
                    return .{ .status = .write_failed, .failed_addr = spec.addr };
                }
                self.slots[i] = .{
                    .addr = spec.addr,
                    .orig_bytes = captured[i],
                    .patched_bytes = patched,
                    .owned = true,
                };
                any_owned = true;
            }

            if (!any_owned) {
                self.active = false;
                return .{ .status = .already_patched_externally };
            }

            self.active = true;
            return .{ .status = .ok };
        }

        /// Restores owned sites whose bytes still match ours.
        /// Retains `owned = true` on transient read/write failure so a retry can restore.
        pub fn uninstall(self: *Self, mem: anytype) bool {
            if (!self.active) return true;

            var all_ok = true;
            var any_remaining_owned = false;
            var i: usize = specs.len;
            while (i > 0) {
                i -= 1;
                if (!self.slots[i].owned) continue;

                var current: [5]u8 = undefined;
                if (!mem.read(self.slots[i].addr, &current)) {
                    all_ok = false;
                    any_remaining_owned = true;
                    continue;
                }

                if (std.mem.eql(u8, &current, &self.slots[i].patched_bytes)) {
                    if (mem.writeExecutable(self.slots[i].addr, &self.slots[i].orig_bytes)) {
                        self.slots[i].owned = false;
                    } else {
                        all_ok = false;
                        any_remaining_owned = true;
                    }
                } else {
                    // Modified by another plugin; release ownership without clobbering.
                    self.slots[i].owned = false;
                    all_ok = false;
                }
            }

            self.active = any_remaining_owned;
            return all_ok;
        }

        fn rollback(self: *Self, mem: anytype, count: usize) void {
            var any_remaining_owned = false;
            var i: usize = count;
            while (i > 0) {
                i -= 1;
                if (self.slots[i].owned) {
                    if (mem.writeExecutable(self.slots[i].addr, &self.slots[i].orig_bytes)) {
                        self.slots[i].owned = false;
                    } else {
                        any_remaining_owned = true;
                    }
                }
            }
            self.active = any_remaining_owned;
        }
    };
}

pub const CoreHooks = HookGroup(&CORE_SPECS);
pub const NhdHooks = HookGroup(&NHD_SPECS);

pub fn coreTargetArray(t: CoreHookTargets) [CORE_SPECS.len]u32 {
    return .{
        t.load_check_runeword,
        t.load_check_runeword,
        t.socket_check_runeword,
        t.create_runeword,
        t.release_progressive,
        t.release_progressive,
        t.release_progressive,
        t.release_progressive,
        t.release_progressive,
        t.release_progressive,
        t.progressive_remove,
        t.progressive_free,
        t.progressive_clear_states,
    };
}

pub fn nhdTargetArray(t: NhdHookTargets) [NHD_SPECS.len]u32 {
    return .{
        t.nhd_apply,
        t.nhd_apply,
        t.nhd_apply,
        t.nhd_check_1,
        t.nhd_check_2,
    };
}

// ============================================================================
// Host Unit Tests
// ============================================================================

fn FakeMemory(comptime specs: []const CallSiteSpec) type {
    return struct {
        const Self = @This();
        const Seg = struct { addr: u32, data: [5]u8 };

        segs: [specs.len]Seg,
        write_count: usize = 0,
        fail_read_addr: ?u32 = null,
        fail_write_addr: ?u32 = null,
        fail_write_index: ?usize = null,

        fn initVanilla() Self {
            var segs: [specs.len]Seg = undefined;
            for (specs, 0..) |s, i| {
                segs[i] = .{ .addr = s.addr, .data = encodeRel32Call(s.addr, s.vanilla_target) };
            }
            return .{ .segs = segs };
        }

        fn find(self: *Self, addr: u32, len: usize) ?*Seg {
            if (len != 5) return null;
            for (&self.segs) |*seg| {
                if (seg.addr == addr) return seg;
            }
            return null;
        }

        pub fn read(self: *Self, addr: u32, out: []u8) bool {
            if (self.fail_read_addr) |fa| {
                if (fa == addr) return false;
            }
            const seg = self.find(addr, out.len) orelse return false;
            @memcpy(out, &seg.data);
            return true;
        }

        pub fn writeExecutable(self: *Self, addr: u32, bytes: []const u8) bool {
            if (self.fail_write_addr) |fa| {
                if (fa == addr) return false;
            }
            if (self.fail_write_index) |fi| {
                if (self.write_count == fi) {
                    self.write_count += 1;
                    return false;
                }
            }
            const seg = self.find(addr, bytes.len) orelse return false;
            @memcpy(&seg.data, bytes);
            self.write_count += 1;
            return true;
        }
    };
}

test "encodeRel32Call supports high Wine/LAA base addresses without overflow" {
    const targets = [_]u32{ 0x8010_0000, 0xFFFF_FFF0, 0x0040_0000, 0x7FFF_FFFF };
    for (targets) |t| {
        const enc = encodeRel32Call(ADDR_CALL_RELEASE_DRAGON_TALON, t);
        try std.testing.expectEqual(@as(?u32, t), decodeRel32CallTarget(ADDR_CALL_RELEASE_DRAGON_TALON, enc));
    }
}

test "CoreHooks installs all 13 call sites, is idempotent, and restores cleanly" {
    var mem = FakeMemory(&CORE_SPECS).initVanilla();
    var hooks = CoreHooks{};
    const targets = coreTargetArray(.{
        .load_check_runeword = 0x8100_0100,
        .socket_check_runeword = 0x8100_0200,
        .create_runeword = 0x8100_0300,
        .release_progressive = 0x8100_0400,
        .progressive_remove = 0x8100_0500,
        .progressive_free = 0x8100_0600,
        .progressive_clear_states = 0x8100_0700,
    });

    const res = hooks.install(&mem, targets);
    try std.testing.expectEqual(InstallError.ok, res.status);
    try std.testing.expect(hooks.isInstalled());
    try std.testing.expectEqual(@as(usize, CORE_SPECS.len), mem.write_count);

    // Idempotent second install performs zero writes.
    try std.testing.expectEqual(InstallError.already_installed, hooks.install(&mem, targets).status);
    try std.testing.expectEqual(@as(usize, CORE_SPECS.len), mem.write_count);

    // Uninstall restores all 13 vanilla targets.
    try std.testing.expect(hooks.uninstall(&mem));
    try std.testing.expect(!hooks.isInstalled());
    for (CORE_SPECS, 0..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, spec.vanilla_target), decodeRel32CallTarget(spec.addr, mem.segs[i].data));
    }
}

test "NhdHooks rolls back on partial write failure and preserves externally modified sites on uninstall" {
    var mem = FakeMemory(&NHD_SPECS).initVanilla();
    var hooks = NhdHooks{};
    const targets = nhdTargetArray(.{
        .nhd_apply = 0x8200_0100,
        .nhd_check_1 = 0x8200_0200,
        .nhd_check_2 = 0x8200_0300,
    });

    mem.fail_write_index = 2;
    const fail_res = hooks.install(&mem, targets);
    try std.testing.expectEqual(InstallError.write_failed, fail_res.status);
    try std.testing.expectEqual(ADDR_CALL_NHD_APPLY_3, fail_res.failed_addr);
    try std.testing.expect(!hooks.isInstalled());
    for (NHD_SPECS, 0..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, spec.vanilla_target), decodeRel32CallTarget(spec.addr, mem.segs[i].data));
    }

    mem.fail_write_index = null;
    try std.testing.expectEqual(InstallError.ok, hooks.install(&mem, targets).status);

    const external = encodeRel32Call(ADDR_CALL_NHD_APPLY_1, 0x2000_9999);
    mem.segs[0].data = external;

    try std.testing.expect(!hooks.uninstall(&mem));
    try std.testing.expect(!hooks.isInstalled());
    try std.testing.expectEqualSlices(u8, &external, &mem.segs[0].data);
    for (NHD_SPECS[1..], 1..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, spec.vanilla_target), decodeRel32CallTarget(spec.addr, mem.segs[i].data));
    }
}

test "CoreHooks rejects byte mismatch without touching any site" {
    var mem = FakeMemory(&CORE_SPECS).initVanilla();
    mem.segs[5].data[0] = 0x90;

    var hooks = CoreHooks{};
    const targets = coreTargetArray(.{
        .load_check_runeword = 0x1000_0100,
        .socket_check_runeword = 0x1000_0200,
        .create_runeword = 0x1000_0300,
        .release_progressive = 0x1000_0400,
        .progressive_remove = 0x1000_0500,
        .progressive_free = 0x1000_0600,
        .progressive_clear_states = 0x1000_0700,
    });
    const res = hooks.install(&mem, targets);
    try std.testing.expectEqual(InstallError.byte_mismatch, res.status);
    try std.testing.expectEqual(CORE_SPECS[5].addr, res.failed_addr);
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
}

test "HookGroup treats all externally pre-patched sites as not owned" {
    var mem = FakeMemory(&NHD_SPECS).initVanilla();
    const targets = nhdTargetArray(.{
        .nhd_apply = 0x8200_0100,
        .nhd_check_1 = 0x8200_0200,
        .nhd_check_2 = 0x8200_0300,
    });
    // Pre-populate all sites with identical patched bytes as if another instance patched them.
    for (NHD_SPECS, 0..) |spec, i| {
        mem.segs[i].data = encodeRel32Call(spec.addr, targets[i]);
    }

    var hooks = NhdHooks{};
    const res = hooks.install(&mem, targets);
    try std.testing.expectEqual(InstallError.already_patched_externally, res.status);
    try std.testing.expect(res.status.isOk());
    try std.testing.expect(!hooks.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);

    // Uninstall must be a no-op and must not overwrite externally owned patches.
    try std.testing.expect(hooks.uninstall(&mem));
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
    for (NHD_SPECS, 0..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, targets[i]), decodeRel32CallTarget(spec.addr, mem.segs[i].data));
    }
}

test "HookGroup uninstall retains ownership on transient read/write failures so retry restores cleanly" {
    var mem = FakeMemory(&NHD_SPECS).initVanilla();
    var hooks = NhdHooks{};
    const targets = nhdTargetArray(.{
        .nhd_apply = 0x8200_0100,
        .nhd_check_1 = 0x8200_0200,
        .nhd_check_2 = 0x8200_0300,
    });

    try std.testing.expectEqual(InstallError.ok, hooks.install(&mem, targets).status);
    try std.testing.expect(hooks.isInstalled());

    // Transient read failure on site 1 leaves site 1 owned while restoring other sites.
    mem.fail_read_addr = ADDR_CALL_NHD_APPLY_2;
    try std.testing.expect(!hooks.uninstall(&mem));
    try std.testing.expect(hooks.isInstalled());
    try std.testing.expectEqual(@as(?u32, targets[1]), decodeRel32CallTarget(ADDR_CALL_NHD_APPLY_2, mem.segs[1].data));

    // Clear read failure, inject transient write failure on site 1 -> still retains ownership.
    mem.fail_read_addr = null;
    mem.fail_write_addr = ADDR_CALL_NHD_APPLY_2;
    try std.testing.expect(!hooks.uninstall(&mem));
    try std.testing.expect(hooks.isInstalled());
    try std.testing.expectEqual(@as(?u32, targets[1]), decodeRel32CallTarget(ADDR_CALL_NHD_APPLY_2, mem.segs[1].data));

    // Retry after write failure clears -> restores cleanly and releases ownership.
    mem.fail_write_addr = null;
    try std.testing.expect(hooks.uninstall(&mem));
    try std.testing.expect(!hooks.isInstalled());
    for (NHD_SPECS, 0..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, spec.vanilla_target), decodeRel32CallTarget(spec.addr, mem.segs[i].data));
    }
}
