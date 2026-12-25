const std = @import("std");

// ============================================================================
// Diablo II 1.14d UnitAny Header & Raw Magic Find Policy
// ============================================================================

pub const UNIT_TYPE_PLAYER: u32 = 0;
pub const UNIT_TYPE_MONSTER: u32 = 1;
pub const UNIT_TYPE_ITEM: u32 = 4;

/// Reject null and low-page addresses before dereferencing `UnitAny*`.
pub const MIN_VALID_PTR: usize = 0x10000;

/// Safe upper bound for combined Raw Magic Find (i32).
/// Vanilla `0x00558610` computes `imul eax, 600` in signed 32-bit arithmetic
/// (`i32_max / 600 == 3_579_139`), so clamping at 3,000,000 prevents signed
/// overflow while preserving exact `orig_mf + bonus_mf` for all real values.
pub const MAX_SAFE_RAW_MF: i32 = 3_000_000;

/// Prefix of 1.14d `UnitAny` (`+0x00..+0x0F`).
pub const UnitHeader = extern struct {
    dwType: u32, // +0x00 (0=Player, 1=Monster/Merc/Minion, 4=Item)
    dwTxtFileNo: u32, // +0x04 (Class ID)
    _08: u32, // +0x08
    dwUnitId: u32, // +0x0C (Unit GUID)
};

comptime {
    std.debug.assert(@offsetOf(UnitHeader, "dwType") == 0x00);
    std.debug.assert(@offsetOf(UnitHeader, "dwTxtFileNo") == 0x04);
    std.debug.assert(@offsetOf(UnitHeader, "dwUnitId") == 0x0C);
    std.debug.assert(@sizeOf(UnitHeader) == 0x10);
    std.debug.assert(@as(i64, MAX_SAFE_RAW_MF) * 600 <= std.math.maxInt(i32));
}

pub const KillerKind = enum {
    player,
    player_minion_or_merc,
};

pub const OwnerResolution = struct {
    killer_kind: KillerKind,
    killer_unit_id: u32,
    killer_class_id: u32,
    owner_ptr: usize,
    owner_unit_id: u32,
    owner_class_id: u32,
};

pub const EvaluationResult = struct {
    orig_mf: i32,
    final_mf: i32,
    applied: bool,
    owner: ?OwnerResolution = null,
};

/// Add `bonus_mf` to signed `orig_mf` using overflow-safe arithmetic clamped
/// safely below the vanilla `mf * 600` signed 32-bit overflow limit.
pub fn addBonusMf(orig_mf: i32, bonus_mf: u32) i32 {
    if (bonus_mf == 0) return orig_mf;
    const sum: i64 = @as(i64, orig_mf) + @as(i64, bonus_mf);
    if (sum > MAX_SAFE_RAW_MF) return MAX_SAFE_RAW_MF;
    if (sum < std.math.minInt(i32)) return std.math.minInt(i32);
    return @intCast(sum);
}

/// Resolve the Owner Player for `p_killer` through a platform-independent seam:
/// - `dwType == 0` (Player): eligible directly.
/// - `dwType == 1` (Monster/Mercenary/Minion): calls `resolver.getMinionOwner`,
///   and is eligible only if the returned owner is a valid Player (`dwType == 0`).
/// - Null/low pointer or any other `dwType`: not eligible.
pub fn resolveOwnerPlayer(p_killer: usize, resolver: anytype) ?OwnerResolution {
    if (p_killer <= MIN_VALID_PTR) return null;

    const killer = resolver.readUnitHeader(p_killer) orelse return null;
    switch (killer.dwType) {
        UNIT_TYPE_PLAYER => return .{
            .killer_kind = .player,
            .killer_unit_id = killer.dwUnitId,
            .killer_class_id = killer.dwTxtFileNo,
            .owner_ptr = p_killer,
            .owner_unit_id = killer.dwUnitId,
            .owner_class_id = killer.dwTxtFileNo,
        },
        UNIT_TYPE_MONSTER => {
            const owner_ptr = resolver.getMinionOwner(p_killer);
            if (owner_ptr <= MIN_VALID_PTR) return null;
            const owner = resolver.readUnitHeader(owner_ptr) orelse return null;
            if (owner.dwType != UNIT_TYPE_PLAYER) return null;
            return .{
                .killer_kind = .player_minion_or_merc,
                .killer_unit_id = killer.dwUnitId,
                .killer_class_id = killer.dwTxtFileNo,
                .owner_ptr = owner_ptr,
                .owner_unit_id = owner.dwUnitId,
                .owner_class_id = owner.dwTxtFileNo,
            };
        },
        else => return null,
    }
}

/// Evaluate the final Raw Magic Find returned to `ITEMS_RollItemQuality`.
/// Applies `bonus_mf` at most once when enabled, `bonus_mf > 0`, and `p_killer`
/// resolves to a valid Owner Player.
pub fn evaluateMagicFind(
    enabled: bool,
    bonus_mf: u32,
    p_killer: usize,
    orig_mf: i32,
    resolver: anytype,
) EvaluationResult {
    if (!enabled or bonus_mf == 0) {
        return .{
            .orig_mf = orig_mf,
            .final_mf = orig_mf,
            .applied = false,
            .owner = null,
        };
    }

    const owner = resolveOwnerPlayer(p_killer, resolver) orelse return .{
        .orig_mf = orig_mf,
        .final_mf = orig_mf,
        .applied = false,
        .owner = null,
    };

    return .{
        .orig_mf = orig_mf,
        .final_mf = addBonusMf(orig_mf, bonus_mf),
        .applied = true,
        .owner = owner,
    };
}

// ============================================================================
// Host Unit Tests
// ============================================================================

const FakeUnitEntry = struct {
    ptr: usize,
    header: UnitHeader,
    minion_owner: usize = 0,
};

const FakeResolver = struct {
    entries: []const FakeUnitEntry,
    minion_owner_calls: usize = 0,

    pub fn readUnitHeader(self: *FakeResolver, ptr: usize) ?UnitHeader {
        for (self.entries) |e| {
            if (e.ptr == ptr) return e.header;
        }
        return null;
    }

    pub fn getMinionOwner(self: *FakeResolver, ptr: usize) usize {
        self.minion_owner_calls += 1;
        for (self.entries) |e| {
            if (e.ptr == ptr) return e.minion_owner;
        }
        return 0;
    }
};

test "player kill receives bonus MF once for all classes" {
    const units = [_]FakeUnitEntry{
        .{ .ptr = 0x100000, .header = .{ .dwType = UNIT_TYPE_PLAYER, .dwTxtFileNo = 1, ._08 = 0, .dwUnitId = 42 } },
        .{ .ptr = 0x100100, .header = .{ .dwType = UNIT_TYPE_PLAYER, .dwTxtFileNo = 3, ._08 = 0, .dwUnitId = 99 } },
    };
    var resolver = FakeResolver{ .entries = &units };

    const r1 = evaluateMagicFind(true, 200, 0x100000, 350, &resolver);
    try std.testing.expect(r1.applied);
    try std.testing.expectEqual(@as(i32, 550), r1.final_mf);
    try std.testing.expectEqual(KillerKind.player, r1.owner.?.killer_kind);
    try std.testing.expectEqual(@as(u32, 42), r1.owner.?.owner_unit_id);
    try std.testing.expectEqual(@as(usize, 0), resolver.minion_owner_calls);

    const r2 = evaluateMagicFind(true, 200, 0x100100, 0, &resolver);
    try std.testing.expect(r2.applied);
    try std.testing.expectEqual(@as(i32, 200), r2.final_mf);
    try std.testing.expectEqual(@as(u32, 99), r2.owner.?.owner_unit_id);
}

test "merc or player summon kill traces Owner Player and applies bonus once" {
    const player_ptr: usize = 0x200000;
    const merc_ptr: usize = 0x200100;
    const skeleton_ptr: usize = 0x200200;
    const units = [_]FakeUnitEntry{
        .{ .ptr = player_ptr, .header = .{ .dwType = UNIT_TYPE_PLAYER, .dwTxtFileNo = 2, ._08 = 0, .dwUnitId = 7 } },
        .{ .ptr = merc_ptr, .header = .{ .dwType = UNIT_TYPE_MONSTER, .dwTxtFileNo = 338, ._08 = 0, .dwUnitId = 501 }, .minion_owner = player_ptr },
        .{ .ptr = skeleton_ptr, .header = .{ .dwType = UNIT_TYPE_MONSTER, .dwTxtFileNo = 363, ._08 = 0, .dwUnitId = 502 }, .minion_owner = player_ptr },
    };
    var resolver = FakeResolver{ .entries = &units };

    // Vanilla 0x005585D0 already combined merc MF + player MF into orig_mf = 420.
    // Plugin must add bonus_mf (200) ONCE -> 620.
    const r_merc = evaluateMagicFind(true, 200, merc_ptr, 420, &resolver);
    try std.testing.expect(r_merc.applied);
    try std.testing.expectEqual(@as(i32, 620), r_merc.final_mf);
    try std.testing.expectEqual(KillerKind.player_minion_or_merc, r_merc.owner.?.killer_kind);
    try std.testing.expectEqual(player_ptr, r_merc.owner.?.owner_ptr);
    try std.testing.expectEqual(@as(u32, 7), r_merc.owner.?.owner_unit_id);
    try std.testing.expectEqual(@as(u32, 501), r_merc.owner.?.killer_unit_id);

    const r_skel = evaluateMagicFind(true, 200, skeleton_ptr, 180, &resolver);
    try std.testing.expect(r_skel.applied);
    try std.testing.expectEqual(@as(i32, 380), r_skel.final_mf);
    try std.testing.expectEqual(@as(usize, 2), resolver.minion_owner_calls);
}

test "enemy monster, boss-owned minion, non-player types, and null/low pointers are ineligible" {
    const enemy_ptr: usize = 0x300000;
    const boss_ptr: usize = 0x300100;
    const boss_minion_ptr: usize = 0x300200;
    const item_ptr: usize = 0x300300;
    const object_ptr: usize = 0x300400;
    const bad_owner_minion_ptr: usize = 0x300500;

    const units = [_]FakeUnitEntry{
        .{ .ptr = enemy_ptr, .header = .{ .dwType = UNIT_TYPE_MONSTER, .dwTxtFileNo = 10, ._08 = 0, .dwUnitId = 1001 }, .minion_owner = 0 },
        .{ .ptr = boss_ptr, .header = .{ .dwType = UNIT_TYPE_MONSTER, .dwTxtFileNo = 50, ._08 = 0, .dwUnitId = 1002 }, .minion_owner = 0 },
        .{ .ptr = boss_minion_ptr, .header = .{ .dwType = UNIT_TYPE_MONSTER, .dwTxtFileNo = 51, ._08 = 0, .dwUnitId = 1003 }, .minion_owner = boss_ptr },
        .{ .ptr = item_ptr, .header = .{ .dwType = UNIT_TYPE_ITEM, .dwTxtFileNo = 610, ._08 = 0, .dwUnitId = 1004 } },
        .{ .ptr = object_ptr, .header = .{ .dwType = 2, .dwTxtFileNo = 5, ._08 = 0, .dwUnitId = 1005 } },
        .{ .ptr = bad_owner_minion_ptr, .header = .{ .dwType = UNIT_TYPE_MONSTER, .dwTxtFileNo = 52, ._08 = 0, .dwUnitId = 1006 }, .minion_owner = 0x0000FFFF },
    };
    var resolver = FakeResolver{ .entries = &units };

    const ineligible_ptrs = [_]usize{
        0,
        0x1000,
        MIN_VALID_PTR,
        enemy_ptr,
        boss_minion_ptr,
        item_ptr,
        object_ptr,
        bad_owner_minion_ptr,
    };

    for (ineligible_ptrs) |ptr| {
        const res = evaluateMagicFind(true, 200, ptr, 123, &resolver);
        try std.testing.expect(!res.applied);
        try std.testing.expectEqual(@as(i32, 123), res.final_mf);
        try std.testing.expect(res.owner == null);
    }
}

test "disabled config or zero bonus short-circuits without querying minion owner" {
    const merc_ptr: usize = 0x400100;
    const player_ptr: usize = 0x400000;
    const units = [_]FakeUnitEntry{
        .{ .ptr = player_ptr, .header = .{ .dwType = UNIT_TYPE_PLAYER, .dwTxtFileNo = 0, ._08 = 0, .dwUnitId = 1 } },
        .{ .ptr = merc_ptr, .header = .{ .dwType = UNIT_TYPE_MONSTER, .dwTxtFileNo = 338, ._08 = 0, .dwUnitId = 2 }, .minion_owner = player_ptr },
    };
    var resolver = FakeResolver{ .entries = &units };

    const disabled = evaluateMagicFind(false, 200, merc_ptr, 150, &resolver);
    try std.testing.expect(!disabled.applied);
    try std.testing.expectEqual(@as(i32, 150), disabled.final_mf);
    try std.testing.expectEqual(@as(usize, 0), resolver.minion_owner_calls);

    const zero_bonus = evaluateMagicFind(true, 0, merc_ptr, 150, &resolver);
    try std.testing.expect(!zero_bonus.applied);
    try std.testing.expectEqual(@as(i32, 150), zero_bonus.final_mf);
    try std.testing.expectEqual(@as(usize, 0), resolver.minion_owner_calls);
}

test "addBonusMf handles negative orig_mf and clamps safely below mf*600 overflow" {
    try std.testing.expectEqual(@as(i32, 50), addBonusMf(-150, 200));
    try std.testing.expectEqual(@as(i32, -300), addBonusMf(-500, 200));
    try std.testing.expectEqual(@as(i32, -150), addBonusMf(-150, 0));
    try std.testing.expectEqual(MAX_SAFE_RAW_MF, addBonusMf(MAX_SAFE_RAW_MF, 200));
    try std.testing.expectEqual(MAX_SAFE_RAW_MF, addBonusMf(std.math.maxInt(i32), 100_000));
    try std.testing.expectEqual(@as(i32, 300_000), addBonusMf(200_000, 100_000));
}
