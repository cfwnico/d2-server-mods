const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Fixed Virtual Addresses (ImageBase 0x00400000)
// ============================================================================

/// Single server-side call site to `MISSILES_CalculateDamageData`:
/// `0x0059F91A: E8 41 BF 0A 00  call 0x0064B860`
pub const ADDR_CALC_MISSILE_DMG_CALL: u32 = 0x0059F91A;

/// Vanilla 1.14d `MISSILES_CalculateDamageData`:
/// `__stdcall(D2DamageStrc* pDamage, UnitAny* pOwner, UnitAny* pSrcMissile, UnitAny* pMissile, i32 nSkillLevel) -> void`
pub const ADDR_MISSILES_CALCULATE_DAMAGE_DATA: u32 = 0x0064B860;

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
    std.debug.assert(std.mem.eql(
        u8,
        &encodeRel32Call(ADDR_CALC_MISSILE_DMG_CALL, ADDR_MISSILES_CALCULATE_DAMAGE_DATA),
        &[_]u8{ 0xE8, 0x41, 0xBF, 0x0A, 0x00 },
    ));
}

/// Manages installation and safe restoration of the single 1.14d
/// `MISSILES_CalculateDamageData` call-site hook across a memory-protection seam.
pub const ViperBugFixHook = struct {
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    installed: bool = false,

    pub fn isInstalled(self: *const ViperBugFixHook) bool {
        return self.installed;
    }

    /// Strict vanilla byte verification before writing:
    /// 1. If already installed by this instance, returns true (idempotent).
    /// 2. Reads and verifies the 5 bytes at `0x0059F91A` match vanilla `E8 41 BF 0A 00`.
    /// 3. Writes the `CALL rel32` to `hook_target`.
    pub fn install(self: *ViperBugFixHook, mem: anytype, hook_target: u32) bool {
        if (self.installed) return true;

        var current: [5]u8 = undefined;
        if (!mem.read(ADDR_CALC_MISSILE_DMG_CALL, &current)) return false;

        const expected = encodeRel32Call(ADDR_CALC_MISSILE_DMG_CALL, ADDR_MISSILES_CALCULATE_DAMAGE_DATA);
        if (!std.mem.eql(u8, &current, &expected)) return false;

        const patched = encodeRel32Call(ADDR_CALC_MISSILE_DMG_CALL, hook_target);
        if (!mem.writeExecutable(ADDR_CALC_MISSILE_DMG_CALL, &patched)) return false;

        self.orig_bytes = current;
        self.patched_bytes = patched;
        self.installed = true;
        return true;
    }

    /// Restores the vanilla call instruction only if our exact patched bytes are
    /// still present (prevents clobbering hooks chained by other plugins).
    /// Retains `installed = true` when reading or writing fails so a retry can
    /// restore the site cleanly.
    pub fn uninstall(self: *ViperBugFixHook, mem: anytype) bool {
        if (!self.installed) return true;

        var current: [5]u8 = undefined;
        if (!mem.read(ADDR_CALC_MISSILE_DMG_CALL, &current)) {
            return false;
        }

        if (std.mem.eql(u8, &current, &self.patched_bytes)) {
            if (mem.writeExecutable(ADDR_CALC_MISSILE_DMG_CALL, &self.orig_bytes)) {
                self.installed = false;
                return true;
            }
            return false;
        }

        // Another plugin modified this call site after us; do not clobber it.
        self.installed = false;
        return false;
    }
};

// ============================================================================
// Host Unit Tests (In-Memory Adapter at the Memory-Protection Seam)
// ============================================================================

const FakeMemory = struct {
    data: [5]u8,
    read_fail: bool = false,
    write_fail: bool = false,
    write_count: usize = 0,

    fn initVanilla() FakeMemory {
        return .{
            .data = encodeRel32Call(ADDR_CALC_MISSILE_DMG_CALL, ADDR_MISSILES_CALCULATE_DAMAGE_DATA),
        };
    }

    pub fn read(self: *FakeMemory, addr: u32, out: []u8) bool {
        if (self.read_fail) return false;
        if (addr != ADDR_CALC_MISSILE_DMG_CALL or out.len != self.data.len) return false;
        @memcpy(out, &self.data);
        return true;
    }

    pub fn writeExecutable(self: *FakeMemory, addr: u32, bytes: []const u8) bool {
        if (self.write_fail) return false;
        if (addr != ADDR_CALC_MISSILE_DMG_CALL or bytes.len != self.data.len) return false;
        @memcpy(&self.data, bytes);
        self.write_count += 1;
        return true;
    }
};

test "encodeRel32Call handles high addresses above 0x80000000 without overflow" {
    const cases = [_]struct { site: u32, target: u32 }{
        .{ .site = ADDR_CALC_MISSILE_DMG_CALL, .target = 0x80100000 },
        .{ .site = ADDR_CALC_MISSILE_DMG_CALL, .target = 0xFFFF_FFF0 },
        .{ .site = ADDR_CALC_MISSILE_DMG_CALL, .target = 0x0040_0000 },
        .{ .site = ADDR_CALC_MISSILE_DMG_CALL, .target = 0x7FFF_FFFF },
    };

    for (cases) |c| {
        const encoded = encodeRel32Call(c.site, c.target);
        try std.testing.expectEqual(@as(?u32, c.target), decodeRel32CallTarget(c.site, encoded));
    }
}

test "ViperBugFixHook install and uninstall round-trip cleanly and are idempotent" {
    var mem = FakeMemory.initVanilla();
    var hook = ViperBugFixHook{};
    const hook_target: u32 = 0x80123450;

    try std.testing.expect(hook.install(&mem, hook_target));
    try std.testing.expect(hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqual(@as(?u32, hook_target), decodeRel32CallTarget(ADDR_CALC_MISSILE_DMG_CALL, mem.data));

    // Re-installing is an idempotent no-op.
    try std.testing.expect(hook.install(&mem, hook_target));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    // Uninstall restores vanilla call target.
    try std.testing.expect(hook.uninstall(&mem));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqual(
        @as(?u32, ADDR_MISSILES_CALCULATE_DAMAGE_DATA),
        decodeRel32CallTarget(ADDR_CALC_MISSILE_DMG_CALL, mem.data),
    );

    // Second uninstall is a no-op.
    try std.testing.expect(hook.uninstall(&mem));
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
}

test "ViperBugFixHook install rejects byte mismatch without writing" {
    var mem = FakeMemory.initVanilla();
    mem.data[0] = 0x90;

    var hook = ViperBugFixHook{};
    try std.testing.expect(!hook.install(&mem, 0x10001000));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
}

test "ViperBugFixHook install fails cleanly on read or write failure" {
    var mem = FakeMemory.initVanilla();
    var hook = ViperBugFixHook{};

    mem.read_fail = true;
    try std.testing.expect(!hook.install(&mem, 0x10001000));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);

    mem.read_fail = false;
    mem.write_fail = true;
    try std.testing.expect(!hook.install(&mem, 0x10001000));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
}

test "ViperBugFixHook uninstall skips site modified by another plugin without clobbering" {
    var mem = FakeMemory.initVanilla();
    var hook = ViperBugFixHook{};

    try std.testing.expect(hook.install(&mem, 0x10001000));

    // Simulate another plugin chaining onto 0x0059F91A after us.
    const other_plugin_bytes = encodeRel32Call(ADDR_CALC_MISSILE_DMG_CALL, 0x20009999);
    mem.data = other_plugin_bytes;

    try std.testing.expect(!hook.uninstall(&mem));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqualSlices(u8, &other_plugin_bytes, &mem.data);
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
}

test "ViperBugFixHook uninstall retains installed state on read or write failure so retry restores it" {
    var mem = FakeMemory.initVanilla();
    var hook = ViperBugFixHook{};

    try std.testing.expect(hook.install(&mem, 0x10001000));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    mem.read_fail = true;
    try std.testing.expect(!hook.uninstall(&mem));
    try std.testing.expect(hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    mem.read_fail = false;
    mem.write_fail = true;
    try std.testing.expect(!hook.uninstall(&mem));
    try std.testing.expect(hook.isInstalled());

    mem.write_fail = false;
    try std.testing.expect(hook.uninstall(&mem));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqual(
        @as(?u32, ADDR_MISSILES_CALCULATE_DAMAGE_DATA),
        decodeRel32CallTarget(ADDR_CALC_MISSILE_DMG_CALL, mem.data),
    );
}
