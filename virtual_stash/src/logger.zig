const std = @import("std");
const builtin = @import("builtin");
const win = std.os.windows;

pub const Level = enum {
    info,
    warn,
    err,

    pub fn asStr(self: Level) []const u8 {
        return switch (self) {
            .info => "INFO",
            .warn => "WARN",
            .err => "ERR",
        };
    }
};

pub const AuditFields = struct {
    level: Level = .info,
    event: []const u8,
    gs_id: []const u8 = "-",
    account: []const u8 = "-",
    char_name: []const u8 = "-",
    scope: []const u8 = "-",
    from_page: u8 = 0,
    to_page: u8 = 0,
    owner_ver: u64 = 0,
    detail: []const u8 = "-",
};

pub const TRUNCATED_FALLBACK = "[virtual_stash] level=ERR event=LOG_TRUNCATED\n";

/// Pure host-testable structured single-line audit formatter matching Spec §6.2:
/// `[virtual_stash] ts=<ms> level=<INFO|WARN|ERR> event=<EVENT> gs=<id> acct=<acct> char=<char> scope=<scope> from=<p1> to=<p2> owner_ver=<v> detail=<msg>\n`
/// Always writes into `buf` (including on overflow truncation fallback) so callers can
/// safely NUL-terminate `buf[line.len] = 0` without reading uninitialized stack memory.
pub fn formatAuditLine(buf: []u8, ts_ms: u32, fields: AuditFields) []const u8 {
    return std.fmt.bufPrint(
        buf,
        "[virtual_stash] ts={d} level={s} event={s} gs={s} acct={s} char={s} scope={s} from={d} to={d} owner_ver={d} detail={s}\n",
        .{
            ts_ms,
            fields.level.asStr(),
            nonEmpty(fields.event),
            nonEmpty(fields.gs_id),
            nonEmpty(fields.account),
            nonEmpty(fields.char_name),
            nonEmpty(fields.scope),
            fields.from_page,
            fields.to_page,
            fields.owner_ver,
            nonEmpty(fields.detail),
        },
    ) catch {
        const copy_len = @min(buf.len, TRUNCATED_FALLBACK.len);
        @memcpy(buf[0..copy_len], TRUNCATED_FALLBACK[0..copy_len]);
        return buf[0..copy_len];
    };
}

fn nonEmpty(s: []const u8) []const u8 {
    return if (s.len > 0) s else "-";
}

// ============================================================================
// Win32 Backend (OutputDebugStringA + Z:\mods\virtual_stash.log)
// ============================================================================

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;
extern "kernel32" fn GetTickCount() callconv(.winapi) u32;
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
var g_cs_ready: bool = false;
var g_log_handle: ?*anyopaque = null;
var g_log_tried: bool = false;

pub fn initLock() void {
    if (builtin.os.tag != .windows) return;
    if (!g_cs_ready) {
        InitializeCriticalSection(@ptrCast(&g_cs_buf));
        g_cs_ready = true;
    }
}

fn lock() void {
    if (g_cs_ready) EnterCriticalSection(@ptrCast(&g_cs_buf));
}

fn unlock() void {
    if (g_cs_ready) LeaveCriticalSection(@ptrCast(&g_cs_buf));
}

fn getLogHandleLocked() ?*anyopaque {
    if (g_log_tried) return g_log_handle;
    g_log_tried = true;

    const targets = [_][*:0]const u8{
        "Z:\\mods\\virtual_stash.log",
        "/mods/virtual_stash.log",
        "virtual_stash.log",
    };
    for (targets) |path| {
        const h = CreateFileA(path, 0x40000000, 3, null, 4, 0x80, null);
        if (h != null and @intFromPtr(h.?) != 0xFFFFFFFF) {
            g_log_handle = h;
            return h;
        }
    }
    return null;
}

pub fn logAudit(fields: AuditFields) void {
    if (builtin.os.tag != .windows) return;

    var buf: [640]u8 = undefined;
    const line = formatAuditLine(buf[0 .. buf.len - 1], GetTickCount(), fields);
    buf[line.len] = 0;

    OutputDebugStringA(@ptrCast(buf[0..line.len :0].ptr));

    lock();
    defer unlock();

    if (getLogHandleLocked()) |hFile| {
        _ = SetFilePointer(hFile, 0, null, 2); // FILE_END
        var written: u32 = 0;
        _ = WriteFile(hFile, line.ptr, @intCast(line.len), &written, null);
    }
}

pub fn closeLog() void {
    if (builtin.os.tag != .windows) return;
    lock();
    defer unlock();
    if (g_log_handle) |h| {
        _ = CloseHandle(h);
        g_log_handle = null;
    }
    g_log_tried = false;
}

test "formatAuditLine matches Spec 6.2 structured single-line format" {
    var buf: [256]u8 = undefined;
    const line = formatAuditLine(&buf, 12345, .{
        .level = .warn,
        .event = "CAS_CONFLICT",
        .gs_id = "gs1",
        .account = "acct1",
        .char_name = "sorc",
        .scope = "sc_lad_lod",
        .from_page = 2,
        .to_page = 3,
        .owner_ver = 9,
        .detail = "owner_version_conflict",
    });
    try std.testing.expectEqualStrings(
        "[virtual_stash] ts=12345 level=WARN event=CAS_CONFLICT gs=gs1 acct=acct1 char=sorc scope=sc_lad_lod from=2 to=3 owner_ver=9 detail=owner_version_conflict\n",
        line,
    );
}

test "formatAuditLine overflow safely copies fallback into caller buf for NUL termination" {
    // 1. Buffer too small for full formatted line, large enough for fallback + NUL
    var buf: [64]u8 = [_]u8{0xAA} ** 64;
    const line = formatAuditLine(buf[0 .. buf.len - 1], 999, .{
        .level = .err,
        .event = "VERY_LONG_EVENT_NAME",
        .gs_id = "gameserver-alpha-01",
        .account = "account_with_long_name",
        .char_name = "long_char_name",
        .scope = "hc_lad_lod",
        .detail = "this_detail_string_forces_truncation_past_63_bytes",
    });
    try std.testing.expectEqual(@intFromPtr(&buf[0]), @intFromPtr(line.ptr));
    try std.testing.expectEqualStrings(TRUNCATED_FALLBACK, line);
    buf[line.len] = 0;
    try std.testing.expectEqualStrings(TRUNCATED_FALLBACK, std.mem.sliceTo(&buf, 0));

    // 2. Tiny buffer even smaller than TRUNCATED_FALLBACK
    var tiny: [17]u8 = [_]u8{0xBB} ** 17;
    const tiny_line = formatAuditLine(tiny[0 .. tiny.len - 1], 1, .{
        .event = "OVERFLOW",
        .detail = "overflow",
    });
    try std.testing.expectEqual(@intFromPtr(&tiny[0]), @intFromPtr(tiny_line.ptr));
    try std.testing.expectEqual(@as(usize, 16), tiny_line.len);
    try std.testing.expectEqualStrings(TRUNCATED_FALLBACK[0..16], tiny_line);
    tiny[tiny_line.len] = 0;
    try std.testing.expectEqualStrings(TRUNCATED_FALLBACK[0..16], std.mem.sliceTo(&tiny, 0));
}
