const std = @import("std");
const win = std.os.windows;
const d2 = @import("../d2engine.zig");
const types = @import("../recipe_types.zig");
const cfg = @import("../config.zig");

extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

var g_seed_counter: u32 = 0x12345678;

/// Check if a unique item is a quest item to be excluded
pub fn isQuestItem(classId: u32, fileIndex: u32) bool {
    // Unique quest item indices in UniqueItems.txt:
    // 123: vip (Amulet of the Viper)
    // 124: msf (Staff of Kings)
    // 125: hst (Horadric Staff)
    // 126: hfh (Hell Forge Hammer)
    // 127: qf1 (Khalim's Flail)
    // 128: qf2 (Super Khalim's Flail)
    if (fileIndex >= 123 and fileIndex <= 128) return true;

    // Horadric Cube itself (box = classId 549)
    if (classId == 549) return true;

    return false;
}

pub const SocketRange = struct {
    min: u32,
    max: u32,
};

/// Get the variable socket range [min, max] for naturally variable-socket uniques
pub fn getVariableSocketsRange(fileIndex: u32) ?SocketRange {
    return switch (fileIndex) {
        290 => .{ .min = 1, .max = 2 }, // Djinnslayer (1~2)
        298 => .{ .min = 1, .max = 3 }, // Tomb Reaver (1~3)
        313 => .{ .min = 3, .max = 5 }, // Runemaster (3~5)
        344 => .{ .min = 1, .max = 2 }, // Crown of Ages (1~2)
        371 => .{ .min = 1, .max = 3 }, // Heaven's Light (1~3)
        379 => .{ .min = 1, .max = 2 }, // Giantskull (1~2)
        390 => .{ .min = 1, .max = 3 }, // Headhunter's Glory (1~3)
        else => null,
    };
}

/// Get the naturally fixed socket count for fixed-socket uniques
pub fn getFixedSockets(fileIndex: u32) ?u32 {
    return switch (fileIndex) {
        157 => 2, // Blade of Ali Baba (2)
        175 => 3, // Hone Sundan (3)
        192 => 2, // Whichwild String (2)
        213 => 2, // Spiritforge (2)
        221 => 3, // Black Hades (3)
        225 => 2, // Mosers Blessed Circle (2)
        328 => 2, // Hellrack (2)
        363 => 1, // Spike Thorn (1)
        387 => 2, // Bonehew (2)
        else => null,
    };
}

pub const MatchResult = struct {
    pUnique: *d2.UnitAny,
    pInput1: *d2.UnitAny,
    pInput2: ?*d2.UnitAny,
};

/// Check if the cube items match the Unique Reroll recipe
pub fn tryMatch(ctx: *const types.RecipeContext, ur_cfg: *const cfg.UniqueRerollConfig) ?MatchResult {
    const expected_count: usize = if (ur_cfg.has_input2) 3 else 2;
    if (ctx.cube_count != expected_count) return null;

    var pUnique: ?*d2.UnitAny = null;
    var pInput1: ?*d2.UnitAny = null;
    var pInput2: ?*d2.UnitAny = null;
    var matched_in1 = false;
    var matched_in2 = false;

    for (ctx.cube_items[0..expected_count]) |item| {
        if (item.quality == 7 and !isQuestItem(item.class_id, item.data.dwFileIndex) and pUnique == null) {
            pUnique = item.unit;
        } else if (!matched_in1 and item.code == ur_cfg.input1_code) {
            matched_in1 = true;
            pInput1 = item.unit;
        } else if (ur_cfg.has_input2 and !matched_in2 and item.code == ur_cfg.input2_code) {
            matched_in2 = true;
            pInput2 = item.unit;
        } else {
            return null;
        }
    }

    if (pUnique == null or pInput1 == null or (ur_cfg.has_input2 and pInput2 == null)) {
        return null;
    }

    return MatchResult{
        .pUnique = pUnique.?,
        .pInput1 = pInput1.?,
        .pInput2 = pInput2,
    };
}

const dispatcher = @import("../dispatcher.zig");

/// Execute the Unique Reroll process
pub fn execute(ctx: *const types.RecipeContext, match: MatchResult, debug_log: bool) bool {
    const oldItem = match.pUnique;
    const oldData: *d2.ItemData = @ptrCast(@alignCast(oldItem.pUnitData.?));

    const dwFileIndex = oldData.dwFileIndex;
    const dwTxtFileNo = oldItem.dwTxtFileNo;
    const dwItemLevel = oldData.dwItemLevel;
    const bEthereal = (oldData.dwItemFlags & 0x00400000) != 0;
    const bPersonalized = (oldData.dwItemFlags & 0x00000100) != 0;
    const szPlayerName = oldData.szPlayerName;
    const wItemFormat = oldData.wItemFormat;

    const oldSockets = d2.getUnitStat(oldItem, 194, 0);
    const oldMaxDur = d2.getUnitStat(oldItem, 73, 0);

    // Collect all socketed gems/runes/jewels from old item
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
                const gData: *d2.ItemData = @ptrCast(@alignCast(gemData));
                gem_curr = gData.pNextItem;
            } else break;
        }
    }

    const var_socket_range = getVariableSocketsRange(dwFileIndex);
    const fixed_sockets = getFixedSockets(dwFileIndex);

    if (debug_log) {
        dispatcher.logMsg("Triggering Unique Reroll: FileIndex={d}, TxtFileNo={d}, ilvl={d}, Ethereal={}, Sockets={d}, Gems={d}\n", .{
            dwFileIndex,
            dwTxtFileNo,
            dwItemLevel,
            bEthereal,
            oldSockets,
            gem_count,
        });
    }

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

    // Dynamic orthogonal seeds: advance the Weyl counter twice with different constants
    // so nInitSeed and nModSeed are decorrelated even when GetTickCount returns the
    // same value within the same millisecond (e.g., rapid consecutive re-rolls).
    g_seed_counter +%= 0x9E3779B9; // Weyl step 1 (golden ratio)
    const t_now = GetTickCount();
    gen.nInitSeed = @as(i32, @bitCast(t_now ^ g_seed_counter));
    g_seed_counter +%= 0x6C62272D; // Weyl step 2 (independent constant, decorrelated from step 1)
    gen.nModSeed = @as(i32, @bitCast(t_now ^ g_seed_counter));

    // Identified
    gen.eItemFlag |= 0x00000010;

    if (bEthereal) {
        gen.eItemFlag |= 0x00400000;
    }
    if (bPersonalized) {
        gen.eItemFlag |= 0x00000100;
        @memcpy(&gen.szCustomName, &szPlayerName);
    }

    const pNewItem = d2.spawnItemWithStruct(@ptrFromInt(ctx.pGame), &gen);
    if (pNewItem == null) {
        dispatcher.logMsg("ERROR: spawnItemWithStruct returned null for Unique fileIndex={d}!\n", .{dwFileIndex});
        return false;
    }

    const newItem = pNewItem.?;
    const newData: *d2.ItemData = @ptrCast(@alignCast(newItem.pUnitData.?));

    newData.dwItemLevel = dwItemLevel;
    newData.dwItemFlags |= 0x00000010;
    if (bEthereal) {
        newData.dwItemFlags |= 0x00400000;
    } else {
        newData.dwItemFlags &= ~@as(u32, 0x00400000);
    }
    if (bPersonalized) {
        newData.dwItemFlags |= 0x00000100;
        newData.szPlayerName = szPlayerName;
    }

    // Sockets & Socketed Items
    var targetSockets: u32 = 0;

    if (var_socket_range) |range| {
        const count = range.max - range.min + 1;
        g_seed_counter +%= 0x9E3779B9; // Weyl step 3 (decorrelated from nInitSeed and nModSeed)
        const seed_mix = t_now ^ g_seed_counter;
        targetSockets = range.min + (seed_mix % count);
    } else if (fixed_sockets) |fixed_cnt| {
        targetSockets = fixed_cnt;
    } else if (oldSockets > 0) {
        targetSockets = oldSockets;
    }

    if (targetSockets > 0) {
        d2.setItemSockets(newItem, targetSockets);
        newData.dwItemFlags |= 0x00000800; // ITEMFLAG_SOCKETED
        if (newItem.pInventory == null) {
            _ = d2.createInventory(null, newItem);
        }
    } else {
        newData.dwItemFlags &= ~@as(u32, 0x00000800);
    }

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
        const gemData: *d2.ItemData = @ptrCast(@alignCast(gem.pUnitData.?));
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

    // Insert new item to Cube (Page 3) FIRST, before consuming any ingredients.
    // This ensures that if insertion fails, the old unique item and catalysts are
    // still intact and the player suffers no item loss.
    d2.setItemPage(newItem, 3);
    const syncRet = d2.insertItemToInventory(@ptrFromInt(ctx.pGame), ctx.player_unit, newItem.dwUnitId);
    if (syncRet == 0) {
        // Insertion failed: free the newly spawned item and abort.
        // Old unique item and inputs are untouched.
        d2.removeItemAndFree(@ptrFromInt(ctx.pGame), newItem);
        return false;
    }

    // Insertion succeeded: now safely remove and free old item and inputs.
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, oldItem);
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, match.pInput1);
    if (match.pInput2) |in2| {
        d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, in2);
    }

    // Green announcement
    var msg_buf: [128]u8 = undefined;
    const item_name = d2.getUniqueItemName(dwFileIndex) orelse "Unique Item";
    const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] Successfully rerolled {s}!", .{item_name}) catch "[Cube Enhance] Successfully rerolled Unique Item!";
    d2.sendServerMessage(ctx.pPlayer, msg, 0x02);

    if (debug_log) {
        dispatcher.logMsg("Unique Reroll SUCCESS: {s} (TargetSockets={d}, RetainedGems={d})\n", .{
            item_name,
            targetSockets,
            keep_gems_count,
        });
    }

    return true;
}
