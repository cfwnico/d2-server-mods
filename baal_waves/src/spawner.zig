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
        logger.logMsg("Hot-reloaded config: Enabled={d}, HellOnly={d}, Fallback={d}x, AutoExit={d}s\n", .{
            @as(u32, if (g_config.general.enabled) 1 else 0),
            @as(u32, if (g_config.general.hell_only) 1 else 0),
            g_config.general.fallback_multiplier,
            g_config.general.auto_exit_seconds,
        });
    }
    return g_config;
}

/// Wave names for logging and fallback debugging
const WAVE_NAMES = [5][]const u8{
    "Colenzo the Annihilator (Wave 1)",
    "Achmel the Cursed (Wave 2)",
    "Bartuc the Bloody (Wave 3)",
    "Ventar the Unholy (Wave 4)",
    "Lister the Tormentor (Wave 5)",
};

/// 2D Radial offset patterns for up to 20 multiple spawns
const SPREAD_PATTERNS = [20][2]i32{
    .{ 0, 0 },  // 0: center
    .{ 2, 0 },  // 1: East
    .{ -2, 0 }, // 2: West
    .{ 0, 2 },  // 3: South
    .{ 0, -2 }, // 4: North
    .{ 2, 2 },  // 5: South-East
    .{ -2, 2 }, // 6: South-West
    .{ 2, -2 }, // 7: North-East
    .{ -2, -2 }, // 8: North-West
    .{ 4, 0 },  // 9: Outer East
    .{ -4, 0 }, // 10: Outer West
    .{ 0, 4 },  // 11: Outer South
    .{ 0, -4 }, // 12: Outer North
    .{ 3, 2 },  // 13: Mid SE
    .{ -3, 2 }, // 14: Mid SW
    .{ 3, -2 }, // 15: Mid NE
    .{ -3, -2 }, // 16: Mid NW
    .{ 4, 3 },  // 17: Far SE
    .{ -4, 3 }, // 18: Far SW
    .{ 1, 4 },  // 19: Far South
};

pub const RaidState = struct {
    used: bool = false,
    token: u32 = 0,
    is_raid: bool = false,
    ticket_checked: bool = false,

    current_wave_idx: u32 = 0, // 1..5
    wave_boss_guid: u32 = 0,
    wave_boss_killed: bool = false,
    throne_room: usize = 0,
    throne_x: i32 = 0,
    throne_y: i32 = 0,

    super_baal_spawned: bool = false,
    super_baal_guid: u32 = 0,
    raid_cleared: bool = false,

    countdown_active: bool = false,
    countdown_frames: u32 = 0,
    last_announced_sec: u32 = 0,
    auto_exit_triggered: bool = false,
};

const MAX_GAMES = 64;
var g_states: [MAX_GAMES]RaidState = .{RaidState{}} ** MAX_GAMES;

pub fn getState(token: u32) *RaidState {
    for (&g_states) |*s| {
        if (s.used and s.token == token) return s;
    }
    for (&g_states) |*s| {
        if (!s.used) {
            s.* = RaidState{ .used = true, .token = token };
            return s;
        }
    }
    g_states[0] = RaidState{ .used = true, .token = token };
    return &g_states[0];
}

pub fn findState(token: u32) ?*RaidState {
    for (&g_states) |*s| {
        if (s.used and s.token == token) return s;
    }
    return null;
}

/// Scans player inventory in Throne of Destruction (Level 131) for the ticket item.
/// If found and consume is enabled, safely removes 1 ticket unit from main inventory (item_location == 0).
fn findAndConsumeTicket(pGame: *d2.D2GameStrc, ticket_cfg: cfg_mod.TicketConfig) bool {
    if (!ticket_cfg.enabled) return true;

    const target_code = ticket_cfg.getCodeU32();
    const game_addr = @intFromPtr(pGame);
    if (game_addr <= 0x10000) return false;

    const first_client_ptr: *align(1) const usize = @ptrFromInt(game_addr + 0x88);
    var curr = first_client_ptr.*;
    var safety: usize = 0;

    while (curr > 0x10000 and safety < 64) : (safety += 1) {
        const player_ptr: *align(1) const usize = @ptrFromInt(curr + 0x174);
        const pPlayerAddr = player_ptr.*;
        if (pPlayerAddr > 0x10000) {
            const pPlayer: *d2.UnitAny = @ptrFromInt(pPlayerAddr);
            const lvl = d2.getUnitLevelNo(pPlayer);
            if (lvl == d2.LEVEL_THRONE_OF_DESTRUCTION) {
                if (pPlayer.pInventory) |inv| {
                    var item_curr = inv.pFirstItem;
                    var item_safety: usize = 0;
                    while (item_curr) |item| : (item_safety += 1) {
                        if (item_safety > 512) break;
                        if (item.dwType == 4 and item.pUnitData != null) {
                            const idata: *d2.ItemData = @ptrCast(@alignCast(item.pUnitData.?));
                            // Only check main backpack inventory (location == 0)
                            if (idata.item_location == 0) {
                                const code = d2.getItemCode(item.dwTxtFileNo);
                                if (code == target_code) {
                                    logger.logMsg("Game 0x{X:08}: Ticket '{s}' (code 0x{X:08}) found on Player GUID {d} in Throne room!\n", .{
                                        pGame.nToken,
                                        ticket_cfg.item_name,
                                        code,
                                        pPlayer.dwUnitId,
                                    });
                                    if (ticket_cfg.consume) {
                                        d2.removePlayerItem(@ptrCast(pGame), pPlayer, item);
                                        logger.logMsg("Game 0x{X:08}: Consumed 1 ticket from Player GUID {d}.\n", .{
                                            pGame.nToken,
                                            pPlayer.dwUnitId,
                                        });
                                    }
                                    return true;
                                }
                            }
                        }
                        if (item.pUnitData) |data| {
                            const idata: *d2.ItemData = @ptrCast(@alignCast(data));
                            item_curr = idata.pNextItem;
                        } else {
                            break;
                        }
                    }
                }
            }
        }
        const next_client_ptr: *align(1) const usize = @ptrFromInt(curr + 0x4A8);
        curr = next_client_ptr.*;
    }

    return false;
}

/// Core interception callback invoked from Hook_PresetSpawnCall at 0x0054E67E
/// Intercepts Baal SuperUnique waves 1..5 (SuperUnique IDs 61..65)
pub fn onPresetSpawnSuperUnique(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    superUniqueId: u32,
) callconv(.c) ?*d2.UnitAny {
    defer logger.flushLogBuffer();

    if (pGame == 0) return null;

    if (superUniqueId < 61 or superUniqueId > 65) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    const cur_cfg = getConfig();
    const pGameStrc: *d2.D2GameStrc = @ptrFromInt(pGame);
    const wave_idx = superUniqueId - 60; // 1 to 5
    const wave_name = WAVE_NAMES[wave_idx - 1];

    if (!cur_cfg.general.enabled) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    if (cur_cfg.general.hell_only and pGameStrc.nDifficulty != 2) {
        if (cur_cfg.general.log_verbose) {
            logger.logMsg("Game token 0x{X:08}: {s} spawned on diff {d} (HellOnly active, normal spawn).\n", .{
                pGameStrc.nToken,
                wave_name,
                pGameStrc.nDifficulty,
            });
        }
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    const state = getState(pGameStrc.nToken);
    state.current_wave_idx = wave_idx;
    state.wave_boss_killed = false;
    state.wave_boss_guid = 0;
    state.throne_room = pRoom;
    state.throne_x = x;
    state.throne_y = y;

    // Check Ticket on Wave 1
    if (wave_idx == 1 and !state.ticket_checked) {
        state.ticket_checked = true;
        if (findAndConsumeTicket(pGameStrc, cur_cfg.ticket)) {
            state.is_raid = true;
            d2.broadcastGameMessage(pGameStrc, cur_cfg.messages.raid_activated, 0x04);
            logger.logMsg("Game 0x{X:08}: Ticket verified! Abyss Raid Mode ACTIVATED.\n", .{pGameStrc.nToken});
        } else {
            state.is_raid = false;
            d2.broadcastGameMessage(pGameStrc, cur_cfg.messages.fallback_mode, 0x02);
            logger.logMsg("Game 0x{X:08}: No ticket found. Fallback mode active ({d}x spawn).\n", .{
                pGameStrc.nToken,
                cur_cfg.general.fallback_multiplier,
            });
        }
    }

    // ========================================================================
    // Branch A: Abyss Raid Mode (Custom Boss Wave Replacement)
    // ========================================================================
    if (state.is_raid and wave_idx >= 1 and wave_idx <= cur_cfg.waves.len) {
        const wave_cfg = cur_cfg.waves[wave_idx - 1];
        d2.broadcastGameMessage(pGameStrc, wave_cfg.name, 0x01);

        logger.logMsg("Game 0x{X:08}: Spawning Abyss Wave {d}: {s}\n", .{
            pGameStrc.nToken,
            wave_idx,
            wave_cfg.name,
        });
        s_suppress_log_count = 0;

        var first_mon: ?*d2.UnitAny = null;
        var global_mon_idx: usize = 0;

        for (wave_cfg.monsters) |m_cfg| {
            var count_idx: usize = 0;
            while (count_idx < m_cfg.count) : (count_idx += 1) {
                const pat_idx = global_mon_idx % SPREAD_PATTERNS.len;
                global_mon_idx += 1;

                const spread_val = if (m_cfg.spread > 0) m_cfg.spread else cur_cfg.general.spawn_spread;
                const cur_x: i32 = if (count_idx == 0 and m_cfg.spread == 0) x else x + @divTrunc(SPREAD_PATTERNS[pat_idx][0] * spread_val, 2);
                const cur_y: i32 = if (count_idx == 0 and m_cfg.spread == 0) y else y + @divTrunc(SPREAD_PATTERNS[pat_idx][1] * spread_val, 2);

                var pMon: ?*d2.UnitAny = null;
                if (m_cfg.is_super_unique and m_cfg.super_unique_id > 0) {
                    if (m_cfg.class_id > 0) {
                        // Solo superunique spawn without automatic engine minion pack!
                        pMon = d2.callOrigSpawnPresetMonster(pGame, pRoom, cur_x, cur_y, m_cfg.class_id, 1);
                        if (pMon) |mon| {
                            if (mon.pUnitData) |ud| {
                                const pMData: *align(1) d2.MonsterData = @ptrCast(@alignCast(ud));
                                pMData.type_flags |= 0x02 | 0x08;
                                pMData.wUniqueNo = @intCast(m_cfg.super_unique_id);
                            }
                        }
                    } else {
                        pMon = d2.callOrigSpawnSuperUnique(pGame, pRoom, cur_x, cur_y, m_cfg.super_unique_id);
                    }
                } else {
                    pMon = d2.callOrigSpawnPresetMonster(pGame, pRoom, cur_x, cur_y, m_cfg.class_id, 1);
                }

                if (pMon) |mon| {
                    if (first_mon == null) first_mon = mon;

                    if (m_cfg.is_boss and state.wave_boss_guid == 0) {
                        state.wave_boss_guid = mon.dwUnitId;
                    } else if (state.wave_boss_guid == 0 and first_mon != null) {
                        state.wave_boss_guid = mon.dwUnitId;
                    }

                    const aura_skill = if (m_cfg.aura) |a| a.skill_id else 0;
                    const aura_lvl = if (m_cfg.aura) |a| a.level else 0;
                    d2.applyMonsterCustomization(mon, m_cfg.hp_mult, m_cfg.dmg_mult, aura_skill, aura_lvl, m_cfg.enchants);
                }
            }
        }

        logger.logMsg("Game 0x{X:08}: Wave {d} spawned. Boss GUID is {d}.\n", .{
            pGameStrc.nToken,
            wave_idx,
            state.wave_boss_guid,
        });

        return first_mon;
    }

    // ========================================================================
    // Branch B: Fallback Standard Baal Waves (Multi-spawn original bosses)
    // ========================================================================
    const count = cur_cfg.general.fallback_multiplier;
    if (count <= 1) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    var first_boss: ?*d2.UnitAny = null;
    var success_count: u32 = 0;

    var i: usize = 0;
    while (i < count) : (i += 1) {
        const pat_idx = i % SPREAD_PATTERNS.len;
        const base_dx = SPREAD_PATTERNS[pat_idx][0];
        const base_dy = SPREAD_PATTERNS[pat_idx][1];

        const cur_x: i32 = if (cur_cfg.general.spawn_spread == 0) x else x + @divTrunc(base_dx * cur_cfg.general.spawn_spread, 2);
        const cur_y: i32 = if (cur_cfg.general.spawn_spread == 0) y else y + @divTrunc(base_dy * cur_cfg.general.spawn_spread, 2);

        const pBoss = d2.callOrigSpawnSuperUnique(pGame, pRoom, cur_x, cur_y, superUniqueId);
        if (pBoss) |u| {
            success_count += 1;
            if (first_boss == null) first_boss = u;
        }
    }

    logger.logMsg("Game 0x{X:08}: Fallback Wave {d} ({s}) spawned {d}/{d} bosses.\n", .{
        pGameStrc.nToken,
        wave_idx,
        wave_name,
        success_count,
        count,
    });

    return first_boss;
}

/// Core interception callback invoked from Hook_PresetMonsterSpawnCall at 0x0054E761
/// Handles Worldstone Chamber Baal (ClassId 544, Level 132)
pub fn onPresetSpawnMonster(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    classId: u32,
    mode: u32,
) callconv(.c) ?*d2.UnitAny {
    defer logger.flushLogBuffer();

    if (pGame == 0) return null;

    if (classId != d2.BAALCRAB_CLASS_ID) {
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    const level_no = d2.getRoomLevelNo(pRoom);
    if (level_no != d2.LEVEL_WORLDSTONE_CHAMBER) {
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    const cur_cfg = getConfig();
    const pGameStrc: *d2.D2GameStrc = @ptrFromInt(pGame);

    if (!cur_cfg.general.enabled) {
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    if (cur_cfg.general.hell_only and pGameStrc.nDifficulty != 2) {
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    const state = getState(pGameStrc.nToken);
    if (state.is_raid) {
        const pBaal = d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, cur_cfg.final_boss.class_id, mode);
        if (pBaal) |b| {
            state.super_baal_guid = b.dwUnitId;
            const fb_aura_skill = if (cur_cfg.final_boss.aura) |a| a.skill_id else 0;
            const fb_aura_lvl = if (cur_cfg.final_boss.aura) |a| a.level else 0;
            d2.applyMonsterCustomization(
                b,
                cur_cfg.final_boss.hp_mult,
                cur_cfg.final_boss.dmg_mult,
                fb_aura_skill,
                fb_aura_lvl,
                cur_cfg.final_boss.enchants,
            );
            d2.broadcastGameMessage(pGameStrc, cur_cfg.messages.super_baal_spawn, 0x01);
            logger.logMsg("Game 0x{X:08}: Spawned Super Baal in Chamber (GUID {d}, hp_mult={d:.2}, dmg_mult={d:.2}).\n", .{
                pGameStrc.nToken,
                b.dwUnitId,
                cur_cfg.final_boss.hp_mult,
                cur_cfg.final_boss.dmg_mult,
            });
            return b;
        }
        return null;
    }

    const count = cur_cfg.general.chamber_baal_count;
    if (count <= 1) {
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    var first_baal: ?*d2.UnitAny = null;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const pat_idx = i % SPREAD_PATTERNS.len;
        const base_dx = SPREAD_PATTERNS[pat_idx][0];
        const base_dy = SPREAD_PATTERNS[pat_idx][1];

        const cur_x: i32 = if (cur_cfg.general.chamber_baal_spread == 0) x else x + @divTrunc(base_dx * cur_cfg.general.chamber_baal_spread, 2);
        const cur_y: i32 = if (cur_cfg.general.chamber_baal_spread == 0) y else y + @divTrunc(base_dy * cur_cfg.general.chamber_baal_spread, 2);

        const pBaal = d2.callOrigSpawnPresetMonster(pGame, pRoom, cur_x, cur_y, classId, mode);
        if (pBaal) |u| {
            if (first_baal == null) first_baal = u;
        }
    }

    return first_baal;
}

var s_suppress_log_count: u32 = 0;

fn logSuppressedMinion(token: u32, owner_class: u32, minion_class: u32) void {
    if (s_suppress_log_count < 30) {
        s_suppress_log_count += 1;
        logger.logMsg("Game 0x{X:08}: Suppressed minion spawn in raid (owner_class={d}, minion_class={d}, count={d})\n", .{
            token,
            owner_class,
            minion_class,
            s_suppress_log_count,
        });
    }
}

/// Detour check for D2GAME_SpawnMonster (0x005B23C0).
/// Returns 1 to suppress the spawn (returns NULL to caller), or 0 to allow normal spawning.
/// Specifically disables minion summons for Super Diablo and Super Mephisto inside the raid dungeon,
/// while explicitly allowing Blood Raven's minion summoning and all player summons.
pub fn onCheckSpawnMonster(pGameAddr: usize, pOwnerAddr: usize, nClassId: u32) callconv(.c) u32 {
    if (pGameAddr <= 0x10000) return 0;
    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const state = findState(pGame.nToken) orelse return 0;

    // Only apply suppression during active Abyss Raid mode
    if (!state.is_raid) return 0;

    // 1. Uber minion class IDs (711 demonhole, 712 Pit Lord, 725..733 skeletons)
    // are NEVER allowed to spawn anywhere in the raid dungeon, under ANY circumstances!
    if (nClassId == 711 or nClassId == 712 or (nClassId >= 725 and nClassId <= 733)) {
        logSuppressedMinion(pGame.nToken, 0, nClassId);
        return 1; // Suppress!
    }

    // 2. Unit-based checks
    if (pOwnerAddr > 0x10000) {
        const pOwner: *d2.UnitAny = @ptrFromInt(pOwnerAddr);

        // Player summons (skeletons, golems, valkyries, shadows, ravens, wolves, bears, etc.) must NEVER be blocked
        if (pOwner.dwType == 0) return 0;

        // Blood Raven (class ID 267) summoning must explicitly NOT be blocked
        if (pOwner.dwTxtFileNo == 267) return 0;

        // Baal (544/543/709) clone / tentacles must NOT be blocked
        if (pOwner.dwTxtFileNo == 544 or pOwner.dwTxtFileNo == 543 or pOwner.dwTxtFileNo == 709) return 0;

        // Check if owner is Super Diablo (705/333) or Super Mephisto (704) or minion spawner (710/711)
        if (pOwner.dwTxtFileNo == 705 or pOwner.dwTxtFileNo == 704 or pOwner.dwTxtFileNo == 333 or pOwner.dwTxtFileNo == 710 or pOwner.dwTxtFileNo == 711) {
            const lvl = d2.getUnitLevelNo(pOwner);
            // Strictly check raid dungeon levels: Throne of Destruction (131) and Worldstone Chamber (132)
            // (lvl == 0 is also checked in case dynamic path room is transiently unlinked)
            if (lvl == d2.LEVEL_THRONE_OF_DESTRUCTION or lvl == d2.LEVEL_WORLDSTONE_CHAMBER or lvl == 0) {
                logSuppressedMinion(pGame.nToken, pOwner.dwTxtFileNo, nClassId);
                return 1; // Suppress!
            }
        }
    }

    return 0; // Allow
}

/// Detour check for Game.exe Diablo AI call at 0x005E924A.
/// Returns 1 to bypass d2gs.dll Uber AI minion spawner (calls original Game.exe boss AI at 0x005E8810).
/// Returns 0 to allow d2gs.dll Uber AI minion spawner (for normal Uber Tristram in level 136).
pub fn onCheckDiabloAi(pGameAddr: usize, pMonsterAddr: usize) callconv(.c) u32 {
    if (pGameAddr <= 0x10000 or pMonsterAddr <= 0x10000) return 0;
    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const pMonster: *d2.UnitAny = @ptrFromInt(pMonsterAddr);

    const state = findState(pGame.nToken) orelse return 0;
    if (!state.is_raid) return 0;

    // Check if monster is Super Diablo (705) or Diablo Clone (333)
    if (pMonster.dwTxtFileNo == 705 or pMonster.dwTxtFileNo == 333) {
        const lvl = d2.getUnitLevelNo(pMonster);
        if (lvl == d2.LEVEL_THRONE_OF_DESTRUCTION or lvl == d2.LEVEL_WORLDSTONE_CHAMBER or lvl == 0) {
            logSuppressedMinion(pGame.nToken, pMonster.dwTxtFileNo, 711);
            return 1; // Suppress d2gs Uber AI, use standard Game.exe boss AI!
        }
    }

    return 0; // Allow
}

/// Detour check for Game.exe Mephisto minion spawner hook at 0x005FD200.
/// Returns 1 to suppress d2gs.dll skeleton spawner (executes ret $4 immediately).
/// Returns 0 to allow d2gs.dll skeleton spawner (for normal Uber Tristram in level 136).
pub fn onCheckMephistoAi(pGameAddr: usize, pMonsterAddr: usize) callconv(.c) u32 {
    if (pGameAddr <= 0x10000 or pMonsterAddr <= 0x10000) return 0;
    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const pMonster: *d2.UnitAny = @ptrFromInt(pMonsterAddr);

    const state = findState(pGame.nToken) orelse return 0;
    if (!state.is_raid) return 0;

    // Check if monster is Super Mephisto (704)
    if (pMonster.dwTxtFileNo == 704) {
        const lvl = d2.getUnitLevelNo(pMonster);
        if (lvl == d2.LEVEL_THRONE_OF_DESTRUCTION or lvl == d2.LEVEL_WORLDSTONE_CHAMBER or lvl == 0) {
            logSuppressedMinion(pGame.nToken, pMonster.dwTxtFileNo, 725);
            return 1; // Suppress d2gs Uber AI!
        }
    }

    return 0; // Allow
}

threadlocal var g_max_item_guid_before_kill: u32 = 0;

/// Pre-kill detour: record the current maximum item GUID before SERVER_KillMonster drops items
pub fn preKillMonster(pGameAddr: usize, pVictimAddr: usize) callconv(.c) void {
    if (pGameAddr == 0 or pVictimAddr == 0) return;
    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const pVictim: *d2.UnitAny = @ptrFromInt(pVictimAddr);

    const cur_cfg = getConfig();
    if (!cur_cfg.general.enabled) return;

    const state = findState(pGame.nToken);
    const is_raid = (state != null and state.?.is_raid);
    const lvl = d2.getUnitLevelNo(pVictim);
    const in_dungeon = (lvl == d2.LEVEL_THRONE_OF_DESTRUCTION or lvl == d2.LEVEL_WORLDSTONE_CHAMBER);

    if (is_raid and in_dungeon) {
        g_max_item_guid_before_kill = d2.getMaxItemGuid(pGame);
    } else {
        g_max_item_guid_before_kill = 0;
    }
}

/// Post-kill detour: scan ground items dropped by this monster.
/// If Annihilus, Hellfire Torch, or Gheed's Fortune dropped, DO NOT DOWNGRADE!
/// Instead, remove the charm and re-roll a new Elite Unique to guarantee drop quantity!
pub fn postKillMonster(pGameAddr: usize, pVictimAddr: usize) callconv(.c) void {
    if (pGameAddr == 0 or pVictimAddr == 0) return;
    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const pVictim: *d2.UnitAny = @ptrFromInt(pVictimAddr);

    const cur_cfg = getConfig();
    if (!cur_cfg.general.enabled) return;

    const state = findState(pGame.nToken);
    const is_raid = (state != null and state.?.is_raid);
    const lvl = d2.getUnitLevelNo(pVictim);
    const in_dungeon = (lvl == d2.LEVEL_THRONE_OF_DESTRUCTION or lvl == d2.LEVEL_WORLDSTONE_CHAMBER);

    if (is_raid and in_dungeon) {
        scanAndReplaceProhibitedCharms(pGame, pVictim);
    }
}

fn scanAndReplaceProhibitedCharms(pGame: *d2.D2GameStrc, pVictim: *d2.UnitAny) void {
    d2.initCharmClassIds();

    const game_addr = @intFromPtr(pGame);
    if (game_addr <= 0x10000) return;
    const table_ptr: [*]const ?*d2.UnitAny = @ptrFromInt(game_addr + d2.OFFSET_GAME_ITEM_TABLE);

    var to_replace: [16]*d2.UnitAny = undefined;
    var replace_count: usize = 0;

    var bucket: usize = 0;
    while (bucket < d2.NUM_ITEM_HASH_BUCKETS) : (bucket += 1) {
        var curr = table_ptr[bucket];
        while (curr) |item| {
            const next = item.pListNext;
            defer curr = next;

            // Only inspect items created during the kill that just completed
            if (g_max_item_guid_before_kill > 0 and item.dwUnitId <= g_max_item_guid_before_kill) continue;
            if (item.dwType != 4) continue; // Item
            if (item.dwMode != 3) continue; // Ground item

            const ud = item.pUnitData orelse continue;
            const idata: *align(1) d2.ItemData = @ptrCast(@alignCast(ud));
            if (idata.dwQuality != 7) continue; // Unique

            const is_cm1 = (idata.dwFileIndex == d2.FILE_INDEX_ANNIHILUS or (d2.g_class_cm1 >= 0 and item.dwTxtFileNo == @as(u32, @bitCast(d2.g_class_cm1))));
            const is_cm2 = (idata.dwFileIndex == d2.FILE_INDEX_TORCH or (d2.g_class_cm2 >= 0 and item.dwTxtFileNo == @as(u32, @bitCast(d2.g_class_cm2))));
            const is_cm3 = (idata.dwFileIndex == d2.FILE_INDEX_GHEED or (d2.g_class_cm3 >= 0 and item.dwTxtFileNo == @as(u32, @bitCast(d2.g_class_cm3))));

            if (is_cm1 or is_cm2 or is_cm3) {
                if (replace_count < to_replace.len) {
                    to_replace[replace_count] = item;
                    replace_count += 1;
                }
            }
        }
    }

    if (replace_count == 0) return;

    for (to_replace[0..replace_count]) |item| {
        const ud = item.pUnitData.?;
        const idata: *align(1) d2.ItemData = @ptrCast(@alignCast(ud));

        const charm_name = if (idata.dwFileIndex == d2.FILE_INDEX_ANNIHILUS or (d2.g_class_cm1 >= 0 and item.dwTxtFileNo == @as(u32, @bitCast(d2.g_class_cm1))))
            "Annihilus (姣佺伃灏忔姢韬)"
        else if (idata.dwFileIndex == d2.FILE_INDEX_TORCH or (d2.g_class_cm2 >= 0 and item.dwTxtFileNo == @as(u32, @bitCast(d2.g_class_cm2))))
            "Hellfire Torch (鍦扮嫳鐏偓澶ф姢韬)"
        else
            "Gheed's Fortune (鍩哄痉鐨勮繍姘旇秴澶ф姢韬)";

        logger.logMsg("Game 0x{X:08}: [PROHIBITED CHARM DETECTED] Slain monster dropped {s} (GUID {d}, FileIdx {d})!\n", .{
            pGame.nToken,
            charm_name,
            item.dwUnitId,
            idata.dwFileIndex,
        });
        logger.logMsg("Game 0x{X:08}:   -> Removing charm and re-rolling a new Elite Unique to guarantee drop quantity...\n", .{pGame.nToken});

        // 1. Remove and free prohibited unique charm unit from ground
        d2.removeItemAndFree(pGame, item);

        // 2. Re-roll and spawn a brand new Elite Unique item
        const drop_info = d2.spawnEliteUnique(pGame, pVictim, &[_]usize{});

        logger.logMsg("Game 0x{X:08}:   -> RE-ROLL SUCCESS: {s} | Name: {s} | Code: [{s}] | Quality: Unique(7) | iLvl: {d} | ItemGUID: {d} at ({d}, {d})\n", .{
            pGame.nToken,
            drop_info.category,
            drop_info.name,
            drop_info.code,
            drop_info.ilvl,
            drop_info.guid,
            drop_info.pos_x,
            drop_info.pos_y,
        });
    }
}

fn formatRuntimeCount(buf: []u8, template: []const u8, count: u32) []const u8 {
    var num_buf: [16]u8 = undefined;
    const num_str = std.fmt.bufPrint(&num_buf, "{d}", .{count}) catch return template;

    var target: []const u8 = "";
    var pos: ?usize = null;

    if (std.mem.indexOf(u8, template, "{d}")) |p| {
        pos = p;
        target = "{d}";
    } else if (std.mem.indexOf(u8, template, "{count}")) |p| {
        pos = p;
        target = "{count}";
    } else if (std.mem.indexOf(u8, template, "{sec}")) |p| {
        pos = p;
        target = "{sec}";
    }

    if (pos) |p| {
        if (p + num_str.len + (template.len - (p + target.len)) <= buf.len) {
            @memcpy(buf[0..p], template[0..p]);
            @memcpy(buf[p .. p + num_str.len], num_str);
            const after = template[p + target.len ..];
            @memcpy(buf[p + num_str.len .. p + num_str.len + after.len], after);
            return buf[0 .. p + num_str.len + after.len];
        }
    }
    const n = @min(template.len, buf.len);
    @memcpy(buf[0..n], template[0..n]);
    return buf[0..n];
}

/// Core callback invoked from Hook_KillMonsterShim at 0x0057CCB0
/// Handles boss deaths in Abyss Raid Mode (Drops & Super Baal victory)
pub fn onKillMonster(pGameAddr: usize, pVictimAddr: usize) callconv(.c) void {
    if (pGameAddr == 0 or pVictimAddr == 0) return;

    const cur_cfg = getConfig();
    if (!cur_cfg.general.enabled) return;

    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    if (cur_cfg.general.hell_only and pGame.nDifficulty != 2) return;

    const state = findState(pGame.nToken) orelse return;
    if (!state.is_raid) return;

    const pVictim: *d2.UnitAny = @ptrFromInt(pVictimAddr);

    defer logger.flushLogBuffer();

    // 0. Log native quest organ drops if Lilith, Uber Duriel, or Uber Izual died
    // Native Blizzard TreasureClass drop handles organ drop (100% chance, 1 copy)
    if (pVictim.dwType == 1) {
        if (pVictim.dwTxtFileNo == 707) {
            logger.logMsg("Game 0x{X:08}: Lilith (GUID {d}) slain! Native quest organ dropped: Diablo's Horn (dhn).\n", .{ pGame.nToken, pVictim.dwUnitId });
        } else if (pVictim.dwTxtFileNo == 708) {
            logger.logMsg("Game 0x{X:08}: Uber Duriel (GUID {d}) slain! Native quest organ dropped: Baal's Eye (bey).\n", .{ pGame.nToken, pVictim.dwUnitId });
        } else if (pVictim.dwTxtFileNo == 706) {
            logger.logMsg("Game 0x{X:08}: Uber Izual (GUID {d}) slain! Native quest organ dropped: Mephisto's Brain (mbr).\n", .{ pGame.nToken, pVictim.dwUnitId });
        }
    }

    // 1. Wave Boss Death & Configurable Fixed Rewards!
    if (pVictim.dwType == 1 and state.wave_boss_guid != 0 and pVictim.dwUnitId == state.wave_boss_guid and !state.wave_boss_killed) {
        state.wave_boss_killed = true;
        const cur_w_idx = state.current_wave_idx;
        if (cur_w_idx >= 1 and cur_w_idx <= cur_cfg.waves.len) {
            const w_cfg = cur_cfg.waves[cur_w_idx - 1];
            const drop_count = w_cfg.drop_count;

            logger.logMsg("Game 0x{X:08}: ========================================================================\n", .{pGame.nToken});
            logger.logMsg("Game 0x{X:08}: >>> ABYSS WAVE {d} BOSS SLAIN (GUID {d}) <<<\n", .{
                pGame.nToken,
                cur_w_idx,
                pVictim.dwUnitId,
            });
            logger.logMsg("Game 0x{X:08}: Wave Title: {s}\n", .{ pGame.nToken, w_cfg.name });
            logger.logMsg("Game 0x{X:08}: Spawning {d} fixed reward items (Type: {s}):\n", .{
                pGame.nToken,
                drop_count,
                w_cfg.drop_type,
            });

            var excluded_indices: [16]usize = undefined;
            var num_excluded: usize = 0;

            var d_idx: usize = 0;
            while (d_idx < drop_count) : (d_idx += 1) {
                var drop_info: ?d2.SpawnedDropInfo = null;
                const ex_slice = excluded_indices[0..num_excluded];

                if (std.mem.eql(u8, w_cfg.drop_type, "white_base")) {
                    drop_info = d2.spawnEliteBase(pGame, pVictim, false, ex_slice);
                } else if (std.mem.eql(u8, w_cfg.drop_type, "eth_white_base")) {
                    drop_info = d2.spawnEliteBase(pGame, pVictim, true, ex_slice);
                } else {
                    drop_info = d2.spawnEliteUnique(pGame, pVictim, ex_slice);
                }

                if (drop_info) |info| {
                    if (num_excluded < excluded_indices.len) {
                        excluded_indices[num_excluded] = info.picked_index;
                        num_excluded += 1;
                    }

                    const eth_str = if (info.is_ethereal) "ETH" else "Non-ETH";
                    const q_str = switch (info.quality) {
                        2 => "Normal",
                        3 => "Superior",
                        7 => "Unique",
                        else => "Other",
                    };

                    if (info.sockets > 0) {
                        logger.logMsg("Game 0x{X:08}:   [Drop {d}/{d}] {s} | Name: {s} | Code: [{s}] | Quality: {s}({d}) | Sockets: {d} | {s} | iLvl: {d} | ItemGUID: {d} at ({d}, {d})\n", .{
                            pGame.nToken,
                            d_idx + 1,
                            drop_count,
                            info.category,
                            info.name,
                            info.code,
                            q_str,
                            info.quality,
                            info.sockets,
                            eth_str,
                            info.ilvl,
                            info.guid,
                            info.pos_x,
                            info.pos_y,
                        });
                    } else {
                        logger.logMsg("Game 0x{X:08}:   [Drop {d}/{d}] {s} | Name: {s} | Code: [{s}] | Quality: {s}({d}) | {s} | iLvl: {d} | ItemGUID: {d} at ({d}, {d})\n", .{
                            pGame.nToken,
                            d_idx + 1,
                            drop_count,
                            info.category,
                            info.name,
                            info.code,
                            q_str,
                            info.quality,
                            eth_str,
                            info.ilvl,
                            info.guid,
                            info.pos_x,
                            info.pos_y,
                        });
                    }
                }
            }
            logger.logMsg("Game 0x{X:08}: Wave {d} fixed rewards complete ({d} items).\n", .{
                pGame.nToken,
                cur_w_idx,
                drop_count,
            });
            logger.logMsg("Game 0x{X:08}: ========================================================================\n", .{pGame.nToken});

            // NOTE: Guaranteed Quest Organ drops (Diablo's Horn, Baal's Eye, Mephisto's Brain)
            // are natively dropped by Lilith (707), Uber Duriel (708), and Uber Izual (706) via their
            // Blizzard TreasureClass definitions (Uber Andariel, Uber Duriel, Uber Izual).
            // Do NOT manually spawn them here, otherwise duplicate organs drop!

            // Broadcast drop message
            if (w_cfg.boss_kill_msg.len > 0) {
                d2.broadcastGameMessage(pGame, w_cfg.boss_kill_msg, 0x04);
            } else if (std.mem.eql(u8, w_cfg.drop_type, "white_base")) {
                d2.broadcastGameMessage(pGame, cur_cfg.messages.boss_killed_white_base, 0x04);
            } else if (std.mem.eql(u8, w_cfg.drop_type, "eth_white_base")) {
                d2.broadcastGameMessage(pGame, cur_cfg.messages.boss_killed_eth_white_base, 0x04);
            } else {
                var msg_buf: [128]u8 = undefined;
                const drop_msg = formatRuntimeCount(&msg_buf, cur_cfg.messages.boss_killed_unique, drop_count);
                d2.broadcastGameMessage(pGame, drop_msg, 0x04);
            }

            // When wave 5 boss is defeated, announce Baal's retreat to Worldstone Chamber
            if (cur_w_idx == 5) {
                d2.broadcastGameMessage(pGame, cur_cfg.messages.wave5_cleared, 0x01);
                logger.logMsg("Game 0x{X:08}: Wave 5 cleared! Baal retreated to Worldstone Chamber.\n", .{
                    pGame.nToken,
                });
            }
        }
    }

    // 2. Super Baal Death (Worldstone Chamber ONLY)
    const is_baal = (pVictim.dwTxtFileNo == 544 or pVictim.dwTxtFileNo == 709 or (state.super_baal_guid != 0 and pVictim.dwUnitId == state.super_baal_guid));
    if (pVictim.dwType == 1 and is_baal) {
        const lvl = d2.getUnitLevelNo(pVictim);
        if (lvl == d2.LEVEL_WORLDSTONE_CHAMBER and !state.raid_cleared) {
            state.raid_cleared = true;
            state.is_raid = false;
            if (cur_cfg.general.auto_exit_seconds > 0) {
                state.countdown_active = true;
                state.countdown_frames = cur_cfg.general.auto_exit_seconds * 25;
            } else {
                state.countdown_active = false;
            }

            logger.logMsg("Game 0x{X:08}: ========================================================================\n", .{pGame.nToken});
            logger.logMsg("Game 0x{X:08}: >>> SUPER BAAL SLAIN IN WORLDSTONE CHAMBER (GUID {d}) <<<\n", .{
                pGame.nToken,
                pVictim.dwUnitId,
            });
            logger.logMsg("Game 0x{X:08}: Spawning {d} configured final rewards (countdown={d}s):\n", .{
                pGame.nToken,
                cur_cfg.final_boss.drops.len,
                cur_cfg.general.auto_exit_seconds,
            });

            // Spawn configured drops (Elixir, Standard of Heroes)
            for (cur_cfg.final_boss.drops, 0..) |drop_cfg, idx| {
                var c: usize = 0;
                while (c < drop_cfg.count) : (c += 1) {
                    const info = d2.spawnRewardItemWithInfo(
                        pGame,
                        pVictim,
                        drop_cfg.name,
                        "Final Boss Reward",
                        drop_cfg.getCode4(),
                        @intCast(drop_cfg.ilvl),
                        drop_cfg.quality,
                        -1,
                        false,
                        idx,
                    );
                    logger.logMsg("Game 0x{X:08}:   [Reward {d}/{d}] Name: {s} | Code: [{s}] | Quality: {d} | iLvl: {d} | ItemGUID: {d} at ({d}, {d})\n", .{
                        pGame.nToken,
                        idx + 1,
                        cur_cfg.final_boss.drops.len,
                        drop_cfg.name,
                        drop_cfg.getCode4(),
                        drop_cfg.quality,
                        drop_cfg.ilvl,
                        info.guid,
                        info.pos_x,
                        info.pos_y,
                    });
                }
            }
            logger.logMsg("Game 0x{X:08}: ========================================================================\n", .{pGame.nToken});

            d2.broadcastGameMessage(pGame, cur_cfg.messages.super_baal_defeat, 0x04);
        }
    }
}

/// Core callback invoked from Hook_GameTick at 0x0052FD19 (25 FPS)
pub fn onGameTick(pGameAddr: usize) callconv(.c) void {
    if (pGameAddr == 0) return;

    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const cur_cfg = getConfig();
    if (!cur_cfg.general.enabled) return;
    if (cur_cfg.general.hell_only and pGame.nDifficulty != 2) return;

    const state = findState(pGame.nToken) orelse return;
    if (!state.is_raid or !state.countdown_active) return;

    if (state.countdown_frames > 0) {
        state.countdown_frames -= 1;

        if (state.countdown_frames % 25 == 0) {
            const sec = (state.countdown_frames + 24) / 25;
            if (sec == 90 or sec == 60 or sec == 30 or sec == 15 or sec == 10 or (sec <= 5 and sec >= 1)) {
                if (sec != state.last_announced_sec) {
                    state.last_announced_sec = sec;
                    var buf: [128]u8 = undefined;
                    const msg = formatRuntimeCount(&buf, cur_cfg.messages.countdown_tick, sec);
                    d2.broadcastGameMessage(pGame, msg, 0x08);
                }
            }
        }
    } else {
        if (!state.auto_exit_triggered) {
            state.auto_exit_triggered = true;
            state.countdown_active = false;

            d2.broadcastGameMessage(pGame, cur_cfg.messages.countdown_expired, 0x01);
            logger.logMsg("Game 0x{X:08}: Auto-exit countdown expired! Disconnecting players cleanly.\n", .{pGame.nToken});

            const game_addr = @intFromPtr(pGame);
            const first_client_ptr: *align(1) const usize = @ptrFromInt(game_addr + 0x88);
            var curr = first_client_ptr.*;
            var safety: usize = 0;
            while (curr > 0x10000 and safety < 64) : (safety += 1) {
                d2.sendExitGamePacket(curr);
                d2.disconnectClient(game_addr, curr, 0);
                const next_client_ptr: *align(1) const usize = @ptrFromInt(curr + 0x4A8);
                curr = next_client_ptr.*;
            }
        }
    }
}
