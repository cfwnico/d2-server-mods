const std = @import("std");
const win = std.os.windows;
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const patcher = @import("patcher.zig");
const policy = @import("policy.zig");

const PAGE_NOACCESS: u32 = 0x01;
const PAGE_READONLY: u32 = 0x02;
const PAGE_READWRITE: u32 = 0x04;
const PAGE_WRITECOPY: u32 = 0x08;
const PAGE_EXECUTE_READ: u32 = 0x20;
const PAGE_EXECUTE_READWRITE: u32 = 0x40;
const PAGE_EXECUTE_WRITECOPY: u32 = 0x80;
const PAGE_GUARD: u32 = 0x100;
const PAGE_READABLE_MASK: u32 = PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY |
    PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;

const MEM_COMMIT: u32 = 0x1000;
const DLL_PROCESS_DETACH: win.DWORD = 0;
const DLL_PROCESS_ATTACH: win.DWORD = 1;

const MEMORY_BASIC_INFORMATION = extern struct {
    BaseAddress: ?*anyopaque,
    AllocationBase: ?*anyopaque,
    AllocationProtect: u32,
    RegionSize: usize,
    State: u32,
    Protect: u32,
    Type: u32,
};

comptime {
    if (@sizeOf(usize) == 4) {
        std.debug.assert(@sizeOf(MEMORY_BASIC_INFORMATION) == 28);
    }
}

extern "kernel32" fn VirtualQuery(
    lpAddress: ?*const anyopaque,
    lpBuffer: *MEMORY_BASIC_INFORMATION,
    dwLength: usize,
) callconv(.winapi) usize;

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn GetCurrentProcess() callconv(.winapi) ?*anyopaque;

extern "kernel32" fn FlushInstructionCache(
    hProcess: ?*anyopaque,
    lpBaseAddress: ?*const anyopaque,
    dwSize: usize,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn DisableThreadLibraryCalls(
    hLibModule: win.HINSTANCE,
) callconv(.winapi) win.BOOL;

/// Production memory-protection adapter satisfying the `patcher` seam.
const Win32Memory = struct {
    fn isReadableRange(addr: u32, len: usize) bool {
        var cur: usize = @as(usize, addr);
        var remaining: usize = len;
        while (remaining > 0) {
            var mbi: MEMORY_BASIC_INFORMATION = undefined;
            if (VirtualQuery(@ptrFromInt(cur), &mbi, @sizeOf(MEMORY_BASIC_INFORMATION)) == 0) {
                return false;
            }
            if (mbi.State != MEM_COMMIT) return false;
            if ((mbi.Protect & PAGE_GUARD) != 0 or (mbi.Protect & PAGE_NOACCESS) != 0) return false;
            if ((mbi.Protect & PAGE_READABLE_MASK) == 0) return false;

            const base_ptr = mbi.BaseAddress orelse return false;
            const base = @intFromPtr(base_ptr);
            if (cur < base) return false;
            const offset = cur - base;
            if (offset >= mbi.RegionSize) return false;

            const avail = mbi.RegionSize - offset;
            if (avail >= remaining) return true;
            if (avail > std.math.maxInt(usize) - cur) return false;
            remaining -= avail;
            cur += avail;
        }
        return true;
    }

    pub fn read(_: Win32Memory, addr: u32, out: []u8) bool {
        if (out.len == 0) return true;
        if (!isReadableRange(addr, out.len)) return false;
        const src: [*]const u8 = @ptrFromInt(@as(usize, addr));
        @memcpy(out, src[0..out.len]);
        return true;
    }

    pub fn writeExecutable(_: Win32Memory, addr: u32, bytes: []const u8) bool {
        if (bytes.len == 0) return true;

        var old_protect: u32 = 0;
        const target: [*]u8 = @ptrFromInt(@as(usize, addr));

        if (VirtualProtect(target, bytes.len, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
            return false;
        }

        @memcpy(target[0..bytes.len], bytes);

        var dummy: u32 = 0;
        _ = VirtualProtect(target, bytes.len, old_protect, &dummy);
        _ = FlushInstructionCache(GetCurrentProcess(), target, bytes.len);
        return true;
    }
};

/// Production unit-resolution adapter for 1.14d `Game.exe`.
const EngineUnitResolver = struct {
    pub fn readUnitHeader(_: EngineUnitResolver, ptr: usize) ?policy.UnitHeader {
        if (ptr <= policy.MIN_VALID_PTR) return null;
        const unit: *align(1) const policy.UnitHeader = @ptrFromInt(ptr);
        return unit.*;
    }

    /// Invokes 1.14d `AIGENERAL_GetMinionOwner` (`0x0058F0D0`):
    /// `ECX = pUnit`, no stack args, returns `EAX = pOwner (?*UnitAny)`.
    pub fn getMinionOwner(_: EngineUnitResolver, p_unit: usize) usize {
        return asm volatile (
            \\movl %[unit], %%ecx
            \\movl %[func], %%eax
            \\call *%%eax
            : [ret] "={eax}" (-> usize),
            : [unit] "rm" (p_unit),
              [func] "i" (patcher.ADDR_GET_MINION_OWNER),
            : .{ .ecx = true, .edx = true, .cc = true, .memory = true }
        );
    }
};

/// Startup-frozen configuration. Written once during `DLL_PROCESS_ATTACH`
/// before installing the hook, then read-only for the entire server lifetime.
var g_config = cfg.Config{};
var g_hook = patcher.MfBonusHook{};

fn hookAdjustRawMagicFind(p_killer: usize, orig_mf: i32) callconv(.c) i32 {
    const resolver = EngineUnitResolver{};
    const res = policy.evaluateMagicFind(
        g_config.enabled,
        g_config.bonus_mf,
        p_killer,
        orig_mf,
        resolver,
    );

    if (res.applied and g_config.log_verbose) {
        if (res.owner) |owner| {
            const kind_str = switch (owner.killer_kind) {
                .player => "player",
                .player_minion_or_merc => "minion/merc",
            };
            logger.logMsg(
                "Drop MF bonus ({s}): killer(id={d}, class={d}) -> owner(id={d}, class={d}) rawMF {d} + {d} -> {d}\n",
                .{
                    kind_str,
                    owner.killer_unit_id,
                    owner.killer_class_id,
                    owner.owner_unit_id,
                    owner.owner_class_id,
                    res.orig_mf,
                    g_config.bonus_mf,
                    res.final_mf,
                },
            );
        }
    }

    return res.final_mf;
}

/// Naked trampoline replacing `0x00558714: call 0x005585D0` inside `ITEMS_RollItemQuality`.
/// Custom register convention:
/// - In:  `ESI = pKiller (?*UnitAny)`, no stack args
/// - Out: `EAX = adjusted Raw Magic Find (i32)`
/// - Preserves: `EBX, ECX, EDX, ESI, EDI, EBP, ESP, EFLAGS`
pub export fn Hook_GetRawMagicFind() callconv(.naked) void {
    asm volatile (
        \\movl %[orig_fn], %%eax
        \\call *%%eax
        \\pushfl
        \\pushl %%ecx
        \\pushl %%edx
        \\pushl %%eax
        \\pushl %%esi
        \\call %[handler:P]
        \\addl $8, %%esp
        \\popl %%edx
        \\popl %%ecx
        \\popfl
        \\ret
        :
        : [orig_fn] "i" (patcher.ADDR_ORIG_GET_MF_FUNC),
          [handler] "X" (&hookAdjustRawMagicFind),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: ?*anyopaque) callconv(.winapi) win.BOOL {
    const mem = Win32Memory{};

    if (reason == DLL_PROCESS_ATTACH) {
        _ = DisableThreadLibraryCalls(hinst);
        logger.initLock();
        logger.logMsg("Initializing MF Bonus Mod (v1.0.0)...\n", .{});

        // Freeze configuration BEFORE installing hook so worker threads only perform immutable reads.
        g_config = cfg.Config.load();
        if (g_config.loaded_from_file) {
            if (g_config.source_path) |path| {
                logger.logMsg("Loaded INI: {s}\n", .{std.mem.span(path)});
            }
        } else {
            logger.logMsg("WARNING: mf_bonus.ini not found or unreadable; fail-closed BonusMF=0 is active.\n", .{});
        }

        var sum_buf: [192]u8 = undefined;
        logger.logMsg("Config (frozen): {s}\n", .{g_config.formatSummary(&sum_buf)});

        const hook_addr: u32 = @intCast(@intFromPtr(&Hook_GetRawMagicFind));
        const status = g_hook.install(mem, hook_addr);
        switch (status) {
            .installed => logger.logMsg(
                "Hook installed at 0x{X:08} -> 0x{X:08} (orig=0x{X:08}).\n",
                .{ patcher.ADDR_GET_MF_CALL, hook_addr, patcher.ADDR_ORIG_GET_MF_FUNC },
            ),
            .already_installed => logger.logMsg(
                "Hook already installed at 0x{X:08}.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
            .already_patched_externally => logger.logMsg(
                "Site 0x{X:08} already patched to 0x{X:08}; skipping write (not owned).\n",
                .{ patcher.ADDR_GET_MF_CALL, hook_addr },
            ),
            .read_failed => logger.logMsg(
                "ERROR: Failed to read 0x{X:08} (memory guard rejected); hook aborted.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
            .byte_mismatch => logger.logMsg(
                "ERROR: Vanilla byte mismatch at 0x{X:08} (expected E8 B7 FE FF FF); hook aborted.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
            .write_failed => logger.logMsg(
                "ERROR: VirtualProtect/write failed at 0x{X:08}; hook aborted.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
        }
    } else if (reason == DLL_PROCESS_DETACH and reserved == null) {
        // Only unhook and release log resources on explicit FreeLibrary; during
        // process exit other threads may still be suspended inside the hook.
        const status = g_hook.uninstall(mem);
        switch (status) {
            .restored => logger.logMsg(
                "Detached: restored vanilla bytes at 0x{X:08}.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
            .not_owned => logger.logMsg("Detached: hook was not owned; nothing to restore.\n", .{}),
            .modified_by_other => logger.logMsg(
                "Detached: site 0x{X:08} was modified by another plugin; skipped restore.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
            .read_failed => logger.logMsg(
                "Detached WARNING: failed to read 0x{X:08} during uninstall.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
            .write_failed => logger.logMsg(
                "Detached WARNING: failed to restore 0x{X:08} during uninstall.\n",
                .{patcher.ADDR_GET_MF_CALL},
            ),
        }
        logger.closeLog();
    }

    return .TRUE;
}
