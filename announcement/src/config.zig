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

extern "kernel32" fn GetFileAttributesA(lpFileName: [*:0]const u8) callconv(.winapi) u32;

extern "kernel32" fn MultiByteToWideChar(
    CodePage: u32,
    dwFlags: u32,
    lpMultiByteStr: [*]const u8,
    cbMultiByte: i32,
    lpWideCharStr: [*]u16,
    cchWideChar: i32,
) callconv(.winapi) i32;

extern "kernel32" fn WideCharToMultiByte(
    CodePage: u32,
    dwFlags: u32,
    lpWideCharStr: [*]const u16,
    cchWideChar: i32,
    lpMultiByteStr: [*]u8,
    cbMultiByte: i32,
    lpDefaultChar: ?[*:0]const u8,
    lpUsedDefaultChar: ?*win.BOOL,
) callconv(.winapi) i32;

const FILETIME = extern struct {
    dwLowDateTime: u32,
    dwHighDateTime: u32,
};

const WIN32_FILE_ATTRIBUTE_DATA = extern struct {
    dwFileAttributes: u32,
    ftCreationTime: FILETIME,
    ftLastAccessTime: FILETIME,
    ftLastWriteTime: FILETIME,
    nFileSizeHigh: u32,
    nFileSizeLow: u32,
};

extern "kernel32" fn GetFileAttributesExA(
    lpFileName: [*:0]const u8,
    fInfoLevelId: u32,
    lpFileInformation: *WIN32_FILE_ATTRIBUTE_DATA,
) callconv(.winapi) win.BOOL;

var g_ini_path: [*:0]const u8 = ".\\announcement.ini";
var g_ini_path_resolved: bool = false;
var g_last_write_low: u32 = 0;
var g_last_write_high: u32 = 0;

fn resolveIniPath() [*:0]const u8 {
    if (g_ini_path_resolved) return g_ini_path;

    const paths = [_][*:0]const u8{
        "Z:\\mods\\announcement.ini",
        "/mods/announcement.ini",
        ".\\bin\\announcement.ini",
        "bin\\announcement.ini",
        ".\\announcement.ini",
        "announcement.ini",
    };

    for (paths) |p| {
        const attr = GetFileAttributesA(p);
        if (attr != 0xFFFFFFFF) {
            g_ini_path = p;
            break;
        }
    }

    g_ini_path_resolved = true;
    return g_ini_path;
}

pub fn parseColor(str: []const u8) u8 {
    const trimmed = std.mem.trim(u8, str, " \t\r\n\"'");
    if (trimmed.len == 0) return 4; // Default gold

    // Try parsing as integer (e.g. "4", "2")
    if (std.fmt.parseInt(u8, trimmed, 10)) |val| {
        return val;
    } else |_| {}

    // Match friendly color names (case-insensitive)
    if (std.ascii.eqlIgnoreCase(trimmed, "white")) return 0;
    if (std.ascii.eqlIgnoreCase(trimmed, "red")) return 1;
    if (std.ascii.eqlIgnoreCase(trimmed, "green")) return 2;
    if (std.ascii.eqlIgnoreCase(trimmed, "blue")) return 3;
    if (std.ascii.eqlIgnoreCase(trimmed, "gold") or std.ascii.eqlIgnoreCase(trimmed, "unique")) return 4;
    if (std.ascii.eqlIgnoreCase(trimmed, "grey") or std.ascii.eqlIgnoreCase(trimmed, "gray")) return 5;
    if (std.ascii.eqlIgnoreCase(trimmed, "black")) return 6;
    if (std.ascii.eqlIgnoreCase(trimmed, "tan")) return 7;
    if (std.ascii.eqlIgnoreCase(trimmed, "orange") or std.ascii.eqlIgnoreCase(trimmed, "crafted")) return 8;
    if (std.ascii.eqlIgnoreCase(trimmed, "yellow") or std.ascii.eqlIgnoreCase(trimmed, "rare")) return 9;
    if (std.ascii.eqlIgnoreCase(trimmed, "darkgreen")) return 10;
    if (std.ascii.eqlIgnoreCase(trimmed, "purple")) return 11;

    return 4; // Default to gold
}

/// Convert input string (typically UTF-8 from modern text editor) to GBK (CP936) bytes
/// required by Diablo II's in-game chat engine (MultiByteToWideChar(0, ...)).
pub fn ensureGbkEncoding(src: []const u8, dst: []u8) usize {
    var has_high_bytes = false;
    for (src) |b| {
        if (b >= 0x80) {
            has_high_bytes = true;
            break;
        }
    }
    if (!has_high_bytes) {
        // Pure ASCII: copy directly
        const n = @min(src.len, dst.len);
        @memcpy(dst[0..n], src[0..n]);
        return n;
    }

    // Try converting from UTF-8 to UTF-16
    // MB_ERR_INVALID_CHARS = 0x08 ensures it succeeds only on valid UTF-8
    var wbuf: [256]u16 = undefined;
    const wlen = MultiByteToWideChar(65001, 0x08, src.ptr, @intCast(src.len), &wbuf, 256);
    if (wlen > 0) {
        // Convert UTF-16 to GBK (CodePage 936)
        const gbk_len = WideCharToMultiByte(936, 0, &wbuf, wlen, dst.ptr, @intCast(dst.len), null, null);
        if (gbk_len > 0) {
            return @intCast(gbk_len);
        }
    }

    // Fallback: if already GBK or conversion not possible, copy as-is
    const n = @min(src.len, dst.len);
    @memcpy(dst[0..n], src[0..n]);
    return n;
}

pub const AnnouncementItem = struct {
    packet_text: [256]u8 = [_]u8{0} ** 256,
    packet_len: usize = 0,
    log_text: [256]u8 = [_]u8{0} ** 256,
    log_len: usize = 0,
    color: u8 = 4,

    pub fn packetSlice(self: *const AnnouncementItem) []const u8 {
        return self.packet_text[0..self.packet_len];
    }

    pub fn logSlice(self: *const AnnouncementItem) []const u8 {
        return self.log_text[0..self.log_len];
    }
};

pub const JoinConfig = struct {
    enabled: bool = true,
    count: u32 = 0,
    items: [10]AnnouncementItem = [_]AnnouncementItem{.{}} ** 10,
};

pub const PeriodicConfig = struct {
    enabled: bool = true,
    interval_seconds: u32 = 300, // 5 minutes default
    mode: u32 = 0, // 0=Sequential Round-Robin, 1=Random, 2=All
    count: u32 = 0,
    items: [10]AnnouncementItem = [_]AnnouncementItem{.{}} ** 10,
};

pub const Config = struct {
    enabled: bool = true,
    log_verbose: bool = true,
    join: JoinConfig = .{},
    periodic: PeriodicConfig = .{},

    pub fn load() Config {
        const path = resolveIniPath();
        return loadFromPath(path);
    }

    pub fn loadFromPath(path: [*:0]const u8) Config {
        var cfg = Config{};

        const sec_main = "Announcement";
        cfg.enabled = GetPrivateProfileIntA(sec_main, "Enabled", 1, path) != 0;
        cfg.log_verbose = GetPrivateProfileIntA(sec_main, "LogVerbose", 1, path) != 0;

        // 1. Load Join Announcements
        const sec_join = "JoinAnnouncements";
        cfg.join.enabled = GetPrivateProfileIntA(sec_join, "Enabled", 1, path) != 0;
        const join_count_raw = GetPrivateProfileIntA(sec_join, "Count", 0, path);
        const join_count = @min(join_count_raw, 10);
        cfg.join.count = join_count;

        var i: u32 = 0;
        while (i < join_count) : (i += 1) {
            var key_buf: [16:0]u8 = undefined;
            const msg_key = std.fmt.bufPrintZ(&key_buf, "Msg{d}", .{i + 1}) catch continue;

            var val_buf: [256]u8 = [_]u8{0} ** 256;
            const len = GetPrivateProfileStringA(sec_join, msg_key.ptr, "", &val_buf, 256, path);
            if (len > 0) {
                var item: AnnouncementItem = .{};
                // Store UTF-8 text for logging
                const log_len = @min(len, 255);
                @memcpy(item.log_text[0..log_len], val_buf[0..log_len]);
                item.log_len = log_len;

                // Ensure Packet 0x26 text is encoded in GBK (CP936) for D2 client
                item.packet_len = ensureGbkEncoding(val_buf[0..len], &item.packet_text);

                var col_key_buf: [16:0]u8 = undefined;
                const col_key = std.fmt.bufPrintZ(&col_key_buf, "Color{d}", .{i + 1}) catch continue;
                var col_val_buf: [32]u8 = [_]u8{0} ** 32;
                const col_len = GetPrivateProfileStringA(sec_join, col_key.ptr, "gold", &col_val_buf, 32, path);
                item.color = parseColor(col_val_buf[0..col_len]);

                cfg.join.items[i] = item;
            }
        }

        // 2. Load Periodic Announcements
        const sec_periodic = "PeriodicAnnouncements";
        cfg.periodic.enabled = GetPrivateProfileIntA(sec_periodic, "Enabled", 1, path) != 0;
        cfg.periodic.interval_seconds = GetPrivateProfileIntA(sec_periodic, "IntervalSeconds", 300, path);
        if (cfg.periodic.interval_seconds == 0) cfg.periodic.interval_seconds = 300;
        cfg.periodic.mode = GetPrivateProfileIntA(sec_periodic, "Mode", 0, path);
        const periodic_count_raw = GetPrivateProfileIntA(sec_periodic, "Count", 0, path);
        const periodic_count = @min(periodic_count_raw, 10);
        cfg.periodic.count = periodic_count;

        i = 0;
        while (i < periodic_count) : (i += 1) {
            var key_buf: [16:0]u8 = undefined;
            const msg_key = std.fmt.bufPrintZ(&key_buf, "Msg{d}", .{i + 1}) catch continue;

            var val_buf: [256]u8 = [_]u8{0} ** 256;
            const len = GetPrivateProfileStringA(sec_periodic, msg_key.ptr, "", &val_buf, 256, path);
            if (len > 0) {
                var item: AnnouncementItem = .{};
                // Store UTF-8 text for logging
                const log_len = @min(len, 255);
                @memcpy(item.log_text[0..log_len], val_buf[0..log_len]);
                item.log_len = log_len;

                // Ensure Packet 0x26 text is encoded in GBK (CP936) for D2 client
                item.packet_len = ensureGbkEncoding(val_buf[0..len], &item.packet_text);

                var col_key_buf: [16:0]u8 = undefined;
                const col_key = std.fmt.bufPrintZ(&col_key_buf, "Color{d}", .{i + 1}) catch continue;
                var col_val_buf: [32]u8 = [_]u8{0} ** 32;
                const col_len = GetPrivateProfileStringA(sec_periodic, col_key.ptr, "gold", &col_val_buf, 32, path);
                item.color = parseColor(col_val_buf[0..col_len]);

                cfg.periodic.items[i] = item;
            }
        }

        return cfg;
    }

    pub fn reloadIfChanged() ?Config {
        return reloadConfigIfChanged();
    }
};

pub fn reloadIfChanged() ?Config {
    return reloadConfigIfChanged();
}

fn reloadConfigIfChanged() ?Config {
    const path = resolveIniPath();
    var data: WIN32_FILE_ATTRIBUTE_DATA = undefined;
    if (GetFileAttributesExA(path, 0, &data) == .FALSE) return null;

    if (data.ftLastWriteTime.dwLowDateTime == g_last_write_low and
        data.ftLastWriteTime.dwHighDateTime == g_last_write_high)
    {
        return null;
    }

    g_last_write_low = data.ftLastWriteTime.dwLowDateTime;
    g_last_write_high = data.ftLastWriteTime.dwHighDateTime;
    return Config.loadFromPath(path);
}
