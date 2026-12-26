const std = @import("std");

pub const MAX_SOCKETS_CHECK: usize = 6;
pub const MAX_RUNEWORD_BASE_QUALITY: u32 = 3; // Low (1), Normal (2), Superior (3)

// Verified 1.14d ItemFlags
pub const ITEMFLAG_BROKEN: u32 = 0x0000_0100;
pub const ITEMFLAG_INEFFECTIVE: u32 = 0x0000_4000;
pub const ITEMFLAG_PERSONALIZED: u32 = 0x0100_0000;
pub const ITEMFLAG_RUNEWORD: u32 = 0x0400_0000;

// Verified 1.14d ItemStatCost IDs & params
pub const STAT_ITEM_FASTERATTACKRATE: u16 = 93;
pub const STAT_ITEM_ADDSKILL_TAB: u16 = 188;
pub const STAT_PASSIVE_FIRE_MASTERY: u16 = 329;
pub const STAT_PASSIVE_LTNG_MASTERY: u16 = 330;
pub const STAT_PASSIVE_COLD_MASTERY: u16 = 331;

/// D2 1.14d `func[10]` (0x0065F3F0) transforms `nLayer` as:
///   classId = nLayer / 3, tabIdx = nLayer % 3, statParam = (classId << 3) | tabIdx.
/// For Assassin (class 6) Martial Arts (tab 2): nLayer = 20 -> statParam = 50.
pub const SKILLTAB_LAYER_ASSASSIN_MARTIAL_ARTS: i32 = 20;
pub const SKILLTAB_PARAM_ASSASSIN_MARTIAL_ARTS: u16 = (6 << 3) | 2; // 50

/// Verified 1.14d ItemType for Hand-to-Hand (Assassin claws, `h2h` in ItemTypes.txt;
/// matches Chaos/Pattern/Plague wIType=67 in live Game.exe, and covers `h2h2`=88 via Equiv1=h2h).
/// Note: 45 is `weap` (generic Weapon), NOT `h2h`.
pub const ITEMTYPE_HAND_TO_HAND: u16 = 67; // 0x43

/// Verified 1.14d active hand body locations (W-key swap moves active items to 11/12).
pub const BODYLOC_RARM: u32 = 4;
pub const BODYLOC_LARM: u32 = 5;

/// Verified 1.14d `D2DamageStrc->wResultFlags` hit bit (0x005D5237: test byte [eax+4], 1).
pub const RESULTFLAG_HIT: u16 = 0x0001;

pub const MosaicRuneIds = struct {
    mal: i32 = -1,
    gul: i32 = -1,
    amn: i32 = -1,

    pub fn isValid(self: MosaicRuneIds) bool {
        return self.mal >= 0 and self.gul >= 0 and self.amn >= 0;
    }
};

pub const StatEntry = extern struct {
    param: u16,
    stat_id: u16,
    value: i32,

    comptime {
        std.debug.assert(@sizeOf(StatEntry) == 8);
    }
};

/// Minimal platform-independent view of a 1.14d `D2PropertiesTxt` record (`0x2E` bytes).
pub const PropertiesTxtRecord = extern struct {
    wPropId: u16, // +0x00
    nSet: [7]u8, // +0x02
    _pad09: u8, // +0x09
    wVal: [7]u16, // +0x0A
    nFunc: [7]u8, // +0x18
    _pad1F: u8, // +0x1F
    wStat: [7]u16, // +0x20

    comptime {
        std.debug.assert(@sizeOf(PropertiesTxtRecord) == 0x2E);
        std.debug.assert(@offsetOf(PropertiesTxtRecord, "nSet") == 0x02);
        std.debug.assert(@offsetOf(PropertiesTxtRecord, "wVal") == 0x0A);
        std.debug.assert(@offsetOf(PropertiesTxtRecord, "nFunc") == 0x18);
        std.debug.assert(@offsetOf(PropertiesTxtRecord, "wStat") == 0x20);
    }
};

pub const MosaicPropertyIds = struct {
    skilltab: i32,
    swing_ias: i32,
    dmg_percent: i32,
    extra_fire: i32,
    extra_cold: i32,
    extra_ltng: i32,
};

/// Resolve the 6 Mosaic `Properties.txt` row indices directly from the loaded
/// `D2PropertiesTxt` table by verified `(nFunc[0], nFunc[1], wStat[0], nSet[0])`
/// fingerprints, avoiding hardcoded indices and working identically in `.bin` or `.txt` mode.
pub fn resolveMosaicPropertyIds(records: []const PropertiesTxtRecord) ?MosaicPropertyIds {
    var skilltab: ?i32 = null;
    var swing_ias: ?i32 = null;
    var dmg_percent: ?i32 = null;
    var extra_fire: ?i32 = null;
    var extra_cold: ?i32 = null;
    var extra_ltng: ?i32 = null;

    for (records, 0..) |rec, idx| {
        const id: i32 = @intCast(idx);
        const f0 = rec.nFunc[0];
        const f1 = rec.nFunc[1];
        const s0 = rec.wStat[0];
        const set0 = rec.nSet[0];

        if (skilltab == null and f0 == 10 and s0 == STAT_ITEM_ADDSKILL_TAB) {
            skilltab = id;
        }
        if (dmg_percent == null and f0 == 7 and f1 == 0) {
            dmg_percent = id;
        }
        // Vanilla 1.14d Properties.txt uses func=8 for `swing1`/`swing2`/`swing3` (stat 93).
        if ((f0 == 8 or f0 == 1 or f0 == 2 or f0 == 3) and f1 == 0 and set0 == 0) {
            if (s0 == STAT_ITEM_FASTERATTACKRATE and (swing_ias == null or f0 == 8)) {
                swing_ias = id;
            }
        }
        if ((f0 == 1 or f0 == 2 or f0 == 3) and f1 == 0 and set0 == 0) {
            if (s0 == STAT_PASSIVE_FIRE_MASTERY and (extra_fire == null or f0 == 1)) {
                extra_fire = id;
            } else if (s0 == STAT_PASSIVE_COLD_MASTERY and (extra_cold == null or f0 == 1)) {
                extra_cold = id;
            } else if (s0 == STAT_PASSIVE_LTNG_MASTERY and (extra_ltng == null or f0 == 1)) {
                extra_ltng = id;
            }
        }
    }

    return .{
        .skilltab = skilltab orelse return null,
        .swing_ias = swing_ias orelse return null,
        .dmg_percent = dmg_percent orelse return null,
        .extra_fire = extra_fire orelse return null,
        .extra_cold = extra_cold orelse return null,
        .extra_ltng = extra_ltng orelse return null,
    };
}

/// Returns true iff `num_sockets == 3` and the socketed items match
/// `[Mal, Gul, Amn]` in exact order with no extra items.
pub fn hasExactMosaicRunes(
    num_sockets: u8,
    socketed_class_ids: []const i32,
    runes: MosaicRuneIds,
) bool {
    if (!runes.isValid()) return false;
    if (num_sockets != 3) return false;
    if (socketed_class_ids.len != 3) return false;
    return socketed_class_ids[0] == runes.mal and
        socketed_class_ids[1] == runes.gul and
        socketed_class_ids[2] == runes.amn;
}

/// Checks whether a base `0x40` StatList contains the Mosaic signature stats
/// merged from `0xAB` during Safe Downgrade Migration (`DowngradeOnLoad = 1`):
/// - `+2 Martial Arts` (`stat 188`, `param 50`, `value >= 2`)
/// - `passive_fire_mastery` (`stat 329`, `value >= 8`)
/// - `passive_ltng_mastery` (`stat 330`, `value >= 8`)
/// - `passive_cold_mastery` (`stat 331`, `value >= 8`)
pub fn hasDowngradedMosaicSignature(entries: []const StatEntry) bool {
    var has_ma = false;
    var has_fire = false;
    var has_ltng = false;
    var has_cold = false;

    for (entries) |e| {
        if (e.stat_id == STAT_ITEM_ADDSKILL_TAB and e.param == SKILLTAB_PARAM_ASSASSIN_MARTIAL_ARTS and e.value >= 2) {
            has_ma = true;
        } else if (e.stat_id == STAT_PASSIVE_FIRE_MASTERY and e.value >= 8) {
            has_fire = true;
        } else if (e.stat_id == STAT_PASSIVE_LTNG_MASTERY and e.value >= 8) {
            has_ltng = true;
        } else if (e.stat_id == STAT_PASSIVE_COLD_MASTERY and e.value >= 8) {
            has_cold = true;
        }
    }

    return has_ma and has_fire and has_ltng and has_cold;
}

pub const ClawCandidate = struct {
    is_h2h: bool,
    is_usable: bool, // !ITEMFLAG_BROKEN and !ITEMFLAG_INEFFECTIVE
    is_mounted_on_owner: bool, // STATLIST_GetOwner(pItem) == pPlayer
    quality: u32, // <= MAX_RUNEWORD_BASE_QUALITY
    item_flags: u32,
    num_sockets: u8,
    socketed_runes: []const i32,
    base_stats: []const StatEntry,
};

/// Evaluates whether an equipped weapon in `BODYLOC_RARM` or `BODYLOC_LARM` is a
/// valid active Mosaic claw contributing to Charge Preservation.
pub fn isValidActiveMosaicClaw(
    cand: ClawCandidate,
    runes: MosaicRuneIds,
    allow_downgraded: bool,
) bool {
    if (!cand.is_h2h) return false;
    if (!cand.is_usable) return false;
    if (!cand.is_mounted_on_owner) return false;
    if ((cand.item_flags & (ITEMFLAG_BROKEN | ITEMFLAG_INEFFECTIVE)) != 0) return false;
    if (cand.quality > MAX_RUNEWORD_BASE_QUALITY) return false;
    if (!hasExactMosaicRunes(cand.num_sockets, cand.socketed_runes, runes)) {
        return false;
    }

    if ((cand.item_flags & ITEMFLAG_RUNEWORD) != 0) {
        return true;
    }
    if (allow_downgraded and hasDowngradedMosaicSignature(cand.base_stats)) {
        return true;
    }
    return false;
}

/// Linear chance stacking across active Mosaic claws, capped at 100%.
pub fn computePreserveChance(active_claws: u32, chance_per_claw: u32) u32 {
    if (active_claws == 0 or chance_per_claw == 0) return 0;
    const total = @as(u64, active_claws) * @as(u64, chance_per_claw);
    return @intCast(@min(total, 100));
}

/// Single-roll Charge Preservation decision for one finisher hit.
/// `roll_0_to_99` must be uniformly distributed in `0..99`.
pub fn shouldPreserveCharges(
    hit_confirmed: bool,
    active_claws: u32,
    chance_per_claw: u32,
    roll_0_to_99: u32,
) bool {
    if (!hit_confirmed) return false;
    const chance = computePreserveChance(active_claws, chance_per_claw);
    if (chance == 0) return false;
    if (chance >= 100) return true;
    return (roll_0_to_99 % 100) < chance;
}

/// Pack a 4-byte D2 item code (e.g. `"r23 "`) into a little-endian `u32`.
pub fn packItemCode(code: *const [4]u8) u32 {
    return @as(u32, code[0]) |
        (@as(u32, code[1]) << 8) |
        (@as(u32, code[2]) << 16) |
        (@as(u32, code[3]) << 24);
}

/// Matches a `D2RunesTxt.szName` C-string against `"Runeword<slot>"` (case-insensitive).
pub fn matchesRunewordSlotName(sz_name: []const u8, slot: u32) bool {
    const nul_idx = std.mem.indexOfScalar(u8, sz_name, 0) orelse sz_name.len;
    const trimmed = sz_name[0..nul_idx];
    var expected_buf: [32]u8 = undefined;
    const expected = std.fmt.bufPrint(&expected_buf, "Runeword{d}", .{slot}) catch return false;
    return std.ascii.eqlIgnoreCase(trimmed, expected);
}

// ============================================================================
// Host Unit Tests
// ============================================================================

test "packItemCode encodes Mal/Gul/Amn codes in little-endian order" {
    try std.testing.expectEqual(@as(u32, 0x20333272), packItemCode("r23 "));
    try std.testing.expectEqual(@as(u32, 0x20353272), packItemCode("r25 "));
    try std.testing.expectEqual(@as(u32, 0x20313172), packItemCode("r11 "));
}

test "matchesRunewordSlotName matches Runeword140 case-insensitively" {
    var name = [_]u8{0} ** 64;
    @memcpy(name[0..11], "Runeword140");
    try std.testing.expect(matchesRunewordSlotName(&name, 140));
    try std.testing.expect(!matchesRunewordSlotName(&name, 141));
    try std.testing.expect(!matchesRunewordSlotName(&name, 14));
}

test "hasExactMosaicRunes enforces exact 3-socket Mal + Gul + Amn order" {
    const ids = MosaicRuneIds{ .mal = 632, .gul = 634, .amn = 620 };

    try std.testing.expect(hasExactMosaicRunes(3, &[_]i32{ ids.mal, ids.gul, ids.amn }, ids));
    try std.testing.expect(!hasExactMosaicRunes(3, &[_]i32{ ids.gul, ids.mal, ids.amn }, ids));
    try std.testing.expect(!hasExactMosaicRunes(3, &[_]i32{ ids.amn, ids.gul, ids.mal }, ids));
    try std.testing.expect(!hasExactMosaicRunes(4, &[_]i32{ ids.mal, ids.gul, ids.amn }, ids));
    try std.testing.expect(!hasExactMosaicRunes(3, &[_]i32{ ids.mal, ids.gul }, ids));
    try std.testing.expect(!hasExactMosaicRunes(3, &[_]i32{ ids.mal, ids.gul, ids.amn }, .{ .mal = -1, .gul = ids.gul, .amn = ids.amn }));
}

test "isValidActiveMosaicClaw rejects broken, red/unusable, unmounted, wrong-type, and non-runeword claws" {
    const ids = MosaicRuneIds{ .mal = 632, .gul = 634, .amn = 620 };
    const runes = [_]i32{ ids.mal, ids.gul, ids.amn };
    const downgraded_stats = [_]StatEntry{
        .{ .param = 50, .stat_id = 188, .value = 2 },
        .{ .param = 0, .stat_id = 329, .value = 12 },
        .{ .param = 0, .stat_id = 330, .value = 10 },
        .{ .param = 0, .stat_id = 331, .value = 15 },
    };

    const base_valid = ClawCandidate{
        .is_h2h = true,
        .is_usable = true,
        .is_mounted_on_owner = true,
        .quality = MAX_RUNEWORD_BASE_QUALITY,
        .item_flags = ITEMFLAG_RUNEWORD | ITEMFLAG_PERSONALIZED,
        .num_sockets = 3,
        .socketed_runes = &runes,
        .base_stats = &[_]StatEntry{},
    };

    try std.testing.expect(isValidActiveMosaicClaw(base_valid, ids, false));

    var broken = base_valid;
    broken.item_flags |= ITEMFLAG_BROKEN;
    try std.testing.expect(!isValidActiveMosaicClaw(broken, ids, false));

    var red = base_valid;
    red.item_flags |= ITEMFLAG_INEFFECTIVE;
    try std.testing.expect(!isValidActiveMosaicClaw(red, ids, false));

    var not_usable = base_valid;
    not_usable.is_usable = false;
    try std.testing.expect(!isValidActiveMosaicClaw(not_usable, ids, false));

    var unmounted = base_valid;
    unmounted.is_mounted_on_owner = false;
    try std.testing.expect(!isValidActiveMosaicClaw(unmounted, ids, false));

    var non_claw = base_valid;
    non_claw.is_h2h = false;
    try std.testing.expect(!isValidActiveMosaicClaw(non_claw, ids, false));

    var downgraded = base_valid;
    downgraded.item_flags = ITEMFLAG_PERSONALIZED;
    downgraded.base_stats = &downgraded_stats;
    try std.testing.expect(!isValidActiveMosaicClaw(downgraded, ids, false));
    try std.testing.expect(isValidActiveMosaicClaw(downgraded, ids, true));

    var plain_socketed = downgraded;
    plain_socketed.base_stats = &[_]StatEntry{
        .{ .param = 50, .stat_id = 188, .value = 2 },
    };
    try std.testing.expect(!isValidActiveMosaicClaw(plain_socketed, ids, true));
}

test "shouldPreserveCharges enforces hit confirmation, single/dual stacking, and 100% cap" {
    try std.testing.expect(!shouldPreserveCharges(false, 2, 50, 0));
    try std.testing.expect(!shouldPreserveCharges(true, 0, 50, 0));

    try std.testing.expect(shouldPreserveCharges(true, 1, 50, 0));
    try std.testing.expect(shouldPreserveCharges(true, 1, 50, 49));
    try std.testing.expect(!shouldPreserveCharges(true, 1, 50, 50));
    try std.testing.expect(!shouldPreserveCharges(true, 1, 50, 99));

    try std.testing.expect(shouldPreserveCharges(true, 2, 50, 0));
    try std.testing.expect(shouldPreserveCharges(true, 2, 50, 50));
    try std.testing.expect(shouldPreserveCharges(true, 2, 50, 99));

    try std.testing.expectEqual(@as(u32, 100), computePreserveChance(2, 75));
    try std.testing.expectEqual(@as(u32, 0), computePreserveChance(2, 0));
}

test "resolveMosaicPropertyIds identifies all 6 Mosaic Properties.txt rows by fingerprint" {
    var table = [_]PropertiesTxtRecord{std.mem.zeroes(PropertiesTxtRecord)} ** 10;
    table[1].nFunc[0] = 7; // dmg%
    table[2].nFunc[0] = 8;
    table[2].wStat[0] = STAT_ITEM_FASTERATTACKRATE; // swing1/2/3 (vanilla func=8)
    table[3].nFunc[0] = 10;
    table[3].wStat[0] = STAT_ITEM_ADDSKILL_TAB; // skilltab
    table[4].nFunc[0] = 1;
    table[4].wStat[0] = STAT_PASSIVE_FIRE_MASTERY; // extra-fire
    table[5].nFunc[0] = 1;
    table[5].wStat[0] = STAT_PASSIVE_LTNG_MASTERY; // extra-ltng
    table[6].nFunc[0] = 1;
    table[6].wStat[0] = STAT_PASSIVE_COLD_MASTERY; // extra-cold

    const ids = resolveMosaicPropertyIds(&table).?;
    try std.testing.expectEqual(@as(i32, 3), ids.skilltab);
    try std.testing.expectEqual(@as(i32, 2), ids.swing_ias);
    try std.testing.expectEqual(@as(i32, 1), ids.dmg_percent);
    try std.testing.expectEqual(@as(i32, 4), ids.extra_fire);
    try std.testing.expectEqual(@as(i32, 6), ids.extra_cold);
    try std.testing.expectEqual(@as(i32, 5), ids.extra_ltng);
    try std.testing.expectEqual(@as(u16, 67), ITEMTYPE_HAND_TO_HAND);
}
