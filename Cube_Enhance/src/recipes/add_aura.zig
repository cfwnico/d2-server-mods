const std = @import("std");
const win = std.os.windows;
const d2 = @import("../d2engine.zig");
const types = @import("../recipe_types.zig");
const cfg = @import("../config.zig");
const dispatcher = @import("../dispatcher.zig");

extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

var g_aura_seed: u32 = 0x87654321;

pub const MatchResult = struct {
    pTargetItem: *d2.UnitAny,
    pRune: *d2.UnitAny,
    pPotion: *d2.UnitAny,
};

/// Check if the cube items match an Aura recipe
pub fn tryMatch(ctx: *const types.RecipeContext, rcfg: *const cfg.AuraRecipeConfig) ?MatchResult {
    // Exactly 3 items required: 1 equippable gear + 1 rune + 1 potion
    if (ctx.cube_count != 3) return null;

    var pEquip: ?*d2.UnitAny = null;
    var pRune: ?*d2.UnitAny = null;
    var pPotion: ?*d2.UnitAny = null;

    for (ctx.cube_items[0..3]) |item| {
        if (item.code == rcfg.input1_code and pRune == null) {
            pRune = item.unit;
        } else if (item.code == rcfg.input2_code and pPotion == null) {
            pPotion = item.unit;
        } else if (types.RecipeContext.isEquippableAndNotCharm(item.code, item.class_id) and pEquip == null) {
            pEquip = item.unit;
        } else {
            return null;
        }
    }

    if (pEquip == null or pRune == null or pPotion == null) return null;

    return MatchResult{
        .pTargetItem = pEquip.?,
        .pRune = pRune.?,
        .pPotion = pPotion.?,
    };
}

/// Execute the Aura enchantment process
pub fn execute(
    ctx: *const types.RecipeContext,
    match: MatchResult,
    rcfg: *const cfg.AuraRecipeConfig,
    recipe_idx: usize,
    debug_log: bool,
) bool {
    // Generate decorrelated pseudo-random seeds by advancing the Weyl counter twice
    // with different constants, so seed_aura and seed_lvl are independent even when
    // GetTickCount returns the same value within the same millisecond.
    g_aura_seed +%= 0x9E3779B9; // Weyl step 1 (golden ratio)
    const t_now = GetTickCount();
    const seed_aura = t_now ^ g_aura_seed;
    g_aura_seed +%= 0x6C62272D; // Weyl step 2 (independent constant, decorrelated from step 1)
    const seed_lvl = t_now ^ g_aura_seed;

    // Pick aura from pool
    const aura = rcfg.pickAura(seed_aura) orelse return false;

    // Roll aura level in [min_lvl, max_lvl]
    var rolled_lvl: u8 = aura.min_lvl;
    if (aura.max_lvl > aura.min_lvl) {
        const span: u32 = @as(u32, aura.max_lvl - aura.min_lvl + 1);
        rolled_lvl = aura.min_lvl + @as(u8, @truncate(seed_lvl % span));
    }

    const pItem = match.pTargetItem;
    const aura_name = aura.getName();

    if (debug_log) {
        dispatcher.logMsg("Executing Aura Recipe {d}: Skill={d} ({s}), Level={d}, ItemGuid={d}\n", .{
            recipe_idx,
            aura.skill_id,
            aura_name,
            rolled_lvl,
            pItem.dwUnitId,
        });
    }

    // 1. Inject Stat 151 (item_aura) into target item:
    // Writes to 0x40 child StatList (for bitstream serialization, client tooltip & .d2s save)
    // and writes to root StatList (for character equip aura thread resolution).
    _ = d2.setItemAura(pItem, aura.skill_id, rolled_lvl);

    // 2. Safely remove the two catalyst ingredients (Rune & Thawing Potion)
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, match.pRune);
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, match.pPotion);

    // 3. Play Horadric Cube sound
    d2.playCubeSound(ctx.player_unit);

    // 4. Refresh item on client screen (Packet 0x9D remove followed by Packet 0x9C add)
    d2.refreshItemClient(ctx.player_unit, pItem);

    // 5. Send in-game system message (Green color 0x02)
    var msg_buf: [128]u8 = undefined;
    const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] Added Level {d} {s} Aura!", .{
        rolled_lvl,
        aura_name,
    }) catch "[Cube Enhance] Added Aura to item!";
    d2.sendServerMessage(ctx.pPlayer, msg, 0x02);

    if (debug_log) {
        dispatcher.logMsg("Aura Recipe {d} SUCCESS: Added Level {d} {s} Aura to ItemGuid={d}\n", .{
            recipe_idx,
            rolled_lvl,
            aura_name,
            pItem.dwUnitId,
        });
    }

    return true;
}
