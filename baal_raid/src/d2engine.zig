const std = @import("std");
const win = std.os.windows;

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

pub const UnitAny = extern struct {
    dwType: DWORD, // 0x00 (0=player, 1=monster/npc, 2=object, 4=item)
    dwTxtFileNo: DWORD, // 0x04 (class ID)
    _08: DWORD, // 0x08
    dwUnitId: DWORD, // 0x0C (GUID)
    dwMode: DWORD, // 0x10
    pUnitData: ?*anyopaque, // 0x14 (PlayerData/MonsterData/ItemData)
    dwAct: DWORD, // 0x18
    pAct: ?*anyopaque, // 0x1C
    dwSeed: [2]DWORD, // 0x20
    _28: DWORD, // 0x28
    pPath: ?*anyopaque, // 0x2C (DynamicPath or StaticPath)
    _30: [5]DWORD, // 0x30
    pStats: ?*anyopaque, // 0x44
    _48: [5]DWORD, // 0x48 .. 0x58
    pStatList: ?*anyopaque, // 0x5C
    pInventory: ?*Inventory, // 0x60
    _64: [0x80]u8, // 0x64 .. 0xE3
    pListNext: ?*UnitAny, // 0xE4 (next in hash bucket)
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: ?*anyopaque, // 0x9C (Client handle)
};

pub const ItemData = extern struct {
    dwQuality: DWORD, // 0x00
    dwSeed: [2]DWORD, // 0x04
    nPlayerGUID: DWORD, // 0x0C
    nModSeed: DWORD, // 0x10
    eItemCmd: DWORD, // 0x14
    dwItemFlags: DWORD, // 0x18
    _1C: [2]DWORD, // 0x1C
    dwActionStamp: DWORD, // 0x24
    dwFileIndex: DWORD, // 0x28
    dwItemLevel: DWORD, // 0x2C
    wItemFormat: WORD, // 0x30
    wRarePrefix: WORD, // 0x32
    wRareSuffix: WORD, // 0x34
    wAutoPrefix: WORD, // 0x36
    wMagicPrefix: [3]WORD, // 0x38
    wMagicSuffix: [3]WORD, // 0x3E
    body_location: BYTE, // 0x44
    item_location: BYTE, // 0x45 (3 = Cube, 0 = Inventory)
    _46: WORD, // 0x46
    bEarLevel: BYTE, // 0x48
    bVariant: BYTE, // 0x49
    szPlayerName: [16]u8, // 0x4A
    wRuneWordIndex: WORD, // 0x5A
    pOwnerInventory: ?*Inventory, // 0x5C
    pPrevItem: ?*UnitAny, // 0x60
    pNextItem: ?*UnitAny, // 0x64
};

pub const Inventory = extern struct {
    dwSignature: DWORD, // 0x00
    pMemPool: ?*anyopaque, // 0x04
    pOwner: ?*UnitAny, // 0x08
    pFirstItem: ?*UnitAny, // 0x0C
    pLastItem: ?*UnitAny, // 0x10
    pItemCount: DWORD, // 0x14
};

pub const POINT = extern struct {
    x: i32,
    y: i32,
};

pub const Level = extern struct {
    dwLevelNo: DWORD, // 0x00
    dwPosX: DWORD, // 0x04
    dwPosY: DWORD, // 0x08
    dwSizeX: DWORD, // 0x0C
    dwSizeY: DWORD, // 0x10
};

pub const Room2 = extern struct {
    _00: [2]DWORD, // 0x00
    pRoom2Near: ?*?*Room2, // 0x08
    _0C: [5]DWORD, // 0x0C
    pType2Info: ?*anyopaque, // 0x20
    pRoom2Next: ?*Room2, // 0x24
    dwRoomFlags: DWORD, // 0x28
    dwRoomsNear: DWORD, // 0x2C
    pRoom1: ?*Room1, // 0x30
    dwPosX: DWORD, // 0x34
    dwPosY: DWORD, // 0x38
    dwSizeX: DWORD, // 0x3C
    dwSizeY: DWORD, // 0x40
    _44: DWORD, // 0x44
    dwPresetType: DWORD, // 0x48
    pRoomTiles: ?*anyopaque, // 0x4C
    _50: [2]DWORD, // 0x50
    pLevel: ?*Level, // 0x58
};

pub const Room1 = extern struct {
    pRoomsNear: ?[*]?*Room1, // 0x00
    _04: [3]DWORD, // 0x04
    pRoom2: ?*Room2, // 0x10
    _14: [13]DWORD, // 0x14
    dwXStart: DWORD, // 0x4C
    dwYStart: DWORD, // 0x50
    dwXSize: DWORD, // 0x54
    dwYSize: DWORD, // 0x58
};

pub const DynamicPath = extern struct {
    xOffset: WORD, // 0x00
    xPos: WORD, // 0x02
    yOffset: WORD, // 0x04
    yPos: WORD, // 0x06
    _08: [2]DWORD, // 0x08
    xTarget: WORD, // 0x10
    yTarget: WORD, // 0x12
    _14: [2]DWORD, // 0x14
    pRoom1: ?*Room1, // 0x1C
};

pub const ItemGenerationData = extern struct {
    pUnit: ?*UnitAny, // 0x00
    pNext: ?*ItemGenerationData, // 0x04
    pGame: ?*anyopaque, // 0x08
    nItemLevel: i32, // 0x0C
    field_0x10: DWORD, // 0x10
    nItemClassId: i32, // 0x14
    dwMode: i32, // 0x18
    nPosX: i32, // 0x1C
    nPosY: i32, // 0x20
    pDrlgRoom: ?*Room1, // 0x24
    usually_one: i16, // 0x28
    wItemFormat: WORD, // 0x2A
    somethingCustom: BOOL, // 0x2C
    eQuality: DWORD, // 0x30
    nPriceMaybe: i32, // 0x34
    durability: DWORD, // 0x38
    maxDurability: DWORD, // 0x3C
    dwFileIndex: DWORD, // 0x40
    eItemFlag: DWORD, // 0x44
    nInitSeed: i32, // 0x48
    nModSeed: i32, // 0x4C
    bGrade: u8, // 0x50
    _51: [7]u8, // 0x51
    szCustomName: [16]u8, // 0x58
    _68: [24]u8, // 0x68
    nFlags: DWORD, // 0x80
};

pub const D2GameStrc = extern struct {
    nToken: u32, // 0x00
    pHashLink1: u32, // 0x04
    _08: [0x14]u8, // 0x08 .. 0x1B
    pMemoryPool: ?*anyopaque, // 0x1C
    _20: [0x4D]u8, // 0x20 .. 0x6C
    nDifficulty: u8, // 0x6D (0=Normal, 1=Nightmare, 2=Hell)
    _6E: [2]u8, // 0x6E .. 0x6F
    wItemFormat: u16, // 0x70
    _72: [0x36]u8, // 0x72 .. 0xA7
    dwGameFrame: u32, // 0xA8 (Game frame counter, 25 fps)
};

comptime {
    std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
    std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
    std.debug.assert(@offsetOf(UnitAny, "pUnitData") == 0x14);
    std.debug.assert(@offsetOf(UnitAny, "pPath") == 0x2C);
    std.debug.assert(@offsetOf(UnitAny, "pInventory") == 0x60);
    std.debug.assert(@offsetOf(UnitAny, "pListNext") == 0xE4);
    std.debug.assert(@offsetOf(PlayerData, "szName") == 0x00);
    std.debug.assert(@offsetOf(PlayerData, "pClient") == 0x9C);
    std.debug.assert(@offsetOf(ItemData, "item_location") == 0x45);
    std.debug.assert(@offsetOf(ItemData, "pNextItem") == 0x64);
    std.debug.assert(@offsetOf(DynamicPath, "pRoom1") == 0x1C);
    std.debug.assert(@offsetOf(Room1, "pRoom2") == 0x10);
    std.debug.assert(@offsetOf(Room2, "pLevel") == 0x58);
    std.debug.assert(@offsetOf(Level, "dwLevelNo") == 0x00);
    std.debug.assert(@offsetOf(D2GameStrc, "nDifficulty") == 0x6D);
    std.debug.assert(@offsetOf(D2GameStrc, "dwGameFrame") == 0xA8);
    std.debug.assert(@sizeOf(ItemGenerationData) == 0x84);
}

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

// Memory addresses in 1.14d Game.exe (ImageBase: 0x00400000)
pub const ADDR_CMDLINE_ASSERT: usize = 0x00405755;
pub const ADDR_PACKET_TABLE_0x4F: usize = 0x006E0F90; // Cube transmute
pub const ADDR_ORIG_SCMD_0x4F: usize = 0x0054C7C0;
pub const ADDR_PACKET_TABLE_0x13: usize = 0x006E0DB0; // Interact with object/unit
pub const ADDR_ORIG_SCMD_0x13: usize = 0x0054AA90;

pub const ADDR_CALL_SITE_PRESET_SPAWN: usize = 0x0054E67E; // Baal waves (call 0x005A49B0)
pub const ADDR_CALL_SITE_PRESET_MONSTER_SPAWN: usize = 0x0054E761; // Worldstone Baal (call 0x0054E490)
pub const ADDR_SPAWN_SUPER_UNIQUE: usize = 0x005A49B0;
pub const ADDR_SPAWN_PRESET_MONSTER: usize = 0x0054E490;

pub const ADDR_GAME_TICK_CALL: usize = 0x0052FD19; // Call inside QSERVER_TickAllGames
pub const ADDR_ORIG_GAME_UPDATE_FUNC: usize = 0x0052D870;

pub const ADDR_KILLMONSTER_ENTRY: usize = 0x0057CCB0; // SERVER_KillMonster
pub const ADDR_KILLMONSTER_REJOIN: usize = 0x0057CCB6;

pub const ADDR_SPAWN_PORTAL_ENTRY: usize = 0x0056D130; // SERVER_SpawnPortal
pub const ADDR_SPAWN_PORTAL_REJOIN: usize = 0x0056D136;

pub const ADDR_SEND_PACKET_HELPER: usize = 0x0053B280;
pub const ADDR_REMOVE_PLAYER_ITEM: usize = 0x0055E000;
pub const ADDR_DISCONNECT_CLIENT: usize = 0x0052CAF0;
pub const ADDR_GET_ITEM_TEXT: usize = 0x006335F0;
pub const ADDR_GET_ITEM_CLASS_BY_CODE: usize = 0x00633680;
pub const ADDR_UNIT_LOCATION: usize = 0x00620870;
pub const ADDR_FIND_SPAWNABLE_LOCATION: usize = 0x00545340;
pub const ADDR_FIND_BEST_SPOT_ITEM: usize = 0x00555DA0;
pub const ADDR_SPAWN_ITEM_WITH_STRUCT: usize = 0x00558D90;
pub const ADDR_GET_ACT: usize = 0x006427F0;
pub const ADDR_GET_ROOM_LEVEL_NO: usize = 0x0061A1B0;

pub const ORIG_CALL_SITE_PRESET_SPAWN_BYTES: [5]u8 = .{ 0xE8, 0x2D, 0x63, 0x05, 0x00 };
pub const ORIG_CALL_SITE_PRESET_MONSTER_BYTES: [5]u8 = .{ 0xE8, 0x2A, 0xFD, 0xFF, 0xFF };
pub const ORIG_GAME_TICK_CALL_BYTES: [5]u8 = .{ 0xE8, 0x52, 0xDB, 0xFF, 0xFF };
pub const ORIG_KILLMONSTER_ENTRY_BYTES: [6]u8 = .{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x20 };
pub const ORIG_SPAWN_PORTAL_ENTRY_BYTES: [6]u8 = .{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x10 };

// SplitMix64 RNG state for deterministic random item generation
var g_rng_state: u64 = 0x9E3779B97F4A7C15;

fn rngNext() u64 {
    var x = g_rng_state;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    g_rng_state = x +% 0x9E3779B97F4A7C15;
    return g_rng_state;
}

pub fn randSeed() i32 {
    return @intCast(rngNext() & 0x7FFFFFFF);
}

pub fn patchCommandLineAssert() bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_CMDLINE_ASSERT);
    if (VirtualProtect(target, 2, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    target[0] = 0xEB; // JMP rel8
    target[1] = 0x1F;
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 2, old_protect, &dummy);
    return true;
}

pub fn hookAddress(addr: usize, new_val: usize) bool {
    var old_protect: u32 = 0;
    const target: *usize = @ptrFromInt(addr);
    if (VirtualProtect(target, @sizeOf(usize), PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    target.* = new_val;
    var dummy: u32 = 0;
    _ = VirtualProtect(target, @sizeOf(usize), old_protect, &dummy);
    return true;
}

pub fn hookCallSite(addr: usize, hook_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);
    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    const rel: i32 = @as(i32, @intCast(@as(isize, @bitCast(@intFromPtr(hook_fn))) - @as(isize, @bitCast(addr)) - 5));
    const rb: [4]u8 = @bitCast(rel);
    target[0] = 0xE8; // CALL rel32
    target[1] = rb[0];
    target[2] = rb[1];
    target[3] = rb[2];
    target[4] = rb[3];
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return true;
}

pub fn unhookCallSite(addr: usize, orig_bytes: *const [5]u8) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);
    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    @memcpy(target[0..5], orig_bytes);
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return true;
}

pub fn hookJmp6(addr: usize, hook_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);
    if (VirtualProtect(target, 6, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    const rel: i32 = @as(i32, @intCast(@as(isize, @bitCast(@intFromPtr(hook_fn))) - @as(isize, @bitCast(addr)) - 5));
    const rb: [4]u8 = @bitCast(rel);
    target[0] = 0xE9; // JMP rel32
    target[1] = rb[0];
    target[2] = rb[1];
    target[3] = rb[2];
    target[4] = rb[3];
    target[5] = 0x90; // NOP
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 6, old_protect, &dummy);
    return true;
}

pub fn unhookJmp6(addr: usize, orig_bytes: *const [6]u8) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);
    if (VirtualProtect(target, 6, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;
    @memcpy(target[0..6], orig_bytes);
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 6, old_protect, &dummy);
    return true;
}

pub fn getUnitRoom1(pUnit: *const UnitAny) ?*Room1 {
    const pPath = pUnit.pPath orelse return null;
    const dp: *const DynamicPath = @ptrCast(@alignCast(pPath));
    return dp.pRoom1;
}

pub fn getUnitLevelNo(pUnit: *const UnitAny) u32 {
    const room1 = getUnitRoom1(pUnit) orelse return 0;
    const room2 = room1.pRoom2 orelse return 0;
    const level = room2.pLevel orelse return 0;
    return level.dwLevelNo;
}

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

pub fn getAct(level_id: i32) u32 {
    const Fn = *const fn (i32) callconv(.winapi) u32;
    const ptr: Fn = @ptrFromInt(ADDR_GET_ACT);
    return ptr(level_id);
}

pub fn getUnitLocation(pUnit: *const UnitAny, out_pt: *POINT) void {
    const Fn = *const fn (*const UnitAny, *POINT) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_UNIT_LOCATION);
    ptr(pUnit, out_pt);
}

pub fn findSpawnableLocation(pRoom: *Room1, pos: *POINT, target_out: *?*Room1) void {
    // __fastcall: ECX=pRoom, EDX=pos, stack: [nScanRadius=3, eFlags=0x400, target_out, dwTag=4, nMaxIter=100]
    var args = [5]u32{
        3, // nScanRadius
        0x400, // eFlags
        @intFromPtr(target_out),
        4, // dwTag
        100, // nMaxIter
    };
    asm volatile (
        \\pushl 16(%[args])
        \\pushl 12(%[args])
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl %[room], %%ecx
        \\movl %[pos], %%edx
        \\movl $0x00545340, %%eax
        \\call *%%eax
        :
        : [args] "r" (&args),
          [room] "r" (@intFromPtr(pRoom)),
          [pos] "r" (@intFromPtr(pos)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Call native SERVER_SpawnPortal at 0x0056D130
/// ECX=pGame, EDX=pUnit, stack: [pRoom, nX, nY, eDestLevel, ppPortal, nClassId, bIgnore]
pub fn callNativeSpawnPortal(
    pGame: ?*anyopaque,
    pUnit: ?*UnitAny,
    pRoom: ?*Room1,
    nX: i32,
    nY: i32,
    eDestLevel: i32,
    ppPortal: ?*?*UnitAny,
    nClassId: i32,
    bIgnore: i32,
) void {
    var args = [7]u32{
        @intFromPtr(pRoom),
        @bitCast(nX),
        @bitCast(nY),
        @bitCast(eDestLevel),
        @intFromPtr(ppPortal),
        @bitCast(nClassId),
        @bitCast(bIgnore),
    };
    asm volatile (
        \\pushl 24(%[args])
        \\pushl 20(%[args])
        \\pushl 16(%[args])
        \\pushl 12(%[args])
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl %[game], %%ecx
        \\movl %[unit], %%edx
        \\movl $0x0056D130, %%eax
        \\call *%%eax
        :
        : [args] "r" (&args),
          [game] "r" (@intFromPtr(pGame)),
          [unit] "r" (@intFromPtr(pUnit)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

pub fn warpUnitToLevel(pGame: ?*anyopaque, pUnit: ?*UnitAny, level_id: u32, mask: u32) void {
    var args = [2]u32{
        level_id,
        mask,
    };
    asm volatile (
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl %[game], %%ecx
        \\movl %[unit], %%edx
        \\movl $0x0053AEC0, %%eax
        \\call *%%eax
        :
        : [args] "r" (&args),
          [game] "r" (@intFromPtr(pGame)),
          [unit] "r" (@intFromPtr(pUnit)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Charon style PortalTo: spawn a red portal from pUnit's room to `level_id` (same act).
pub fn spawnRaidPortal(pGame: *D2GameStrc, pUnit: *UnitAny, level_id: i32) ?*UnitAny {
    const room = getUnitRoom1(pUnit) orelse return null;
    const current_level = getUnitLevelNo(pUnit);
    if (getAct(@intCast(current_level)) != getAct(level_id)) return null;

    var pos: POINT = undefined;
    getUnitLocation(pUnit, &pos);

    var target_room: ?*Room1 = null;
    findSpawnableLocation(room, &pos, &target_room);

    var pPortal: ?*UnitAny = null;
    const red_portal_class_id: i32 = 0x3C; // 60 = Red Portal
    callNativeSpawnPortal(@ptrCast(pGame), null, target_room, pos.x, pos.y, level_id, &pPortal, red_portal_class_id, 0);
    return pPortal;
}

pub fn getItemCode(classId: u32) u32 {
    const GetItemTxtFn = *const fn (u32) callconv(.winapi) ?*anyopaque;
    const getTxt: GetItemTxtFn = @ptrFromInt(ADDR_GET_ITEM_TEXT);
    if (getTxt(classId)) |raw_txt| {
        const p: *align(1) const u32 = @ptrCast(@as([*]const u8, @ptrCast(raw_txt)) + 0x80);
        return p.*;
    }
    return 0;
}

pub fn getItemClassIdByCode(code: u32) i32 {
    const Fn = *const fn (u32) callconv(.winapi) i32;
    const ptr: Fn = @ptrFromInt(ADDR_GET_ITEM_CLASS_BY_CODE);
    return ptr(code);
}

pub fn removePlayerItem(pGame: ?*anyopaque, pPlayer: *UnitAny, pItem: *UnitAny) void {
    asm volatile (
        \\pushl %%esi
        \\pushl %%edi
        \\pushl %[g]
        \\movl %[p], %%esi
        \\movl %[i], %%edi
        \\movl $0x0055E000, %%eax
        \\call *%%eax
        \\popl %%edi
        \\popl %%esi
        :
        : [g] "r" (@intFromPtr(pGame)),
          [p] "r" (@intFromPtr(pPlayer)),
          [i] "r" (@intFromPtr(pItem)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

pub fn findBestSpotToSpawnItem(pRoom: ?*Room1, pos: *POINT, new_pos: *POINT, mask: u32, radius: u8) ?*Room1 {
    var args = [3]u32{
        @intFromPtr(new_pos),
        mask,
        radius,
    };
    const raw = asm volatile (
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl %[room], %%ecx
        \\movl %[pos], %%edx
        \\movl $0x00555DA0, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [args] "r" (&args),
          [room] "r" (@intFromPtr(pRoom)),
          [pos] "r" (@intFromPtr(pos)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

pub fn spawnItemWithStruct(pGame: ?*anyopaque, pGen: *ItemGenerationData, mode: i32) ?*UnitAny {
    const raw = asm volatile (
        \\pushl %[mode]
        \\movl %[game], %%ecx
        \\movl %[gen], %%edx
        \\movl $0x00558D90, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [game] "r" (@intFromPtr(pGame)),
          [gen] "r" (@intFromPtr(pGen)),
          [mode] "r" (mode),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

pub fn spawnRewardItem(pGame: *D2GameStrc, pVictim: *UnitAny, code: [4]u8, item_level: i32, quality: u32, txt_file_no: i32) ?*UnitAny {
    var gen = std.mem.zeroes(ItemGenerationData);
    var pos: POINT = undefined;
    var new_pos: POINT = undefined;

    getUnitLocation(pVictim, &pos);
    const room = getUnitRoom1(pVictim) orelse return null;
    gen.pDrlgRoom = findBestSpotToSpawnItem(room, &pos, &new_pos, 1, 1);
    gen.wItemFormat = pGame.wItemFormat;
    gen.nItemClassId = getItemClassIdByCode(@bitCast(code));
    gen.nPosX = new_pos.x;
    gen.nPosY = new_pos.y;
    gen.eQuality = quality;
    gen.pGame = @ptrCast(pGame);
    gen.nItemLevel = item_level;
    gen.usually_one = 1;
    gen.dwMode = 3;

    if (txt_file_no >= 0) {
        gen.somethingCustom = 1;
        gen.dwFileIndex = @bitCast(txt_file_no);
    }

    gen.nInitSeed = randSeed();
    gen.nModSeed = randSeed();

    return spawnItemWithStruct(pGame, &gen, 1);
}

pub fn disconnectClient(pGame: usize, pClient: usize, reason: u32) void {
    asm volatile (
        \\pushl %[reason]
        \\movl %[game], %%ecx
        \\movl %[client], %%edx
        \\movl $0x0052CAF0, %%eax
        \\call *%%eax
        :
        : [game] "r" (pGame),
          [client] "r" (pClient),
          [reason] "r" (reason),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

pub fn sendPacketToClient(pClient: usize, data: []const u8) void {
    if (pClient <= 0x10000) return;
    var args = [3]u32{
        @intCast(data.len),
        @intFromPtr(data.ptr),
        ADDR_SEND_PACKET_HELPER,
    };
    asm volatile (
        \\pushal
        \\pushl (%[args])
        \\pushl 4(%[args])
        \\movl %[client], %%edi
        \\call *8(%[args])
        \\popal
        :
        : [args] "r" (&args),
          [client] "r" (pClient),
        : .{ .eax = true, .ecx = true, .edx = true, .edi = true, .memory = true }
    );
}

pub fn sendExitGamePacket(pClient: usize) void {
    const exit_pkt = [1]u8{0x69};
    sendPacketToClient(pClient, &exit_pkt);
}

pub fn sendServerMessage(pPlayer: *const UnitAny, msg: []const u8, color: u8) void {
    const pData = pPlayer.pUnitData orelse return;
    const pPlayerData: *const PlayerData = @ptrCast(@alignCast(pData));
    const pClient = pPlayerData.pClient orelse return;
    const client_addr = @intFromPtr(pClient);
    if (client_addr <= 0x10000) return;

    var buf: [256]u8 = undefined;
    @memset(buf[0..256], 0);

    buf[0] = 0x26; // Packet 0x26
    buf[1] = 0x04; // Chat type 4: System Announcement
    buf[2] = 0x00;
    buf[3] = 0x00;
    buf[8] = color;
    buf[9] = 0x00;
    buf[10] = 0x00;

    const max_len = @min(msg.len, 200);
    @memcpy(buf[11 .. 11 + max_len], msg[0..max_len]);
    buf[11 + max_len] = 0x00;

    const total_len: usize = 12 + max_len;
    sendPacketToClient(client_addr, buf[0..total_len]);
}

pub fn broadcastGameMessage(pGame: *D2GameStrc, msg: []const u8, color: u8) void {
    const game_addr = @intFromPtr(pGame);
    if (game_addr == 0) return;

    var sent_clients: [16]usize = [_]usize{0} ** 16;
    var client_count: usize = 0;

    var bucket: usize = 0;
    while (bucket < 128) : (bucket += 1) {
        const bucket_ptr: *const ?*UnitAny = @ptrFromInt(game_addr + 0x1120 + bucket * @sizeOf(usize));
        var pUnit: ?*UnitAny = bucket_ptr.*;
        while (pUnit) |unit| {
            if (unit.dwType == 0) { // Player unit
                if (unit.pUnitData) |data| {
                    const pPlayerData: *const PlayerData = @ptrCast(@alignCast(data));
                    if (pPlayerData.pClient) |client| {
                        const client_addr = @intFromPtr(client);
                        if (client_addr > 0x10000) {
                            var already_sent = false;
                            for (sent_clients[0..client_count]) |c| {
                                if (c == client_addr) {
                                    already_sent = true;
                                    break;
                                }
                            }
                            if (!already_sent and client_count < 16) {
                                sent_clients[client_count] = client_addr;
                                client_count += 1;
                                sendServerMessage(unit, msg, color);
                            }
                        }
                    }
                }
            }
            const next_unit_ptr: *const ?*UnitAny = @ptrFromInt(@intFromPtr(unit) + 0xE4);
            pUnit = next_unit_ptr.*;
        }
    }
}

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
