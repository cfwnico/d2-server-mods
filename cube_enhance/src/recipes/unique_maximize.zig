const std = @import("std");
const d2 = @import("../d2engine.zig");
const types = @import("../recipe_types.zig");
const cfg = @import("../config.zig");
const logger = @import("../logger.zig");
const prng = @import("../prng.zig");
const data = @import("unique_data.zig");

extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

const ALL_STATS_IDS = [_]u16{ 0, 1, 2, 3 };
const ALL_RES_IDS = [_]u16{ 39, 41, 43, 45 };

var g_rng: prng.Prng = .{ .state = 0x55AA33CC };

pub const MatchItem = struct {
    code: u32,
    quality: u32,
    file_index: u32,
    identified: bool,
};

pub const MatchIndices = struct {
    target_idx: usize,
    input1_idx: usize,
    input2_idx: ?usize,
};

/// Pure, order-independent two-pass matcher for Unique Maximize.
/// Pass 1 claims catalyst items (including exact identified SOJ when Input1=soj) BEFORE
/// Pass 2 claims the remaining Unique item as target, eliminating ordering bugs when
/// two Unique items (e.g. SOJ + Raven Frost or SOJ + Griffon's Eye) are in the cube.
pub fn matchRecipeIndices(items: []const MatchItem, um_cfg: *const cfg.UniqueMaximizeConfig) ?MatchIndices {
    if (!um_cfg.input1.isEnabled()) return null;
    const has_in2 = um_cfg.input2.isEnabled();
    const expected_count: usize = if (has_in2) 3 else 2;
    if (items.len != expected_count) return null;

    var in1_idx: ?usize = null;
    var in2_idx: ?usize = null;

    // Pass 1: Match catalysts first
    for (items, 0..) |item, idx| {
        if (in1_idx == null and um_cfg.input1.matchesItem(item.code, item.quality, item.file_index, item.identified)) {
            in1_idx = idx;
            continue;
        }
        if (has_in2 and in2_idx == null and um_cfg.input2.matchesItem(item.code, item.quality, item.file_index, item.identified)) {
            in2_idx = idx;
            continue;
        }
    }

    if (in1_idx == null or (has_in2 and in2_idx == null)) return null;

    // Pass 2: The remaining single item must be a Unique (quality == 7)
    var target_idx: ?usize = null;
    for (items, 0..) |item, idx| {
        if (idx == in1_idx.? or (in2_idx != null and idx == in2_idx.?)) continue;
        if (item.quality == 7 and target_idx == null) {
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

/// Check if the items in the cube match the Unique Maximize recipe.
pub fn tryMatch(ctx: *const types.RecipeContext, um_cfg: *const cfg.UniqueMaximizeConfig) ?MatchResult {
    if (ctx.cube_count == 0 or ctx.cube_count > 3) return null;

    var items: [3]MatchItem = undefined;
    for (ctx.cube_items[0..ctx.cube_count], 0..) |it, i| {
        items[i] = .{
            .code = it.code,
            .quality = it.quality,
            .file_index = it.file_index,
            .identified = it.isIdentified(),
        };
    }

    const m = matchRecipeIndices(items[0..ctx.cube_count], um_cfg) orelse return null;
    return MatchResult{
        .target_idx = m.target_idx,
        .pUnique = ctx.cube_items[m.target_idx].unit,
        .pInput1 = ctx.cube_items[m.input1_idx].unit,
        .pInput2 = if (m.input2_idx) |idx| ctx.cube_items[idx].unit else null,
    };
}

/// Pure calculation of maximum base armor defense for the item's ACTUAL current base code
/// (handles Normal -> Exceptional -> Elite upgraded Unique armors accurately).
pub fn computeMaxArmorBaseDef(actual_item_code: u32, has_ed: bool, is_eth: bool) ?u32 {
    const armor_def = data.getArmorDef(actual_item_code) orelse return null;
    var max_base_ac: u32 = if (has_ed) (@as(u32, armor_def.maxac) + 1) else armor_def.maxac;
    if (is_eth) {
        max_base_ac += max_base_ac / 2;
    }
    return max_base_ac;
}

/// Pure minimum across a 4-stat group (All Stats / All Res).
/// Returns null if any stat is absent. Using the minimum preserves any coexisting
/// single-resistance or single-attribute bonus summed into one of the four 0x40 entries.
pub fn minOfFourStats(vals: [4]?i32) ?i32 {
    var min_v: i32 = vals[0] orelse return null;
    for (vals[1..]) |opt| {
        const v = opt orelse return null;
        if (v < min_v) min_v = v;
    }
    return min_v;
}

pub const CandidateKind = enum {
    armor_def,
    prop_var,
};

pub const Candidate = struct {
    kind: CandidateKind,
    var_prop: ?data.VarProperty,
    current_val: i32,
    target_val: i32,
    diff: i32,
};

/// Execute the Unique Maximize process.
pub fn execute(ctx: *const types.RecipeContext, match: MatchResult, debug_log: bool) bool {
    const target_snap = ctx.cube_items[match.target_idx];
    const pUnique = match.pUnique;
    const pItemData = target_snap.data;
    const dwFileIndex = target_snap.file_index;

    const unique_def = data.getUniqueDef(dwFileIndex) orelse {
        logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize ERROR: unknown dwFileIndex={d}\n", .{dwFileIndex});
        return false;
    };

    // Filter 1: Quest items cannot be enhanced
    if (types.RecipeContext.isQuestItem(target_snap.code, target_snap.item_type)) {
        d2.sendServerMessage(ctx.pPlayer, "[Cube Enhance] Quest items cannot be enhanced!", 0x01);
        if (debug_log) {
            logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize REJECTED: Quest item '{s}' (dwFileIndex={d})\n", .{
                unique_def.name,
                dwFileIndex,
            });
        }
        return true;
    }

    // Filter 2: Unique Charms (Gheed's Fortune, Hellfire Torch, Annihilus) cannot be maximized
    if (types.RecipeContext.isCharm(target_snap.code, target_snap.item_type)) {
        d2.sendServerMessage(ctx.pPlayer, "[Cube Enhance] Unique charms (Gheed's, Torch, Annihilus) cannot be maximized!", 0x01);
        if (debug_log) {
            logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize REJECTED: Unique charm '{s}' (dwFileIndex={d})\n", .{
                unique_def.name,
                dwFileIndex,
            });
        }
        return true;
    }

    // Filter 3: Unidentified items must be identified first
    if (!target_snap.isIdentified()) {
        d2.sendServerMessage(ctx.pPlayer, "[Cube Enhance] Please identify the item first!", 0x01);
        if (debug_log) {
            logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize REJECTED: Unidentified item '{s}'\n", .{unique_def.name});
        }
        return true;
    }

    const pRawList0x40 = d2.ensureItemStatList0x40(pUnique) orelse {
        logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize ERROR: ensureItemStatList0x40 returned null for '{s}'\n", .{unique_def.name});
        return false;
    };

    var candidates: [16]Candidate = undefined;
    var candidate_count: usize = 0;

    // 1. Check variable properties defined in UniqueItems.txt
    for (unique_def.vars) |vprop| {
        var cur_val: i32 = 0;
        var found = false;

        switch (vprop.prop_type) {
            .ed_damage => {
                if (d2.getStatListStat(pRawList0x40, 17, 0)) |v| {
                    cur_val = v;
                    found = true;
                } else if (d2.getStatListStat(pRawList0x40, 18, 0)) |v| {
                    cur_val = v;
                    found = true;
                }
            },
            .all_stats => {
                const vals = [4]?i32{
                    d2.getStatListStat(pRawList0x40, ALL_STATS_IDS[0], 0),
                    d2.getStatListStat(pRawList0x40, ALL_STATS_IDS[1], 0),
                    d2.getStatListStat(pRawList0x40, ALL_STATS_IDS[2], 0),
                    d2.getStatListStat(pRawList0x40, ALL_STATS_IDS[3], 0),
                };
                if (minOfFourStats(vals)) |v| {
                    cur_val = v;
                    found = true;
                }
            },
            .all_res => {
                const vals = [4]?i32{
                    d2.getStatListStat(pRawList0x40, ALL_RES_IDS[0], 0),
                    d2.getStatListStat(pRawList0x40, ALL_RES_IDS[1], 0),
                    d2.getStatListStat(pRawList0x40, ALL_RES_IDS[2], 0),
                    d2.getStatListStat(pRawList0x40, ALL_RES_IDS[3], 0),
                };
                if (minOfFourStats(vals)) |v| {
                    cur_val = v;
                    found = true;
                }
            },
            .sockets => {
                if (d2.getStatListStat(pRawList0x40, 194, 0)) |v| {
                    cur_val = v;
                    found = true;
                } else {
                    const u_socks = d2.getUnitStat(pUnique, 194, 0);
                    if (u_socks > 0 or target_snap.isSocketed()) {
                        cur_val = @intCast(u_socks);
                        found = true;
                    }
                }
            },
            .single_stat => {
                if (d2.getStatListStat(pRawList0x40, vprop.stat_id, vprop.param)) |v| {
                    cur_val = v;
                    found = true;
                }
            },
        }

        if (found and cur_val < vprop.max_val) {
            if (candidate_count < candidates.len) {
                candidates[candidate_count] = Candidate{
                    .kind = .prop_var,
                    .var_prop = vprop,
                    .current_val = cur_val,
                    .target_val = vprop.max_val,
                    .diff = vprop.max_val - cur_val,
                };
                candidate_count += 1;
            }
        }
    }

    // 2. Check Armor Base Defense using the item's ACTUAL current base code (supports upgraded armors!)
    if (computeMaxArmorBaseDef(target_snap.code, unique_def.has_ed, target_snap.isEthereal())) |max_base_ac| {
        // Subtract BOTH 0x40 flat +Defense AND any flat +Defense from socketed jewels/runes
        // so socketed items neither skew base defense detection nor get wiped out.
        const flat_def_0x40 = d2.getStatListStat(pRawList0x40, 31, 0) orelse 0;
        const socket_flat_def = d2.sumSocketedItemsStat(pUnique, 31, 0);
        const root_def: i32 = @bitCast(d2.getUnitStat(pUnique, 31, 0));
        const cur_base_ac: i32 = root_def - flat_def_0x40 - socket_flat_def;

        if (cur_base_ac >= 0 and cur_base_ac < @as(i32, @intCast(max_base_ac))) {
            if (candidate_count < candidates.len) {
                candidates[candidate_count] = Candidate{
                    .kind = .armor_def,
                    .var_prop = null,
                    .current_val = cur_base_ac,
                    .target_val = @intCast(max_base_ac),
                    .diff = @as(i32, @intCast(max_base_ac)) - cur_base_ac,
                };
                candidate_count += 1;
            }
        }
    }

    if (debug_log) {
        logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize CANDIDATES count={d} for '{s}':\n", .{
            candidate_count,
            unique_def.name,
        });
        for (candidates[0..candidate_count], 0..) |c, ci| {
            const c_name = if (c.kind == .armor_def) "Base Defense" else c.var_prop.?.name;
            logger.logPlayerMsg(ctx.acc, ctx.char_name, "  [{d}] {s}: current={d}, target={d}, diff=+{d}\n", .{
                ci,
                c_name,
                c.current_val,
                c.target_val,
                c.diff,
            });
        }
    }

    // 3. Handle already-perfect items (do not consume catalysts)
    if (candidate_count == 0) {
        if (debug_log) {
            logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize REJECTED: '{s}' (dwFileIndex={d}) already maxed\n", .{
                unique_def.name,
                dwFileIndex,
            });
        }
        var msg_buf: [128]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] All variable stats on {s} are already maximized!", .{unique_def.name}) catch "[Cube Enhance] All variable stats on this item are already maximized!";
        d2.sendServerMessage(ctx.pPlayer, msg, 0x04);
        return true;
    }

    // 4. Pick one candidate via unified avalanche PRNG
    const chosen_idx: usize = @intCast(g_rng.nextInRange(0, @intCast(candidate_count - 1), target_snap.unit_id ^ dwFileIndex, GetTickCount()));
    const chosen = candidates[chosen_idx];

    // 5. Apply maximization
    var stat_name_slice: []const u8 = "";

    switch (chosen.kind) {
        .armor_def => {
            // Add diff directly to root Stat 31 ONLY (never 0x40), preserving both +Defense
            // affixes and any flat +Defense from socketed jewels!
            const new_root_def = d2.applySignedStatDelta(d2.getUnitStat(pUnique, 31, 0), chosen.diff);
            d2.setUnitStat(pUnique, 31, new_root_def, 0);
            d2.recalculateItem(pUnique);
            stat_name_slice = "Base Defense";
        },
        .prop_var => {
            const vp = chosen.var_prop.?;
            const diff = chosen.diff;
            stat_name_slice = vp.name;

            switch (vp.prop_type) {
                .ed_damage => {
                    d2.addItemStatDelta(pUnique, pRawList0x40, 17, 0, diff);
                    d2.addItemStatDelta(pUnique, pRawList0x40, 18, 0, diff);
                    d2.recalculateItem(pUnique);
                },
                .all_stats => {
                    inline for (ALL_STATS_IDS) |sid| {
                        d2.addItemStatDelta(pUnique, pRawList0x40, sid, 0, diff);
                    }
                    d2.recalculateItem(pUnique);
                },
                .all_res => {
                    inline for (ALL_RES_IDS) |sid| {
                        d2.addItemStatDelta(pUnique, pRawList0x40, sid, 0, diff);
                    }
                    d2.recalculateItem(pUnique);
                },
                .sockets => {
                    const new_socket_count: u32 = @intCast(chosen.target_val);
                    d2.setItemSockets(pUnique, new_socket_count);
                    d2.setStatListStat(pRawList0x40, 194, new_socket_count, 0);
                    d2.setUnitStat(pUnique, 194, new_socket_count, 0);
                    pItemData.dwItemFlags |= d2.ITEMFLAG_SOCKETED;
                    if (pUnique.pInventory == null) {
                        _ = d2.createInventory(null, pUnique);
                    }
                    d2.recalculateItem(pUnique);
                },
                .single_stat => {
                    d2.addItemStatDelta(pUnique, pRawList0x40, vp.stat_id, vp.param, diff);
                    d2.recalculateItem(pUnique);
                },
            }
        },
    }

    // 6. Safely remove catalysts
    d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, match.pInput1);
    if (match.pInput2) |in2| {
        d2.removePlayerItem(@ptrFromInt(ctx.pGame), ctx.player_unit, in2);
    }

    // 7. Play cube sound & refresh client
    d2.playCubeSound(ctx.player_unit);
    d2.refreshItemClient(ctx.player_unit, pUnique);

    // 8. Send in-game announcement (Green 0x02)
    var msg_buf: [160]u8 = undefined;
    const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] Maximized {s} on {s} to {d}!", .{
        stat_name_slice,
        unique_def.name,
        chosen.target_val,
    }) catch "[Cube Enhance] Maximized variable stat on Unique item!";
    d2.sendServerMessage(ctx.pPlayer, msg, 0x02);

    // 9. Always record audit log with [acc/char]
    logger.logPlayerMsg(ctx.acc, ctx.char_name, "Unique Maximize: item='{s}' (GUID={d}), stat='{s}', {d}->{d}\n", .{
        unique_def.name,
        target_snap.unit_id,
        stat_name_slice,
        chosen.current_val,
        chosen.target_val,
    });

    return true;
}

test "matchRecipeIndices handles SOJ regardless of cube order and distinguishes other unique rings" {
    const um_cfg = cfg.UniqueMaximizeConfig{}; // default: Input1=soj, Input2=wms
    const rin = cfg.parseCode("rin");
    const wms = cfg.parseCode("wms");
    const ci3 = cfg.parseCode("ci3");

    // Case 1: SOJ placed FIRST before Griffon's Eye -> SOJ must be catalyst, Griffon target
    const order1 = [_]MatchItem{
        .{ .code = rin, .quality = 7, .file_index = 122, .identified = true }, // SOJ
        .{ .code = ci3, .quality = 7, .file_index = 336, .identified = true }, // Griffon's Eye
        .{ .code = wms, .quality = 2, .file_index = 0, .identified = true },
    };
    const m1 = matchRecipeIndices(&order1, &um_cfg).?;
    try std.testing.expectEqual(@as(usize, 1), m1.target_idx);
    try std.testing.expectEqual(@as(usize, 0), m1.input1_idx);
    try std.testing.expectEqual(@as(?usize, 2), m1.input2_idx);

    // Case 2: Maximizing another Unique Ring (Raven Frost id=246) with SOJ -> SOJ catalyst, Raven target
    const ring_order = [_]MatchItem{
        .{ .code = wms, .quality = 2, .file_index = 0, .identified = true },
        .{ .code = rin, .quality = 7, .file_index = 246, .identified = true }, // Raven Frost
        .{ .code = rin, .quality = 7, .file_index = 122, .identified = true }, // SOJ
    };
    const m2 = matchRecipeIndices(&ring_order, &um_cfg).?;
    try std.testing.expectEqual(@as(usize, 1), m2.target_idx);
    try std.testing.expectEqual(@as(usize, 2), m2.input1_idx);

    // Case 3: Unidentified SOJ MUST NOT match (prevents free-ID exploit)
    const unid_soj = [_]MatchItem{
        .{ .code = rin, .quality = 7, .file_index = 122, .identified = false },
        .{ .code = ci3, .quality = 7, .file_index = 336, .identified = true },
        .{ .code = wms, .quality = 2, .file_index = 0, .identified = true },
    };
    try std.testing.expect(matchRecipeIndices(&unid_soj, &um_cfg) == null);

    // Case 4: Magic/Rare ring or Nagelring cannot substitute for SOJ
    const fake_soj = [_]MatchItem{
        .{ .code = rin, .quality = 7, .file_index = 120, .identified = true }, // Nagelring
        .{ .code = ci3, .quality = 7, .file_index = 336, .identified = true },
        .{ .code = wms, .quality = 2, .file_index = 0, .identified = true },
    };
    try std.testing.expect(matchRecipeIndices(&fake_soj, &um_cfg) == null);
}

test "computeMaxArmorBaseDef handles upgraded Unique armors and ethereal rounding" {
    // Serpentskin Armor (xea): maxac=126; upgraded Wyrmhide (uui): maxac=470
    const xea_max = computeMaxArmorBaseDef(cfg.parseCode("xea"), true, false).?;
    const uui_max = computeMaxArmorBaseDef(cfg.parseCode("uui"), true, false).?;
    try std.testing.expect(uui_max > xea_max);

    // Ethereal Sacred Armor (uar, maxac=600, has_ed=true): (600+1) = 601, eth = 601 + 300 = 901
    const uar_eth = computeMaxArmorBaseDef(cfg.parseCode("uar"), true, true).?;
    try std.testing.expectEqual(@as(u32, 901), uar_eth);
}

test "minOfFourStats preserves coexisting single-res bonus" {
    // +20 All Res + extra +15 Fire Res => 0x40 holds [35, 20, 20, 20], true All Res roll is 20
    try std.testing.expectEqual(@as(?i32, 20), minOfFourStats(.{ 35, 20, 20, 20 }));
    try std.testing.expect(minOfFourStats(.{ 20, null, 20, 20 }) == null);
}
