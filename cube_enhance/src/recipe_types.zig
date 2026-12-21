const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");

/// Plain value snapshot of one item inside the Horadric Cube.
/// All D2 memory lookups happen once at the adapter seam (dispatcher.scanCube),
/// keeping recipe classification & matching 100% pure and host-testable.
pub const CubeItem = struct {
    unit: *d2.UnitAny,
    data: *d2.ItemData,
    code: u32,
    class_id: u32,
    item_type: i16,
    quality: u32,
    ilvl: u32,
    flags: u32,
    file_index: u32,
    unit_id: u32,

    pub fn isIdentified(self: CubeItem) bool {
        return (self.flags & d2.ITEMFLAG_IDENTIFIED) != 0;
    }

    pub fn isEthereal(self: CubeItem) bool {
        return (self.flags & d2.ITEMFLAG_ETHEREAL) != 0;
    }

    pub fn isSocketed(self: CubeItem) bool {
        return (self.flags & d2.ITEMFLAG_SOCKETED) != 0;
    }
};

pub const RecipeContext = struct {
    pGame: usize,
    pPlayer: usize,
    player_unit: *d2.UnitAny,
    cube_items: [16]CubeItem,
    cube_count: usize,
    acc_buf: [24]u8 = [_]u8{0} ** 24,
    char_buf: [24]u8 = [_]u8{0} ** 24,
    acc: []const u8 = "?",
    char_name: []const u8 = "?",

    /// Check if item is a Quest item across the entire game:
    /// - ItemType 39 ('ques' in ItemTypes.txt: scrolls, organs, essences, tokens, box, etc.)
    /// - Quest weapons, amulets, keys, and player ears
    pub fn isQuestItem(code: u32, item_type: i16) bool {
        if (item_type == 39) return true;
        if (code == cfg.parseCode("box")) return true;

        return code == cfg.parseCode("vip") or // Amulet of the Viper
            code == cfg.parseCode("msf") or // Staff of Kings
            code == cfg.parseCode("hst") or // Horadric Staff
            code == cfg.parseCode("hfh") or // Hellforge Hammer
            code == cfg.parseCode("hdm") or // Horadric Malus
            code == cfg.parseCode("qf1") or // Khalim's Flail
            code == cfg.parseCode("qf2") or // Super Khalim's Flail
            code == cfg.parseCode("g33") or // Gidbinn
            code == cfg.parseCode("d33") or // Decoy Dagger
            code == cfg.parseCode("leg") or // Wirt's Leg
            code == cfg.parseCode("luv") or // Mephisto's Key
            code == cfg.parseCode("ear"); // Player Ear
    }

    /// Check if item is a Charm (cm1=Small, cm2=Large, cm3=Grand)
    pub fn isCharm(code: u32, item_type: i16) bool {
        if (code == cfg.parseCode("cm1") or code == cfg.parseCode("cm2") or code == cfg.parseCode("cm3")) {
            return true;
        }
        return item_type == 13 or item_type == 83 or item_type == 84 or item_type == 85;
    }

    /// Check if item is genuine equippable equipment (weapons, armors, helms, shields, boots, gloves, belts, rings, amulets).
    /// Strictly excludes quest items, charms, potions, scrolls, gems, runes, jewels, arrows/bolts, and materials.
    pub fn isEquippableAndNotCharm(code: u32, class_id: u32, item_type: i16) bool {
        if (isQuestItem(code, item_type)) return false;
        if (isCharm(code, item_type)) return false;
        if (class_id <= 509) return true;
        if (code == cfg.parseCode("amu") or code == cfg.parseCode("rin")) return true;
        return false;
    }

    /// Body Armor (Torso: ItemTypes.txt index 3)
    pub fn isBodyArmor(item_type: i16) bool {
        return item_type == 3;
    }

    /// Shield (Shield: 2, Voodoo Heads: 70, Auric Shields: 71)
    pub fn isShield(item_type: i16) bool {
        return item_type == 2 or item_type == 70 or item_type == 71;
    }

    /// Helm (Helm: 37, Primal Helm: 72, Pelt: 73, Circlet: 76)
    pub fn isHelm(item_type: i16) bool {
        return item_type == 37 or item_type == 72 or item_type == 73 or item_type == 76;
    }
};

test "RecipeContext pure item classification rules" {
    // Quest items
    try std.testing.expect(RecipeContext.isQuestItem(cfg.parseCode("box"), 39));
    try std.testing.expect(RecipeContext.isQuestItem(cfg.parseCode("leg"), 28));
    try std.testing.expect(!RecipeContext.isQuestItem(cfg.parseCode("rin"), 10));

    // Charms
    try std.testing.expect(RecipeContext.isCharm(cfg.parseCode("cm1"), 82));
    try std.testing.expect(RecipeContext.isCharm(cfg.parseCode("xxx"), 83));
    try std.testing.expect(!RecipeContext.isCharm(cfg.parseCode("uap"), 37));

    // Equippable checks
    try std.testing.expect(RecipeContext.isEquippableAndNotCharm(cfg.parseCode("uap"), 422, 37)); // Shako
    try std.testing.expect(RecipeContext.isEquippableAndNotCharm(cfg.parseCode("rin"), 522, 10)); // Ring
    try std.testing.expect(RecipeContext.isEquippableAndNotCharm(cfg.parseCode("amu"), 520, 12)); // Amulet
    try std.testing.expect(!RecipeContext.isEquippableAndNotCharm(cfg.parseCode("cm2"), 604, 83)); // Torch
    try std.testing.expect(!RecipeContext.isEquippableAndNotCharm(cfg.parseCode("r26"), 635, 74)); // Rune
    try std.testing.expect(!RecipeContext.isEquippableAndNotCharm(cfg.parseCode("jew"), 643, 58)); // Jewel
    try std.testing.expect(!RecipeContext.isEquippableAndNotCharm(cfg.parseCode("leg"), 10, 28)); // Wirt's Leg

    // EBUG armor categories
    try std.testing.expect(RecipeContext.isBodyArmor(3));
    try std.testing.expect(RecipeContext.isShield(71));
    try std.testing.expect(RecipeContext.isHelm(76));
    try std.testing.expect(!RecipeContext.isHelm(3));
}
