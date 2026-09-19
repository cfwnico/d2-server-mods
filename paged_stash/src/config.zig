const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");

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

extern "kernel32" fn GetPrivateProfileSectionA(
    lpAppName: [*:0]const u8,
    lpReturnedString: [*]u8,
    nSize: u32,
    lpFileName: [*:0]const u8,
) callconv(.winapi) u32;

pub const MAX_WHITELIST_ACCOUNTS = 4096;

pub const Config = struct {
    enabled: bool = true,
    whitelist_mode: bool = true,
    default_pages: u32 = 1,
    expanded_pages: u32 = 20,
    wrap_around: bool = false,
    cooldown_ms: u32 = 400,
    enable_pinned_scrolls: bool = true,
    require_stash_open: bool = true,
    debug_log: bool = false,
    command_prefix: u8 = '.',
    save_dir: [128:0]u8 = undefined,

    // In-memory lowercase account name + hash set for O(1) matching with collision protection
    whitelist_hashes: [MAX_WHITELIST_ACCOUNTS]u64 = [_]u64{0} ** MAX_WHITELIST_ACCOUNTS,
    whitelist_names: [MAX_WHITELIST_ACCOUNTS][32]u8 = undefined,
    whitelist_name_lens: [MAX_WHITELIST_ACCOUNTS]u8 = [_]u8{0} ** MAX_WHITELIST_ACCOUNTS,
    whitelist_count: usize = 0,

    pub fn load() Config {
        var cfg = Config{};
        @memset(cfg.save_dir[0..], 0);

        const ini_paths = [_][*:0]const u8{
            "Z:\\mods\\paged_stash.ini",
            "/mods/paged_stash.ini",
            ".\\bin\\paged_stash.ini",
            "bin\\paged_stash.ini",
            ".\\paged_stash.ini",
            "paged_stash.ini",
        };

        const INI_PROBE_DEFAULT: i32 = -999;
        var found_path: ?[*:0]const u8 = null;
        for (ini_paths) |p| {
            const val = GetPrivateProfileIntA("PagedStash", "Enabled", INI_PROBE_DEFAULT, p);
            if (val != @as(u32, @bitCast(INI_PROBE_DEFAULT))) {
                found_path = p;
                break;
            }
        }

        const path = found_path orelse "paged_stash.ini";

        cfg.enabled = GetPrivateProfileIntA("PagedStash", "Enabled", 1, path) != 0;
        cfg.whitelist_mode = GetPrivateProfileIntA("PagedStash", "WhitelistMode", 1, path) != 0;
        cfg.default_pages = GetPrivateProfileIntA("PagedStash", "DefaultPages", 1, path);
        cfg.expanded_pages = GetPrivateProfileIntA("PagedStash", "ExpandedPages", 20, path);
        cfg.wrap_around = GetPrivateProfileIntA("PagedStash", "WrapAround", 0, path) != 0;
        cfg.cooldown_ms = GetPrivateProfileIntA("PagedStash", "CooldownMs", 400, path);
        var scroll_cfg = GetPrivateProfileIntA("PagedStash", "EnablePinnedScrolls", 999, path);
        if (scroll_cfg == 999) {
            scroll_cfg = GetPrivateProfileIntA("PagedStash", "EnableScrollButtons", 1, path);
        }
        cfg.enable_pinned_scrolls = (scroll_cfg != 0);
        cfg.require_stash_open = GetPrivateProfileIntA("PagedStash", "RequireStashOpen", 1, path) != 0;
        cfg.debug_log = GetPrivateProfileIntA("PagedStash", "DebugLog", 0, path) != 0;
        d2.g_debug_log = cfg.debug_log;

        var cmd_buf: [16]u8 = undefined;
        _ = GetPrivateProfileStringA("PagedStash", "CommandPrefix", ".", &cmd_buf, 16, path);
        cfg.command_prefix = if (cmd_buf[0] != 0) cmd_buf[0] else '.';

        var dir_buf: [128]u8 = undefined;
        _ = GetPrivateProfileStringA("PagedStash", "SaveDir", "Z:\\mods\\stash", &dir_buf, 128, path);
        const dir_len = std.mem.indexOfScalar(u8, &dir_buf, 0) orelse 13;
        @memcpy(cfg.save_dir[0..dir_len], dir_buf[0..dir_len]);
        cfg.save_dir[dir_len] = 0;

        // Load whitelist accounts from INI section [Whitelist]
        cfg.loadWhitelist(path);

        return cfg;
    }

    fn hashAccount(name: []const u8) u64 {
        var hasher = std.hash.Fnv1a_64.init();
        for (name) |c| {
            hasher.update(&[_]u8{std.ascii.toLower(c)});
        }
        return hasher.final();
    }

    fn loadWhitelist(self: *Config, ini_path: [*:0]const u8) void {
        self.whitelist_count = 0;

        var sec_buf: [32768]u8 = undefined;
        const read_len = GetPrivateProfileSectionA("Whitelist", &sec_buf, sec_buf.len, ini_path);
        if (read_len > 0 and read_len < sec_buf.len - 2) {
            var i: usize = 0;
            while (i < read_len) {
                const entry_slice = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&sec_buf[i])), 0);
                if (entry_slice.len > 0) {
                    // entry could be "account" or "account=1"
                    const eq_idx = std.mem.indexOfScalar(u8, entry_slice, '=');
                    const acc_raw = if (eq_idx) |idx| entry_slice[0..idx] else entry_slice;
                    const acc = std.mem.trim(u8, acc_raw, " \t\r\n");

                    if (acc.len > 0 and self.whitelist_count < MAX_WHITELIST_ACCOUNTS) {
                        const h = hashAccount(acc);
                        self.whitelist_hashes[self.whitelist_count] = h;
                        // Store lowercased name for hash collision verification
                        const store_len = @min(acc.len, 31);
                        for (acc[0..store_len], 0..) |c, ci| {
                            self.whitelist_names[self.whitelist_count][ci] = std.ascii.toLower(c);
                        }
                        self.whitelist_names[self.whitelist_count][store_len] = 0;
                        self.whitelist_name_lens[self.whitelist_count] = @intCast(store_len);
                        self.whitelist_count += 1;
                    }
                }
                i += entry_slice.len + 1;
            }
        }

        d2.logMsg("Loaded {d} whitelist accounts from {s}", .{ self.whitelist_count, ini_path });
    }

    pub fn isAccountWhitelisted(self: *const Config, account_name: []const u8) bool {
        if (!self.whitelist_mode) return true; // all accounts have access if whitelist_mode is disabled
        if (account_name.len == 0) return false;

        const h = hashAccount(account_name);
        for (self.whitelist_hashes[0..self.whitelist_count], 0..) |wh, idx| {
            if (wh == h) {
                // Verify with exact lowercased string comparison to prevent hash collisions
                const stored_len = self.whitelist_name_lens[idx];
                if (stored_len != account_name.len) continue;
                var match = true;
                for (account_name, 0..) |c, ci| {
                    if (std.ascii.toLower(c) != self.whitelist_names[idx][ci]) {
                        match = false;
                        break;
                    }
                }
                if (match) return true;
            }
        }
        return false;
    }

    pub fn getMaxPagesForAccount(self: *const Config, account_name: []const u8) u32 {
        if (self.isAccountWhitelisted(account_name)) {
            return self.expanded_pages;
        }
        return self.default_pages;
    }
};
