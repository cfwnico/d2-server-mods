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
    wrap_around: bool = true,
    cooldown_ms: u32 = 400,
    enable_pinned_scrolls: bool = true,
    command_prefix: u8 = '.',
    save_dir: [128:0]u8 = undefined,

    // In-memory lowercase account hash set for O(1) matching
    whitelist_hashes: [MAX_WHITELIST_ACCOUNTS]u64 = [_]u64{0} ** MAX_WHITELIST_ACCOUNTS,
    whitelist_count: usize = 0,

    pub fn load() Config {
        var cfg = Config{};
        @memset(cfg.save_dir[0..], 0);

        const ini_paths = [_][*:0]const u8{
            "Z:\\mods\\paged_stash.ini",
            "paged_stash.ini",
        };

        var found_path: ?[*:0]const u8 = null;
        for (ini_paths) |p| {
            const val = GetPrivateProfileIntA("PagedStash", "Enabled", -999, p);
            if (val != 4294966297) { // not -999 (DWORD)
                found_path = p;
                break;
            }
        }

        const path = found_path orelse "paged_stash.ini";

        cfg.enabled = GetPrivateProfileIntA("PagedStash", "Enabled", 1, path) != 0;
        cfg.whitelist_mode = GetPrivateProfileIntA("PagedStash", "WhitelistMode", 1, path) != 0;
        cfg.default_pages = GetPrivateProfileIntA("PagedStash", "DefaultPages", 1, path);
        cfg.expanded_pages = GetPrivateProfileIntA("PagedStash", "ExpandedPages", 20, path);
        cfg.wrap_around = GetPrivateProfileIntA("PagedStash", "WrapAround", 1, path) != 0;
        cfg.cooldown_ms = GetPrivateProfileIntA("PagedStash", "CooldownMs", 400, path);
        cfg.enable_pinned_scrolls = GetPrivateProfileIntA("PagedStash", "EnablePinnedScrolls", 1, path) != 0;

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
        for (self.whitelist_hashes[0..self.whitelist_count]) |wh| {
            if (wh == h) return true;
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
