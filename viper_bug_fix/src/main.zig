const std = @import("std");
const win = std.os.windows;
const policy = @import("viper_policy.zig");
const patcher = @import("patcher.zig");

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

const origCalculateMissileDamage: *const fn (
    pDamage: ?*policy.D2DamageStrc,
    pOwner: ?*anyopaque,
    pSrcMissile: ?*const policy.UnitHeader,
    pMissile: ?*const policy.UnitHeader,
    nSkillLevel: i32,
) callconv(.winapi) void = @ptrFromInt(@as(usize, patcher.ADDR_MISSILES_CALCULATE_DAMAGE_DATA));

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

var g_hook = patcher.ViperBugFixHook{};

/// Intercepts `MISSILES_CalculateDamageData` at 0x0059F91A.
/// Executes the vanilla calculation first, then strips non-poison damage fields
/// for Viper Poison Cloud (`dwUnitType == 3`, `dwClassId == 649`).
fn hookCalculateMissileDamage(
    pDamage: ?*policy.D2DamageStrc,
    pOwner: ?*anyopaque,
    pSrcMissile: ?*const policy.UnitHeader,
    pMissile: ?*const policy.UnitHeader,
    nSkillLevel: i32,
) callconv(.winapi) void {
    origCalculateMissileDamage(pDamage, pOwner, pSrcMissile, pMissile, nSkillLevel);
    policy.filterCalculatedDamage(pMissile, pDamage);
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: ?*anyopaque) callconv(.winapi) win.BOOL {
    const mem = Win32Memory{};

    if (reason == DLL_PROCESS_ATTACH) {
        _ = DisableThreadLibraryCalls(hinst);
        _ = g_hook.install(mem, @intCast(@intFromPtr(&hookCalculateMissileDamage)));
    } else if (reason == DLL_PROCESS_DETACH and reserved == null) {
        // Only unhook on explicit FreeLibrary; during process termination
        // other threads may still be suspended inside the hooked call site.
        _ = g_hook.uninstall(mem);
    }

    return .TRUE;
}
