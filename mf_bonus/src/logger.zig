const std = @import("std");
const win = std.os.windows;

const GENERIC_WRITE: u32 = 0x40000000;
const FILE_SHARE_READ_WRITE: u32 = 0x00000003;
const OPEN_ALWAYS: u32 = 4;
const FILE_ATTRIBUTE_NORMAL: u32 = 0x00000080;
const FILE_END: u32 = 2;
const INVALID_HANDLE_VAL: usize = std.math.maxInt(usize);

const CriticalSectionBuf = [6]u32;

comptime {
    // 32-bit Windows CRITICAL_SECTION is 24 bytes.
    if (@sizeOf(usize) == 4) {
        std.debug.assert(@sizeOf(CriticalSectionBuf) == 24);
    }
}

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;

extern "kernel32" fn CreateFileA(
    lpFileName: [*:0]const u8,
    dwDesiredAccess: u32,
    dwShareMode: u32,
    lpSecurityAttributes: ?*anyopaque,
    dwCreationDisposition: u32,
    dwFlagsAndAttributes: u32,
    hTemplateFile: ?*anyopaque,
) callconv(.winapi) ?*anyopaque;

extern "kernel32" fn SetFilePointer(
    hFile: *anyopaque,
    lDistanceToMove: i32,
    lpDistanceToMoveHigh: ?*i32,
    dwMoveMethod: u32,
) callconv(.winapi) u32;

extern "kernel32" fn WriteFile(
    hFile: *anyopaque,
    lpBuffer: [*]const u8,
    nNumberOfBytesToWrite: u32,
    lpNumberOfBytesWritten: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(.winapi) win.BOOL;

var g_cs_buf: CriticalSectionBuf = [_]u32{0} ** 6;
var g_lock_init = std.atomic.Value(bool).init(false);
var g_closed = std.atomic.Value(bool).init(false);

var g_log_handle: ?*anyopaque = null;
var g_log_init: bool = false;

pub fn initLock() void {
    if (!g_lock_init.load(.acquire)) {
        InitializeCriticalSection(@ptrCast(&g_cs_buf));
        g_closed.store(false, .release);
        g_lock_init.store(true, .release);
    }
}

fn getLogHandleLocked() ?*anyopaque {
    if (g_log_init) return g_log_handle;
    g_log_init = true;

    const targets = [_][*:0]const u8{
        "Z:\\mods\\mf_bonus.log",
        "/mods/mf_bonus.log",
        "mf_bonus.log",
    };
    for (targets) |path| {
        const h = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ_WRITE, null, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, null);
        if (h != null and @intFromPtr(h.?) != INVALID_HANDLE_VAL) {
            g_log_handle = h;
            return h;
        }
    }
    return null;
}

pub fn logMsg(comptime fmt: []const u8, args: anytype) void {
    var buf: [512:0]u8 = undefined;
    const msg = std.fmt.bufPrintZ(&buf, "[mf_bonus] " ++ fmt, args) catch {
        OutputDebugStringA("[mf_bonus] WARNING: log message truncated (>512 bytes)\n");
        return;
    };
    OutputDebugStringA(msg.ptr);

    if (!g_lock_init.load(.acquire) or g_closed.load(.acquire)) return;

    EnterCriticalSection(@ptrCast(&g_cs_buf));
    defer LeaveCriticalSection(@ptrCast(&g_cs_buf));

    if (g_closed.load(.acquire)) return;

    if (getLogHandleLocked()) |hFile| {
        _ = SetFilePointer(hFile, 0, null, FILE_END);
        var written: u32 = 0;
        _ = WriteFile(hFile, msg.ptr, @intCast(msg.len), &written, null);
    }
}

/// Safe cleanup for explicit `FreeLibrary` (`DLL_PROCESS_DETACH` with `reserved == null`).
/// Closes the log file under the lock and marks logging closed without deleting the
/// CRITICAL_SECTION so any concurrent thread exiting a verbose log call cannot hit UB.
pub fn closeLog() void {
    if (!g_lock_init.load(.acquire)) return;

    EnterCriticalSection(@ptrCast(&g_cs_buf));
    defer LeaveCriticalSection(@ptrCast(&g_cs_buf));

    g_closed.store(true, .release);
    if (g_log_handle) |h| {
        _ = CloseHandle(h);
        g_log_handle = null;
    }
    g_log_init = false;
}
