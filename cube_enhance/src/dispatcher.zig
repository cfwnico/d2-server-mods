const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const types = @import("recipe_types.zig");
const logger = @import("logger.zig");
const prng = @import("prng.zig");
const unique_data = @import("recipes/unique_data.zig");
const unique_reroll = @import("recipes/unique_reroll.zig");
const unique_maximize = @import("recipes/unique_maximize.zig");
const add_aura = @import("recipes/add_aura.zig");
const ebug_socket = @import("recipes/ebug_socket.zig");

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

// Dedicated business-state lock (separate from logger's private lock to eliminate lock coupling).
var g_state_cs: [6]u32 = [_]u32{0} ** 6;
var g_state_cs_inited: bool = false;

/// Hot-reload debounce: reload config at most once every 3 seconds to avoid
/// blocking the transmute pipeline with synchronous INI reads on every click.
var g_last_config_tick: u32 = 0;
const CONFIG_RELOAD_INTERVAL_MS: u32 = 3000;

pub var g_config: cfg.Config = .{};

fn initLock() void {
    if (!g_state_cs_inited) {
        InitializeCriticalSection(@ptrCast(&g_state_cs));
        g_state_cs_inited = true;
    }
}

fn lockState() void {
    if (g_state_cs_inited) EnterCriticalSection(@ptrCast(&g_state_cs));
}

fn unlockState() void {
    if (g_state_cs_inited) LeaveCriticalSection(@ptrCast(&g_state_cs));
}

fn warnIfConfigConflict(c: *const cfg.Config) void {
    var warn_buf: [160]u8 = undefined;
    if (c.detectFirstConflict(&warn_buf)) |msg| {
        logger.logMsg("WARNING: INI recipe conflict detected: {s}\n", .{msg});
    }
}

/// Initialize state lock, load initial config, check conflicts, and return a compact summary slice.
pub fn init(summary_buf: *[256]u8) []const u8 {
    initLock();
    g_config = cfg.Config.load();
    g_last_config_tick = GetTickCount();
    warnIfConfigConflict(&g_config);
    return g_config.formatSummary(summary_buf);
}

/// Scan player inventory for items inside the Horadric Cube (item_location == 3)
/// and populate a complete value snapshot + player identity once at the adapter seam.
fn scanCube(pGame: usize, pPlayer: usize, ctx: *types.RecipeContext) bool {
    if (pGame <= 0x10000 or pPlayer <= 0x10000) return false;
    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const pInv = pPlayerUnit.pInventory orelse return false;

    ctx.pGame = pGame;
    ctx.pPlayer = pPlayer;
    ctx.player_unit = pPlayerUnit;
    ctx.cube_count = 0;

    const id = d2.getPlayerIdentity(pPlayer, &ctx.acc_buf, &ctx.char_buf);
    ctx.acc = id.account;
    ctx.char_name = id.character;

    var curr = pInv.pFirstItem;
    var safety: usize = 0;
    while (curr) |item| : (safety += 1) {
        if (safety > 512) break;
        if (item.pUnitData) |data| {
            if (@intFromPtr(data) <= 0x10000) break;
            const idata: *d2.ItemData = @ptrCast(@alignCast(data));
            if (item.dwType == 4 and idata.item_location == 3) {
                if (ctx.cube_count < ctx.cube_items.len) {
                    ctx.cube_items[ctx.cube_count] = types.CubeItem{
                        .unit = item,
                        .data = idata,
                        .code = d2.getItemCode(item.dwTxtFileNo),
                        .class_id = item.dwTxtFileNo,
                        .item_type = d2.getItemType(item.dwTxtFileNo),
                        .quality = idata.dwQuality,
                        .ilvl = idata.dwItemLevel,
                        .flags = idata.dwItemFlags,
                        .file_index = idata.dwFileIndex,
                        .unit_id = item.dwUnitId,
                    };
                    ctx.cube_count += 1;
                } else {
                    return false;
                }
            }
            curr = idata.pNextItem;
        } else {
            break;
        }
    }

    return true;
}

/// Main C2S Packet 0x4F PRE-execution callback (handles custom recipes & prepares EBUG candidate)
pub fn onCubePacketPre(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) i32 {
    defer logger.flushLogBuffer();

    // Packet 0x4F is strictly 7 bytes in 1.14d Game.exe
    if (pGame <= 0x10000 or pPlayer <= 0x10000 or pPacket <= 0x10000 or nPacketLen != 7) return 0;

    const pPktBytes: [*]const u8 = @ptrFromInt(pPacket);
    if (pPktBytes[0] != 0x4F) return 0;

    // Action word at pPacket+1 (0x0018 is the Transmute button in Horadric Cube)
    const action: u16 = @as(u16, pPktBytes[1]) | (@as(u16, pPktBytes[2]) << 8);
    if (action != 0x0018) return 0;

    lockState();
    defer unlockState();

    // Hot-reload config at most once every CONFIG_RELOAD_INTERVAL_MS.
    const now_tick = GetTickCount();
    if (now_tick -% g_last_config_tick >= CONFIG_RELOAD_INTERVAL_MS) {
        g_config = cfg.Config.load();
        g_last_config_tick = now_tick;
        warnIfConfigConflict(&g_config);
    }
    if (!g_config.enabled) {
        ebug_socket.clearCandidate(pGame, pPlayer);
        return 0;
    }

    // Clear any stale EBUG candidate for this (pGame, pPlayer) before dispatching
    ebug_socket.clearCandidate(pGame, pPlayer);

    var ctx: types.RecipeContext = undefined;
    if (!scanCube(pGame, pPlayer, &ctx)) return 0;

    // =========================================================================
    // Recipe Pipeline Pre-Dispatcher
    // =========================================================================

    // 1. Unique Maximize Recipe (default: Unique + SOJ + wms)
    if (g_config.unique_maximize.enabled) {
        if (unique_maximize.tryMatch(&ctx, &g_config.unique_maximize)) |match| {
            if (unique_maximize.execute(&ctx, match, g_config.debug_log)) {
                return 1;
            }
        }
    }

    // 2. Unique Reroll Recipe (default: Unique + r26 + yps)
    if (g_config.unique_reroll.enabled) {
        if (unique_reroll.tryMatch(&ctx, &g_config.unique_reroll)) |match| {
            if (unique_reroll.execute(&ctx, match, g_config.debug_log)) {
                return 1;
            }
        }
    }

    // 3. Aura Recipes 1~4 (default: Gear + r26/r28/r30/r31 + wms)
    for (&g_config.aura_recipes, 0..) |*rcfg, idx| {
        if (rcfg.enabled) {
            if (add_aura.tryMatch(&ctx, rcfg)) |match| {
                if (add_aura.execute(&ctx, match, rcfg, idx + 1)) {
                    return 1;
                }
            }
        }
    }

    // 4. Record per-(pGame, pPlayer) EBUG candidate before native Blizzard 0x0054C7C0 runs
    if (g_config.ebug_socket.enabled) {
        ebug_socket.checkCandidate(&ctx);
    }

    return 0;
}

/// Main C2S Packet 0x4F POST-execution callback (runs after native 0x0054C7C0 completes)
pub fn onCubePacketPost(pGame: usize, pPlayer: usize) callconv(.c) void {
    defer logger.flushLogBuffer();
    if (pGame <= 0x10000 or pPlayer <= 0x10000) return;

    lockState();
    defer unlockState();

    if (!g_config.enabled or !g_config.ebug_socket.enabled) {
        ebug_socket.clearCandidate(pGame, pPlayer);
        return;
    }

    ebug_socket.postProcess(pGame, pPlayer);
}

test {
    _ = prng;
    _ = logger;
    _ = cfg;
    _ = d2;
    _ = types;
    _ = unique_data;
    _ = unique_maximize;
    _ = unique_reroll;
    _ = add_aura;
    _ = ebug_socket;
}
