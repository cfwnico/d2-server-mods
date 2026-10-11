const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");

pub var g_config: cfg.Config = cfg.Config{};

pub const QUEST_A5Q1: u32 = 0x23; // Act 5 Quest 1: Siege on Harrogath (Shenk / Larzuk)
pub const QFLAG_SHENK_KILLED: u32 = 0; // Bit 0: Shenk the Overseer killed
pub const QFLAG_SOCKET_REWARD: u32 = 1; // Bit 1: Larzuk socket reward available

fn getPlayerName(pPlayer: *d2.UnitAny) []const u8 {
    if (pPlayer.pPlayerData) |pData| {
        return std.mem.sliceTo(&pData.szName, 0);
    }
    return "Unknown";
}

/// Called during player join at 0x0052D5E1 before quest info packet is dispatched.
/// If in Hell (or mod enabled for all difficulties) and Shenk has been defeated,
/// ensures Bit 1 (socket reward available) is set to 1 so the client UI displays
/// the "Add Sockets" option upon interaction.
pub fn onPlayerJoin(pGame: *d2.D2GameStrc, pPlayer: *d2.UnitAny) callconv(.c) void {
    if (!g_config.enabled) return;

    // Check difficulty gate
    if (g_config.hell_only and pGame.nDifficulty != 2) {
        return;
    }

    const pQuestData = d2.getQuestDataForGame(pGame, pPlayer) orelse return;

    // Check Shenk kill prerequisite
    if (g_config.require_shenk_kill) {
        const killed = d2.testQuestBit(pQuestData, QUEST_A5Q1, QFLAG_SHENK_KILLED);
        if (killed == 0) {
            // Player hasn't killed Shenk in this difficulty yet
            return;
        }
    }

    // Check if socket reward flag is already active
    const has_reward = d2.testQuestBit(pQuestData, QUEST_A5Q1, QFLAG_SOCKET_REWARD);
    if (has_reward == 0) {
        // Unlock / restore socket reward for Hell difficulty
        d2.setQuestBit(pQuestData, QUEST_A5Q1, QFLAG_SOCKET_REWARD);

        if (g_config.log_verbose) {
            const name = getPlayerName(pPlayer);
            logger.logMsg("Player '{s}' joined Hell game: Restored Larzuk socket reward (Bit 1 = 1)\n", .{name});
        }
    } else {
        if (g_config.log_verbose) {
            const name = getPlayerName(pPlayer);
            logger.logMsg("Player '{s}' joined Hell game: Larzuk socket reward already active (Bit 1 = 1)\n", .{name});
        }
    }
}

/// Called when player completes a socket action with Larzuk at 0x0057A477.
/// In Hell difficulty: directly preserves Bit 0 = 1 (Shenk killed) and Bit 1 = 1 (Reward available),
/// and syncs Packet 0x53 to the client, achieving infinite repeatable socketing while completely
/// avoiding Blizzard's redundant line 750 session-state assertion.
/// In Normal/Nightmare: passes through to original 0x005877c0 to maintain vanilla one-time rules.
pub fn onLarzukSocketReward(pGame: *d2.D2GameStrc, pPlayer: *d2.UnitAny) callconv(.c) void {
    if (!g_config.enabled or (g_config.hell_only and pGame.nDifficulty != 2)) {
        // In Normal/Nightmare or if mod disabled: execute vanilla reward consumption
        d2.consumeQuestReward(pGame, pPlayer);
        return;
    }

    // Hell difficulty infinite socketing:
    // Maintain Shenk killed (Bit 0 = 1) and keep reward available (Bit 1 = 1)
    const pQuestData = d2.getQuestDataForGame(pGame, pPlayer);
    if (pQuestData) |qdata| {
        d2.setQuestBit(qdata, QUEST_A5Q1, QFLAG_SHENK_KILLED);
        d2.setQuestBit(qdata, QUEST_A5Q1, QFLAG_SOCKET_REWARD);
    }

    if (g_config.log_verbose) {
        const name = getPlayerName(pPlayer);
        logger.logMsg("Player '{s}' socketed an item in Hell: Reward preserved (Bit 1 = 1)!\n", .{name});
    }
}

/// Called at 0x0057A2F7 and 0x0057A34F instead of Blizzard's 0x00563C00 (DropItemAtPlayerCoords).
/// In vanilla 1.14d Game.exe, if an item is rejected (e.g. already socketed, invalid item, etc.),
/// Blizzard calls 0x00563C00 to throw the item onto the ground. In Harrogath (town), dropping an item
/// triggers client assertion line 316 (0x6FB55ADB: "Unable to find room for unit...").
/// This safe handler removes the item from the trade node, resets its location to inventory (0),
/// and puts it back into the player's inventory via 0x00560200, completely eliminating the crash!
pub fn safeReturnTradeItem(pGame: *d2.D2GameStrc, pPlayer: *d2.UnitAny, dwItemId: u32) callconv(.c) void {
    const pItem = d2.getUnit(pGame, 4, dwItemId) orelse {
        logger.logMsg("safeReturnTradeItem: Item unit {d} not found in game\n", .{dwItemId});
        return;
    };

    // 1. Remove item from trade window node
    d2.removeItemFromTradeNode(pGame, pItem, pPlayer);

    // 2. Set item location back to inventory (0)
    d2.setItemLocation(pItem, 0);

    // 3. Put item back into player's inventory
    const success = d2.putItemInInventory(pGame, pPlayer, dwItemId);

    if (g_config.log_verbose) {
        const name = getPlayerName(pPlayer);
        logger.logMsg("Player '{s}': Safely returned item {d} to inventory (success={d}, prevented town ground drop crash)\n", .{
            name,
            dwItemId,
            @as(u32, if (success) 1 else 0),
        });
    }
}
