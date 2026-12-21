const std = @import("std");
const win = std.os.windows;

const FILETIME = extern struct {
    dwLowDateTime: u32,
    dwHighDateTime: u32,
};

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;
extern "kernel32" fn GetSystemTimeAsFileTime(lpSystemTimeAsFileTime: *FILETIME) callconv(.winapi) void;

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
extern "kernel32" fn MoveFileExA(
    lpExistingFileName: [*:0]const u8,
    lpNewFileName: [*:0]const u8,
    dwFlags: u32,
) callconv(.winapi) win.BOOL;
extern "kernel32" fn DeleteFileA(lpFileName: [*:0]const u8) callconv(.winapi) win.BOOL;

const MOVEFILE_REPLACE_EXISTING: u32 = 0x1;
const INVALID_SET_FILE_POINTER: u32 = 0xFFFFFFFF;

/// Rotate log file once it reaches 10 MB (~80,000 log entries); keeps 1 backup (.old) => <= 20 MB total.
pub const LOG_MAX_BYTES: u32 = 10 * 1024 * 1024;

// Dedicated CRITICAL_SECTION protecting only log buffer & file handle (24 bytes on 32-bit Windows).
var g_log_cs: [6]u32 = [_]u32{0} ** 6;
var g_log_cs_inited: bool = false;

var g_log_handle: ?*anyopaque = null;
var g_log_path: ?[*:0]const u8 = null;
var g_log_init: bool = false;

var g_log_buf: [4096]u8 = undefined;
var g_log_buf_pos: u32 = 0;

pub fn initLock() void {
    if (!g_log_cs_inited) {
        InitializeCriticalSection(@ptrCast(&g_log_cs));
        g_log_cs_inited = true;
    }
}

fn lockLog() void {
    if (g_log_cs_inited) EnterCriticalSection(@ptrCast(&g_log_cs));
}

fn unlockLog() void {
    if (g_log_cs_inited) LeaveCriticalSection(@ptrCast(&g_log_cs));
}

/// Convert Unix epoch seconds (UTC) to Beijing Time (UTC+8) formatted as "[YYYY-MM-DD HH:MM:SS]".
/// Uses Howard Hinnant's civil-from-days algorithm so it is immune to host/container TZ settings.
pub fn formatBeijingTimeFromUnixSeconds(unix_sec: i64, buf: *[21]u8) []const u8 {
    const bj_sec: i64 = unix_sec + 8 * 3600;
    const days: i64 = @divFloor(bj_sec, 86400);
    const sec_of_day: u32 = @intCast(@mod(bj_sec, 86400));

    const hour: u32 = sec_of_day / 3600;
    const minute: u32 = (sec_of_day % 3600) / 60;
    const second: u32 = sec_of_day % 60;

    const z: i64 = days + 719468;
    const era: i64 = @divFloor(z, 146097);
    const doe: u64 = @intCast(z - era * 146097); // [0, 146096]
    const yoe: u64 = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365; // [0, 399]
    var y: i64 = @as(i64, @intCast(yoe)) + era * 400;
    const doy: u64 = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    const mp: u64 = (5 * doy + 2) / 153; // [0, 11]
    const d: u32 = @intCast(doy - (153 * mp + 2) / 5 + 1); // [1, 31]
    const m: u32 = @intCast(if (mp < 10) mp + 3 else mp - 9); // [1, 12]
    if (m <= 2) y += 1;

    const year_u32: u32 = if (y >= 0 and y <= 9999) @intCast(y) else 1970;
    return std.fmt.bufPrint(buf, "[{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}]", .{
        year_u32,
        m,
        d,
        hour,
        minute,
        second,
    }) catch "[0000-00-00 00:00:00]";
}

/// Convert Win32 FILETIME (100ns ticks since 1601-01-01 UTC) to Beijing Time "[YYYY-MM-DD HH:MM:SS]".
pub fn formatBeijingTimeFromFileTime(ft_low: u32, ft_high: u32, buf: *[21]u8) []const u8 {
    const EPOCH_DIFF_SECS: i64 = 11644473600; // Seconds between 1601-01-01 and 1970-01-01
    const ticks_100ns: u64 = (@as(u64, ft_high) << 32) | @as(u64, ft_low);
    const total_secs: i64 = @intCast(ticks_100ns / 10_000_000);
    return formatBeijingTimeFromUnixSeconds(total_secs - EPOCH_DIFF_SECS, buf);
}

fn currentBeijingTime(buf: *[21]u8) []const u8 {
    var ft: FILETIME = .{ .dwLowDateTime = 0, .dwHighDateTime = 0 };
    GetSystemTimeAsFileTime(&ft);
    return formatBeijingTimeFromFileTime(ft.dwLowDateTime, ft.dwHighDateTime, buf);
}

/// Pure check for whether a log file size has reached the rotation threshold.
pub fn shouldRotateLog(current_size: u32, max_bytes: u32) bool {
    if (current_size == INVALID_SET_FILE_POINTER or max_bytes == 0) return false;
    return current_size >= max_bytes;
}

/// Build the rotated backup path (`<active_path>.old`) as a null-terminated slice.
pub fn buildRotatedPath(active_path: []const u8, buf: []u8) ?[:0]const u8 {
    return std.fmt.bufPrintZ(buf, "{s}.old", .{active_path}) catch return null;
}

fn getLogHandleLocked() ?*anyopaque {
    if (g_log_init) return g_log_handle;
    g_log_init = true;

    const targets = [_][*:0]const u8{
        "Z:\\mods\\rune_exchange.log",
        "/mods/rune_exchange.log",
        "rune_exchange.log",
    };
    for (targets) |path| {
        // GENERIC_WRITE (0x40000000), FILE_SHARE_READ|FILE_SHARE_WRITE (3), OPEN_ALWAYS (4), FILE_ATTRIBUTE_NORMAL (0x80)
        const h = CreateFileA(path, 0x40000000, 3, null, 4, 0x80, null);
        if (h != null and @intFromPtr(h.?) != 0xFFFFFFFF) {
            g_log_handle = h;
            g_log_path = path;
            return h;
        }
    }
    return null;
}

fn rotateLogLocked() void {
    const active_path = g_log_path orelse return;
    if (g_log_handle) |h| {
        _ = CloseHandle(h);
        g_log_handle = null;
    }
    g_log_path = null;
    g_log_init = false;

    const path_slice = std.mem.sliceTo(active_path, 0);
    var old_buf: [260]u8 = undefined;
    if (buildRotatedPath(path_slice, &old_buf)) |old_path| {
        if (MoveFileExA(active_path, old_path.ptr, MOVEFILE_REPLACE_EXISTING) == .FALSE) {
            // Fallback for filesystems where MoveFileEx replace fails if target exists
            _ = DeleteFileA(old_path.ptr);
            _ = MoveFileExA(active_path, old_path.ptr, MOVEFILE_REPLACE_EXISTING);
        }
    }
}

fn flushLogBufferLocked() void {
    if (g_log_buf_pos == 0) return;
    if (getLogHandleLocked()) |hFile| {
        const end_pos = SetFilePointer(hFile, 0, null, 2); // FILE_END returns current file size
        if (shouldRotateLog(end_pos, LOG_MAX_BYTES)) {
            rotateLogLocked();
            if (getLogHandleLocked()) |new_file| {
                _ = SetFilePointer(new_file, 0, null, 2);
                var written: u32 = 0;
                _ = WriteFile(new_file, &g_log_buf, g_log_buf_pos, &written, null);
            }
        } else {
            var written: u32 = 0;
            _ = WriteFile(hFile, &g_log_buf, g_log_buf_pos, &written, null);
        }
    }
    g_log_buf_pos = 0;
}

fn emitLine(line: [:0]const u8) void {
    OutputDebugStringA(line.ptr);

    lockLog();
    defer unlockLog();

    const msg_len: u32 = @intCast(line.len);
    if (g_log_buf_pos + msg_len >= g_log_buf.len) {
        flushLogBufferLocked();
    }
    if (msg_len < g_log_buf.len) {
        @memcpy(g_log_buf[g_log_buf_pos .. g_log_buf_pos + msg_len], line[0..msg_len]);
        g_log_buf_pos += msg_len;
    }
}

/// Format a system log line with Beijing Time prefix: "[YYYY-MM-DD HH:MM:SS] [rune_exchange] ..."
pub fn formatLogLine(buf: []u8, ts: []const u8, body: []const u8) ?[:0]const u8 {
    return std.fmt.bufPrintZ(buf, "{s} [rune_exchange] {s}", .{ ts, body }) catch return null;
}

/// Format a player-scoped log line: "[YYYY-MM-DD HH:MM:SS] [rune_exchange] [acc=... char=...] ..."
pub fn formatPlayerLogLine(buf: []u8, ts: []const u8, acc: []const u8, char_name: []const u8, body: []const u8) ?[:0]const u8 {
    const safe_acc = if (acc.len > 0) acc else "?";
    const safe_char = if (char_name.len > 0) char_name else "?";
    return std.fmt.bufPrintZ(buf, "{s} [rune_exchange] [acc={s} char={s}] {s}", .{
        ts,
        safe_acc,
        safe_char,
        body,
    }) catch return null;
}

/// Buffered system log (Beijing Time + [rune_exchange] prefix). Thread-safe via dedicated log lock.
pub fn logMsg(comptime fmt: []const u8, args: anytype) void {
    var ts_buf: [21]u8 = undefined;
    const ts = currentBeijingTime(&ts_buf);

    var body_buf: [448]u8 = undefined;
    const body = std.fmt.bufPrint(&body_buf, fmt, args) catch {
        OutputDebugStringA("[rune_exchange] WARNING: log message truncated (>448 bytes)\x00");
        return;
    };

    var line_buf: [513]u8 = undefined;
    const line = formatLogLine(&line_buf, ts, body) orelse {
        OutputDebugStringA("[rune_exchange] WARNING: log message truncated (>512 bytes)\x00");
        return;
    };
    emitLine(line);
}

/// Buffered player action log (Beijing Time + [rune_exchange] + [acc=... char=...] prefix).
pub fn logPlayerMsg(acc: []const u8, char_name: []const u8, comptime fmt: []const u8, args: anytype) void {
    var ts_buf: [21]u8 = undefined;
    const ts = currentBeijingTime(&ts_buf);

    var body_buf: [384]u8 = undefined;
    const body = std.fmt.bufPrint(&body_buf, fmt, args) catch {
        OutputDebugStringA("[rune_exchange] WARNING: player log truncated (>384 bytes)\x00");
        return;
    };

    var line_buf: [513]u8 = undefined;
    const line = formatPlayerLogLine(&line_buf, ts, acc, char_name, body) orelse {
        OutputDebugStringA("[rune_exchange] WARNING: player log truncated (>512 bytes)\x00");
        return;
    };
    emitLine(line);
}

/// Flush buffered log messages to disk. Thread-safe; never requires caller state lock.
pub fn flushLogBuffer() void {
    lockLog();
    defer unlockLog();
    flushLogBufferLocked();
}

/// Flush remaining buffer and close cached file handle. Safe to call on DLL_PROCESS_DETACH.
pub fn closeLog() void {
    lockLog();
    defer unlockLog();
    flushLogBufferLocked();
    if (g_log_handle) |h| {
        _ = CloseHandle(h);
        g_log_handle = null;
    }
    g_log_path = null;
    g_log_init = false;
}

/// Lightweight debug-only log (OutputDebugStringA only, no file I/O).
pub fn debugMsg(comptime fmt: []const u8, args: anytype) void {
    var ts_buf: [21]u8 = undefined;
    const ts = currentBeijingTime(&ts_buf);
    var body_buf: [448]u8 = undefined;
    const body = std.fmt.bufPrint(&body_buf, fmt, args) catch return;
    var buf: [512:0]u8 = undefined;
    const msg = std.fmt.bufPrintZ(&buf, "{s} [rune_exchange] {s}", .{ ts, body }) catch return;
    OutputDebugStringA(msg.ptr);
}

test "formatBeijingTimeFromUnixSeconds epoch and rollovers" {
    var buf: [21]u8 = undefined;

    // 1970-01-01 00:00:00 UTC -> 1970-01-01 08:00:00 UTC+8
    try std.testing.expectEqualStrings("[1970-01-01 08:00:00]", formatBeijingTimeFromUnixSeconds(0, &buf));

    // 2024-02-28 20:15:30 UTC -> 2024-02-29 04:15:30 UTC+8 (leap day rollover)
    // 2024-02-28 00:00:00 UTC = 1709078400
    const leap_utc: i64 = 1709078400 + 20 * 3600 + 15 * 60 + 30;
    try std.testing.expectEqualStrings("[2024-02-29 04:15:30]", formatBeijingTimeFromUnixSeconds(leap_utc, &buf));

    // 2025-12-31 18:30:45 UTC -> 2026-01-01 02:30:45 UTC+8 (year rollover)
    // 2026-01-01 00:00:00 UTC = 1767225600 -> minus 5h 29m 15s = 1767205845
    const nye_utc: i64 = 1767225600 - (5 * 3600 + 29 * 60 + 15);
    try std.testing.expectEqualStrings("[2026-01-01 02:30:45]", formatBeijingTimeFromUnixSeconds(nye_utc, &buf));
}

test "formatBeijingTimeFromFileTime matches Unix epoch" {
    var buf: [21]u8 = undefined;
    // 1970-01-01 00:00:00 UTC in FILETIME ticks = 11644473600 * 10_000_000 = 0x019DB1DED53E8000
    const ticks: u64 = 11644473600 * 10_000_000;
    const low: u32 = @truncate(ticks);
    const high: u32 = @truncate(ticks >> 32);
    try std.testing.expectEqualStrings("[1970-01-01 08:00:00]", formatBeijingTimeFromFileTime(low, high, &buf));
}

test "formatPlayerLogLine includes acc/char and fallback" {
    var buf: [256]u8 = undefined;
    const line1 = formatPlayerLogLine(&buf, "[2026-12-20 13:30:05]", "admin01", "SorcA", "Exchanged") orelse unreachable;
    try std.testing.expectEqualStrings("[2026-12-20 13:30:05] [rune_exchange] [acc=admin01 char=SorcA] Exchanged", line1);

    const line2 = formatPlayerLogLine(&buf, "[2026-12-20 13:30:05]", "", "", "Fallback") orelse unreachable;
    try std.testing.expectEqualStrings("[2026-12-20 13:30:05] [rune_exchange] [acc=? char=?] Fallback", line2);
}

test "shouldRotateLog and buildRotatedPath boundary behavior" {
    try std.testing.expect(!shouldRotateLog(0, LOG_MAX_BYTES));
    try std.testing.expect(!shouldRotateLog(LOG_MAX_BYTES - 1, LOG_MAX_BYTES));
    try std.testing.expect(shouldRotateLog(LOG_MAX_BYTES, LOG_MAX_BYTES));
    try std.testing.expect(shouldRotateLog(LOG_MAX_BYTES + 128, LOG_MAX_BYTES));
    try std.testing.expect(!shouldRotateLog(INVALID_SET_FILE_POINTER, LOG_MAX_BYTES));
    try std.testing.expect(!shouldRotateLog(1024, 0));

    var buf: [260]u8 = undefined;
    const p1 = buildRotatedPath("Z:\\mods\\rune_exchange.log", &buf) orelse unreachable;
    try std.testing.expectEqualStrings("Z:\\mods\\rune_exchange.log.old", p1);

    const p2 = buildRotatedPath("/mods/rune_exchange.log", &buf) orelse unreachable;
    try std.testing.expectEqualStrings("/mods/rune_exchange.log.old", p2);

    var tiny: [8]u8 = undefined;
    try std.testing.expect(buildRotatedPath("rune_exchange.log", &tiny) == null);
}
