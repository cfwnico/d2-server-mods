const std = @import("std");
const win = std.os.windows;

extern "kernel32" fn GetFileAttributesA(lpFileName: [*:0]const u8) callconv(.winapi) u32;

extern "kernel32" fn CreateFileA(
    lpFileName: [*:0]const u8,
    dwDesiredAccess: u32,
    dwShareMode: u32,
    lpSecurityAttributes: ?*anyopaque,
    dwCreationDisposition: u32,
    dwFlagsAndAttributes: u32,
    hTemplateFile: ?*anyopaque,
) callconv(.winapi) std.os.windows.HANDLE;

extern "kernel32" fn ReadFile(
    hFile: std.os.windows.HANDLE,
    lpBuffer: [*]u8,
    nNumberOfBytesToRead: u32,
    lpNumberOfBytesRead: *u32,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) std.os.windows.BOOL;

extern "kernel32" fn CloseHandle(hObject: std.os.windows.HANDLE) callconv(.winapi) std.os.windows.BOOL;
extern "kernel32" fn GetFileSize(hFile: std.os.windows.HANDLE, lpFileSizeHigh: ?*u32) callconv(.winapi) u32;

pub const FILETIME = extern struct {
    dwLowDateTime: u32,
    dwHighDateTime: u32,
};

extern "kernel32" fn GetFileTime(
    hFile: std.os.windows.HANDLE,
    lpCreationTime: ?*FILETIME,
    lpLastAccessTime: ?*FILETIME,
    lpLastWriteTime: ?*FILETIME,
) callconv(.winapi) std.os.windows.BOOL;

var g_json_path: [*:0]const u8 = ".\\baal_waves.json";
var g_json_path_resolved: bool = false;

fn resolveJsonPath() [*:0]const u8 {
    if (g_json_path_resolved) return g_json_path;

    const paths = [_][*:0]const u8{
        "Z:\\mods-abyss\\baal_waves.json",
        "Z:\\mods\\baal_waves.json",
        "/mods-abyss/baal_waves.json",
        "/mods/baal_waves.json",
        ".\\mods-abyss\\baal_waves.json",
        ".\\mods\\baal_waves.json",
        ".\\bin\\baal_waves.json",
        "bin\\baal_waves.json",
        ".\\baal_waves.json",
        "baal_waves.json",
    };

    for (paths) |p| {
        const attr = GetFileAttributesA(p);
        if (attr != 0xFFFFFFFF) {
            g_json_path = p;
            break;
        }
    }

    g_json_path_resolved = true;
    return g_json_path;
}

pub const AuraConfig = struct {
    skill_id: u32 = 0,
    level: u32 = 0,
};

pub const DropConfig = struct {
    name: []const u8 = "",
    code: []const u8 = "std ",
    count: u32 = 1,
    quality: u32 = 2,
    ilvl: u32 = 99,

    pub fn getCode4(self: DropConfig) [4]u8 {
        var res: [4]u8 = "    ".*;
        const len = @min(self.code.len, 4);
        @memcpy(res[0..len], self.code[0..len]);
        return res;
    }
};

pub const MonsterConfig = struct {
    name: []const u8 = "",
    class_id: u32 = 0,
    is_boss: bool = false,
    is_super_unique: bool = false,
    super_unique_id: u32 = 0,
    count: u32 = 1,
    hp_mult: f32 = 1.0,
    dmg_mult: f32 = 1.0,
    enchants: []const u8 = &.{},
    aura: ?AuraConfig = null,
    spread: i32 = 2,
};

pub const WaveConfig = struct {
    wave_index: u32 = 1,
    name: []const u8 = "",
    drop_type: []const u8 = "unique", // "white_base", "eth_white_base", "unique"
    drop_count: u32 = 1,
    boss_kill_msg: []const u8 = "",
    monsters: []const MonsterConfig = &.{},
};

pub const GeneralConfig = struct {
    enabled: bool = true,
    hell_only: bool = true,
    fallback_multiplier: u32 = 3,
    spawn_spread: i32 = 2,
    chamber_baal_count: u32 = 1,
    chamber_baal_spread: i32 = 2,
    auto_exit_seconds: u32 = 0,
    log_verbose: bool = true,
};

pub const TicketConfig = struct {
    enabled: bool = true,
    item_code: []const u8 = "key ",
    item_name: []const u8 = "钥匙 (Skeleton Key)",
    consume: bool = true,

    pub fn getCode4(self: TicketConfig) [4]u8 {
        var res: [4]u8 = "    ".*;
        const len = @min(self.item_code.len, 4);
        @memcpy(res[0..len], self.item_code[0..len]);
        return res;
    }

    pub fn getCodeU32(self: TicketConfig) u32 {
        const b = self.getCode4();
        return std.mem.readInt(u32, &b, .little);
    }
};

pub const FinalBossConfig = struct {
    name: []const u8 = "【深渊终极决战：超级巴尔】",
    class_id: u32 = 544,
    dest_level: u32 = 131,
    count: u32 = 1,
    hp_mult: f32 = 3.0,
    dmg_mult: f32 = 1.8,
    enchants: []const u8 = &.{},
    aura: ?AuraConfig = null,
    drops: []const DropConfig = &.{},
};

pub const MessagesConfig = struct {
    raid_activated: []const u8 = "【深渊觉醒】检测到献祭信物【钥匙】！深渊远古首领已被唤醒！",
    fallback_mode: []const u8 = "【普通挑战】未检测到入场信物【钥匙】，巴尔将召唤原版仆从军团！",
    super_baal_spawn: []const u8 = "【终极决战】深渊超级巴尔降临世界之石大厅！勇士，斩杀毁灭之王吧！",
    super_baal_defeat: []const u8 = "【深渊大捷】伟大的勇士成功斩杀毁灭之王！无上神物【灵药】已现世！祝贺勇士凯旋！",
    wave5_cleared: []const u8 = "【深渊五波已肃清】巴尔狂笑着退入了世界之石大厅！勇士们，踏入红门，迎接终极决战！",
    countdown_tick: []const u8 = "【系统倒计时】深渊大殿将在 {d} 秒后强制关闭并安全保存角色！",
    countdown_expired: []const u8 = "【系统通知】深渊倒计时结束，正在保存角色并退出游戏...",
    boss_killed_white_base: []const u8 = "【深渊首领陨落】已掉落 3 件精英符文底材白色装备！",
    boss_killed_eth_white_base: []const u8 = "【深渊首领陨落】已掉落 3 件精英无形(ETH)符文底材白色装备！",
    boss_killed_unique: []const u8 = "【深渊首领陨落】已掉落 {d} 件精英级暗金装备！",
};

pub const Config = struct {
    general: GeneralConfig = .{},
    ticket: TicketConfig = .{},
    messages: MessagesConfig = .{},
    waves: []const WaveConfig = &.{},
    final_boss: FinalBossConfig = .{},

    pub fn load() Config {
        const path = resolveJsonPath();
        return loadFromPath(path);
    }

    var g_arena: ?std.heap.ArenaAllocator = null;

    pub fn loadFromPath(path: [*:0]const u8) Config {
        const handle = CreateFileA(path, 0x80000000, 1, null, 3, 0x80, null);
        if (handle == win.INVALID_HANDLE_VALUE) {
            return Config{};
        }
        defer _ = CloseHandle(handle);

        const size = GetFileSize(handle, null);
        if (size == 0 or size > 1024 * 1024) {
            return Config{};
        }

        if (g_arena) |*a| {
            a.deinit();
        }
        g_arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        const allocator = g_arena.?.allocator();

        const buf = allocator.alloc(u8, size) catch return Config{};
        var read_bytes: u32 = 0;
        const ok = ReadFile(handle, buf.ptr, size, &read_bytes, null);
        if (ok == .FALSE or read_bytes == 0) {
            return Config{};
        }

        const parsed = std.json.parseFromSlice(Config, allocator, buf[0..read_bytes], .{
            .ignore_unknown_fields = true,
        }) catch {
            return Config{};
        };

        return parsed.value;
    }
};

var g_last_write_time: u64 = 0;

pub fn reloadIfChanged() ?Config {
    const path = resolveJsonPath();
    const handle = CreateFileA(path, 0x80000000, 1 | 2, null, 3, 0x80, null);
    if (handle == win.INVALID_HANDLE_VALUE) return null;
    defer _ = CloseHandle(handle);

    var ft: FILETIME = undefined;
    if (GetFileTime(handle, null, null, &ft) == .FALSE) return null;

    const write_time: u64 = (@as(u64, ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
    if (write_time != g_last_write_time and write_time != 0) {
        g_last_write_time = write_time;
        return Config.loadFromPath(path);
    }
    return null;
}
