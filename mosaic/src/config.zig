const std = @import("std");
const win = std.os.windows;

pub const DEFAULT_RUNEWORD_SLOT: u32 = 140;
pub const MIN_RUNEWORD_SLOT: u32 = 1;
pub const MAX_RUNEWORD_SLOT: u32 = 1024;

pub const DEFAULT_RUNEWORD_STRING_ID: u16 = 3995; // 0x0F9B ("space")
pub const DEFAULT_PERSONALIZE_NAME: []const u8 = "Mosaic";
pub const MAX_PERSONALIZE_NAME_LEN: usize = 15;

pub const DEFAULT_NO_CONSUME_CHANCE: u32 = 50;
pub const MAX_NO_CONSUME_CHANCE: u32 = 100;

pub const DEFAULT_REFRESH_DURATION_FRAMES: u32 = 375; // 15s @ 25 FPS
pub const MIN_REFRESH_DURATION_FRAMES: u32 = 1;
pub const MAX_REFRESH_DURATION_FRAMES: u32 = 15_000; // 10 min @ 25 FPS

const INVALID_FILE_ATTRIBUTES: u32 = 0xFFFFFFFF;
const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
const GENERIC_READ: u32 = 0x80000000;
const FILE_SHARE_READ_WRITE: u32 = 3;
const OPEN_EXISTING: u32 = 3;
const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;

extern "kernel32" fn GetFileAttributesA(lpFileName: [*:0]const u8) callconv(.winapi) u32;
extern "kernel32" fn GetModuleFileNameA(hModule: ?win.HINSTANCE, lpFilename: [*]u8, nSize: u32) callconv(.winapi) u32;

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
    "Z:\\mods\\mosaic.ini",
    "/mods/mosaic.ini",
    ".\\bin\\mosaic.ini",
    "bin\\mosaic.ini",
    ".\\mosaic.ini",
    "mosaic.ini",
};

/// Immutable startup configuration loaded once during `DLL_PROCESS_ATTACH`.
/// Never polled, mutated, or reloaded at runtime.
pub const Config = struct {
    enabled: bool = true,
    runeword_slot: u32 = DEFAULT_RUNEWORD_SLOT,
    runeword_string_id: u16 = DEFAULT_RUNEWORD_STRING_ID,
    personalize_name_buf: [MAX_PERSONALIZE_NAME_LEN + 1]u8 = initDefaultName(),
    personalize_name_len: u8 = @intCast(DEFAULT_PERSONALIZE_NAME.len),
    no_consume_chance: u32 = DEFAULT_NO_CONSUME_CHANCE,
    refresh_duration_frames: u32 = DEFAULT_REFRESH_DURATION_FRAMES,
    fix_assassin_nhd: bool = true,
    downgrade_on_load: bool = false,
    loaded_from_file: bool = false,
    source_path_buf: [260]u8 = [_]u8{0} ** 260,
    source_path_len: u16 = 0,

    fn initDefaultName() [MAX_PERSONALIZE_NAME_LEN + 1]u8 {
        var buf = [_]u8{0} ** (MAX_PERSONALIZE_NAME_LEN + 1);
        @memcpy(buf[0..DEFAULT_PERSONALIZE_NAME.len], DEFAULT_PERSONALIZE_NAME);
        return buf;
    }

    pub fn personalizeName(self: *const Config) []const u8 {
        return self.personalize_name_buf[0..self.personalize_name_len];
    }

    pub fn personalizeNameZ(self: *const Config) [*:0]const u8 {
        return @ptrCast(&self.personalize_name_buf);
    }

    pub fn sourcePath(self: *const Config) []const u8 {
        return self.source_path_buf[0..self.source_path_len];
    }

    /// Probe DLL-adjacent `mosaic.ini` first, then standard server candidate paths.
    pub fn load(hinst: ?win.HINSTANCE) Config {
        if (hinst != null) {
            var dll_path: [260]u8 = undefined;
            const len = GetModuleFileNameA(hinst, &dll_path, dll_path.len);
            if (len > 0 and len < dll_path.len) {
                if (buildSiblingIniPath(dll_path[0..len], "mosaic.ini")) |sib| {
                    const attr = GetFileAttributesA(sib.ptr());
                    if (attr != INVALID_FILE_ATTRIBUTES and (attr & FILE_ATTRIBUTE_DIRECTORY) == 0) {
                        if (loadFromPath(sib.slice())) |loaded| return loaded;
                    }
                }
            }
        }

        for (INI_CANDIDATE_PATHS) |path| {
            const attr = GetFileAttributesA(path);
            if (attr != INVALID_FILE_ATTRIBUTES and (attr & FILE_ATTRIBUTE_DIRECTORY) == 0) {
                if (loadFromPath(std.mem.span(path))) |loaded| return loaded;
            }
        }

        return .{};
    }

    fn loadFromPath(ini_path: []const u8) ?Config {
        if (ini_path.len == 0 or ini_path.len >= 260) return null;
        var path_z: [260]u8 = [_]u8{0} ** 260;
        @memcpy(path_z[0..ini_path.len], ini_path);

        const h = CreateFileA(
            @ptrCast(&path_z),
            GENERIC_READ,
            FILE_SHARE_READ_WRITE,
            null,
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL,
            null,
        );
        if (h == null or @intFromPtr(h.?) == 0xFFFFFFFF) {
            return null;
        }
        defer _ = CloseHandle(h.?);

        var file_buf: [16384]u8 = undefined;
        var total_read: usize = 0;
        while (total_read < file_buf.len) {
            var chunk_read: u32 = 0;
            const remaining: u32 = @intCast(file_buf.len - total_read);
            if (ReadFile(h.?, file_buf[total_read..].ptr, remaining, &chunk_read, null) == .FALSE) {
                return null;
            }
            if (chunk_read == 0) break;
            total_read += chunk_read;
        }

        var cfg = parseIniBytes(file_buf[0..total_read]);
        cfg.loaded_from_file = true;
        @memcpy(cfg.source_path_buf[0..ini_path.len], ini_path);
        cfg.source_path_buf[ini_path.len] = 0;
        cfg.source_path_len = @intCast(ini_path.len);
        return cfg;
    }

    /// Pure platform-independent INI parser for `[Mosaic]`:
    /// - Strips optional UTF-8 BOM
    /// - Ignores `;` and `#` full-line and inline comments
    /// - Trims whitespace and matches section/key names case-insensitively
    /// - Clamps numeric values into safe ranges and sanitizes `PersonalizeName` to 7-bit ASCII (<= 15 chars)
    pub fn parseIniBytes(raw_bytes: []const u8) Config {
        var cfg = Config{};

        const content = if (raw_bytes.len >= 3 and
            raw_bytes[0] == 0xEF and raw_bytes[1] == 0xBB and raw_bytes[2] == 0xBF)
            raw_bytes[3..]
        else
            raw_bytes;

        var in_mosaic = false;
        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0 or line[0] == ';' or line[0] == '#') continue;

            if (line[0] == '[') {
                if (std.mem.indexOfScalar(u8, line, ']')) |end_idx| {
                    const sec_name = std.mem.trim(u8, line[1..end_idx], " \t");
                    in_mosaic = std.ascii.eqlIgnoreCase(sec_name, "Mosaic");
                } else {
                    in_mosaic = false;
                }
                continue;
            }

            if (!in_mosaic) continue;

            const eq_idx = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = std.mem.trim(u8, line[0..eq_idx], " \t");
            const raw_val = stripInlineComment(line[eq_idx + 1 ..]);
            const val = std.mem.trim(u8, raw_val, " \t");
            if (key.len == 0) continue;

            if (std.ascii.eqlIgnoreCase(key, "Enabled")) {
                if (parseI64(val)) |v| {
                    cfg.enabled = (v != 0);
                }
            } else if (std.ascii.eqlIgnoreCase(key, "RunewordSlot")) {
                if (parseI64(val)) |v| {
                    cfg.runeword_slot = clampToU32(v, MIN_RUNEWORD_SLOT, MAX_RUNEWORD_SLOT);
                } else {
                    cfg.runeword_slot = DEFAULT_RUNEWORD_SLOT;
                }
            } else if (std.ascii.eqlIgnoreCase(key, "RunewordStringId")) {
                if (parseI64(val)) |v| {
                    cfg.runeword_string_id = @intCast(clampToU32(v, 0, 65535));
                } else {
                    cfg.runeword_string_id = DEFAULT_RUNEWORD_STRING_ID;
                }
            } else if (std.ascii.eqlIgnoreCase(key, "PersonalizeName")) {
                cfg.setPersonalizeName(val);
            } else if (std.ascii.eqlIgnoreCase(key, "NoConsumeChance")) {
                if (parseI64(val)) |v| {
                    cfg.no_consume_chance = clampToU32(v, 0, MAX_NO_CONSUME_CHANCE);
                } else {
                    cfg.no_consume_chance = DEFAULT_NO_CONSUME_CHANCE;
                }
            } else if (std.ascii.eqlIgnoreCase(key, "RefreshDurationFrames")) {
                if (parseI64(val)) |v| {
                    cfg.refresh_duration_frames = clampToU32(v, MIN_REFRESH_DURATION_FRAMES, MAX_REFRESH_DURATION_FRAMES);
                } else {
                    cfg.refresh_duration_frames = DEFAULT_REFRESH_DURATION_FRAMES;
                }
            } else if (std.ascii.eqlIgnoreCase(key, "FixAssassinNHD")) {
                if (parseI64(val)) |v| {
                    cfg.fix_assassin_nhd = (v != 0);
                }
            } else if (std.ascii.eqlIgnoreCase(key, "DowngradeOnLoad")) {
                if (parseI64(val)) |v| {
                    cfg.downgrade_on_load = (v != 0);
                }
            }
        }

        return cfg;
    }

    fn setPersonalizeName(self: *Config, raw: []const u8) void {
        @memset(&self.personalize_name_buf, 0);
        var out_len: usize = 0;
        for (raw) |b| {
            // D2 1.14d personalization bitstream is strictly 7-bit ASCII (0x20..0x7E).
            if (b < 0x20 or b >= 0x7F) continue;
            if (out_len >= MAX_PERSONALIZE_NAME_LEN) break;
            self.personalize_name_buf[out_len] = b;
            out_len += 1;
        }
        self.personalize_name_buf[out_len] = 0;
        self.personalize_name_len = @intCast(out_len);
    }

    pub fn formatSummary(self: *const Config, buf: []u8) []const u8 {
        const pname = if (self.personalize_name_len > 0) self.personalizeName() else "<none>";
        return std.fmt.bufPrint(
            buf,
            "Enabled={d}, RunewordSlot={d}, RunewordStringId={d}, PersonalizeName={s}, NoConsumeChance={d}, RefreshDurationFrames={d}, FixAssassinNHD={d}, DowngradeOnLoad={d}, FromFile={d}",
            .{
                @as(u32, if (self.enabled) 1 else 0),
                self.runeword_slot,
                self.runeword_string_id,
                pname,
                self.no_consume_chance,
                self.refresh_duration_frames,
                @as(u32, if (self.fix_assassin_nhd) 1 else 0),
                @as(u32, if (self.downgrade_on_load) 1 else 0),
                @as(u32, if (self.loaded_from_file) 1 else 0),
            },
        ) catch "ConfigSummary(truncated)";
    }
};

const SiblingPath = struct {
    buf: [260]u8 = [_]u8{0} ** 260,
    len: usize = 0,

    fn slice(self: *const SiblingPath) []const u8 {
        return self.buf[0..self.len];
    }

    fn ptr(self: *const SiblingPath) [*:0]const u8 {
        return @ptrCast(&self.buf);
    }
};

pub fn buildSiblingIniPath(module_path: []const u8, file_name: []const u8) ?SiblingPath {
    var sep_idx: ?usize = null;
    for (module_path, 0..) |c, i| {
        if (c == '\\' or c == '/') sep_idx = i;
    }
    const dir_len = if (sep_idx) |idx| idx + 1 else 0;
    if (dir_len + file_name.len >= 260) return null;

    var out = SiblingPath{};
    if (dir_len > 0) {
        @memcpy(out.buf[0..dir_len], module_path[0..dir_len]);
    }
    @memcpy(out.buf[dir_len .. dir_len + file_name.len], file_name);
    out.len = dir_len + file_name.len;
    out.buf[out.len] = 0;
    return out;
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

fn clampToU32(val: i64, lo: u32, hi: u32) u32 {
    if (val <= @as(i64, lo)) return lo;
    if (val >= @as(i64, hi)) return hi;
    return @intCast(val);
}

// ============================================================================
// Host Unit Tests
// ============================================================================

test "default Config matches canonical 8-parameter Mosaic specification" {
    const cfg = Config{};
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u32, 140), cfg.runeword_slot);
    try std.testing.expectEqual(@as(u16, 3995), cfg.runeword_string_id);
    try std.testing.expectEqualStrings("Mosaic", cfg.personalizeName());
    try std.testing.expectEqual(@as(u32, 50), cfg.no_consume_chance);
    try std.testing.expectEqual(@as(u32, 375), cfg.refresh_duration_frames);
    try std.testing.expect(cfg.fix_assassin_nhd);
    try std.testing.expect(!cfg.downgrade_on_load);
    try std.testing.expect(!cfg.loaded_from_file);
}

test "parseIniBytes parses all 8 parameters with BOM, CRLF, and comments" {
    const ini =
        "\xEF\xBB\xBF" ++
        "; leading comment\r\n" ++
        "# hash comment\r\n" ++
        "  [mosaic] ; section comment\r\n" ++
        "  Enabled = 1\r\n" ++
        "  RunewordSlot = 167 ; Wonder\r\n" ++
        "  RunewordStringId = 0 # keep native\r\n" ++
        "  PersonalizeName = MyMosaic ; custom name\r\n" ++
        "  NoConsumeChance = 75\r\n" ++
        "  RefreshDurationFrames = 500\r\n" ++
        "  FixAssassinNHD = 0\r\n" ++
        "  DowngradeOnLoad = 1\r\n";

    const cfg = Config.parseIniBytes(ini);
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u32, 167), cfg.runeword_slot);
    try std.testing.expectEqual(@as(u16, 0), cfg.runeword_string_id);
    try std.testing.expectEqualStrings("MyMosaic", cfg.personalizeName());
    try std.testing.expectEqual(@as(u32, 75), cfg.no_consume_chance);
    try std.testing.expectEqual(@as(u32, 500), cfg.refresh_duration_frames);
    try std.testing.expect(!cfg.fix_assassin_nhd);
    try std.testing.expect(cfg.downgrade_on_load);
}

test "parseIniBytes clamps numeric bounds and handles invalid values safely" {
    const ini =
        \\[Mosaic]
        \\RunewordSlot = -5
        \\RunewordStringId = 999999
        \\NoConsumeChance = 250
        \\RefreshDurationFrames = 0
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expectEqual(MIN_RUNEWORD_SLOT, cfg.runeword_slot);
    try std.testing.expectEqual(@as(u16, 65535), cfg.runeword_string_id);
    try std.testing.expectEqual(@as(u32, 100), cfg.no_consume_chance);
    try std.testing.expectEqual(MIN_REFRESH_DURATION_FRAMES, cfg.refresh_duration_frames);

    const bad =
        \\[Mosaic]
        \\RunewordSlot = abc
        \\RunewordStringId = xyz
        \\NoConsumeChance = nope
        \\RefreshDurationFrames = bad
    ;
    const cfg2 = Config.parseIniBytes(bad);
    try std.testing.expectEqual(DEFAULT_RUNEWORD_SLOT, cfg2.runeword_slot);
    try std.testing.expectEqual(DEFAULT_RUNEWORD_STRING_ID, cfg2.runeword_string_id);
    try std.testing.expectEqual(DEFAULT_NO_CONSUME_CHANCE, cfg2.no_consume_chance);
    try std.testing.expectEqual(DEFAULT_REFRESH_DURATION_FRAMES, cfg2.refresh_duration_frames);

    const neg_chance = Config.parseIniBytes("[Mosaic]\nNoConsumeChance = -10\nRefreshDurationFrames = 999999\n");
    try std.testing.expectEqual(@as(u32, 0), neg_chance.no_consume_chance);
    try std.testing.expectEqual(MAX_REFRESH_DURATION_FRAMES, neg_chance.refresh_duration_frames);
}

test "parseIniBytes sanitizes PersonalizeName to 7-bit ASCII max 15 chars and supports empty" {
    const empty = Config.parseIniBytes("[Mosaic]\nPersonalizeName =   ; blank disables\n");
    try std.testing.expectEqualStrings("", empty.personalizeName());
    try std.testing.expectEqual(@as(u8, 0), empty.personalize_name_len);

    const long_name = Config.parseIniBytes("[Mosaic]\nPersonalizeName = 12345678901234567890\n");
    try std.testing.expectEqualStrings("123456789012345", long_name.personalizeName());

    // Non-ASCII UTF-8 bytes are stripped so 7-bit D2 bitstream is never corrupted
    const non_ascii = Config.parseIniBytes("[Mosaic]\nPersonalizeName = 马赛克Mosaic\n");
    try std.testing.expectEqualStrings("Mosaic", non_ascii.personalizeName());
}

test "parseIniBytes ignores keys outside [Mosaic] section" {
    const ini =
        \\Enabled = 0
        \\[Other]
        \\NoConsumeChance = 99
        \\DowngradeOnLoad = 1
        \\[Mosaic]
        \\NoConsumeChance = 60
        \\[Trailing]
        \\Enabled = 0
        \\FixAssassinNHD = 0
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u32, 60), cfg.no_consume_chance);
    try std.testing.expect(cfg.fix_assassin_nhd);
    try std.testing.expect(!cfg.downgrade_on_load);
}

test "buildSiblingIniPath resolves sibling INI for Windows and POSIX paths" {
    const w = buildSiblingIniPath("Z:\\mods\\mosaic.dll", "mosaic.ini").?;
    try std.testing.expectEqualStrings("Z:\\mods\\mosaic.ini", w.slice());

    const p = buildSiblingIniPath("/mods/mosaic.dll", "mosaic.ini").?;
    try std.testing.expectEqualStrings("/mods/mosaic.ini", p.slice());

    const bare = buildSiblingIniPath("mosaic.dll", "mosaic.ini").?;
    try std.testing.expectEqualStrings("mosaic.ini", bare.slice());
}
