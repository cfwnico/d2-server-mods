const std = @import("std");
const d2 = @import("../d2engine.zig");
const types = @import("../recipe_types.zig");
const cfg = @import("../config.zig");
const logger = @import("../logger.zig");
const prng = @import("../prng.zig");
const unique_data = @import("unique_data.zig");

extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

var g_rng: prng.Prng = .{ .state = 0x12345678 };

pub const MatchItem = struct {
    code: u32,
    item_type: i16,
    quality: u32,
    file_index: u32,
    identified: bool,
};

pub const MatchIndices = struct {
    target_idx: usize,
    input1_idx: usize,
    input2_idx: ?usize,
};

/// Pure two-pass matcher for Unique Reroll (matches catalysts first, then non-quest Unique target).
pub fn matchRecipeIndices(items: []const MatchItem, ur_cfg: *const cfg.UniqueRerollConfig) ?MatchIndices {
    if (!ur_cfg.input1.isEnabled()) return null;
    const has_in2 = ur_cfg.input2.isEnabled();
    const expected_count: usize = if (has_in2) 3 else 2;
    if (items.len != expected_count) return null;

    var in1_idx: ?usize = null;
    var in2_idx: ?usize = null;

    for (items, 0..) |item, idx| {
        if (in1_idx == null and ur_cfg.input1.matchesItem(item.code, item.quality, item.file_index, item.identified)) {
            in1_idx = idx;
            continue;
        }
        if (has_in2 and in2_idx == null and ur_cfg.input2.matchesItem(item.code, item.quality, item.file_index, item.identified)) {
            in2_idx = idx;
            continue;
        }
    }

    if (in1_idx == null or (has_in2 and in2_idx == null)) return null;

    var target_idx: ?usize = null;
    for (items, 0..) |item, idx| {
        if (idx == in1_idx.? or (in2_idx != null and idx == in2_idx.?)) continue;
        if (item.quality == 7 and !types.RecipeContext.isQuestItem(item.code, item.item_type) and target_idx == null) {
            target_idx = idx;
        } else {
            return null;
        }
    }

    if (target_idx == null) return null;

    return MatchIndices{
        .target_idx = target_idx.?,
        .input1_idx = in1_idx.?,
        .input2_idx = in2_idx,
    };
}

pub const MatchResult = struct {
    target_idx: usize,
    pUnique: *d2.UnitAny,
    pInput1: *d2.UnitAny,
    pInput2: ?*d2.UnitAny,
};

/// Check if the cube items match the Unique Reroll recipe
pub fn tryMatch(ctx: *const types.RecipeContext, ur_cfg: *const cfg.UniqueRerollConfig) ?MatchResult {
    if (ctx.cube_count == 0 or ctx.cube_count > 3) return null;

    var items: [3]MatchItem = undefined;
    for (ctx.cube_items[0..ctx.cube_count], 0..) |it, i| {
        items[i] = .{
            .code = it.code,
            .item_type = it.item_type,
            .quality = it.quality,
            .file_index = it.file_index,
            .identified = it.isIdentified(),
        };
    }

    const m = matchRecipeIndices(items[0..ctx.cube_count], ur_cfg) orelse return null;
    return MatchResult{
        .target_idx = m.target_idx,
        .pUnique = ctx.cube_items[m.target_idx].unit,
        .pInput1 = ctx.cube_items[m.input1_idx].unit,
        .pInput2 = if (m.input2_idx) |idx| ctx.cube_items[idx].unit else null,
    };
}

/// Execute the Unique Reroll process with atomic rollback safety:
/// Never detaches or frees socketed gems from `oldItem` until `newItem` is safely inserted into the cube.
pub fn execute(ctx: *const types.RecipeContext, match: MatchResult, debug_log: bool) bool {
    const target_snap = ctx.cube_items[match.target_idx];
    const oldItem = match.pUnique;
    const oldData = target_snap.data;

    // Require the target Unique item to be identified first (matches README & Unique Maximize)
    if (!target_snap.isIdentified()) {
        d2.sendServerMessage(ctx.pPlayer, "[Cube Enhance] Please identify the item first!", 0x01);
        if (debug_log) {
            logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Reroll REJECTED: Unidentified item (dwFileIndex={d})\n", .{target_snap.file_index});
        }
        return true;
    }

    const dwFileIndex = target_snap.file_index;
    const dwTxtFileNo = target_snap.class_id;
    const dwItemLevel = target_snap.ilvl;
    const bEthereal = target_snap.isEthereal();
    const bPersonalized = (target_snap.flags & d2.ITEMFLAG_PERSONALIZED) != 0;
    const szPlayerName = oldData.szPlayerName;
    const wItemFormat = oldData.wItemFormat;

    const oldSockets = d2.getUnitStat(oldItem, 194, 0);
    const oldMaxDur = d2.getUnitStat(oldItem, 73, 0);

    // Collect pointers to socketed gems/runes/jewels WITHOUT modifying oldItem yet
    var socketed_gems: [6]*d2.UnitAny = undefined;
    var gem_count: usize = 0;
    if (oldItem.pInventory) |itemInv| {
        var gem_curr = itemInv.pFirstItem;
        var gem_safety: usize = 0;
        while (gem_curr) |gem| : (gem_safety += 1) {
            if (gem_safety > 16) break;
            if (gem_count < 6) {
                socketed_gems[gem_count] = gem;
                gem_count += 1;
            }
            if (gem.pUnitData) |gemData| {
                if (@intFromPtr(gemData) <= 0x10000) break;
                const gData: *d2.ItemData = @ptrCast(@alignCast(gemData));
                gem_curr = gData.pNextItem;
            } else break;
        }
    }

    const var_socket_range = unique_data.getVariableSocketsRange(dwFileIndex);
    const fixed_sockets = unique_data.getFixedSockets(dwFileIndex);

    // Generate brand new Unique instance using Blizzard's ItemGenerationData
    var gen = std.mem.zeroes(d2.ItemGenerationData);
    gen.pGame = @ptrFromInt(ctx.pGame);
    gen.nItemLevel = @as(i32, @bitCast(dwItemLevel));
    gen.nItemClassId = @as(i32, @bitCast(dwTxtFileNo));
    gen.dwMode = 4; // ITEMMODE_CURSOR
    gen.usually_one = 1;
    gen.wItemFormat = if (wItemFormat != 0) wItemFormat else 0x65;
    gen.somethingCustom = 1;
    gen.eQuality = 7; // Unique
    gen.dwFileIndex = dwFileIndex;

    if (oldMaxDur > 0) {
        gen.durability = oldMaxDur;
        gen.maxDurability = oldMaxDur;
    }

    const t_now = GetTickCount();
    gen.nInitSeed = @as(i32, @bitCast(g_rng.next(target_snap.unit_id, t_now)));
    gen.nModSeed = @as(i32, @bitCast(g_rng.next(dwFileIndex ^ 0xA5A5, t_now)));

    gen.eItemFlag |= d2.ITEMFLAG_IDENTIFIED;
    if (bEthereal) {
        gen.eItemFlag |= d2.ITEMFLAG_ETHEREAL;
    }
    if (bPersonalized) {
        gen.eItemFlag |= d2.ITEMFLAG_PERSONALIZED;
        @memcpy(&gen.szCustomName, &szPlayerName);
    }

    const pNewItem = d2.spawnItemWithStruct(@ptrFromInt(ctx.pGame), &gen);
    if (pNewItem == null) {
        logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Reroll ERROR: spawnItemWithStruct returned null (fileIndex={d})\n", .{dwFileIndex});
        return false;
    }

    const newItem = pNewItem.?;
    const newDataRaw = newItem.pUnitData orelse {
        d2.removeItemAndFree(@ptrFromInt(ctx.pGame), newItem);
        return false;
    };
    const newData: *d2.ItemData = @ptrCast(@alignCast(newDataRaw));

    newData.dwItemLevel = dwItemLevel;
    newData.dwItemFlags |= d2.ITEMFLAG_IDENTIFIED;
    if (bEthereal) {
        newData.dwItemFlags |= d2.ITEMFLAG_ETHEREAL;
    } else {
        newData.dwItemFlags &= ~d2.ITEMFLAG_ETHEREAL;
    }
    if (bPersonalized) {
        newData.dwItemFlags |= d2.ITEMFLAG_PERSONALIZED;
        newData.szPlayerName = szPlayerName;
    }

    // Determine target socket count
    var targetSockets: u32 = 0;
    if (var_socket_range) |range| {
        targetSockets = g_rng.nextInRange(range.min, range.max, target_snap.unit_id ^ dwFileIndex, t_now);
    } else if (fixed_sockets) |fixed_cnt| {
        targetSockets = fixed_cnt;
    } else if (oldSockets > 0) {
        targetSockets = oldSockets;
    }

    if (targetSockets > 0) {
        d2.setItemSockets(newItem, targetSockets);
        newData.dwItemFlags |= d2.ITEMFLAG_SOCKETED;
        if (newItem.pInventory == null) {
            if (d2.createInventory(null, newItem) == null) {
                // Allocation failed BEFORE touching oldItem or its gems: safe full abort.
                d2.removeItemAndFree(@ptrFromInt(ctx.pGame), newItem);
                logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Reroll ERROR: createInventory failed (fileIndex={d}), old item & gems preserved\n", .{dwFileIndex});
                d2.sendServerMessage(ctx.pPlayer, "[Cube Enhance] Failed to allocate sockets; items untouched.", 0x01);
                return true;
            }
        }
    } else {
        newData.dwItemFlags &= ~d2.ITEMFLAG_SOCKETED;
    }

    // STEP 1: Transfer retained socketed gems to newItem (newItem & its inventory are verified valid).
    const keep_gems_count = @min(gem_count, @as(usize, targetSockets));
    if (oldItem.pInventory) |oldInv| {
        oldInv.pFirstItem = null;
        oldInv.pLastItem = null;
        oldInv.dwItemCount = 0;
    }

    if (gem_count > keep_gems_count) {
        for (socketed_gems[keep_gems_count..gem_count]) |excessGem| {
            d2.removeItemAndFree(@ptrFromInt(ctx.pGame), excessGem);
        }
    }

    var gi: usize = 0;
    while (gi < keep_gems_count) : (gi += 1) {
        const gem = socketed_gems[gi];
        const gemDataRaw = gem.pUnitData orelse continue;
        const gemData: *d2.ItemData = @ptrCast(@alignCast(gemDataRaw));
        gemData.pOwnerInventory = null;
        gemData.pPrevItem = null;
        gemData.pNextItem = null;

        if (newItem.pInventory) |newInv| {
            _ = d2.addSocketItem(newInv, gem);
            d2.addStatsFromSocketItem(@ptrFromInt(ctx.pGame), gem, newItem);
            d2.setUnitMode(gem, 6); // ITEMMODE_SOCKET
        }
    }
    if (keep_gems_count > 0) {
        d2.recalculateItem(newItem);
    }

    // STEP 2: Remove old item and catalysts FIRST so the 3x4 Cube is completely empty —
    // guaranteeing even 2x3 armors and 2x4 polearms/bows fit cleanly back inside the Cube
    // even when the player's main inventory is completely full of charms.
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, oldItem);
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, match.pInput1);
    if (match.pInput2) |in2| {
        d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, in2);
    }

    // STEP 3: Insert newItem (with gems already attached) into the now-empty Cube (Page 3).
    d2.setItemPage(newItem, 3);
    const syncRet = d2.insertItemToInventory(@ptrFromInt(ctx.pGame), ctx.player_unit, newItem.dwUnitId);
    if (syncRet == 0) {
        // Last-resort safety net: drop near player so rerolled unique + gems are never lost.
        d2.dropItemToGround(@ptrFromInt(ctx.pGame), newItem);
        logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Reroll WARNING: insertItemToInventory failed into empty cube (fileIndex={d}), dropped on ground\n", .{dwFileIndex});
    }

    d2.playCubeSound(ctx.player_unit);

    var msg_buf: [128]u8 = undefined;
    const item_name = d2.getUniqueItemName(dwFileIndex) orelse "Unique Item";
    const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] Successfully rerolled {s}!", .{item_name}) catch "[Cube Enhance] Successfully rerolled Unique Item!";
    d2.sendServerMessage(ctx.pPlayer, msg, 0x02);

    logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Reroll: item='{s}' (OldGUID={d}->NewGUID={d}, Sockets={d}, RetainedGems={d})\n", .{
        item_name,
        target_snap.unit_id,
        newItem.dwUnitId,
        targetSockets,
        keep_gems_count,
    });

    return true;
}

test "unique_reroll matcher supports optional Input2 and excludes quest items" {
    const r26 = cfg.parseCode("r26");
    const yps = cfg.parseCode("yps");
    const uap = cfg.parseCode("uap");
    const leg = cfg.parseCode("leg");

    const ur_cfg = cfg.UniqueRerollConfig{}; // r26 + yps
    const items = [_]MatchItem{
        .{ .code = r26, .item_type = 74, .quality = 2, .file_index = 0, .identified = true },
        .{ .code = uap, .item_type = 37, .quality = 7, .file_index = 249, .identified = true },
        .{ .code = yps, .item_type = 76, .quality = 2, .file_index = 0, .identified = true },
    };
    const m = matchRecipeIndices(&items, &ur_cfg).?;
    try std.testing.expectEqual(@as(usize, 1), m.target_idx);
    try std.testing.expectEqual(@as(usize, 0), m.input1_idx);
    try std.testing.expectEqual(@as(?usize, 2), m.input2_idx);

    // Quest item rejected
    const quest_items = [_]MatchItem{
        .{ .code = r26, .item_type = 74, .quality = 2, .file_index = 0, .identified = true },
        .{ .code = leg, .item_type = 28, .quality = 7, .file_index = 0, .identified = true },
        .{ .code = yps, .item_type = 76, .quality = 2, .file_index = 0, .identified = true },
    };
    try std.testing.expect(matchRecipeIndices(&quest_items, &ur_cfg) == null);

    // Optional Input2 disabled (2-item recipe)
    var two_item_cfg = cfg.UniqueRerollConfig{};
    two_item_cfg.input2 = cfg.CatalystSpec.fromStr("none");
    const two_items = [_]MatchItem{
        .{ .code = r26, .item_type = 74, .quality = 2, .file_index = 0, .identified = true },
        .{ .code = uap, .item_type = 37, .quality = 7, .file_index = 249, .identified = true },
    };
    const m2 = matchRecipeIndices(&two_items, &two_item_cfg).?;
    try std.testing.expectEqual(@as(usize, 1), m2.target_idx);
    try std.testing.expect(m2.input2_idx == null);
}
