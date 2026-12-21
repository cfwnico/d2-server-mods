const std = @import("std");
const d2 = @import("../d2engine.zig");
const types = @import("../recipe_types.zig");
const logger = @import("../logger.zig");

pub const Candidate = struct {
    pGame: usize = 0,
    pPlayer: usize = 0,
    unit_id: u32 = 0,
    old_def: u32 = 0,
    valid: bool = false,
};

/// Bounded per-(pGame, pPlayer) candidate table replacing the single racy global.
/// Prevents concurrent transmutes across different games/players from stealing or clearing
/// each other's EBUG state while Blizzard's native 0x0054C7C0 executes unlocked.
pub const CandidateTable = struct {
    slots: [16]Candidate = [_]Candidate{.{}} ** 16,
    next_evict: usize = 0,

    pub fn clearFor(self: *CandidateTable, pGame: usize, pPlayer: usize) void {
        for (&self.slots) |*slot| {
            if (slot.valid and slot.pGame == pGame and slot.pPlayer == pPlayer) {
                slot.* = .{};
            }
        }
    }

    pub fn record(self: *CandidateTable, pGame: usize, pPlayer: usize, unit_id: u32, old_def: u32) void {
        // Update existing entry for this (pGame, pPlayer) if present
        for (&self.slots) |*slot| {
            if (slot.valid and slot.pGame == pGame and slot.pPlayer == pPlayer) {
                slot.* = .{
                    .pGame = pGame,
                    .pPlayer = pPlayer,
                    .unit_id = unit_id,
                    .old_def = old_def,
                    .valid = true,
                };
                return;
            }
        }
        // Otherwise take first free slot
        for (&self.slots) |*slot| {
            if (!slot.valid) {
                slot.* = .{
                    .pGame = pGame,
                    .pPlayer = pPlayer,
                    .unit_id = unit_id,
                    .old_def = old_def,
                    .valid = true,
                };
                return;
            }
        }
        // Table full (16 simultaneous in-flight transmutes): round-robin overwrite
        const idx = self.next_evict % self.slots.len;
        self.next_evict +%= 1;
        self.slots[idx] = .{
            .pGame = pGame,
            .pPlayer = pPlayer,
            .unit_id = unit_id,
            .old_def = old_def,
            .valid = true,
        };
    }

    pub fn take(self: *CandidateTable, pGame: usize, pPlayer: usize) ?Candidate {
        for (&self.slots) |*slot| {
            if (slot.valid and slot.pGame == pGame and slot.pPlayer == pPlayer) {
                const res = slot.*;
                slot.* = .{};
                return res;
            }
        }
        return null;
    }
};

var g_candidates: CandidateTable = .{};

/// Pure 1.11 EBUG +50% defense calculation: e.g. Sacred Armor 600 -> Eth 900 -> Ebug 1350.
pub fn computeEbugDefense(old_def: u32) u32 {
    return old_def * 150 / 100;
}

pub fn clearCandidate(pGame: usize, pPlayer: usize) void {
    g_candidates.clearFor(pGame, pPlayer);
}

/// Called in onCubePacketPre (under state lock) before native 0x0054C7C0 executes.
/// Records candidate if cube contains an Ethereal, Normal-quality, 0-socket defense item.
pub fn checkCandidate(ctx: *const types.RecipeContext) void {
    g_candidates.clearFor(ctx.pGame, ctx.pPlayer);

    for (ctx.cube_items[0..ctx.cube_count]) |item| {
        // Must be strictly Normal quality (2). Superior (3), low-quality (1), magic/rare/unique excluded.
        if (item.quality != 2) continue;

        // Must have NO existing sockets
        if (item.isSocketed()) continue;
        if (d2.getUnitStat(item.unit, 194, 0) > 0) continue;

        // Must be Ethereal
        if (!item.isEthereal()) continue;

        // Must have base defense stat 31
        const def = d2.getUnitStat(item.unit, 31, 0);
        if (def == 0) continue;

        // Must be Body Armor, Shield, or Helm
        if (types.RecipeContext.isBodyArmor(item.item_type) or
            types.RecipeContext.isShield(item.item_type) or
            types.RecipeContext.isHelm(item.item_type))
        {
            g_candidates.record(ctx.pGame, ctx.pPlayer, item.unit_id, def);
            return;
        }
    }
}

/// Called in onCubePacketPost (under state lock) after native 0x0054C7C0 executes.
/// Checks if this player's candidate item was socketed by the native engine and applies +50% Def.
pub fn postProcess(pGame: usize, pPlayer: usize) void {
    const candidate = g_candidates.take(pGame, pPlayer) orelse return;
    if (pPlayer <= 0x10000) return;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const pTarget = d2.findPlayerItemByGuid(pPlayerUnit, candidate.unit_id) orelse return;

    const new_sockets = d2.getUnitStat(pTarget, 194, 0);
    if (new_sockets == 0) return;

    const old_def = candidate.old_def;
    const new_def = computeEbugDefense(old_def);

    // CRITICAL: Write to root StatList ONLY, NEVER to 0x40 child StatList (keeps white base defense).
    d2.setUnitStat(pTarget, 31, new_def, 0);
    d2.recalculateItem(pTarget);
    d2.refreshItemClient(pPlayerUnit, pTarget);

    var msg_buf: [128]u8 = undefined;
    const msg = std.fmt.bufPrint(&msg_buf, "[Cube Enhance] 1.11 EBUG Sockets: {d} Sockets, Defense {d} -> {d} (+50%)!", .{
        new_sockets,
        old_def,
        new_def,
    }) catch "[Cube Enhance] 1.11 EBUG Sockets applied (+50% Def)!";
    d2.sendServerMessage(pPlayer, msg, 0x02);

    var acc_buf: [24]u8 = undefined;
    var char_buf: [24]u8 = undefined;
    const id = d2.getPlayerIdentity(pPlayer, &acc_buf, &char_buf);
    logger.logPlayerMsg(id.account, id.character, "1.11 EBUG: ItemGuid={d}, Sockets={d}, Def={d}->{d} (+50%)\n", .{
        candidate.unit_id,
        new_sockets,
        old_def,
        new_def,
    });
}

test "CandidateTable isolates concurrent players and games" {
    var table = CandidateTable{};
    // Player A in Game 1 records candidate
    table.record(0x1000, 0x2000, 42, 900);
    // Player B in Game 2 records candidate with same item GUID (42)
    table.record(0x3000, 0x4000, 42, 750);
    // Player C in Game 1 has no EBUG candidate and clears only their own slot
    table.clearFor(0x1000, 0x9999);

    // Both A and B still retrieve their own exact candidates
    const a = table.take(0x1000, 0x2000).?;
    try std.testing.expectEqual(@as(u32, 900), a.old_def);
    try std.testing.expect(table.take(0x1000, 0x2000) == null);

    const b = table.take(0x3000, 0x4000).?;
    try std.testing.expectEqual(@as(u32, 750), b.old_def);
    try std.testing.expect(table.take(0x3000, 0x4000) == null);
}

test "computeEbugDefense matches 1.11 +50% integer truncation" {
    try std.testing.expectEqual(@as(u32, 1350), computeEbugDefense(900));
    try std.testing.expectEqual(@as(u32, 1117), computeEbugDefense(745));
}
