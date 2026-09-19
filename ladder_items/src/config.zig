const std = @import("std");
const win = std.os.windows;

extern "kernel32" fn GetPrivateProfileIntA(
    lpAppName: [*:0]const u8,
    lpKeyName: [*:0]const u8,
    nDefault: i32,
    lpFileName: [*:0]const u8,
) callconv(.winapi) u32;

pub const Config = struct {
    enabled: bool = true,
    enable_runewords: bool = true,
    enable_cube_recipes: bool = true,
    enable_unique_items: bool = true,
    debug_log: bool = true,

    pub fn load() Config {
        var cfg = Config{};

        const ini_paths = [_][*:0]const u8{
            "Z:\\mods\\ladder_items.ini",
            "/mods/ladder_items.ini",
            ".\\bin\\ladder_items.ini",
            "bin\\ladder_items.ini",
            "ladder_items.ini",
            ".\\ladder_items.ini",
            ".\\mods\\ladder_items.ini",
        };

        var found_path: ?[*:0]const u8 = null;
        for (ini_paths) |p| {
            const val = GetPrivateProfileIntA("Settings", "Enable", -1, p);
            if (val != 0xFFFFFFFF and val != 4294967295) {
                found_path = p;
                break;
            }
        }

        const ini = found_path orelse "ladder_items.ini";

        cfg.enabled = GetPrivateProfileIntA("Settings", "Enable", 1, ini) != 0;
        cfg.enable_runewords = GetPrivateProfileIntA("Settings", "EnableRunewords", 1, ini) != 0;
        cfg.enable_cube_recipes = GetPrivateProfileIntA("Settings", "EnableCubeRecipes", 1, ini) != 0;
        cfg.enable_unique_items = GetPrivateProfileIntA("Settings", "EnableUniqueItems", 1, ini) != 0;
        cfg.debug_log = GetPrivateProfileIntA("Settings", "DebugLog", 1, ini) != 0;

        return cfg;
    }
};
