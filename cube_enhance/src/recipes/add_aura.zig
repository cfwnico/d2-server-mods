const std = @import("std");
const d2 = @import("../d2engine.zig");
const types = @import("../recipe_types.zig");
const cfg = @import("../config.zig");
const logger = @import("../logger.zig");
const prng = @import("../prng.zig");

extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

var g_rng: prng.Prng = .{ .state = 0x87654321 };

pub const MatchItem = struct {
    code: u32,
    class_id: u32,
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

/// Pure two-pass matcher for Aura Enchant recipes (catalysts first, then single equippable non-charm gear).
pub fn matchRecipeIndices(items: []const MatchItem, rcfg: *const cfg.AuraRecipeConfig) ?MatchIndices {
    if (!rcfg.input1.isEnabled()) return null;
    const has_in2 = rcfg.input2.isEnabled();
    const expected_count: usize = if (has_in2) 3 else 2;
    if (items.len != expected_count) return null;

    var in1_idx: ?usize = null;
    var in2_idx: ?usize = null;

    for (items, 0..) |item, idx| {
        if (in1_idx == null and rcfg.input1.matchesItem(item.code, item.quality, item.file_index, item.identified)) {
            in1_idx = idx;
            continue;
        }
        if (has_in2 and in2_idx == null and rcfg.input2.matchesItem(item.code, item.quality, item.file_index, item.identified)) {
            in2_idx = idx;
            continue;
        }
    }

    if (in1_idx == null or (has_in2 and in2_idx == null)) return null;

    var target_idx: ?usize = null;
    for (items, 0..) |item, idx| {
        if (idx == in1_idx.? or (in2_idx != null and idx == in2_idx.?)) continue;
        if (types.RecipeContext.isEquippableAndNotCharm(item.code, item.class_id, item.item_type) and target_idx == null) {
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
    pTargetItem: *d2.UnitAny,
    pInput1: *d2.UnitAny,
    pInput2: ?*d2.UnitAny,
};

/// Check if the cube items match an Aura recipe
pub fn tryMatch(ctx: *const types.RecipeContext, rcfg: *const cfg.AuraRecipeConfig) ?MatchResult {
    if (ctx.cube_count == 0 or ctx.cube_count > 3) return null;

    var items: [3]MatchItem = undefined;
    for (ctx.cube_items[0..ctx.cube_count], 0..) |it, i| {
        items[i] = .{
            .code = it.code,
            .class_id = it.class_id,
            .item_type = it.item_type,
            .quality = it.quality,
            .file_index = it.file_index,
            .identified = it.isIdentified(),
        };
    }

    const m = matchRecipeIndices(items[0..ctx.cube_count], rcfg) orelse return null;
    return MatchResult{
        .target_idx = m.target_idx,
        .pTargetItem = ctx.cube_items[m.target_idx].unit,
        .pInput1 = ctx.cube_items[m.input1_idx].unit,
        .pInput2 = if (m.input2_idx) |idx| ctx.cube_items[idx].unit else null,
    };
}

/// Execute the Aura enchantment process.
/// Guards against setItemAura failure so high runes are NEVER consumed if StatList injection fails.
pub fn execute(
    ctx: *const types.RecipeContext,
    match: MatchResult,
    rcfg: *const cfg.AuraRecipeConfig,
    recipe_idx: usize,
) bool {
    const target_snap = ctx.cube_items[match.target_idx];
    const t_now = GetTickCount();

    const seed_aura = g_rng.next(target_snap.unit_id, t_now);
    const aura = rcfg.pickAura(seed_aura) orelse {
        logger.logPlayerMsg(ctx.acc, ctx.char_name, "Aura Recipe {d} ABORTED: empty or zero-weight aura pool\n", .{recipe_idx});
        return false;
    };

    const rolled_lvl: u8 = @intCast(g_rng.nextInRange(aura.min_lvl, aura.max_lvl, target_snap.unit_id ^ aura.skill_id, t_now));
    const pItem = match.pTargetItem;
    const aura_name = aura.getName();

    // 1. Inject Stat 151 FIRST and check return value before consuming any high runes!
    if (!d2.setItemAura(pItem, aura.skill_id, rolled_lvl)) {
        logger.logPlayerMsg(ctx.acc, ctx.char_name, "Aura Recipe {d} ERROR: setItemAura failed for ItemGuid={d}, catalysts preserved\n", .{
            recipe_idx,
            target_snap.unit_id,
        });
        d2.sendServerMessage(ctx.pPlayer, "[Cube Enhance] Failed to enchant aura; materials were not consumed.", 0x01);
        return true;
    }

    // 2. Safely remove catalysts
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, match.pInput1);
    if (match.pInput2) |in2| {
        d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, in2);
    }

    // 3. Play cube sound & refresh client
    d2.playCubeSound(ctx.player_unit);
    d2.refreshItemClient(ctx.player_unit, pItem);

    // 4. Send in-game announcement (Green 0x02)
    var msg_buf: [128]u8 = undefined;
    const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] Added Level {d} {s} Aura!", .{
        rolled_lvl,
        aura_name,
    }) catch "[Cube Enhance] Added Aura to item!";
    d2.sendServerMessage(ctx.pPlayer, msg, 0x02);

    // 5. Always record audit log with [acc/char]
    logger.logPlayerMsg(ctx.acc, ctx.char_name, "Aura Recipe {d}: Added Lv.{d} {s} (skill={d}) to ItemGuid={d}\n", .{
        recipe_idx,
        rolled_lvl,
        aura_name,
        aura.skill_id,
        target_snap.unit_id,
    });

    return true;
}

test "add_aura matcher accepts equippable gear and rejects charms/jewels/quest items" {
    const r28 = cfg.parseCode("r28");
    const wms = cfg.parseCode("wms");
    const uap = cfg.parseCode("uap");
    const cm1 = cfg.parseCode("cm1");

    const ar = cfg.AuraRecipeConfig{
        .input1 = cfg.CatalystSpec.fromStr("r28"),
        .input2 = cfg.CatalystSpec.fromStr("wms"),
    };

    const valid = [_]MatchItem{
        .{ .code = r28, .class_id = 637, .item_type = 74, .quality = 2, .file_index = 0, .identified = true },
        .{ .code = uap, .class_id = 422, .item_type = 37, .quality = 7, .file_index = 249, .identified = true },
        .{ .code = wms, .class_id = 514, .item_type = 76, .quality = 2, .file_index = 0, .identified = true },
    };
    const m = matchRecipeIndices(&valid, &ar).?;
    try std.testing.expectEqual(@as(usize, 1), m.target_idx);

    const charm_invalid = [_]MatchItem{
        .{ .code = r28, .class_id = 637, .item_type = 74, .quality = 2, .file_index = 0, .identified = true },
        .{ .code = cm1, .class_id = 603, .item_type = 82, .quality = 7, .file_index = 381, .identified = true },
        .{ .code = wms, .class_id = 514, .item_type = 76, .quality = 2, .file_index = 0, .identified = true },
    };
    try std.testing.expect(matchRecipeIndices(&charm_invalid, &ar) == null);
}
