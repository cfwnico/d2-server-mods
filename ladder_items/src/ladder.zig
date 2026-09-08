const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");

// ============================================================================
// 日志系统与 Win32 文件/同步原语声明
// ============================================================================

extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;

extern "kernel32" fn CreateFileA(
    lpFileName: [*:0]const u8,
    dwDesiredAccess: d2.DWORD,
    dwShareMode: d2.DWORD,
    lpSecurityAttributes: ?*anyopaque,
    dwCreationDisposition: d2.DWORD,
    dwFlagsAndAttributes: d2.DWORD,
    hTemplateFile: ?*anyopaque,
) callconv(.winapi) ?*anyopaque;

extern "kernel32" fn WriteFile(
    hFile: *anyopaque,
    lpBuffer: [*]const u8,
    nNumberOfBytesToWrite: d2.DWORD,
    lpNumberOfBytesWritten: ?*d2.DWORD,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) d2.BOOL;

extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(.winapi) d2.BOOL;

extern "kernel32" fn SetFilePointer(
    hFile: *anyopaque,
    lDistanceToMove: win.LONG,
    lpDistanceToMoveHigh: ?*win.LONG,
    dwMoveMethod: d2.DWORD,
) callconv(.winapi) d2.DWORD;

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;

var g_crit_section: [24]u8 align(4) = [_]u8{0} ** 24;
var g_crit_inited: bool = false;

pub var g_config: cfg.Config = .{};

pub fn initLock() void {
    if (!g_crit_inited) {
        InitializeCriticalSection(&g_crit_section);
        g_crit_inited = true;
    }
}

pub fn logMsg(comptime fmt: []const u8, args: anytype) void {
    initLock();
    EnterCriticalSection(&g_crit_section);
    defer LeaveCriticalSection(&g_crit_section);

    var buf: [512:0]u8 = undefined;
    const msg = std.fmt.bufPrintZ(&buf, "[ladder_items] " ++ fmt, args) catch return;
    OutputDebugStringA(msg.ptr);

    const log_paths = [_][*:0]const u8{
        "Z:\\mods\\ladder_items.log",
        "ladder_items.log",
        "/mods/ladder_items.log",
    };

    for (log_paths) |p| {
        const hFile = CreateFileA(p, 0x40000000, 1, null, 4, 0x80, null);
        if (hFile != null and @intFromPtr(hFile.?) != 0xFFFFFFFF) {
            defer _ = CloseHandle(hFile.?);
            _ = SetFilePointer(hFile.?, 0, null, 2);
            var written: d2.DWORD = 0;
            _ = WriteFile(hFile.?, msg.ptr, @intCast(msg.len), &written, null);
            break;
        }
    }
}

// ============================================================================
// 核心逻辑：安全遍历并覆写内存表项
// ============================================================================

pub fn applyLadderPatches() bool {
    var any_patched = false;

    // ------------------------------------------------------------------------
    // 1. 解锁天梯专属符文之语 (Runes.txt)
    // ------------------------------------------------------------------------
    if (g_config.enable_runewords) {
        const pTablePtr: *const usize = @ptrFromInt(d2.ADDR_RUNES_TABLE);
        const pCountPtr: *const i32 = @ptrFromInt(d2.ADDR_RUNES_COUNT);

        const table_base = pTablePtr.*;
        const count = pCountPtr.*;

        if (table_base != 0 and count > 0) {
            const base_ptr: [*]u8 = @ptrFromInt(table_base);
            const total_bytes = @as(usize, @intCast(count)) * d2.ROW_SIZE_RUNES;

            var old_protect: d2.DWORD = 0;
            if (d2.VirtualProtect(@ptrFromInt(table_base), total_bytes, 0x40, &old_protect) != 0) {
                var rw_count: usize = 0;
                var i: usize = 0;
                while (i < @as(usize, @intCast(count))) : (i += 1) {
                    const row_offset = i * d2.ROW_SIZE_RUNES;
                    const server_ptr = &base_ptr[row_offset + d2.OFFSET_RUNES_SERVER];

                    if (server_ptr.* != 0) {
                        server_ptr.* = 0; // 清除 server 标志，允许非天梯制作
                        rw_count += 1;

                        // 读取符文之语英文名称 (offset 64 为 Rune Name 字符串)
                        const name_slice = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&base_ptr[row_offset + 64])), 0);
                        if (g_config.debug_log and name_slice.len > 0) {
                            logMsg("Unlocked ladder runeword: index={d}, name='{s}'\n", .{ i, name_slice });
                        }
                    }
                }
                _ = d2.VirtualProtect(@ptrFromInt(table_base), total_bytes, old_protect, &old_protect);
                logMsg("Runes table patched: {d} total rows, {d} ladder runewords unlocked successfully.\n", .{ count, rw_count });
                any_patched = true;
            } else {
                logMsg("FAILED to VirtualProtect runes table at 0x{X:08}!\n", .{table_base});
            }
        } else {
            logMsg("Runes table not yet loaded: ptr=0x{X:08}, count={d}\n", .{ table_base, count });
        }
    } else {
        logMsg("Ladder runewords patch is DISABLED via config.\n", .{});
    }

    // ------------------------------------------------------------------------
    // 2. 解锁天梯专属方块合成公式 (CubeMain.txt)
    // ------------------------------------------------------------------------
    if (g_config.enable_cube_recipes) {
        const pTablePtr: *const usize = @ptrFromInt(d2.ADDR_CUBEMAIN_TABLE);
        const pCountPtr: *const i32 = @ptrFromInt(d2.ADDR_CUBEMAIN_COUNT);

        const table_base = pTablePtr.*;
        const count = pCountPtr.*;

        if (table_base != 0 and count > 0) {
            const base_ptr: [*]u8 = @ptrFromInt(table_base);
            const total_bytes = @as(usize, @intCast(count)) * d2.ROW_SIZE_CUBEMAIN;

            var old_protect: d2.DWORD = 0;
            if (d2.VirtualProtect(@ptrFromInt(table_base), total_bytes, 0x40, &old_protect) != 0) {
                var cube_count: usize = 0;
                var i: usize = 0;
                while (i < @as(usize, @intCast(count))) : (i += 1) {
                    const row_offset = i * d2.ROW_SIZE_CUBEMAIN;
                    const ladder_ptr = &base_ptr[row_offset + d2.OFFSET_CUBEMAIN_LADDER];

                    if (ladder_ptr.* != 0) {
                        ladder_ptr.* = 0; // 清除 nLadder 标志，允许非天梯使用
                        cube_count += 1;
                    }
                }
                _ = d2.VirtualProtect(@ptrFromInt(table_base), total_bytes, old_protect, &old_protect);
                logMsg("CubeMain table patched: {d} total rows, {d} ladder recipes unlocked successfully.\n", .{ count, cube_count });
                any_patched = true;
            } else {
                logMsg("FAILED to VirtualProtect cubemain table at 0x{X:08}!\n", .{table_base});
            }
        } else {
            logMsg("CubeMain table not yet loaded: ptr=0x{X:08}, count={d}\n", .{ table_base, count });
        }
    } else {
        logMsg("Ladder cube recipes patch is DISABLED via config.\n", .{});
    }

    // ------------------------------------------------------------------------
    // 3. 解锁天梯专属暗金装备掉落 (UniqueItems.txt)
    // ------------------------------------------------------------------------
    if (g_config.enable_unique_items) {
        const pTablePtr: *const usize = @ptrFromInt(d2.ADDR_UNIQUEITEMS_TABLE);
        const pCountPtr: *const i32 = @ptrFromInt(d2.ADDR_UNIQUEITEMS_COUNT);

        const table_base = pTablePtr.*;
        const count = pCountPtr.*;

        if (table_base != 0 and count > 0) {
            const base_ptr: [*]u8 = @ptrFromInt(table_base);
            const total_bytes = @as(usize, @intCast(count)) * d2.ROW_SIZE_UNIQUEITEMS;

            var old_protect: d2.DWORD = 0;
            if (d2.VirtualProtect(@ptrFromInt(table_base), total_bytes, 0x40, &old_protect) != 0) {
                var unique_count: usize = 0;
                var i: usize = 0;
                while (i < @as(usize, @intCast(count))) : (i += 1) {
                    const row_offset = i * d2.ROW_SIZE_UNIQUEITEMS;
                    const flags_ptr: *align(1) u32 = @ptrCast(&base_ptr[row_offset + d2.OFFSET_UNIQUEITEMS_FLAGS]);

                    if ((flags_ptr.* & d2.UNIQUEITEMS_FLAG_LADDER) != 0) {
                        flags_ptr.* &= ~d2.UNIQUEITEMS_FLAG_LADDER; // 清除 bit 3 (ladder)
                        unique_count += 1;
                    }
                }
                _ = d2.VirtualProtect(@ptrFromInt(table_base), total_bytes, old_protect, &old_protect);
                logMsg("UniqueItems table patched: {d} total rows, {d} ladder unique items unlocked successfully.\n", .{ count, unique_count });
                any_patched = true;
            } else {
                logMsg("FAILED to VirtualProtect uniqueitems table at 0x{X:08}!\n", .{table_base});
            }
        } else {
            logMsg("UniqueItems table not yet loaded: ptr=0x{X:08}, count={d}\n", .{ table_base, count });
        }
    } else {
        logMsg("Ladder unique items patch is DISABLED via config.\n", .{});
    }

    return any_patched;
}

// ============================================================================
// 独立就绪检测后台线程
// ============================================================================

pub fn initWorkerThread(_: ?*anyopaque) callconv(.winapi) d2.DWORD {
    logMsg("Memory watcher thread started. Polling for data tables to initialize...\n", .{});

    var attempts: u32 = 0;
    while (attempts < 600) : (attempts += 1) { // 轮询最多 60 秒 (600 * 100ms)
        d2.Sleep(100);

        const pRunes: *const usize = @ptrFromInt(d2.ADDR_RUNES_TABLE);
        const pRunesCount: *const i32 = @ptrFromInt(d2.ADDR_RUNES_COUNT);

        const pCube: *const usize = @ptrFromInt(d2.ADDR_CUBEMAIN_TABLE);
        const pCubeCount: *const i32 = @ptrFromInt(d2.ADDR_CUBEMAIN_COUNT);

        const pUniq: *const usize = @ptrFromInt(d2.ADDR_UNIQUEITEMS_TABLE);
        const pUniqCount: *const i32 = @ptrFromInt(d2.ADDR_UNIQUEITEMS_COUNT);

        const runes_ready = (!g_config.enable_runewords) or (pRunes.* != 0 and pRunesCount.* > 0);
        const cube_ready = (!g_config.enable_cube_recipes) or (pCube.* != 0 and pCubeCount.* > 0);
        const uniq_ready = (!g_config.enable_unique_items) or (pUniq.* != 0 and pUniqCount.* > 0);

        if (runes_ready and cube_ready and uniq_ready) {
            logMsg("Engine tables detected as initialized after {d}ms! Applying memory patches...\n", .{attempts * 100});
            if (applyLadderPatches()) {
                logMsg("All requested ladder content has been successfully unlocked! Mod is fully operational.\n", .{});
            } else {
                logMsg("Warning: Patch routine completed with no changes made.\n", .{});
            }
            return 0;
        }
    }

    logMsg("ERROR: Timed out after 60 seconds waiting for game engine tables to initialize!\n", .{});
    return 1;
}
