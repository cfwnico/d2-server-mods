const std = @import("std");
const d2 = @import("../d2engine.zig");
const types = @import("../recipe_types.zig");
const cfg = @import("../config.zig");
const dispatcher = @import("../dispatcher.zig");

pub const Candidate = struct {
    pUnit: *d2.UnitAny,
    unit_id: u32,
    old_def: u32,
};

/// Scan the cube for an Ethereal, Normal-quality, 0-socket item that has Defense (Body Armor, Shield, Helm)
pub fn findEbugCandidate(ctx: *const types.RecipeContext) ?Candidate {
    for (ctx.cube_items[0..ctx.cube_count]) |*item| {
        // Must be strictly Normal quality (2). Superior (3), low-quality (1), magic/rare/unique are excluded!
        if (item.quality != 2) continue;

        // Must have NO existing sockets
        const sockets = d2.getUnitStat(item.unit, 194, 0);
        if (sockets > 0) continue;
        if ((item.data.dwItemFlags & 0x00000800) != 0) continue; // ITEMFLAG_SOCKETED

        // Must be Ethereal (0x00400000)
        if ((item.data.dwItemFlags & 0x00400000) == 0) continue;

        // Must have defense stat 31
        const def = d2.getUnitStat(item.unit, 31, 0);
        if (def == 0) continue;

        // Must be Body Armor, Shield, or Helm
        const cid = item.class_id;
        if (types.RecipeContext.isBodyArmor(cid) or
            types.RecipeContext.isShield(cid) or
            types.RecipeContext.isHelm(cid))
        {
            return Candidate{
                .pUnit = item.unit,
                .unit_id = item.unit.dwUnitId,
                .old_def = def,
            };
        }
    }
    return null;
}

/// After native engine executes, check if the candidate was socketed and apply the 1.11 +50% Def bug
pub fn postProcessEbug(
    pGame: usize,
    pPlayer: usize,
    pPlayerUnit: *d2.UnitAny,
    candidate: Candidate,
    debug_log: bool,
) void {
    _ = pGame;
    // Verify item is still in player's inventory
    const pInv = pPlayerUnit.pInventory orelse return;
    var curr = pInv.pFirstItem;
    var found_item: ?*d2.UnitAny = null;
    var safety: usize = 0;
    while (curr) |item| : (safety += 1) {
        if (safety > 512) break;
        if (item.dwType == 4 and item.dwUnitId == candidate.unit_id) {
            found_item = item;
            break;
        }
        if (item.pUnitData) |data| {
            const idata: *d2.ItemData = @ptrCast(@alignCast(data));
            curr = idata.pNextItem;
        } else {
            break;
        }
    }

    const pTarget = found_item orelse return;

    // Check if the item now has sockets (meaning the native socketing recipe succeeded)
    const new_sockets = d2.getUnitStat(pTarget, 194, 0);
    if (new_sockets == 0) {
        // Native engine did not socket this item (e.g. invalid runes/gem combination)
        return;
    }

    // THE 1.11 EBUG: Multiply defense by 1.5 (+50%)!
    const old_def = candidate.old_def;
    const new_def = old_def * 150 / 100;
    d2.setUnitStat(pTarget, 31, new_def, 0);

    // Recalculate item stats / requirements
    d2.recalculateItem(pTarget);

    // Instant zero-desync client refresh (Packet 0x9D remove followed by Packet 0x9C add)
    d2.refreshItemClient(pPlayerUnit, pTarget);

    // Send announcement message to player
    var msg_buf: [128]u8 = undefined;
    const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] 1.11 EBUG Sockets: {d} Sockets, Defense {d} -> {d} (+50%)!", .{
        new_sockets,
        old_def,
        new_def,
    }) catch "[Cube Enhance] 1.11 EBUG Sockets applied (+50% Def)!";
    d2.sendServerMessage(pPlayer, msg, 0x02); // Green

    if (debug_log) {
        dispatcher.logMsg("1.11 EBUG SUCCESS: Sockets={d}, Def={d}->{d} (+50%)\n", .{
            new_sockets,
            old_def,
            new_def,
        });
    }
}
