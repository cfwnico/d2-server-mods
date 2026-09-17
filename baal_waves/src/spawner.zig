const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg_mod = @import("config.zig");
const logger = @import("logger.zig");

pub var g_config: cfg_mod.Config = .{};

/// Thread-safe config retrieval with auto-reload detection
pub fn getConfig() cfg_mod.Config {
    logger.lock();
    defer logger.unlock();

    if (cfg_mod.reloadIfChanged()) |new_cfg| {
        g_config = new_cfg;
        logger.logMsg("Hot-reloaded config: Enabled={d}, HellOnly={d}, Multiplier={d}x, Spread={d}\n", .{
            @as(u32, if (g_config.enabled) 1 else 0),
            @as(u32, if (g_config.hell_only) 1 else 0),
            g_config.multiplier,
            g_config.spawn_spread,
        });
    }
    return g_config;
}

/// Wave names for logging and debugging
const WAVE_NAMES = [5][]const u8{
    "Colenzo the Annihilator (Wave 1)",
    "Achmel the Cursed (Wave 2)",
    "Bartuc the Bloody (Wave 3)",
    "Ventar the Unholy (Wave 4)",
    "Lister the Tormentor (Wave 5)",
};

/// 2D Radial offset patterns for up to 20 multiple spawns
/// Designed to place copies symmetrically around center (x, y)
const SPREAD_PATTERNS = [20][2]i32{
    .{ 0, 0 }, // 0: center (original spot)
    .{ 2, 0 }, // 1: East
    .{ -2, 0 }, // 2: West
    .{ 0, 2 }, // 3: South
    .{ 0, -2 }, // 4: North
    .{ 2, 2 }, // 5: South-East
    .{ -2, 2 }, // 6: South-West
    .{ 2, -2 }, // 7: North-East
    .{ -2, -2 }, // 8: North-West
    .{ 4, 0 }, // 9: Outer East
    .{ -4, 0 }, // 10: Outer West
    .{ 0, 4 }, // 11: Outer South
    .{ 0, -4 }, // 12: Outer North
    .{ 3, 2 }, // 13: Mid SE
    .{ -3, 2 }, // 14: Mid SW
    .{ 3, -2 }, // 15: Mid NE
    .{ -3, -2 }, // 16: Mid NW
    .{ 4, 3 }, // 17: Far SE
    .{ -4, 3 }, // 18: Far SW
    .{ 1, 4 }, // 19: Far South
};

/// Core interception callback invoked from Hook_PresetSpawnCall at 0x0054E67E
/// Calling convention: C (__cdecl / callee from naked trampoline)
pub fn onPresetSpawnSuperUnique(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    superUniqueId: u32,
) callconv(.c) ?*d2.UnitAny {
    defer logger.flushLogBuffer();

    if (pGame == 0) return null;

    // Pass through immediately if not a Baal wave SuperUnique (IDs 61..65)
    if (superUniqueId < 61 or superUniqueId > 65) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    const cur_cfg = getConfig();
    const pGameStrc: *const d2.D2GameStrc = @ptrFromInt(pGame);
    const wave_idx = superUniqueId - 60; // 1 to 5
    const wave_name = WAVE_NAMES[wave_idx - 1];

    // Check if plugin is globally enabled
    if (!cur_cfg.enabled) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    // Check difficulty condition (Hell difficulty == 2)
    if (cur_cfg.hell_only and pGameStrc.nDifficulty != 2) {
        if (cur_cfg.log_verbose) {
            logger.logMsg("Game token 0x{X:08}: {s} (ID {d}) spawned on diff {d} (HellOnly is active, normal 1x spawn).\n", .{
                pGameStrc.nToken,
                wave_name,
                superUniqueId,
                pGameStrc.nDifficulty,
            });
        }
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    // Determine effective multiplier for this wave
    const count = cur_cfg.getMultiplier(wave_idx);

    if (count <= 1) {
        if (cur_cfg.log_verbose) {
            logger.logMsg("Game token 0x{X:08}: {s} (ID {d}) multiplier is {d}x (normal single spawn).\n", .{
                pGameStrc.nToken,
                wave_name,
                superUniqueId,
                count,
            });
        }
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    // ========================================================================
    // Multi-Spawn Execution!
    // Spawns 'count' full instances of Boss + Minions with coordinate spread.
    // ========================================================================
    logger.logMsg("========================================================================\n", .{});
    logger.logMsg("Game token 0x{X:08}: >>> BAAL WAVE {d} TRIGGERED: {s} <<<\n", .{
        pGameStrc.nToken,
        wave_idx,
        wave_name,
    });
    logger.logMsg("  Target Origin: ({d}, {d}) | Difficulty: {d} | Multiplier: {d}x | Spread: {d}\n", .{
        x,
        y,
        pGameStrc.nDifficulty,
        count,
        cur_cfg.spawn_spread,
    });

    var first_boss: ?*d2.UnitAny = null;
    var success_count: u32 = 0;

    var i: usize = 0;
    while (i < count) : (i += 1) {
        // Compute coordinate offset for this copy
        const pat_idx = i % SPREAD_PATTERNS.len;
        const base_dx = SPREAD_PATTERNS[pat_idx][0];
        const base_dy = SPREAD_PATTERNS[pat_idx][1];

        // Scale offset by configured spawn_spread (0 = exact stack, 2 = default)
        const cur_x: i32 = if (cur_cfg.spawn_spread == 0) x else x + @divTrunc(base_dx * cur_cfg.spawn_spread, 2);
        const cur_y: i32 = if (cur_cfg.spawn_spread == 0) y else y + @divTrunc(base_dy * cur_cfg.spawn_spread, 2);

        const pBoss = d2.callOrigSpawnSuperUnique(pGame, pRoom, cur_x, cur_y, superUniqueId);

        if (pBoss) |u| {
            success_count += 1;
            if (first_boss == null) first_boss = u;

            if (cur_cfg.log_verbose) {
                logger.logMsg("  [Copy {d}/{d}] Successfully spawned Boss (Unit 0x{X:08}, GUID {d}) at ({d}, {d})\n", .{
                    i + 1,
                    count,
                    @intFromPtr(u),
                    u.dwUnitId,
                    cur_x,
                    cur_y,
                });
            }
        } else {
            logger.logMsg("  [Copy {d}/{d}] WARNING: Spawn returned null at ({d}, {d})!\n", .{
                i + 1,
                count,
                cur_x,
                cur_y,
            });
        }
    }

    logger.logMsg("Game token 0x{X:08}: Wave {d} spawn completed ({d}/{d} bosses spawned successfully).\n", .{
        pGameStrc.nToken,
        wave_idx,
        success_count,
        count,
    });
    logger.logMsg("========================================================================\n", .{});

    return first_boss;
}
