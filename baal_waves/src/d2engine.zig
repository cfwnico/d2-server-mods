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
    _00: [4]DWORD, // 0x00
    pRoom2First: ?*Room2, // 0x10
    _14: [2]DWORD, // 0x14
    dwPosX: DWORD, // 0x1C
    dwPosY: DWORD, // 0x20
    dwSizeX: DWORD, // 0x24
    dwSizeY: DWORD, // 0x28
    _2C: [96]DWORD, // 0x2C
    pNextLevel: ?*Level, // 0x1AC
    _1B0: DWORD, // 0x1B0
    pMisc: ?*anyopaque, // 0x1B4
    _1B8: [6]DWORD, // 0x1B8
    dwLevelNo: DWORD, // 0x1D0
    _1D4: [3]DWORD, // 0x1D4
    room_center_x: [9]DWORD, // 0x1E0
    room_center_y: [9]DWORD, // 0x204
    dwRoomEntries: DWORD, // 0x228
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
    bExpansion: u32, // 0x70 (1=Expansion / LOD, 0=Classic)
    _74: [0x34]u8, // 0x74 .. 0xA7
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
    std.debug.assert(@offsetOf(Level, "dwLevelNo") == 0x1D0);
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

extern "kernel32" fn QueryPerformanceCounter(lpPerformanceCount: *i64) callconv(.winapi) win.BOOL;
extern "kernel32" fn GetTickCount() callconv(.winapi) win.DWORD;
extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) win.DWORD;
extern "kernel32" fn GetCurrentThreadId() callconv(.winapi) win.DWORD;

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
    lpDefaultChar: ?[*]const u8,
    lpUsedDefaultChar: ?*win.BOOL,
) callconv(.winapi) i32;

pub fn ensureGbkEncoding(src: []const u8, dst: []u8) usize {
    var has_high_bytes = false;
    for (src) |b| {
        if (b >= 0x80) {
            has_high_bytes = true;
            break;
        }
    }
    if (!has_high_bytes) {
        const n = @min(src.len, dst.len);
        @memcpy(dst[0..n], src[0..n]);
        return n;
    }

    var wbuf: [256]u16 = undefined;
    const wlen = MultiByteToWideChar(65001, 0x08, src.ptr, @intCast(src.len), &wbuf, 256);
    if (wlen > 0) {
        const gbk_len = WideCharToMultiByte(936, 0, &wbuf, wlen, dst.ptr, @intCast(dst.len), null, null);
        if (gbk_len > 0) {
            return @intCast(gbk_len);
        }
    }

    const n = @min(src.len, dst.len);
    @memcpy(dst[0..n], src[0..n]);
    return n;
}

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

// Memory addresses in 1.14d Game.exe (ImageBase: 0x00400000)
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
pub export var prev_game_tick_call: usize = ADDR_ORIG_GAME_UPDATE_FUNC;

pub const CallSiteHookState = struct {
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    installed: bool = false,
};

pub var game_tick_hook_state: CallSiteHookState = .{};

pub const ADDR_KILLMONSTER_ENTRY: usize = 0x0057CCB0; // SERVER_KillMonster
pub const ADDR_KILLMONSTER_REJOIN: usize = 0x0057CCB6;
pub export var prev_killmonster_entry: usize = 0;

pub const ADDR_SPAWN_MONSTER_ENTRY: usize = 0x005B23C0; // D2GAME_SpawnMonster
pub const ADDR_SPAWN_MONSTER_REJOIN: usize = 0x005B23C6;
pub export var prev_spawnmonster_entry: usize = 0;

pub const ADDR_DIABLO_AI_CALL: usize = 0x005E924A; // Diablo AI tick in Game.exe
pub const ADDR_ORIG_BOSS_AI: usize = 0x005E8810; // Standard Boss AI in Game.exe
pub export var prev_diablo_ai_call: usize = 0;

pub const ADDR_MEPHISTO_AI_CALL: usize = 0x005FD200; // Mephisto minion spawner in Game.exe
pub export var prev_mephisto_ai_call: usize = 0;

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

pub const LEVEL_HARROGATH: u32 = 109;
pub const LEVEL_THRONE_OF_DESTRUCTION: u32 = 131;
pub const LEVEL_WORLDSTONE_CHAMBER: u32 = 132;
pub const BAALCRAB_CLASS_ID: u32 = 544;

pub const ORIG_CALL_SITE_PRESET_SPAWN_BYTES: [5]u8 = .{ 0xE8, 0x2D, 0x63, 0x05, 0x00 };
pub const ORIG_CALL_SITE_PRESET_MONSTER_BYTES: [5]u8 = .{ 0xE8, 0x2A, 0xFD, 0xFF, 0xFF };
pub const ORIG_GAME_TICK_CALL_BYTES: [5]u8 = .{ 0xE8, 0x52, 0xDB, 0xFF, 0xFF };
pub const ORIG_KILLMONSTER_ENTRY_BYTES: [6]u8 = .{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x20 };
pub const ORIG_SPAWN_MONSTER_ENTRY_BYTES: [6]u8 = .{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x28 };
pub const ORIG_SPAWN_PORTAL_ENTRY_BYTES: [6]u8 = .{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x10 };
pub const ORIG_DIABLO_AI_CALL_BYTES: [5]u8 = .{ 0xE8, 0xC1, 0xF5, 0xFF, 0xFF };
pub const ORIG_MEPHISTO_AI_CALL_BYTES: [5]u8 = .{ 0xC2, 0x04, 0x00, 0xCC, 0xCC };

// Hardware & OS entropy-backed SplitMix64 RNG for true non-deterministic item generation
var g_rng_state: u64 = 0;

pub fn getCycleEntropy() u64 {
    var lo: u32 = 0;
    var hi: u32 = 0;
    asm volatile (
        \\rdtsc
        : [lo] "={eax}" (lo),
          [hi] "={edx}" (hi),
    );
    return (@as(u64, hi) << 32) | @as(u64, lo);
}

pub fn initRng() void {
    var qpc: i64 = 0;
    _ = QueryPerformanceCounter(&qpc);
    const tick = GetTickCount();
    const pid = GetCurrentProcessId();
    const tid = GetCurrentThreadId();
    const cycle = getCycleEntropy();

    var seed: u64 = cycle ^ @as(u64, @bitCast(qpc)) ^ (@as(u64, tick) << 32) ^ @as(u64, tick) ^ ((@as(u64, pid) << 32) | @as(u64, tid));

    // Warm up state with multiple rounds of SplitMix64
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        seed +%= 0x9E3779B97F4A7C15;
        var z = seed;
        z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
        z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
        seed = z ^ (z >> 31);
    }
    if (seed == 0) seed = 0x9E3779B97F4A7C15 ^ cycle;
    g_rng_state = seed;
}

pub fn rngNext() u64 {
    if (g_rng_state == 0) {
        initRng();
    }
    // Mix dynamic CPU cycle entropy on every call to eliminate any repeating patterns
    const cycle = getCycleEntropy();
    g_rng_state +%= 0x9E3779B97F4A7C15 ^ cycle;

    var z = g_rng_state;
    z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
    z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
    return z ^ (z >> 31);
}

pub fn randSeed() i32 {
    return @intCast(rngNext() & 0x7FFFFFFF);
}

pub fn getRandomIndex(max: usize) usize {
    if (max <= 1) return 0;
    return @as(usize, @intCast(rngNext() % max));
}

pub fn getRandomIndexExcluded(max: usize, exclude_indices: []const usize) usize {
    if (max <= 1 or exclude_indices.len >= max) return 0;
    var attempts: usize = 0;
    while (attempts < 64) : (attempts += 1) {
        const idx = getRandomIndex(max);
        var excluded = false;
        for (exclude_indices) |ex| {
            if (ex == idx) {
                excluded = true;
                break;
            }
        }
        if (!excluded) return idx;
    }
    return getRandomIndex(max);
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

/// Encode a 5-byte x86 `CALL rel32` (0xE8) or `JMP rel32` (0xE9) instruction
/// using wrapping unsigned arithmetic so high DLL base addresses (>= 0x80000000
/// under Wine/LAA) never overflow under `ReleaseSafe`.
pub fn encodeRel32Instr(opcode: u8, site: u32, target: u32) [5]u8 {
    const rel: u32 = target -% site -% 5;
    var out: [5]u8 = undefined;
    out[0] = opcode;
    std.mem.writeInt(u32, out[1..5], rel, .little);
    return out;
}

/// Decode the target virtual address of a 5-byte x86 `CALL rel32` (0xE8) or
/// `JMP rel32` (0xE9) instruction.
pub fn decodeRel32Target(site: u32, instr: *const [5]u8) ?u32 {
    if (instr[0] != 0xE8 and instr[0] != 0xE9) return null;
    const rel = std.mem.readInt(u32, instr[1..5], .little);
    return site +% 5 +% rel;
}

/// Pure call-site chaining logic operating on a 5-byte instruction buffer (host-testable).
pub fn applyChainedCallPatch(
    call_site: u32,
    hook_addr: u32,
    site_bytes: *[5]u8,
    prev_target_out: *usize,
    state: *CallSiteHookState,
) bool {
    if (site_bytes[0] != 0xE8) return false;
    const prev = decodeRel32Target(call_site, site_bytes) orelse return false;
    if (prev == hook_addr) {
        return true;
    }

    const patched = encodeRel32Instr(0xE8, call_site, hook_addr);
    state.orig_bytes = site_bytes.*;
    state.patched_bytes = patched;
    state.installed = true;
    prev_target_out.* = @as(usize, prev);
    site_bytes.* = patched;
    return true;
}

/// Pure call-site unhook logic: restores captured previous bytes only if our exact
/// patched bytes are still present (avoids clobbering hooks chained after us).
pub fn revertChainedCallPatch(site_bytes: *[5]u8, state: *CallSiteHookState) bool {
    if (!state.installed) return true;
    const still_ours = std.mem.eql(u8, site_bytes, &state.patched_bytes);
    if (still_ours) {
        site_bytes.* = state.orig_bytes;
    }
    state.installed = false;
    return still_ours;
}

pub fn hookGameTickChained(hook_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: *[5]u8 = @ptrFromInt(ADDR_GAME_TICK_CALL);
    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;

    const ok = applyChainedCallPatch(
        @truncate(ADDR_GAME_TICK_CALL),
        @truncate(@intFromPtr(hook_fn)),
        target,
        &prev_game_tick_call,
        &game_tick_hook_state,
    );

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return ok;
}

pub fn unhookGameTickChained() bool {
    if (!game_tick_hook_state.installed) return true;
    var old_protect: u32 = 0;
    const target: *[5]u8 = @ptrFromInt(ADDR_GAME_TICK_CALL);
    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;

    const restored = revertChainedCallPatch(target, &game_tick_hook_state);

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return restored;
}

pub fn hookCallSite(addr: usize, hook_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: *[5]u8 = @ptrFromInt(addr);
    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;

    if (addr == ADDR_DIABLO_AI_CALL) {
        if (decodeRel32Target(@truncate(addr), target)) |prev| {
            prev_diablo_ai_call = @as(usize, prev);
        } else {
            prev_diablo_ai_call = ADDR_ORIG_BOSS_AI;
        }
    }

    target.* = encodeRel32Instr(0xE8, @truncate(addr), @truncate(@intFromPtr(hook_fn)));
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return true;
}

pub fn hookJmp5(addr: usize, hook_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: *[5]u8 = @ptrFromInt(addr);
    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) return false;

    if (addr == ADDR_MEPHISTO_AI_CALL) {
        if (decodeRel32Target(@truncate(addr), target)) |prev| {
            prev_mephisto_ai_call = @as(usize, prev);
        } else {
            prev_mephisto_ai_call = 0;
        }
    }

    target.* = encodeRel32Instr(0xE9, @truncate(addr), @truncate(@intFromPtr(hook_fn)));
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return true;
}

pub fn unhookJmp5(addr: usize, orig_bytes: *const [5]u8) bool {
    return unhookCallSite(addr, orig_bytes);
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

    if (addr == ADDR_KILLMONSTER_ENTRY) {
        if (target[0] == 0xE9) {
            prev_killmonster_entry = @as(usize, decodeRel32Target(@truncate(addr), target[0..5]).?);
        } else {
            prev_killmonster_entry = 0;
        }
    } else if (addr == ADDR_SPAWN_MONSTER_ENTRY) {
        if (target[0] == 0xE9) {
            prev_spawnmonster_entry = @as(usize, decodeRel32Target(@truncate(addr), target[0..5]).?);
        } else {
            prev_spawnmonster_entry = 0;
        }
    }

    const jmp = encodeRel32Instr(0xE9, @truncate(addr), @truncate(@intFromPtr(hook_fn)));
    @memcpy(target[0..5], &jmp);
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

test "encodeRel32Instr matches 1.14d vanilla call sites and handles high Wine/LAA bases" {
    try std.testing.expectEqualSlices(
        u8,
        &ORIG_GAME_TICK_CALL_BYTES,
        &encodeRel32Instr(0xE8, @truncate(ADDR_GAME_TICK_CALL), @truncate(ADDR_ORIG_GAME_UPDATE_FUNC)),
    );
    try std.testing.expectEqualSlices(
        u8,
        &ORIG_CALL_SITE_PRESET_SPAWN_BYTES,
        &encodeRel32Instr(0xE8, @truncate(ADDR_CALL_SITE_PRESET_SPAWN), @truncate(ADDR_SPAWN_SUPER_UNIQUE)),
    );

    const high_targets = [_]u32{ 0x80000000, 0x80004321, 0xE1234567, 0xFFFFF000 };
    for (high_targets) |target| {
        const call_ins = encodeRel32Instr(0xE8, @truncate(ADDR_GAME_TICK_CALL), target);
        try std.testing.expectEqual(@as(?u32, target), decodeRel32Target(@truncate(ADDR_GAME_TICK_CALL), &call_ins));
        const jmp_ins = encodeRel32Instr(0xE9, @truncate(ADDR_KILLMONSTER_ENTRY), target);
        try std.testing.expectEqual(@as(?u32, target), decodeRel32Target(@truncate(ADDR_KILLMONSTER_ENTRY), &jmp_ins));
    }
}

test "applyChainedCallPatch chains baal_waves with announcement at 0x0052FD19 in both load orders" {
    const site: u32 = @truncate(ADDR_GAME_TICK_CALL);
    const vanilla: u32 = @truncate(ADDR_ORIG_GAME_UPDATE_FUNC);
    const ann_hook: u32 = 0x80101010;
    const baal_hook: u32 = 0x80202020;

    // Order 1: announcement first, baal_waves second
    var mem1 = ORIG_GAME_TICK_CALL_BYTES;
    var prev_ann: usize = vanilla;
    var st_ann: CallSiteHookState = .{};
    var prev_baal: usize = vanilla;
    var st_baal: CallSiteHookState = .{};

    try std.testing.expect(applyChainedCallPatch(site, ann_hook, &mem1, &prev_ann, &st_ann));
    try std.testing.expectEqual(@as(usize, vanilla), prev_ann);
    try std.testing.expect(applyChainedCallPatch(site, baal_hook, &mem1, &prev_baal, &st_baal));
    try std.testing.expectEqual(@as(usize, ann_hook), prev_baal);
    try std.testing.expectEqual(@as(?u32, baal_hook), decodeRel32Target(site, &mem1));

    // Unwind LIFO: baal_waves restores announcement, then announcement restores vanilla
    try std.testing.expect(revertChainedCallPatch(&mem1, &st_baal));
    try std.testing.expectEqual(@as(?u32, ann_hook), decodeRel32Target(site, &mem1));
    try std.testing.expect(revertChainedCallPatch(&mem1, &st_ann));
    try std.testing.expectEqualSlices(u8, &ORIG_GAME_TICK_CALL_BYTES, &mem1);

    // Order 2: baal_waves first, announcement second; baal_waves detaching early must not clobber announcement
    var mem2 = ORIG_GAME_TICK_CALL_BYTES;
    prev_baal = vanilla;
    st_baal = .{};
    prev_ann = vanilla;
    st_ann = .{};
    try std.testing.expect(applyChainedCallPatch(site, baal_hook, &mem2, &prev_baal, &st_baal));
    try std.testing.expect(applyChainedCallPatch(site, ann_hook, &mem2, &prev_ann, &st_ann));
    try std.testing.expectEqual(@as(usize, baal_hook), prev_ann);
    try std.testing.expect(!revertChainedCallPatch(&mem2, &st_baal));
    try std.testing.expectEqual(@as(?u32, ann_hook), decodeRel32Target(site, &mem2));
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

pub fn playCubeSound(pPlayer: ?*UnitAny) void {
    if (pPlayer == null) return;
    asm volatile (
        \\pushl %[p]
        \\movl %[p], %%ecx
        \\movl $4, %%edx
        \\movl $0x00553380, %%eax
        \\call *%%eax
        :
        : [p] "r" (@intFromPtr(pPlayer)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

pub fn warpToLevelDirect(pGame: *D2GameStrc, pPlayer: *UnitAny, level_id: u32) bool {
    const pGameAddr = @intFromPtr(pGame);
    if (pGameAddr <= 0x10000 or @intFromPtr(pPlayer) <= 0x10000) return false;

    // 1. Act 5 ActMisc array is at pGame + 0xBC. Act 5 is index 4 -> 0xBC + 4*4 = 0xCC
    const pActMiscPtr: *const usize = @ptrFromInt(pGameAddr + 0xCC);
    const pActMisc = pActMiscPtr.*;
    if (pActMisc <= 0x10000) return false;

    // 2. pDrlg is at pActMisc + 0x48
    const pDrlgPtr: *const usize = @ptrFromInt(pActMisc + 0x48);
    const pDrlg = pDrlgPtr.*;
    if (pDrlg <= 0x10000) return false;

    // 3. Get or allocate Level via 0x00642BB0(pDrlg, level_id)
    var pLevelAddr: usize = 0;
    asm volatile (
        \\pushl %[lvl]
        \\pushl %[drlg]
        \\movl $0x00642BB0, %%eax
        \\call *%%eax
        \\movl %%eax, %[out]
        : [out] "=r" (pLevelAddr),
        : [drlg] "r" (pDrlg),
          [lvl] "r" (level_id),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
    if (pLevelAddr <= 0x10000) return false;

    // 4. Initialize rooms if not yet initialized: Level.pRoom2First is at offset 0x10
    const pRoom2FirstPtr: *const usize = @ptrFromInt(pLevelAddr + 0x10);
    if (pRoom2FirstPtr.* == 0) {
        asm volatile (
            \\pushl %[lvl]
            \\movl $0x006424A0, %%eax
            \\call *%%eax
            :
            : [lvl] "r" (pLevelAddr),
            : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
        );
    }
    if (pRoom2FirstPtr.* <= 0x10000) return false;

    // 5. Find entrance room and spawn coordinates via 0x0066AD80
    // eax = pLevel, stack: &outX, &outY (ret 8)
    var outX: i32 = 0;
    var outY: i32 = 0;
    var pRoom2Addr: usize = 0;
    const coords = [2]*i32{ &outX, &outY };
    asm volatile (
        \\pushl 4(%[c])
        \\pushl (%[c])
        \\movl %[lvl], %%eax
        \\movl $0x0066AD80, %%edx
        \\call *%%edx
        \\movl %%eax, %[outR2]
        : [outR2] "=r" (pRoom2Addr),
        : [lvl] "r" (pLevelAddr),
          [c] "r" (&coords),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );

    // Fallback if no preset entrance found: use pRoom2First
    if (pRoom2Addr <= 0x10000) {
        pRoom2Addr = pRoom2FirstPtr.*;
        if (pRoom2Addr <= 0x10000) return false;

        // Activate room via 0x0061B730 (ecx = pRoom2)
        asm volatile (
            \\movl %[r2], %%ecx
            \\movl $0x0061B730, %%eax
            \\call *%%eax
            :
            : [r2] "r" (pRoom2Addr),
            : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
        );

        const pR2: *const Room2 = @ptrFromInt(pRoom2Addr);
        outX = @as(i32, @intCast(pR2.dwPosX)) * 5 + @divTrunc(@as(i32, @intCast(pR2.dwSizeX * 5)), 2);
        outY = @as(i32, @intCast(pR2.dwPosY)) * 5 + @divTrunc(@as(i32, @intCast(pR2.dwSizeY * 5)), 2);
    }

    // pRoom1 is at offset 0x30 of Room2
    const pRoom1Ptr: *const usize = @ptrFromInt(pRoom2Addr + 0x30);
    const pRoom1 = pRoom1Ptr.*;
    if (pRoom1 <= 0x10000) return false;

    // 6. Warp player using 0x00554EA0 (SUNIT_WarpTo)
    // SUNIT_WarpTo(pGame, pPlayer, pRoom1, outX, outY, bDirectCoords=1, bUnknown2=0)
    // ecx = pGame, edx = pPlayer, args pushed right to left:
    // push 0, push 1, push outY, push outX, push pRoom1
    // ret 0x14
    const warp_args = [5]usize{
        pRoom1,
        @as(usize, @bitCast(@as(isize, outX))),
        @as(usize, @bitCast(@as(isize, outY))),
        1,
        0,
    };
    var warpResult: i32 = 0;
    asm volatile (
        \\pushl 16(%[args])
        \\pushl 12(%[args])
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl %[player], %%edx
        \\movl %[game], %%ecx
        \\movl $0x00554EA0, %%eax
        \\call *%%eax
        \\movl %%eax, %[res]
        : [res] "=r" (warpResult),
        : [game] "r" (pGameAddr),
          [player] "r" (@intFromPtr(pPlayer)),
          [args] "r" (&warp_args),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );

    return (warpResult != 0);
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
        \\pushl %[g]
        \\movl $0x0055E000, %%eax
        \\call *%%eax
        :
        : [g] "r" (@intFromPtr(pGame)),
          [p] "{esi}" (@intFromPtr(pPlayer)),
          [i] "{edi}" (@intFromPtr(pItem)),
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

pub fn spawnRewardItemEx(pGame: *D2GameStrc, pVictim: *UnitAny, code: [4]u8, item_level: i32, quality: u32, txt_file_no: i32, is_ethereal: bool) ?*UnitAny {
    var gen = std.mem.zeroes(ItemGenerationData);
    var pos: POINT = undefined;
    var new_pos: POINT = undefined;

    getUnitLocation(pVictim, &pos);
    const room = getUnitRoom1(pVictim) orelse return null;
    const best_room = findBestSpotToSpawnItem(room, &pos, &new_pos, 1, 1);
    if (best_room) |br| {
        gen.pDrlgRoom = br;
        gen.nPosX = new_pos.x;
        gen.nPosY = new_pos.y;
    } else {
        gen.pDrlgRoom = room;
        gen.nPosX = pos.x;
        gen.nPosY = pos.y;
    }
    gen.wItemFormat = 100; // 0x64: LOD Expansion item format constant (required for native ethereal & sockets)
    gen.nItemClassId = getItemClassIdByCode(@bitCast(code));
    gen.eQuality = quality;
    gen.pGame = @ptrCast(pGame);
    gen.nItemLevel = item_level;
    gen.usually_one = 1;
    gen.dwMode = 3;

    if (txt_file_no >= 0) {
        gen.somethingCustom = 1;
        gen.dwFileIndex = @bitCast(txt_file_no);
    }

    if (is_ethereal) {
        gen.eItemFlag |= 0x00400000; // ITEMFLAG_ETHEREAL
    }

    gen.nInitSeed = randSeed();
    gen.nModSeed = randSeed();

    const pItem = spawnItemWithStruct(pGame, &gen, 1);
    if (pItem) |it| {
        if (it.pUnitData != null) {
            const idata: *ItemData = @ptrCast(@alignCast(it.pUnitData.?));
            if (txt_file_no >= 0) {
                idata.dwFileIndex = @intCast(txt_file_no);
            }
            if (is_ethereal) {
                idata.dwItemFlags |= 0x00400000;
            }
        }
    }
    return pItem;
}

pub fn spawnRewardItem(pGame: *D2GameStrc, pVictim: *UnitAny, code: [4]u8, item_level: i32, quality: u32, txt_file_no: i32) ?*UnitAny {
    return spawnRewardItemEx(pGame, pVictim, code, item_level, quality, txt_file_no, false);
}

pub const SpawnedDropInfo = struct {
    pItem: ?*UnitAny = null,
    code: [4]u8 = "    ".*,
    name: []const u8 = "Unknown",
    category: []const u8 = "Item",
    is_ethereal: bool = false,
    quality: u32 = 0,
    sockets: u32 = 0,
    ilvl: u32 = 0,
    guid: u32 = 0,
    pos_x: i32 = 0,
    pos_y: i32 = 0,
    picked_index: usize = 0,
};

pub const ADDR_UNIQUEITEMS_TABLE: usize = 0x0096C854;
pub const ADDR_UNIQUEITEMS_COUNT: usize = 0x0096C858;
pub const ROW_SIZE_UNIQUEITEMS: usize = 332;
pub const OFFSET_UNIQUEITEMS_CODE: usize = 40; // 0x28 dwBaseItemCode
pub const OFFSET_UNIQUEITEMS_FLAGS: usize = 44; // 0x2C dwUniqueItemFlags
pub const UNIQUEITEMS_FLAG_ENABLED: u32 = 0x01; // bit 0: enabled

pub const CODE_SMALL_CHARM: u32 = 0x20316D63; // "cm1 " (Annihilus)
pub const CODE_LARGE_CHARM: u32 = 0x20326D63; // "cm2 " (Hellfire Torch)
pub const CODE_GRAND_CHARM: u32 = 0x20336D63; // "cm3 " (Gheed's Fortune)

var g_charm_flags_ptrs: [3]?*align(1) u32 = .{ null, null, null };
var g_charm_ptrs_init: bool = false;

pub fn initProhibitedCharmPointers() bool {
    if (g_charm_ptrs_init) return true;

    const pTablePtr: *const usize = @ptrFromInt(ADDR_UNIQUEITEMS_TABLE);
    const pCountPtr: *const i32 = @ptrFromInt(ADDR_UNIQUEITEMS_COUNT);

    const table_base = pTablePtr.*;
    const count = pCountPtr.*;

    if (table_base == 0 or count <= 0) return false;

    const total_bytes = @as(usize, @intCast(count)) * ROW_SIZE_UNIQUEITEMS;
    var old_protect: u32 = 0;
    if (VirtualProtect(@ptrFromInt(table_base), total_bytes, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const base_ptr: [*]u8 = @ptrFromInt(table_base);
    var found_count: usize = 0;
    var i: usize = 0;
    while (i < @as(usize, @intCast(count))) : (i += 1) {
        const row_offset = i * ROW_SIZE_UNIQUEITEMS;
        const code_ptr: *align(1) const u32 = @ptrCast(&base_ptr[row_offset + OFFSET_UNIQUEITEMS_CODE]);
        const flags_ptr: *align(1) u32 = @ptrCast(&base_ptr[row_offset + OFFSET_UNIQUEITEMS_FLAGS]);

        if (code_ptr.* == CODE_SMALL_CHARM) {
            g_charm_flags_ptrs[0] = flags_ptr; // Annihilus (cm1)
            found_count += 1;
        } else if (code_ptr.* == CODE_LARGE_CHARM) {
            g_charm_flags_ptrs[1] = flags_ptr; // Hellfire Torch (cm2)
            found_count += 1;
        } else if (code_ptr.* == CODE_GRAND_CHARM) {
            g_charm_flags_ptrs[2] = flags_ptr; // Gheed's Fortune (cm3)
            found_count += 1;
        }
    }

    if (found_count >= 3) {
        g_charm_ptrs_init = true;
        return true;
    }
    return false;
}

pub fn setUniqueCharmsEnabled(enabled: bool) void {
    if (!g_charm_ptrs_init) {
        _ = initProhibitedCharmPointers();
    }
    for (g_charm_flags_ptrs) |opt_ptr| {
        if (opt_ptr) |ptr| {
            if (enabled) {
                ptr.* |= UNIQUEITEMS_FLAG_ENABLED;
            } else {
                ptr.* &= ~UNIQUEITEMS_FLAG_ENABLED;
            }
        }
    }
}

pub const ADDR_ITEMS_REMOVE_AND_FREE: usize = 0x00557FD0;

/// Remove and free an item unit: (pGame [ECX], pItem [EDX])
pub fn removeItemAndFree(pGame: ?*anyopaque, pItem: *UnitAny) void {
    const fn_addr: u32 = ADDR_ITEMS_REMOVE_AND_FREE;
    asm volatile (
        \\movl %[g], %%ecx
        \\movl %[i], %%edx
        \\call *%[func]
        :
        : [g] "r" (@intFromPtr(pGame)),
          [i] "r" (@intFromPtr(pItem)),
          [func] "r" (fn_addr),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

pub const OFFSET_GAME_ITEM_TABLE: usize = 0x1720;
pub const NUM_ITEM_HASH_BUCKETS: usize = 128;

pub const FILE_INDEX_GHEED: u32 = 359;
pub const FILE_INDEX_ANNIHILUS: u32 = 381;
pub const FILE_INDEX_TORCH: u32 = 400;

pub var g_class_cm1: i32 = -1;
pub var g_class_cm2: i32 = -1;
pub var g_class_cm3: i32 = -1;

pub fn initCharmClassIds() void {
    if (g_class_cm1 < 0) g_class_cm1 = getItemClassIdByCode(CODE_SMALL_CHARM);
    if (g_class_cm2 < 0) g_class_cm2 = getItemClassIdByCode(CODE_LARGE_CHARM);
    if (g_class_cm3 < 0) g_class_cm3 = getItemClassIdByCode(CODE_GRAND_CHARM);
}

pub fn getMaxItemGuid(pGame: *const D2GameStrc) u32 {
    const game_addr = @intFromPtr(pGame);
    if (game_addr <= 0x10000) return 0;
    const table_ptr: [*]const ?*UnitAny = @ptrFromInt(game_addr + OFFSET_GAME_ITEM_TABLE);
    var max_guid: u32 = 0;
    var bucket: usize = 0;
    while (bucket < NUM_ITEM_HASH_BUCKETS) : (bucket += 1) {
        var curr = table_ptr[bucket];
        while (curr) |item| {
            if (item.dwUnitId > max_guid) {
                max_guid = item.dwUnitId;
            }
            curr = item.pListNext;
        }
    }
    return max_guid;
}

pub fn spawnRewardItemWithInfo(
    pGame: *D2GameStrc,
    pVictim: *UnitAny,
    name: []const u8,
    category: []const u8,
    code: [4]u8,
    item_level: i32,
    quality: u32,
    txt_file_no: i32,
    is_ethereal: bool,
    picked_index: usize,
) SpawnedDropInfo {
    const pItem = spawnRewardItemEx(pGame, pVictim, code, item_level, quality, txt_file_no, is_ethereal);
    var sockets: u32 = 0;
    var actual_q: u32 = quality;
    var actual_ilvl: u32 = if (item_level > 0) @intCast(item_level) else 0;
    var guid: u32 = 0;
    var actual_eth = is_ethereal;
    var px: i32 = 0;
    var py: i32 = 0;

    if (pItem) |it| {
        guid = it.dwUnitId;
        sockets = getUnitStat(it, 194, 0);
        var pt: POINT = .{ .x = 0, .y = 0 };
        getUnitLocation(it, &pt);
        px = pt.x;
        py = pt.y;

        if (it.pUnitData) |ud| {
            const idata: *ItemData = @ptrCast(@alignCast(ud));
            actual_q = idata.dwQuality;
            actual_ilvl = idata.dwItemLevel;
            actual_eth = (idata.dwItemFlags & 0x00400000) != 0;
        }
    }

    return SpawnedDropInfo{
        .pItem = pItem,
        .code = code,
        .name = name,
        .category = category,
        .is_ethereal = actual_eth,
        .quality = actual_q,
        .sockets = sockets,
        .ilvl = actual_ilvl,
        .guid = guid,
        .pos_x = px,
        .pos_y = py,
        .picked_index = picked_index,
    };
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

pub fn sendPacketToClientRaw(pClient: usize, msg: []const u8, color: u8) void {
    if (pClient <= 0x10000) return;

    var gbk_buf: [256]u8 = undefined;
    const gbk_len = ensureGbkEncoding(msg, &gbk_buf);

    var buf: [256]u8 = undefined;
    @memset(buf[0..256], 0);

    buf[0] = 0x26; // Packet 0x26
    buf[1] = 0x04; // Chat type 4: System Announcement
    buf[2] = 0x00;
    buf[3] = 0x00;
    buf[8] = color;
    buf[9] = 0x00;
    buf[10] = 0x00;

    const max_len = @min(gbk_len, 200);
    @memcpy(buf[11 .. 11 + max_len], gbk_buf[0..max_len]);
    buf[11 + max_len] = 0x00;

    const total_len: usize = 12 + max_len;
    sendPacketToClient(pClient, buf[0..total_len]);
}

pub fn getClientFromPlayer(pGame: *const D2GameStrc, pPlayer: *const UnitAny) ?usize {
    // 1. Direct lookup via PlayerData.pClient (offset 0x9C)
    if (pPlayer.dwType == 0) {
        if (pPlayer.pUnitData) |data| {
            const data_addr = @intFromPtr(data);
            if (data_addr > 0x10000) {
                const client_ptr: *align(1) const usize = @ptrFromInt(data_addr + 0x9C);
                const c = client_ptr.*;
                if (c > 0x10000) {
                    return c;
                }
            }
        }
    }

    // 2. Traversal via pGame + 0x88 client list
    const game_addr = @intFromPtr(pGame);
    if (game_addr > 0x10000) {
        const first_client_ptr: *align(1) const usize = @ptrFromInt(game_addr + 0x88);
        var curr = first_client_ptr.*;
        var safety: usize = 0;
        while (curr > 0x10000 and safety < 64) : (safety += 1) {
            const player_ptr: *align(1) const usize = @ptrFromInt(curr + 0x174);
            if (player_ptr.* == @intFromPtr(pPlayer)) {
                return curr;
            }
            const next_ptr: *align(1) const usize = @ptrFromInt(curr + 0x4A8);
            curr = next_ptr.*;
        }
    }

    return null;
}

pub fn sendServerMessage(pGame: *const D2GameStrc, pPlayer: *const UnitAny, msg: []const u8, color: u8) void {
    if (@intFromPtr(pGame) <= 0x10000 or @intFromPtr(pPlayer) <= 0x10000) return;
    const client_addr = getClientFromPlayer(pGame, pPlayer) orelse return;
    sendPacketToClientRaw(client_addr, msg, color);
}

pub fn broadcastGameMessage(pGame: *const D2GameStrc, msg: []const u8, color: u8) void {
    const game_addr = @intFromPtr(pGame);
    if (game_addr <= 0x10000) return;

    const first_client_ptr: *align(1) const usize = @ptrFromInt(game_addr + 0x88);
    var curr = first_client_ptr.*;
    var safety: usize = 0;
    while (curr > 0x10000 and safety < 64) : (safety += 1) {
        sendPacketToClientRaw(curr, msg, color);
        const next_ptr: *align(1) const usize = @ptrFromInt(curr + 0x4A8);
        curr = next_ptr.*;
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

pub const MonsterData = extern struct {
    _00: [22]BYTE, // 0x00
    type_flags: WORD, // 0x16 (0x02=SUPERUNIQUE, 0x04=CHAMPION, 0x08=UNIQUE, 0x10=MINION)
    _18: DWORD, // 0x18
    enchants: [9]BYTE, // 0x1C
    _25: BYTE, // 0x25 padding
    wUniqueNo: WORD, // 0x26
    _28: DWORD, // 0x28
    wName: [28]WORD, // 0x2C
};

pub const ADDR_SET_UNIT_STAT: usize = 0x00627260;
pub const ADDR_GET_UNIT_STAT: usize = 0x00625480;

pub fn setUnitStat(pUnit: *UnitAny, statId: u32, value: u32, param: u32) void {
    const Fn = *const fn (*UnitAny, DWORD, DWORD, DWORD) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_SET_UNIT_STAT);
    ptr(pUnit, statId, value, param);
}

pub fn getUnitStat(pUnit: *const UnitAny, statId: u32, stat2: u32) u32 {
    const Fn = *const fn (?*const UnitAny, DWORD, DWORD) callconv(.winapi) DWORD;
    const ptr: Fn = @ptrFromInt(ADDR_GET_UNIT_STAT);
    return ptr(pUnit, statId, stat2);
}

pub fn serverSpawnMonster(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    classId: u32,
    guid: u32,
    seed: u32,
    isChampion: u32,
    isSuperUnique: u32,
    superUniqueId: u32,
    mods: ?*const [9]u8,
) ?*UnitAny {
    var dummy_mods: [9]u8 = [_]u8{0} ** 9;
    const pMods = mods orelse &dummy_mods;
    var args = [9]u32{
        @bitCast(x),
        @bitCast(y),
        classId,
        guid,
        seed,
        isChampion,
        isSuperUnique,
        superUniqueId,
        @intFromPtr(pMods),
    };
    const raw = asm volatile (
        \\pushl 32(%[args])
        \\pushl 28(%[args])
        \\pushl 24(%[args])
        \\pushl 20(%[args])
        \\pushl 16(%[args])
        \\pushl 12(%[args])
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl %[game], %%ecx
        \\movl %[room], %%edx
        \\movl $0x005A4440, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [args] "r" (&args),
          [game] "r" (pGame),
          [room] "r" (pRoom),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

pub fn applyMonsterCustomization(
    pUnit: *UnitAny,
    hp_mult: f32,
    dmg_mult: f32,
    aura_skill: u32,
    aura_lvl: u32,
    enchants: []const u8,
) void {
    // 1. HP multiplier with overflow guard
    if (hp_mult > 1.01 or hp_mult < 0.99) {
        const orig_max_hp = getUnitStat(pUnit, 7, 0); // STAT_MAXHP = 7
        if (orig_max_hp > 0) {
            // Diablo 2 stores HP shifted by 256 in a signed 32-bit integer (max 0x7FFFFFFF).
            // Clamp to 0x7E000000 (~8.25M HP) to prevent negative overflow and instant death.
            const MAX_SAFE_HP: u64 = 0x7E000000;
            var calc_hp = @as(u64, @intFromFloat(@as(f64, @floatFromInt(orig_max_hp)) * @as(f64, hp_mult)));
            if (calc_hp > MAX_SAFE_HP) {
                calc_hp = MAX_SAFE_HP;
            }
            const new_max_hp: u32 = @intCast(calc_hp);
            setUnitStat(pUnit, 7, new_max_hp, 0);
            setUnitStat(pUnit, 6, new_max_hp, 0); // STAT_HP = 6
        }
    }

    // 2. Damage multiplier (via enhanced damage Stats 17 & 18)
    if (dmg_mult > 1.01) {
        const add_pct = @as(u32, @intFromFloat((dmg_mult - 1.0) * 100.0));
        const orig_max_ed = getUnitStat(pUnit, 17, 0);
        setUnitStat(pUnit, 17, orig_max_ed + add_pct, 0);
        const orig_min_ed = getUnitStat(pUnit, 18, 0);
        setUnitStat(pUnit, 18, orig_min_ed + add_pct, 0);
    }

    // 3. Aura (Stat 151: STAT_AURA_SKILL)
    if (aura_skill > 0 and aura_lvl > 0) {
        setUnitStat(pUnit, 151, aura_lvl, aura_skill);
    }

    // 4. Elite enchants
    if (enchants.len > 0 and pUnit.pUnitData != null) {
        const pMData: *align(1) MonsterData = @ptrCast(@alignCast(pUnit.pUnitData.?));
        pMData.type_flags |= 0x08; // UNIQUE
        for (enchants, 0..) |enc, i| {
            if (i < 9) {
                pMData.enchants[i] = enc;
            }
        }
    }
}

pub const EliteUnique = struct {
    file_index: u32,
    code: [4]u8,
    name: []const u8,
};

pub const ELITE_UNIQUES = [_]EliteUnique{
    .{ .file_index = 248, .code = "uap ".*, .name = "Harlequin Crest" },
    .{ .file_index = 249, .code = "uhm ".*, .name = "Veil of Steel" },
    .{ .file_index = 250, .code = "utu ".*, .name = "The Gladiator's Bane" },
    .{ .file_index = 251, .code = "upl ".*, .name = "Arkaine's Valor" },
    .{ .file_index = 252, .code = "uml ".*, .name = "Blackoak Shield" },
    .{ .file_index = 253, .code = "uit ".*, .name = "Stormshield" },
    .{ .file_index = 254, .code = "7bt ".*, .name = "Hellslayer" },
    .{ .file_index = 255, .code = "7ga ".*, .name = "Messerschmidt's Reaver" },
    .{ .file_index = 256, .code = "7mt ".*, .name = "Baranar's Star" },
    .{ .file_index = 257, .code = "7wh ".*, .name = "Schaefer's Hammer" },
    .{ .file_index = 258, .code = "7gm ".*, .name = "The Cranium Basher" },
    .{ .file_index = 259, .code = "7cr ".*, .name = "Lightsabre" },
    .{ .file_index = 260, .code = "7b7 ".*, .name = "Doombringer" },
    .{ .file_index = 261, .code = "7gd ".*, .name = "The Grandfather" },
    .{ .file_index = 262, .code = "7dg ".*, .name = "Wizardspike" },
    .{ .file_index = 264, .code = "7wc ".*, .name = "Stormspire" },
    .{ .file_index = 265, .code = "6l7 ".*, .name = "Eaglehorn" },
    .{ .file_index = 266, .code = "6lw ".*, .name = "Windforce" },
    .{ .file_index = 289, .code = "7sb ".*, .name = "Bloodmoon" },
    .{ .file_index = 290, .code = "7sm ".*, .name = "Djinnslayer" },
    .{ .file_index = 292, .code = "7bk ".*, .name = "Warshrike" },
    .{ .file_index = 293, .code = "6rx ".*, .name = "Gutsiphon" },
    .{ .file_index = 294, .code = "7ha ".*, .name = "Razoredge" },
    .{ .file_index = 296, .code = "7sp ".*, .name = "Demonlimb" },
    .{ .file_index = 297, .code = "ulm ".*, .name = "Steelshade" },
    .{ .file_index = 298, .code = "7pa ".*, .name = "Tomb Reaver" },
    .{ .file_index = 299, .code = "7gw ".*, .name = "Deaths's Web" },
    .{ .file_index = 301, .code = "7cr ".*, .name = "Azurewrath" },
    .{ .file_index = 304, .code = "7kr ".*, .name = "Fleshripper" },
    .{ .file_index = 306, .code = "7fl ".*, .name = "Horizon's Tornado" },
    .{ .file_index = 307, .code = "7wh ".*, .name = "Stone Crusher" },
    .{ .file_index = 308, .code = "7wb ".*, .name = "Jadetalon" },
    .{ .file_index = 309, .code = "uhb ".*, .name = "Shadowdancer" },
    .{ .file_index = 310, .code = "drb ".*, .name = "Cerebus" },
    .{ .file_index = 311, .code = "uar ".*, .name = "Tyrael's Might" },
    .{ .file_index = 312, .code = "umg ".*, .name = "Souldrain" },
    .{ .file_index = 313, .code = "72a ".*, .name = "Runemaster" },
    .{ .file_index = 314, .code = "7wa ".*, .name = "Deathcleaver" },
    .{ .file_index = 315, .code = "7gi ".*, .name = "Executioner's Justice" },
    .{ .file_index = 316, .code = "amd ".*, .name = "Stoneraven" },
    .{ .file_index = 317, .code = "uld ".*, .name = "Leviathan" },
    .{ .file_index = 320, .code = "7ts ".*, .name = "Gargoyle's Bite" },
    .{ .file_index = 321, .code = "7b8 ".*, .name = "Lacerator" },
    .{ .file_index = 322, .code = "6ws ".*, .name = "Mang Song's Lesson" },
    .{ .file_index = 323, .code = "7br ".*, .name = "Viperfork" },
    .{ .file_index = 324, .code = "7ba ".*, .name = "Ethereal Edge" },
    .{ .file_index = 326, .code = "7s8 ".*, .name = "The Reaper's Toll" },
    .{ .file_index = 327, .code = "drd ".*, .name = "Spiritkeeper" },
    .{ .file_index = 328, .code = "6hx ".*, .name = "Hellrack" },
    .{ .file_index = 329, .code = "pac ".*, .name = "Alma Negra" },
    .{ .file_index = 330, .code = "nef ".*, .name = "Darkforge Spawn" },
    .{ .file_index = 331, .code = "6sw ".*, .name = "Widowmaker" },
    .{ .file_index = 332, .code = "amb ".*, .name = "Bloodraven's Charge" },
    .{ .file_index = 333, .code = "7bl ".*, .name = "Ghostflame" },
    .{ .file_index = 334, .code = "7cs ".*, .name = "Shadowkiller" },
    .{ .file_index = 335, .code = "7ta ".*, .name = "Gimmershred" },
    .{ .file_index = 336, .code = "ci3 ".*, .name = "Griffon's Eye" },
    .{ .file_index = 337, .code = "7m7 ".*, .name = "Windhammer" },
    .{ .file_index = 338, .code = "amf ".*, .name = "Thunderstroke" },
    .{ .file_index = 340, .code = "7s7 ".*, .name = "Demon's Arch" },
    .{ .file_index = 341, .code = "nee ".*, .name = "Boneflame" },
    .{ .file_index = 342, .code = "7p7 ".*, .name = "Steelpillar" },
    .{ .file_index = 343, .code = "uhm ".*, .name = "Nightwing's Veil" },
    .{ .file_index = 344, .code = "urn ".*, .name = "Crown of Ages" },
    .{ .file_index = 345, .code = "usk ".*, .name = "Andariel's Visage" },
    .{ .file_index = 347, .code = "pae ".*, .name = "Dragonscale" },
    .{ .file_index = 348, .code = "uul ".*, .name = "Steel Carapice" },
    .{ .file_index = 349, .code = "uow ".*, .name = "Medusa's Gaze" },
    .{ .file_index = 350, .code = "dre ".*, .name = "Ravenlore" },
    .{ .file_index = 351, .code = "7bw ".*, .name = "Boneshade" },
    .{ .file_index = 353, .code = "7gs ".*, .name = "Flamebellow" },
    .{ .file_index = 354, .code = "obf ".*, .name = "Fathom" },
    .{ .file_index = 355, .code = "bac ".*, .name = "Wolfhowl" },
    .{ .file_index = 356, .code = "uts ".*, .name = "Spirit Ward" },
    .{ .file_index = 358, .code = "uui ".*, .name = "Ormus' Robes" },
    .{ .file_index = 360, .code = "7fl ".*, .name = "Stormlash" },
    .{ .file_index = 361, .code = "bae ".*, .name = "Halaberd's Reign" },
    .{ .file_index = 363, .code = "upk ".*, .name = "Spike Thorn" },
    .{ .file_index = 364, .code = "uvg ".*, .name = "Dracul's Grasp" },
    .{ .file_index = 365, .code = "7ls ".*, .name = "Frostwind" },
    .{ .file_index = 366, .code = "uar ".*, .name = "Templar's Might" },
    .{ .file_index = 367, .code = "obc ".*, .name = "Eschuta's temper" },
    .{ .file_index = 368, .code = "7lw ".*, .name = "Firelizard's Talons" },
    .{ .file_index = 369, .code = "uvb ".*, .name = "Sandstorm Trek" },
    .{ .file_index = 370, .code = "umb ".*, .name = "Marrowwalk" },
    .{ .file_index = 371, .code = "7sc ".*, .name = "Heaven's Light" },
    .{ .file_index = 373, .code = "ulc ".*, .name = "Arachnid Mesh" },
    .{ .file_index = 374, .code = "uvc ".*, .name = "Nosferatu's Coil" },
    .{ .file_index = 376, .code = "umc ".*, .name = "Verdugo's Hearty Cord" },
    .{ .file_index = 379, .code = "uh9 ".*, .name = "Giantskull" },
    .{ .file_index = 380, .code = "7ws ".*, .name = "Ironward" },
    .{ .file_index = 382, .code = "7sr ".*, .name = "Arioc's Needle" },
    .{ .file_index = 383, .code = "7mp ".*, .name = "Cranebeak" },
    .{ .file_index = 384, .code = "7cl ".*, .name = "Nord's Tenderizer" },
    .{ .file_index = 385, .code = "7gm ".*, .name = "Earthshifter" },
    .{ .file_index = 386, .code = "7gl ".*, .name = "Wraithflight" },
    .{ .file_index = 387, .code = "7o7 ".*, .name = "Bonehew" },
    .{ .file_index = 388, .code = "6cs ".*, .name = "Ondal's Wisdom" },
    .{ .file_index = 389, .code = "7sc ".*, .name = "The Reedeemer" },
    .{ .file_index = 390, .code = "ush ".*, .name = "Headhunter's Glory" },
    .{ .file_index = 391, .code = "uhg ".*, .name = "Steelrend" },
};

pub const EliteBase = struct {
    code: [4]u8,
    name: []const u8,
};

pub const ELITE_RUNWORD_BASES = [_]EliteBase{
    // Elite Armors (Light, Medium, Heavy)
    .{ .code = "utp ".*, .name = "Archon Plate (鎵ф斂瀹橀摖鐢?" },
    .{ .code = "uui ".*, .name = "Dusk Shroud (鏆壊灏稿竷)" },
    .{ .code = "ula ".*, .name = "Scarab Husk (鍦ｇ敳铏３鐨敳)" },
    .{ .code = "utu ".*, .name = "Wire Fleece (绾跨緤姣涚毊鐢?" },
    .{ .code = "urs ".*, .name = "Great Hauberk (宸ㄥ瀷槌為摖)" },
    .{ .code = "uea ".*, .name = "Wyrmhide (鍙ら緳鐨?" },
    .{ .code = "uar ".*, .name = "Sacred Armor (绁炲湥閾犵敳)" },

    // Elite Shields & Paladin Shields
    .{ .code = "uit ".*, .name = "Monarch (缁熸不鑰呭ぇ鐩?" },
    .{ .code = "pab ".*, .name = "Sacred Targe (绁炲湥灏忕浘)" },
    .{ .code = "pac ".*, .name = "Sacred Rondache (绁炲湥杞诲渾鐩?" },
    .{ .code = "pad ".*, .name = "Kurast Shield (搴撴媺鏂壒涔嬬浘)" },
    .{ .code = "pae ".*, .name = "Zakarum Shield (鎾掑崱鍏板鐩?" },
    .{ .code = "paf ".*, .name = "Vortex Shield (鏃嬮鐩?" },

    // Elite Polearms & Spears (Mercenary Insight / Infinity / BotD)
    .{ .code = "7s8 ".*, .name = "Thresher (閿愬埄涔嬫枾)" },
    .{ .code = "7wc ".*, .name = "Giant Thresher (椴涘熬宸ㄦ枾)" },
    .{ .code = "7h7 ".*, .name = "Great Poleaxe (宸ㄩ暱鏂?" },
    .{ .code = "7pa ".*, .name = "Cryptic Axe (绁炵涔嬫枾)" },
    .{ .code = "7vo ".*, .name = "Colossus Voulge (宸ㄧ涔嬫枾)" },
    .{ .code = "7br ".*, .name = "Mancatcher (鎹曞吔鍙?" },
    .{ .code = "7st ".*, .name = "Ghost Spear (楝奸瓊涔嬬煕)" },

    // Elite Weapons (Swords, Axes, Maces, Bows)
    .{ .code = "7wa ".*, .name = "Berserker Axe (鐙傛垬澹枾)" },
    .{ .code = "7cr ".*, .name = "Phase Blade (骞诲寲涔嬪垉)" },
    .{ .code = "7gd ".*, .name = "Colossus Blade (宸ㄧ涔嬪垉)" },
    .{ .code = "7fb ".*, .name = "Colossal Sword (宸ㄧ涔嬪墤)" },
    .{ .code = "7fl ".*, .name = "Scourge (澶╃綒涔嬮敜)" },
    .{ .code = "amc ".*, .name = "Grand Matron Bow (澶ч櫌闀跨殑寮?" },
    .{ .code = "amb ".*, .name = "Matriarchal Bow (濂虫棌闀夸箣寮?" },
};

/// Elite Runeword Bases that can LEGALLY be Ethereal (used for Wave 2 rewards).
/// In Diablo II rules, Bows/Crossbows and naturally indestructible items (Phase Blade)
/// have nodurability=1 and can NEVER be Ethereal!
pub const ETH_ELITE_RUNWORD_BASES = [_]EliteBase{
    // Elite Armors
    .{ .code = "utp ".*, .name = "Archon Plate (鎵ф斂瀹橀摖鐢?" },
    .{ .code = "uui ".*, .name = "Dusk Shroud (鏆壊灏稿竷)" },
    .{ .code = "ula ".*, .name = "Scarab Husk (鍦ｇ敳铏３鐨敳)" },
    .{ .code = "utu ".*, .name = "Wire Fleece (绾跨緤姣涚毊鐢?" },
    .{ .code = "urs ".*, .name = "Great Hauberk (宸ㄥ瀷槌為摖)" },
    .{ .code = "uea ".*, .name = "Wyrmhide (鍙ら緳鐨?" },
    .{ .code = "uar ".*, .name = "Sacred Armor (绁炲湥閾犵敳)" },

    // Elite Shields & Paladin Shields
    .{ .code = "uit ".*, .name = "Monarch (缁熸不鑰呭ぇ鐩?" },
    .{ .code = "pab ".*, .name = "Sacred Targe (绁炲湥灏忕浘)" },
    .{ .code = "pac ".*, .name = "Sacred Rondache (绁炲湥杞诲渾鐩?" },
    .{ .code = "pad ".*, .name = "Kurast Shield (搴撴媺鏂壒涔嬬浘)" },
    .{ .code = "pae ".*, .name = "Zakarum Shield (鎾掑崱鍏板鐩?" },
    .{ .code = "paf ".*, .name = "Vortex Shield (鏃嬮鐩?" },

    // Elite Polearms & Spears
    .{ .code = "7s8 ".*, .name = "Thresher (閿愬埄涔嬫枾)" },
    .{ .code = "7wc ".*, .name = "Giant Thresher (椴涘熬宸ㄦ枾)" },
    .{ .code = "7h7 ".*, .name = "Great Poleaxe (宸ㄩ暱鏂?" },
    .{ .code = "7pa ".*, .name = "Cryptic Axe (绁炵涔嬫枾)" },
    .{ .code = "7vo ".*, .name = "Colossus Voulge (宸ㄧ涔嬫枾)" },
    .{ .code = "7br ".*, .name = "Mancatcher (鎹曞吔鍙?" },
    .{ .code = "7st ".*, .name = "Ghost Spear (楝奸瓊涔嬬煕)" },

    // Elite Melee Weapons with Durability (EXCLUDES Phase Blade & Bows)
    .{ .code = "7wa ".*, .name = "Berserker Axe (鐙傛垬澹枾)" },
    .{ .code = "7gd ".*, .name = "Colossus Blade (宸ㄧ涔嬪垉)" },
    .{ .code = "7fb ".*, .name = "Colossal Sword (宸ㄧ涔嬪墤)" },
    .{ .code = "7fl ".*, .name = "Scourge (澶╃綒涔嬮敜)" },
};

pub fn spawnEliteBase(pGame: *D2GameStrc, pVictim: *UnitAny, is_ethereal: bool, exclude_indices: []const usize) SpawnedDropInfo {
    const bases = if (is_ethereal) &ETH_ELITE_RUNWORD_BASES else &ELITE_RUNWORD_BASES;
    const idx = getRandomIndexExcluded(bases.len, exclude_indices);
    const entry = bases[idx];
    const category = if (is_ethereal) "Ethereal Elite Base (鏃犲舰搴曟潗)" else "Elite White Base (鐧借壊搴曟潗)";
    // Quality: 1/10 (~10%) chance to roll Superior (3), otherwise Normal (2), matching D2 ItemRatio rules.
    // Superior rolls +5%~15% ED and durability automods natively; sockets rolled natively.
    const is_superior = (getRandomIndex(10) == 0);
    const quality: u32 = if (is_superior) 3 else 2;
    return spawnRewardItemWithInfo(pGame, pVictim, entry.name, category, entry.code, 85, quality, -1, is_ethereal, idx);
}

pub fn spawnEliteUnique(pGame: *D2GameStrc, pVictim: *UnitAny, exclude_indices: []const usize) SpawnedDropInfo {
    const idx = getRandomIndexExcluded(ELITE_UNIQUES.len, exclude_indices);
    const entry = ELITE_UNIQUES[idx];
    return spawnRewardItemWithInfo(pGame, pVictim, entry.name, "Elite Unique (鏆楅噾瑁呭)", entry.code, 99, 7, @intCast(entry.file_index), false, idx);
}

