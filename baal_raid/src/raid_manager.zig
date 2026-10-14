const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");

pub const RaidState = struct {
    used: bool = false,
    token: u32 = 0,
    opener_guid: u32 = 0,
    opener_name: [16]u8 = [_]u8{0} ** 16,
    portal_guid: u32 = 0,
    portal_spawned: bool = false,
    player_in_raid: bool = false,
    raid_failed: bool = false,
    raid_cleared: bool = false,
    super_baal_spawned: bool = false,
    countdown_active: bool = false,
    countdown_frames: u32 = 0,
    last_announced_sec: u32 = 0,
    auto_exit_triggered: bool = false,
};

const MAX_GAMES = 64;
var g_states: [MAX_GAMES]RaidState = .{RaidState{}} ** MAX_GAMES;

pub var g_config: cfg.Config = .{};

pub fn getConfig() cfg.Config {
    return g_config;
}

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
    // Recycle slot 0 if full
    g_states[0] = RaidState{ .used = true, .token = token };
    return &g_states[0];
}

pub fn findState(token: u32) ?*RaidState {
    for (&g_states) |*s| {
        if (s.used and s.token == token) return s;
    }
    return null;
}

const WAVE_NAMES = [5][]const u8{
    "【第一波：破坏者-卡兰索】",
    "【第二波：诅咒的阿克姆】",
    "【第三波：血腥的巴图克】",
    "【第四波：不洁的文达】",
    "【第五波：古难记录者-利斯特】",
};

const SPREAD_PATTERNS = [20][2]i32{
    .{ 0, 0 },
    .{ 2, 0 },
    .{ -2, 0 },
    .{ 0, 2 },
    .{ 0, -2 },
    .{ 2, 2 },
    .{ -2, 2 },
    .{ 2, -2 },
    .{ -2, -2 },
    .{ 4, 0 },
    .{ -4, 0 },
    .{ 0, 4 },
    .{ 0, -4 },
    .{ 3, 2 },
    .{ -3, 2 },
    .{ 3, -2 },
    .{ -3, -2 },
    .{ 4, 3 },
    .{ -4, 3 },
    .{ 1, 4 },
};

/// Scan Cube items (item_location == 3)
pub const CubeItem = struct {
    unit: *d2.UnitAny,
    data: *d2.ItemData,
    code: u32,
};

pub fn scanCube(pPlayer: *d2.UnitAny, out_items: []CubeItem) usize {
    const inv = pPlayer.pInventory orelse return 0;
    var count: usize = 0;
    var curr = inv.pFirstItem;
    var safety: usize = 0;

    while (curr) |item| : (safety += 1) {
        if (safety > 512) break;
        if (item.dwType == 4) { // Item
            if (item.pUnitData) |data| {
                const idata: *d2.ItemData = @ptrCast(@alignCast(data));
                if (idata.item_location == 3) { // Inside Cube
                    if (count < out_items.len) {
                        out_items[count] = CubeItem{
                            .unit = item,
                            .data = idata,
                            .code = d2.getItemCode(item.dwTxtFileNo),
                        };
                        count += 1;
                    }
                }
            }
        }
        if (item.pUnitData) |data| {
            const idata: *d2.ItemData = @ptrCast(@alignCast(data));
            curr = idata.pNextItem;
        } else {
            break;
        }
    }
    return count;
}

/// Handle Packet 0x4F (Transmute click)
/// Returns 1 if custom recipe handled, 0 if pass-through
pub fn onCubePacketPre(pGameAddr: usize, pPlayerAddr: usize, pPacketAddr: usize, nPacketLen: usize) callconv(.c) i32 {
    if (pGameAddr == 0 or pPlayerAddr == 0 or pPacketAddr == 0 or nPacketLen != 7) return 0;

    const pPktBytes: [*]const u8 = @ptrFromInt(pPacketAddr);
    if (pPktBytes[0] != 0x4F) return 0;

    const action: u16 = @as(u16, pPktBytes[1]) | (@as(u16, pPktBytes[2]) << 8);
    if (action != 0x0018) return 0; // 0x0018 = Cube Transmute button

    const cur_cfg = getConfig();
    if (!cur_cfg.enabled) return 0;

    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const pPlayer: *d2.UnitAny = @ptrFromInt(pPlayerAddr);

    // Check difficulty (Hell only = 2)
    if (cur_cfg.hell_only and pGame.nDifficulty != 2) {
        return 0;
    }

    // Check location (Must be Harrogath Level 109 if configured)
    const current_level = d2.getUnitLevelNo(pPlayer);
    if (cur_cfg.town_harrogath_only and current_level != 109) {
        return 0;
    }

    const state = getState(pGame.nToken);

    var cube_items_buf: [16]CubeItem = undefined;
    const cube_count = scanCube(pPlayer, &cube_items_buf);
    const cube_items = cube_items_buf[0..cube_count];

    const input1_u32 = std.mem.readInt(u32, &cur_cfg.recipe.input1_code, .little);
    var matched_input1: ?CubeItem = null;

    for (cube_items) |item| {
        if (item.code == input1_u32) {
            matched_input1 = item;
            break;
        }
    }

    const item1 = matched_input1 orelse {
        d2.sendServerMessage(pPlayer, "【深渊结界】深渊国度仅允许合成深渊副本门票！", 0x01);
        return 1;
    };

    // Check optional second input
    var matched_input2: ?CubeItem = null;
    if (cur_cfg.recipe.input2_count > 0) {
        const input2_u32 = std.mem.readInt(u32, &cur_cfg.recipe.input2_code, .little);
        for (cube_items) |item| {
            if (item.code == input2_u32 and item.unit.dwUnitId != item1.unit.dwUnitId) {
                matched_input2 = item;
                break;
            }
        }
        if (matched_input2 == null) {
            d2.sendServerMessage(pPlayer, "【深渊结界】深渊国度仅允许合成深渊副本门票！", 0x01);
            return 1;
        }
    }

    // Check one attempt per game
    if (cur_cfg.one_attempt_per_game and (state.portal_spawned or state.raid_failed or state.raid_cleared)) {
        d2.sendServerMessage(pPlayer, "【深渊结界】当前房间已开启过深渊挑战，无法再次召唤！", 0x01);
        return 1;
    }

    // Recipe Matched! Consume ingredients
    if (cur_cfg.recipe.consume_inputs) {
        d2.removePlayerItem(@ptrCast(pGame), pPlayer, item1.unit);
        if (matched_input2) |item2| {
            d2.removePlayerItem(@ptrCast(pGame), pPlayer, item2.unit);
        }
    }

    // Spawn Red Portal to Level 131
    const pPortal = d2.spawnRaidPortal(pGame, pPlayer, @intCast(cur_cfg.recipe.portal_dest_level));
    if (pPortal) |portal| {
        state.portal_spawned = true;
        state.portal_guid = portal.dwUnitId;
        state.opener_guid = pPlayer.dwUnitId;

        if (pPlayer.pUnitData) |data| {
            const pPlayerData: *const d2.PlayerData = @ptrCast(@alignCast(data));
            @memcpy(&state.opener_name, &pPlayerData.szName);
        }

        logger.logMsg("Game 0x{X:08}: Opener GUID {d} successfully spawned Baal Raid Portal (GUID {d}) to Level {d}!\n", .{
            pGame.nToken,
            state.opener_guid,
            state.portal_guid,
            cur_cfg.recipe.portal_dest_level,
        });

        d2.broadcastGameMessage(pGame, "【深渊挑战】巴尔深渊红门已开启！深渊内禁锢回城卷轴，且仅限挑战者单人深入，死亡即挑战失败！", 0x04);
        return 1; // Handled custom recipe
    } else {
        d2.sendServerMessage(pPlayer, "【深渊提示】生成传送门失败，请确保周围有足够平整空间！", 0x01);
        return 1;
    }
}

/// Handle Packet 0x13 (Interact with Entity)
/// Returns 1 if interaction blocked, 0 if allow pass-through
pub fn onInteractPacket(pGameAddr: usize, pPlayerAddr: usize, pPacketAddr: usize, nPacketLen: usize) callconv(.c) i32 {
    if (pGameAddr == 0 or pPlayerAddr == 0 or pPacketAddr == 0 or nPacketLen < 9) return 0;

    const pPktBytes: [*]const u8 = @ptrFromInt(pPacketAddr);
    if (pPktBytes[0] != 0x13) return 0;

    const cur_cfg = getConfig();
    if (!cur_cfg.enabled) return 0;

    const dwType = std.mem.readInt(u32, pPktBytes[1..5], .little);
    const dwUnitId = std.mem.readInt(u32, pPktBytes[5..9], .little);

    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const pPlayer: *d2.UnitAny = @ptrFromInt(pPlayerAddr);
    const current_level = d2.getUnitLevelNo(pPlayer);
    const state = findState(pGame.nToken) orelse return 0;

    // 1. NPC Interaction Seal in Town (Harrogath Level 109)
    if (dwType == 1) { // Monster / NPC
        if (current_level == 109) {
            d2.sendServerMessage(pPlayer, "【深渊结界】深渊领域内所有NPC已被封印，无法进行对话或交易！", 0x01);
            return 1; // Block NPC interaction!
        }
        return 0;
    }

    // 2. Object Interaction Seal
    if (dwType == 2) { // Objects
        // If it's our raid red portal:
        if (state.portal_spawned and dwUnitId == state.portal_guid) {
            // Single-player restriction: Only opener can enter
            if (cur_cfg.single_player_only and pPlayer.dwUnitId != state.opener_guid) {
                d2.sendServerMessage(pPlayer, "【深渊结界】此传送门已被古老契约绑定，仅限开启者单人进入！", 0x01);
                logger.logMsg("Game 0x{X:08}: Blocked player GUID {d} from entering Raid Portal (opener is {d}).\n", .{
                    pGame.nToken,
                    pPlayer.dwUnitId,
                    state.opener_guid,
                });
                return 1; // Block!
            }

            if (pPlayer.dwUnitId == state.opener_guid) {
                if (!state.player_in_raid) {
                    state.player_in_raid = true;
                    d2.sendServerMessage(pPlayer, "【深渊领域】你已踏入毁灭之座，深渊封印已开启，无法使用回城卷轴！", 0x08);
                    logger.logMsg("Game 0x{X:08}: Opener GUID {d} stepped through Raid Portal into Throne of Destruction!\n", .{
                        pGame.nToken,
                        state.opener_guid,
                    });
                }
            }
            return 0; // Allow opener to enter
        }

        // Inside Harrogath (Level 109): Block Waypoint and other objects, allow only Personal Stash (267)
        if (current_level == 109) {
            var is_stash = false;
            const game_addr = @intFromPtr(pGame);
            const bucket_idx = dwUnitId & 127;
            // Unit hash collection: type 0=player(+0x00), type 1=monster(+0x200), type 2=object(+0x400)
            const bucket_ptr: *const ?*d2.UnitAny = @ptrFromInt(game_addr + 0x1120 + 0x400 + bucket_idx * @sizeOf(usize));
            var curr_obj = bucket_ptr.*;
            while (curr_obj) |obj| {
                if (obj.dwType == 2 and obj.dwUnitId == dwUnitId) {
                    if (obj.dwTxtFileNo == 267) { // Bank / Personal Stash
                        is_stash = true;
                    }
                    break;
                }
                curr_obj = obj.pListNext;
            }

            if (is_stash) return 0; // Allow Stash!

            d2.sendServerMessage(pPlayer, "【深渊结界】小站及其他物体已被空间封印，无法传送！", 0x01);
            return 1; // Block waypoints / other objects
        }
    }

    return 0;
}

/// Handle SERVER_SpawnPortal: blocks blue Town Portals in Level 131 / 132
/// Returns 1 if blocked, 0 if allowed
pub fn onSpawnPortal(
    pGameAddr: usize,
    pUnitAddr: usize,
    pRoomAddr: usize,
    nX: i32,
    nY: i32,
    eDestLevel: i32,
    ppPortal: ?*?*d2.UnitAny,
    nClassId: i32,
    bIgnore: i32,
) callconv(.c) i32 {
    _ = pGameAddr;
    _ = pRoomAddr;
    _ = nX;
    _ = nY;
    _ = eDestLevel;
    _ = bIgnore;

    const cur_cfg = getConfig();
    if (!cur_cfg.enabled) return 0;

    // 0x3B = 59 (Blue Town Portal)
    if (nClassId == 0x3B and pUnitAddr != 0) {
        const pUnit: *const d2.UnitAny = @ptrFromInt(pUnitAddr);
        const lvl = d2.getUnitLevelNo(pUnit);

        // Block if inside Throne of Destruction (131) or Worldstone Chamber (132)
        if (lvl == 131 or lvl == 132) {
            if (ppPortal) |pp| {
                pp.* = null;
            }
            d2.sendServerMessage(pUnit, "【深渊禁制】深渊领域的强大魔力禁锢了空间，无法开启回城传送门！", 0x01);
            logger.logMsg("Blocked Town Portal attempt in Level {d} for unit GUID {d}!\n", .{ lvl, pUnit.dwUnitId });
            return 1; // Blocked!
        }
    }

    return 0; // Allowed!
}

/// Intercept Baal Waves 1..5 in Throne of Destruction (SuperUnique IDs 61..65)
pub fn onPresetSpawnSuperUnique(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    superUniqueId: u32,
) callconv(.c) ?*d2.UnitAny {
    if (pGame == 0) return null;

    // Only intercept Baal waves 61..65
    if (superUniqueId < 61 or superUniqueId > 65) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    const cur_cfg = getConfig();
    if (!cur_cfg.enabled) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    const pGameStrc: *d2.D2GameStrc = @ptrFromInt(pGame);
    if (cur_cfg.hell_only and pGameStrc.nDifficulty != 2) {
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    const wave_idx = superUniqueId - 60; // 1 to 5
    const wave_cfg = cur_cfg.waves[wave_idx - 1];
    const wave_name = WAVE_NAMES[wave_idx - 1];

    d2.broadcastGameMessage(pGameStrc, wave_name, 0x09);

    if (wave_cfg.multiplier <= 1) {
        logger.logMsg("Game 0x{X:08}: Spawned wave {d} {s} (single copy).\n", .{ pGameStrc.nToken, wave_idx, wave_name });
        return d2.callOrigSpawnSuperUnique(pGame, pRoom, x, y, superUniqueId);
    }

    var first_boss: ?*d2.UnitAny = null;
    var i: usize = 0;
    while (i < wave_cfg.multiplier) : (i += 1) {
        const pat_idx = i % SPREAD_PATTERNS.len;
        const cur_x: i32 = if (wave_cfg.spread == 0) x else x + @divTrunc(SPREAD_PATTERNS[pat_idx][0] * wave_cfg.spread, 2);
        const cur_y: i32 = if (wave_cfg.spread == 0) y else y + @divTrunc(SPREAD_PATTERNS[pat_idx][1] * wave_cfg.spread, 2);

        const pBoss = d2.callOrigSpawnSuperUnique(pGame, pRoom, cur_x, cur_y, superUniqueId);
        if (pBoss) |b| {
            if (first_boss == null) first_boss = b;
        }
    }

    logger.logMsg("Game 0x{X:08}: Wave {d} {s} spawned {d}x bosses at ({d}, {d})\n", .{
        pGameStrc.nToken,
        wave_idx,
        wave_name,
        wave_cfg.multiplier,
        x,
        y,
    });

    return first_boss;
}

/// Intercept Super Baal in Worldstone Chamber (ClassId 544, Level 132)
pub fn onPresetSpawnMonster(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    classId: u32,
    mode: u32,
) callconv(.c) ?*d2.UnitAny {
    if (pGame == 0) return null;

    if (classId != 544) { // Baal Crab
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    const lvl = d2.getRoomLevelNo(pRoom);
    if (lvl != 132) { // Worldstone Chamber
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    const cur_cfg = getConfig();
    if (!cur_cfg.enabled) {
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    const pGameStrc: *d2.D2GameStrc = @ptrFromInt(pGame);
    const state = getState(pGameStrc.nToken);
    state.super_baal_spawned = true;

    d2.broadcastGameMessage(pGameStrc, "【终极决战】深渊超级巴尔现身于世界之石大厅！勇士，斩杀毁灭之王吧！", 0x01);

    if (cur_cfg.super_baal_multiplier <= 1) {
        logger.logMsg("Game 0x{X:08}: Super Baal spawned in Worldstone Chamber (1x).\n", .{ pGameStrc.nToken });
        return d2.callOrigSpawnPresetMonster(pGame, pRoom, x, y, classId, mode);
    }

    var first_baal: ?*d2.UnitAny = null;
    var i: usize = 0;
    while (i < cur_cfg.super_baal_multiplier) : (i += 1) {
        const pat_idx = i % SPREAD_PATTERNS.len;
        const cur_x: i32 = if (cur_cfg.super_baal_spread == 0) x else x + @divTrunc(SPREAD_PATTERNS[pat_idx][0] * cur_cfg.super_baal_spread, 2);
        const cur_y: i32 = if (cur_cfg.super_baal_spread == 0) y else y + @divTrunc(SPREAD_PATTERNS[pat_idx][1] * cur_cfg.super_baal_spread, 2);

        const pBaal = d2.callOrigSpawnPresetMonster(pGame, pRoom, cur_x, cur_y, classId, mode);
        if (pBaal) |b| {
            if (first_baal == null) first_baal = b;
        }
    }

    logger.logMsg("Game 0x{X:08}: Super Baal spawned {d}x in Chamber at ({d}, {d})\n", .{
        pGameStrc.nToken,
        cur_cfg.super_baal_multiplier,
        x,
        y,
    });

    return first_baal;
}

/// Handle SERVER_KillMonster (0x0057CCB0)
pub fn onKillMonster(pGameAddr: usize, pVictimAddr: usize) callconv(.c) void {
    if (pGameAddr == 0 or pVictimAddr == 0) return;

    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const pVictim: *d2.UnitAny = @ptrFromInt(pVictimAddr);
    const state = findState(pGame.nToken) orelse return;
    const cur_cfg = getConfig();

    // 1. Player Death
    if (pVictim.dwType == 0) {
        const lvl = d2.getUnitLevelNo(pVictim);
        if ((lvl == 131 or lvl == 132) and state.portal_spawned and !state.raid_failed and !state.raid_cleared) {
            if (pVictim.dwUnitId == state.opener_guid) {
                state.raid_failed = true;
                d2.broadcastGameMessage(pGame, "【深渊挑战失败】挑战者在深渊中不幸阵亡，契约破裂，副本挑战失败！", 0x01);
                logger.logMsg("Game 0x{X:08}: Opener GUID {d} died in Level {d}! Raid marked FAILED.\n", .{
                    pGame.nToken,
                    state.opener_guid,
                    lvl,
                });
            }
        }
        return;
    }

    // 2. Super Baal Death (Baal Crab classId 544 in Level 132)
    if (pVictim.dwType == 1 and pVictim.dwTxtFileNo == 544) {
        const lvl = d2.getUnitLevelNo(pVictim);
        if (lvl == 132 and state.portal_spawned and !state.raid_cleared) {
            state.raid_cleared = true;
            state.countdown_active = true;
            state.countdown_frames = cur_cfg.auto_exit_seconds * 25;

            logger.logMsg("Game 0x{X:08}: Super Baal killed in Level 132! Spawning rewards and starting {d}s countdown.\n", .{
                pGame.nToken,
                cur_cfg.auto_exit_seconds,
            });

            // Spawn reward items
            if (cur_cfg.rewards.drop_reward) {
                var c: usize = 0;
                while (c < cur_cfg.rewards.reward_count) : (c += 1) {
                    _ = d2.spawnRewardItem(
                        pGame,
                        pVictim,
                        cur_cfg.rewards.reward_code,
                        @intCast(cur_cfg.rewards.reward_ilvl),
                        cur_cfg.rewards.reward_quality,
                        -1,
                    );
                }
                if (cur_cfg.rewards.extra_reward_count > 0) {
                    var ec: usize = 0;
                    while (ec < cur_cfg.rewards.extra_reward_count) : (ec += 1) {
                        _ = d2.spawnRewardItem(
                            pGame,
                            pVictim,
                            cur_cfg.rewards.extra_reward_code,
                            90,
                            2, // Normal
                            -1,
                        );
                    }
                }
            }

            d2.broadcastGameMessage(pGame, "【深渊通关】伟大的勇士成功击杀深渊超级巴尔！深渊将在100秒后关闭，请尽快拾取战利品！", 0x04);
        }
    }
}

/// Handle QSERVER_TickAllGames frame tick (25 FPS)
pub fn onGameTick(pGameAddr: usize) callconv(.c) void {
    if (pGameAddr == 0) return;

    const pGame: *d2.D2GameStrc = @ptrFromInt(pGameAddr);
    const cur_cfg = getConfig();
    if (!cur_cfg.enabled) return;

    // 1. Scene Restriction Enforcement (Runs every 10 frames = ~0.4s)
    // Only levels 109 (Harrogath), 131 (Throne), and 132 (Chamber) are allowed!
    if (pGame.dwGameFrame % 10 == 0) {
        const game_addr = @intFromPtr(pGame);
        var b: usize = 0;
        while (b < 128) : (b += 1) {
            const b_ptr: *const ?*d2.UnitAny = @ptrFromInt(game_addr + 0x1120 + b * @sizeOf(usize));
            var pU = b_ptr.*;
            while (pU) |u| {
                if (u.dwType == 0) { // Player
                    const lvl = d2.getUnitLevelNo(u);
                    if (lvl != 0 and lvl != 109 and lvl != 131 and lvl != 132) {
                        d2.warpUnitToLevel(@ptrCast(pGame), u, 109, 0);
                        d2.sendServerMessage(u, "【深渊禁制】禁止离开城镇，深渊结界已将你强制遣返！", 0x01);
                        logger.logMsg("Game 0x{X:08}: Player GUID {d} stepped outside allowed zones into level {d}! Warped back to Harrogath.\n", .{
                            pGame.nToken,
                            u.dwUnitId,
                            lvl,
                        });
                    }
                }
                const n_ptr: *const ?*d2.UnitAny = @ptrFromInt(@intFromPtr(u) + 0xE4);
                pU = n_ptr.*;
            }
        }
    }

    const state = findState(pGame.nToken) orelse return;
    if (!state.countdown_active) return;

    if (state.countdown_frames > 0) {
        state.countdown_frames -= 1;

        // Check periodic announcements on each whole second
        if (state.countdown_frames % 25 == 0) {
            const sec = (state.countdown_frames + 24) / 25;
            if (sec == 90 or sec == 60 or sec == 30 or sec == 15 or sec == 10 or (sec <= 5 and sec >= 1)) {
                if (sec != state.last_announced_sec) {
                    state.last_announced_sec = sec;
                    var buf: [128]u8 = undefined;
                    const msg = std.fmt.bufPrint(&buf, "【系统倒计时】深渊大殿将在 {d} 秒后强制关闭并安全保存角色！", .{sec}) catch return;
                    d2.broadcastGameMessage(pGame, msg, 0x08);
                }
            }
        }
    } else {
        // Countdown reached 0! Save and exit all players
        if (!state.auto_exit_triggered) {
            state.auto_exit_triggered = true;
            state.countdown_active = false;

            d2.broadcastGameMessage(pGame, "【系统通知】深渊倒计时结束，正在保存角色并退出游戏...", 0x01);
            logger.logMsg("Game 0x{X:08}: Auto-exit countdown expired! Disconnecting players cleanly.\n", .{pGame.nToken});

            // Disconnect all players in this game
            const game_addr = @intFromPtr(pGame);
            var bucket: usize = 0;
            while (bucket < 128) : (bucket += 1) {
                const bucket_ptr: *const ?*d2.UnitAny = @ptrFromInt(game_addr + 0x1120 + bucket * @sizeOf(usize));
                var pUnit = bucket_ptr.*;
                while (pUnit) |unit| {
                    if (unit.dwType == 0) { // Player unit
                        if (unit.pUnitData) |data| {
                            const pPlayerData: *const d2.PlayerData = @ptrCast(@alignCast(data));
                            if (pPlayerData.pClient) |client| {
                                const client_addr = @intFromPtr(client);
                                if (client_addr > 0x10000) {
                                    d2.sendExitGamePacket(client_addr);
                                    d2.disconnectClient(game_addr, client_addr, 0);
                                }
                            }
                        }
                    }
                    const next_unit_ptr: *const ?*d2.UnitAny = @ptrFromInt(@intFromPtr(unit) + 0xE4);
                    pUnit = next_unit_ptr.*;
                }
            }
        }
    }
}
