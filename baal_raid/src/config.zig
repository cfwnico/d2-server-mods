const std = @import("std");
const win = std.os.windows;

extern "kernel32" fn GetPrivateProfileIntA(
    lpAppName: [*:0]const u8,
    lpKeyName: [*:0]const u8,
    nDefault: i32,
    lpFileName: [*:0]const u8,
) callconv(.winapi) u32;

extern "kernel32" fn GetPrivateProfileStringA(
    lpAppName: [*:0]const u8,
    lpKeyName: [*:0]const u8,
    lpDefault: [*:0]const u8,
    lpReturnedString: [*]u8,
    nSize: u32,
    lpFileName: [*:0]const u8,
) callconv(.winapi) u32;

extern "kernel32" fn GetFileAttributesA(lpFileName: [*:0]const u8) callconv(.winapi) u32;

var g_ini_path: [*:0]const u8 = ".\\baal_raid.ini";
var g_ini_path_resolved: bool = false;

fn resolveIniPath() [*:0]const u8 {
    if (g_ini_path_resolved) return g_ini_path;

    const paths = [_][*:0]const u8{
        "Z:\\mods-abyss\\baal_raid.ini",
        "Z:\\mods\\baal_raid.ini",
        "/mods-abyss/baal_raid.ini",
        "/mods/baal_raid.ini",
        ".\\mods-abyss\\baal_raid.ini",
        ".\\mods\\baal_raid.ini",
        ".\\bin\\baal_raid.ini",
        "bin\\baal_raid.ini",
        ".\\baal_raid.ini",
        "baal_raid.ini",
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

pub const WaveConfig = struct {
    multiplier: u32 = 1,
    spread: i32 = 2,
};

pub const RewardConfig = struct {
    drop_reward: bool = true,
    reward_code: [4]u8 = "r33 ".*,
    reward_count: u32 = 1,
    reward_quality: u32 = 7, // Unique
    reward_ilvl: u32 = 99,
    extra_reward_code: [4]u8 = "std ".*,
    extra_reward_count: u32 = 1,
};

pub const PortalRecipeConfig = struct {
    input1_code: [4]u8 = "std ".*,
    input1_count: u32 = 1,
    input2_code: [4]u8 = "    ".*,
    input2_count: u32 = 0,
    consume_inputs: bool = true,
    portal_dest_level: u32 = 131, // Throne of Destruction
};

pub const Config = struct {
    enabled: bool = true,
    hell_only: bool = true,
    single_player_only: bool = true,
    town_harrogath_only: bool = true,
    one_attempt_per_game: bool = true,
    auto_exit_seconds: u32 = 100,
    log_verbose: bool = true,

    recipe: PortalRecipeConfig = .{},
    waves: [5]WaveConfig = [_]WaveConfig{.{ .multiplier = 1, .spread = 2 }} ** 5,
    super_baal_multiplier: u32 = 1,
    super_baal_spread: i32 = 3,
    rewards: RewardConfig = .{},

    pub fn load() Config {
        const path = resolveIniPath();
        return loadFromPath(path);
    }

    fn readCode(sec: [*:0]const u8, key: [*:0]const u8, def: []const u8, path: [*:0]const u8) [4]u8 {
        var buf: [32]u8 = undefined;
        var def_buf: [32:0]u8 = undefined;
        @memcpy(def_buf[0..def.len], def);
        def_buf[def.len] = 0;

        const len = GetPrivateProfileStringA(sec, key, &def_buf, &buf, buf.len, path);
        var code: [4]u8 = "    ".*;
        const clean_len = @min(len, 4);
        var i: usize = 0;
        while (i < clean_len) : (i += 1) {
            code[i] = buf[i];
        }
        return code;
    }

    pub fn loadFromPath(path: [*:0]const u8) Config {
        var cfg = Config{};

        // [General]
        cfg.enabled = GetPrivateProfileIntA("General", "Enabled", 1, path) != 0;
        cfg.hell_only = GetPrivateProfileIntA("General", "HellOnly", 1, path) != 0;
        cfg.single_player_only = GetPrivateProfileIntA("General", "SinglePlayerOnly", 1, path) != 0;
        cfg.town_harrogath_only = GetPrivateProfileIntA("General", "TownHarrogathOnly", 1, path) != 0;
        cfg.one_attempt_per_game = GetPrivateProfileIntA("General", "OneAttemptPerGame", 1, path) != 0;
        const exit_sec = GetPrivateProfileIntA("General", "AutoExitSeconds", 100, path);
        cfg.auto_exit_seconds = std.math.clamp(exit_sec, 10, 600);
        cfg.log_verbose = GetPrivateProfileIntA("General", "LogVerbose", 1, path) != 0;

        // [PortalRecipe]
        cfg.recipe.input1_code = readCode("PortalRecipe", "Input1", "std ", path);
        cfg.recipe.input1_count = GetPrivateProfileIntA("PortalRecipe", "Input1_Count", 1, path);
        cfg.recipe.input2_code = readCode("PortalRecipe", "Input2", "    ", path);
        cfg.recipe.input2_count = GetPrivateProfileIntA("PortalRecipe", "Input2_Count", 0, path);
        cfg.recipe.consume_inputs = GetPrivateProfileIntA("PortalRecipe", "ConsumeInputs", 1, path) != 0;
        cfg.recipe.portal_dest_level = GetPrivateProfileIntA("PortalRecipe", "PortalDestLevel", 131, path);

        // [Wave1] .. [Wave5]
        const wave_secs = [_][*:0]const u8{ "Wave1", "Wave2", "Wave3", "Wave4", "Wave5" };
        inline for (0..5) |i| {
            const w_mult = GetPrivateProfileIntA(wave_secs[i], "Multiplier", 1, path);
            cfg.waves[i].multiplier = std.math.clamp(w_mult, 1, 20);
            const w_spr = GetPrivateProfileIntA(wave_secs[i], "Spread", 2, path);
            cfg.waves[i].spread = @as(i32, @intCast(std.math.clamp(w_spr, 0, 10)));
        }

        // [SuperBaal]
        const baal_mult = GetPrivateProfileIntA("SuperBaal", "Multiplier", 1, path);
        cfg.super_baal_multiplier = std.math.clamp(baal_mult, 1, 10);
        const baal_spr = GetPrivateProfileIntA("SuperBaal", "Spread", 3, path);
        cfg.super_baal_spread = @as(i32, @intCast(std.math.clamp(baal_spr, 0, 10)));

        // [Rewards]
        cfg.rewards.drop_reward = GetPrivateProfileIntA("Rewards", "DropRewardItem", 1, path) != 0;
        cfg.rewards.reward_code = readCode("Rewards", "RewardCode", "r33 ", path);
        cfg.rewards.reward_count = std.math.clamp(GetPrivateProfileIntA("Rewards", "RewardCount", 1, path), 1, 10);
        cfg.rewards.reward_quality = GetPrivateProfileIntA("Rewards", "RewardQuality", 7, path); // 7 = Unique
        cfg.rewards.reward_ilvl = GetPrivateProfileIntA("Rewards", "RewardIlvl", 99, path);
        cfg.rewards.extra_reward_code = readCode("Rewards", "ExtraRewardCode", "std ", path);
        cfg.rewards.extra_reward_count = std.math.clamp(GetPrivateProfileIntA("Rewards", "ExtraRewardCount", 1, path), 0, 10);

        return cfg;
    }
};
