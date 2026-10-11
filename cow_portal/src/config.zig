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

var g_ini_path: [*:0]const u8 = ".\\cow_portal.ini";
var g_ini_path_resolved: bool = false;
var g_last_write_low: u32 = 0;
var g_last_write_high: u32 = 0;

fn resolveIniPath() [*:0]const u8 {
    if (g_ini_path_resolved) return g_ini_path;

    const paths = [_][*:0]const u8{
        "Z:\\mods\\cow_portal.ini",
        "/mods/cow_portal.ini",
        ".\\bin\\cow_portal.ini",
        "bin\\cow_portal.ini",
        ".\\cow_portal.ini",
        "cow_portal.ini",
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
    allow_after_cow_king_kill: bool = true,
    prevent_cow_king_flag: bool = true,
    clear_existing_flag: bool = true,
    difficulty_mode: u32 = 0, // 0 = all difficulties (Normal, NM, Hell), 1 = Hell only
    log_verbose: bool = true,

    pub fn load() Config {
        const path = resolveIniPath();
        return loadFromPath(path);
    }

    pub fn loadFromPath(path: [*:0]const u8) Config {
        var cfg = Config{};

        const sec = "CowPortal";
        cfg.enabled = GetPrivateProfileIntA(sec, "Enabled", 1, path) != 0;
        cfg.allow_after_cow_king_kill = GetPrivateProfileIntA(sec, "AllowAfterCowKingKill", 1, path) != 0;
        cfg.prevent_cow_king_flag = GetPrivateProfileIntA(sec, "PreventCowKingFlag", 1, path) != 0;
        cfg.clear_existing_flag = GetPrivateProfileIntA(sec, "ClearExistingFlag", 1, path) != 0;
        cfg.difficulty_mode = GetPrivateProfileIntA(sec, "DifficultyMode", 0, path);
        cfg.log_verbose = GetPrivateProfileIntA(sec, "LogVerbose", 1, path) != 0;

        return cfg;
    }

    pub fn reloadIfChanged() ?Config {
        return reloadConfigIfChanged();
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
