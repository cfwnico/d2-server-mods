const std = @import("std");
const win = std.os.windows;

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

pub const UnitAny = extern struct {
    dwType: DWORD, // 0x00 (0=player, 1=monster/npc, 4=item)
    dwTxtFileNo: DWORD, // 0x04 (class ID)
    _08: DWORD, // 0x08
    dwUnitId: DWORD, // 0x0C (GUID)
    dwMode: DWORD, // 0x10
    pUnitData: ?*anyopaque, // 0x14
    dwAct: DWORD, // 0x18
    pAct: ?*anyopaque, // 0x1C
    dwSeed: [2]DWORD, // 0x20
    _28: DWORD, // 0x28
    pPath: ?*anyopaque, // 0x2C
    _30: [5]DWORD, // 0x30
    pStats: ?*anyopaque, // 0x44
    _48: [6]DWORD, // 0x48
    pInventory: ?*anyopaque, // 0x60
    _64: [6]DWORD, // 0x64
    pTimerArgs: ?*anyopaque, // 0x7C
    _80: [0x64]u8, // 0x80 .. 0xE4
    pListNext: ?*UnitAny, // 0xE4
};

comptime {
    std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
    std.debug.assert(@offsetOf(UnitAny, "dwTxtFileNo") == 0x04);
    std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
    std.debug.assert(@offsetOf(UnitAny, "dwMode") == 0x10);
    std.debug.assert(@offsetOf(UnitAny, "pUnitData") == 0x14);
}

pub const D2GameStrc = extern struct {
    nToken: u32, // 0x00
    pHashLink1: u32, // 0x04
    _08: [0x14]u8, // 0x08 .. 0x1B
    pMemoryPool: ?*anyopaque, // 0x1C
    _20: [0x4D]u8, // 0x20 .. 0x6C
    nDifficulty: u8, // 0x6D (0=Normal, 1=Nightmare, 2=Hell)
};

comptime {
    std.debug.assert(@offsetOf(D2GameStrc, "nDifficulty") == 0x6D);
}

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

/// Memory addresses in 1.14d Game.exe (ImageBase: 0x00400000)
pub const ADDR_SPAWN_SUPER_UNIQUE: usize = 0x005A49B0;
pub const ADDR_CALL_SITE_PRESET_SPAWN: usize = 0x0054E67E;
pub const ADDR_SPAWN_PRESET_MONSTER: usize = 0x0054E490;
pub const ADDR_CALL_SITE_PRESET_MONSTER_SPAWN: usize = 0x0054E761;
pub const ADDR_GET_ROOM_LEVEL_NO: usize = 0x0061A1B0;
pub const ADDR_CMDLINE_ASSERT: usize = 0x00405755;

pub const BAALCRAB_CLASS_ID: u32 = 544;
pub const LEVEL_WORLDSTONE_CHAMBER: u32 = 132;

/// Original 5 bytes at 0x0054E67E: call 0x005A49B0 (E8 2D 63 05 00)
pub const ORIG_CALL_SITE_BYTES: [5]u8 = .{ 0xE8, 0x2D, 0x63, 0x05, 0x00 };

/// Original 5 bytes at 0x0054E761: call 0x0054E490 (E8 2A FD FF FF)
pub const ORIG_CALL_SITE_MONSTER_BYTES: [5]u8 = .{ 0xE8, 0x2A, 0xFD, 0xFF, 0xFF };

/// Patch Blizzard's 256-byte command line assert to allow long --loaddll arguments
pub fn patchCommandLineAssert() bool {
    const target: [*]u8 = @ptrFromInt(ADDR_CMDLINE_ASSERT);
    var old_protect: u32 = 0;
    if (VirtualProtect(target, 2, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    target[0] = 0xEB; // jmp rel8 instead of jl
    _ = VirtualProtect(target, 2, old_protect, &old_protect);
    return true;
}

/// Hook the call site at 0x0054E67E (inside 0x0054E600) to redirect SuperUnique spawn call to new_fn
pub fn hookCallSitePresetSpawn(new_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_CALL_SITE_PRESET_SPAWN);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;

    const caller_next_ip = ADDR_CALL_SITE_PRESET_SPAWN + 5;
    const rel32: i32 = @bitCast(@as(u32, @truncate(@intFromPtr(new_fn) -% caller_next_ip)));

    target[0] = 0xE8; // call rel32
    std.mem.writeInt(i32, target[1..5], rel32, .little);

    _ = VirtualProtect(target, 5, old_protect, &old_protect);
    return true;
}

/// Unhook the call site at 0x0054E67E by restoring original 5 bytes
pub fn unhookCallSitePresetSpawn() bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_CALL_SITE_PRESET_SPAWN);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    @memcpy(target[0..5], &ORIG_CALL_SITE_BYTES);
    _ = VirtualProtect(target, 5, old_protect, &old_protect);
    return true;
}

/// Hook the call site at 0x0054E761 (inside 0x0054E600) to redirect preset monster spawn call to new_fn
pub fn hookCallSitePresetMonsterSpawn(new_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_CALL_SITE_PRESET_MONSTER_SPAWN);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;

    const caller_next_ip = ADDR_CALL_SITE_PRESET_MONSTER_SPAWN + 5;
    const rel32: i32 = @bitCast(@as(u32, @truncate(@intFromPtr(new_fn) -% caller_next_ip)));

    target[0] = 0xE8; // call rel32
    std.mem.writeInt(i32, target[1..5], rel32, .little);

    _ = VirtualProtect(target, 5, old_protect, &old_protect);
    return true;
}

/// Unhook the call site at 0x0054E761 by restoring original 5 bytes
pub fn unhookCallSitePresetMonsterSpawn() bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_CALL_SITE_PRESET_MONSTER_SPAWN);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    @memcpy(target[0..5], &ORIG_CALL_SITE_MONSTER_BYTES);
    _ = VirtualProtect(target, 5, old_protect, &old_protect);
    return true;
}

/// Query level number for given room (calls 0x0061A1B0, __stdcall 1 param)
pub fn getRoomLevelNo(pRoom: usize) u32 {
    if (pRoom == 0) return 0;
    const raw = asm volatile (
        \\pushl %[room]
        \\movl $0x0061A1B0, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> u32),
        : [room] "r" (pRoom),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
    return raw;
}

/// Directly invoke original D2Game_SpawnSuperUnique at 0x005A49B0
/// Protocol: __fastcall (ECX=pGame, EDX=pRoom, Stack: [x, y, superUniqueId], ret 0x0C)
pub fn callOrigSpawnSuperUnique(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    superUniqueId: u32,
) ?*UnitAny {
    var args = [3]u32{
        @bitCast(x),
        @bitCast(y),
        superUniqueId,
    };
    const raw = asm volatile (
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl $0x005A49B0, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [args] "r" (&args),
          [game] "{ecx}" (pGame),
          [room] "{edx}" (pRoom),
        : .{ .eax = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

/// Directly invoke original D2Game_SpawnPresetMonster at 0x0054E490
/// Protocol: __stdcall (Stack: [dwMode, y, x, pRoom, pGame], EDI=classId, ret 0x14)
pub fn callOrigSpawnPresetMonster(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    classId: u32,
    mode: u32,
) ?*UnitAny {
    var args = [5]u32{
        mode,
        @bitCast(y),
        @bitCast(x),
        @intCast(pRoom),
        @intCast(pGame),
    };
    const raw = asm volatile (
        \\pushl (%[args])
        \\pushl 4(%[args])
        \\pushl 8(%[args])
        \\pushl 12(%[args])
        \\pushl 16(%[args])
        \\movl $0x0054E490, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [args] "r" (&args),
          [class_id] "{edi}" (classId),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}
