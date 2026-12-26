const std = @import("std");

pub const MIN_VALID_PTR: u32 = 0x10000;

/// Encode a 32-bit x86 `CALL rel32` (0xE8) using wrapping unsigned arithmetic
/// so high Wine/LAA DLL base addresses (>= 0x80000000) never overflow in ReleaseSafe.
pub fn encodeRel32Call(call_site: u32, target: u32) [5]u8 {
    const rel: u32 = target -% call_site -% 5;
    var out: [5]u8 = undefined;
    out[0] = 0xE8;
    std.mem.writeInt(u32, out[1..5], rel, .little);
    return out;
}

/// Decode the target virtual address of a 5-byte `CALL rel32` instruction.
pub fn decodeRel32CallTarget(call_site: u32, instr: [5]u8) ?u32 {
    if (instr[0] != 0xE8) return null;
    const rel = std.mem.readInt(u32, instr[1..5], .little);
    return call_site +% 5 +% rel;
}

/// Encode a 32-bit x86 `JMP rel32` (0xE9) + NOP padding (`0x90`) to `len` bytes (`len >= 5`)
/// using wrapping unsigned arithmetic.
pub fn encodeRel32Jmp(comptime len: usize, site: u32, target: u32) [len]u8 {
    comptime std.debug.assert(len >= 5);
    const rel: u32 = target -% site -% 5;
    var out = [_]u8{0x90} ** len;
    out[0] = 0xE9;
    std.mem.writeInt(u32, out[1..5], rel, .little);
    return out;
}

/// Decode the target virtual address of an x86 `JMP rel32` instruction.
pub fn decodeRel32JmpTarget(site: u32, instr: []const u8) ?u32 {
    if (instr.len < 5 or instr[0] != 0xE9) return null;
    const rel = std.mem.readInt(u32, instr[1..5], .little);
    return site +% 5 +% rel;
}

/// Decode a chainable `JMP rel32` + `NOP` padding prologue (`0xE9 rel32 [0x90...]`),
/// returning the previous detour target only when all trailing padding bytes are `0x90`
/// and the target exceeds `MIN_VALID_PTR`.
pub fn decodeChainedJmpTarget(site: u32, instr: []const u8) ?u32 {
    const target = decodeRel32JmpTarget(site, instr) orelse return null;
    if (target <= MIN_VALID_PTR) return null;
    for (instr[5..]) |b| {
        if (b != 0x90) return null;
    }
    return target;
}

/// Read-only signature check verifying exact expected bytes at `site` before patching.
pub fn verifyBytes(mem: anytype, site: u32, expected: []const u8) bool {
    var actual: [16]u8 = undefined;
    if (expected.len == 0 or expected.len > actual.len) return false;
    if (!mem.read(site, actual[0..expected.len])) return false;
    return std.mem.eql(u8, actual[0..expected.len], expected);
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

// ============================================================================
// 1. CallSiteHook: 5-byte `CALL rel32` wrapper (chainable or strict vanilla)
// ============================================================================

pub const CallSiteHook = struct {
    site: u32,
    expected_vanilla_target: u32,
    allow_chaining: bool = true,
    prev_target: u32 = 0,
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    installed: bool = false,

    pub fn isInstalled(self: *const CallSiteHook) bool {
        return self.installed;
    }

    pub fn install(self: *CallSiteHook, mem: anytype, hook_target: u32, prev_out: ?*usize) InstallStatus {
        if (self.installed) return .already_installed;

        var current: [5]u8 = undefined;
        if (!mem.read(self.site, &current)) return .read_failed;

        const patched = encodeRel32Call(self.site, hook_target);
        if (std.mem.eql(u8, &current, &patched)) {
            return .already_patched_externally;
        }

        const cur_target = decodeRel32CallTarget(self.site, current) orelse return .byte_mismatch;
        if (!self.allow_chaining and cur_target != self.expected_vanilla_target) {
            return .byte_mismatch;
        }
        if (cur_target <= MIN_VALID_PTR) return .byte_mismatch;

        // Publish chained target BEFORE patching code so concurrent callers entering the
        // new hook trampoline immediately observe the valid previous target (zero race window).
        const saved_prev = if (prev_out) |p| p.* else 0;
        if (prev_out) |p| p.* = @as(usize, cur_target);

        if (!mem.writeExecutable(self.site, &patched)) {
            if (prev_out) |p| p.* = saved_prev;
            return .write_failed;
        }

        self.prev_target = cur_target;
        self.orig_bytes = current;
        self.patched_bytes = patched;
        self.installed = true;
        return .installed;
    }

    pub fn uninstall(self: *CallSiteHook, mem: anytype) UninstallStatus {
        if (!self.installed) return .not_owned;

        var current: [5]u8 = undefined;
        if (!mem.read(self.site, &current)) return .read_failed;

        if (std.mem.eql(u8, &current, &self.patched_bytes)) {
            if (mem.writeExecutable(self.site, &self.orig_bytes)) {
                self.installed = false;
                return .restored;
            }
            return .write_failed;
        }

        self.installed = false;
        return .modified_by_other;
    }
};

// ============================================================================
// 2. DataSlotHook: 4-byte `.data` function pointer table chained hook
// ============================================================================

pub const DataSlotHook = struct {
    slot_addr: u32,
    expected_vanilla_fn: u32,
    allow_chaining: bool = true,
    prev_fn: u32 = 0,
    installed_fn: u32 = 0,
    installed: bool = false,

    pub fn isInstalled(self: *const DataSlotHook) bool {
        return self.installed;
    }

    pub fn install(self: *DataSlotHook, mem: anytype, hook_fn: u32, prev_out: ?*usize) InstallStatus {
        if (self.installed) return .already_installed;

        var cur_bytes: [4]u8 = undefined;
        if (!mem.read(self.slot_addr, &cur_bytes)) return .read_failed;

        const cur_ptr = std.mem.readInt(u32, &cur_bytes, .little);
        if (cur_ptr == hook_fn) {
            return .already_patched_externally;
        }
        if (cur_ptr <= MIN_VALID_PTR) return .byte_mismatch;
        if (!self.allow_chaining and cur_ptr != self.expected_vanilla_fn) {
            return .byte_mismatch;
        }

        // Publish chained target BEFORE patching slot pointer (zero race window).
        const saved_prev = if (prev_out) |p| p.* else 0;
        if (prev_out) |p| p.* = @as(usize, cur_ptr);

        var new_bytes: [4]u8 = undefined;
        std.mem.writeInt(u32, &new_bytes, hook_fn, .little);
        if (!mem.writeExecutable(self.slot_addr, &new_bytes)) {
            if (prev_out) |p| p.* = saved_prev;
            return .write_failed;
        }

        self.prev_fn = cur_ptr;
        self.installed_fn = hook_fn;
        self.installed = true;
        return .installed;
    }

    pub fn uninstall(self: *DataSlotHook, mem: anytype) UninstallStatus {
        if (!self.installed) return .not_owned;

        var cur_bytes: [4]u8 = undefined;
        if (!mem.read(self.slot_addr, &cur_bytes)) return .read_failed;

        const cur_ptr = std.mem.readInt(u32, &cur_bytes, .little);
        if (cur_ptr == self.installed_fn) {
            var orig_bytes: [4]u8 = undefined;
            std.mem.writeInt(u32, &orig_bytes, self.prev_fn, .little);
            if (mem.writeExecutable(self.slot_addr, &orig_bytes)) {
                self.installed = false;
                return .restored;
            }
            return .write_failed;
        }

        self.installed = false;
        return .modified_by_other;
    }
};

// ============================================================================
// 3. InlineDetourHook: `len`-byte (`>= 5`) exact-prologue or chainable `JMP rel32` detour
// ============================================================================

pub fn InlineDetourHook(comptime len: usize) type {
    comptime std.debug.assert(len >= 5);
    return struct {
        const Self = @This();

        site: u32,
        expected_orig: [len]u8,
        allow_chaining: bool = false,
        prev_target: u32 = 0,
        orig_bytes: [len]u8 = [_]u8{0} ** len,
        patched_bytes: [len]u8 = [_]u8{0} ** len,
        installed: bool = false,

        pub fn isInstalled(self: *const Self) bool {
            return self.installed;
        }

        /// Read-only pre-check: matches either exact vanilla prologue bytes or (when
        /// `allow_chaining == true`) an existing `JMP rel32 + NOP*` detour (e.g. d2gs srvtrace).
        pub fn matchesSignature(self: *const Self, mem: anytype) bool {
            var current: [len]u8 = undefined;
            if (!mem.read(self.site, &current)) return false;
            if (std.mem.eql(u8, &current, &self.expected_orig)) return true;
            if (self.allow_chaining and decodeChainedJmpTarget(self.site, &current) != null) return true;
            return false;
        }

        pub fn install(self: *Self, mem: anytype, detour_target: u32) InstallStatus {
            return self.installChained(mem, detour_target, 0, null);
        }

        pub fn installChained(
            self: *Self,
            mem: anytype,
            detour_target: u32,
            fallback_trampoline: usize,
            prev_out: ?*usize,
        ) InstallStatus {
            if (self.installed) return .already_installed;

            var current: [len]u8 = undefined;
            if (!mem.read(self.site, &current)) return .read_failed;

            const patched = encodeRel32Jmp(len, self.site, detour_target);
            if (std.mem.eql(u8, &current, &patched)) {
                return .already_patched_externally;
            }

            var resolved_prev: usize = fallback_trampoline;
            var chained_target: u32 = 0;

            if (std.mem.eql(u8, &current, &self.expected_orig)) {
                resolved_prev = fallback_trampoline;
                chained_target = 0;
            } else if (self.allow_chaining) {
                const existing = decodeChainedJmpTarget(self.site, &current) orelse return .byte_mismatch;
                resolved_prev = @as(usize, existing);
                chained_target = existing;
            } else {
                return .byte_mismatch;
            }

            // Publish chained target BEFORE patching code (zero race window).
            const saved_prev = if (prev_out) |p| p.* else 0;
            if (prev_out) |p| p.* = resolved_prev;

            if (!mem.writeExecutable(self.site, &patched)) {
                if (prev_out) |p| p.* = saved_prev;
                return .write_failed;
            }

            self.orig_bytes = current;
            self.prev_target = chained_target;
            self.patched_bytes = patched;
            self.installed = true;
            return .installed;
        }

        pub fn uninstall(self: *Self, mem: anytype) UninstallStatus {
            if (!self.installed) return .not_owned;

            var current: [len]u8 = undefined;
            if (!mem.read(self.site, &current)) return .read_failed;

            if (std.mem.eql(u8, &current, &self.patched_bytes)) {
                if (mem.writeExecutable(self.site, &self.orig_bytes)) {
                    self.installed = false;
                    return .restored;
                }
                return .write_failed;
            }

            self.installed = false;
            return .modified_by_other;
        }
    };
}

// ============================================================================
// Host Unit Tests (FakeMemory Seam)
// ============================================================================

const FakeMemory = struct {
    base: u32,
    buf: [64]u8 = [_]u8{0} ** 64,
    len: usize,
    read_fail: bool = false,
    write_fail: bool = false,
    write_count: usize = 0,

    fn init(base: u32, bytes: []const u8) FakeMemory {
        var m = FakeMemory{ .base = base, .len = bytes.len };
        @memcpy(m.buf[0..bytes.len], bytes);
        return m;
    }

    pub fn read(self: *FakeMemory, addr: u32, out: []u8) bool {
        if (self.read_fail) return false;
        if (addr < self.base) return false;
        const off: usize = @intCast(addr - self.base);
        if (off + out.len > self.len) return false;
        @memcpy(out, self.buf[off .. off + out.len]);
        return true;
    }

    pub fn writeExecutable(self: *FakeMemory, addr: u32, bytes: []const u8) bool {
        if (self.write_fail) return false;
        if (addr < self.base) return false;
        const off: usize = @intCast(addr - self.base);
        if (off + bytes.len > self.len) return false;
        @memcpy(self.buf[off .. off + bytes.len], bytes);
        self.write_count += 1;
        return true;
    }
};

test "wrapping rel32 CALL and JMP handle high Wine/LAA addresses without overflow" {
    const targets = [_]u32{ 0x8000_0000, 0x8012_3456, 0xFFFF_FF00, 0x0040_1234 };
    for (targets) |t| {
        const call_bytes = encodeRel32Call(0x00539804, t);
        try std.testing.expectEqual(@as(?u32, t), decodeRel32CallTarget(0x00539804, call_bytes));

        const jmp_bytes = encodeRel32Jmp(6, 0x00554190, t);
        try std.testing.expectEqual(@as(?u32, t), decodeRel32JmpTarget(0x00554190, &jmp_bytes));
        try std.testing.expectEqual(@as(u8, 0x90), jmp_bytes[5]);
    }
}

test "CallSiteHook supports chaining, idempotency, ownership isolation, and retry on uninstall" {
    const site: u32 = 0x00539804;
    const vanilla: u32 = 0x005345A0;
    const hook_a: u32 = 0x8010_0000;
    const hook_b: u32 = 0x8220_0000;

    var mem = FakeMemory.init(site, &encodeRel32Call(site, vanilla));
    var a = CallSiteHook{ .site = site, .expected_vanilla_target = vanilla };
    var b = CallSiteHook{ .site = site, .expected_vanilla_target = vanilla };
    var prev_a: usize = 0;
    var prev_b: usize = 0;

    try std.testing.expectEqual(InstallStatus.installed, a.install(&mem, hook_a, &prev_a));
    try std.testing.expectEqual(@as(usize, vanilla), prev_a);
    try std.testing.expectEqual(InstallStatus.already_installed, a.install(&mem, hook_a, &prev_a));

    // Another hook instance seeing identical patched bytes treats as external without owning
    var dup = CallSiteHook{ .site = site, .expected_vanilla_target = vanilla };
    try std.testing.expectEqual(InstallStatus.already_patched_externally, dup.install(&mem, hook_a, null));
    try std.testing.expect(!dup.isInstalled());

    // Chain B on top of A
    try std.testing.expectEqual(InstallStatus.installed, b.install(&mem, hook_b, &prev_b));
    try std.testing.expectEqual(@as(usize, hook_a), prev_b);

    // Out-of-order uninstall of A does not clobber B
    try std.testing.expectEqual(UninstallStatus.modified_by_other, a.uninstall(&mem));
    try std.testing.expectEqual(@as(?u32, hook_b), decodeRel32CallTarget(site, mem.buf[0..5].*));

    // Transient write failure during B uninstall retains ownership so retry succeeds
    mem.write_fail = true;
    try std.testing.expectEqual(UninstallStatus.write_failed, b.uninstall(&mem));
    try std.testing.expect(b.isInstalled());
    mem.write_fail = false;
    try std.testing.expectEqual(UninstallStatus.restored, b.uninstall(&mem));
    try std.testing.expect(!b.isInstalled());
    try std.testing.expectEqual(@as(?u32, hook_a), decodeRel32CallTarget(site, mem.buf[0..5].*));
}

test "DataSlotHook chains .data table pointers and restores safely" {
    const slot: u32 = 0x006E0DC0;
    const vanilla: u32 = 0x0054A5D0;
    const hook_fn: u32 = 0x8100_4321;

    var orig_bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &orig_bytes, vanilla, .little);
    var mem = FakeMemory.init(slot, &orig_bytes);

    var h = DataSlotHook{ .slot_addr = slot, .expected_vanilla_fn = vanilla };
    var prev: usize = 0;
    try std.testing.expectEqual(InstallStatus.installed, h.install(&mem, hook_fn, &prev));
    try std.testing.expectEqual(@as(usize, vanilla), prev);
    try std.testing.expectEqual(hook_fn, std.mem.readInt(u32, mem.buf[0..4], .little));

    // Retry on read failure
    mem.read_fail = true;
    try std.testing.expectEqual(UninstallStatus.read_failed, h.uninstall(&mem));
    try std.testing.expect(h.isInstalled());
    mem.read_fail = false;

    try std.testing.expectEqual(UninstallStatus.restored, h.uninstall(&mem));
    try std.testing.expectEqual(vanilla, std.mem.readInt(u32, mem.buf[0..4], .little));
}

test "InlineDetourHook validates exact vanilla prologue bytes and restores cleanly" {
    const site: u32 = 0x00554190;
    const vanilla = [6]u8{ 0x55, 0x8B, 0xEC, 0x8B, 0x45, 0x08 };
    const target: u32 = 0x8020_1111;

    var mem = FakeMemory.init(site, &vanilla);
    var h = InlineDetourHook(6){ .site = site, .expected_orig = vanilla };

    try std.testing.expectEqual(InstallStatus.installed, h.install(&mem, target));
    try std.testing.expectEqual(@as(?u32, target), decodeRel32JmpTarget(site, mem.buf[0..6]));
    try std.testing.expectEqual(@as(u8, 0x90), mem.buf[5]);

    try std.testing.expectEqual(UninstallStatus.restored, h.uninstall(&mem));
    try std.testing.expectEqualSlices(u8, &vanilla, mem.buf[0..6]);

    // Byte mismatch rejects write
    mem.buf[0] = 0xCC;
    try std.testing.expectEqual(InstallStatus.byte_mismatch, h.install(&mem, target));
    try std.testing.expect(!h.isInstalled());
}

test "prev_out is published before writeExecutable and restored on write failure" {
    const RaceProbeMemory = struct {
        base: u32,
        buf: [16]u8 = [_]u8{0} ** 16,
        len: usize,
        observed_prev: usize = 0,
        prev_ptr: *const usize,
        fail_write: bool = false,

        pub fn read(self: *@This(), addr: u32, out: []u8) bool {
            if (addr < self.base) return false;
            const off: usize = @intCast(addr - self.base);
            if (off + out.len > self.len) return false;
            @memcpy(out, self.buf[off .. off + out.len]);
            return true;
        }

        pub fn writeExecutable(self: *@This(), addr: u32, bytes: []const u8) bool {
            self.observed_prev = self.prev_ptr.*;
            if (self.fail_write) return false;
            if (addr < self.base) return false;
            const off: usize = @intCast(addr - self.base);
            if (off + bytes.len > self.len) return false;
            @memcpy(self.buf[off .. off + bytes.len], bytes);
            return true;
        }
    };

    // 1. CallSiteHook publishes prev_out BEFORE writeExecutable
    const call_site: u32 = 0x00539804;
    const orig_call: u32 = 0x005345A0;
    var prev_call: usize = 0xDEAD;
    var call_mem = RaceProbeMemory{ .base = call_site, .len = 5, .prev_ptr = &prev_call };
    @memcpy(call_mem.buf[0..5], &encodeRel32Call(call_site, orig_call));

    var ch = CallSiteHook{ .site = call_site, .expected_vanilla_target = orig_call };
    call_mem.fail_write = true;
    try std.testing.expectEqual(InstallStatus.write_failed, ch.install(&call_mem, 0x8010_0000, &prev_call));
    try std.testing.expectEqual(@as(usize, orig_call), call_mem.observed_prev);
    try std.testing.expectEqual(@as(usize, 0xDEAD), prev_call); // rolled back on write failure

    call_mem.fail_write = false;
    try std.testing.expectEqual(InstallStatus.installed, ch.install(&call_mem, 0x8010_0000, &prev_call));
    try std.testing.expectEqual(@as(usize, orig_call), call_mem.observed_prev);
    try std.testing.expectEqual(@as(usize, orig_call), prev_call);

    // 2. DataSlotHook publishes prev_out BEFORE writeExecutable
    const slot_addr: u32 = 0x006E0DC0;
    const orig_fn: u32 = 0x0054A5D0;
    var prev_slot: usize = 0xBEEF;
    var slot_mem = RaceProbeMemory{ .base = slot_addr, .len = 4, .prev_ptr = &prev_slot };
    std.mem.writeInt(u32, slot_mem.buf[0..4], orig_fn, .little);

    var dh = DataSlotHook{ .slot_addr = slot_addr, .expected_vanilla_fn = orig_fn };
    slot_mem.fail_write = true;
    try std.testing.expectEqual(InstallStatus.write_failed, dh.install(&slot_mem, 0x8020_0000, &prev_slot));
    try std.testing.expectEqual(@as(usize, orig_fn), slot_mem.observed_prev);
    try std.testing.expectEqual(@as(usize, 0xBEEF), prev_slot);

    slot_mem.fail_write = false;
    try std.testing.expectEqual(InstallStatus.installed, dh.install(&slot_mem, 0x8020_0000, &prev_slot));
    try std.testing.expectEqual(@as(usize, orig_fn), slot_mem.observed_prev);
    try std.testing.expectEqual(@as(usize, orig_fn), prev_slot);
}

test "multi-hook atomic install rolls back all previously installed hooks on mid-batch mismatch" {
    const base: u32 = 0x00530000;
    var mem = FakeMemory{ .base = base, .len = 32 };

    // Slot 0: InlineDetourHook(6) @ base+0 (valid)
    const orig_inline = [6]u8{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x58 };
    @memcpy(mem.buf[0..6], &orig_inline);

    // Slot 1: CallSiteHook @ base+8 (valid)
    const orig_call = encodeRel32Call(base + 8, 0x005345A0);
    @memcpy(mem.buf[8..13], &orig_call);

    // Slot 2: DataSlotHook @ base+16 (valid)
    std.mem.writeInt(u32, mem.buf[16..20], 0x0054A5D0, .little);

    // Slot 3: InlineDetourHook(5) @ base+24 (MISMATCHED - simulates non-1.14d binary!)
    @memcpy(mem.buf[24..29], &[_]u8{ 0x90, 0x90, 0x90, 0x90, 0x90 });

    var h0 = InlineDetourHook(6){ .site = base + 0, .expected_orig = orig_inline };
    var h1 = CallSiteHook{ .site = base + 8, .expected_vanilla_target = 0x005345A0 };
    var h2 = DataSlotHook{ .slot_addr = base + 16, .expected_vanilla_fn = 0x0054A5D0 };
    var h3 = InlineDetourHook(5){ .site = base + 24, .expected_orig = .{ 0x55, 0x8B, 0xEC, 0x51, 0x53 } };

    var prev1: usize = 0;
    var prev2: usize = 0;

    try std.testing.expect(verifyBytes(&mem, base + 0, &orig_inline));
    try std.testing.expect(!verifyBytes(&mem, base + 24, &h3.expected_orig));

    const ok = h0.install(&mem, 0x8001_0000).isOk() and
        h1.install(&mem, 0x8002_0000, &prev1).isOk() and
        h2.install(&mem, 0x8003_0000, &prev2).isOk() and
        h3.install(&mem, 0x8004_0000).isOk();
    try std.testing.expect(!ok);

    // Reverse-order atomic rollback restores all previously installed hooks cleanly
    _ = h3.uninstall(&mem);
    try std.testing.expectEqual(UninstallStatus.restored, h2.uninstall(&mem));
    try std.testing.expectEqual(UninstallStatus.restored, h1.uninstall(&mem));
    try std.testing.expectEqual(UninstallStatus.restored, h0.uninstall(&mem));

    try std.testing.expect(!h0.isInstalled());
    try std.testing.expect(!h1.isInstalled());
    try std.testing.expect(!h2.isInstalled());
    try std.testing.expect(!h3.isInstalled());
    try std.testing.expectEqualSlices(u8, &orig_inline, mem.buf[0..6]);
    try std.testing.expectEqualSlices(u8, &orig_call, mem.buf[8..13]);
    try std.testing.expectEqual(@as(u32, 0x0054A5D0), std.mem.readInt(u32, mem.buf[16..20], .little));
}

test "InlineDetourHook chains cleanly over upstream d2gs JMP rel32 + NOP detour and restores it on uninstall" {
    const site: u32 = 0x00532400;
    const vanilla = [6]u8{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x58 };
    const upstream_target: u32 = 0x04CF03A0;
    const upstream_jmp = encodeRel32Jmp(6, site, upstream_target);

    var mem = FakeMemory.init(site, &upstream_jmp);
    var h = InlineDetourHook(6){
        .site = site,
        .expected_orig = vanilla,
        .allow_chaining = true,
    };

    try std.testing.expect(h.matchesSignature(&mem));

    var prev_out: usize = 0;
    const fallback: usize = 0x1111_2222;
    const my_detour: u32 = 0x8005_0000;
    try std.testing.expectEqual(InstallStatus.installed, h.installChained(&mem, my_detour, fallback, &prev_out));
    try std.testing.expectEqual(@as(usize, upstream_target), prev_out);
    try std.testing.expectEqual(upstream_target, h.prev_target);
    try std.testing.expectEqual(@as(?u32, my_detour), decodeRel32JmpTarget(site, mem.buf[0..6]));

    // Uninstall restores upstream d2gs JMP bytes rather than clobbering with vanilla bytes
    try std.testing.expectEqual(UninstallStatus.restored, h.uninstall(&mem));
    try std.testing.expectEqualSlices(u8, &upstream_jmp, mem.buf[0..6]);

    // Vanilla bytes fall back to local trampoline
    var mem_vanilla = FakeMemory.init(site, &vanilla);
    prev_out = 0;
    try std.testing.expect(h.matchesSignature(&mem_vanilla));
    try std.testing.expectEqual(InstallStatus.installed, h.installChained(&mem_vanilla, my_detour, fallback, &prev_out));
    try std.testing.expectEqual(fallback, prev_out);
    try std.testing.expectEqual(@as(u32, 0), h.prev_target);
    try std.testing.expectEqual(UninstallStatus.restored, h.uninstall(&mem_vanilla));
    try std.testing.expectEqualSlices(u8, &vanilla, mem_vanilla.buf[0..6]);
}
