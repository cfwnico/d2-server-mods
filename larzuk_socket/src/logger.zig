const std = @import("std");
const win = std.os.windows;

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

var g_cs_buf: [6]u32 = [_]u32{0} ** 6;

pub fn initLock() void {
    InitializeCriticalSection(@ptrCast(&g_cs_buf));
}

pub fn lock() void {
    EnterCriticalSection(@ptrCast(&g_cs_buf));
}

pub fn unlock() void {
    LeaveCriticalSection(@ptrCast(&g_cs_buf));
}

var g_log_handle: ?*anyopaque = null;
var g_log_init: bool = false;

var g_log_buf: [4096]u8 = undefined;
var g_log_buf_pos: u32 = 0;

fn getLogHandle() ?*anyopaque {
    if (g_log_init) return g_log_handle;
    g_log_init = true;

    const targets = [_][*:0]const u8{
        "Z:\\mods\\larzuk_socket.log",
        "/mods/larzuk_socket.log",
        "larzuk_socket.log",
    };
    for (targets) |path| {
        // GENERIC_WRITE (0x40000000), FILE_SHARE_READ|FILE_SHARE_WRITE (3), OPEN_ALWAYS (4), FILE_ATTRIBUTE_NORMAL (0x80)
        const h = CreateFileA(path, 0x40000000, 3, null, 4, 0x80, null);
        if (h != null and @intFromPtr(h.?) != 0xFFFFFFFF) {
            g_log_handle = h;
            return h;
        }
    }
    return null;
}

pub fn logMsg(comptime fmt: []const u8, args: anytype) void {
    var buf: [512:0]u8 = undefined;
    const msg = std.fmt.bufPrintZ(&buf, "[larzuk_socket] " ++ fmt, args) catch {
        OutputDebugStringA("[larzuk_socket] WARNING: log message truncated (>512 bytes)\x00");
        return;
    };
    OutputDebugStringA(msg.ptr);

    lock();
    defer unlock();

    const msg_len: u32 = @intCast(msg.len);
    if (g_log_buf_pos + msg_len >= g_log_buf.len) {
        flushLogBufferLocked();
    }
    if (msg_len < g_log_buf.len) {
        @memcpy(g_log_buf[g_log_buf_pos .. g_log_buf_pos + msg_len], msg[0..msg_len]);
        g_log_buf_pos += msg_len;
    }
    flushLogBufferLocked();
}

fn flushLogBufferLocked() void {
    if (g_log_buf_pos == 0) return;
    const h = getLogHandle();
    if (h) |hFile| {
        _ = SetFilePointer(hFile, 0, null, 2); // FILE_END
        var written: u32 = 0;
        _ = WriteFile(hFile, &g_log_buf, g_log_buf_pos, &written, null);
    }
    g_log_buf_pos = 0;
}

pub fn flushLogBuffer() void {
    lock();
    defer unlock();
    flushLogBufferLocked();
}

pub fn closeLog() void {
    lock();
    defer unlock();
    flushLogBufferLocked();
    if (g_log_handle) |h| {
        _ = CloseHandle(h);
        g_log_handle = null;
    }
    g_log_init = false;
}
