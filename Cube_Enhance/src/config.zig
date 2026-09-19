const std = @import("std");
const win = std.os.windows;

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

pub const UniqueRerollConfig = struct {
    enabled: bool = true,
    has_input2: bool = true,
    input1_str: [8]u8 = [_]u8{ 'r', '2', '6', 0, 0, 0, 0, 0 },
    input2_str: [8]u8 = [_]u8{ 'y', 'p', 's', 0, 0, 0, 0, 0 },
    input1_code: u32 = 0,
    input2_code: u32 = 0,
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
    input1_str: [8]u8 = [_]u8{ 'r', '2', '6', 0, 0, 0, 0, 0 },
    input2_str: [8]u8 = [_]u8{ 'w', 'm', 's', 0, 0, 0, 0, 0 },
    input1_code: u32 = 0,
    input2_code: u32 = 0,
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

pub const Config = struct {
    enabled: bool = true,
    debug_log: bool = true,

    unique_reroll: UniqueRerollConfig = .{},

    // 4 Aura recipe slots
    aura_recipe1: AuraRecipeConfig = .{},
    aura_recipe2: AuraRecipeConfig = .{},
    aura_recipe3: AuraRecipeConfig = .{},
    aura_recipe4: AuraRecipeConfig = .{},

    // 1.11 Classic Ebug Socketing
    ebug_socket: EbugSocketConfig = .{},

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

    fn loadCode(section: [*:0]const u8, key: [*:0]const u8, default_val: [*:0]const u8, out_str: *[8]u8, ini: [*:0]const u8) u32 {
        var str_buf: [32]u8 = undefined;
        const len = GetPrivateProfileStringA(section, key, default_val, &str_buf, 32, ini);
        const slice = std.mem.trim(u8, str_buf[0..len], " \t\r\n");
        @memset(out_str, 0);
        const cp_len = @min(slice.len, 7);
        @memcpy(out_str[0..cp_len], slice[0..cp_len]);
        return parseCode(slice);
    }

    fn loadAuraRecipe(section: [*:0]const u8, default_in1: []const u8, ini: [*:0]const u8) AuraRecipeConfig {
        var r = AuraRecipeConfig{};
        r.enabled = GetPrivateProfileIntA(section, "Enable", 1, ini) != 0;

        var str_buf1: [32]u8 = undefined;
        var def_buf1: [32:0]u8 = undefined;
        const def_ptr1 = std.fmt.bufPrintZ(&def_buf1, "{s}", .{default_in1}) catch "r26";
        const len1 = GetPrivateProfileStringA(section, "Input1", def_ptr1.ptr, &str_buf1, 32, ini);
        const slice1 = std.mem.trim(u8, str_buf1[0..len1], " \t\r\n");
        @memset(&r.input1_str, 0);
        const copy_len1 = @min(slice1.len, 7);
        @memcpy(r.input1_str[0..copy_len1], slice1[0..copy_len1]);
        r.input1_code = parseCode(slice1);

        var str_buf2: [32]u8 = undefined;
        const len2 = GetPrivateProfileStringA(section, "Input2", "wms", &str_buf2, 32, ini);
        const slice2 = std.mem.trim(u8, str_buf2[0..len2], " \t\r\n");
        @memset(&r.input2_str, 0);
        const copy_len2 = @min(slice2.len, 7);
        @memcpy(r.input2_str[0..copy_len2], slice2[0..copy_len2]);
        r.input2_code = parseCode(slice2);

        const count_raw = GetPrivateProfileIntA(section, "AuraCount", 0, ini);
        const count = @min(@as(usize, @intCast(count_raw)), 16);
        r.aura_count = 0;
        r.total_weight = 0;

        var i: usize = 1;
        while (i <= count) : (i += 1) {
            var key_buf: [16:0]u8 = undefined;
            const key = std.fmt.bufPrintZ(&key_buf, "Aura{d}", .{i}) catch break;
            var val_buf: [128]u8 = undefined;
            const val_len = GetPrivateProfileStringA(section, key.ptr, "", &val_buf, 128, ini);
            if (val_len == 0) continue;
            const val_slice = std.mem.trim(u8, val_buf[0..val_len], " \t\r\n");

            var it = std.mem.splitScalar(u8, val_slice, ',');
            const s_skill = it.next() orelse continue;
            const s_min = it.next() orelse continue;
            const s_max = it.next() orelse continue;
            const s_wt = it.next() orelse continue;
            const s_name = it.next() orelse "";

            const skill_id = std.fmt.parseInt(u16, std.mem.trim(u8, s_skill, " \t"), 10) catch continue;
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
            const cplen = @min(name_str.len, 23);
            @memcpy(entry.name[0..cplen], name_str[0..cplen]);

            r.auras[r.aura_count] = entry;
            r.aura_count += 1;
            r.total_weight += wt;
        }

        return r;
    }

    pub fn load() Config {
        var cfg = Config{};

        const ini_paths = [_][*:0]const u8{
            "Z:\\mods\\Cube_Enhance.ini",
            "/mods/Cube_Enhance.ini",
            ".\\bin\\Cube_Enhance.ini",
            "bin\\Cube_Enhance.ini",
            "Cube_Enhance.ini",
            ".\\Cube_Enhance.ini",
            ".\\mods\\Cube_Enhance.ini",
        };

        var found_path: ?[*:0]const u8 = null;
        for (ini_paths) |p| {
            // Probe whether the INI file exists by reading with a sentinel default of -1 (0xFFFFFFFF).
            // GetPrivateProfileIntA returns the default value when the file or key is absent.
            // 0xFFFFFFFF and 4294967295 are identical values; only one comparison is needed.
            const val = GetPrivateProfileIntA("Settings", "Enable", -1, p);
            if (val != 0xFFFFFFFF) {
                found_path = p;
                break;
            }
        }

        const ini = found_path orelse "Cube_Enhance.ini";

        cfg.enabled = GetPrivateProfileIntA("Settings", "Enable", 1, ini) != 0;
        cfg.debug_log = GetPrivateProfileIntA("Settings", "DebugLog", 1, ini) != 0;

        // [UniqueReroll] section
        cfg.unique_reroll.enabled = GetPrivateProfileIntA("UniqueReroll", "Enable", 1, ini) != 0;

        // Use loadCode (same logic as loadAuraRecipe) to eliminate duplicated
        // GetPrivateProfileString + trim + memcpy + parseCode boilerplate.
        cfg.unique_reroll.input1_code = loadCode("UniqueReroll", "Input1", "r26", &cfg.unique_reroll.input1_str, ini);
        const raw_input2_code = loadCode("UniqueReroll", "Input2", "yps", &cfg.unique_reroll.input2_str, ini);

        const input2_slice = std.mem.sliceTo(&cfg.unique_reroll.input2_str, 0);
        if (input2_slice.len == 0 or std.mem.eql(u8, input2_slice, "none") or std.mem.eql(u8, input2_slice, "0")) {
            cfg.unique_reroll.has_input2 = false;
            cfg.unique_reroll.input2_code = 0;
        } else {
            cfg.unique_reroll.has_input2 = true;
            cfg.unique_reroll.input2_code = raw_input2_code;
        }

        // [AuraRecipe1..4]
        cfg.aura_recipe1 = loadAuraRecipe("AuraRecipe1", "r26", ini);
        cfg.aura_recipe2 = loadAuraRecipe("AuraRecipe2", "r28", ini);
        cfg.aura_recipe3 = loadAuraRecipe("AuraRecipe3", "r30", ini);
        cfg.aura_recipe4 = loadAuraRecipe("AuraRecipe4", "r31", ini);

        // [EbugSocket]
        cfg.ebug_socket.enabled = GetPrivateProfileIntA("EbugSocket", "Enable", 1, ini) != 0;

        return cfg;
    }
};
