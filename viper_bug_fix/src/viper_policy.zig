const std = @import("std");

/// Diablo II unit type for missiles (`UNIT_MISSILE`).
pub const UNIT_MISSILE: u32 = 3;

/// Authoritative 1.14d `Missiles.txt` IDs for Tomb Viper projectiles:
/// - `648` (`viper_poisjav`): Viper Poison Javelin — must remain untouched.
/// - `649` (`viper_poisjavcloud`): Viper Poison Cloud — target of poison-only filtering.
pub const MISSILE_VIPER_POISJAV: u32 = 648;
pub const MISSILE_VIPER_POISJAVCLOUD: u32 = 649;

/// Leading fields of Diablo II `UnitAny` (`+0x00 dwUnitType`, `+0x04 dwClassId`).
pub const UnitHeader = extern struct {
    unit_type: u32,
    class_id: u32,

    /// Returns true only for Viper Poison Cloud (`UNIT_MISSILE` + `Id 649`).
    pub fn isViperPoisonCloud(self: UnitHeader) bool {
        return self.unit_type == UNIT_MISSILE and self.class_id == MISSILE_VIPER_POISJAVCLOUD;
    }
};

/// Diablo II 1.14d `D2DamageStrc` layout (124 bytes = `0x7C`),
/// verified against `MISSILES_SetDamageStats` (`0x0064AC60`) and
/// `MISSILES_CalculateDamageData` (`0x0064B860`).
pub const D2DamageStrc = extern struct {
    hit_flags: u32 = 0, // +0x00
    phys_min: i32 = 0, // +0x04
    phys_max: i32 = 0, // +0x08
    fire_min: i32 = 0, // +0x0C
    fire_max: i32 = 0, // +0x10
    fire_len: i32 = 0, // +0x14
    ltng_min: i32 = 0, // +0x18
    ltng_max: i32 = 0, // +0x1C
    mag_min: i32 = 0, // +0x20
    mag_max: i32 = 0, // +0x24
    cold_min: i32 = 0, // +0x28
    cold_max: i32 = 0, // +0x2C
    cold_len: i32 = 0, // +0x30
    pois_min: i32 = 0, // +0x34 (KEEP)
    pois_max: i32 = 0, // +0x38 (KEEP)
    pois_len: i32 = 0, // +0x3C (KEEP)
    pois_count: i32 = 0, // +0x40 (KEEP)
    life_drain_min: i32 = 0, // +0x44
    life_drain_max: i32 = 0, // +0x48
    mana_drain_min: i32 = 0, // +0x4C
    mana_drain_max: i32 = 0, // +0x50
    stam_drain_min: i32 = 0, // +0x54
    stam_drain_max: i32 = 0, // +0x58
    stun_len: i32 = 0, // +0x5C
    burn_min: i32 = 0, // +0x60
    burn_max: i32 = 0, // +0x64
    burn_len: i32 = 0, // +0x68
    demon_dmg_pct: i32 = 0, // +0x6C (STAT 121: item_demondamage_percent)
    undead_dmg_pct: i32 = 0, // +0x70 (STAT 122: item_undeaddamage_percent)
    target_ac_reduction: i32 = 0, // +0x74 (STAT 120: item_damagetargetac)
    damage_pct: i32 = 0, // +0x78 (STAT 25: item_damagepercent)
};

comptime {
    std.debug.assert(@sizeOf(UnitHeader) == 0x08);
    std.debug.assert(@offsetOf(UnitHeader, "unit_type") == 0x00);
    std.debug.assert(@offsetOf(UnitHeader, "class_id") == 0x04);

    std.debug.assert(@sizeOf(D2DamageStrc) == 0x7C);
    std.debug.assert(@offsetOf(D2DamageStrc, "hit_flags") == 0x00);
    std.debug.assert(@offsetOf(D2DamageStrc, "phys_min") == 0x04);
    std.debug.assert(@offsetOf(D2DamageStrc, "pois_min") == 0x34);
    std.debug.assert(@offsetOf(D2DamageStrc, "pois_max") == 0x38);
    std.debug.assert(@offsetOf(D2DamageStrc, "pois_len") == 0x3C);
    std.debug.assert(@offsetOf(D2DamageStrc, "pois_count") == 0x40);
    std.debug.assert(@offsetOf(D2DamageStrc, "target_ac_reduction") == 0x74);
    std.debug.assert(@offsetOf(D2DamageStrc, "damage_pct") == 0x78);
}

/// Preserves ONLY the four poison fields (`pois_min`, `pois_max`, `pois_len`,
/// `pois_count`) and zeroes every other field in `D2DamageStrc`.
fn retainPoisonOnly(damage: *D2DamageStrc) void {
    const pois_min = damage.pois_min;
    const pois_max = damage.pois_max;
    const pois_len = damage.pois_len;
    const pois_count = damage.pois_count;

    damage.* = std.mem.zeroes(D2DamageStrc);

    damage.pois_min = pois_min;
    damage.pois_max = pois_max;
    damage.pois_len = pois_len;
    damage.pois_count = pois_count;
}

/// Post-calculation filter invoked immediately after vanilla
/// `MISSILES_CalculateDamageData`. Strips non-poison components only for
/// Viper Poison Cloud (`dwUnitType == 3`, `dwClassId == 649`).
pub fn filterCalculatedDamage(missile: ?*const UnitHeader, damage: ?*D2DamageStrc) void {
    const m = missile orelse return;
    const d = damage orelse return;
    if (m.isViperPoisonCloud()) {
        retainPoisonOnly(d);
    }
}

// ============================================================================
// Host Unit Tests
// ============================================================================

fn makePopulatedDamage() D2DamageStrc {
    return .{
        .hit_flags = 0x0000_0029,
        .phys_min = 42 << 8,
        .phys_max = 58 << 8,
        .fire_min = 10 << 8,
        .fire_max = 20 << 8,
        .fire_len = 25,
        .ltng_min = 15 << 8,
        .ltng_max = 35 << 8,
        .mag_min = 11 << 8,
        .mag_max = 22 << 8,
        .cold_min = 12 << 8,
        .cold_max = 24 << 8,
        .cold_len = 50,
        .pois_min = 640,
        .pois_max = 960,
        .pois_len = 125,
        .pois_count = 1,
        .life_drain_min = 5,
        .life_drain_max = 9,
        .mana_drain_min = 6,
        .mana_drain_max = 10,
        .stam_drain_min = 7,
        .stam_drain_max = 11,
        .stun_len = 15,
        .burn_min = 3,
        .burn_max = 4,
        .burn_len = 20,
        .demon_dmg_pct = 50,
        .undead_dmg_pct = 75,
        .target_ac_reduction = 100,
        .damage_pct = 120,
    };
}

test "viper_poisjavcloud (Id 649) retains only poison fields and zeroes all others" {
    const cloud = UnitHeader{
        .unit_type = UNIT_MISSILE,
        .class_id = MISSILE_VIPER_POISJAVCLOUD,
    };
    var dmg = makePopulatedDamage();

    filterCalculatedDamage(&cloud, &dmg);

    const expected = D2DamageStrc{
        .pois_min = 640,
        .pois_max = 960,
        .pois_len = 125,
        .pois_count = 1,
    };
    try std.testing.expectEqual(expected, dmg);
}

test "viper_poisjav (Id 648) direct impact damage remains untouched" {
    const javelin = UnitHeader{
        .unit_type = UNIT_MISSILE,
        .class_id = MISSILE_VIPER_POISJAV,
    };
    const original = makePopulatedDamage();
    var dmg = original;

    filterCalculatedDamage(&javelin, &dmg);

    try std.testing.expectEqual(original, dmg);
}

test "viper_fire (Id 650) remains untouched" {
    const viper_fire = UnitHeader{
        .unit_type = UNIT_MISSILE,
        .class_id = 650,
    };
    const original = makePopulatedDamage();
    var dmg = original;

    filterCalculatedDamage(&viper_fire, &dmg);

    try std.testing.expectEqual(original, dmg);
}

test "non-missile unit with class_id 649 remains untouched" {
    const original = makePopulatedDamage();
    const other_unit_types = [_]u32{ 0, 1, 2, 4, 5 };

    for (other_unit_types) |ut| {
        const unit = UnitHeader{
            .unit_type = ut,
            .class_id = MISSILE_VIPER_POISJAVCLOUD,
        };
        var dmg = original;
        filterCalculatedDamage(&unit, &dmg);
        try std.testing.expectEqual(original, dmg);
        try std.testing.expect(!unit.isViperPoisonCloud());
    }
}

test "null missile or damage pointers are safe no-ops" {
    const cloud = UnitHeader{
        .unit_type = UNIT_MISSILE,
        .class_id = MISSILE_VIPER_POISJAVCLOUD,
    };
    const original = makePopulatedDamage();
    var dmg = original;

    filterCalculatedDamage(null, &dmg);
    try std.testing.expectEqual(original, dmg);

    filterCalculatedDamage(&cloud, null);
    filterCalculatedDamage(null, null);
}
