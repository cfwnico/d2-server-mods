const std = @import("std");
const win = std.os.windows;

extern "kernel32" fn GetPrivateProfileIntA(
    lpAppName: [*:0]const u8,
    lpKeyName: [*:0]const u8,
    nDefault: i32,
    lpFileName: [*:0]const u8,
) callconv(.winapi) u32;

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

var g_ini_path: [*:0]const u8 = ".\\baal_waves.ini";
var g_ini_path_resolved: bool = false;
var g_last_write_low: u32 = 0;
var g_last_write_high: u32 = 0;

fn resolveIniPath() [*:0]const u8 {
    if (g_ini_path_resolved) return g_ini_path;

    const paths = [_][*:0]const u8{
        "Z:\\mods\\baal_waves.ini",
        "/mods/baal_waves.ini",
        ".\\bin\\baal_waves.ini",
        "bin\\baal_waves.ini",
        ".\\baal_waves.ini",
        "baal_waves.ini",
    };

    for (paths) |p| {
        const attr = GetFileAttributesA(p);
        if (attr != 0xFFFFFFFF) {
            g_ini_path = p;
            break;
        }
    }

    g_ini_path_resolved = true;
    return g_ini_path;
}

pub const Config = struct {
    enabled: bool = true,
    hell_only: bool = true,
    multiplier: u32 = 3,
    wave_multipliers: [5]u32 = [_]u32{ 0, 0, 0, 0, 0 },
    spawn_spread: i32 = 2,
    chamber_baal_count: u32 = 1,
    chamber_baal_spread: i32 = 3,
    log_verbose: bool = true,

    pub fn load() Config {
        const path = resolveIniPath();
        return loadFromPath(path);
    }

    pub fn loadFromPath(path: [*:0]const u8) Config {
        var cfg = Config{};

        const sec = "BaalWaves";
        cfg.enabled = GetPrivateProfileIntA(sec, "Enabled", 1, path) != 0;
        cfg.hell_only = GetPrivateProfileIntA(sec, "HellOnly", 1, path) != 0;

        const mult = GetPrivateProfileIntA(sec, "Multiplier", 3, path);
        cfg.multiplier = std.math.clamp(mult, 1, 20);

        cfg.wave_multipliers[0] = GetPrivateProfileIntA(sec, "Wave1_Multiplier", 0, path);
        cfg.wave_multipliers[1] = GetPrivateProfileIntA(sec, "Wave2_Multiplier", 0, path);
        cfg.wave_multipliers[2] = GetPrivateProfileIntA(sec, "Wave3_Multiplier", 0, path);
        cfg.wave_multipliers[3] = GetPrivateProfileIntA(sec, "Wave4_Multiplier", 0, path);
        cfg.wave_multipliers[4] = GetPrivateProfileIntA(sec, "Wave5_Multiplier", 0, path);

        for (&cfg.wave_multipliers) |*w| {
            if (w.* > 0) {
                w.* = std.math.clamp(w.*, 1, 20);
            }
        }

        const spread = GetPrivateProfileIntA(sec, "SpawnSpread", 2, path);
        cfg.spawn_spread = @as(i32, @intCast(std.math.clamp(spread, 0, 10)));

        const chamber_count = GetPrivateProfileIntA(sec, "ChamberBaalCount", 1, path);
        cfg.chamber_baal_count = std.math.clamp(chamber_count, 1, 20);

        const chamber_spread = GetPrivateProfileIntA(sec, "ChamberBaalSpread", 3, path);
        cfg.chamber_baal_spread = @as(i32, @intCast(std.math.clamp(chamber_spread, 0, 10)));

        cfg.log_verbose = GetPrivateProfileIntA(sec, "LogVerbose", 1, path) != 0;

        return cfg;
    }

    pub fn reloadIfChanged() ?Config {
        return reloadConfigIfChanged();
    }

    /// Get effective multiplier for given 1-based wave index (1 to 5)
    pub fn getMultiplier(self: *const Config, wave: u32) u32 {
        if (wave >= 1 and wave <= 5) {
            const specific = self.wave_multipliers[wave - 1];
            if (specific > 0) return specific;
        }
        return self.multiplier;
    }
};

pub fn reloadIfChanged() ?Config {
    return reloadConfigIfChanged();
}

fn reloadConfigIfChanged() ?Config {
    const path = resolveIniPath();
    var data: WIN32_FILE_ATTRIBUTE_DATA = undefined;
    if (GetFileAttributesExA(path, 0, &data) == .FALSE) return null;

    if (data.ftLastWriteTime.dwLowDateTime == g_last_write_low and
        data.ftLastWriteTime.dwHighDateTime == g_last_write_high)
    {
        return null;
    }

    g_last_write_low = data.ftLastWriteTime.dwLowDateTime;
    g_last_write_high = data.ftLastWriteTime.dwHighDateTime;
    return Config.loadFromPath(path);
}
