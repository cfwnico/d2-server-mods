const std = @import("std");
const win = std.os.windows;

extern "kernel32" fn GetFileAttributesA(lpFileName: [*:0]const u8) callconv(.winapi) u32;

const FILETIME = extern struct {
    dwLowDateTime: u32,
    dwHighDateTime: u32,
};

const WIN32_FILE_ATTRIBUTE_DATA = extern struct {
    dwFileAttributes: u32,
    ftCreationTime: FILETIME,
    ftLastAccessTime: FILETIME,
    ftLastWriteTime: FILETIME,
    nFileSizeHigh: u32,
    nFileSizeLow: u32,
};

extern "kernel32" fn GetFileAttributesExA(
    lpFileName: [*:0]const u8,
    fInfoLevelId: u32,
    lpFileInformation: *WIN32_FILE_ATTRIBUTE_DATA,
) callconv(.winapi) win.BOOL;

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

// Module-level cached state for hot-reload detection
var g_ini_path: ?[*:0]const u8 = null;
var g_last_write_low: u32 = 0;
var g_last_write_high: u32 = 0;

const INI_CANDIDATE_PATHS = [_][*:0]const u8{
    "Z:\\mods\\rune_exchange.ini",
    "/mods/rune_exchange.ini",
    ".\\bin\\rune_exchange.ini",
    "bin\\rune_exchange.ini",
    ".\\rune_exchange.ini",
    "rune_exchange.ini",
};

/// Resolve the existing INI file path. Only caches once a real file is found so a missing
/// INI at startup does not permanently blind hot-reload to a later-created file.
fn resolveIniPath() ?[*:0]const u8 {
    if (g_ini_path) |cached| return cached;

    for (INI_CANDIDATE_PATHS) |p| {
        const attr = GetFileAttributesA(p);
        if (attr != 0xFFFFFFFF) {
            g_ini_path = p;
            return p;
        }
    }
    return null;
}

/// Check if the INI file has been modified since last load.
/// Returns a new Config if changed, null if unchanged or missing.
pub fn reloadIfChanged() ?Config {
    const path = resolveIniPath() orelse return null;
    var data: WIN32_FILE_ATTRIBUTE_DATA = undefined;
    if (GetFileAttributesExA(path, 0, &data) == .FALSE) {
        // File vanished or moved; clear cache so next tick can re-probe candidates
        g_ini_path = null;
        return null;
    }

    if (data.ftLastWriteTime.dwLowDateTime == g_last_write_low and
        data.ftLastWriteTime.dwHighDateTime == g_last_write_high)
    {
        return null;
    }

    g_last_write_low = data.ftLastWriteTime.dwLowDateTime;
    g_last_write_high = data.ftLastWriteTime.dwHighDateTime;
    return Config.loadFromPath(path);
}

pub const DCConfig = struct {
    enabled: bool = true,
    trigger_item_code: [4]u8 = [_]u8{ 'r', '3', '3', ' ' },
    trigger_chance: u32 = 100,
    required_difficulty: u8 = 2, // 0=Normal, 1=Nightmare, 2=Hell
    debug_log: bool = true,
};

pub const PickedRune = struct {
    rune_id: u32,
    code: u32,
};

const RUNE_NAMES = [33][]const u8{
    "El",   "Eld",  "Tir",  "Nef",  "Eth",  "Ith",  "Tal",  "Ral",  "Ort",  "Thul", "Amn",
    "Sol",  "Shael","Dol",  "Hel",  "Io",   "Lum",  "Ko",   "Fal",  "Lem",  "Pul",  "Um",
    "Mal",  "Ist",  "Gul",  "Vex",  "Ohm",  "Lo",   "Sur",  "Ber",  "Jah",  "Cham", "Zod",
};

/// Return the official D2 short name for rune 1..33 (e.g. 24 -> "Ist", 33 -> "Zod").
pub fn runeName(rune_id: u32) []const u8 {
    if (rune_id >= 1 and rune_id <= 33) return RUNE_NAMES[rune_id - 1];
    return "?";
}

/// Encode a 1..33 rune number to D2's packed little-endian 4-byte item code (e.g. 24 -> "r24 ").
pub fn packRuneCode(rune_id: u32) u32 {
    const clamped: u32 = std.math.clamp(rune_id, 1, 33);
    const d1: u8 = @intCast((clamped / 10) + '0');
    const d2: u8 = @intCast((clamped % 10) + '0');
    return @as(u32, 'r') |
        (@as(u32, d1) << 8) |
        (@as(u32, d2) << 16) |
        (@as(u32, ' ') << 24);
}

pub const Config = struct {
    enabled: bool = true,
    test_mode: bool = false,
    only_akara: bool = false,
    min_rune: u32 = 18,
    max_rune: u32 = 30,
    weights: [33]u32 = [_]u32{
        // 1# ~ 17# (Low to Mid runes)
        5000, // 1 El
        4500, // 2 Eld
        4000, // 3 Tir
        3500, // 4 Nef
        3000, // 5 Eth
        2500, // 6 Ith
        2200, // 7 Tal
        2000, // 8 Ral
        1800, // 9 Ort
        1600, // 10 Thul
        1500, // 11 Amn
        1400, // 12 Sol
        1300, // 13 Shael
        1200, // 14 Dol
        1100, // 15 Hel
        1050, // 16 Io
        1000, // 17 Lum
        // 18# ~ 33# (High runes)
        1000, // 18 Ko
        800,  // 19 Fal
        600,  // 20 Lem
        500,  // 21 Pul
        400,  // 22 Um
        300,  // 23 Mal
        250,  // 24 Ist
        200,  // 25 Gul
        150,  // 26 Vex
        100,  // 27 Ohm
        70,   // 28 Lo
        50,   // 29 Sur
        35,   // 30 Ber
        20,   // 31 Jah
        10,   // 32 Cham
        5,    // 33 Zod
    },
    total_weight: u32 = 0,
    dc: DCConfig = .{},

    /// Load configuration from disk (or fall back to sanitized defaults if INI is absent).
    pub fn load() Config {
        if (resolveIniPath()) |path| {
            var data: WIN32_FILE_ATTRIBUTE_DATA = undefined;
            if (GetFileAttributesExA(path, 0, &data) != .FALSE) {
                g_last_write_low = data.ftLastWriteTime.dwLowDateTime;
                g_last_write_high = data.ftLastWriteTime.dwHighDateTime;
            }
            return loadFromPath(path);
        }
        return parseIniBytes("");
    }

    /// Read the INI file in a single Win32 read and parse through the pure internal seam.
    fn loadFromPath(ini_path: [*:0]const u8) Config {
        // GENERIC_READ (0x80000000), FILE_SHARE_READ|FILE_SHARE_WRITE (3), OPEN_EXISTING (3)
        const h = CreateFileA(ini_path, 0x80000000, 3, null, 3, 0x80, null);
        if (h == null or @intFromPtr(h.?) == 0xFFFFFFFF) {
            return parseIniBytes("");
        }
        defer _ = CloseHandle(h.?);

        var file_buf: [16384]u8 = undefined;
        var bytes_read: u32 = 0;
        if (ReadFile(h.?, &file_buf, file_buf.len, &bytes_read, null) == .FALSE) {
            return parseIniBytes("");
        }
        return parseIniBytes(file_buf[0..bytes_read]);
    }

    /// Internal pure seam: parse raw INI text bytes into a validated, sanitized Config.
    pub fn parseIniBytes(raw_bytes: []const u8) Config {
        var cfg = Config{};

        // Strip optional UTF-8 BOM
        const content = if (raw_bytes.len >= 3 and
            raw_bytes[0] == 0xEF and raw_bytes[1] == 0xBB and raw_bytes[2] == 0xBF)
            raw_bytes[3..]
        else
            raw_bytes;

        const Section = enum { none, settings, rune_weights, diablo_clone };
        var section: Section = .none;

        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0 or line[0] == ';' or line[0] == '#') continue;

            if (line[0] == '[') {
                if (std.mem.indexOfScalar(u8, line, ']')) |end_idx| {
                    const sec_name = std.mem.trim(u8, line[1..end_idx], " \t");
                    if (std.ascii.eqlIgnoreCase(sec_name, "Settings")) {
                        section = .settings;
                    } else if (std.ascii.eqlIgnoreCase(sec_name, "RuneWeights")) {
                        section = .rune_weights;
                    } else if (std.ascii.eqlIgnoreCase(sec_name, "DiabloClone")) {
                        section = .diablo_clone;
                    } else {
                        section = .none;
                    }
                }
                continue;
            }

            const eq_idx = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = std.mem.trim(u8, line[0..eq_idx], " \t");
            const val = std.mem.trim(u8, line[eq_idx + 1 ..], " \t");
            if (key.len == 0) continue;

            switch (section) {
                .none => {},
                .settings => {
                    if (std.ascii.eqlIgnoreCase(key, "Enable")) {
                        if (parseI64(val)) |v| cfg.enabled = (v != 0);
                    } else if (std.ascii.eqlIgnoreCase(key, "TestMode")) {
                        if (parseI64(val)) |v| cfg.test_mode = (v != 0);
                    } else if (std.ascii.eqlIgnoreCase(key, "OnlyAkara")) {
                        if (parseI64(val)) |v| cfg.only_akara = (v != 0);
                    } else if (std.ascii.eqlIgnoreCase(key, "MinRune")) {
                        if (parseI64(val)) |v| cfg.min_rune = clampToU32(v, 1, 33);
                    } else if (std.ascii.eqlIgnoreCase(key, "MaxRune")) {
                        if (parseI64(val)) |v| cfg.max_rune = clampToU32(v, 1, 33);
                    }
                },
                .rune_weights => {
                    if (parseI64(key)) |r_num| {
                        if (r_num >= 1 and r_num <= 33) {
                            if (parseI64(val)) |w_raw| {
                                const idx: usize = @intCast(r_num - 1);
                                cfg.weights[idx] = clampToU32(w_raw, 0, std.math.maxInt(u32));
                            }
                        }
                    }
                },
                .diablo_clone => {
                    if (std.ascii.eqlIgnoreCase(key, "Enable")) {
                        if (parseI64(val)) |v| cfg.dc.enabled = (v != 0);
                    } else if (std.ascii.eqlIgnoreCase(key, "TriggerChance")) {
                        if (parseI64(val)) |v| cfg.dc.trigger_chance = clampToU32(v, 0, 100);
                    } else if (std.ascii.eqlIgnoreCase(key, "RequiredDifficulty")) {
                        if (parseI64(val)) |v| cfg.dc.required_difficulty = @intCast(clampToU32(v, 0, 2));
                    } else if (std.ascii.eqlIgnoreCase(key, "DebugLog")) {
                        if (parseI64(val)) |v| cfg.dc.debug_log = (v != 0);
                    } else if (std.ascii.eqlIgnoreCase(key, "TriggerItemCode")) {
                        if (val.len > 0) {
                            var padded = [_]u8{ ' ', ' ', ' ', ' ' };
                            const copy_len = @min(val.len, 4);
                            @memcpy(padded[0..copy_len], val[0..copy_len]);
                            cfg.dc.trigger_item_code = padded;
                        }
                    }
                },
            }
        }

        cfg.finalize();
        return cfg;
    }

    /// Enforce invariants (bounds, min <= max, saturating weight sum).
    pub fn finalize(self: *Config) void {
        self.min_rune = std.math.clamp(self.min_rune, 1, 33);
        self.max_rune = std.math.clamp(self.max_rune, 1, 33);
        if (self.min_rune > self.max_rune) self.min_rune = self.max_rune;
        if (self.dc.trigger_chance > 100) self.dc.trigger_chance = 100;
        if (self.dc.required_difficulty > 2) self.dc.required_difficulty = 2;

        var sum: u32 = 0;
        var r: u32 = self.min_rune;
        while (r <= self.max_rune) : (r += 1) {
            sum +|= self.weights[r - 1];
        }
        self.total_weight = sum;
    }

    /// Weighted random rune selection within [min_rune, max_rune].
    /// If all weights in range are 0, deterministically falls back to min_rune with its matching code.
    pub fn pickRune(self: *const Config, seed: u32) PickedRune {
        const safe_min = std.math.clamp(self.min_rune, 1, 33);
        const safe_max = std.math.clamp(self.max_rune, safe_min, 33);
        if (self.total_weight == 0) {
            return .{ .rune_id = safe_min, .code = packRuneCode(safe_min) };
        }

        const target = seed % self.total_weight;
        var current: u32 = 0;
        var picked: u32 = safe_min;

        var r = safe_min;
        while (r <= safe_max) : (r += 1) {
            const idx = r - 1;
            current +|= self.weights[idx];
            if (target < current) {
                picked = r;
                break;
            }
        }

        return .{ .rune_id = picked, .code = packRuneCode(picked) };
    }

    /// Format a single canonical config summary string for startup and hot-reload logs.
    pub fn formatSummary(self: *const Config, buf: []u8) []const u8 {
        return std.fmt.bufPrint(
            buf,
            "RuneExchange(Enable={d}, TestMode={d}, OnlyAkara={d}, Range={d}#..{d}#, TotalWeight={d}) | DC(Enable={d}, Code='{s}', Chance={d}%, Diff={d}, DebugLog={d})",
            .{
                @as(u32, if (self.enabled) 1 else 0),
                @as(u32, if (self.test_mode) 1 else 0),
                @as(u32, if (self.only_akara) 1 else 0),
                self.min_rune,
                self.max_rune,
                self.total_weight,
                @as(u32, if (self.dc.enabled) 1 else 0),
                &self.dc.trigger_item_code,
                self.dc.trigger_chance,
                self.dc.required_difficulty,
                @as(u32, if (self.dc.debug_log) 1 else 0),
            },
        ) catch "ConfigSummary(truncated)";
    }
};

fn parseI64(s: []const u8) ?i64 {
    return std.fmt.parseInt(i64, s, 10) catch null;
}

fn clampToU32(val: i64, lo: u32, hi: u32) u32 {
    if (val <= @as(i64, lo)) return lo;
    if (val >= @as(i64, hi)) return hi;
    return @intCast(val);
}

test "parseIniBytes default empty INI computes expected total weight for 18..30" {
    const cfg = Config.parseIniBytes("");
    try std.testing.expect(cfg.enabled);
    try std.testing.expectEqual(@as(u32, 18), cfg.min_rune);
    try std.testing.expectEqual(@as(u32, 30), cfg.max_rune);
    // 1000+800+600+500+400+300+250+200+150+100+70+50+35 = 4455
    try std.testing.expectEqual(@as(u32, 4455), cfg.total_weight);
    try std.testing.expectEqualStrings("r33 ", &cfg.dc.trigger_item_code);
}

test "parseIniBytes safely clamps extreme values without panicking" {
    const ini =
        "\xEF\xBB\xBF" ++
        \\[Settings]
        \\Enable=1
        \\MinRune=-50
        \\MaxRune=999
        \\
        \\[RuneWeights]
        \\1=4294967295
        \\2=4294967295
        \\3=-100
        \\
        \\[DiabloClone]
        \\Enable=1
        \\TriggerItemCode=rin
        \\TriggerChance=999
        \\RequiredDifficulty=-1
        \\DebugLog=0
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expectEqual(@as(u32, 1), cfg.min_rune);
    try std.testing.expectEqual(@as(u32, 33), cfg.max_rune);
    try std.testing.expectEqual(std.math.maxInt(u32), cfg.total_weight);
    try std.testing.expectEqual(@as(u32, 0), cfg.weights[2]);
    try std.testing.expectEqual(@as(u32, 100), cfg.dc.trigger_chance);
    try std.testing.expectEqual(@as(u8, 0), cfg.dc.required_difficulty);
    try std.testing.expect(!cfg.dc.debug_log);
    try std.testing.expectEqualStrings("rin ", &cfg.dc.trigger_item_code);

    // RequiredDifficulty > 255 must clamp to 2 instead of @intCast panicking
    const cfg2 = Config.parseIniBytes("[DiabloClone]\nRequiredDifficulty=300\nTriggerChance=-5\n");
    try std.testing.expectEqual(@as(u8, 2), cfg2.dc.required_difficulty);
    try std.testing.expectEqual(@as(u32, 0), cfg2.dc.trigger_chance);
}

test "pickRune zero-weight fallback matches min_rune instead of hardcoded r18" {
    const ini =
        \\[Settings]
        \\MinRune=22
        \\MaxRune=24
        \\[RuneWeights]
        \\22=0
        \\23=0
        \\24=0
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expectEqual(@as(u32, 0), cfg.total_weight);
    const picked = cfg.pickRune(12345);
    try std.testing.expectEqual(@as(u32, 22), picked.rune_id);
    try std.testing.expectEqual(packRuneCode(22), picked.code);
}

test "pickRune respects exact weight boundaries" {
    const ini =
        \\[Settings]
        \\MinRune=22
        \\MaxRune=24
        \\[RuneWeights]
        \\22=10
        \\23=20
        \\24=5
    ;
    const cfg = Config.parseIniBytes(ini);
    try std.testing.expectEqual(@as(u32, 35), cfg.total_weight);
    try std.testing.expectEqual(@as(u32, 22), cfg.pickRune(0).rune_id);
    try std.testing.expectEqual(@as(u32, 22), cfg.pickRune(9).rune_id);
    try std.testing.expectEqual(@as(u32, 23), cfg.pickRune(10).rune_id);
    try std.testing.expectEqual(@as(u32, 23), cfg.pickRune(29).rune_id);
    try std.testing.expectEqual(@as(u32, 24), cfg.pickRune(30).rune_id);
    try std.testing.expectEqual(@as(u32, 24), cfg.pickRune(34).rune_id);
    try std.testing.expectEqualStrings("El", runeName(1));
    try std.testing.expectEqualStrings("Ist", runeName(24));
    try std.testing.expectEqualStrings("Zod", runeName(33));
    try std.testing.expectEqualStrings("?", runeName(0));
}
