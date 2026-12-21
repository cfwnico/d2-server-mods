//! Authoritative Unique Items & Armor Data Dictionary
//! Sourced from 114MPQ/Patch_D2.mpq.data/global/excel/
//! Generated automatically for Cube_Enhance Unique Maximize Recipe

const std = @import("std");

pub const VarPropType = enum(u8) {
    single_stat,
    ed_damage,
    all_stats,
    all_res,
    sockets,
};

pub const VarProperty = struct {
    prop_type: VarPropType,
    stat_id: u16,
    param: u16,
    min_val: i32,
    max_val: i32,
    name: [:0]const u8,
};

pub const UniqueItemDef = struct {
    name: [:0]const u8,
    base_code: u32,
    has_ed: bool,
    vars: []const VarProperty,
};

pub const ArmorDef = struct {
    minac: u16,
    maxac: u16,
};

pub fn getArmorDef(code: u32) ?ArmorDef {
    return switch (code) {
        0x20726161 => .{ .minac = 218, .maxac = 233 }, // aar
        0x20316162 => .{ .minac = 10, .maxac = 15 }, // ba1
        0x20326162 => .{ .minac = 15, .maxac = 20 }, // ba2
        0x20336162 => .{ .minac = 25, .maxac = 30 }, // ba3
        0x20346162 => .{ .minac = 30, .maxac = 35 }, // ba4
        0x20356162 => .{ .minac = 35, .maxac = 50 }, // ba5
        0x20366162 => .{ .minac = 55, .maxac = 68 }, // ba6
        0x20376162 => .{ .minac = 63, .maxac = 75 }, // ba7
        0x20386162 => .{ .minac = 78, .maxac = 90 }, // ba8
        0x20396162 => .{ .minac = 85, .maxac = 98 }, // ba9
        0x20616162 => .{ .minac = 93, .maxac = 120 }, // baa
        0x20626162 => .{ .minac = 102, .maxac = 147 }, // bab
        0x20636162 => .{ .minac = 105, .maxac = 150 }, // bac
        0x20646162 => .{ .minac = 111, .maxac = 156 }, // bad
        0x20656162 => .{ .minac = 114, .maxac = 159 }, // bae
        0x20666162 => .{ .minac = 117, .maxac = 168 }, // baf
        0x206D6862 => .{ .minac = 33, .maxac = 36 }, // bhm
        0x20737262 => .{ .minac = 65, .maxac = 68 }, // brs
        0x20687362 => .{ .minac = 10, .maxac = 30 }, // bsh
        0x20637562 => .{ .minac = 4, .maxac = 6 }, // buc
        0x20706163 => .{ .minac = 3, .maxac = 5 }, // cap
        0x206E6863 => .{ .minac = 72, .maxac = 75 }, // chn
        0x20306963 => .{ .minac = 20, .maxac = 30 }, // ci0
        0x20316963 => .{ .minac = 30, .maxac = 40 }, // ci1
        0x20326963 => .{ .minac = 40, .maxac = 50 }, // ci2
        0x20336963 => .{ .minac = 50, .maxac = 60 }, // ci3
        0x206E7263 => .{ .minac = 25, .maxac = 45 }, // crn
        0x20317264 => .{ .minac = 8, .maxac = 11 }, // dr1
        0x20327264 => .{ .minac = 4, .maxac = 15 }, // dr2
        0x20337264 => .{ .minac = 18, .maxac = 24 }, // dr3
        0x20347264 => .{ .minac = 12, .maxac = 28 }, // dr4
        0x20357264 => .{ .minac = 22, .maxac = 35 }, // dr5
        0x20367264 => .{ .minac = 52, .maxac = 62 }, // dr6
        0x20377264 => .{ .minac = 46, .maxac = 68 }, // dr7
        0x20387264 => .{ .minac = 67, .maxac = 81 }, // dr8
        0x20397264 => .{ .minac = 58, .maxac = 87 }, // dr9
        0x20617264 => .{ .minac = 73, .maxac = 98 }, // dra
        0x20627264 => .{ .minac = 101, .maxac = 145 }, // drb
        0x20637264 => .{ .minac = 98, .maxac = 147 }, // drc
        0x20647264 => .{ .minac = 107, .maxac = 152 }, // drd
        0x20657264 => .{ .minac = 103, .maxac = 155 }, // dre
        0x20667264 => .{ .minac = 109, .maxac = 159 }, // drf
        0x206C6866 => .{ .minac = 23, .maxac = 26 }, // fhl
        0x20646C66 => .{ .minac = 101, .maxac = 105 }, // fld
        0x206C7566 => .{ .minac = 150, .maxac = 161 }, // ful
        0x206D6867 => .{ .minac = 30, .maxac = 35 }, // ghm
        0x20687467 => .{ .minac = 128, .maxac = 135 }, // gth
        0x20737467 => .{ .minac = 30, .maxac = 35 }, // gts
        0x206C6268 => .{ .minac = 8, .maxac = 11 }, // hbl
        0x20746268 => .{ .minac = 12, .maxac = 15 }, // hbt
        0x206C6768 => .{ .minac = 12, .maxac = 15 }, // hgl
        0x20616C68 => .{ .minac = 21, .maxac = 24 }, // hla
        0x206D6C68 => .{ .minac = 15, .maxac = 18 }, // hlm
        0x2074696B => .{ .minac = 16, .maxac = 18 }, // kit
        0x206C626C => .{ .minac = 2, .maxac = 2 }, // lbl
        0x2074626C => .{ .minac = 2, .maxac = 3 }, // lbt
        0x2061656C => .{ .minac = 14, .maxac = 17 }, // lea
        0x206C676C => .{ .minac = 2, .maxac = 3 }, // lgl
        0x2067726C => .{ .minac = 12, .maxac = 14 }, // lrg
        0x2070746C => .{ .minac = 90, .maxac = 107 }, // ltp
        0x206C626D => .{ .minac = 5, .maxac = 5 }, // mbl
        0x2074626D => .{ .minac = 8, .maxac = 9 }, // mbt
        0x206C676D => .{ .minac = 8, .maxac = 9 }, // mgl
        0x206B736D => .{ .minac = 9, .maxac = 27 }, // msk
        0x2031656E => .{ .minac = 2, .maxac = 5 }, // ne1
        0x2032656E => .{ .minac = 4, .maxac = 8 }, // ne2
        0x2033656E => .{ .minac = 6, .maxac = 10 }, // ne3
        0x2034656E => .{ .minac = 10, .maxac = 16 }, // ne4
        0x2035656E => .{ .minac = 15, .maxac = 20 }, // ne5
        0x2036656E => .{ .minac = 38, .maxac = 48 }, // ne6
        0x2037656E => .{ .minac = 41, .maxac = 52 }, // ne7
        0x2038656E => .{ .minac = 44, .maxac = 55 }, // ne8
        0x2039656E => .{ .minac = 50, .maxac = 64 }, // ne9
        0x2061656E => .{ .minac = 58, .maxac = 70 }, // nea
        0x2062656E => .{ .minac = 95, .maxac = 139 }, // neb
        0x2064656E => .{ .minac = 98, .maxac = 142 }, // ned
        0x2065656E => .{ .minac = 100, .maxac = 146 }, // nee
        0x2066656E => .{ .minac = 103, .maxac = 148 }, // nef
        0x2067656E => .{ .minac = 96, .maxac = 141 }, // neg
        0x20316170 => .{ .minac = 8, .maxac = 12 }, // pa1
        0x20326170 => .{ .minac = 10, .maxac = 18 }, // pa2
        0x20336170 => .{ .minac = 16, .maxac = 26 }, // pa3
        0x20346170 => .{ .minac = 26, .maxac = 36 }, // pa4
        0x20356170 => .{ .minac = 30, .maxac = 40 }, // pa5
        0x20366170 => .{ .minac = 101, .maxac = 125 }, // pa6
        0x20376170 => .{ .minac = 113, .maxac = 137 }, // pa7
        0x20386170 => .{ .minac = 129, .maxac = 153 }, // pa8
        0x20396170 => .{ .minac = 144, .maxac = 168 }, // pa9
        0x20616170 => .{ .minac = 156, .maxac = 181 }, // paa
        0x20626170 => .{ .minac = 126, .maxac = 158 }, // pab
        0x20636170 => .{ .minac = 138, .maxac = 164 }, // pac
        0x20646170 => .{ .minac = 154, .maxac = 172 }, // pad
        0x20656170 => .{ .minac = 169, .maxac = 193 }, // pae
        0x20666170 => .{ .minac = 182, .maxac = 225 }, // paf
        0x20746C70 => .{ .minac = 108, .maxac = 116 }, // plt
        0x20697571 => .{ .minac = 8, .maxac = 11 }, // qui
        0x20676E72 => .{ .minac = 45, .maxac = 48 }, // rng
        0x206C6373 => .{ .minac = 57, .maxac = 60 }, // scl
        0x20706B73 => .{ .minac = 8, .maxac = 11 }, // skp
        0x206C6D73 => .{ .minac = 8, .maxac = 10 }, // sml
        0x206B7073 => .{ .minac = 15, .maxac = 25 }, // spk
        0x206C7073 => .{ .minac = 90, .maxac = 95 }, // spl
        0x20757473 => .{ .minac = 32, .maxac = 35 }, // stu
        0x206C6274 => .{ .minac = 6, .maxac = 6 }, // tbl
        0x20746274 => .{ .minac = 9, .maxac = 11 }, // tbt
        0x206C6774 => .{ .minac = 9, .maxac = 11 }, // tgl
        0x20776F74 => .{ .minac = 22, .maxac = 25 }, // tow
        0x20706175 => .{ .minac = 98, .maxac = 141 }, // uap
        0x20726175 => .{ .minac = 487, .maxac = 600 }, // uar
        0x206C6375 => .{ .minac = 390, .maxac = 496 }, // ucl
        0x20616575 => .{ .minac = 364, .maxac = 470 }, // uea
        0x20396875 => .{ .minac = 100, .maxac = 157 }, // uh9
        0x20626875 => .{ .minac = 62, .maxac = 71 }, // uhb
        0x20636875 => .{ .minac = 61, .maxac = 71 }, // uhc
        0x20676875 => .{ .minac = 62, .maxac = 71 }, // uhg
        0x206C6875 => .{ .minac = 110, .maxac = 154 }, // uhl
        0x206D6875 => .{ .minac = 114, .maxac = 159 }, // uhm
        0x206E6875 => .{ .minac = 399, .maxac = 505 }, // uhn
        0x20746975 => .{ .minac = 133, .maxac = 148 }, // uit
        0x20706B75 => .{ .minac = 101, .maxac = 145 }, // ukp
        0x20616C75 => .{ .minac = 369, .maxac = 474 }, // ula
        0x20626C75 => .{ .minac = 54, .maxac = 62 }, // ulb
        0x20636C75 => .{ .minac = 55, .maxac = 62 }, // ulc
        0x20646C75 => .{ .minac = 417, .maxac = 523 }, // uld
        0x20676C75 => .{ .minac = 54, .maxac = 62 }, // ulg
        0x206D6C75 => .{ .minac = 105, .maxac = 149 }, // ulm
        0x20746C75 => .{ .minac = 421, .maxac = 530 }, // ult
        0x20626D75 => .{ .minac = 59, .maxac = 67 }, // umb
        0x20636D75 => .{ .minac = 58, .maxac = 65 }, // umc
        0x20676D75 => .{ .minac = 59, .maxac = 67 }, // umg
        0x206C6D75 => .{ .minac = 108, .maxac = 123 }, // uml
        0x20676E75 => .{ .minac = 383, .maxac = 489 }, // ung
        0x20776F75 => .{ .minac = 145, .maxac = 161 }, // uow
        0x206B7075 => .{ .minac = 147, .maxac = 163 }, // upk
        0x206C7075 => .{ .minac = 410, .maxac = 517 }, // upl
        0x20677275 => .{ .minac = 119, .maxac = 135 }, // urg
        0x206E7275 => .{ .minac = 111, .maxac = 165 }, // urn
        0x20737275 => .{ .minac = 395, .maxac = 501 }, // urs
        0x20687375 => .{ .minac = 158, .maxac = 173 }, // ush
        0x206B7375 => .{ .minac = 101, .maxac = 154 }, // usk
        0x20627475 => .{ .minac = 59, .maxac = 68 }, // utb
        0x20637475 => .{ .minac = 59, .maxac = 66 }, // utc
        0x20677475 => .{ .minac = 59, .maxac = 68 }, // utg
        0x20687475 => .{ .minac = 433, .maxac = 541 }, // uth
        0x20707475 => .{ .minac = 410, .maxac = 524 }, // utp
        0x20737475 => .{ .minac = 153, .maxac = 170 }, // uts
        0x20757475 => .{ .minac = 375, .maxac = 481 }, // utu
        0x20637575 => .{ .minac = 95, .maxac = 110 }, // uuc
        0x20697575 => .{ .minac = 361, .maxac = 467 }, // uui
        0x206C7575 => .{ .minac = 446, .maxac = 557 }, // uul
        0x20627675 => .{ .minac = 56, .maxac = 65 }, // uvb
        0x20637675 => .{ .minac = 56, .maxac = 63 }, // uvc
        0x20677675 => .{ .minac = 56, .maxac = 65 }, // uvg
        0x206C6276 => .{ .minac = 3, .maxac = 3 }, // vbl
        0x20746276 => .{ .minac = 5, .maxac = 6 }, // vbt
        0x206C6776 => .{ .minac = 5, .maxac = 6 }, // vgl
        0x20706178 => .{ .minac = 45, .maxac = 53 }, // xap
        0x20726178 => .{ .minac = 417, .maxac = 450 }, // xar
        0x206C6378 => .{ .minac = 176, .maxac = 190 }, // xcl
        0x20616578 => .{ .minac = 111, .maxac = 126 }, // xea
        0x20396878 => .{ .minac = 60, .maxac = 125 }, // xh9
        0x20626878 => .{ .minac = 43, .maxac = 53 }, // xhb
        0x20676878 => .{ .minac = 43, .maxac = 53 }, // xhg
        0x206C6878 => .{ .minac = 75, .maxac = 84 }, // xhl
        0x206D6878 => .{ .minac = 85, .maxac = 98 }, // xhm
        0x206E6878 => .{ .minac = 198, .maxac = 213 }, // xhn
        0x20746978 => .{ .minac = 59, .maxac = 67 }, // xit
        0x20706B78 => .{ .minac = 52, .maxac = 62 }, // xkp
        0x20616C78 => .{ .minac = 122, .maxac = 136 }, // xla
        0x20626C78 => .{ .minac = 28, .maxac = 35 }, // xlb
        0x20646C78 => .{ .minac = 242, .maxac = 258 }, // xld
        0x20676C78 => .{ .minac = 28, .maxac = 35 }, // xlg
        0x206D6C78 => .{ .minac = 63, .maxac = 72 }, // xlm
        0x20746C78 => .{ .minac = 252, .maxac = 274 }, // xlt
        0x20626D78 => .{ .minac = 37, .maxac = 44 }, // xmb
        0x20676D78 => .{ .minac = 37, .maxac = 44 }, // xmg
        0x206C6D78 => .{ .minac = 47, .maxac = 55 }, // xml
        0x20676E78 => .{ .minac = 158, .maxac = 172 }, // xng
        0x20776F78 => .{ .minac = 68, .maxac = 78 }, // xow
        0x206B7078 => .{ .minac = 58, .maxac = 78 }, // xpk
        0x206C7078 => .{ .minac = 225, .maxac = 243 }, // xpl
        0x20677278 => .{ .minac = 53, .maxac = 61 }, // xrg
        0x206E7278 => .{ .minac = 78, .maxac = 113 }, // xrn
        0x20737278 => .{ .minac = 188, .maxac = 202 }, // xrs
        0x20687378 => .{ .minac = 50, .maxac = 150 }, // xsh
        0x206B7378 => .{ .minac = 54, .maxac = 86 }, // xsk
        0x20627478 => .{ .minac = 39, .maxac = 47 }, // xtb
        0x20677478 => .{ .minac = 39, .maxac = 47 }, // xtg
        0x20687478 => .{ .minac = 282, .maxac = 303 }, // xth
        0x20707478 => .{ .minac = 225, .maxac = 261 }, // xtp
        0x20737478 => .{ .minac = 80, .maxac = 93 }, // xts
        0x20757478 => .{ .minac = 138, .maxac = 153 }, // xtu
        0x20637578 => .{ .minac = 41, .maxac = 49 }, // xuc
        0x20697578 => .{ .minac = 102, .maxac = 117 }, // xui
        0x206C7578 => .{ .minac = 315, .maxac = 342 }, // xul
        0x20627678 => .{ .minac = 33, .maxac = 39 }, // xvb
        0x20677678 => .{ .minac = 33, .maxac = 39 }, // xvg
        0x2062687A => .{ .minac = 41, .maxac = 52 }, // zhb
        0x20626C7A => .{ .minac = 29, .maxac = 34 }, // zlb
        0x20626D7A => .{ .minac = 35, .maxac = 40 }, // zmb
        0x2062747A => .{ .minac = 37, .maxac = 42 }, // ztb
        0x2062767A => .{ .minac = 31, .maxac = 36 }, // zvb
        else => null,
    };
}

// Static variable arrays for unique items with variable properties
const VARS_0_The_Gnasher = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 70, .name = "Enhanced Damage" },
};
const VARS_1_Deathspade = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 70, .name = "Enhanced Damage" },
};
const VARS_2_Bladebone = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 30, .max_val = 50, .name = "Enhanced Damage" },
};
const VARS_3_Mindrend = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 51, .param = 0, .min_val = 12, .max_val = 15, .name = "Maximum Lightning Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 50, .max_val = 100, .name = "Attack Rating" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 100, .name = "Enhanced Damage" },
};
const VARS_4_Rakescar = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 75, .max_val = 150, .name = "Enhanced Damage" },
};
const VARS_5_Fechmars_Axe = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 90, .name = "Enhanced Damage" },
};
const VARS_6_Goreshovel = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 40, .max_val = 50, .name = "Enhanced Damage" },
};
const VARS_7_The_Chieftan = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 10, .max_val = 20, .name = "All Resistances" },
};
const VARS_8_Brainhew = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 10, .max_val = 13, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 80, .name = "Enhanced Damage" },
};
const VARS_9_The_Humongous = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 20, .max_val = 30, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 22, .param = 0, .min_val = 15, .max_val = 25, .name = "Maximum Damage" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 80, .max_val = 120, .name = "Enhanced Damage" },
};
const VARS_11_Maelstromwrath = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 74, .min_val = 1, .max_val = 3, .name = "+Skill (74)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 77, .min_val = 1, .max_val = 3, .name = "+Skill (77)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 66, .min_val = 1, .max_val = 3, .name = "+Skill (66)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 76, .min_val = 1, .max_val = 3, .name = "+Skill (76)" },
};
const VARS_12_Gravenspine = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 9, .param = 0, .min_val = 25, .max_val = 50, .name = "Mana" },
};
const VARS_14_Felloak = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 80, .name = "Enhanced Damage" },
};
const VARS_15_Knell_Striker = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 80, .name = "Enhanced Damage" },
};
const VARS_16_Rusthandle = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 60, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 122, .param = 0, .min_val = 50, .max_val = 60, .name = "Damage to Undead %" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 111, .min_val = 1, .max_val = 3, .name = "+Skill (111)" },
};
const VARS_17_Stormeye = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 80, .max_val = 120, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 110, .min_val = 3, .max_val = 5, .name = "+Skill (110)" },
};
const VARS_18_Stoutnail = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 78, .param = 0, .min_val = 3, .max_val = 10, .name = "Attacker Takes Damage" },
};
const VARS_19_Crushflange = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 60, .name = "Enhanced Damage" },
};
const VARS_21_The_Generals_Tan_Do_Li_Ga = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 60, .name = "Enhanced Damage" },
};
const VARS_22_Ironstone = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 100, .max_val = 150, .name = "Attack Rating" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 100, .max_val = 150, .name = "Enhanced Damage" },
};
const VARS_23_Bonesob = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 300, .name = "Enhanced Damage" },
};
const VARS_24_Steeldriver = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 250, .name = "Enhanced Damage" },
};
const VARS_26_Blood_Crescent = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 80, .name = "Enhanced Damage" },
};
const VARS_28_Gleamscythe = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 100, .name = "Enhanced Damage" },
};
const VARS_30_Griswolds_Edge = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 48, .param = 0, .min_val = 10, .max_val = 12, .name = "Minimum Fire Damage" },
    .{ .prop_type = .single_stat, .stat_id = 49, .param = 0, .min_val = 15, .max_val = 25, .name = "Maximum Fire Damage" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 80, .max_val = 120, .name = "Enhanced Damage" },
};
const VARS_31_Hellplague = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 80, .name = "Enhanced Damage" },
};
const VARS_32_Culwens_Point = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 80, .name = "Enhanced Damage" },
};
const VARS_34_Soulflay = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 4, .max_val = 10, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 100, .name = "Enhanced Damage" },
};
const VARS_35_Kinemils_Awl = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 100, .max_val = 150, .name = "Attack Rating" },
    .{ .prop_type = .single_stat, .stat_id = 49, .param = 0, .min_val = 20, .max_val = 40, .name = "Maximum Fire Damage" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 80, .max_val = 100, .name = "Enhanced Damage" },
};
const VARS_36_Blacktongue = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 60, .name = "Enhanced Damage" },
};
const VARS_37_Ripsaw = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 80, .max_val = 100, .name = "Enhanced Damage" },
};
const VARS_38_The_Patriarch = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 100, .max_val = 120, .name = "Enhanced Damage" },
};
const VARS_41_The_Jade_Tan_Do = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 100, .max_val = 150, .name = "Attack Rating" },
};
const VARS_44_Razortine = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 30, .max_val = 50, .name = "Enhanced Damage" },
};
const VARS_45_Bloodthief = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 8, .max_val = 12, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 70, .name = "Enhanced Damage" },
};
const VARS_47_The_Tannr_Gorerod = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 80, .max_val = 100, .name = "Enhanced Damage" },
};
const VARS_49_Steelgoad = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 80, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 73, .param = 0, .min_val = 20, .max_val = 40, .name = "Maximum Durability" },
};
const VARS_50_Soul_Harvest = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 90, .name = "Enhanced Damage" },
};
const VARS_51_The_Battlebranch = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 70, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 50, .max_val = 100, .name = "Attack Rating" },
};
const VARS_52_Woestave = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 20, .max_val = 40, .name = "Enhanced Damage" },
};
const VARS_54_Bane_Ash = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 50, .max_val = 60, .name = "Enhanced Damage" },
};
const VARS_55_Serpent_Lord = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 30, .max_val = 40, .name = "Enhanced Damage" },
};
const VARS_60_Witherstring = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 40, .max_val = 50, .name = "Enhanced Damage" },
};
const VARS_61_Rimeraven = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 70, .name = "Enhanced Damage" },
};
const VARS_62_Piercerib = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 40, .max_val = 60, .name = "Enhanced Damage" },
};
const VARS_63_Pullspite = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 90, .name = "Enhanced Damage" },
};
const VARS_64_Wizendraw = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 50, .max_val = 100, .name = "Attack Rating" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 80, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 335, .param = 0, .min_val = 20, .max_val = 35, .name = "To Enemy Cold Resistance %" },
};
const VARS_65_Hellclap = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 49, .param = 0, .min_val = 30, .max_val = 50, .name = "Maximum Fire Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 50, .max_val = 75, .name = "Attack Rating" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 90, .name = "Enhanced Damage" },
};
const VARS_66_Blastbark = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 130, .name = "Enhanced Damage" },
};
const VARS_69_Hellcast = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 70, .max_val = 80, .name = "Enhanced Damage" },
};
const VARS_70_Doomspittle = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 100, .name = "Enhanced Damage" },
};
const VARS_72_Tarnhelm = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 25, .max_val = 50, .name = "Magic Find %" },
};
const VARS_74_Duskdeep = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 10, .max_val = 20, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 30, .max_val = 50, .name = "Enhanced Defense" },
};
const VARS_77_Undead_Crown = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 30, .max_val = 60, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 124, .param = 0, .min_val = 50, .max_val = 100, .name = "Attack Rating vs Undead" },
};
const VARS_83_Darkglow = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 70, .max_val = 100, .name = "Enhanced Defense" },
};
const VARS_84_Hawkmail = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 80, .max_val = 100, .name = "Enhanced Defense" },
};
const VARS_85_Sparking_Mail = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 75, .max_val = 85, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 128, .param = 0, .min_val = 10, .max_val = 14, .name = "Attacker Takes Lightning Damage" },
};
const VARS_86_Venomsward = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 60, .max_val = 100, .name = "Enhanced Defense" },
};
const VARS_87_Iceblink = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 70, .max_val = 80, .name = "Enhanced Defense" },
};
const VARS_88_Boneflesh = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 100, .max_val = 120, .name = "Enhanced Defense" },
};
const VARS_89_Rockfleece = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 100, .max_val = 130, .name = "Enhanced Defense" },
};
const VARS_91_Goldskin = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
};
const VARS_92_Victors_Silk = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 100, .max_val = 120, .name = "Enhanced Defense" },
};
const VARS_94_Pelta_Lunata = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 30, .max_val = 40, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 73, .param = 0, .min_val = 8, .max_val = 12, .name = "Maximum Durability" },
};
const VARS_95_Umbral_Disk = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 40, .max_val = 50, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 73, .param = 0, .min_val = 10, .max_val = 15, .name = "Maximum Durability" },
};
const VARS_96_Stormguild = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 50, .max_val = 60, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 73, .param = 0, .min_val = 10, .max_val = 15, .name = "Maximum Durability" },
};
const VARS_97_Wall_of_the_Eyeless = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 30, .max_val = 40, .name = "Enhanced Defense" },
};
const VARS_98_Swordback_Hold = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 140, .param = 0, .min_val = 3, .max_val = 5, .name = "Extra Blood" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 30, .max_val = 60, .name = "Enhanced Defense" },
};
const VARS_99_Steelclash = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 60, .max_val = 100, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 73, .param = 0, .min_val = 15, .max_val = 20, .name = "Maximum Durability" },
};
const VARS_100_Bverrit_Keep = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 80, .max_val = 120, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 73, .param = 0, .min_val = 80, .max_val = 100, .name = "Maximum Durability" },
};
const VARS_101_The_Ward = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 30, .max_val = 50, .name = "All Resistances" },
};
const VARS_102_The_Hand_of_Broc = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 10, .max_val = 20, .name = "Enhanced Defense" },
};
const VARS_103_Bloodfist = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 10, .max_val = 20, .name = "Enhanced Defense" },
};
const VARS_104_Chance_Guards = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 25, .max_val = 40, .name = "Magic Find %" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 20, .max_val = 30, .name = "Enhanced Defense" },
};
const VARS_105_Magefist = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 20, .max_val = 30, .name = "Enhanced Defense" },
};
const VARS_106_Frostburn = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 10, .max_val = 20, .name = "Enhanced Defense" },
};
const VARS_107_Hotspur = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 10, .max_val = 20, .name = "Enhanced Defense" },
};
const VARS_108_Gorefoot = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 140, .param = 0, .min_val = 3, .max_val = 5, .name = "Extra Blood" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 20, .max_val = 30, .name = "Enhanced Defense" },
};
const VARS_109_Treads_of_Cthon = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 30, .max_val = 40, .name = "Enhanced Defense" },
};
const VARS_110_Goblin_Toe = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 50, .max_val = 60, .name = "Enhanced Defense" },
};
const VARS_111_Tearhaunch = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 60, .max_val = 80, .name = "Enhanced Defense" },
};
const VARS_113_Snakecord = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 20, .max_val = 30, .name = "Enhanced Defense" },
};
const VARS_114_Nightsmoke = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 30, .max_val = 50, .name = "Enhanced Defense" },
};
const VARS_115_Goldwrap = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 40, .max_val = 60, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 79, .param = 0, .min_val = 50, .max_val = 80, .name = "Extra Gold %" },
};
const VARS_116_Bladebuckle = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 80, .max_val = 100, .name = "Enhanced Defense" },
};
const VARS_118_The_Eye_of_Etlich = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 32, .param = 0, .min_val = 10, .max_val = 40, .name = "Defense vs Missile" },
    .{ .prop_type = .single_stat, .stat_id = 89, .param = 0, .min_val = 1, .max_val = 5, .name = "Light Radius" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 3, .max_val = 7, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 54, .param = 0, .min_val = 1, .max_val = 2, .name = "Minimum Cold Damage" },
    .{ .prop_type = .single_stat, .stat_id = 55, .param = 0, .min_val = 3, .max_val = 5, .name = "Maximum Cold Damage" },
    .{ .prop_type = .single_stat, .stat_id = 56, .param = 0, .min_val = 50, .max_val = 250, .name = "Cold Duration" },
};
const VARS_120_Nagelring = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 50, .max_val = 75, .name = "Attack Rating" },
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 15, .max_val = 30, .name = "Magic Find %" },
};
const VARS_121_Manald_Heal = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 4, .max_val = 7, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 74, .param = 0, .min_val = 5, .max_val = 8, .name = "Replenish Life" },
};
const VARS_129_Coldkill = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 190, .name = "Enhanced Damage" },
};
const VARS_130_Butcher_s_Pupil = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_131_Islestrike = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 170, .max_val = 190, .name = "Enhanced Damage" },
};
const VARS_132_Pompe_s_Wrath = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 140, .max_val = 170, .name = "Enhanced Damage" },
};
const VARS_133_Guardian_Naga = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Damage" },
};
const VARS_135_Spellsteel = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 12, .max_val = 15, .name = "Magic Damage Reduced" },
};
const VARS_137_Boneslayer_Blade = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Damage" },
};
const VARS_138_The_Minataur = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 15, .max_val = 20, .name = "Strength" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 140, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_143_Dark_Clan_Crusher = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 20, .max_val = 25, .name = "Bonus to Attack Rating %" },
};
const VARS_144_Zakarum_s_Hand = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Damage" },
};
const VARS_145_The_Fetid_Sprinkler = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 190, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 150, .max_val = 200, .name = "Attack Rating" },
};
const VARS_146_Hand_of_Blessed_Light = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 130, .max_val = 160, .name = "Enhanced Damage" },
};
const VARS_147_Fleshrender = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 130, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_148_Sureshrill_Frost = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Damage" },
};
const VARS_149_Moonfall = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 9, .max_val = 12, .name = "Magic Damage Reduced" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Damage" },
};
const VARS_150_Baezil_s_Vortex = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_152_Bloodtree_Stump = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Damage" },
};
const VARS_153_The_Gavel_of_Pain = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 130, .max_val = 160, .name = "Enhanced Damage" },
};
const VARS_154_Bloodletter = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 127, .min_val = 2, .max_val = 4, .name = "+Skill (127)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 151, .min_val = 1, .max_val = 3, .name = "+Skill (151)" },
};
const VARS_155_Coldsteel_Eye = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 250, .name = "Enhanced Damage" },
};
const VARS_156_Hexfire = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 140, .max_val = 160, .name = "Enhanced Damage" },
};
const VARS_157_Blade_of_Ali_Baba = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 60, .max_val = 120, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 2, .param = 0, .min_val = 5, .max_val = 15, .name = "Dexterity" },
};
const VARS_158_Ginther_s_Rift = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 7, .max_val = 12, .name = "Magic Damage Reduced" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 100, .max_val = 150, .name = "Enhanced Damage" },
};
const VARS_161_The_Atlantian = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 250, .name = "Enhanced Damage" },
};
const VARS_162_Crainte_Vomir = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_163_Bing_Sz_Wang = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 130, .max_val = 160, .name = "Enhanced Damage" },
};
const VARS_164_The_Vile_Husk = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_165_Cloudcrack = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_166_Todesfaelle_Flamme = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 120, .max_val = 160, .name = "Enhanced Damage" },
};
const VARS_167_Swordguard = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 10, .max_val = 20, .name = "All Resistances" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 170, .max_val = 180, .name = "Enhanced Damage" },
};
const VARS_168_Spineripper = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 240, .name = "Enhanced Damage" },
};
const VARS_169_Heart_Carver = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 190, .max_val = 240, .name = "Enhanced Damage" },
};
const VARS_172_The_Impaler = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 140, .max_val = 170, .name = "Enhanced Damage" },
};
const VARS_173_Kelpie_Snare = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 140, .max_val = 180, .name = "Enhanced Damage" },
};
const VARS_174_Soulfeast_Tine = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 190, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 150, .max_val = 250, .name = "Attack Rating" },
};
const VARS_175_Hone_Sundan = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_176_Spire_of_Honor = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_177_The_Meat_Scraper = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_178_Blackleach_Blade = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 100, .max_val = 140, .name = "Enhanced Damage" },
};
const VARS_179_Athena_s_Wrath = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 83, .param = 5, .min_val = 1, .max_val = 3, .name = "To Druid Skills" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Damage" },
};
const VARS_180_Pierre_Tombale_Couant = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 220, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 100, .max_val = 200, .name = "Attack Rating" },
};
const VARS_181_Husoldal_Evo = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 200, .max_val = 250, .name = "Attack Rating" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_182_Grim_s_Burning_Dead = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 140, .max_val = 180, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 200, .max_val = 250, .name = "Attack Rating" },
};
const VARS_184_Ribcracker = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 300, .name = "Enhanced Damage" },
};
const VARS_185_Chromatic_Ire = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 40, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 76, .param = 0, .min_val = 20, .max_val = 25, .name = "Maximum Life %" },
};
const VARS_186_Warpspear = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 50, .max_val = 1, .name = "*hit-skill" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 25, .max_val = 1, .name = "*gethit-skill" },
};
const VARS_188_Skystrike = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_189_Riphook = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 7, .max_val = 10, .name = "Life Stolen Per Hit %" },
};
const VARS_190_Kuko_Shakaku = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Damage" },
};
const VARS_191_Endlesshail = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 26, .min_val = 3, .max_val = 5, .name = "+Skill (26)" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Damage" },
};
const VARS_192_Whichwild_String = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 170, .name = "Enhanced Damage" },
};
const VARS_193_Cliffkiller = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 190, .max_val = 230, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 21, .param = 0, .min_val = 5, .max_val = 10, .name = "Minimum Damage" },
    .{ .prop_type = .single_stat, .stat_id = 22, .param = 0, .min_val = 20, .max_val = 30, .name = "Maximum Damage" },
};
const VARS_194_Magewrath = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 9, .max_val = 13, .name = "Magic Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 200, .max_val = 250, .name = "Attack Rating" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Damage" },
};
const VARS_195_Godstrike_Arch = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 250, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 100, .max_val = 150, .name = "Bonus to Attack Rating %" },
    .{ .prop_type = .single_stat, .stat_id = 122, .param = 0, .min_val = 100, .max_val = 200, .name = "Damage to Undead %" },
    .{ .prop_type = .single_stat, .stat_id = 121, .param = 0, .min_val = 100, .max_val = 200, .name = "Damage to Demons %" },
};
const VARS_196_Langer_Briser = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 170, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 30, .max_val = 60, .name = "Magic Find %" },
    .{ .prop_type = .single_stat, .stat_id = 22, .param = 0, .min_val = 10, .max_val = 30, .name = "Maximum Damage" },
};
const VARS_197_Pus_Spiter = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 220, .name = "Enhanced Damage" },
};
const VARS_198_Buriza_Do_Kyanon = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 75, .max_val = 150, .name = "Defense" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_201_Peasent_Crown = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 74, .param = 0, .min_val = 6, .max_val = 12, .name = "Replenish Life" },
};
const VARS_202_Rockstopper = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 41, .param = 0, .min_val = 20, .max_val = 40, .name = "Lightning Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 220, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 50, .name = "Fire Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 43, .param = 0, .min_val = 20, .max_val = 40, .name = "Cold Resistance" },
};
const VARS_203_Stealskull = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 200, .max_val = 240, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 30, .max_val = 50, .name = "Magic Find %" },
};
const VARS_204_Darksight_Helm = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 40, .name = "Fire Resistance" },
};
const VARS_205_Valkiry_Wing = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 83, .param = 0, .min_val = 1, .max_val = 2, .name = "To Amazon Skills" },
    .{ .prop_type = .single_stat, .stat_id = 138, .param = 0, .min_val = 2, .max_val = 4, .name = "Mana after each Kill" },
};
const VARS_206_Crown_of_Thieves = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 9, .max_val = 12, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 79, .param = 0, .min_val = 80, .max_val = 100, .name = "Extra Gold %" },
};
const VARS_207_Blackhorn_s_Face = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Defense" },
};
const VARS_208_Vampiregaze = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 6, .max_val = 8, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 6, .max_val = 8, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 36, .param = 0, .min_val = 15, .max_val = 20, .name = "Damage Reduced %" },
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 10, .max_val = 15, .name = "Magic Damage Reduced" },
};
const VARS_209_The_Spirit_Shroud = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 7, .max_val = 11, .name = "Magic Damage Reduced" },
};
const VARS_210_Skin_of_the_Vipermagi = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 35, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 9, .max_val = 13, .name = "Magic Damage Reduced" },
};
const VARS_211_Skin_of_the_Flayerd_One = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 74, .param = 0, .min_val = 15, .max_val = 25, .name = "Replenish Life" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 5, .max_val = 7, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 190, .name = "Enhanced Defense" },
};
const VARS_212_Ironpelt = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 10, .max_val = 16, .name = "Magic Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 34, .param = 0, .min_val = 15, .max_val = 20, .name = "Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 50, .max_val = 100, .name = "Enhanced Defense" },
};
const VARS_213_Spiritforge = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 160, .name = "Enhanced Defense" },
};
const VARS_214_Crow_Caw = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 3, .max_val = 5, .name = "*charged" },
};
const VARS_215_Shaftstop = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Defense" },
};
const VARS_216_Duriel_s_Shell = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_217_Skullder_s_Ire = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_218_Guardian_Angel = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 180, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_219_Toothrow = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 78, .param = 0, .min_val = 20, .max_val = 40, .name = "Attacker Takes Damage" },
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 40, .max_val = 60, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 220, .name = "Enhanced Defense" },
};
const VARS_220_Atma_s_Wail = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 160, .name = "Enhanced Defense" },
};
const VARS_221_Black_Hades = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 123, .param = 0, .min_val = 200, .max_val = 250, .name = "Attack Rating vs Demons" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 140, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 121, .param = 0, .min_val = 30, .max_val = 60, .name = "Damage to Demons %" },
};
const VARS_222_Corpsemourn = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Defense" },
};
const VARS_223_Que_Hegan_s_Wisdon = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 6, .max_val = 10, .name = "Magic Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 140, .max_val = 160, .name = "Enhanced Defense" },
};
const VARS_224_Visceratuant = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 100, .max_val = 150, .name = "Enhanced Defense" },
};
const VARS_225_Mosers_Blessed_Circle = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 180, .max_val = 220, .name = "Enhanced Defense" },
};
const VARS_226_Stormchaser = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 220, .name = "Enhanced Defense" },
};
const VARS_227_Tiamat_s_Rebuke = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 25, .max_val = 35, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 140, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_228_Kerke_s_Sanctuary = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 34, .param = 0, .min_val = 11, .max_val = 16, .name = "Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 14, .max_val = 18, .name = "Magic Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 180, .max_val = 240, .name = "Enhanced Defense" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 30, .name = "All Resistances" },
};
const VARS_229_Radimant_s_Sphere = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_230_Lidless_Wall = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 138, .param = 0, .min_val = 3, .max_val = 5, .name = "Mana after each Kill" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 80, .max_val = 130, .name = "Enhanced Defense" },
};
const VARS_231_Lance_Guard = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 70, .max_val = 120, .name = "Enhanced Defense" },
};
const VARS_232_Venom_Grip = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 15, .max_val = 25, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 130, .max_val = 160, .name = "Enhanced Defense" },
};
const VARS_233_Gravepalm = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 122, .param = 0, .min_val = 100, .max_val = 200, .name = "Damage to Undead %" },
    .{ .prop_type = .single_stat, .stat_id = 124, .param = 0, .min_val = 100, .max_val = 200, .name = "Attack Rating vs Undead" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 140, .max_val = 180, .name = "Enhanced Defense" },
};
const VARS_234_Ghoulhide = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 4, .max_val = 5, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 190, .name = "Enhanced Defense" },
};
const VARS_235_Lavagout = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_236_Hellmouth = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_237_Infernostride = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 79, .param = 0, .min_val = 40, .max_val = 70, .name = "Extra Gold %" },
};
const VARS_238_Waterwalk = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 180, .max_val = 210, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 7, .param = 0, .min_val = 45, .max_val = 65, .name = "Life" },
};
const VARS_239_Silkweave = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 190, .name = "Enhanced Defense" },
};
const VARS_240_Wartraveler = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 30, .max_val = 50, .name = "Magic Find %" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 190, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 78, .param = 0, .min_val = 5, .max_val = 10, .name = "Attacker Takes Damage" },
};
const VARS_241_Gorerider = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_242_String_of_Ears = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 10, .max_val = 15, .name = "Magic Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 36, .param = 0, .min_val = 10, .max_val = 15, .name = "Damage Reduced %" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 6, .max_val = 8, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Defense" },
};
const VARS_243_Razortail = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
};
const VARS_244_Gloomstrap = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
};
const VARS_245_Snowclash = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 130, .max_val = 170, .name = "Enhanced Defense" },
};
const VARS_246_Thudergod_s_Vigor = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_250_The_Gladiator_s_Bane = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 15, .max_val = 20, .name = "Magic Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 34, .param = 0, .min_val = 15, .max_val = 20, .name = "Damage Reduced" },
};
const VARS_251_Arkaine_s_Valor = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 127, .param = 0, .min_val = 1, .max_val = 2, .name = "To All Skills" },
    .{ .prop_type = .single_stat, .stat_id = 34, .param = 0, .min_val = 10, .max_val = 15, .name = "Damage Reduced" },
};
const VARS_252_Blackoak_Shield = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 160, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_257_Schaefer_s_Hammer = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 100, .max_val = 130, .name = "Enhanced Damage" },
};
const VARS_258_The_Cranium_Basher = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 240, .name = "Enhanced Damage" },
};
const VARS_259_Lightsabre = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 5, .max_val = 7, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
};
const VARS_260_Doombringer = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 250, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 5, .max_val = 7, .name = "Life Stolen Per Hit %" },
};
const VARS_261_The_Grandfather = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 250, .name = "Enhanced Damage" },
};
const VARS_264_Stormspire = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 250, .name = "Enhanced Damage" },
};
const VARS_266_Windforce = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 6, .max_val = 8, .name = "Mana Stolen Per Hit %" },
};
const VARS_268_Bul_Katho_s_Wedding_Band = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 3, .max_val = 5, .name = "Life Stolen Per Hit %" },
};
const VARS_271_Crescent_Moon = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 11, .max_val = 15, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 3, .max_val = 6, .name = "Life Stolen Per Hit %" },
};
const VARS_272_Mara_s_Kaleidoscope = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 30, .name = "All Resistances" },
};
const VARS_274_Dwarf_Star = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 12, .max_val = 15, .name = "Magic Damage Reduced" },
};
const VARS_275_Raven_Frost = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 2, .param = 0, .min_val = 15, .max_val = 20, .name = "Dexterity" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 150, .max_val = 250, .name = "Attack Rating" },
};
const VARS_277_Saracen_s_Chance = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 15, .max_val = 25, .name = "All Resistances" },
};
const VARS_279_Arreat_s_Face = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 3, .max_val = 6, .name = "Life Stolen Per Hit %" },
};
const VARS_280_Homunculus = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_281_Titan_s_Revenge = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 5, .max_val = 9, .name = "Life Stolen Per Hit %" },
};
const VARS_282_Lycander_s_Aim = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 5, .max_val = 8, .name = "Mana Stolen Per Hit %" },
};
const VARS_283_Lycander_s_Flank = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 5, .max_val = 9, .name = "Life Stolen Per Hit %" },
};
const VARS_285_Herald_of_Zakarum = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_286_Cutthroat1 = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 5, .max_val = 9, .name = "Life Stolen Per Hit %" },
};
const VARS_287_Jalal_s_Mane = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Defense" },
};
const VARS_288_The_Scalper = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 4, .max_val = 6, .name = "Life Stolen Per Hit %" },
};
const VARS_289_Bloodmoon = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 210, .max_val = 260, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 10, .max_val = 15, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 86, .param = 0, .min_val = 7, .max_val = 13, .name = "Life after each Kill" },
};
const VARS_290_Djinnslayer = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 190, .max_val = 240, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 121, .param = 0, .min_val = 100, .max_val = 150, .name = "Damage to Demons %" },
    .{ .prop_type = .single_stat, .stat_id = 123, .param = 0, .min_val = 200, .max_val = 300, .name = "Attack Rating vs Demons" },
    .{ .prop_type = .single_stat, .stat_id = 145, .param = 0, .min_val = 3, .max_val = 7, .name = "Lightning Absorb" },
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 3, .max_val = 6, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .sockets, .stat_id = 194, .param = 0, .min_val = 1, .max_val = 2, .name = "Sockets" },
};
const VARS_291_Deathbit = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 130, .max_val = 180, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 200, .max_val = 450, .name = "Attack Rating" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 7, .max_val = 9, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 4, .max_val = 6, .name = "Mana Stolen Per Hit %" },
};
const VARS_292_Warshrike = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 250, .name = "Enhanced Damage" },
};
const VARS_293_Gutsiphon = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 220, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 12, .max_val = 18, .name = "Life Stolen Per Hit %" },
};
const VARS_294_Razoredge = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 175, .max_val = 225, .name = "Enhanced Damage" },
};
const VARS_296_Demonlimb = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 230, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 7, .max_val = 13, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 39, .param = 0, .min_val = 15, .max_val = 20, .name = "Fire Resistance" },
};
const VARS_297_Steelshade = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 100, .max_val = 130, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 143, .param = 0, .min_val = 5, .max_val = 11, .name = "Fire Absorb" },
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 4, .max_val = 8, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 74, .param = 0, .min_val = 10, .max_val = 18, .name = "Replenish Life" },
};
const VARS_298_Tomb_Reaver = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 280, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 122, .param = 0, .min_val = 150, .max_val = 230, .name = "Damage to Undead %" },
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 50, .max_val = 80, .name = "Magic Find %" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 30, .max_val = 50, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 124, .param = 0, .min_val = 250, .max_val = 350, .name = "Attack Rating vs Undead" },
    .{ .prop_type = .single_stat, .stat_id = 86, .param = 0, .min_val = 10, .max_val = 14, .name = "Life after each Kill" },
    .{ .prop_type = .sockets, .stat_id = 194, .param = 0, .min_val = 1, .max_val = 3, .name = "Sockets" },
};
const VARS_299_Deaths_s_Web = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 336, .param = 0, .min_val = 40, .max_val = 50, .name = "To Enemy Poison Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 86, .param = 0, .min_val = 7, .max_val = 12, .name = "Life after each Kill" },
    .{ .prop_type = .single_stat, .stat_id = 138, .param = 0, .min_val = 7, .max_val = 12, .name = "Mana after each Kill" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 7, .min_val = 1, .max_val = 2, .name = "To Skill Tab" },
};
const VARS_300_Nature_s_Peace = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 34, .param = 0, .min_val = 7, .max_val = 11, .name = "Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 45, .param = 0, .min_val = 20, .max_val = 30, .name = "Poison Resistance" },
};
const VARS_301_Azurewrath = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 230, .max_val = 270, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 151, .param = 119, .min_val = 10, .max_val = 13, .name = "Aura (Sanctuary)" },
    .{ .prop_type = .all_stats, .stat_id = 0, .param = 0, .min_val = 5, .max_val = 10, .name = "All Attributes" },
};
const VARS_302_Seraph_s_Hymn = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 11, .min_val = 1, .max_val = 2, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 121, .param = 0, .min_val = 25, .max_val = 50, .name = "Damage to Demons %" },
    .{ .prop_type = .single_stat, .stat_id = 122, .param = 0, .min_val = 25, .max_val = 50, .name = "Damage to Undead %" },
    .{ .prop_type = .single_stat, .stat_id = 123, .param = 0, .min_val = 150, .max_val = 250, .name = "Attack Rating vs Demons" },
    .{ .prop_type = .single_stat, .stat_id = 124, .param = 0, .min_val = 150, .max_val = 250, .name = "Attack Rating vs Undead" },
};
const VARS_304_Fleshripper = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 300, .name = "Enhanced Damage" },
};
const VARS_306_Horizon_s_Tornado = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 230, .max_val = 280, .name = "Enhanced Damage" },
};
const VARS_307_Stone_Crusher = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 280, .max_val = 320, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 20, .max_val = 30, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 111, .param = 0, .min_val = 10, .max_val = 30, .name = "Damage" },
};
const VARS_308_Jadetalon = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 190, .max_val = 240, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 10, .max_val = 15, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 40, .max_val = 50, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 19, .min_val = 1, .max_val = 2, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 20, .min_val = 1, .max_val = 2, .name = "To Skill Tab" },
};
const VARS_309_Shadowdancer = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 70, .max_val = 100, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 2, .param = 0, .min_val = 15, .max_val = 25, .name = "Dexterity" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 19, .min_val = 1, .max_val = 2, .name = "To Skill Tab" },
};
const VARS_310_Cerebus = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 130, .max_val = 140, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 16, .min_val = 2, .max_val = 4, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 7, .max_val = 10, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 60, .max_val = 120, .name = "Bonus to Attack Rating %" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 232, .min_val = 1, .max_val = 2, .name = "+Skill (feral rage)" },
};
const VARS_311_Tyrael_s_Might = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 121, .param = 0, .min_val = 50, .max_val = 100, .name = "Damage to Demons %" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 30, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 20, .max_val = 30, .name = "Strength" },
};
const VARS_312_Souldrain = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 90, .max_val = 120, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 4, .max_val = 7, .name = "Mana Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 4, .max_val = 7, .name = "Life Stolen Per Hit %" },
};
const VARS_313_Runemaster = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 220, .max_val = 270, .name = "Enhanced Damage" },
    .{ .prop_type = .sockets, .stat_id = 194, .param = 0, .min_val = 3, .max_val = 5, .name = "Sockets" },
};
const VARS_314_Deathcleaver = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 230, .max_val = 280, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 86, .param = 0, .min_val = 6, .max_val = 9, .name = "Life after each Kill" },
};
const VARS_315_Executioner_s_Justice = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 240, .max_val = 290, .name = "Enhanced Damage" },
};
const VARS_316_Stoneraven = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 230, .max_val = 280, .name = "Enhanced Damage" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 30, .max_val = 50, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 400, .max_val = 600, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 2, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
};
const VARS_317_Leviathan = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 170, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 100, .max_val = 150, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 36, .param = 0, .min_val = 15, .max_val = 25, .name = "Damage Reduced %" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 40, .max_val = 50, .name = "Strength" },
};
const VARS_319_Wisp = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 144, .param = 0, .min_val = 10, .max_val = 20, .name = "Lightning Absorb %" },
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 10, .max_val = 20, .name = "Magic Find %" },
};
const VARS_320_Gargoyle_s_Bite = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 230, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 9, .max_val = 15, .name = "Life Stolen Per Hit %" },
};
const VARS_321_Lacerator = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 210, .name = "Enhanced Damage" },
};
const VARS_322_Mang_Song_s_Lesson = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 333, .param = 0, .min_val = 7, .max_val = 15, .name = "To Enemy Fire Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 334, .param = 0, .min_val = 7, .max_val = 15, .name = "To Enemy Lightning Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 335, .param = 0, .min_val = 7, .max_val = 15, .name = "To Enemy Cold Resistance %" },
};
const VARS_323_Viperfork = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 190, .max_val = 240, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 200, .max_val = 250, .name = "Attack Rating" },
    .{ .prop_type = .single_stat, .stat_id = 45, .param = 0, .min_val = 30, .max_val = 50, .name = "Poison Resistance" },
};
const VARS_324_Ethereal_Edge = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 143, .param = 0, .min_val = 10, .max_val = 12, .name = "Fire Absorb" },
    .{ .prop_type = .single_stat, .stat_id = 121, .param = 0, .min_val = 150, .max_val = 200, .name = "Damage to Demons %" },
    .{ .prop_type = .single_stat, .stat_id = 139, .param = 0, .min_val = 5, .max_val = 10, .name = "Life after each Demon Kill" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 270, .max_val = 350, .name = "Attack Rating" },
};
const VARS_325_Demonhorn_s_Edge = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 160, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 3, .max_val = 6, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 78, .param = 0, .min_val = 55, .max_val = 77, .name = "Attacker Takes Damage" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 12, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 13, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 14, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
};
const VARS_326_The_Reaper_s_Toll = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 190, .max_val = 240, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 11, .max_val = 15, .name = "Life Stolen Per Hit %" },
};
const VARS_327_Spiritkeeper = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 170, .max_val = 190, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 145, .param = 0, .min_val = 9, .max_val = 14, .name = "Lightning Absorb" },
    .{ .prop_type = .single_stat, .stat_id = 39, .param = 0, .min_val = 30, .max_val = 40, .name = "Fire Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 148, .param = 0, .min_val = 15, .max_val = 25, .name = "Cold Absorb %" },
    .{ .prop_type = .single_stat, .stat_id = 83, .param = 5, .min_val = 1, .max_val = 2, .name = "To Druid Skills" },
};
const VARS_328_Hellrack = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 230, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 100, .max_val = 150, .name = "Bonus to Attack Rating %" },
};
const VARS_329_Alma_Negra = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 180, .max_val = 210, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 83, .param = 3, .min_val = 1, .max_val = 2, .name = "To Paladin Skills" },
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 5, .max_val = 9, .name = "Magic Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 40, .max_val = 75, .name = "Bonus to Attack Rating %" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 40, .max_val = 75, .name = "Enhanced Damage" },
};
const VARS_330_Darkforge_Spawn = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 140, .max_val = 180, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 6, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 7, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 8, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
};
const VARS_331_Widowmaker = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 97, .param = 22, .min_val = 3, .max_val = 5, .name = "+Oskill (Guided Arrow)" },
};
const VARS_332_Bloodraven_s_Charge = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 230, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 200, .max_val = 300, .name = "Bonus to Attack Rating %" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 0, .min_val = 2, .max_val = 4, .name = "To Skill Tab" },
};
const VARS_333_Ghostflame = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 190, .max_val = 240, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 62, .param = 0, .min_val = 10, .max_val = 15, .name = "Mana Stolen Per Hit %" },
};
const VARS_334_Shadowkiller = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 170, .max_val = 220, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 138, .param = 0, .min_val = 10, .max_val = 15, .name = "Mana after each Kill" },
};
const VARS_335_Gimmershred = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 210, .name = "Enhanced Damage" },
};
const VARS_336_Griffon_s_Eye = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 100, .max_val = 200, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 330, .param = 0, .min_val = 10, .max_val = 15, .name = "To Lightning Skill Damage %" },
    .{ .prop_type = .single_stat, .stat_id = 334, .param = 0, .min_val = 15, .max_val = 20, .name = "To Enemy Lightning Resistance %" },
};
const VARS_337_Windhammer = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 230, .name = "Enhanced Damage" },
};
const VARS_338_Thunderstroke = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 200, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 2, .min_val = 2, .max_val = 4, .name = "To Skill Tab" },
};
const VARS_340_Demon_s_Arch = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 160, .max_val = 210, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 6, .max_val = 12, .name = "Life Stolen Per Hit %" },
};
const VARS_341_Boneflame = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 83, .param = 2, .min_val = 2, .max_val = 3, .name = "To Necromancer Skills" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 30, .name = "All Resistances" },
};
const VARS_342_Steelpillar = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 210, .max_val = 260, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 50, .max_val = 80, .name = "Enhanced Defense" },
};
const VARS_343_Nightwing_s_Veil = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 90, .max_val = 120, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 2, .param = 0, .min_val = 10, .max_val = 20, .name = "Dexterity" },
    .{ .prop_type = .single_stat, .stat_id = 149, .param = 0, .min_val = 5, .max_val = 9, .name = "Cold Absorb" },
    .{ .prop_type = .single_stat, .stat_id = 331, .param = 0, .min_val = 8, .max_val = 15, .name = "To Cold Skill Damage %" },
};
const VARS_344_Crown_of_Ages = [_]VarProperty{
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 30, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 100, .max_val = 150, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 36, .param = 0, .min_val = 10, .max_val = 15, .name = "Damage Reduced %" },
    .{ .prop_type = .sockets, .stat_id = 194, .param = 0, .min_val = 1, .max_val = 2, .name = "Sockets" },
};
const VARS_345_Andariel_s_Visage = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 100, .max_val = 150, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 25, .max_val = 30, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 8, .max_val = 10, .name = "Life Stolen Per Hit %" },
};
const VARS_347_Dragonscale = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 170, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 142, .param = 0, .min_val = 10, .max_val = 20, .name = "Fire Absorb %" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 15, .max_val = 25, .name = "Strength" },
};
const VARS_348_Steel_Carapice = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 190, .max_val = 220, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 34, .param = 0, .min_val = 9, .max_val = 14, .name = "Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 43, .param = 0, .min_val = 40, .max_val = 60, .name = "Cold Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 27, .param = 0, .min_val = 10, .max_val = 15, .name = "Regenerate Mana %" },
};
const VARS_349_Medusa_s_Gaze = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 150, .max_val = 180, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 5, .max_val = 9, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 43, .param = 0, .min_val = 40, .max_val = 80, .name = "Cold Resistance" },
};
const VARS_350_Ravenlore = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 15, .max_val = 25, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 1, .param = 0, .min_val = 20, .max_val = 30, .name = "Energy" },
    .{ .prop_type = .single_stat, .stat_id = 333, .param = 0, .min_val = 10, .max_val = 20, .name = "To Enemy Fire Resistance %" },
};
const VARS_351_Boneshade = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 67, .min_val = 4, .max_val = 5, .name = "+Skill (Teeth)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 68, .min_val = 4, .max_val = 5, .name = "+Skill (Bone Armor)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 84, .min_val = 2, .max_val = 3, .name = "+Skill (Bone Spear)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 93, .min_val = 1, .max_val = 2, .name = "+Skill (Bone Spirit)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 78, .min_val = 2, .max_val = 3, .name = "+Skill (Bone Wall)" },
};
const VARS_353_Flamebellow = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 170, .max_val = 240, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 142, .param = 0, .min_val = 20, .max_val = 30, .name = "Fire Absorb %" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 10, .max_val = 20, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 3, .param = 0, .min_val = 5, .max_val = 10, .name = "Vitality" },
    .{ .prop_type = .single_stat, .stat_id = 97, .param = 41, .min_val = 12, .max_val = 18, .name = "+Oskill (Inferno)" },
};
const VARS_354_Fathom = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 331, .param = 0, .min_val = 15, .max_val = 30, .name = "To Cold Skill Damage %" },
    .{ .prop_type = .single_stat, .stat_id = 39, .param = 0, .min_val = 25, .max_val = 40, .name = "Fire Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 41, .param = 0, .min_val = 25, .max_val = 40, .name = "Lightning Resistance" },
};
const VARS_355_Wolfhowl = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 14, .min_val = 2, .max_val = 3, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 8, .max_val = 15, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 2, .param = 0, .min_val = 8, .max_val = 15, .name = "Dexterity" },
    .{ .prop_type = .single_stat, .stat_id = 3, .param = 0, .min_val = 8, .max_val = 15, .name = "Vitality" },
    .{ .prop_type = .single_stat, .stat_id = 97, .param = 223, .min_val = 3, .max_val = 6, .name = "+Oskill (Wearwolf)" },
    .{ .prop_type = .single_stat, .stat_id = 97, .param = 224, .min_val = 3, .max_val = 6, .name = "+Oskill (Shape Shifting)" },
    .{ .prop_type = .single_stat, .stat_id = 97, .param = 232, .min_val = 3, .max_val = 6, .name = "+Oskill (Feral Rage)" },
};
const VARS_356_Spirit_Ward = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 130, .max_val = 180, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 149, .param = 0, .min_val = 6, .max_val = 11, .name = "Cold Absorb" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 30, .max_val = 40, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 20, .param = 0, .min_val = 20, .max_val = 30, .name = "Increased Chance of Blocking %" },
};
const VARS_357_Kira_s_Guardian = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 50, .max_val = 120, .name = "Defense" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 50, .max_val = 70, .name = "All Resistances" },
};
const VARS_358_Ormus__Robes = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 10, .max_val = 20, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 329, .param = 0, .min_val = 10, .max_val = 15, .name = "To Fire Skill Damage %" },
    .{ .prop_type = .single_stat, .stat_id = 331, .param = 0, .min_val = 10, .max_val = 15, .name = "To Cold Skill Damage %" },
    .{ .prop_type = .single_stat, .stat_id = 330, .param = 0, .min_val = 10, .max_val = 15, .name = "To Lightning Skill Damage %" },
    .{ .prop_type = .single_stat, .stat_id = 27, .param = 0, .min_val = 10, .max_val = 15, .name = "Regenerate Mana %" },
};
const VARS_359_Gheed_s_Fortune = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 20, .max_val = 40, .name = "Magic Find %" },
    .{ .prop_type = .single_stat, .stat_id = 79, .param = 0, .min_val = 80, .max_val = 160, .name = "Extra Gold %" },
    .{ .prop_type = .single_stat, .stat_id = 87, .param = 0, .min_val = 10, .max_val = 15, .name = "Reduced Vendor Prices %" },
};
const VARS_360_Stormlash = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 240, .max_val = 300, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 145, .param = 0, .min_val = 3, .max_val = 9, .name = "Lightning Absorb" },
};
const VARS_361_Halaberd_s_Reign = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 140, .max_val = 170, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 74, .param = 0, .min_val = 15, .max_val = 23, .name = "Replenish Life" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 149, .min_val = 1, .max_val = 2, .name = "+Skill (Battle Orders)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 155, .min_val = 1, .max_val = 2, .name = "+Skill (Battle Command)" },
};
const VARS_363_Spike_Thorn = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 120, .max_val = 150, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 36, .param = 0, .min_val = 15, .max_val = 20, .name = "Damage Reduced %" },
};
const VARS_364_Dracul_s_Grasp = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 90, .max_val = 120, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 7, .max_val = 10, .name = "Life Stolen Per Hit %" },
    .{ .prop_type = .single_stat, .stat_id = 86, .param = 0, .min_val = 5, .max_val = 10, .name = "Life after each Kill" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 10, .max_val = 15, .name = "Strength" },
};
const VARS_365_Frostwind = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 230, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 148, .param = 0, .min_val = 7, .max_val = 15, .name = "Cold Absorb %" },
    .{ .prop_type = .single_stat, .stat_id = 97, .param = 230, .min_val = 7, .max_val = 14, .name = "+Oskill (Arctic Blast)" },
};
const VARS_366_Templar_s_Might = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 170, .max_val = 220, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 32, .param = 0, .min_val = 250, .max_val = 300, .name = "Defense vs Missile" },
    .{ .prop_type = .single_stat, .stat_id = 11, .param = 0, .min_val = 40, .max_val = 50, .name = "Maximum Stamina" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 10, .max_val = 15, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 3, .param = 0, .min_val = 10, .max_val = 15, .name = "Vitality" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 10, .min_val = 1, .max_val = 2, .name = "To Skill Tab" },
};
const VARS_367_Eschuta_s_temper = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 83, .param = 1, .min_val = 1, .max_val = 3, .name = "To Sorceress Skills" },
    .{ .prop_type = .single_stat, .stat_id = 329, .param = 0, .min_val = 10, .max_val = 20, .name = "To Fire Skill Damage %" },
    .{ .prop_type = .single_stat, .stat_id = 330, .param = 0, .min_val = 10, .max_val = 20, .name = "To Lightning Skill Damage %" },
    .{ .prop_type = .single_stat, .stat_id = 1, .param = 0, .min_val = 20, .max_val = 30, .name = "Energy" },
};
const VARS_368_Firelizard_s_Talons = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 200, .max_val = 270, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 20, .min_val = 1, .max_val = 3, .name = "To Skill Tab" },
    .{ .prop_type = .single_stat, .stat_id = 39, .param = 0, .min_val = 40, .max_val = 70, .name = "Fire Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 262, .min_val = 1, .max_val = 2, .name = "+Skill (Wake of Fire Sentry)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 272, .min_val = 1, .max_val = 2, .name = "+Skill (Inferno Sentry)" },
};
const VARS_369_Sandstorm_Trek = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 140, .max_val = 170, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 45, .param = 0, .min_val = 40, .max_val = 70, .name = "Poison Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 10, .max_val = 15, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 3, .param = 0, .min_val = 10, .max_val = 15, .name = "Vitality" },
};
const VARS_370_Marrowwalk = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 170, .max_val = 200, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 10, .max_val = 20, .name = "Strength" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 69, .min_val = 1, .max_val = 2, .name = "+Skill (Skeleton Mastery)" },
};
const VARS_371_Heaven_s_Light = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 250, .max_val = 300, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 139, .param = 0, .min_val = 15, .max_val = 20, .name = "Life after each Demon Kill" },
    .{ .prop_type = .sockets, .stat_id = 194, .param = 0, .min_val = 1, .max_val = 3, .name = "Sockets" },
    .{ .prop_type = .single_stat, .stat_id = 83, .param = 3, .min_val = 2, .max_val = 3, .name = "To Paladin Skills" },
};
const VARS_373_Arachnid_Mesh = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 90, .max_val = 120, .name = "Enhanced Defense" },
};
const VARS_374_Nosferatu_s_Coil = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 5, .max_val = 7, .name = "Life Stolen Per Hit %" },
};
const VARS_375_Metalgrid = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 300, .max_val = 350, .name = "Defense" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 25, .max_val = 35, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 19, .param = 0, .min_val = 400, .max_val = 450, .name = "Attack Rating" },
};
const VARS_376_Verdugo_s_Hearty_Cord = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 16, .param = 0, .min_val = 90, .max_val = 140, .name = "Enhanced Defense" },
    .{ .prop_type = .single_stat, .stat_id = 3, .param = 0, .min_val = 30, .max_val = 40, .name = "Vitality" },
    .{ .prop_type = .single_stat, .stat_id = 11, .param = 0, .min_val = 100, .max_val = 120, .name = "Maximum Stamina" },
    .{ .prop_type = .single_stat, .stat_id = 36, .param = 0, .min_val = 10, .max_val = 15, .name = "Damage Reduced %" },
    .{ .prop_type = .single_stat, .stat_id = 74, .param = 0, .min_val = 10, .max_val = 13, .name = "Replenish Life" },
};
const VARS_378_Carrion_Wind = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 32, .param = 0, .min_val = 100, .max_val = 160, .name = "Defense vs Missile" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 6, .max_val = 9, .name = "Life Stolen Per Hit %" },
};
const VARS_379_Giantskull = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 250, .max_val = 320, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 25, .max_val = 35, .name = "Strength" },
    .{ .prop_type = .sockets, .stat_id = 194, .param = 0, .min_val = 1, .max_val = 2, .name = "Sockets" },
};
const VARS_380_Ironward = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 240, .max_val = 290, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 150, .max_val = 200, .name = "Bonus to Attack Rating %" },
    .{ .prop_type = .single_stat, .stat_id = 34, .param = 0, .min_val = 4, .max_val = 7, .name = "Damage Reduced" },
    .{ .prop_type = .single_stat, .stat_id = 111, .param = 0, .min_val = 40, .max_val = 85, .name = "Damage" },
    .{ .prop_type = .single_stat, .stat_id = 188, .param = 9, .min_val = 2, .max_val = 4, .name = "To Skill Tab" },
};
const VARS_381_Annihilus = [_]VarProperty{
    .{ .prop_type = .all_stats, .stat_id = 0, .param = 0, .min_val = 10, .max_val = 20, .name = "All Attributes" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 10, .max_val = 20, .name = "All Resistances" },
    .{ .prop_type = .single_stat, .stat_id = 85, .param = 0, .min_val = 5, .max_val = 10, .name = "Extra Experience %" },
};
const VARS_382_Arioc_s_Needle = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 180, .max_val = 230, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 127, .param = 0, .min_val = 2, .max_val = 4, .name = "To All Skills" },
};
const VARS_383_Cranebeak = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 240, .max_val = 300, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 80, .param = 0, .min_val = 20, .max_val = 50, .name = "Magic Find %" },
};
const VARS_384_Nord_s_Tenderizer = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 270, .max_val = 330, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 134, .param = 0, .min_val = 2, .max_val = 4, .name = "Freezes Target" },
    .{ .prop_type = .single_stat, .stat_id = 119, .param = 0, .min_val = 150, .max_val = 180, .name = "Bonus to Attack Rating %" },
    .{ .prop_type = .single_stat, .stat_id = 148, .param = 0, .min_val = 5, .max_val = 15, .name = "Cold Absorb %" },
};
const VARS_385_Earthshifter = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 250, .max_val = 300, .name = "Enhanced Damage" },
};
const VARS_386_Wraithflight = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 150, .max_val = 190, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 60, .param = 0, .min_val = 9, .max_val = 13, .name = "Life Stolen Per Hit %" },
};
const VARS_387_Bonehew = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 270, .max_val = 320, .name = "Enhanced Damage" },
};
const VARS_388_Ondal_s_Wisdom = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 1, .param = 0, .min_val = 40, .max_val = 50, .name = "Energy" },
    .{ .prop_type = .single_stat, .stat_id = 127, .param = 0, .min_val = 2, .max_val = 4, .name = "To All Skills" },
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 450, .max_val = 550, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 35, .param = 0, .min_val = 5, .max_val = 8, .name = "Magic Damage Reduced" },
};
const VARS_389_The_Reedeemer = [_]VarProperty{
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 250, .max_val = 300, .name = "Enhanced Damage" },
    .{ .prop_type = .single_stat, .stat_id = 121, .param = 0, .min_val = 200, .max_val = 250, .name = "Damage to Demons %" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 124, .min_val = 2, .max_val = 4, .name = "+Skill (Redemption)" },
    .{ .prop_type = .single_stat, .stat_id = 107, .param = 101, .min_val = 2, .max_val = 4, .name = "+Skill (Holy Bolt)" },
    .{ .prop_type = .single_stat, .stat_id = 111, .param = 0, .min_val = 60, .max_val = 120, .name = "Damage" },
};
const VARS_390_Headhunter_s_Glory = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 320, .max_val = 420, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 32, .param = 0, .min_val = 300, .max_val = 350, .name = "Defense vs Missile" },
    .{ .prop_type = .single_stat, .stat_id = 45, .param = 0, .min_val = 30, .max_val = 40, .name = "Poison Resistance" },
    .{ .prop_type = .sockets, .stat_id = 194, .param = 0, .min_val = 1, .max_val = 3, .name = "Sockets" },
    .{ .prop_type = .single_stat, .stat_id = 39, .param = 0, .min_val = 20, .max_val = 30, .name = "Fire Resistance" },
    .{ .prop_type = .single_stat, .stat_id = 86, .param = 0, .min_val = 5, .max_val = 7, .name = "Life after each Kill" },
};
const VARS_391_Steelrend = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 31, .param = 0, .min_val = 170, .max_val = 210, .name = "Defense" },
    .{ .prop_type = .single_stat, .stat_id = 0, .param = 0, .min_val = 15, .max_val = 20, .name = "Strength" },
    .{ .prop_type = .ed_damage, .stat_id = 17, .param = 0, .min_val = 30, .max_val = 60, .name = "Enhanced Damage" },
};
const VARS_392_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 334, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Lightning Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 330, .param = 0, .min_val = 3, .max_val = 5, .name = "To Lightning Skill Damage %" },
};
const VARS_393_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 335, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Cold Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 331, .param = 0, .min_val = 3, .max_val = 5, .name = "To Cold Skill Damage %" },
};
const VARS_394_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 333, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Fire Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 329, .param = 0, .min_val = 3, .max_val = 5, .name = "To Fire Skill Damage %" },
};
const VARS_395_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 336, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Poison Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 332, .param = 0, .min_val = 3, .max_val = 5, .name = "To Poison Skill Damage %" },
};
const VARS_396_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 334, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Lightning Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 330, .param = 0, .min_val = 3, .max_val = 5, .name = "To Lightning Skill Damage %" },
};
const VARS_397_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 335, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Cold Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 331, .param = 0, .min_val = 3, .max_val = 5, .name = "To Cold Skill Damage %" },
};
const VARS_398_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 333, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Fire Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 329, .param = 0, .min_val = 3, .max_val = 5, .name = "To Fire Skill Damage %" },
};
const VARS_399_Rainbow_Facet = [_]VarProperty{
    .{ .prop_type = .single_stat, .stat_id = 336, .param = 0, .min_val = 3, .max_val = 5, .name = "To Enemy Poison Resistance %" },
    .{ .prop_type = .single_stat, .stat_id = 332, .param = 0, .min_val = 3, .max_val = 5, .name = "To Poison Skill Damage %" },
};
const VARS_400_Hellfire_Torch = [_]VarProperty{
    .{ .prop_type = .all_stats, .stat_id = 0, .param = 0, .min_val = 10, .max_val = 20, .name = "All Attributes" },
    .{ .prop_type = .all_res, .stat_id = 39, .param = 0, .min_val = 10, .max_val = 20, .name = "All Resistances" },
};

pub fn getUniqueDef(dwFileIndex: u32) ?UniqueItemDef {
    return switch (dwFileIndex) {
        0 => .{ .name = "The Gnasher", .base_code = 0x20786168, .has_ed = false, .vars = &VARS_0_The_Gnasher }, // hax
        1 => .{ .name = "Deathspade", .base_code = 0x20657861, .has_ed = false, .vars = &VARS_1_Deathspade }, // axe
        2 => .{ .name = "Bladebone", .base_code = 0x20786132, .has_ed = false, .vars = &VARS_2_Bladebone }, // 2ax
        3 => .{ .name = "Mindrend", .base_code = 0x2069706D, .has_ed = false, .vars = &VARS_3_Mindrend }, // mpi
        4 => .{ .name = "Rakescar", .base_code = 0x20786177, .has_ed = false, .vars = &VARS_4_Rakescar }, // wax
        5 => .{ .name = "Fechmars Axe", .base_code = 0x2078616C, .has_ed = false, .vars = &VARS_5_Fechmars_Axe }, // lax
        6 => .{ .name = "Goreshovel", .base_code = 0x20786162, .has_ed = false, .vars = &VARS_6_Goreshovel }, // bax
        7 => .{ .name = "The Chieftan", .base_code = 0x20787462, .has_ed = false, .vars = &VARS_7_The_Chieftan }, // btx
        8 => .{ .name = "Brainhew", .base_code = 0x20786167, .has_ed = false, .vars = &VARS_8_Brainhew }, // gax
        9 => .{ .name = "The Humongous", .base_code = 0x20786967, .has_ed = false, .vars = &VARS_9_The_Humongous }, // gix
        10 => .{ .name = "Iros Torch", .base_code = 0x20646E77, .has_ed = false, .vars = &[_]VarProperty{} }, // wnd
        11 => .{ .name = "Maelstromwrath", .base_code = 0x206E7779, .has_ed = false, .vars = &VARS_11_Maelstromwrath }, // ywn
        12 => .{ .name = "Gravenspine", .base_code = 0x206E7762, .has_ed = false, .vars = &VARS_12_Gravenspine }, // bwn
        13 => .{ .name = "Umes Lament", .base_code = 0x206E7767, .has_ed = false, .vars = &[_]VarProperty{} }, // gwn
        14 => .{ .name = "Felloak", .base_code = 0x20626C63, .has_ed = false, .vars = &VARS_14_Felloak }, // clb
        15 => .{ .name = "Knell Striker", .base_code = 0x20706373, .has_ed = false, .vars = &VARS_15_Knell_Striker }, // scp
        16 => .{ .name = "Rusthandle", .base_code = 0x20637367, .has_ed = false, .vars = &VARS_16_Rusthandle }, // gsc
        17 => .{ .name = "Stormeye", .base_code = 0x20707377, .has_ed = false, .vars = &VARS_17_Stormeye }, // wsp
        18 => .{ .name = "Stoutnail", .base_code = 0x20637073, .has_ed = false, .vars = &VARS_18_Stoutnail }, // spc
        19 => .{ .name = "Crushflange", .base_code = 0x2063616D, .has_ed = false, .vars = &VARS_19_Crushflange }, // mac
        20 => .{ .name = "Bloodrise", .base_code = 0x2074736D, .has_ed = false, .vars = &[_]VarProperty{} }, // mst
        21 => .{ .name = "The Generals Tan Do Li Ga", .base_code = 0x20616C66, .has_ed = false, .vars = &VARS_21_The_Generals_Tan_Do_Li_Ga }, // fla
        22 => .{ .name = "Ironstone", .base_code = 0x206D6877, .has_ed = false, .vars = &VARS_22_Ironstone }, // whm
        23 => .{ .name = "Bonesob", .base_code = 0x2075616D, .has_ed = false, .vars = &VARS_23_Bonesob }, // mau
        24 => .{ .name = "Steeldriver", .base_code = 0x20616D67, .has_ed = false, .vars = &VARS_24_Steeldriver }, // gma
        25 => .{ .name = "Rixots Keen", .base_code = 0x20647373, .has_ed = false, .vars = &[_]VarProperty{} }, // ssd
        26 => .{ .name = "Blood Crescent", .base_code = 0x206D6373, .has_ed = false, .vars = &VARS_26_Blood_Crescent }, // scm
        27 => .{ .name = "Krintizs Skewer", .base_code = 0x20726273, .has_ed = false, .vars = &[_]VarProperty{} }, // sbr
        28 => .{ .name = "Gleamscythe", .base_code = 0x20636C66, .has_ed = false, .vars = &VARS_28_Gleamscythe }, // flc
        29 => .{ .name = "Azurewrath", .base_code = 0x20737263, .has_ed = false, .vars = &[_]VarProperty{} }, // crs
        30 => .{ .name = "Griswolds Edge", .base_code = 0x20647362, .has_ed = false, .vars = &VARS_30_Griswolds_Edge }, // bsd
        31 => .{ .name = "Hellplague", .base_code = 0x2064736C, .has_ed = false, .vars = &VARS_31_Hellplague }, // lsd
        32 => .{ .name = "Culwens Point", .base_code = 0x20647377, .has_ed = false, .vars = &VARS_32_Culwens_Point }, // wsd
        33 => .{ .name = "Shadowfang", .base_code = 0x20736832, .has_ed = false, .vars = &[_]VarProperty{} }, // 2hs
        34 => .{ .name = "Soulflay", .base_code = 0x206D6C63, .has_ed = false, .vars = &VARS_34_Soulflay }, // clm
        35 => .{ .name = "Kinemils Awl", .base_code = 0x20736967, .has_ed = false, .vars = &VARS_35_Kinemils_Awl }, // gis
        36 => .{ .name = "Blacktongue", .base_code = 0x20777362, .has_ed = false, .vars = &VARS_36_Blacktongue }, // bsw
        37 => .{ .name = "Ripsaw", .base_code = 0x20626C66, .has_ed = false, .vars = &VARS_37_Ripsaw }, // flb
        38 => .{ .name = "The Patriarch", .base_code = 0x20647367, .has_ed = false, .vars = &VARS_38_The_Patriarch }, // gsd
        39 => .{ .name = "Gull", .base_code = 0x20726764, .has_ed = false, .vars = &[_]VarProperty{} }, // dgr
        40 => .{ .name = "The Diggler", .base_code = 0x20726964, .has_ed = false, .vars = &[_]VarProperty{} }, // dir
        41 => .{ .name = "The Jade Tan Do", .base_code = 0x2069726B, .has_ed = false, .vars = &VARS_41_The_Jade_Tan_Do }, // kri
        42 => .{ .name = "Irices Shard", .base_code = 0x20646C62, .has_ed = false, .vars = &[_]VarProperty{} }, // bld
        43 => .{ .name = "The Dragon Chang", .base_code = 0x20727073, .has_ed = false, .vars = &[_]VarProperty{} }, // spr
        44 => .{ .name = "Razortine", .base_code = 0x20697274, .has_ed = false, .vars = &VARS_44_Razortine }, // tri
        45 => .{ .name = "Bloodthief", .base_code = 0x206E7262, .has_ed = false, .vars = &VARS_45_Bloodthief }, // brn
        46 => .{ .name = "Lance of Yaggai", .base_code = 0x20747073, .has_ed = false, .vars = &[_]VarProperty{} }, // spt
        47 => .{ .name = "The Tannr Gorerod", .base_code = 0x206B6970, .has_ed = false, .vars = &VARS_47_The_Tannr_Gorerod }, // pik
        48 => .{ .name = "Dimoaks Hew", .base_code = 0x20726162, .has_ed = false, .vars = &[_]VarProperty{} }, // bar
        49 => .{ .name = "Steelgoad", .base_code = 0x20756F76, .has_ed = false, .vars = &VARS_49_Steelgoad }, // vou
        50 => .{ .name = "Soul Harvest", .base_code = 0x20796373, .has_ed = false, .vars = &VARS_50_Soul_Harvest }, // scy
        51 => .{ .name = "The Battlebranch", .base_code = 0x20786170, .has_ed = false, .vars = &VARS_51_The_Battlebranch }, // pax
        52 => .{ .name = "Woestave", .base_code = 0x206C6168, .has_ed = false, .vars = &VARS_52_Woestave }, // hal
        53 => .{ .name = "The Grim Reaper", .base_code = 0x20637377, .has_ed = false, .vars = &[_]VarProperty{} }, // wsc
        54 => .{ .name = "Bane Ash", .base_code = 0x20747373, .has_ed = false, .vars = &VARS_54_Bane_Ash }, // sst
        55 => .{ .name = "Serpent Lord", .base_code = 0x2074736C, .has_ed = false, .vars = &VARS_55_Serpent_Lord }, // lst
        56 => .{ .name = "Lazarus Spire", .base_code = 0x20747363, .has_ed = false, .vars = &[_]VarProperty{} }, // cst
        57 => .{ .name = "The Salamander", .base_code = 0x20747362, .has_ed = false, .vars = &[_]VarProperty{} }, // bst
        58 => .{ .name = "The Iron Jang Bong", .base_code = 0x20747377, .has_ed = false, .vars = &[_]VarProperty{} }, // wst
        59 => .{ .name = "Pluckeye", .base_code = 0x20776273, .has_ed = false, .vars = &[_]VarProperty{} }, // sbw
        60 => .{ .name = "Witherstring", .base_code = 0x20776268, .has_ed = false, .vars = &VARS_60_Witherstring }, // hbw
        61 => .{ .name = "Rimeraven", .base_code = 0x2077626C, .has_ed = false, .vars = &VARS_61_Rimeraven }, // lbw
        62 => .{ .name = "Piercerib", .base_code = 0x20776263, .has_ed = false, .vars = &VARS_62_Piercerib }, // cbw
        63 => .{ .name = "Pullspite", .base_code = 0x20626273, .has_ed = false, .vars = &VARS_63_Pullspite }, // sbb
        64 => .{ .name = "Wizendraw", .base_code = 0x2062626C, .has_ed = false, .vars = &VARS_64_Wizendraw }, // lbb
        65 => .{ .name = "Hellclap", .base_code = 0x20627773, .has_ed = false, .vars = &VARS_65_Hellclap }, // swb
        66 => .{ .name = "Blastbark", .base_code = 0x2062776C, .has_ed = false, .vars = &VARS_66_Blastbark }, // lwb
        67 => .{ .name = "Leadcrow", .base_code = 0x2062786C, .has_ed = false, .vars = &[_]VarProperty{} }, // lxb
        68 => .{ .name = "Ichorsting", .base_code = 0x2062786D, .has_ed = false, .vars = &[_]VarProperty{} }, // mxb
        69 => .{ .name = "Hellcast", .base_code = 0x20627868, .has_ed = false, .vars = &VARS_69_Hellcast }, // hxb
        70 => .{ .name = "Doomspittle", .base_code = 0x20627872, .has_ed = false, .vars = &VARS_70_Doomspittle }, // rxb
        71 => .{ .name = "War Bonnet", .base_code = 0x20706163, .has_ed = false, .vars = &[_]VarProperty{} }, // cap
        72 => .{ .name = "Tarnhelm", .base_code = 0x20706B73, .has_ed = false, .vars = &VARS_72_Tarnhelm }, // skp
        73 => .{ .name = "Coif of Glory", .base_code = 0x206D6C68, .has_ed = false, .vars = &[_]VarProperty{} }, // hlm
        74 => .{ .name = "Duskdeep", .base_code = 0x206C6866, .has_ed = true, .vars = &VARS_74_Duskdeep }, // fhl
        75 => .{ .name = "Wormskull", .base_code = 0x206D6862, .has_ed = false, .vars = &[_]VarProperty{} }, // bhm
        76 => .{ .name = "Howltusk", .base_code = 0x206D6867, .has_ed = true, .vars = &[_]VarProperty{} }, // ghm
        77 => .{ .name = "Undead Crown", .base_code = 0x206E7263, .has_ed = true, .vars = &VARS_77_Undead_Crown }, // crn
        78 => .{ .name = "The Face of Horror", .base_code = 0x206B736D, .has_ed = false, .vars = &[_]VarProperty{} }, // msk
        79 => .{ .name = "Greyform", .base_code = 0x20697571, .has_ed = false, .vars = &[_]VarProperty{} }, // qui
        80 => .{ .name = "Blinkbats Form", .base_code = 0x2061656C, .has_ed = false, .vars = &[_]VarProperty{} }, // lea
        81 => .{ .name = "The Centurion", .base_code = 0x20616C68, .has_ed = false, .vars = &[_]VarProperty{} }, // hla
        82 => .{ .name = "Twitchthroe", .base_code = 0x20757473, .has_ed = false, .vars = &[_]VarProperty{} }, // stu
        83 => .{ .name = "Darkglow", .base_code = 0x20676E72, .has_ed = true, .vars = &VARS_83_Darkglow }, // rng
        84 => .{ .name = "Hawkmail", .base_code = 0x206C6373, .has_ed = true, .vars = &VARS_84_Hawkmail }, // scl
        85 => .{ .name = "Sparking Mail", .base_code = 0x206E6863, .has_ed = true, .vars = &VARS_85_Sparking_Mail }, // chn
        86 => .{ .name = "Venomsward", .base_code = 0x20737262, .has_ed = true, .vars = &VARS_86_Venomsward }, // brs
        87 => .{ .name = "Iceblink", .base_code = 0x206C7073, .has_ed = true, .vars = &VARS_87_Iceblink }, // spl
        88 => .{ .name = "Boneflesh", .base_code = 0x20746C70, .has_ed = true, .vars = &VARS_88_Boneflesh }, // plt
        89 => .{ .name = "Rockfleece", .base_code = 0x20646C66, .has_ed = true, .vars = &VARS_89_Rockfleece }, // fld
        90 => .{ .name = "Rattlecage", .base_code = 0x20687467, .has_ed = false, .vars = &[_]VarProperty{} }, // gth
        91 => .{ .name = "Goldskin", .base_code = 0x206C7566, .has_ed = true, .vars = &VARS_91_Goldskin }, // ful
        92 => .{ .name = "Victors Silk", .base_code = 0x20726161, .has_ed = true, .vars = &VARS_92_Victors_Silk }, // aar
        93 => .{ .name = "Heavenly Garb", .base_code = 0x2070746C, .has_ed = true, .vars = &[_]VarProperty{} }, // ltp
        94 => .{ .name = "Pelta Lunata", .base_code = 0x20637562, .has_ed = true, .vars = &VARS_94_Pelta_Lunata }, // buc
        95 => .{ .name = "Umbral Disk", .base_code = 0x206C6D73, .has_ed = true, .vars = &VARS_95_Umbral_Disk }, // sml
        96 => .{ .name = "Stormguild", .base_code = 0x2067726C, .has_ed = true, .vars = &VARS_96_Stormguild }, // lrg
        97 => .{ .name = "Wall of the Eyeless", .base_code = 0x20687362, .has_ed = true, .vars = &VARS_97_Wall_of_the_Eyeless }, // bsh
        98 => .{ .name = "Swordback Hold", .base_code = 0x206B7073, .has_ed = true, .vars = &VARS_98_Swordback_Hold }, // spk
        99 => .{ .name = "Steelclash", .base_code = 0x2074696B, .has_ed = true, .vars = &VARS_99_Steelclash }, // kit
        100 => .{ .name = "Bverrit Keep", .base_code = 0x20776F74, .has_ed = true, .vars = &VARS_100_Bverrit_Keep }, // tow
        101 => .{ .name = "The Ward", .base_code = 0x20737467, .has_ed = true, .vars = &VARS_101_The_Ward }, // gts
        102 => .{ .name = "The Hand of Broc", .base_code = 0x206C676C, .has_ed = true, .vars = &VARS_102_The_Hand_of_Broc }, // lgl
        103 => .{ .name = "Bloodfist", .base_code = 0x206C6776, .has_ed = true, .vars = &VARS_103_Bloodfist }, // vgl
        104 => .{ .name = "Chance Guards", .base_code = 0x206C676D, .has_ed = true, .vars = &VARS_104_Chance_Guards }, // mgl
        105 => .{ .name = "Magefist", .base_code = 0x206C6774, .has_ed = true, .vars = &VARS_105_Magefist }, // tgl
        106 => .{ .name = "Frostburn", .base_code = 0x206C6768, .has_ed = true, .vars = &VARS_106_Frostburn }, // hgl
        107 => .{ .name = "Hotspur", .base_code = 0x2074626C, .has_ed = true, .vars = &VARS_107_Hotspur }, // lbt
        108 => .{ .name = "Gorefoot", .base_code = 0x20746276, .has_ed = true, .vars = &VARS_108_Gorefoot }, // vbt
        109 => .{ .name = "Treads of Cthon", .base_code = 0x2074626D, .has_ed = true, .vars = &VARS_109_Treads_of_Cthon }, // mbt
        110 => .{ .name = "Goblin Toe", .base_code = 0x20746274, .has_ed = true, .vars = &VARS_110_Goblin_Toe }, // tbt
        111 => .{ .name = "Tearhaunch", .base_code = 0x20746268, .has_ed = true, .vars = &VARS_111_Tearhaunch }, // hbt
        112 => .{ .name = "Lenyms Cord", .base_code = 0x206C626C, .has_ed = false, .vars = &[_]VarProperty{} }, // lbl
        113 => .{ .name = "Snakecord", .base_code = 0x206C6276, .has_ed = true, .vars = &VARS_113_Snakecord }, // vbl
        114 => .{ .name = "Nightsmoke", .base_code = 0x206C626D, .has_ed = true, .vars = &VARS_114_Nightsmoke }, // mbl
        115 => .{ .name = "Goldwrap", .base_code = 0x206C6274, .has_ed = true, .vars = &VARS_115_Goldwrap }, // tbl
        116 => .{ .name = "Bladebuckle", .base_code = 0x206C6268, .has_ed = true, .vars = &VARS_116_Bladebuckle }, // hbl
        117 => .{ .name = "Nokozan Relic", .base_code = 0x20756D61, .has_ed = false, .vars = &[_]VarProperty{} }, // amu
        118 => .{ .name = "The Eye of Etlich", .base_code = 0x20756D61, .has_ed = false, .vars = &VARS_118_The_Eye_of_Etlich }, // amu
        119 => .{ .name = "The Mahim-Oak Curio", .base_code = 0x20756D61, .has_ed = true, .vars = &[_]VarProperty{} }, // amu
        120 => .{ .name = "Nagelring", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_120_Nagelring }, // rin
        121 => .{ .name = "Manald Heal", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_121_Manald_Heal }, // rin
        122 => .{ .name = "The Stone of Jordan", .base_code = 0x206E6972, .has_ed = false, .vars = &[_]VarProperty{} }, // rin
        123 => .{ .name = "Amulet of the Viper", .base_code = 0x20706976, .has_ed = false, .vars = &[_]VarProperty{} }, // vip
        124 => .{ .name = "Staff of Kings", .base_code = 0x2066736D, .has_ed = false, .vars = &[_]VarProperty{} }, // msf
        125 => .{ .name = "Horadric Staff", .base_code = 0x20747368, .has_ed = false, .vars = &[_]VarProperty{} }, // hst
        126 => .{ .name = "Hell Forge Hammer", .base_code = 0x20686668, .has_ed = false, .vars = &[_]VarProperty{} }, // hfh
        127 => .{ .name = "KhalimFlail", .base_code = 0x20316671, .has_ed = false, .vars = &[_]VarProperty{} }, // qf1
        128 => .{ .name = "SuperKhalimFlail", .base_code = 0x20326671, .has_ed = false, .vars = &[_]VarProperty{} }, // qf2
        129 => .{ .name = "Coldkill", .base_code = 0x20616839, .has_ed = false, .vars = &VARS_129_Coldkill }, // 9ha
        130 => .{ .name = "Butcher's Pupil", .base_code = 0x20786139, .has_ed = false, .vars = &VARS_130_Butcher_s_Pupil }, // 9ax
        131 => .{ .name = "Islestrike", .base_code = 0x20613239, .has_ed = false, .vars = &VARS_131_Islestrike }, // 92a
        132 => .{ .name = "Pompe's Wrath", .base_code = 0x20706D39, .has_ed = false, .vars = &VARS_132_Pompe_s_Wrath }, // 9mp
        133 => .{ .name = "Guardian Naga", .base_code = 0x20617739, .has_ed = false, .vars = &VARS_133_Guardian_Naga }, // 9wa
        134 => .{ .name = "Warlord's Trust", .base_code = 0x20616C39, .has_ed = false, .vars = &[_]VarProperty{} }, // 9la
        135 => .{ .name = "Spellsteel", .base_code = 0x20616239, .has_ed = false, .vars = &VARS_135_Spellsteel }, // 9ba
        136 => .{ .name = "Stormrider", .base_code = 0x20746239, .has_ed = false, .vars = &[_]VarProperty{} }, // 9bt
        137 => .{ .name = "Boneslayer Blade", .base_code = 0x20616739, .has_ed = false, .vars = &VARS_137_Boneslayer_Blade }, // 9ga
        138 => .{ .name = "The Minataur", .base_code = 0x20696739, .has_ed = false, .vars = &VARS_138_The_Minataur }, // 9gi
        139 => .{ .name = "Suicide Branch", .base_code = 0x206E7739, .has_ed = false, .vars = &[_]VarProperty{} }, // 9wn
        140 => .{ .name = "Carin Shard", .base_code = 0x20777939, .has_ed = false, .vars = &[_]VarProperty{} }, // 9yw
        141 => .{ .name = "Arm of King Leoric", .base_code = 0x20776239, .has_ed = false, .vars = &[_]VarProperty{} }, // 9bw
        142 => .{ .name = "Blackhand Key", .base_code = 0x20776739, .has_ed = false, .vars = &[_]VarProperty{} }, // 9gw
        143 => .{ .name = "Dark Clan Crusher", .base_code = 0x206C6339, .has_ed = false, .vars = &VARS_143_Dark_Clan_Crusher }, // 9cl
        144 => .{ .name = "Zakarum's Hand", .base_code = 0x20637339, .has_ed = false, .vars = &VARS_144_Zakarum_s_Hand }, // 9sc
        145 => .{ .name = "The Fetid Sprinkler", .base_code = 0x20737139, .has_ed = false, .vars = &VARS_145_The_Fetid_Sprinkler }, // 9qs
        146 => .{ .name = "Hand of Blessed Light", .base_code = 0x20737739, .has_ed = false, .vars = &VARS_146_Hand_of_Blessed_Light }, // 9ws
        147 => .{ .name = "Fleshrender", .base_code = 0x20707339, .has_ed = false, .vars = &VARS_147_Fleshrender }, // 9sp
        148 => .{ .name = "Sureshrill Frost", .base_code = 0x20616D39, .has_ed = false, .vars = &VARS_148_Sureshrill_Frost }, // 9ma
        149 => .{ .name = "Moonfall", .base_code = 0x20746D39, .has_ed = false, .vars = &VARS_149_Moonfall }, // 9mt
        150 => .{ .name = "Baezil's Vortex", .base_code = 0x206C6639, .has_ed = false, .vars = &VARS_150_Baezil_s_Vortex }, // 9fl
        151 => .{ .name = "Earthshaker", .base_code = 0x20687739, .has_ed = false, .vars = &[_]VarProperty{} }, // 9wh
        152 => .{ .name = "Bloodtree Stump", .base_code = 0x20396D39, .has_ed = false, .vars = &VARS_152_Bloodtree_Stump }, // 9m9
        153 => .{ .name = "The Gavel of Pain", .base_code = 0x206D6739, .has_ed = false, .vars = &VARS_153_The_Gavel_of_Pain }, // 9gm
        154 => .{ .name = "Bloodletter", .base_code = 0x20737339, .has_ed = false, .vars = &VARS_154_Bloodletter }, // 9ss
        155 => .{ .name = "Coldsteel Eye", .base_code = 0x206D7339, .has_ed = false, .vars = &VARS_155_Coldsteel_Eye }, // 9sm
        156 => .{ .name = "Hexfire", .base_code = 0x20627339, .has_ed = false, .vars = &VARS_156_Hexfire }, // 9sb
        157 => .{ .name = "Blade of Ali Baba", .base_code = 0x20636639, .has_ed = false, .vars = &VARS_157_Blade_of_Ali_Baba }, // 9fc
        158 => .{ .name = "Ginther's Rift", .base_code = 0x20726339, .has_ed = false, .vars = &VARS_158_Ginther_s_Rift }, // 9cr
        159 => .{ .name = "Headstriker", .base_code = 0x20736239, .has_ed = false, .vars = &[_]VarProperty{} }, // 9bs
        160 => .{ .name = "Plague Bearer", .base_code = 0x20736C39, .has_ed = false, .vars = &[_]VarProperty{} }, // 9ls
        161 => .{ .name = "The Atlantian", .base_code = 0x20647739, .has_ed = false, .vars = &VARS_161_The_Atlantian }, // 9wd
        162 => .{ .name = "Crainte Vomir", .base_code = 0x20683239, .has_ed = false, .vars = &VARS_162_Crainte_Vomir }, // 92h
        163 => .{ .name = "Bing Sz Wang", .base_code = 0x206D6339, .has_ed = false, .vars = &VARS_163_Bing_Sz_Wang }, // 9cm
        164 => .{ .name = "The Vile Husk", .base_code = 0x20736739, .has_ed = false, .vars = &VARS_164_The_Vile_Husk }, // 9gs
        165 => .{ .name = "Cloudcrack", .base_code = 0x20396239, .has_ed = false, .vars = &VARS_165_Cloudcrack }, // 9b9
        166 => .{ .name = "Todesfaelle Flamme", .base_code = 0x20626639, .has_ed = false, .vars = &VARS_166_Todesfaelle_Flamme }, // 9fb
        167 => .{ .name = "Swordguard", .base_code = 0x20646739, .has_ed = false, .vars = &VARS_167_Swordguard }, // 9gd
        168 => .{ .name = "Spineripper", .base_code = 0x20676439, .has_ed = false, .vars = &VARS_168_Spineripper }, // 9dg
        169 => .{ .name = "Heart Carver", .base_code = 0x20696439, .has_ed = false, .vars = &VARS_169_Heart_Carver }, // 9di
        170 => .{ .name = "Blackbog's Sharp", .base_code = 0x20726B39, .has_ed = false, .vars = &[_]VarProperty{} }, // 9kr
        171 => .{ .name = "Stormspike", .base_code = 0x206C6239, .has_ed = false, .vars = &[_]VarProperty{} }, // 9bl
        172 => .{ .name = "The Impaler", .base_code = 0x20727339, .has_ed = false, .vars = &VARS_172_The_Impaler }, // 9sr
        173 => .{ .name = "Kelpie Snare", .base_code = 0x20727439, .has_ed = false, .vars = &VARS_173_Kelpie_Snare }, // 9tr
        174 => .{ .name = "Soulfeast Tine", .base_code = 0x20726239, .has_ed = false, .vars = &VARS_174_Soulfeast_Tine }, // 9br
        175 => .{ .name = "Hone Sundan", .base_code = 0x20747339, .has_ed = false, .vars = &VARS_175_Hone_Sundan }, // 9st
        176 => .{ .name = "Spire of Honor", .base_code = 0x20397039, .has_ed = true, .vars = &VARS_176_Spire_of_Honor }, // 9p9
        177 => .{ .name = "The Meat Scraper", .base_code = 0x20376239, .has_ed = false, .vars = &VARS_177_The_Meat_Scraper }, // 9b7
        178 => .{ .name = "Blackleach Blade", .base_code = 0x206F7639, .has_ed = false, .vars = &VARS_178_Blackleach_Blade }, // 9vo
        179 => .{ .name = "Athena's Wrath", .base_code = 0x20387339, .has_ed = false, .vars = &VARS_179_Athena_s_Wrath }, // 9s8
        180 => .{ .name = "Pierre Tombale Couant", .base_code = 0x20617039, .has_ed = false, .vars = &VARS_180_Pierre_Tombale_Couant }, // 9pa
        181 => .{ .name = "Husoldal Evo", .base_code = 0x20396839, .has_ed = false, .vars = &VARS_181_Husoldal_Evo }, // 9h9
        182 => .{ .name = "Grim's Burning Dead", .base_code = 0x20637739, .has_ed = true, .vars = &VARS_182_Grim_s_Burning_Dead }, // 9wc
        183 => .{ .name = "Razorswitch", .base_code = 0x20737338, .has_ed = false, .vars = &[_]VarProperty{} }, // 8ss
        184 => .{ .name = "Ribcracker", .base_code = 0x20736C38, .has_ed = true, .vars = &VARS_184_Ribcracker }, // 8ls
        185 => .{ .name = "Chromatic Ire", .base_code = 0x20736338, .has_ed = false, .vars = &VARS_185_Chromatic_Ire }, // 8cs
        186 => .{ .name = "Warpspear", .base_code = 0x20736238, .has_ed = false, .vars = &VARS_186_Warpspear }, // 8bs
        187 => .{ .name = "Skullcollector", .base_code = 0x20737738, .has_ed = false, .vars = &[_]VarProperty{} }, // 8ws
        188 => .{ .name = "Skystrike", .base_code = 0x20627338, .has_ed = false, .vars = &VARS_188_Skystrike }, // 8sb
        189 => .{ .name = "Riphook", .base_code = 0x20626838, .has_ed = false, .vars = &VARS_189_Riphook }, // 8hb
        190 => .{ .name = "Kuko Shakaku", .base_code = 0x20626C38, .has_ed = false, .vars = &VARS_190_Kuko_Shakaku }, // 8lb
        191 => .{ .name = "Endlesshail", .base_code = 0x20626338, .has_ed = false, .vars = &VARS_191_Endlesshail }, // 8cb
        192 => .{ .name = "Whichwild String", .base_code = 0x20387338, .has_ed = false, .vars = &VARS_192_Whichwild_String }, // 8s8
        193 => .{ .name = "Cliffkiller", .base_code = 0x20386C38, .has_ed = false, .vars = &VARS_193_Cliffkiller }, // 8l8
        194 => .{ .name = "Magewrath", .base_code = 0x20777338, .has_ed = false, .vars = &VARS_194_Magewrath }, // 8sw
        195 => .{ .name = "Godstrike Arch", .base_code = 0x20776C38, .has_ed = false, .vars = &VARS_195_Godstrike_Arch }, // 8lw
        196 => .{ .name = "Langer Briser", .base_code = 0x20786C38, .has_ed = false, .vars = &VARS_196_Langer_Briser }, // 8lx
        197 => .{ .name = "Pus Spiter", .base_code = 0x20786D38, .has_ed = false, .vars = &VARS_197_Pus_Spiter }, // 8mx
        198 => .{ .name = "Buriza-Do Kyanon", .base_code = 0x20786838, .has_ed = false, .vars = &VARS_198_Buriza_Do_Kyanon }, // 8hx
        199 => .{ .name = "Demon Machine", .base_code = 0x20787238, .has_ed = false, .vars = &[_]VarProperty{} }, // 8rx
        200 => .{ .name = "Armor", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        201 => .{ .name = "Peasent Crown", .base_code = 0x20706178, .has_ed = true, .vars = &VARS_201_Peasent_Crown }, // xap
        202 => .{ .name = "Rockstopper", .base_code = 0x20706B78, .has_ed = true, .vars = &VARS_202_Rockstopper }, // xkp
        203 => .{ .name = "Stealskull", .base_code = 0x206D6C78, .has_ed = true, .vars = &VARS_203_Stealskull }, // xlm
        204 => .{ .name = "Darksight Helm", .base_code = 0x206C6878, .has_ed = false, .vars = &VARS_204_Darksight_Helm }, // xhl
        205 => .{ .name = "Valkiry Wing", .base_code = 0x206D6878, .has_ed = true, .vars = &VARS_205_Valkiry_Wing }, // xhm
        206 => .{ .name = "Crown of Thieves", .base_code = 0x206E7278, .has_ed = true, .vars = &VARS_206_Crown_of_Thieves }, // xrn
        207 => .{ .name = "Blackhorn's Face", .base_code = 0x206B7378, .has_ed = true, .vars = &VARS_207_Blackhorn_s_Face }, // xsk
        208 => .{ .name = "Vampiregaze", .base_code = 0x20396878, .has_ed = true, .vars = &VARS_208_Vampiregaze }, // xh9
        209 => .{ .name = "The Spirit Shroud", .base_code = 0x20697578, .has_ed = true, .vars = &VARS_209_The_Spirit_Shroud }, // xui
        210 => .{ .name = "Skin of the Vipermagi", .base_code = 0x20616578, .has_ed = true, .vars = &VARS_210_Skin_of_the_Vipermagi }, // xea
        211 => .{ .name = "Skin of the Flayerd One", .base_code = 0x20616C78, .has_ed = true, .vars = &VARS_211_Skin_of_the_Flayerd_One }, // xla
        212 => .{ .name = "Ironpelt", .base_code = 0x20757478, .has_ed = true, .vars = &VARS_212_Ironpelt }, // xtu
        213 => .{ .name = "Spiritforge", .base_code = 0x20676E78, .has_ed = true, .vars = &VARS_213_Spiritforge }, // xng
        214 => .{ .name = "Crow Caw", .base_code = 0x206C6378, .has_ed = true, .vars = &VARS_214_Crow_Caw }, // xcl
        215 => .{ .name = "Shaftstop", .base_code = 0x206E6878, .has_ed = true, .vars = &VARS_215_Shaftstop }, // xhn
        216 => .{ .name = "Duriel's Shell", .base_code = 0x20737278, .has_ed = true, .vars = &VARS_216_Duriel_s_Shell }, // xrs
        217 => .{ .name = "Skullder's Ire", .base_code = 0x206C7078, .has_ed = true, .vars = &VARS_217_Skullder_s_Ire }, // xpl
        218 => .{ .name = "Guardian Angel", .base_code = 0x20746C78, .has_ed = true, .vars = &VARS_218_Guardian_Angel }, // xlt
        219 => .{ .name = "Toothrow", .base_code = 0x20646C78, .has_ed = true, .vars = &VARS_219_Toothrow }, // xld
        220 => .{ .name = "Atma's Wail", .base_code = 0x20687478, .has_ed = true, .vars = &VARS_220_Atma_s_Wail }, // xth
        221 => .{ .name = "Black Hades", .base_code = 0x206C7578, .has_ed = true, .vars = &VARS_221_Black_Hades }, // xul
        222 => .{ .name = "Corpsemourn", .base_code = 0x20726178, .has_ed = true, .vars = &VARS_222_Corpsemourn }, // xar
        223 => .{ .name = "Que-Hegan's Wisdon", .base_code = 0x20707478, .has_ed = true, .vars = &VARS_223_Que_Hegan_s_Wisdon }, // xtp
        224 => .{ .name = "Visceratuant", .base_code = 0x20637578, .has_ed = true, .vars = &VARS_224_Visceratuant }, // xuc
        225 => .{ .name = "Mosers Blessed Circle", .base_code = 0x206C6D78, .has_ed = true, .vars = &VARS_225_Mosers_Blessed_Circle }, // xml
        226 => .{ .name = "Stormchaser", .base_code = 0x20677278, .has_ed = true, .vars = &VARS_226_Stormchaser }, // xrg
        227 => .{ .name = "Tiamat's Rebuke", .base_code = 0x20746978, .has_ed = true, .vars = &VARS_227_Tiamat_s_Rebuke }, // xit
        228 => .{ .name = "Kerke's Sanctuary", .base_code = 0x20776F78, .has_ed = true, .vars = &VARS_228_Kerke_s_Sanctuary }, // xow
        229 => .{ .name = "Radimant's Sphere", .base_code = 0x20737478, .has_ed = true, .vars = &VARS_229_Radimant_s_Sphere }, // xts
        230 => .{ .name = "Lidless Wall", .base_code = 0x20687378, .has_ed = true, .vars = &VARS_230_Lidless_Wall }, // xsh
        231 => .{ .name = "Lance Guard", .base_code = 0x206B7078, .has_ed = true, .vars = &VARS_231_Lance_Guard }, // xpk
        232 => .{ .name = "Venom Grip", .base_code = 0x20676C78, .has_ed = true, .vars = &VARS_232_Venom_Grip }, // xlg
        233 => .{ .name = "Gravepalm", .base_code = 0x20677678, .has_ed = true, .vars = &VARS_233_Gravepalm }, // xvg
        234 => .{ .name = "Ghoulhide", .base_code = 0x20676D78, .has_ed = true, .vars = &VARS_234_Ghoulhide }, // xmg
        235 => .{ .name = "Lavagout", .base_code = 0x20677478, .has_ed = true, .vars = &VARS_235_Lavagout }, // xtg
        236 => .{ .name = "Hellmouth", .base_code = 0x20676878, .has_ed = true, .vars = &VARS_236_Hellmouth }, // xhg
        237 => .{ .name = "Infernostride", .base_code = 0x20626C78, .has_ed = true, .vars = &VARS_237_Infernostride }, // xlb
        238 => .{ .name = "Waterwalk", .base_code = 0x20627678, .has_ed = true, .vars = &VARS_238_Waterwalk }, // xvb
        239 => .{ .name = "Silkweave", .base_code = 0x20626D78, .has_ed = true, .vars = &VARS_239_Silkweave }, // xmb
        240 => .{ .name = "Wartraveler", .base_code = 0x20627478, .has_ed = true, .vars = &VARS_240_Wartraveler }, // xtb
        241 => .{ .name = "Gorerider", .base_code = 0x20626878, .has_ed = true, .vars = &VARS_241_Gorerider }, // xhb
        242 => .{ .name = "String of Ears", .base_code = 0x20626C7A, .has_ed = true, .vars = &VARS_242_String_of_Ears }, // zlb
        243 => .{ .name = "Razortail", .base_code = 0x2062767A, .has_ed = true, .vars = &VARS_243_Razortail }, // zvb
        244 => .{ .name = "Gloomstrap", .base_code = 0x20626D7A, .has_ed = true, .vars = &VARS_244_Gloomstrap }, // zmb
        245 => .{ .name = "Snowclash", .base_code = 0x2062747A, .has_ed = true, .vars = &VARS_245_Snowclash }, // ztb
        246 => .{ .name = "Thudergod's Vigor", .base_code = 0x2062687A, .has_ed = true, .vars = &VARS_246_Thudergod_s_Vigor }, // zhb
        247 => .{ .name = "Elite Uniques", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        248 => .{ .name = "Harlequin Crest", .base_code = 0x20706175, .has_ed = false, .vars = &[_]VarProperty{} }, // uap
        249 => .{ .name = "Veil of Steel", .base_code = 0x206D6875, .has_ed = true, .vars = &[_]VarProperty{} }, // uhm
        250 => .{ .name = "The Gladiator's Bane", .base_code = 0x20757475, .has_ed = true, .vars = &VARS_250_The_Gladiator_s_Bane }, // utu
        251 => .{ .name = "Arkaine's Valor", .base_code = 0x206C7075, .has_ed = true, .vars = &VARS_251_Arkaine_s_Valor }, // upl
        252 => .{ .name = "Blackoak Shield", .base_code = 0x206C6D75, .has_ed = true, .vars = &VARS_252_Blackoak_Shield }, // uml
        253 => .{ .name = "Stormshield", .base_code = 0x20746975, .has_ed = false, .vars = &[_]VarProperty{} }, // uit
        254 => .{ .name = "Hellslayer", .base_code = 0x20746237, .has_ed = false, .vars = &[_]VarProperty{} }, // 7bt
        255 => .{ .name = "Messerschmidt's Reaver", .base_code = 0x20616737, .has_ed = false, .vars = &[_]VarProperty{} }, // 7ga
        256 => .{ .name = "Baranar's Star", .base_code = 0x20746D37, .has_ed = false, .vars = &[_]VarProperty{} }, // 7mt
        257 => .{ .name = "Schaefer's Hammer", .base_code = 0x20687737, .has_ed = false, .vars = &VARS_257_Schaefer_s_Hammer }, // 7wh
        258 => .{ .name = "The Cranium Basher", .base_code = 0x206D6737, .has_ed = false, .vars = &VARS_258_The_Cranium_Basher }, // 7gm
        259 => .{ .name = "Lightsabre", .base_code = 0x20726337, .has_ed = false, .vars = &VARS_259_Lightsabre }, // 7cr
        260 => .{ .name = "Doombringer", .base_code = 0x20376237, .has_ed = false, .vars = &VARS_260_Doombringer }, // 7b7
        261 => .{ .name = "The Grandfather", .base_code = 0x20646737, .has_ed = false, .vars = &VARS_261_The_Grandfather }, // 7gd
        262 => .{ .name = "Wizardspike", .base_code = 0x20676437, .has_ed = false, .vars = &[_]VarProperty{} }, // 7dg
        263 => .{ .name = "Constricting Ring", .base_code = 0x206E6972, .has_ed = false, .vars = &[_]VarProperty{} }, // rin
        264 => .{ .name = "Stormspire", .base_code = 0x20637737, .has_ed = false, .vars = &VARS_264_Stormspire }, // 7wc
        265 => .{ .name = "Eaglehorn", .base_code = 0x20376C36, .has_ed = false, .vars = &[_]VarProperty{} }, // 6l7
        266 => .{ .name = "Windforce", .base_code = 0x20776C36, .has_ed = false, .vars = &VARS_266_Windforce }, // 6lw
        267 => .{ .name = "Rings", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        268 => .{ .name = "Bul Katho's Wedding Band", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_268_Bul_Katho_s_Wedding_Band }, // rin
        269 => .{ .name = "The Cat's Eye", .base_code = 0x20756D61, .has_ed = false, .vars = &[_]VarProperty{} }, // amu
        270 => .{ .name = "The Rising Sun", .base_code = 0x20756D61, .has_ed = false, .vars = &[_]VarProperty{} }, // amu
        271 => .{ .name = "Crescent Moon", .base_code = 0x20756D61, .has_ed = false, .vars = &VARS_271_Crescent_Moon }, // amu
        272 => .{ .name = "Mara's Kaleidoscope", .base_code = 0x20756D61, .has_ed = false, .vars = &VARS_272_Mara_s_Kaleidoscope }, // amu
        273 => .{ .name = "Atma's Scarab", .base_code = 0x20756D61, .has_ed = false, .vars = &[_]VarProperty{} }, // amu
        274 => .{ .name = "Dwarf Star", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_274_Dwarf_Star }, // rin
        275 => .{ .name = "Raven Frost", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_275_Raven_Frost }, // rin
        276 => .{ .name = "Highlord's Wrath", .base_code = 0x20756D61, .has_ed = false, .vars = &[_]VarProperty{} }, // amu
        277 => .{ .name = "Saracen's Chance", .base_code = 0x20756D61, .has_ed = false, .vars = &VARS_277_Saracen_s_Chance }, // amu
        278 => .{ .name = "Class Specific", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        279 => .{ .name = "Arreat's Face", .base_code = 0x20616162, .has_ed = true, .vars = &VARS_279_Arreat_s_Face }, // baa
        280 => .{ .name = "Homunculus", .base_code = 0x2061656E, .has_ed = true, .vars = &VARS_280_Homunculus }, // nea
        281 => .{ .name = "Titan's Revenge", .base_code = 0x20616D61, .has_ed = false, .vars = &VARS_281_Titan_s_Revenge }, // ama
        282 => .{ .name = "Lycander's Aim", .base_code = 0x20376D61, .has_ed = true, .vars = &VARS_282_Lycander_s_Aim }, // am7
        283 => .{ .name = "Lycander's Flank", .base_code = 0x20396D61, .has_ed = true, .vars = &VARS_283_Lycander_s_Flank }, // am9
        284 => .{ .name = "The Oculus", .base_code = 0x2061626F, .has_ed = true, .vars = &[_]VarProperty{} }, // oba
        285 => .{ .name = "Herald of Zakarum", .base_code = 0x20396170, .has_ed = true, .vars = &VARS_285_Herald_of_Zakarum }, // pa9
        286 => .{ .name = "Cutthroat1", .base_code = 0x20777439, .has_ed = false, .vars = &VARS_286_Cutthroat1 }, // 9tw
        287 => .{ .name = "Jalal's Mane", .base_code = 0x20617264, .has_ed = true, .vars = &VARS_287_Jalal_s_Mane }, // dra
        288 => .{ .name = "The Scalper", .base_code = 0x20617439, .has_ed = false, .vars = &VARS_288_The_Scalper }, // 9ta
        289 => .{ .name = "Bloodmoon", .base_code = 0x20627337, .has_ed = false, .vars = &VARS_289_Bloodmoon }, // 7sb
        290 => .{ .name = "Djinnslayer", .base_code = 0x206D7337, .has_ed = false, .vars = &VARS_290_Djinnslayer }, // 7sm
        291 => .{ .name = "Deathbit", .base_code = 0x206B7439, .has_ed = false, .vars = &VARS_291_Deathbit }, // 9tk
        292 => .{ .name = "Warshrike", .base_code = 0x206B6237, .has_ed = false, .vars = &VARS_292_Warshrike }, // 7bk
        293 => .{ .name = "Gutsiphon", .base_code = 0x20787236, .has_ed = false, .vars = &VARS_293_Gutsiphon }, // 6rx
        294 => .{ .name = "Razoredge", .base_code = 0x20616837, .has_ed = false, .vars = &VARS_294_Razoredge }, // 7ha
        295 => .{ .name = "Gore Ripper", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        296 => .{ .name = "Demonlimb", .base_code = 0x20707337, .has_ed = false, .vars = &VARS_296_Demonlimb }, // 7sp
        297 => .{ .name = "Steelshade", .base_code = 0x206D6C75, .has_ed = true, .vars = &VARS_297_Steelshade }, // ulm
        298 => .{ .name = "Tomb Reaver", .base_code = 0x20617037, .has_ed = false, .vars = &VARS_298_Tomb_Reaver }, // 7pa
        299 => .{ .name = "Deaths's Web", .base_code = 0x20776737, .has_ed = false, .vars = &VARS_299_Deaths_s_Web }, // 7gw
        300 => .{ .name = "Nature's Peace", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_300_Nature_s_Peace }, // rin
        301 => .{ .name = "Azurewrath", .base_code = 0x20726337, .has_ed = false, .vars = &VARS_301_Azurewrath }, // 7cr
        302 => .{ .name = "Seraph's Hymn", .base_code = 0x20756D61, .has_ed = false, .vars = &VARS_302_Seraph_s_Hymn }, // amu
        303 => .{ .name = "Zakarum's Salvation", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        304 => .{ .name = "Fleshripper", .base_code = 0x20726B37, .has_ed = false, .vars = &VARS_304_Fleshripper }, // 7kr
        305 => .{ .name = "Odium", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        306 => .{ .name = "Horizon's Tornado", .base_code = 0x206C6637, .has_ed = false, .vars = &VARS_306_Horizon_s_Tornado }, // 7fl
        307 => .{ .name = "Stone Crusher", .base_code = 0x20687737, .has_ed = false, .vars = &VARS_307_Stone_Crusher }, // 7wh
        308 => .{ .name = "Jadetalon", .base_code = 0x20627737, .has_ed = false, .vars = &VARS_308_Jadetalon }, // 7wb
        309 => .{ .name = "Shadowdancer", .base_code = 0x20626875, .has_ed = true, .vars = &VARS_309_Shadowdancer }, // uhb
        310 => .{ .name = "Cerebus", .base_code = 0x20627264, .has_ed = true, .vars = &VARS_310_Cerebus }, // drb
        311 => .{ .name = "Tyrael's Might", .base_code = 0x20726175, .has_ed = true, .vars = &VARS_311_Tyrael_s_Might }, // uar
        312 => .{ .name = "Souldrain", .base_code = 0x20676D75, .has_ed = true, .vars = &VARS_312_Souldrain }, // umg
        313 => .{ .name = "Runemaster", .base_code = 0x20613237, .has_ed = false, .vars = &VARS_313_Runemaster }, // 72a
        314 => .{ .name = "Deathcleaver", .base_code = 0x20617737, .has_ed = false, .vars = &VARS_314_Deathcleaver }, // 7wa
        315 => .{ .name = "Executioner's Justice", .base_code = 0x20696737, .has_ed = false, .vars = &VARS_315_Executioner_s_Justice }, // 7gi
        316 => .{ .name = "Stoneraven", .base_code = 0x20646D61, .has_ed = false, .vars = &VARS_316_Stoneraven }, // amd
        317 => .{ .name = "Leviathan", .base_code = 0x20646C75, .has_ed = true, .vars = &VARS_317_Leviathan }, // uld
        318 => .{ .name = "Larzuk's Champion", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        319 => .{ .name = "Wisp", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_319_Wisp }, // rin
        320 => .{ .name = "Gargoyle's Bite", .base_code = 0x20737437, .has_ed = false, .vars = &VARS_320_Gargoyle_s_Bite }, // 7ts
        321 => .{ .name = "Lacerator", .base_code = 0x20386237, .has_ed = false, .vars = &VARS_321_Lacerator }, // 7b8
        322 => .{ .name = "Mang Song's Lesson", .base_code = 0x20737736, .has_ed = false, .vars = &VARS_322_Mang_Song_s_Lesson }, // 6ws
        323 => .{ .name = "Viperfork", .base_code = 0x20726237, .has_ed = false, .vars = &VARS_323_Viperfork }, // 7br
        324 => .{ .name = "Ethereal Edge", .base_code = 0x20616237, .has_ed = false, .vars = &VARS_324_Ethereal_Edge }, // 7ba
        325 => .{ .name = "Demonhorn's Edge", .base_code = 0x20646162, .has_ed = true, .vars = &VARS_325_Demonhorn_s_Edge }, // bad
        326 => .{ .name = "The Reaper's Toll", .base_code = 0x20387337, .has_ed = false, .vars = &VARS_326_The_Reaper_s_Toll }, // 7s8
        327 => .{ .name = "Spiritkeeper", .base_code = 0x20647264, .has_ed = true, .vars = &VARS_327_Spiritkeeper }, // drd
        328 => .{ .name = "Hellrack", .base_code = 0x20786836, .has_ed = false, .vars = &VARS_328_Hellrack }, // 6hx
        329 => .{ .name = "Alma Negra", .base_code = 0x20636170, .has_ed = true, .vars = &VARS_329_Alma_Negra }, // pac
        330 => .{ .name = "Darkforge Spawn", .base_code = 0x2066656E, .has_ed = true, .vars = &VARS_330_Darkforge_Spawn }, // nef
        331 => .{ .name = "Widowmaker", .base_code = 0x20777336, .has_ed = false, .vars = &VARS_331_Widowmaker }, // 6sw
        332 => .{ .name = "Bloodraven's Charge", .base_code = 0x20626D61, .has_ed = false, .vars = &VARS_332_Bloodraven_s_Charge }, // amb
        333 => .{ .name = "Ghostflame", .base_code = 0x206C6237, .has_ed = false, .vars = &VARS_333_Ghostflame }, // 7bl
        334 => .{ .name = "Shadowkiller", .base_code = 0x20736337, .has_ed = false, .vars = &VARS_334_Shadowkiller }, // 7cs
        335 => .{ .name = "Gimmershred", .base_code = 0x20617437, .has_ed = false, .vars = &VARS_335_Gimmershred }, // 7ta
        336 => .{ .name = "Griffon's Eye", .base_code = 0x20336963, .has_ed = false, .vars = &VARS_336_Griffon_s_Eye }, // ci3
        337 => .{ .name = "Windhammer", .base_code = 0x20376D37, .has_ed = false, .vars = &VARS_337_Windhammer }, // 7m7
        338 => .{ .name = "Thunderstroke", .base_code = 0x20666D61, .has_ed = false, .vars = &VARS_338_Thunderstroke }, // amf
        339 => .{ .name = "Giantmaimer", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        340 => .{ .name = "Demon's Arch", .base_code = 0x20377337, .has_ed = false, .vars = &VARS_340_Demon_s_Arch }, // 7s7
        341 => .{ .name = "Boneflame", .base_code = 0x2065656E, .has_ed = true, .vars = &VARS_341_Boneflame }, // nee
        342 => .{ .name = "Steelpillar", .base_code = 0x20377037, .has_ed = true, .vars = &VARS_342_Steelpillar }, // 7p7
        343 => .{ .name = "Nightwing's Veil", .base_code = 0x206D6875, .has_ed = true, .vars = &VARS_343_Nightwing_s_Veil }, // uhm
        344 => .{ .name = "Crown of Ages", .base_code = 0x206E7275, .has_ed = true, .vars = &VARS_344_Crown_of_Ages }, // urn
        345 => .{ .name = "Andariel's Visage", .base_code = 0x206B7375, .has_ed = true, .vars = &VARS_345_Andariel_s_Visage }, // usk
        346 => .{ .name = "Darkfear", .base_code = 0x206D6C75, .has_ed = false, .vars = &[_]VarProperty{} }, // ulm
        347 => .{ .name = "Dragonscale", .base_code = 0x20656170, .has_ed = true, .vars = &VARS_347_Dragonscale }, // pae
        348 => .{ .name = "Steel Carapice", .base_code = 0x206C7575, .has_ed = true, .vars = &VARS_348_Steel_Carapice }, // uul
        349 => .{ .name = "Medusa's Gaze", .base_code = 0x20776F75, .has_ed = true, .vars = &VARS_349_Medusa_s_Gaze }, // uow
        350 => .{ .name = "Ravenlore", .base_code = 0x20657264, .has_ed = true, .vars = &VARS_350_Ravenlore }, // dre
        351 => .{ .name = "Boneshade", .base_code = 0x20776237, .has_ed = false, .vars = &VARS_351_Boneshade }, // 7bw
        352 => .{ .name = "Nethercrow", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        353 => .{ .name = "Flamebellow", .base_code = 0x20736737, .has_ed = false, .vars = &VARS_353_Flamebellow }, // 7gs
        354 => .{ .name = "Fathom", .base_code = 0x2066626F, .has_ed = false, .vars = &VARS_354_Fathom }, // obf
        355 => .{ .name = "Wolfhowl", .base_code = 0x20636162, .has_ed = true, .vars = &VARS_355_Wolfhowl }, // bac
        356 => .{ .name = "Spirit Ward", .base_code = 0x20737475, .has_ed = true, .vars = &VARS_356_Spirit_Ward }, // uts
        357 => .{ .name = "Kira's Guardian", .base_code = 0x20326963, .has_ed = false, .vars = &VARS_357_Kira_s_Guardian }, // ci2
        358 => .{ .name = "Ormus' Robes", .base_code = 0x20697575, .has_ed = false, .vars = &VARS_358_Ormus__Robes }, // uui
        359 => .{ .name = "Gheed's Fortune", .base_code = 0x20336D63, .has_ed = false, .vars = &VARS_359_Gheed_s_Fortune }, // cm3
        360 => .{ .name = "Stormlash", .base_code = 0x206C6637, .has_ed = false, .vars = &VARS_360_Stormlash }, // 7fl
        361 => .{ .name = "Halaberd's Reign", .base_code = 0x20656162, .has_ed = true, .vars = &VARS_361_Halaberd_s_Reign }, // bae
        362 => .{ .name = "Warriv's Warder", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        363 => .{ .name = "Spike Thorn", .base_code = 0x206B7075, .has_ed = true, .vars = &VARS_363_Spike_Thorn }, // upk
        364 => .{ .name = "Dracul's Grasp", .base_code = 0x20677675, .has_ed = true, .vars = &VARS_364_Dracul_s_Grasp }, // uvg
        365 => .{ .name = "Frostwind", .base_code = 0x20736C37, .has_ed = false, .vars = &VARS_365_Frostwind }, // 7ls
        366 => .{ .name = "Templar's Might", .base_code = 0x20726175, .has_ed = true, .vars = &VARS_366_Templar_s_Might }, // uar
        367 => .{ .name = "Eschuta's temper", .base_code = 0x2063626F, .has_ed = false, .vars = &VARS_367_Eschuta_s_temper }, // obc
        368 => .{ .name = "Firelizard's Talons", .base_code = 0x20776C37, .has_ed = false, .vars = &VARS_368_Firelizard_s_Talons }, // 7lw
        369 => .{ .name = "Sandstorm Trek", .base_code = 0x20627675, .has_ed = true, .vars = &VARS_369_Sandstorm_Trek }, // uvb
        370 => .{ .name = "Marrowwalk", .base_code = 0x20626D75, .has_ed = true, .vars = &VARS_370_Marrowwalk }, // umb
        371 => .{ .name = "Heaven's Light", .base_code = 0x20637337, .has_ed = false, .vars = &VARS_371_Heaven_s_Light }, // 7sc
        372 => .{ .name = "Merman's Speed", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        373 => .{ .name = "Arachnid Mesh", .base_code = 0x20636C75, .has_ed = true, .vars = &VARS_373_Arachnid_Mesh }, // ulc
        374 => .{ .name = "Nosferatu's Coil", .base_code = 0x20637675, .has_ed = false, .vars = &VARS_374_Nosferatu_s_Coil }, // uvc
        375 => .{ .name = "Metalgrid", .base_code = 0x20756D61, .has_ed = false, .vars = &VARS_375_Metalgrid }, // amu
        376 => .{ .name = "Verdugo's Hearty Cord", .base_code = 0x20636D75, .has_ed = true, .vars = &VARS_376_Verdugo_s_Hearty_Cord }, // umc
        377 => .{ .name = "Sigurd's Staunch", .base_code = 0x20202020, .has_ed = false, .vars = &[_]VarProperty{} }, // 
        378 => .{ .name = "Carrion Wind", .base_code = 0x206E6972, .has_ed = false, .vars = &VARS_378_Carrion_Wind }, // rin
        379 => .{ .name = "Giantskull", .base_code = 0x20396875, .has_ed = false, .vars = &VARS_379_Giantskull }, // uh9
        380 => .{ .name = "Ironward", .base_code = 0x20737737, .has_ed = false, .vars = &VARS_380_Ironward }, // 7ws
        381 => .{ .name = "Annihilus", .base_code = 0x20316D63, .has_ed = false, .vars = &VARS_381_Annihilus }, // cm1
        382 => .{ .name = "Arioc's Needle", .base_code = 0x20727337, .has_ed = false, .vars = &VARS_382_Arioc_s_Needle }, // 7sr
        383 => .{ .name = "Cranebeak", .base_code = 0x20706D37, .has_ed = false, .vars = &VARS_383_Cranebeak }, // 7mp
        384 => .{ .name = "Nord's Tenderizer", .base_code = 0x206C6337, .has_ed = false, .vars = &VARS_384_Nord_s_Tenderizer }, // 7cl
        385 => .{ .name = "Earthshifter", .base_code = 0x206D6737, .has_ed = false, .vars = &VARS_385_Earthshifter }, // 7gm
        386 => .{ .name = "Wraithflight", .base_code = 0x206C6737, .has_ed = false, .vars = &VARS_386_Wraithflight }, // 7gl
        387 => .{ .name = "Bonehew", .base_code = 0x20376F37, .has_ed = false, .vars = &VARS_387_Bonehew }, // 7o7
        388 => .{ .name = "Ondal's Wisdom", .base_code = 0x20736336, .has_ed = false, .vars = &VARS_388_Ondal_s_Wisdom }, // 6cs
        389 => .{ .name = "The Reedeemer", .base_code = 0x20637337, .has_ed = false, .vars = &VARS_389_The_Reedeemer }, // 7sc
        390 => .{ .name = "Headhunter's Glory", .base_code = 0x20687375, .has_ed = false, .vars = &VARS_390_Headhunter_s_Glory }, // ush
        391 => .{ .name = "Steelrend", .base_code = 0x20676875, .has_ed = false, .vars = &VARS_391_Steelrend }, // uhg
        392 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_392_Rainbow_Facet }, // jew
        393 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_393_Rainbow_Facet }, // jew
        394 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_394_Rainbow_Facet }, // jew
        395 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_395_Rainbow_Facet }, // jew
        396 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_396_Rainbow_Facet }, // jew
        397 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_397_Rainbow_Facet }, // jew
        398 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_398_Rainbow_Facet }, // jew
        399 => .{ .name = "Rainbow Facet", .base_code = 0x2077656A, .has_ed = false, .vars = &VARS_399_Rainbow_Facet }, // jew
        400 => .{ .name = "Hellfire Torch", .base_code = 0x20326D63, .has_ed = false, .vars = &VARS_400_Hellfire_Torch }, // cm2
        else => null,
    };
}

pub const SocketRange = struct {
    min: u32,
    max: u32,
};

/// Derive the natural variable-socket range directly from the authoritative MPQ Unique table,
/// eliminating duplicate hardcoded socket switches in unique_reroll.zig.
pub fn getVariableSocketsRange(fileIndex: u32) ?SocketRange {
    const def = getUniqueDef(fileIndex) orelse return null;
    for (def.vars) |v| {
        if (v.prop_type == .sockets and v.max_val >= v.min_val and v.min_val >= 0) {
            return .{
                .min = @intCast(v.min_val),
                .max = @intCast(v.max_val),
            };
        }
    }
    return null;
}

/// Naturally fixed socket counts for fixed-socket Uniques (consolidated here with variable sockets).
pub fn getFixedSockets(fileIndex: u32) ?u32 {
    return switch (fileIndex) {
        157 => 2, // Blade of Ali Baba (2)
        175 => 3, // Hone Sundan (3)
        192 => 2, // Whichwild String (2)
        213 => 2, // Spiritforge (2)
        221 => 3, // Black Hades (3)
        225 => 2, // Mosers Blessed Circle (2)
        328 => 2, // Hellrack (2)
        363 => 1, // Spike Thorn (1)
        387 => 2, // Bonehew (2)
        else => null,
    };
}

test "unique_data SOJ entry and derived variable socket ranges" {
    const soj = getUniqueDef(122).?;
    try std.testing.expectEqualStrings("The Stone of Jordan", soj.name);
    try std.testing.expectEqual(@as(u32, 0x206E6972), soj.base_code); // "rin "
    try std.testing.expectEqual(@as(usize, 0), soj.vars.len);

    // Verify all 7 naturally variable-socket uniques are derived accurately
    try std.testing.expectEqual(SocketRange{ .min = 1, .max = 2 }, getVariableSocketsRange(290).?); // Djinn Slayer
    try std.testing.expectEqual(SocketRange{ .min = 1, .max = 3 }, getVariableSocketsRange(298).?); // Tomb Reaver
    try std.testing.expectEqual(SocketRange{ .min = 3, .max = 5 }, getVariableSocketsRange(313).?); // Runemaster
    try std.testing.expectEqual(SocketRange{ .min = 1, .max = 2 }, getVariableSocketsRange(344).?); // Crown of Ages
    try std.testing.expectEqual(SocketRange{ .min = 1, .max = 3 }, getVariableSocketsRange(371).?); // Heaven's Light
    try std.testing.expectEqual(SocketRange{ .min = 1, .max = 2 }, getVariableSocketsRange(379).?); // Giantskull
    try std.testing.expectEqual(SocketRange{ .min = 1, .max = 3 }, getVariableSocketsRange(390).?); // Headhunter's Glory
    try std.testing.expect(getVariableSocketsRange(122) == null);

    // Upgraded armor check: Wyrmhide (uui) vs Serpentskin Armor (xea)
    const xea = getArmorDef(0x20616578).?;
    const uui = getArmorDef(0x20697575).?;
    try std.testing.expect(uui.maxac > xea.maxac);
}
