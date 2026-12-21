const std = @import("std");

extern "kernel32" fn GetPrivateProfileIntA(
    lpAppName: [*:0]const u8,
    lpKeyName: [*:0]const u8,
    nDefault: i32,
    lpFileName: [*:0]const u8,
) callconv(.winapi) u32;

extern "kernel32" fn GetPrivateProfileStringA(
    lpAppName: [*:0]const u8,
    lpKeyName: [*:0]const u8,
    lpDefault: [*:0]const u8,
    lpReturnedString: [*]u8,
    nSize: u32,
    lpFileName: [*:0]const u8,
) callconv(.winapi) u32;

/// UniqueItems.txt / live 1.14d server memory row index for The Stone of Jordan.
pub const SOJ_FILE_INDEX: u32 = 122;
pub const SOJ_RING_CODE: u32 = parseCode("rin");

/// Canonical 4-byte packed D2 item code (padded with ASCII spaces to 4 bytes).
pub fn parseCode(str: []const u8) u32 {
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

pub const CatalystKind = enum(u8) {
    none,
    item_code,
    unique_soj,
};

/// Unified catalyst specification supporting normal 4-byte item codes (e.g. r26, wms),
/// optional empty/none/"0", and exact Stone of Jordan ("soj") matching.
pub const CatalystSpec = struct {
    kind: CatalystKind = .none,
    code: u32 = 0,
    raw_str: [8]u8 = [_]u8{0} ** 8,

    pub fn fromStr(raw: []const u8) CatalystSpec {
        const trimmed = std.mem.trim(u8, raw, " \t\r\n");
        var spec = CatalystSpec{};
        const cp_len = @min(trimmed.len, spec.raw_str.len - 1);
        @memcpy(spec.raw_str[0..cp_len], trimmed[0..cp_len]);

        if (trimmed.len == 0 or
            std.ascii.eqlIgnoreCase(trimmed, "none") or
            std.mem.eql(u8, trimmed, "0"))
        {
            spec.kind = .none;
            spec.code = 0;
            return spec;
        }

        if (std.ascii.eqlIgnoreCase(trimmed, "soj")) {
            spec.kind = .unique_soj;
            spec.code = SOJ_RING_CODE;
            return spec;
        }

        spec.kind = .item_code;
        spec.code = parseCode(trimmed);
        return spec;
    }

    pub fn isEnabled(self: CatalystSpec) bool {
        return self.kind != .none;
    }

    pub fn displayName(self: *const CatalystSpec) []const u8 {
        const s = std.mem.sliceTo(&self.raw_str, 0);
        return if (s.len > 0) s else "none";
    }

    pub fn eql(a: CatalystSpec, b: CatalystSpec) bool {
        return a.kind == b.kind and a.code == b.code;
    }

    /// True if any single item could match both catalyst specs (e.g. `soj` overlaps `rin`).
    pub fn overlaps(a: CatalystSpec, b: CatalystSpec) bool {
        if (!a.isEnabled() and !b.isEnabled()) return true;
        if (!a.isEnabled() or !b.isEnabled()) return false;
        return a.code == b.code;
    }

    /// Check whether a cube item satisfies this catalyst specification.
    /// For `soj`, strictly requires: ring code ("rin") + Unique quality (7) + dwFileIndex 122 + Identified.
    pub fn matchesItem(self: CatalystSpec, code: u32, quality: u32, file_index: u32, identified: bool) bool {
        return switch (self.kind) {
            .none => false,
            .item_code => code == self.code,
            .unique_soj => code == SOJ_RING_CODE and quality == 7 and file_index == SOJ_FILE_INDEX and identified,
        };
    }
};

pub const UniqueRerollConfig = struct {
    enabled: bool = true,
    input1: CatalystSpec = CatalystSpec.fromStr("r26"),
    input2: CatalystSpec = CatalystSpec.fromStr("yps"),
};

pub const UniqueMaximizeConfig = struct {
    enabled: bool = true,
    input1: CatalystSpec = CatalystSpec.fromStr("soj"),
    input2: CatalystSpec = CatalystSpec.fromStr("wms"),
};

pub const AuraEntry = struct {
    skill_id: u16 = 0,
    min_lvl: u8 = 1,
    max_lvl: u8 = 1,
    weight: u16 = 1,
    name: [24]u8 = [_]u8{0} ** 24,

    pub fn getName(self: *const AuraEntry) []const u8 {
        return std.mem.sliceTo(&self.name, 0);
    }
};

pub const AuraRecipeConfig = struct {
    enabled: bool = true,
    input1: CatalystSpec = CatalystSpec.fromStr("r26"),
    input2: CatalystSpec = CatalystSpec.fromStr("wms"),
    aura_count: usize = 0,
    total_weight: u32 = 0,
    auras: [16]AuraEntry = [_]AuraEntry{.{}} ** 16,

    pub fn pickAura(self: *const AuraRecipeConfig, seed: u32) ?AuraEntry {
        if (self.aura_count == 0 or self.total_weight == 0) return null;
        const target = seed % self.total_weight;
        var current: u32 = 0;
        for (self.auras[0..self.aura_count]) |a| {
            current += a.weight;
            if (target < current) return a;
        }
        return self.auras[0];
    }
};

pub const EbugSocketConfig = struct {
    enabled: bool = true,
};

pub fn parseAuraLine(val_slice: []const u8) ?AuraEntry {
    const trimmed = std.mem.trim(u8, val_slice, " \t\r\n");
    if (trimmed.len == 0) return null;

    var it = std.mem.splitScalar(u8, trimmed, ',');
    const s_skill = it.next() orelse return null;
    const s_min = it.next() orelse return null;
    const s_max = it.next() orelse return null;
    const s_wt = it.next() orelse return null;
    const s_name = it.next() orelse "";

    const skill_id = std.fmt.parseInt(u16, std.mem.trim(u8, s_skill, " \t"), 10) catch return null;
    const min_lvl = std.fmt.parseInt(u8, std.mem.trim(u8, s_min, " \t"), 10) catch 1;
    const max_lvl = std.fmt.parseInt(u8, std.mem.trim(u8, s_max, " \t"), 10) catch min_lvl;
    const wt = std.fmt.parseInt(u16, std.mem.trim(u8, s_wt, " \t"), 10) catch 1;
    const name_str = std.mem.trim(u8, s_name, " \t\r\n");

    var entry = AuraEntry{
        .skill_id = skill_id,
        .min_lvl = min_lvl,
        .max_lvl = if (max_lvl >= min_lvl) max_lvl else min_lvl,
        .weight = wt,
    };
    const cplen = @min(name_str.len, entry.name.len - 1);
    @memcpy(entry.name[0..cplen], name_str[0..cplen]);
    return entry;
}

fn pairsCollide(a1: CatalystSpec, a2: CatalystSpec, b1: CatalystSpec, b2: CatalystSpec) bool {
    if (!a1.isEnabled() or !b1.isEnabled()) return false;
    return (a1.overlaps(b1) and a2.overlaps(b2)) or (a1.overlaps(b2) and a2.overlaps(b1));
}

pub const Config = struct {
    enabled: bool = true,
    debug_log: bool = false,

    unique_reroll: UniqueRerollConfig = .{},
    unique_maximize: UniqueMaximizeConfig = .{},
    aura_recipes: [4]AuraRecipeConfig = .{
        .{ .input1 = CatalystSpec.fromStr("r26"), .input2 = CatalystSpec.fromStr("wms") },
        .{ .input1 = CatalystSpec.fromStr("r28"), .input2 = CatalystSpec.fromStr("wms") },
        .{ .input1 = CatalystSpec.fromStr("r30"), .input2 = CatalystSpec.fromStr("wms") },
        .{ .input1 = CatalystSpec.fromStr("r31"), .input2 = CatalystSpec.fromStr("wms") },
    },
    ebug_socket: EbugSocketConfig = .{},

    fn loadCatalyst(section: [*:0]const u8, key: [*:0]const u8, default_val: [*:0]const u8, ini: [*:0]const u8) CatalystSpec {
        var str_buf: [32]u8 = undefined;
        const len = GetPrivateProfileStringA(section, key, default_val, &str_buf, 32, ini);
        return CatalystSpec.fromStr(str_buf[0..len]);
    }

    fn loadAuraRecipe(section: [*:0]const u8, default_in1: [*:0]const u8, ini: [*:0]const u8) AuraRecipeConfig {
        var r = AuraRecipeConfig{};
        r.enabled = GetPrivateProfileIntA(section, "Enable", 1, ini) != 0;
        r.input1 = loadCatalyst(section, "Input1", default_in1, ini);
        r.input2 = loadCatalyst(section, "Input2", "wms", ini);

        const count_raw = GetPrivateProfileIntA(section, "AuraCount", 0, ini);
        const count = @min(@as(usize, @intCast(count_raw)), r.auras.len);
        r.aura_count = 0;
        r.total_weight = 0;

        var i: usize = 1;
        while (i <= count) : (i += 1) {
            var key_buf: [16:0]u8 = undefined;
            const key = std.fmt.bufPrintZ(&key_buf, "Aura{d}", .{i}) catch break;
            var val_buf: [128]u8 = undefined;
            const val_len = GetPrivateProfileStringA(section, key.ptr, "", &val_buf, 128, ini);
            if (val_len == 0) continue;

            if (parseAuraLine(val_buf[0..val_len])) |entry| {
                r.auras[r.aura_count] = entry;
                r.aura_count += 1;
                r.total_weight += entry.weight;
            }
        }

        return r;
    }

    /// Detect overlapping catalyst pairs among enabled custom recipes so INI conflicts never go silent.
    pub fn detectFirstConflict(self: *const Config, buf: []u8) ?[]const u8 {
        if (self.unique_maximize.enabled and self.unique_reroll.enabled) {
            if (pairsCollide(self.unique_maximize.input1, self.unique_maximize.input2, self.unique_reroll.input1, self.unique_reroll.input2)) {
                return std.fmt.bufPrint(buf, "UniqueMaximize({s}+{s}) collides with UniqueReroll", .{
                    self.unique_maximize.input1.displayName(),
                    self.unique_maximize.input2.displayName(),
                }) catch "UniqueMaximize collides with UniqueReroll";
            }
        }

        for (self.aura_recipes, 0..) |ar, idx| {
            if (!ar.enabled) continue;
            if (self.unique_maximize.enabled and
                pairsCollide(self.unique_maximize.input1, self.unique_maximize.input2, ar.input1, ar.input2))
            {
                return std.fmt.bufPrint(buf, "UniqueMaximize({s}+{s}) shadows AuraRecipe{d} for Unique items", .{
                    self.unique_maximize.input1.displayName(),
                    self.unique_maximize.input2.displayName(),
                    idx + 1,
                }) catch "UniqueMaximize shadows AuraRecipe";
            }
            if (self.unique_reroll.enabled and
                pairsCollide(self.unique_reroll.input1, self.unique_reroll.input2, ar.input1, ar.input2))
            {
                return std.fmt.bufPrint(buf, "UniqueReroll({s}+{s}) shadows AuraRecipe{d} for Unique items", .{
                    self.unique_reroll.input1.displayName(),
                    self.unique_reroll.input2.displayName(),
                    idx + 1,
                }) catch "UniqueReroll shadows AuraRecipe";
            }
            for (self.aura_recipes[idx + 1 ..], idx + 1..) |ar2, idx2| {
                if (!ar2.enabled) continue;
                if (pairsCollide(ar.input1, ar.input2, ar2.input1, ar2.input2)) {
                    return std.fmt.bufPrint(buf, "AuraRecipe{d}({s}+{s}) collides with AuraRecipe{d}", .{
                        idx + 1,
                        ar.input1.displayName(),
                        ar.input2.displayName(),
                        idx2 + 1,
                    }) catch "AuraRecipe collision";
                }
            }
        }
        return null;
    }

    pub fn formatSummary(self: *const Config, buf: *[256]u8) []const u8 {
        var enabled_auras: usize = 0;
        for (self.aura_recipes) |ar| {
            if (ar.enabled and ar.aura_count > 0 and ar.total_weight > 0) enabled_auras += 1;
        }
        return std.fmt.bufPrint(buf, "Enable={d}, Debug={d} | Max({d}:{s}+{s}) | Reroll({d}:{s}+{s}) | AuraPools={d}/4 | Ebug={d}", .{
            @intFromBool(self.enabled),
            @intFromBool(self.debug_log),
            @intFromBool(self.unique_maximize.enabled),
            self.unique_maximize.input1.displayName(),
            self.unique_maximize.input2.displayName(),
            @intFromBool(self.unique_reroll.enabled),
            self.unique_reroll.input1.displayName(),
            self.unique_reroll.input2.displayName(),
            enabled_auras,
            @intFromBool(self.ebug_socket.enabled),
        }) catch "Config summary truncated";
    }

    pub fn load() Config {
        var cfg = Config{};

        const ini_paths = [_][*:0]const u8{
            "Z:\\mods\\cube_enhance.ini",
            "/mods/cube_enhance.ini",
            ".\\bin\\cube_enhance.ini",
            "bin\\cube_enhance.ini",
            "cube_enhance.ini",
            ".\\cube_enhance.ini",
            ".\\mods\\cube_enhance.ini",
        };

        var found_path: ?[*:0]const u8 = null;
        for (ini_paths) |p| {
            const val = GetPrivateProfileIntA("Settings", "Enable", -1, p);
            if (val != 0xFFFFFFFF) {
                found_path = p;
                break;
            }
        }

        const ini = found_path orelse "cube_enhance.ini";

        cfg.enabled = GetPrivateProfileIntA("Settings", "Enable", 1, ini) != 0;
        cfg.debug_log = GetPrivateProfileIntA("Settings", "DebugLog", 0, ini) != 0;

        // [UniqueReroll]
        cfg.unique_reroll.enabled = GetPrivateProfileIntA("UniqueReroll", "Enable", 1, ini) != 0;
        cfg.unique_reroll.input1 = loadCatalyst("UniqueReroll", "Input1", "r26", ini);
        cfg.unique_reroll.input2 = loadCatalyst("UniqueReroll", "Input2", "yps", ini);

        // [UniqueMaximize]
        cfg.unique_maximize.enabled = GetPrivateProfileIntA("UniqueMaximize", "Enable", 1, ini) != 0;
        cfg.unique_maximize.input1 = loadCatalyst("UniqueMaximize", "Input1", "soj", ini);
        cfg.unique_maximize.input2 = loadCatalyst("UniqueMaximize", "Input2", "wms", ini);

        // [AuraRecipe1..4]
        const aura_sections = [_][*:0]const u8{ "AuraRecipe1", "AuraRecipe2", "AuraRecipe3", "AuraRecipe4" };
        const aura_defaults = [_][*:0]const u8{ "r26", "r28", "r30", "r31" };
        for (0..4) |idx| {
            cfg.aura_recipes[idx] = loadAuraRecipe(aura_sections[idx], aura_defaults[idx], ini);
        }

        // [EbugSocket]
        cfg.ebug_socket.enabled = GetPrivateProfileIntA("EbugSocket", "Enable", 1, ini) != 0;

        return cfg;
    }
};

test "CatalystSpec parses item codes, none, and SOJ accurately" {
    const soj = CatalystSpec.fromStr("SOJ");
    try std.testing.expectEqual(CatalystKind.unique_soj, soj.kind);
    try std.testing.expectEqual(SOJ_RING_CODE, soj.code);
    // Must strictly require ring + Unique(7) + file_index 122 + identified
    try std.testing.expect(soj.matchesItem(SOJ_RING_CODE, 7, 122, true));
    try std.testing.expect(!soj.matchesItem(SOJ_RING_CODE, 7, 122, false)); // Unidentified SOJ rejected (anti free-ID)
    try std.testing.expect(!soj.matchesItem(SOJ_RING_CODE, 7, 120, true)); // Nagelring rejected
    try std.testing.expect(!soj.matchesItem(SOJ_RING_CODE, 4, 122, true)); // Magic ring rejected
    try std.testing.expect(!soj.matchesItem(parseCode("amu"), 7, 122, true)); // Non-ring rejected

    const rune = CatalystSpec.fromStr("r27");
    try std.testing.expectEqual(CatalystKind.item_code, rune.kind);
    try std.testing.expect(rune.matchesItem(parseCode("r27"), 2, 0, false));
    try std.testing.expect(!rune.matchesItem(parseCode("r28"), 2, 0, true));

    const empty = CatalystSpec.fromStr("none");
    try std.testing.expectEqual(CatalystKind.none, empty.kind);
    try std.testing.expect(!empty.isEnabled());
    try std.testing.expect(!CatalystSpec.fromStr("0").isEnabled());
}

test "Config conflict detector flags colliding recipes and passes default SOJ config" {
    var default_cfg = Config{};
    var buf: [128]u8 = undefined;
    try std.testing.expect(default_cfg.detectFirstConflict(&buf) == null);

    // Reproducing the historical r28 + wms collision between UniqueMaximize and AuraRecipe2
    default_cfg.unique_maximize.input1 = CatalystSpec.fromStr("r28");
    default_cfg.unique_maximize.input2 = CatalystSpec.fromStr("wms");
    const conflict = default_cfg.detectFirstConflict(&buf);
    try std.testing.expect(conflict != null);
    try std.testing.expect(std.mem.indexOf(u8, conflict.?, "AuraRecipe2") != null);

    // Also catches subset overlap: soj + wms collides with rin + wms
    var soj_rin_cfg = Config{};
    soj_rin_cfg.aura_recipes[0].input1 = CatalystSpec.fromStr("rin");
    soj_rin_cfg.aura_recipes[0].input2 = CatalystSpec.fromStr("wms");
    const soj_conflict = soj_rin_cfg.detectFirstConflict(&buf);
    try std.testing.expect(soj_conflict != null);
    try std.testing.expect(std.mem.indexOf(u8, soj_conflict.?, "AuraRecipe1") != null);
}

test "parseAuraLine and AuraRecipeConfig.pickAura handle weights and bounds" {
    const a1 = parseAuraLine("123, 10, 16, 30, Conviction").?;
    try std.testing.expectEqual(@as(u16, 123), a1.skill_id);
    try std.testing.expectEqual(@as(u8, 10), a1.min_lvl);
    try std.testing.expectEqual(@as(u8, 16), a1.max_lvl);
    try std.testing.expectEqual(@as(u16, 30), a1.weight);
    try std.testing.expectEqualStrings("Conviction", a1.getName());

    // Inverted min > max clamps max to min
    const a2 = parseAuraLine("98, 12, 8, 10, Might").?;
    try std.testing.expectEqual(@as(u8, 12), a2.max_lvl);

    var r = AuraRecipeConfig{};
    r.auras[0] = a1;
    r.auras[1] = a2;
    r.aura_count = 2;
    r.total_weight = 40;
    try std.testing.expectEqual(@as(u16, 123), r.pickAura(0).?.skill_id);
    try std.testing.expectEqual(@as(u16, 123), r.pickAura(29).?.skill_id);
    try std.testing.expectEqual(@as(u16, 98), r.pickAura(30).?.skill_id);
    try std.testing.expectEqual(@as(u16, 98), r.pickAura(39).?.skill_id);
}
