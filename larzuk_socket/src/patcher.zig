const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Fixed Virtual Addresses (ImageBase 0x00400000)
// ============================================================================

/// Call site inside D2GAME_ClientJoin: `call 0x0055B620` (ECX=pGame, EDX=pPlayer).
pub const ADDR_CLIENT_JOIN_CALL: u32 = 0x0052D5E1;
pub const ADDR_CLIENT_JOIN_TARGET: u32 = 0x0055B620;

/// Call site inside Larzuk socket interaction: `call 0x005877C0` (ConsumeQuestReward).
pub const ADDR_LARZUK_CONSUME_REWARD_CALL: u32 = 0x0057A477;
pub const ADDR_LARZUK_CONSUME_REWARD_FUNC: u32 = 0x005877C0;

/// Call sites when Larzuk rejects an item: `call 0x00563C00` (DropItemAtPlayerCoords).
pub const ADDR_LARZUK_FAIL_CALL_A2F7: u32 = 0x0057A2F7;
pub const ADDR_LARZUK_FAIL_CALL_A34F: u32 = 0x0057A34F;
pub const ADDR_DROP_ITEM_AT_PLAYER_COORDS: u32 = 0x00563C00;

/// Vanilla 1.14d engine helper addresses used by the runtime FFI adapter.
pub const ADDR_GET_QUEST_DATA_FOR_GAME: u32 = 0x00543520; // void* __fastcall(pGame, pPlayer)
pub const ADDR_TEST_QUEST_BIT: u32 = 0x0065C310; // BOOL __stdcall(pQuestData, questId, bit)
pub const ADDR_SET_QUEST_BIT: u32 = 0x0065C360; // void __stdcall(pQuestData, questId, bit)
pub const ADDR_GET_UNIT: u32 = 0x00552F60; // UnitAny* __fastcall(pGame, dwType, stack: dwUnitId)
pub const ADDR_REMOVE_FROM_TRADE: u32 = 0x0055FE00; // void __fastcall(pGame, pItem, stack: pPlayer)
pub const ADDR_SET_ITEM_LOCATION: u32 = 0x00628280; // void __stdcall(pItem, nLocation)
pub const ADDR_PUT_ITEM_IN_INV: u32 = 0x00560200; // BOOL __usercall(ECX=file, EDX=line, stack: pGame, pPlayer, dwItemId, x, y, auto, send, inv)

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
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_CLIENT_JOIN_CALL, ADDR_CLIENT_JOIN_TARGET), &[_]u8{ 0xE8, 0x3A, 0xE0, 0x02, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_LARZUK_CONSUME_REWARD_CALL, ADDR_LARZUK_CONSUME_REWARD_FUNC), &[_]u8{ 0xE8, 0x44, 0xD3, 0x00, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_LARZUK_FAIL_CALL_A2F7, ADDR_DROP_ITEM_AT_PLAYER_COORDS), &[_]u8{ 0xE8, 0x04, 0x99, 0xFE, 0xFF }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(ADDR_LARZUK_FAIL_CALL_A34F, ADDR_DROP_ITEM_AT_PLAYER_COORDS), &[_]u8{ 0xE8, 0xAC, 0x98, 0xFE, 0xFF }));
}

pub const HookTargets = struct {
    join_hook: u32,
    socket_reward_hook: u32,
    safe_return_hook: u32,
};

const CallSiteSpec = struct {
    addr: u32,
    expected_vanilla_target: u32,
};

const CALL_SITE_SPECS = [_]CallSiteSpec{
    .{ .addr = ADDR_CLIENT_JOIN_CALL, .expected_vanilla_target = ADDR_CLIENT_JOIN_TARGET },
    .{ .addr = ADDR_LARZUK_CONSUME_REWARD_CALL, .expected_vanilla_target = ADDR_LARZUK_CONSUME_REWARD_FUNC },
    .{ .addr = ADDR_LARZUK_FAIL_CALL_A2F7, .expected_vanilla_target = ADDR_DROP_ITEM_AT_PLAYER_COORDS },
    .{ .addr = ADDR_LARZUK_FAIL_CALL_A34F, .expected_vanilla_target = ADDR_DROP_ITEM_AT_PLAYER_COORDS },
};

const HookSlot = struct {
    addr: u32 = 0,
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    installed: bool = false,
};

/// Manages verified installation, rollback, and safe restoration of all 4
/// Larzuk call-site hooks across a memory-protection seam.
pub const LarzukHooks = struct {
    slots: [CALL_SITE_SPECS.len]HookSlot = [_]HookSlot{.{}} ** CALL_SITE_SPECS.len,
    installed_count: usize = 0,

    pub fn isInstalled(self: *const LarzukHooks) bool {
        return self.installed_count == CALL_SITE_SPECS.len;
    }

    /// Two-phase install:
    /// 1. Verify all 4 call sites match vanilla 1.14d bytes before writing anything.
    /// 2. Patch all 4 sites; if any write fails, roll back already-patched sites.
    pub fn install(self: *LarzukHooks, mem: anytype, targets: HookTargets) bool {
        if (self.isInstalled()) return true;

        const hook_addrs = [CALL_SITE_SPECS.len]u32{
            targets.join_hook,
            targets.socket_reward_hook,
            targets.safe_return_hook,
            targets.safe_return_hook,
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
    pub fn uninstall(self: *LarzukHooks, mem: anytype) bool {
        if (self.installed_count == 0) return true;

        var all_restored = true;
        var i: usize = CALL_SITE_SPECS.len;
        while (i > 0) {
            i -= 1;
            if (!self.slots[i].installed) continue;

            var current: [5]u8 = undefined;
            const still_ours = mem.read(self.slots[i].addr, &current) and
                std.mem.eql(u8, &current, &self.slots[i].patched_bytes);

            if (still_ours) {
                if (!mem.writeExecutable(self.slots[i].addr, &self.slots[i].orig_bytes)) {
                    all_restored = false;
                }
            } else {
                all_restored = false;
            }

            self.slots[i].installed = false;
        }

        self.installed_count = 0;
        return all_restored;
    }

    fn rollback(self: *LarzukHooks, mem: anytype, count: usize) void {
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
    data: [5]u8 = [_]u8{0} ** 5,
};

const FakeMemory = struct {
    segments: [CALL_SITE_SPECS.len]FakeSegment,
    write_count: usize = 0,
    fail_on_write_index: ?usize = null,

    fn initVanilla() FakeMemory {
        var segments: [CALL_SITE_SPECS.len]FakeSegment = undefined;
        for (CALL_SITE_SPECS, 0..) |spec, i| {
            segments[i] = .{
                .addr = spec.addr,
                .data = encodeRel32Call(spec.addr, spec.expected_vanilla_target),
            };
        }
        return .{ .segments = segments };
    }

    fn find(self: *FakeMemory, addr: u32, len: usize) ?*FakeSegment {
        if (len != 5) return null;
        for (&self.segments) |*seg| {
            if (seg.addr == addr) return seg;
        }
        return null;
    }

    pub fn read(self: *FakeMemory, addr: u32, out: []u8) bool {
        const seg = self.find(addr, out.len) orelse return false;
        @memcpy(out, &seg.data);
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
        @memcpy(&seg.data, bytes);
        self.write_count += 1;
        return true;
    }
};

test "encodeRel32Call handles high addresses above 0x80000000 without overflow" {
    const cases = [_]struct { site: u32, target: u32 }{
        .{ .site = ADDR_CLIENT_JOIN_CALL, .target = 0x8010_0000 },
        .{ .site = ADDR_LARZUK_CONSUME_REWARD_CALL, .target = 0xFFFF_FFF0 },
        .{ .site = ADDR_LARZUK_FAIL_CALL_A2F7, .target = 0x0040_0000 },
        .{ .site = ADDR_LARZUK_FAIL_CALL_A34F, .target = 0x7FFF_FFFF },
    };

    for (cases) |c| {
        const encoded = encodeRel32Call(c.site, c.target);
        try std.testing.expectEqual(@as(?u32, c.target), decodeRel32CallTarget(c.site, encoded));
    }
}

test "LarzukHooks installs all 4 sites, is idempotent, and restores cleanly on uninstall" {
    var mem = FakeMemory.initVanilla();
    var hooks = LarzukHooks{};
    const targets = HookTargets{
        .join_hook = 0x8123_4000,
        .socket_reward_hook = 0x8123_4100,
        .safe_return_hook = 0x8123_4200,
    };

    try std.testing.expect(hooks.install(&mem, targets));
    try std.testing.expect(hooks.isInstalled());
    try std.testing.expectEqual(@as(usize, 4), mem.write_count);

    try std.testing.expectEqual(@as(?u32, targets.join_hook), decodeRel32CallTarget(ADDR_CLIENT_JOIN_CALL, mem.segments[0].data));
    try std.testing.expectEqual(@as(?u32, targets.socket_reward_hook), decodeRel32CallTarget(ADDR_LARZUK_CONSUME_REWARD_CALL, mem.segments[1].data));
    try std.testing.expectEqual(@as(?u32, targets.safe_return_hook), decodeRel32CallTarget(ADDR_LARZUK_FAIL_CALL_A2F7, mem.segments[2].data));
    try std.testing.expectEqual(@as(?u32, targets.safe_return_hook), decodeRel32CallTarget(ADDR_LARZUK_FAIL_CALL_A34F, mem.segments[3].data));

    // Repeated install performs zero writes.
    try std.testing.expect(hooks.install(&mem, targets));
    try std.testing.expectEqual(@as(usize, 4), mem.write_count);

    // Uninstall restores all 4 vanilla call targets.
    try std.testing.expect(hooks.uninstall(&mem));
    try std.testing.expect(!hooks.isInstalled());
    for (CALL_SITE_SPECS, 0..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, spec.expected_vanilla_target), decodeRel32CallTarget(spec.addr, mem.segments[i].data));
    }
}

test "LarzukHooks refuses to write any site if one site does not match vanilla bytes" {
    var mem = FakeMemory.initVanilla();
    // Corrupt site 2 (0x0057A2F7) as if another plugin or wrong binary is loaded.
    mem.segments[2].data = .{ 0x90, 0x90, 0x90, 0x90, 0x90 };

    var hooks = LarzukHooks{};
    try std.testing.expect(!hooks.install(&mem, .{
        .join_hook = 0x1000_1000,
        .socket_reward_hook = 0x1000_2000,
        .safe_return_hook = 0x1000_3000,
    }));
    try std.testing.expect(!hooks.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
}

test "LarzukHooks rolls back earlier writes if a later write fails" {
    var mem = FakeMemory.initVanilla();
    mem.fail_on_write_index = 2; // Fail on the 3rd hook write

    var hooks = LarzukHooks{};
    try std.testing.expect(!hooks.install(&mem, .{
        .join_hook = 0x1000_1000,
        .socket_reward_hook = 0x1000_2000,
        .safe_return_hook = 0x1000_3000,
    }));
    try std.testing.expect(!hooks.isInstalled());

    // All 4 sites must remain at vanilla bytes after rollback.
    for (CALL_SITE_SPECS, 0..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, spec.expected_vanilla_target), decodeRel32CallTarget(spec.addr, mem.segments[i].data));
    }
}

test "LarzukHooks uninstall skips externally overwritten sites without clobbering them" {
    var mem = FakeMemory.initVanilla();
    var hooks = LarzukHooks{};
    try std.testing.expect(hooks.install(&mem, .{
        .join_hook = 0x1000_1000,
        .socket_reward_hook = 0x1000_2000,
        .safe_return_hook = 0x1000_3000,
    }));

    // Simulate another plugin chaining over site 0 after us.
    const external_hook = encodeRel32Call(ADDR_CLIENT_JOIN_CALL, 0x2000_9999);
    mem.segments[0].data = external_hook;

    // Uninstall returns false (partial) while preserving site 0 and restoring sites 1..3.
    try std.testing.expect(!hooks.uninstall(&mem));
    try std.testing.expect(!hooks.isInstalled());
    try std.testing.expectEqualSlices(u8, &external_hook, &mem.segments[0].data);
    for (CALL_SITE_SPECS[1..], 1..) |spec, i| {
        try std.testing.expectEqual(@as(?u32, spec.expected_vanilla_target), decodeRel32CallTarget(spec.addr, mem.segments[i].data));
    }
}
