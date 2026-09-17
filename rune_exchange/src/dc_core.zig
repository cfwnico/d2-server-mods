const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg_mod = @import("config.zig");
const exchange = @import("exchange.zig");

extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

// ============================================================================
// Per-Room DC State Tracking
// ============================================================================

pub const GameDCState = struct {
    token: u32 = 0,
    used: bool = false,
    dc_pending: bool = false, // Sold 33#, waiting to replace next SuperUnique
    dc_triggered: bool = false, // Already triggered in this room (limit 1 per room)
    dc_spawned: bool = false, // Monster 333 has been spawned into game
    last_access: u32 = 0, // Monotonic counter for LRU eviction
};

const MAX_GAMES = 64;
var registry: [MAX_GAMES]GameDCState = .{GameDCState{}} ** MAX_GAMES;

var g_access_counter: u32 = 0;

pub fn getOrCreateState(token: u32) *GameDCState {
    g_access_counter +%= 1;

    // First pass: find existing entry for this game token
    for (&registry) |*e| {
        if (e.used and e.token == token) {
            e.last_access = g_access_counter;
            return e;
        }
    }
    // Second pass: find a free (unused) slot
    for (&registry) |*e| {
        if (!e.used) {
            e.* = .{ .token = token, .used = true, .last_access = g_access_counter };
            return e;
        }
    }
    // Registry full: LRU eviction — find and recycle the least recently accessed slot
    var oldest_idx: usize = 0;
    var oldest_access: u32 = registry[0].last_access;
    for (1..MAX_GAMES) |i| {
        if (registry[i].last_access < oldest_access) {
            oldest_access = registry[i].last_access;
            oldest_idx = i;
        }
    }
    exchange.logMsg("DC Registry full ({d}/{d})! LRU evicting slot {d} (token 0x{X:08}, access #{d}) for new token 0x{X:08}\n", .{
        MAX_GAMES, MAX_GAMES, oldest_idx, registry[oldest_idx].token, oldest_access, token,
    });
    registry[oldest_idx] = .{ .token = token, .used = true, .last_access = g_access_counter };
    return &registry[oldest_idx];
}

pub fn getState(token: u32) ?*GameDCState {
    for (&registry) |*e| {
        if (e.used and e.token == token) return e;
    }
    return null;
}

// ============================================================================
// PRNG with SplitMix32 Avalanche Mixing
// ============================================================================

var prng_state: u32 = 0x9e3779b9;

fn rollChance(pct: u32, entropy: u32) bool {
    if (pct >= 100) return true;
    if (pct == 0) return false;

    prng_state ^= GetTickCount();
    prng_state ^= entropy;
    prng_state +%= 0x9e3779b9;

    var mix: u32 = prng_state;
    mix ^= mix >> 16;
    mix *%= 0x85ebca6b;
    mix ^= mix >> 13;
    mix *%= 0xc2b2ae35;
    mix ^= mix >> 16;

    const roll = (mix % 100) + 1;
    return roll <= pct;
}

// ============================================================================
// Diablo Clone Sale Handler
// ============================================================================

/// Try to handle sale as a Diablo Clone key item (e.g. 33# Zod rune).
/// Returns true if handled (item consumed, DC event pending).
/// Returns false if not the key item or conditions unmet.
pub fn tryHandleDiabloClone(
    pGame: usize,
    pPlayer: usize,
    pItem: *d2.UnitAny,
    item_code: [4]u8,
    pPacket: usize,
    nPacketLen: u32,
) bool {
    const dc_cfg = exchange.g_config.dc;
    if (!dc_cfg.enabled) return false;

    // Check if the sold item matches our configured trigger code (e.g. "r33 ")
    if (!std.mem.eql(u8, &item_code, &dc_cfg.trigger_item_code)) {
        return false;
    }

    const pGameStrc: *const d2.D2GameStrc = @ptrFromInt(pGame);
    const pkt_ptr: [*]const u8 = @ptrFromInt(pPacket);
    const npc_id = std.mem.readInt(u32, pkt_ptr[1..5], .little);
    const item_id = std.mem.readInt(u32, pkt_ptr[5..9], .little);

    exchange.logMsg("Game token 0x{X:08}: Trigger item '{s}' (ID {d}) sold to NPC {d}. Checking conditions (diff={d}, need={d})...\n", .{
        pGameStrc.nToken,
        &item_code,
        item_id,
        npc_id,
        pGameStrc.nDifficulty,
        dc_cfg.required_difficulty,
    });

    // Check difficulty requirement (default 2 = Hell)
    if (pGameStrc.nDifficulty != dc_cfg.required_difficulty) {
        exchange.logMsg("Game token 0x{X:08}: Trigger item '{s}' sold, but difficulty {d} != required {d}. Normal sale.\n", .{
            pGameStrc.nToken,
            &item_code,
            pGameStrc.nDifficulty,
            dc_cfg.required_difficulty,
        });
        return false;
    }

    // Check per-game limit: only 1 DC per room
    const state = getOrCreateState(pGameStrc.nToken);
    if (state.dc_triggered) {
        exchange.logMsg("Game token 0x{X:08}: DC has already been triggered in this room! Normal sale.\n", .{
            pGameStrc.nToken,
        });
        return false;
    }

    // Roll probability
    const entropy = @as(u32, @truncate(pPlayer)) +% @as(u32, @truncate(npc_id)) +% item_id;
    if (!rollChance(dc_cfg.trigger_chance, entropy)) {
        exchange.logMsg("Game token 0x{X:08}: DC roll failed ({d}% chance). Normal sale.\n", .{
            pGameStrc.nToken,
            dc_cfg.trigger_chance,
        });
        return false;
    }

    // ========================================================================
    // DC Triggered!
    // 1) Mark item non-buyback: ITEMFLAG_CANNOT_STORE (0x100) | ITEMFLAG_ETHEREAL (0x400000)
    // 2) Run original sell handler to credit gold and cleanly destroy the item
    // 3) Mark room state as dc_pending
    // 4) Safe room broadcast "Diablo Walks the Earth"
    // 5) Safe green prompt to triggering player
    // ========================================================================
    if (pItem.pUnitData) |pData| {
        const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
        pItemData.dwItemFlags |= 0x00400100;
    }

    const orig_res = exchange.callOrigHandler(pGame, pPlayer, pPacket, nPacketLen);
    if (orig_res != 0) {
        exchange.logMsg("Game token 0x{X:08}: Original sell handler rejected with code {d}\n", .{ pGameStrc.nToken, orig_res });
        return true;
    }

    state.dc_pending = true;
    state.dc_triggered = true;

    exchange.logMsg("Game token 0x{X:08}: Key item '{s}' (ID {d}) successfully consumed by NPC {d}! DC EVENT TRIGGERED for this room!\n", .{
        pGameStrc.nToken,
        &item_code,
        item_id,
        npc_id,
    });

    // Broadcast gold message to all players safely in this game room
    d2.broadcastGameMessage(pGame, "Diablo Walks the Earth", 0x04);

    // Send green guidance message to the player who triggered it
    d2.sendServerMessage(pPlayer, "[Diablo Clone] The earth shakes! Diablo Clone will replace the next SuperUnique monster you encounter.", 0x02);

    return true;
}

// ============================================================================
// SuperUnique Intercept & Diablo Clone Spawn
// ============================================================================

/// Called from Hook_D2Game_SpawnSuperUnique when any SuperUnique is about to spawn.
/// If this game room has DC pending, we intercept the spawn, mark the SuperUnique
/// bit in pGame+0x1D30 as spawned, spawn Diablo Clone (Monster ID 333) via SpawnMonster,
/// and return the spawned UnitAny pointer directly to the engine!
/// If DC is not pending, returns null to let normal SuperUnique spawning continue.
pub fn onSuperUniqueSpawnCheck(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    superUniqueId: u32,
) callconv(.c) ?*d2.UnitAny {
    exchange.lock();
    defer exchange.unlock();
    defer exchange.flushLogBuffer();

    if (!exchange.g_config.dc.enabled) return null;

    const pGameStrc: *const d2.D2GameStrc = @ptrFromInt(pGame);
    const state = getState(pGameStrc.nToken) orelse return null;

    if (!state.dc_pending or state.dc_spawned) return null;

    // SuperUnique intercepted for Diablo Clone replacement!
    state.dc_pending = false;
    state.dc_spawned = true;

    exchange.logMsg("Game token 0x{X:08}: SuperUnique ID {d} at ({d}, {d}) intercepted! Spawning Diablo Clone (ID 333)...\n", .{
        pGameStrc.nToken,
        superUniqueId,
        x,
        y,
    });

    // Mark original SuperUnique as spawned in pGame+0x1D30 bitmask array
    // (matches D2Game_SpawnSuperUnique @ 0x005A4A76)
    const pGameBytes: [*]u8 = @ptrFromInt(pGame);
    const byte_idx = superUniqueId >> 3;
    const bit_mask = @as(u8, 1) << @as(u3, @truncate(superUniqueId & 7));
    pGameBytes[0x1D30 + byte_idx] |= bit_mask;

    // Spawn Diablo Clone (ID 333) via SpawnMonster at 0x005A4440
    const minion_mods: [9]u8 = .{ 1, 0, 0, 0, 0, 0, 0, 0, 0 };
    const guid: u32 = 0x40000000 +% GetTickCount();

    const pClone = d2.SpawnMonster.call(.{
        @as(?*anyopaque, @ptrFromInt(pGame)),
        @as(?*anyopaque, @ptrFromInt(pRoom)),
        x,
        y,
        333, // Diablo Clone classId
        guid,
        0, // seed
        0, // isChampion
        0, // isSuperUnique
        0, // superUniqueId
        &minion_mods,
    });

    if (pClone) |u| {
        exchange.logMsg("Game token 0x{X:08}: Diablo Clone successfully spawned at Unit 0x{X:08}!\n", .{
            pGameStrc.nToken,
            @intFromPtr(u),
        });
    } else {
        exchange.logMsg("Game token 0x{X:08}: WARNING: SpawnMonster returned NULL for Diablo Clone!\n", .{
            pGameStrc.nToken,
        });
    }

    // Broadcast gold announcement upon physical appearance
    d2.broadcastGameMessage(pGame, "Diablo Walks the Earth", 0x04);

    return pClone;
}
