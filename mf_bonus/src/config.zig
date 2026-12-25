const std = @import("std");
const win = std.os.windows;

pub const MAX_BONUS_MF: u32 = 100_000;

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

pub const INI_CANDIDATE_PATHS = [_][*:0]const u8{
    "Z:\\mods\\mf_bonus.ini",
    "/mods/mf_bonus.ini",
    ".\\bin\\mf_bonus.ini",
    "bin\\mf_bonus.ini",
    ".\\mf_bonus.ini",
    "mf_bonus.ini",
};

/// Immutable runtime configuration loaded once during `DLL_PROCESS_ATTACH`.
/// Missing or unreadable INI files fail closed (`bonus_mf = 0`).
pub const Config = struct {
    enabled: bool = true,
    bonus_mf: u32 = 0,
    log_verbose: bool = false,
    loaded_from_file: bool = false,
    source_path: ?[*:0]const u8 = null,

    /// Probe candidate INI paths once at startup and return a frozen Config.
    /// Never polled or reloaded at runtime.
    pub fn load() Config {
        for (INI_CANDIDATE_PATHS) |path| {
            const attr = GetFileAttributesA(path);
            if (attr != INVALID_FILE_ATTRIBUTES and (attr & FILE_ATTRIBUTE_DIRECTORY) == 0) {
                return loadFromPath(path);
            }
        }
        return .{};
    }

    fn loadFromPath(ini_path: [*:0]const u8) Config {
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

        var cfg = parseIniBytes(file_buf[0..total_read]);
        cfg.loaded_from_file = true;
        cfg.source_path = ini_path;
        return cfg;
    }

    /// Pure platform-independent INI parser for `[Settings]`:
    /// - Strips optional UTF-8 BOM
    /// - Ignores `;` and `#` full-line and inline comments
    /// - Trims whitespace and matches section/key names case-insensitively
    /// - Clamps `BonusMF` to `[0, 100000]` (negative or invalid values -> `0`)
    pub fn parseIniBytes(raw_bytes: []const u8) Config {
        var cfg = Config{};

        const content = if (raw_bytes.len >= 3 and
            raw_bytes[0] == 0xEF and raw_bytes[1] == 0xBB and raw_bytes[2] == 0xBF)
            raw_bytes[3..]
        else
            raw_bytes;

        var in_settings = false;
        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0 or line[0] == ';' or line[0] == '#') continue;

            if (line[0] == '[') {
                if (std.mem.indexOfScalar(u8, line, ']')) |end_idx| {
                    const sec_name = std.mem.trim(u8, line[1..end_idx], " \t");
                    in_settings = std.ascii.eqlIgnoreCase(sec_name, "Settings");
                } else {
                    in_settings = false;
                }
                continue;
            }

            if (!in_settings) continue;

            const eq_idx = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = std.mem.trim(u8, line[0..eq_idx], " \t");
            const raw_val = stripInlineComment(line[eq_idx + 1 ..]);
            const val = std.mem.trim(u8, raw_val, " \t");
            if (key.len == 0) continue;

            if (std.ascii.eqlIgnoreCase(key, "Enabled")) {
                if (parseI64(val)) |v| {
                    cfg.enabled = (v != 0);
                }
            } else if (std.ascii.eqlIgnoreCase(key, "BonusMF")) {
                if (parseI64(val)) |v| {
                    cfg.bonus_mf = clampToU32(v, 0, MAX_BONUS_MF);
                } else {
                    cfg.bonus_mf = 0;
                }
            } else if (std.ascii.eqlIgnoreCase(key, "LogVerbose")) {
                if (parseI64(val)) |v| {
                    cfg.log_verbose = (v != 0);
                }
            }
        }

        return cfg;
    }

    pub fn formatSummary(self: *const Config, buf: []u8) []const u8 {
        return std.fmt.bufPrint(
            buf,
            "Enabled={d}, BonusMF={d}, LogVerbose={d}, FromFile={d}",
            .{
                @as(u32, if (self.enabled) 1 else 0),
                self.bonus_mf,
                @as(u32, if (self.log_verbose) 1 else 0),
                @as(u32, if (self.loaded_from_file) 1 else 0),
            },
        ) catch "ConfigSummary(truncated)";
    }
};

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

fn clampToU32(val: i64, lo: u32, hi: u32) u32 {
    if (val <= @as(i64, lo)) return lo;
    if (val >= @as(i64, hi)) return hi;
    return @intCast(val);
}

// ============================================================================
// Host Unit Tests
// ============================================================================

test "default fail-closed config has enabled=true, bonus_mf=0, log_verbose=false" {
    const cfg = Config{};
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u32, 0), cfg.bonus_mf);
    try std.testing.expect(!cfg.log_verbose);
    try std.testing.expect(!cfg.loaded_from_file);
    try std.testing.expect(cfg.source_path == null);
}

test "parseIniBytes parses standard template settings with BOM and comments" {
    const ini =
        "\xEF\xBB\xBF" ++
        \\; leading comment
        \\# hash comment
        \\  [settings]  ; trailing section comment
        \\  enabled = 1
        \\  bonusmf = 200 ; inline semicolon comment
        \\  LOGVERBOSE = 1 # inline hash comment
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u32, 200), cfg.bonus_mf);
    try std.testing.expect(cfg.log_verbose);
}

test "parseIniBytes clamps BonusMF into [0, 100000] and falls back to 0 on invalid" {
    const neg = Config.parseIniBytes("[Settings]\nBonusMF=-250\n");
    try std.testing.expectEqual(@as(u32, 0), neg.bonus_mf);

    const huge = Config.parseIniBytes("[Settings]\nBonusMF=99999999\n");
    try std.testing.expectEqual(MAX_BONUS_MF, huge.bonus_mf);

    const exact_max = Config.parseIniBytes("[Settings]\nBonusMF=100000\n");
    try std.testing.expectEqual(MAX_BONUS_MF, exact_max.bonus_mf);

    const invalid = Config.parseIniBytes("[Settings]\nBonusMF=200\nBonusMF=not_a_number\n");
    try std.testing.expectEqual(@as(u32, 0), invalid.bonus_mf);

    const empty_val = Config.parseIniBytes("[Settings]\nBonusMF=\n");
    try std.testing.expectEqual(@as(u32, 0), empty_val.bonus_mf);
}

test "parseIniBytes ignores keys outside [Settings] and unknown keys" {
    const ini =
        \\BonusMF=500
        \\[OtherSection]
        \\Enabled=0
        \\BonusMF=999
        \\[Settings]
        \\UnknownKey=12345
        \\Enabled=0
        \\BonusMF=350
        \\[Another]
        \\BonusMF=777
        \\LogVerbose=1
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expect(!cfg.enabled);
    try std.testing.expectEqual(@as(u32, 350), cfg.bonus_mf);
    try std.testing.expect(!cfg.log_verbose);
}

test "parseIniBytes handles CRLF line endings and empty content safely" {
    const empty = Config.parseIniBytes("");
    try std.testing.expect(empty.enabled);
    try std.testing.expectEqual(@as(u32, 0), empty.bonus_mf);
    try std.testing.expect(!empty.log_verbose);

    const crlf = Config.parseIniBytes("[Settings]\r\nEnabled=1\r\nBonusMF=150\r\nLogVerbose=0\r\n");
    try std.testing.expect(crlf.enabled);
    try std.testing.expectEqual(@as(u32, 150), crlf.bonus_mf);
    try std.testing.expect(!crlf.log_verbose);
}

test "formatSummary formats canonical startup summary" {
    const cfg = Config{
        .enabled = true,
        .bonus_mf = 200,
        .log_verbose = false,
        .loaded_from_file = true,
    };
    var buf: [128]u8 = undefined;
    try std.testing.expectEqualStrings(
        "Enabled=1, BonusMF=200, LogVerbose=0, FromFile=1",
        cfg.formatSummary(&buf),
    );
}
