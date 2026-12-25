const std = @import("std");
const win = std.os.windows;
const cfg = @import("config.zig");
const combat = @import("combat.zig");
const d2 = @import("d2engine.zig");
const logger = @import("logger.zig");
const patcher = @import("patcher.zig");
const runeword = @import("runeword.zig");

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
    // Keep exported trampolines reachable in the DLL symbol table.
    _ = combat;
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

// ============================================================================
// Production Win32 Memory Adapter (Satisfies patcher.zig Memory Seam)
// ============================================================================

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

// ============================================================================
// Frozen Startup Config & Hook Managers
// ============================================================================

/// Startup-frozen configuration. Written once in `DLL_PROCESS_ATTACH` before
/// hooks are installed, then strictly immutable for the entire process lifetime.
var g_config = cfg.Config{};
var g_core_hooks = patcher.CoreHooks{};
var g_nhd_hooks = patcher.NhdHooks{};

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: ?*anyopaque) callconv(.winapi) win.BOOL {
    const mem = Win32Memory{};

    if (reason == DLL_PROCESS_ATTACH) {
        _ = DisableThreadLibraryCalls(hinst);
        logger.initLock();
        logger.logMsg("Initializing Mosaic Runeword Plugin (v1.0.0)...\n", .{});

        // Freeze configuration ONCE before installing any hook.
        g_config = cfg.Config.load(hinst);
        runeword.initConfig(&g_config);
        combat.initConfig(&g_config);

        if (g_config.loaded_from_file) {
            logger.logMsg("Loaded INI: {s}\n", .{g_config.sourcePath()});
        } else {
            logger.logMsg("WARNING: mosaic.ini not found; using built-in D2R 2.6 defaults.\n", .{});
        }

        var sum_buf: [320]u8 = undefined;
        logger.logMsg("Config (frozen): {s}\n", .{g_config.formatSummary(&sum_buf)});

        if (!g_config.enabled) {
            logger.logMsg("Plugin disabled via INI (Enabled=0); no hooks installed.\n", .{});
            return .TRUE;
        }

        if (!combat.allocTlsSlots()) {
            logger.logMsg("ERROR: TlsAlloc failed; plugin aborted.\n", .{});
            return .TRUE;
        }

        const core_targets = patcher.coreTargetArray(.{
            .load_check_runeword = @intCast(@intFromPtr(&runeword.hookLoadCheckRuneword)),
            .socket_check_runeword = @intCast(@intFromPtr(&runeword.hookSocketCheckRuneword)),
            .create_runeword = @intCast(@intFromPtr(&runeword.hookCreateRuneword)),
            .release_progressive = @intCast(@intFromPtr(&combat.Hook_ReleaseProgressiveCharges)),
            .progressive_remove = @intCast(@intFromPtr(&combat.hookRemoveProgressiveStatList)),
            .progressive_free = @intCast(@intFromPtr(&combat.hookFreeProgressiveStatList)),
            .progressive_clear_states = @intCast(@intFromPtr(&combat.hookClearProgressiveStates)),
        });

        const core_res = g_core_hooks.install(mem, core_targets);
        switch (core_res.status) {
            .ok, .already_installed => logger.logMsg("Installed {d} core hooks cleanly.\n", .{patcher.CORE_SPECS.len}),
            .already_patched_externally => logger.logMsg("All {d} core hooks already patched externally (not owned).\n", .{patcher.CORE_SPECS.len}),
            .read_failed => {
                logger.logMsg("ERROR: Core hook read_failed at 0x{X:08}; plugin aborted.\n", .{core_res.failed_addr});
                combat.freeTlsSlots();
                return .TRUE;
            },
            .byte_mismatch => {
                logger.logMsg("ERROR: Core hook byte_mismatch at 0x{X:08}; plugin aborted.\n", .{core_res.failed_addr});
                combat.freeTlsSlots();
                return .TRUE;
            },
            .write_failed => {
                logger.logMsg("ERROR: Core hook write_failed at 0x{X:08} (rolled back); plugin aborted.\n", .{core_res.failed_addr});
                combat.freeTlsSlots();
                return .TRUE;
            },
        }

        if (g_config.fix_assassin_nhd) {
            const nhd_targets = patcher.nhdTargetArray(.{
                .nhd_apply = @intCast(@intFromPtr(&combat.Hook_NhdApply)),
                .nhd_check_1 = @intCast(@intFromPtr(&combat.Hook_NhdCheck1)),
                .nhd_check_2 = @intCast(@intFromPtr(&combat.Hook_NhdCheck2)),
            });
            const nhd_res = g_nhd_hooks.install(mem, nhd_targets);
            switch (nhd_res.status) {
                .ok, .already_installed => logger.logMsg("Installed {d} Independent NHD hooks cleanly.\n", .{patcher.NHD_SPECS.len}),
                .already_patched_externally => logger.logMsg("All {d} Independent NHD hooks already patched externally (not owned).\n", .{patcher.NHD_SPECS.len}),
                .read_failed => logger.logMsg("WARNING: NHD hook read_failed at 0x{X:08}; vanilla NHD remains active.\n", .{nhd_res.failed_addr}),
                .byte_mismatch => logger.logMsg("WARNING: NHD hook byte_mismatch at 0x{X:08}; vanilla NHD remains active.\n", .{nhd_res.failed_addr}),
                .write_failed => logger.logMsg("WARNING: NHD hook write_failed at 0x{X:08} (rolled back); vanilla NHD remains active.\n", .{nhd_res.failed_addr}),
            }
        } else {
            logger.logMsg("FixAssassinNHD=0: skipping Independent NHD hooks.\n", .{});
        }

        // Attempt immediate Runes.txt registration if DataTables are already initialized;
        // otherwise lazy-init executes automatically on first load/socket/combat hook.
        if (d2.getRunesTable() != null and d2.getPropertiesTable() != null) {
            runeword.ensureTableInit();
        } else {
            logger.logMsg("DataTables not yet loaded at DllMain; Runes.txt registration deferred to first event.\n", .{});
        }
    } else if (reason == DLL_PROCESS_DETACH and reserved == null) {
        if (g_nhd_hooks.isInstalled()) {
            const ok = g_nhd_hooks.uninstall(mem);
            logger.logMsg("Detached: NHD hooks restore ok={d}.\n", .{@as(u32, if (ok) 1 else 0)});
        }
        if (g_core_hooks.isInstalled()) {
            const ok = g_core_hooks.uninstall(mem);
            logger.logMsg("Detached: core hooks restore ok={d}.\n", .{@as(u32, if (ok) 1 else 0)});
        }
        runeword.restoreTableOnDetach();
        combat.clearNhdTable();
        combat.freeTlsSlots();
        logger.closeLog();
    }

    return .TRUE;
}
