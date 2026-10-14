const std = @import("std");
const win = std.os.windows;

extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;
extern "kernel32" fn CreateFileA(
    lpFileName: [*:0]const u8,
    dwDesiredAccess: win.DWORD,
    dwShareMode: win.DWORD,
    lpSecurityAttributes: ?*anyopaque,
    dwCreationDisposition: win.DWORD,
    dwFlagsAndAttributes: win.DWORD,
    hTemplateFile: ?*anyopaque,
) callconv(.winapi) ?*anyopaque;

extern "kernel32" fn WriteFile(
    hFile: *anyopaque,
    lpBuffer: [*]const u8,
    nNumberOfBytesToWrite: win.DWORD,
    lpNumberOfBytesWritten: ?*win.DWORD,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(.winapi) win.BOOL;
extern "kernel32" fn SetFilePointer(
    hFile: *anyopaque,
    lDistanceToMove: win.LONG,
    lpDistanceToMoveHigh: ?*win.LONG,
    dwMoveMethod: win.DWORD,
) callconv(.winapi) win.DWORD;

extern "kernel32" fn FlushFileBuffers(hFile: *anyopaque) callconv(.winapi) win.BOOL;

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;

var g_crit_section: [24]u8 align(4) = [_]u8{0} ** 24;
var g_crit_inited: bool = false;

var g_log_handle: ?*anyopaque = null;
var g_log_inited: bool = false;

pub fn initLock() void {
    if (!g_crit_inited) {
        InitializeCriticalSection(&g_crit_section);
        g_crit_inited = true;
    }
}

pub fn lock() void {
    if (g_crit_inited) EnterCriticalSection(&g_crit_section);
}

pub fn unlock() void {
    if (g_crit_inited) LeaveCriticalSection(&g_crit_section);
}

fn getLogHandle() ?*anyopaque {
    if (g_log_inited) return g_log_handle;
    g_log_inited = true;

    const paths = [_][*:0]const u8{
        "Z:\\mods-abyss\\baal_raid.log",
        "Z:\\mods\\baal_raid.log",
        ".\\mods-abyss\\baal_raid.log",
        ".\\mods\\baal_raid.log",
        "baal_raid.log",
    };

    for (paths) |p| {
        // OPEN_ALWAYS = 4, FILE_ATTRIBUTE_NORMAL = 0x80, FILE_SHARE_READ|WRITE = 3
        const h = CreateFileA(p, 0x40000000, 3, null, 4, 0x80, null);
        if (h != null and @intFromPtr(h.?) != 0xFFFFFFFF) {
            g_log_handle = h;
            return h;
        }
    }
    return null;
}

pub fn logMsg(comptime fmt: []const u8, args: anytype) void {
    lock();
    defer unlock();

    var buf: [1024:0]u8 = undefined;
    const msg = std.fmt.bufPrintZ(&buf, "[BaalRaid] " ++ fmt, args) catch return;

    OutputDebugStringA(msg.ptr);

    if (getLogHandle()) |h| {
        _ = SetFilePointer(h, 0, null, 2); // FILE_END
        var written: win.DWORD = 0;
        _ = WriteFile(h, msg.ptr, @intCast(msg.len), &written, null);
        _ = FlushFileBuffers(h);
    }
}

pub fn flushLogBuffer() void {
    lock();
    defer unlock();
    if (g_log_handle) |h| {
        _ = FlushFileBuffers(h);
    }
}

pub fn closeLog() void {
    lock();
    defer unlock();
    if (g_log_handle) |h| {
        _ = CloseHandle(h);
        g_log_handle = null;
        g_log_inited = false;
    }
}
