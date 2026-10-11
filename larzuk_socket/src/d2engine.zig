const std = @import("std");
const win = std.os.windows;

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

pub const UnitAny = extern struct {
    dwType: DWORD, // 0x00 (0=player, 1=monster/npc, 4=item)
    dwTxtFileNo: DWORD, // 0x04 (class ID)
    pMemPool: ?*anyopaque, // 0x08
    dwUnitId: DWORD, // 0x0C (GUID)
    dwMode: DWORD, // 0x10
    pPlayerData: ?*PlayerData, // 0x14 (dwType == 0)
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: ?*anyopaque, // 0x9C (Client handle)
};

pub const D2GameStrc = extern struct {
    _00: [0x6D]u8, // 0x00 .. 0x6C
    nDifficulty: u8, // 0x6D (0=Normal, 1=Nightmare, 2=Hell)
};

comptime {
    std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
    std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
    std.debug.assert(@offsetOf(UnitAny, "pPlayerData") == 0x14);
    std.debug.assert(@offsetOf(PlayerData, "pClient") == 0x9C);
    std.debug.assert(@offsetOf(D2GameStrc, "nDifficulty") == 0x6D);
}

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

// Memory addresses in 1.14d Game.exe
pub const ADDR_LARZUK_CONSUME_REWARD_CALL: usize = 0x0057A477; // 5 bytes: call 0x005877c0
pub const ADDR_LARZUK_CONSUME_REWARD_FUNC: usize = 0x005877C0; // void __fastcall(pGame, pPlayer)

// Call site at 0x0052D5E1 (inside D2GAME_ClientJoin): call 0x0055B620
// ECX = pGame, EDX = pPlayer (already resolved by GetPlayerFromClient).
// Placing our hook here guarantees zero collision with paged_stash (which hooks 0x0052D5D0).
pub const ADDR_CLIENT_JOIN_CALL: usize = 0x0052D5E1; // 5 bytes: call 0x0055B620
pub const ADDR_ENGINE_FUNC_0x55B620: usize = 0x0055B620; // void __fastcall(pGame, pPlayer)

pub const ADDR_LARZUK_FAIL_CALL_A2F7: usize = 0x0057A2F7; // 5 bytes: call 0x00563C00
pub const ADDR_LARZUK_FAIL_CALL_A34F: usize = 0x0057A34F; // 5 bytes: call 0x00563C00
pub const ADDR_GET_UNIT: usize = 0x00552F60; // fastcall(ecx=pGame, edx=dwType, stack: dwUnitId)
pub const ADDR_REMOVE_FROM_TRADE: usize = 0x0055FE00; // fastcall(ecx=pGame, edx=pItem, stack: pPlayer)
pub const ADDR_SET_ITEM_LOCATION: usize = 0x00628280; // stdcall(pItem, nLocation)
pub const ADDR_PUT_ITEM_IN_INV: usize = 0x00560200; // stdcall(pGame, pPlayer, dwItemId, x, y, auto, send, inv)

pub const ADDR_GET_PLAYER_FROM_CLIENT: usize = 0x00537860; // UnitAny* __stdcall(pClient, bActiveOnly)
pub const ADDR_GET_QUEST_DATA_FOR_GAME: usize = 0x00543520; // void* __fastcall(pGame, pPlayer)
pub const ADDR_TEST_QUEST_BIT: usize = 0x0065C310; // BOOL __stdcall(pQuestData, questId, bit)
pub const ADDR_SET_QUEST_BIT: usize = 0x0065C360; // void __stdcall(pQuestData, questId, bit)
pub const ADDR_CLEAR_QUEST_BIT: usize = 0x0065C3A0; // void __stdcall(pQuestData, questId, bit)
pub const ADDR_SEND_QUEST_INFO_FOR_ACT: usize = 0x0053ABE0; // void __fastcall(pGame, pClient)
pub const ADDR_CMDLINE_ASSERT: usize = 0x00405755; // 2 bytes: 7c 1f

pub const getPlayerFromClient: *const fn (?*anyopaque, BOOL) callconv(.winapi) ?*UnitAny = @ptrFromInt(ADDR_GET_PLAYER_FROM_CLIENT);
pub const testQuestBit: *const fn (?*anyopaque, DWORD, DWORD) callconv(.winapi) BOOL = @ptrFromInt(ADDR_TEST_QUEST_BIT);
pub const setQuestBit: *const fn (?*anyopaque, DWORD, DWORD) callconv(.winapi) void = @ptrFromInt(ADDR_SET_QUEST_BIT);
pub const clearQuestBit: *const fn (?*anyopaque, DWORD, DWORD) callconv(.winapi) void = @ptrFromInt(ADDR_CLEAR_QUEST_BIT);

/// Call original 0x005877c0 (ConsumeQuestReward): fastcall(ECX=pGame, EDX=pPlayer)
pub fn consumeQuestReward(pGame: *D2GameStrc, pPlayer: *UnitAny) void {
    const fn_addr: u32 = ADDR_LARZUK_CONSUME_REWARD_FUNC;
    asm volatile (
        \\movl %[g], %%ecx
        \\movl %[p], %%edx
        \\call *%[func]
        :
        : [g] "r" (@intFromPtr(pGame)),
          [p] "r" (@intFromPtr(pPlayer)),
          [func] "r" (fn_addr),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Call 0x00543520 (D2GAME_GetQuestDataForGame): fastcall(ECX=pGame, EDX=pPlayer) -> EAX: pQuestData
pub fn getQuestDataForGame(pGame: *D2GameStrc, pPlayer: *UnitAny) ?*anyopaque {
    const fn_addr: u32 = ADDR_GET_QUEST_DATA_FOR_GAME;
    const raw = asm volatile (
        \\movl %[g], %%ecx
        \\movl %[p], %%edx
        \\call *%[func]
        : [ret] "={eax}" (-> usize),
        : [g] "r" (@intFromPtr(pGame)),
          [p] "r" (@intFromPtr(pPlayer)),
          [func] "r" (fn_addr),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

/// Call 0x0053ABE0 (D2GAME_SendQuestInfo_ForCurrentAct): fastcall(ECX=pGame, EDX=pClient)
pub fn sendQuestInfoForCurrentAct(pGame: *D2GameStrc, pClient: ?*anyopaque) void {
    if (pClient == null) return;
    const fn_addr: u32 = ADDR_SEND_QUEST_INFO_FOR_ACT;
    asm volatile (
        \\movl %[g], %%ecx
        \\movl %[c], %%edx
        \\call *%[func]
        :
        : [g] "r" (@intFromPtr(pGame)),
          [c] "r" (@intFromPtr(pClient)),
          [func] "r" (fn_addr),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Call 0x00552F60 (D2GAME_GetUnit): fastcall(ECX=pGame, EDX=dwType, stack: dwUnitId) -> EAX: UnitAny*
pub fn getUnit(pGame: *D2GameStrc, dwType: u32, dwUnitId: u32) ?*UnitAny {
    const raw = asm volatile (
        \\pushl %[id]
        \\movl %[g], %%ecx
        \\movl %[t], %%edx
        \\movl $0x00552f60, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [id] "m" (dwUnitId),
          [g] "m" (@intFromPtr(pGame)),
          [t] "m" (dwType),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

/// Call 0x0055FE00 (D2GAME_RemoveItemFromTradeNode): fastcall(ECX=pGame, EDX=pItem, stack: pPlayer)
pub fn removeItemFromTradeNode(pGame: *D2GameStrc, pItem: *UnitAny, pPlayer: *UnitAny) void {
    asm volatile (
        \\pushl %[p]
        \\movl %[g], %%ecx
        \\movl %[i], %%edx
        \\movl $0x0055fe00, %%eax
        \\call *%%eax
        :
        : [p] "m" (@intFromPtr(pPlayer)),
          [g] "m" (@intFromPtr(pGame)),
          [i] "m" (@intFromPtr(pItem)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Call 0x00628280 (D2COMMON_SetItemLocation): stdcall(pItem, nLocation)
pub fn setItemLocation(pItem: *UnitAny, nLocation: u8) void {
    const loc: u32 = nLocation;
    asm volatile (
        \\pushl %[loc]
        \\pushl %[i]
        \\movl $0x00628280, %%eax
        \\call *%%eax
        :
        : [loc] "m" (loc),
          [i] "m" (@intFromPtr(pItem)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Call 0x00560200 (D2GAME_ReceiveItem / PutItemInInventory):
/// stdcall(pGame, pPlayer, dwItemId, nX, nY, bAutoPut, bSend, pInventory) with ECX=file, EDX=line
pub fn putItemInInventory(pGame: *D2GameStrc, pPlayer: *UnitAny, dwItemId: u32) bool {
    const raw = asm volatile (
        \\pushl $0
        \\pushl $1
        \\pushl $1
        \\pushl $0
        \\pushl $0
        \\pushl %[id]
        \\pushl %[p]
        \\pushl %[g]
        \\movl $0xc36, %%edx
        \\movl $0x6e15f0, %%ecx
        \\movl $0x00560200, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [id] "m" (dwItemId),
          [p] "m" (@intFromPtr(pPlayer)),
          [g] "m" (@intFromPtr(pGame)),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return raw != 0;
}

/// Bypass Blizzard's 256-byte command line assertion at 0x00405755:
/// In retail Game.exe, 0x00405755 is `jl 0x405776` (7c 1f) checking `strlen(cmdline) < 256`.
/// When multiple mod DLLs are passed via `--loaddll`, the total command line exceeds 256 bytes,
/// causing a fatal halt. Patching `7c 1f` to `eb 1f` (jmp 0x405776) safely bypasses this assert.
pub fn patchCommandLineAssert() bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_CMDLINE_ASSERT);

    if (VirtualProtect(target, 2, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    target[0] = 0xEB; // JMP rel8
    target[1] = 0x1F;

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 2, old_protect, &dummy);
    return true;
}

/// Hook a 5-byte CALL site: replaces with CALL <rel32> to hook_fn
pub fn hookCallSite(addr: usize, hook_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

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

/// Restore original 5 bytes of a call site
pub fn unhookCallSite(addr: usize, orig_bytes: *const [5]u8) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    @memcpy(target[0..5], orig_bytes);

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return true;
}
