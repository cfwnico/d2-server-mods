const std = @import("std");
const builtin = @import("builtin");

pub const MIN_PAGES: u8 = 1;
pub const MAX_PAGES: u8 = 50;
pub const DEFAULT_MAX_PAGES: u8 = 10;
pub const DEFAULT_COOLDOWN_MS: u32 = 500;
pub const MAX_COOLDOWN_MS: u32 = 60_000;
pub const DEFAULT_PORT: u16 = 7420;
pub const DEFAULT_CONNECT_TIMEOUT_MS: u32 = 500;
pub const MIN_CONNECT_TIMEOUT_MS: u32 = 50;
pub const MAX_CONNECT_TIMEOUT_MS: u32 = 10_000;
pub const DEFAULT_IO_TIMEOUT_MS: u32 = 1500;
pub const MIN_IO_TIMEOUT_MS: u32 = 100;
pub const MAX_IO_TIMEOUT_MS: u32 = 30_000;

pub const INI_CANDIDATE_PATHS = [_][*:0]const u8{
    "Z:\\mods\\virtual_stash.ini",
    "/mods/virtual_stash.ini",
    ".\\bin\\virtual_stash.ini",
    "bin\\virtual_stash.ini",
    ".\\virtual_stash.ini",
    "virtual_stash.ini",
};

/// Startup-frozen read-only configuration.
/// Loaded once during `DLL_PROCESS_ATTACH` and never mutated or reloaded at runtime.
pub const Config = struct {
    enabled: bool = true,
    max_pages: u8 = DEFAULT_MAX_PAGES,
    enable_tokens: bool = true,
    cooldown_ms: u32 = DEFAULT_COOLDOWN_MS,

    host_buf: [128]u8 = initFixedBuf(128, "virtual-stash-sidecar"),
    host_len: u8 = "virtual-stash-sidecar".len,
    port: u16 = DEFAULT_PORT,

    auth_token_buf: [128]u8 = [_]u8{0} ** 128,
    auth_token_len: u8 = 0,

    connect_timeout_ms: u32 = DEFAULT_CONNECT_TIMEOUT_MS,
    io_timeout_ms: u32 = DEFAULT_IO_TIMEOUT_MS,

    gs_id_buf: [32]u8 = initFixedBuf(32, "gs1"),
    gs_id_len: u8 = "gs1".len,

    loaded_from_file: bool = false,
    source_path: ?[*:0]const u8 = null,

    pub fn host(self: *const Config) []const u8 {
        return self.host_buf[0..self.host_len];
    }

    pub fn hostZ(self: *const Config) [*:0]const u8 {
        return @ptrCast(&self.host_buf);
    }

    pub fn authToken(self: *const Config) []const u8 {
        return self.auth_token_buf[0..self.auth_token_len];
    }

    pub fn gsId(self: *const Config) []const u8 {
        return self.gs_id_buf[0..self.gs_id_len];
    }

    /// Probe candidate INI paths once at startup and return a frozen Config.
    /// No runtime hot-reload by design.
    pub fn load() Config {
        if (builtin.os.tag != .windows) {
            return .{};
        }
        return loadWin32();
    }

    /// Pure platform-independent INI parser supporting `[general]` and `[sidecar]`.
    /// - Strips optional UTF-8 BOM
    /// - Ignores `;` and `#` full-line and inline comments
    /// - Case-insensitive section and key matching
    /// - Clamps `max_pages` to `1..50` and numeric parameters to safe bounds
    pub fn parseIniBytes(raw_bytes: []const u8) Config {
        var cfg = Config{};

        const content = if (raw_bytes.len >= 3 and
            raw_bytes[0] == 0xEF and raw_bytes[1] == 0xBB and raw_bytes[2] == 0xBF)
            raw_bytes[3..]
        else
            raw_bytes;

        const Section = enum { none, general, sidecar };
        var section: Section = .none;

        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0 or line[0] == ';' or line[0] == '#') continue;

            if (line[0] == '[') {
                if (std.mem.indexOfScalar(u8, line, ']')) |end_idx| {
                    const sec_name = std.mem.trim(u8, line[1..end_idx], " \t");
                    if (std.ascii.eqlIgnoreCase(sec_name, "general")) {
                        section = .general;
                    } else if (std.ascii.eqlIgnoreCase(sec_name, "sidecar")) {
                        section = .sidecar;
                    } else {
                        section = .none;
                    }
                } else {
                    section = .none;
                }
                continue;
            }

            if (section == .none) continue;

            const eq_idx = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = std.mem.trim(u8, line[0..eq_idx], " \t");
            const raw_val = stripInlineComment(line[eq_idx + 1 ..]);
            const val = std.mem.trim(u8, raw_val, " \t");
            if (key.len == 0) continue;

            switch (section) {
                .general => {
                    if (std.ascii.eqlIgnoreCase(key, "enabled")) {
                        if (parseI64(val)) |v| cfg.enabled = (v != 0);
                    } else if (std.ascii.eqlIgnoreCase(key, "max_pages")) {
                        if (parseI64(val)) |v| {
                            cfg.max_pages = @intCast(clampI64(v, MIN_PAGES, MAX_PAGES));
                        } else {
                            cfg.max_pages = DEFAULT_MAX_PAGES;
                        }
                    } else if (std.ascii.eqlIgnoreCase(key, "enable_tokens")) {
                        if (parseI64(val)) |v| cfg.enable_tokens = (v != 0);
                    } else if (std.ascii.eqlIgnoreCase(key, "cooldown_ms")) {
                        if (parseI64(val)) |v| {
                            cfg.cooldown_ms = @intCast(clampI64(v, 0, MAX_COOLDOWN_MS));
                        }
                    }
                },
                .sidecar => {
                    if (std.ascii.eqlIgnoreCase(key, "host")) {
                        if (val.len > 0) {
                            cfg.host_len = copyFixedZ(128, &cfg.host_buf, val);
                        }
                    } else if (std.ascii.eqlIgnoreCase(key, "port")) {
                        if (parseI64(val)) |v| {
                            cfg.port = @intCast(clampI64(v, 1, 65535));
                        }
                    } else if (std.ascii.eqlIgnoreCase(key, "auth_token")) {
                        cfg.auth_token_len = copyFixedZ(128, &cfg.auth_token_buf, val);
                    } else if (std.ascii.eqlIgnoreCase(key, "connect_timeout_ms")) {
                        if (parseI64(val)) |v| {
                            cfg.connect_timeout_ms = @intCast(clampI64(v, MIN_CONNECT_TIMEOUT_MS, MAX_CONNECT_TIMEOUT_MS));
                        }
                    } else if (std.ascii.eqlIgnoreCase(key, "io_timeout_ms")) {
                        if (parseI64(val)) |v| {
                            cfg.io_timeout_ms = @intCast(clampI64(v, MIN_IO_TIMEOUT_MS, MAX_IO_TIMEOUT_MS));
                        }
                    } else if (std.ascii.eqlIgnoreCase(key, "gs_id")) {
                        if (val.len > 0) {
                            cfg.gs_id_len = copyFixedZ(32, &cfg.gs_id_buf, val);
                        }
                    }
                },
                .none => {},
            }
        }

        return cfg;
    }

    /// Formats a safe audit summary (NEVER prints raw `auth_token`).
    pub fn formatSummary(self: *const Config, buf: []u8) []const u8 {
        return std.fmt.bufPrint(
            buf,
            "enabled={d} max_pages={d} enable_tokens={d} cooldown_ms={d} sidecar={s}:{d} gs_id={s} token_set={d} conn_ms={d} io_ms={d} from_file={d}",
            .{
                @as(u32, if (self.enabled) 1 else 0),
                self.max_pages,
                @as(u32, if (self.enable_tokens) 1 else 0),
                self.cooldown_ms,
                self.host(),
                self.port,
                self.gsId(),
                @as(u32, if (self.auth_token_len > 0) 1 else 0),
                self.connect_timeout_ms,
                self.io_timeout_ms,
                @as(u32, if (self.loaded_from_file) 1 else 0),
            },
        ) catch "config_summary_truncated";
    }
};

fn initFixedBuf(comptime N: usize, init_str: []const u8) [N]u8 {
    var out = [_]u8{0} ** N;
    const n = @min(init_str.len, N - 1);
    @memcpy(out[0..n], init_str[0..n]);
    return out;
}

fn copyFixedZ(comptime N: usize, dst: *[N]u8, src: []const u8) u8 {
    @memset(dst, 0);
    const max_copy = @min(src.len, N - 1);
    @memcpy(dst[0..max_copy], src[0..max_copy]);
    return @intCast(max_copy);
}

fn stripInlineComment(s: []const u8) []const u8 {
    var end = s.len;
    if (std.mem.indexOfScalar(u8, s, ';')) |idx| {
        end = @min(end, idx);
    }
    if (std.mem.indexOfScalar(u8, s, '#')) |idx| {
        end = @min(end, idx);
    }
    return s[0..end];
}

fn parseI64(s: []const u8) ?i64 {
    if (s.len == 0) return null;
    return std.fmt.parseInt(i64, s, 10) catch null;
}

fn clampI64(val: i64, lo: i64, hi: i64) i64 {
    if (val <= lo) return lo;
    if (val >= hi) return hi;
    return val;
}

// ============================================================================
// Win32 Startup INI Loader (Windows target only)
// ============================================================================

const win = std.os.windows;
const INVALID_FILE_ATTRIBUTES: u32 = 0xFFFFFFFF;
const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
const GENERIC_READ: u32 = 0x80000000;
const FILE_SHARE_READ_WRITE: u32 = 3;
const OPEN_EXISTING: u32 = 3;
const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;

extern "kernel32" fn GetFileAttributesA(lpFileName: [*:0]const u8) callconv(.winapi) u32;
extern "kernel32" fn CreateFileA(
    lpFileName: [*:0]const u8,
    dwDesiredAccess: u32,
    dwShareMode: u32,
    lpSecurityAttributes: ?*anyopaque,
    dwCreationDisposition: u32,
    dwFlagsAndAttributes: u32,
    hTemplateFile: ?*anyopaque,
) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn ReadFile(
    hFile: *anyopaque,
    lpBuffer: [*]u8,
    nNumberOfBytesToRead: u32,
    lpNumberOfBytesRead: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) win.BOOL;
extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(.winapi) win.BOOL;

fn loadWin32() Config {
    for (INI_CANDIDATE_PATHS) |path| {
        const attr = GetFileAttributesA(path);
        if (attr != INVALID_FILE_ATTRIBUTES and (attr & FILE_ATTRIBUTE_DIRECTORY) == 0) {
            return loadFromPathWin32(path);
        }
    }
    return .{};
}

fn loadFromPathWin32(ini_path: [*:0]const u8) Config {
    const h = CreateFileA(
        ini_path,
        GENERIC_READ,
        FILE_SHARE_READ_WRITE,
        null,
        OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL,
        null,
    );
    if (h == null or @intFromPtr(h.?) == 0xFFFFFFFF) {
        return .{};
    }
    defer _ = CloseHandle(h.?);

    var file_buf: [8192]u8 = undefined;
    var total_read: usize = 0;
    while (total_read < file_buf.len) {
        var chunk_read: u32 = 0;
        const remaining: u32 = @intCast(file_buf.len - total_read);
        if (ReadFile(h.?, file_buf[total_read..].ptr, remaining, &chunk_read, null) == .FALSE) {
            return .{};
        }
        if (chunk_read == 0) break;
        total_read += chunk_read;
    }

    var cfg = Config.parseIniBytes(file_buf[0..total_read]);
    cfg.loaded_from_file = true;
    cfg.source_path = ini_path;
    return cfg;
}

// ============================================================================
// Host Unit Tests
// ============================================================================

test "default config has safe specification defaults" {
    const cfg = Config{};
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u8, 10), cfg.max_pages);
    try std.testing.expect(cfg.enable_tokens);
    try std.testing.expectEqual(@as(u32, 500), cfg.cooldown_ms);
    try std.testing.expectEqualStrings("virtual-stash-sidecar", cfg.host());
    try std.testing.expectEqual(@as(u16, 7420), cfg.port);
    try std.testing.expectEqualStrings("", cfg.authToken());
    try std.testing.expectEqual(@as(u32, 500), cfg.connect_timeout_ms);
    try std.testing.expectEqual(@as(u32, 1500), cfg.io_timeout_ms);
    try std.testing.expectEqualStrings("gs1", cfg.gsId());
    try std.testing.expect(!cfg.loaded_from_file);
}

test "parseIniBytes parses complete INI with BOM, comments, and CRLF" {
    const ini =
        "\xEF\xBB\xBF" ++
        "; header comment\r\n" ++
        "[GENERAL]\r\n" ++
        "enabled = 1\r\n" ++
        "max_pages = 25 ; pages\r\n" ++
        "enable_tokens = 0 # command only\r\n" ++
        "cooldown_ms = 750\r\n" ++
        "\r\n" ++
        "[Sidecar]\r\n" ++
        "host = 10.0.0.5\r\n" ++
        "port = 8420\r\n" ++
        "auth_token = super_secret_key_123\r\n" ++
        "connect_timeout_ms = 600\r\n" ++
        "io_timeout_ms = 2000\r\n" ++
        "gs_id = gs2\r\n";

    const cfg = Config.parseIniBytes(ini);
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u8, 25), cfg.max_pages);
    try std.testing.expect(!cfg.enable_tokens);
    try std.testing.expectEqual(@as(u32, 750), cfg.cooldown_ms);
    try std.testing.expectEqualStrings("10.0.0.5", cfg.host());
    try std.testing.expectEqual(@as(u16, 8420), cfg.port);
    try std.testing.expectEqualStrings("super_secret_key_123", cfg.authToken());
    try std.testing.expectEqual(@as(u32, 600), cfg.connect_timeout_ms);
    try std.testing.expectEqual(@as(u32, 2000), cfg.io_timeout_ms);
    try std.testing.expectEqualStrings("gs2", cfg.gsId());
}

test "parseIniBytes clamps max_pages to 1..50 and timeouts/port safely" {
    const low = Config.parseIniBytes(
        \\[general]
        \\max_pages = 0
        \\cooldown_ms = -50
        \\[sidecar]
        \\port = 0
        \\connect_timeout_ms = 1
        \\io_timeout_ms = 5
    );
    try std.testing.expectEqual(@as(u8, 1), low.max_pages);
    try std.testing.expectEqual(@as(u32, 0), low.cooldown_ms);
    try std.testing.expectEqual(@as(u16, 1), low.port);
    try std.testing.expectEqual(MIN_CONNECT_TIMEOUT_MS, low.connect_timeout_ms);
    try std.testing.expectEqual(MIN_IO_TIMEOUT_MS, low.io_timeout_ms);

    const high = Config.parseIniBytes(
        \\[general]
        \\max_pages = 999
        \\cooldown_ms = 999999
        \\[sidecar]
        \\port = 99999
        \\connect_timeout_ms = 999999
        \\io_timeout_ms = 999999
    );
    try std.testing.expectEqual(@as(u8, 50), high.max_pages);
    try std.testing.expectEqual(MAX_COOLDOWN_MS, high.cooldown_ms);
    try std.testing.expectEqual(@as(u16, 65535), high.port);
    try std.testing.expectEqual(MAX_CONNECT_TIMEOUT_MS, high.connect_timeout_ms);
    try std.testing.expectEqual(MAX_IO_TIMEOUT_MS, high.io_timeout_ms);

    const invalid = Config.parseIniBytes("[general]\nmax_pages = abc\n");
    try std.testing.expectEqual(@as(u8, 10), invalid.max_pages);
}

test "parseIniBytes ignores unknown sections and formatSummary redacts auth_token" {
    const ini =
        \\[other]
        \\enabled = 0
        \\max_pages = 50
        \\[general]
        \\enabled = 1
        \\max_pages = 12
        \\[sidecar]
        \\auth_token = TOP_SECRET_DO_NOT_LOG
        \\gs_id = gs-alpha
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u8, 12), cfg.max_pages);

    var buf: [256]u8 = undefined;
    const summary = cfg.formatSummary(&buf);
    try std.testing.expect(std.mem.indexOf(u8, summary, "TOP_SECRET_DO_NOT_LOG") == null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "token_set=1") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "gs_id=gs-alpha") != null);
}
