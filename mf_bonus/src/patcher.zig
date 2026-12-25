const std = @import("std");

// ============================================================================
// Diablo II 1.14d Game.exe Fixed Virtual Addresses (ImageBase 0x00400000)
// ============================================================================

/// Unique MF aggregation call site inside `ITEMS_RollItemQuality` (`0x00558640`):
/// `0x00558714: E8 B7 FE FF FF  call 0x005585D0`
pub const ADDR_GET_MF_CALL: u32 = 0x00558714;

/// Vanilla 1.14d raw MF aggregation helper:
/// Custom register call: `ESI = pKiller (?*UnitAny)`, no stack args,
/// returns `EAX = raw MF (i32)`, preserves `EBX, ESI, EDI, EBP`.
pub const ADDR_ORIG_GET_MF_FUNC: u32 = 0x005585D0;

/// Vanilla 1.14d `AIGENERAL_GetMinionOwner`:
/// Custom register call: `ECX = pUnit (*UnitAny)`, no stack args,
/// returns `EAX = pOwner (?*UnitAny)`.
pub const ADDR_GET_MINION_OWNER: u32 = 0x0058F0D0;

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
        &encodeRel32Call(ADDR_GET_MF_CALL, ADDR_ORIG_GET_MF_FUNC),
        &[_]u8{ 0xE8, 0xB7, 0xFE, 0xFF, 0xFF },
    ));
}

pub const InstallStatus = enum {
    installed,
    already_installed,
    already_patched_externally,
    read_failed,
    byte_mismatch,
    write_failed,

    pub fn isOk(self: InstallStatus) bool {
        return switch (self) {
            .installed, .already_installed, .already_patched_externally => true,
            .read_failed, .byte_mismatch, .write_failed => false,
        };
    }
};

pub const UninstallStatus = enum {
    not_owned,
    restored,
    modified_by_other,
    read_failed,
    write_failed,
};

/// Manages installation and safe restoration of the single 1.14d raw MF
/// call-site hook (`0x00558714`) across a platform-independent memory seam.
pub const MfBonusHook = struct {
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    installed: bool = false,

    pub fn isInstalled(self: *const MfBonusHook) bool {
        return self.installed;
    }

    /// Strict vanilla byte verification and ownership isolation:
    /// 1. If already installed by this instance, returns `.already_installed`.
    /// 2. Reads current 5 bytes at `0x00558714`.
    /// 3. If bytes already match our target `CALL rel32`, succeeds without
    ///    claiming ownership (`installed` stays `false`).
    /// 4. Verifies current bytes match vanilla `E8 B7 FE FF FF`.
    /// 5. Writes `CALL rel32` to `hook_target`.
    pub fn install(self: *MfBonusHook, mem: anytype, hook_target: u32) InstallStatus {
        if (self.installed) return .already_installed;

        var current: [5]u8 = undefined;
        if (!mem.read(ADDR_GET_MF_CALL, &current)) return .read_failed;

        const patched = encodeRel32Call(ADDR_GET_MF_CALL, hook_target);
        if (std.mem.eql(u8, &current, &patched)) {
            return .already_patched_externally;
        }

        const expected = encodeRel32Call(ADDR_GET_MF_CALL, ADDR_ORIG_GET_MF_FUNC);
        if (!std.mem.eql(u8, &current, &expected)) return .byte_mismatch;

        if (!mem.writeExecutable(ADDR_GET_MF_CALL, &patched)) return .write_failed;

        self.orig_bytes = current;
        self.patched_bytes = patched;
        self.installed = true;
        return .installed;
    }

    /// Restores vanilla bytes only if this instance owns the hook and our
    /// exact patched bytes are still present. Retains `installed = true` on
    /// transient read/write failure so a retry can restore cleanly.
    pub fn uninstall(self: *MfBonusHook, mem: anytype) UninstallStatus {
        if (!self.installed) return .not_owned;

        var current: [5]u8 = undefined;
        if (!mem.read(ADDR_GET_MF_CALL, &current)) {
            return .read_failed;
        }

        if (std.mem.eql(u8, &current, &self.patched_bytes)) {
            if (mem.writeExecutable(ADDR_GET_MF_CALL, &self.orig_bytes)) {
                self.installed = false;
                return .restored;
            }
            return .write_failed;
        }

        // Another plugin modified this call site after us; release ownership without clobbering.
        self.installed = false;
        return .modified_by_other;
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
            .data = encodeRel32Call(ADDR_GET_MF_CALL, ADDR_ORIG_GET_MF_FUNC),
        };
    }

    pub fn read(self: *FakeMemory, addr: u32, out: []u8) bool {
        if (self.read_fail) return false;
        if (addr != ADDR_GET_MF_CALL or out.len != self.data.len) return false;
        @memcpy(out, &self.data);
        return true;
    }

    pub fn writeExecutable(self: *FakeMemory, addr: u32, bytes: []const u8) bool {
        if (self.write_fail) return false;
        if (addr != ADDR_GET_MF_CALL or bytes.len != self.data.len) return false;
        @memcpy(&self.data, bytes);
        self.write_count += 1;
        return true;
    }
};

test "encodeRel32Call handles high addresses above 0x80000000 without overflow" {
    const cases = [_]struct { site: u32, target: u32 }{
        .{ .site = ADDR_GET_MF_CALL, .target = 0x80100000 },
        .{ .site = ADDR_GET_MF_CALL, .target = 0xFFFF_FFF0 },
        .{ .site = ADDR_GET_MF_CALL, .target = 0x0040_0000 },
        .{ .site = ADDR_GET_MF_CALL, .target = 0x7FFF_FFFF },
    };

    for (cases) |c| {
        const encoded = encodeRel32Call(c.site, c.target);
        try std.testing.expectEqual(@as(?u32, c.target), decodeRel32CallTarget(c.site, encoded));
    }
}

test "MfBonusHook install and uninstall round-trip cleanly and are idempotent" {
    var mem = FakeMemory.initVanilla();
    var hook = MfBonusHook{};
    const hook_target: u32 = 0x80123450;

    try std.testing.expectEqual(InstallStatus.installed, hook.install(&mem, hook_target));
    try std.testing.expect(hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
    try std.testing.expectEqual(@as(?u32, hook_target), decodeRel32CallTarget(ADDR_GET_MF_CALL, mem.data));

    // Re-installing is an idempotent no-op.
    try std.testing.expectEqual(InstallStatus.already_installed, hook.install(&mem, hook_target));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    // Uninstall restores vanilla call target.
    try std.testing.expectEqual(UninstallStatus.restored, hook.uninstall(&mem));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqual(
        @as(?u32, ADDR_ORIG_GET_MF_FUNC),
        decodeRel32CallTarget(ADDR_GET_MF_CALL, mem.data),
    );

    // Second uninstall is a no-op.
    try std.testing.expectEqual(UninstallStatus.not_owned, hook.uninstall(&mem));
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
}

test "MfBonusHook treats pre-existing identical patch as externally owned" {
    const hook_target: u32 = 0x10002000;
    var mem = FakeMemory{
        .data = encodeRel32Call(ADDR_GET_MF_CALL, hook_target),
    };
    var hook = MfBonusHook{};

    const status = hook.install(&mem, hook_target);
    try std.testing.expectEqual(InstallStatus.already_patched_externally, status);
    try std.testing.expect(status.isOk());
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);

    // Uninstall must NOT overwrite externally owned bytes.
    try std.testing.expectEqual(UninstallStatus.not_owned, hook.uninstall(&mem));
    try std.testing.expectEqual(@as(?u32, hook_target), decodeRel32CallTarget(ADDR_GET_MF_CALL, mem.data));
}

test "MfBonusHook install rejects byte mismatch and read/write failures without corrupting state" {
    var mem = FakeMemory.initVanilla();
    mem.data[0] = 0x90;

    var hook = MfBonusHook{};
    try std.testing.expectEqual(InstallStatus.byte_mismatch, hook.install(&mem, 0x10001000));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);

    mem = FakeMemory.initVanilla();
    mem.read_fail = true;
    try std.testing.expectEqual(InstallStatus.read_failed, hook.install(&mem, 0x10001000));
    try std.testing.expect(!hook.isInstalled());

    mem.read_fail = false;
    mem.write_fail = true;
    try std.testing.expectEqual(InstallStatus.write_failed, hook.install(&mem, 0x10001000));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 0), mem.write_count);
}

test "MfBonusHook uninstall skips site modified by another plugin without clobbering" {
    var mem = FakeMemory.initVanilla();
    var hook = MfBonusHook{};

    try std.testing.expectEqual(InstallStatus.installed, hook.install(&mem, 0x10001000));

    const other_plugin_bytes = encodeRel32Call(ADDR_GET_MF_CALL, 0x20009999);
    mem.data = other_plugin_bytes;

    try std.testing.expectEqual(UninstallStatus.modified_by_other, hook.uninstall(&mem));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqualSlices(u8, &other_plugin_bytes, &mem.data);
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);
}

test "MfBonusHook uninstall retains installed state on read or write failure so retry restores it" {
    var mem = FakeMemory.initVanilla();
    var hook = MfBonusHook{};

    try std.testing.expectEqual(InstallStatus.installed, hook.install(&mem, 0x10001000));
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    mem.read_fail = true;
    try std.testing.expectEqual(UninstallStatus.read_failed, hook.uninstall(&mem));
    try std.testing.expect(hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 1), mem.write_count);

    mem.read_fail = false;
    mem.write_fail = true;
    try std.testing.expectEqual(UninstallStatus.write_failed, hook.uninstall(&mem));
    try std.testing.expect(hook.isInstalled());

    mem.write_fail = false;
    try std.testing.expectEqual(UninstallStatus.restored, hook.uninstall(&mem));
    try std.testing.expect(!hook.isInstalled());
    try std.testing.expectEqual(@as(usize, 2), mem.write_count);
    try std.testing.expectEqual(
        @as(?u32, ADDR_ORIG_GET_MF_FUNC),
        decodeRel32CallTarget(ADDR_GET_MF_CALL, mem.data),
    );
}
