const std = @import("std");
const d2 = @import("d2engine.zig");

pub const CubeItem = struct {
    unit: *d2.UnitAny,
    data: *d2.ItemData,
    code: u32,
    class_id: u32,
    quality: u32,
    ilvl: u32,
};

pub const RecipeContext = struct {
    pGame: usize,
    pPlayer: usize,
    player_unit: *d2.UnitAny,
    cube_items: [16]CubeItem,
    cube_count: usize,

    pub fn findItemByCode(self: *const RecipeContext, code: u32, excluded_unit: ?*d2.UnitAny) ?*d2.UnitAny {
        for (self.cube_items[0..self.cube_count]) |item| {
            if (excluded_unit) |ex| {
                if (item.unit == ex) continue;
            }
            if (item.code == code) return item.unit;
        }
        return null;
    }

    pub fn countItemsByCode(self: *const RecipeContext, code: u32) usize {
        var cnt: usize = 0;
        for (self.cube_items[0..self.cube_count]) |item| {
            if (item.code == code) cnt += 1;
        }
        return cnt;
    }

    /// Check if item is an equippable equipment (weapons, armors, helms, shields, boots, gloves, belts, rings, amulets)
    /// Excludes charms (cm1, cm2, cm3), runes, gems, potions, scrolls, books, keys, quest items, and Horadric Cube.
    pub fn isEquippableAndNotCharm(code: u32, class_id: u32) bool {
        // Horadric Cube itself
        if (class_id == 549) return false;

        // Small Charm (cm1), Large Charm (cm2), Grand Charm (cm3)
        if (code == makeCode("cm1") or code == makeCode("cm2") or code == makeCode("cm3")) return false;

        // Exclude Quest items:
        // vip (Amulet of Viper), msf (Staff of Kings), hst (Horadric Staff),
        // hfh (Hellforge Hammer), qf1 (Khalim's Flail), qf2 (Super Khalim's Flail),
        // bbr (Book of Skill), j34 (Golden Bird), g34 (Potion of Life), bsd (Bark Scroll),
        // tr1 (Malah's Potion), xyz (Inifuss Potion), ear (Player Ear)
        if (code == makeCode("vip") or code == makeCode("msf") or code == makeCode("hst") or
            code == makeCode("hfh") or code == makeCode("qf1") or code == makeCode("qf2") or
            code == makeCode("bbr") or code == makeCode("j34") or code == makeCode("g34") or
            code == makeCode("bsd") or code == makeCode("tr1") or code == makeCode("xyz") or
            code == makeCode("ear") or code == makeCode("box") or code == makeCode("gld"))
        {
            return false;
        }

        // Exclude consumables, potions, scrolls, books, keys
        // Potions: hp*, mp*, rv*, vp*, yp*, wm*, elx
        // Scrolls & Books: tsc, isc, tbk, ibk
        // Keys: key
        // Tokens: toa, tes, ceh, bet, fed
        const b0: u8 = @truncate(code);
        const b1: u8 = @truncate(code >> 8);
        const b2: u8 = @truncate(code >> 16);

        // Runes: r01 ~ r33
        if (b0 == 'r' and b1 >= '0' and b1 <= '3' and b2 >= '0' and b2 <= '9') return false;

        // Gems: chipped/flawed/normal/flawless/perfect (g**, s**)
        // Gems start with g (gcv, gfv, gsv, glv, gpv...) or s (skz, skf...)
        if (code == makeCode("tbk") or code == makeCode("ibk") or
            code == makeCode("tsc") or code == makeCode("isc") or
            code == makeCode("key") or code == makeCode("elx") or
            code == makeCode("yps") or code == makeCode("wms") or code == makeCode("vps") or
            code == makeCode("hpo") or code == makeCode("hpf") or code == makeCode("hps") or
            code == makeCode("mpo") or code == makeCode("mpf") or code == makeCode("mps") or
            code == makeCode("rvs") or code == makeCode("rvl") or
            code == makeCode("jew") or code == makeCode("aqv") or code == makeCode("cqv") or
            code == makeCode("toa") or code == makeCode("tes") or code == makeCode("ceh") or
            code == makeCode("bet") or code == makeCode("fed"))

        {
            return false;
        }

        // Gems: g** or s** with 3 chars
        if ((b0 == 'g' or b0 == 's') and (b1 == 'c' or b1 == 'f' or b1 == 's' or b1 == 'l' or b1 == 'p' or b1 == 'k')) {
            // Gem codes: gpv, gpr, gpb, gpg, gpw, gpy, skz, etc.
            return false;
        }

        return true;
    }

    pub fn makeCode(str: []const u8) u32 {
        var buf = [4]u8{ ' ', ' ', ' ', ' ' };
        var i: usize = 0;
        for (str) |c| {
            if (c == 0 or c == ' ' or c == '\t' or c == '\r' or c == '\n') break;
            if (i < 4) {
                buf[i] = c;
                i += 1;
            }
        }
        return @as(u32, buf[0]) |
            (@as(u32, buf[1]) << 8) |
            (@as(u32, buf[2]) << 16) |
            (@as(u32, buf[3]) << 24);
    }

    /// Check if item is a Body Armor (Torso: type index 3 in ItemTypes.txt)
    pub fn isBodyArmor(class_id: u32) bool {
        const t = d2.getItemType(class_id);
        return t == 3;
    }

    /// Check if item is a Shield (Shield: 2, Voodoo Heads: 70, Auric Shields: 71)
    pub fn isShield(class_id: u32) bool {
        const t = d2.getItemType(class_id);
        return t == 2 or t == 70 or t == 71;
    }

    /// Check if item is a Helm (Helm: 37, Primal Helm: 72, Pelt: 73, Circlet: 76)
    pub fn isHelm(class_id: u32) bool {
        const t = d2.getItemType(class_id);
        return t == 37 or t == 72 or t == 73 or t == 76;
    }

    /// Check if item is a Weapon (class_id <= 306 in weapons.txt)
    pub fn isWeapon(class_id: u32) bool {
        return class_id <= 306;
    }
};

