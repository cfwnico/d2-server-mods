const std = @import("std");
const session = @import("session.zig");

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

pub const MIN_VALID_PTR: usize = 0x10000;

// ============================================================================
// 1.14d Fixed Virtual Addresses (ImageBase 0x00400000, verified against Game.exe)
// ============================================================================

// Hook Sites (Ticket 2 Core)
pub const ADDR_SAVE_LOAD_CHAR_CALL: u32 = 0x00539804; // call 0x005345A0 (E8 97 AD FF FF)
pub const ADDR_ORIG_SAVE_LOAD_CHAR: u32 = 0x005345A0;

pub const ADDR_STASH_OPEN_SLOT: u32 = 0x00732D98; // .data ptr -> 0x00564CD0
pub const ADDR_ORIG_STASH_OPEN: u32 = 0x00564CD0;

pub const ADDR_SUNIT_CLEAR_INTERACT: u32 = 0x00554190; // 6B prologue: 55 8B EC 8B 45 08
pub const ADDR_SUNIT_CLEAR_INTERACT_RESUME: u32 = 0x00554196;

pub const ADDR_PACKET_TABLE_0x15: u32 = 0x006E0DC0; // .data ptr -> 0x0054A5D0
pub const ADDR_ORIG_SCMD_0x15: u32 = 0x0054A5D0;

pub const ADDR_SAVE_SAVE_PLAYER: u32 = 0x00532400; // 6B prologue: 55 8B EC 83 EC 58
pub const ADDR_SAVE_SAVE_PLAYER_RESUME: u32 = 0x00532406;

pub const ADDR_SAVE_WRITE_ITEMS_CALL: u32 = 0x00531BF6; // inside SAVE_WriteInventoryItems (0x00531BB0) -> call 0x005317B0
pub const ADDR_ORIG_SAVE_WRITE_ITEMS: u32 = 0x005317B0;

pub const ADDR_SAVE_WRITE_SINGLE_CALL: u32 = 0x005319E6; // inside SAVE_WriteItems (0x005317B0) -> call 0x005316D0
pub const ADDR_ORIG_SAVE_WRITE_SINGLE: u32 = 0x005316D0;

pub const ADDR_CLIENT_LEAVE: u32 = 0x00539DA0; // 6B prologue: 55 8B EC 83 EC 28
pub const ADDR_CLIENT_LEAVE_RESUME: u32 = 0x00539DA6;

pub const ADDR_GAME_CLEANUP: u32 = 0x0052E770; // 8B prologue: 53 56 8B 35 38 3D 88 00
pub const ADDR_GAME_CLEANUP_RESUME: u32 = 0x0052E778;

// Wave 2 Hook Site Addresses (token.zig & safety.zig) — zero conflict with other 12 plugins
pub const ADDR_PACKET_TABLE_0x18: u32 = 0x006E0DD8; // .data ptr -> 0x0054ABB0
pub const ADDR_ORIG_SCMD_0x18: u32 = 0x0054ABB0;
pub const ADDR_PACKET_TABLE_0x19: u32 = 0x006E0DE0; // .data ptr -> 0x0054ACD0
pub const ADDR_ORIG_SCMD_0x19: u32 = 0x0054ACD0;
pub const ADDR_PACKET_TABLE_0x1F: u32 = 0x006E0E10; // .data ptr -> 0x0054B0F0
pub const ADDR_ORIG_SCMD_0x1F: u32 = 0x0054B0F0;
pub const ADDR_TRADE_ENTRY: u32 = 0x00566B30;
pub const ADDR_TRADE_ENTRY_RESUME: u32 = 0x00566B35;
pub const ADDR_HC_DEATH_SAVE_CALL: u32 = 0x0057FD83; // call 0x00532400

// Engine Function Addresses (verified in Game.exe)
pub const ADDR_ITEMS_SERIALIZE: u32 = 0x006313E0; // __stdcall(pItem, pBuf, bufLen, bSaveHeader, bIncludeSocketed, bGamble) -> i32
pub const ADDR_ITEMS_DESERIALIZE: u32 = 0x0062E410; // __stdcall(pBuf, nMaxBytes, bSaveHeader, pOutSaveData) -> u32
pub const ADDR_ITEMS_SERVER_CREATE: u32 = 0x00558CB0; // __fastcall(ECX=pGame, EDX=0, stack=[pBuf, nMaxLen, bSaveHeader, pSave, &nConsumed, nVer]) -> ?*UnitAny
pub const ADDR_ITEMS_REMOVE_FROM_PLAYER: u32 = 0x0055E000; // ESI=pPlayer, EDI=pItem, stack=[pGame] (ret 4) — sends S2C 0x9D action=0x05 flags=0x20
pub const ADDR_ITEMS_PUT_IN_INV: u32 = 0x00560200; // ECX=file, EDX=line, stack=[pGame, pPlayer, guid, x, y, bAutoFind, bUpdateClient, pTargetInv] (ret 32)
pub const ADDR_ITEMS_SOCKET_ATTACH: u32 = 0x00562660; // ECX=pGame, EDX=pPlayer, stack=[childGuid, parentGuid, &outRes, 0, bClearCursor=0, 0, 0] (ret 28)
pub const ADDR_ITEMS_RECALC_RUNEWORD: u32 = 0x0062BED0; // __stdcall(pItem)
pub const ADDR_SEND_ITEM_ADD: u32 = 0x0053ED50; // ECX=pClient, EDX=pPlayer, stack=[pItem, 0] (ret 8) — sends S2C 0x9C action=0x04 + 0x9D socketed
pub const ADDR_SEND_PACKET_HELPER: u32 = 0x0053B280; // EDI=pClient, stack=[pData, len]
pub const ADDR_GET_PLAYER_FROM_CLIENT: u32 = 0x00537860; // __stdcall(pClient, bActiveOnly) -> ?*UnitAny
pub const ADDR_SET_UNIT_MODE: u32 = 0x00624690; // __stdcall(pUnit, mode)
pub const ADDR_ITEMS_REMOVE_AND_FREE: u32 = 0x00557FD0; // __fastcall(ECX=pGame, EDX=pItem)
pub const ADDR_UNITS_GET_ROOM: u32 = 0x00620BB0; // __stdcall(pUnit) -> ?*anyopaque
pub const ADDR_DUNGEON_IS_TOWN: u32 = 0x0061AB00; // __stdcall(pRoom) -> BOOL
/// 1.14d global counter incremented exclusively at `0x00532160` inside `SAVE_SaveCharacterToRealm`
/// (`0x00531EB0`) whenever the freshly serialized `.d2s` matches the last saved client snapshot
/// byte-for-byte and Blizzard skips redundant realm transmission (returning `EAX = 0`).
pub const ADDR_SAVE_UNCHANGED_COUNTER: usize = 0x00883D6C;

// Constants
pub const UNIT_TYPE_PLAYER: DWORD = 0;
pub const UNIT_TYPE_ITEM: DWORD = 4;
pub const ITEM_MODE_STORED: DWORD = 0;
pub const ITEM_MODE_CURSOR: DWORD = 4;
pub const ITEM_LOC_STASH: u8 = 4;
pub const OBJECT_TXT_STASH: DWORD = 0x10B;
pub const INTERACT_TYPE_OBJECT: DWORD = 2;
pub const ITEMFLAG_RUNEWORD: DWORD = 0x04000000;
pub const D2_SAVE_VERSION: u32 = 0x60; // 1.14d item bitstream version 96

pub const COLOR_WHITE: u8 = 0x00;
pub const COLOR_RED: u8 = 0x01;
pub const COLOR_GREEN: u8 = 0x02;
pub const COLOR_GOLD: u8 = 0x04;

// ============================================================================
// 1.14d Struct Mappings (with comptime offset verification)
// ============================================================================

pub const UnitAny = extern struct {
    dwType: DWORD, // 0x00
    dwTxtFileNo: DWORD, // 0x04
    pMemPool: ?*anyopaque, // 0x08
    dwUnitId: DWORD, // 0x0C
    dwMode: DWORD, // 0x10
    pUnitData: ?*anyopaque, // 0x14 (PlayerData* or ItemData*)
    dwAct: DWORD, // 0x18
    pAct: ?*anyopaque, // 0x1C
    dwSeed: [2]DWORD, // 0x20
    _28: DWORD, // 0x28
    pPath: ?*anyopaque, // 0x2C
    _30: [12]DWORD, // 0x30 .. 0x5F
    pInventory: ?*Inventory, // 0x60
    dwInteractUnitId: DWORD, // 0x64 (cleared to -1 by SUNIT_ClearInteract)
    dwInteractType: DWORD, // 0x68 (2 = object/stash; cleared to 6 by SUNIT_ClearInteract)
    bIsInteracting: u8, // 0x6C (cleared to 0 by SUNIT_ClearInteract)
    _6D: [3]u8, // 0x6D .. 0x6F
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: usize, // 0x9C (D2ClientStrc*)
};

pub const Inventory = extern struct {
    dwSignature: DWORD, // 0x00
    pMemPool: ?*anyopaque, // 0x04
    pOwner: ?*UnitAny, // 0x08
    pFirstItem: ?*UnitAny, // 0x0C
    pLastItem: ?*UnitAny, // 0x10
    _14: [2]DWORD, // 0x14
    dwLeftItemUid: DWORD, // 0x1C
    pCursorItem: ?*UnitAny, // 0x20
    dwOwnerId: DWORD, // 0x24
    dwItemCount: DWORD, // 0x28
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
    item_location: BYTE, // 0x45 (4 = Stash)
    _46: WORD, // 0x46
    bEarLevel: BYTE, // 0x48
    bVariant: BYTE, // 0x49
    szPlayerName: [16]u8, // 0x4A
    wRuneWordIndex: WORD, // 0x5A
    pOwnerInventory: ?*Inventory, // 0x5C
    pPrevItem: ?*UnitAny, // 0x60
    pNextItem: ?*UnitAny, // 0x64
    game_location: BYTE, // 0x68
    node_page: BYTE, // 0x69
    _6A: WORD, // 0x6A
    pPrevItemInPage: ?*UnitAny, // 0x6C
    pNextItemInPage: ?*UnitAny, // 0x70
};

pub const ObjectInteractEvent = extern struct {
    pGame: usize, // 0x00
    pObject: usize, // 0x04
    pPlayer: usize, // 0x08
    _0C: DWORD, // 0x0C
    dwObjectTxtId: DWORD, // 0x10 (0x10B = Stash)
};

/// Output buffer filled by `ITEMS_Deserialize` (0x0062E410 -> 0x0062AE20).
/// Exact field offsets verified against Game.exe 1.14d @ `0x0062AE6F..0x0062AF35`:
/// - `0x0062AF1B`: `mov dword ptr [esi+0x00], eax` -> `nClassId`
/// - `0x0062AEA6`: `mov word ptr  [esi+0x04], ax`  -> `nPosX`
/// - `0x0062AEBB`: `mov word ptr  [esi+0x06], ax`  -> `nPosY`
/// - `0x0062AE84`: `mov byte ptr  [esi+0x08], al`  -> `nLocation`
/// - `0x0062AE6F`: `mov dword ptr [esi+0x0C], edi` -> `dwItemFlags`
/// - `0x0062AEC6`: `mov byte ptr  [esi+0x10], al`  -> `nStorePage`
/// - `0x0062AE9E`: `mov byte ptr  [esi+0x11], al`  -> `nBodyLoc`
/// - `0x0062AF32`: `mov dword ptr [esi+0x14], eax` -> `nSocketedCount`
pub const ItemSaveData = extern struct {
    nClassId: i32, // 0x00 (-1 on parse failure)
    nPosX: u16, // 0x04
    nPosY: u16, // 0x06
    nLocation: u8, // 0x08
    _09: [3]u8, // 0x09 .. 0x0B
    dwItemFlags: u32, // 0x0C
    nStorePage: u8, // 0x10
    nBodyLoc: u8, // 0x11
    _12: [2]u8, // 0x12 .. 0x13
    nSocketedCount: u32, // 0x14
    _18: [0x68]u8, // padding up to 128 bytes
};

// D2GameStrc / D2ClientStrc verified field offsets (Game.exe 1.14d)
pub const OFFSET_GAME_HASH_KEY: usize = 0x00; // u32 TSHashTable key (GameCleanup ECX @ 0x0052E680)
pub const OFFSET_GAME_ID: usize = 0x28; // u16 wGameId (verified @ 0x0052E811 & 0x00530CED)
pub const OFFSET_GAME_EXPANSION: usize = 0x70; // u8 bExpansion != 0 -> LoD
pub const OFFSET_GAME_TYPE: usize = 0x74; // u32 dwGameType != 0 -> Ladder
pub const OFFSET_GAME_INFO_PTR: usize = 0x1D28; // ptr -> (+0x08 u32 & 0x0800 != 0 -> Hardcore)
pub const OFFSET_CLIENT_ID: usize = 0x00; // u32 dwClientId (ClientLeave EDX @ 0x00539E3B / 0x005385B3)
pub const OFFSET_CLIENT_FLAGS: usize = 0x0A; // u16 (& 0x0004 = HC, & 0x000C == 0x000C = HC dead)
pub const OFFSET_CLIENT_CHAR_NAME: usize = 0x0D; // [16]u8 (returned by 0x00538830 `lea eax, [ecx+0x0D]`)
pub const OFFSET_CLIENT_ACCOUNT_NAME: usize = 0x1D; // [50]u8

comptime {
    // Fixed-width ItemSaveData offsets verified on both 32-bit target and 64-bit host tests
    std.debug.assert(@offsetOf(ItemSaveData, "nClassId") == 0x00);
    std.debug.assert(@offsetOf(ItemSaveData, "nPosX") == 0x04);
    std.debug.assert(@offsetOf(ItemSaveData, "nPosY") == 0x06);
    std.debug.assert(@offsetOf(ItemSaveData, "nLocation") == 0x08);
    std.debug.assert(@offsetOf(ItemSaveData, "dwItemFlags") == 0x0C);
    std.debug.assert(@offsetOf(ItemSaveData, "nStorePage") == 0x10);
    std.debug.assert(@offsetOf(ItemSaveData, "nBodyLoc") == 0x11);
    std.debug.assert(@offsetOf(ItemSaveData, "nSocketedCount") == 0x14);

    if (@sizeOf(usize) == 4) {
        std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
        std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
        std.debug.assert(@offsetOf(UnitAny, "dwMode") == 0x10);
        std.debug.assert(@offsetOf(UnitAny, "pUnitData") == 0x14);
        std.debug.assert(@offsetOf(UnitAny, "pInventory") == 0x60);
        std.debug.assert(@offsetOf(UnitAny, "dwInteractUnitId") == 0x64);
        std.debug.assert(@offsetOf(UnitAny, "dwInteractType") == 0x68);
        std.debug.assert(@offsetOf(UnitAny, "bIsInteracting") == 0x6C);
        std.debug.assert(@offsetOf(PlayerData, "szName") == 0x00);
        std.debug.assert(@offsetOf(PlayerData, "pClient") == 0x9C);
        std.debug.assert(@offsetOf(Inventory, "pCursorItem") == 0x20);
        std.debug.assert(@offsetOf(ItemData, "dwItemFlags") == 0x18);
        std.debug.assert(@offsetOf(ItemData, "item_location") == 0x45);
        std.debug.assert(@offsetOf(ItemData, "bVariant") == 0x49);
        std.debug.assert(@offsetOf(ItemData, "szPlayerName") == 0x4A);
        std.debug.assert(@offsetOf(ItemData, "pOwnerInventory") == 0x5C);
        std.debug.assert(@offsetOf(ItemData, "pNextItem") == 0x64);
        std.debug.assert(@offsetOf(ObjectInteractEvent, "dwObjectTxtId") == 0x10);
    }
}

/// Pure predicate: stored top-level stash item (`dwType==4 && dwMode==0 && ItemData+0x45==4`).
pub fn isStashItemFields(unit_type: u32, unit_mode: u32, item_location: u8) bool {
    return unit_type == UNIT_TYPE_ITEM and unit_mode == ITEM_MODE_STORED and item_location == ITEM_LOC_STASH;
}

pub fn isStashItemUnit(p_item: *const UnitAny) bool {
    if (p_item.dwType != UNIT_TYPE_ITEM or p_item.dwMode != ITEM_MODE_STORED) return false;
    const raw_data = p_item.pUnitData orelse return false;
    if (@intFromPtr(raw_data) <= MIN_VALID_PTR) return false;
    const idata: *const ItemData = @ptrCast(@alignCast(raw_data));
    return idata.item_location == ITEM_LOC_STASH;
}

pub fn getItemData(p_item: *UnitAny) ?*ItemData {
    const raw = p_item.pUnitData orelse return null;
    if (@intFromPtr(raw) <= MIN_VALID_PTR) return null;
    return @ptrCast(@alignCast(raw));
}

pub fn getItemDataConst(p_item: *const UnitAny) ?*const ItemData {
    const raw = p_item.pUnitData orelse return null;
    if (@intFromPtr(raw) <= MIN_VALID_PTR) return null;
    return @ptrCast(@alignCast(raw));
}

pub fn readClientId(p_client: usize) u32 {
    if (p_client <= MIN_VALID_PTR) return 0;
    const ptr: *align(1) const u32 = @ptrFromInt(p_client + OFFSET_CLIENT_ID);
    return ptr.*;
}

pub fn readGameId(p_game: usize) u16 {
    if (p_game <= MIN_VALID_PTR) return 0;
    const ptr: *align(1) const u16 = @ptrFromInt(p_game + OFFSET_GAME_ID);
    return ptr.*;
}

pub fn readGameHashKey(p_game: usize) u32 {
    if (p_game <= MIN_VALID_PTR) return 0;
    const ptr: *align(1) const u32 = @ptrFromInt(p_game + OFFSET_GAME_HASH_KEY);
    return ptr.*;
}

pub fn getClientFromPlayer(p_player: usize) usize {
    if (p_player <= MIN_VALID_PTR) return 0;
    const unit: *const UnitAny = @ptrFromInt(p_player);
    const raw = unit.pUnitData orelse return 0;
    if (@intFromPtr(raw) <= MIN_VALID_PTR) return 0;
    const pdata: *const PlayerData = @ptrCast(@alignCast(raw));
    return if (pdata.pClient > MIN_VALID_PTR) pdata.pClient else 0;
}

pub fn getPlayerFromClient(p_client: usize) ?*UnitAny {
    if (p_client <= MIN_VALID_PTR) return null;
    const Fn = *const fn (usize, BOOL) callconv(.winapi) ?*UnitAny;
    const f: Fn = @ptrFromInt(ADDR_GET_PLAYER_FROM_CLIENT);
    return f(p_client, 1);
}

pub fn isGameExpansion(p_game: usize) bool {
    if (p_game <= MIN_VALID_PTR) return false;
    const b_exp: *align(1) const u8 = @ptrFromInt(p_game + OFFSET_GAME_EXPANSION);
    return session.isLodGame(b_exp.*);
}

pub fn isGameLadder(p_game: usize) bool {
    if (p_game <= MIN_VALID_PTR) return false;
    const dw_type: *align(1) const u32 = @ptrFromInt(p_game + OFFSET_GAME_TYPE);
    return dw_type.* != 0;
}

pub fn isGameHardcore(p_game: usize, p_client: usize) bool {
    var hc = false;
    if (p_game > MIN_VALID_PTR) {
        const p_info: *align(1) const usize = @ptrFromInt(p_game + OFFSET_GAME_INFO_PTR);
        if (p_info.* > MIN_VALID_PTR) {
            const flags: *align(1) const u32 = @ptrFromInt(p_info.* + 0x08);
            if ((flags.* & 0x0800) != 0) hc = true;
        }
    }
    if (!hc and p_client > MIN_VALID_PTR) {
        const cflags: *align(1) const u16 = @ptrFromInt(p_client + OFFSET_CLIENT_FLAGS);
        if ((cflags.* & 0x0004) != 0) hc = true;
    }
    return hc;
}

pub fn readClientFlags(p_client: usize) u16 {
    if (p_client <= MIN_VALID_PTR) return 0;
    const cflags: *align(1) const u16 = @ptrFromInt(p_client + OFFSET_CLIENT_FLAGS);
    return cflags.*;
}

pub fn readClientAccountRaw(p_client: usize) []const u8 {
    if (p_client <= MIN_VALID_PTR) return "";
    const ptr: [*]const u8 = @ptrFromInt(p_client + OFFSET_CLIENT_ACCOUNT_NAME);
    return ptr[0..session.MAX_ACCOUNT_LEN];
}

pub fn readClientCharNameRaw(p_client: usize, p_player: usize) []const u8 {
    if (p_client > MIN_VALID_PTR) {
        const ptr: [*]const u8 = @ptrFromInt(p_client + OFFSET_CLIENT_CHAR_NAME);
        if (ptr[0] != 0) return ptr[0..session.MAX_CHAR_NAME_LEN];
    }
    if (p_player > MIN_VALID_PTR) {
        const unit: *const UnitAny = @ptrFromInt(p_player);
        if (unit.pUnitData) |raw| {
            if (@intFromPtr(raw) > MIN_VALID_PTR) {
                const pdata: *const PlayerData = @ptrCast(@alignCast(raw));
                return pdata.szName[0..session.MAX_CHAR_NAME_LEN];
            }
        }
    }
    return "";
}

pub fn isPlayerInTown(p_player: usize) bool {
    if (p_player <= MIN_VALID_PTR) return false;
    const GetRoomFn = *const fn (usize) callconv(.winapi) ?*anyopaque;
    const IsTownFn = *const fn (*anyopaque) callconv(.winapi) BOOL;
    const getRoom: GetRoomFn = @ptrFromInt(ADDR_UNITS_GET_ROOM);
    const isTown: IsTownFn = @ptrFromInt(ADDR_DUNGEON_IS_TOWN);
    const room = getRoom(p_player) orelse return false;
    return isTown(room) != 0;
}

pub fn isPlayerStashInteractActive(p_player: usize) bool {
    if (p_player <= MIN_VALID_PTR) return false;
    const unit: *const UnitAny = @ptrFromInt(p_player);
    return unit.bIsInteracting != 0 and unit.dwInteractType == INTERACT_TYPE_OBJECT;
}

// ============================================================================
// Network Messaging (Packet 0x26)
// ============================================================================

pub fn encodePacket0x26(buf: *[256]u8, payload: []const u8, color: u8) []const u8 {
    @memset(buf, 0);
    buf[0] = 0x26;
    buf[1] = 0x04; // System chat message
    buf[2] = 0x00;
    buf[3] = 0x00;
    buf[8] = color;
    buf[9] = 0x00;
    buf[10] = 0x00; // Empty sender

    const max_len = @min(payload.len, 200);
    @memcpy(buf[11 .. 11 + max_len], payload[0..max_len]);
    buf[11 + max_len] = 0x00;
    return buf[0 .. 12 + max_len];
}

pub fn sendRawPacket(p_client: usize, packet: []const u8) void {
    if (p_client <= MIN_VALID_PTR or packet.len == 0) return;
    const args = [3]u32{
        @intCast(packet.len),
        @intFromPtr(packet.ptr),
        @intCast(p_client),
    };
    asm volatile (
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\movl 8(%[a]), %%edi
        \\movl $0x0053B280, %%eax
        \\call *%%eax
        :
        : [a] "r" (&args),
        : .{ .eax = true, .ecx = true, .edx = true, .edi = true, .memory = true }
    );
}

pub fn sendServerMessage(p_player: usize, msg: []const u8, color: u8) void {
    const p_client = getClientFromPlayer(p_player);
    if (p_client == 0) return;
    var buf: [256]u8 = undefined;
    const frame = encodePacket0x26(&buf, msg, color);
    sendRawPacket(p_client, frame);
}

// ============================================================================
// 1.14d Item Serialization, Hot-Swap & Save Engine Wrappers
// (STRICT: NEVER sends S2C 0x0A; uses 0x0055E000 for safe unload!)
// ============================================================================

/// 0x006313E0: `ITEMS_Serialize(pItem, pBuf, bufLen, bSaveHeader=1, bIncludeSocketed=1, bGamble=0) -> i32`
pub fn serializeItemGroup(p_item: *UnitAny, out_buf: []u8) ?[]const u8 {
    const Fn = *const fn (*UnitAny, [*]u8, u32, i32, i32, i32) callconv(.winapi) i32;
    const f: Fn = @ptrFromInt(ADDR_ITEMS_SERIALIZE);
    const n = f(p_item, out_buf.ptr, @intCast(out_buf.len), 1, 1, 0);
    if (n <= 0 or @as(usize, @intCast(n)) > out_buf.len) return null;
    return out_buf[0..@intCast(n)];
}

/// 0x0062E410: `ITEMS_Deserialize(pBuf, nMaxBytes, bSaveHeader=1, pOutSave) -> u32`
pub fn deserializeItemHeader(stream: []const u8, out_save: *ItemSaveData) bool {
    @memset(std.mem.asBytes(out_save), 0);
    out_save.nClassId = -1;
    const Fn = *const fn ([*]const u8, u32, i32, *ItemSaveData) callconv(.winapi) u32;
    const f: Fn = @ptrFromInt(ADDR_ITEMS_DESERIALIZE);
    _ = f(stream.ptr, @intCast(stream.len), 1, out_save);
    return out_save.nClassId >= 0;
}

/// 0x00558CB0: `ITEMS_ServerCreate`
/// ECX=pGame, EDX=0, stack=[pBuf, nMaxLen, bSaveHeader=1, pSave, &nConsumed, nVersion=0x60] (ret 24)
pub fn createServerItemFromStream(
    p_game: usize,
    stream: []const u8,
    save_data: *ItemSaveData,
    consumed_out: *u32,
) ?*UnitAny {
    consumed_out.* = 0;
    const args = [7]u32{
        D2_SAVE_VERSION,
        @intFromPtr(consumed_out),
        @intFromPtr(save_data),
        1, // bSaveHeader
        @intCast(stream.len),
        @intFromPtr(stream.ptr),
        @intCast(p_game),
    };
    const raw = asm volatile (
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\pushl 8(%[a])
        \\pushl 12(%[a])
        \\pushl 16(%[a])
        \\pushl 20(%[a])
        \\xorl %%edx, %%edx
        \\movl 24(%[a]), %%ecx
        \\movl $0x00558CB0, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw <= MIN_VALID_PTR) null else @ptrFromInt(raw);
}

/// 0x0055E000: `ITEMS_RemoveFromPlayer`
/// Unlinks item from player inventory, sends S2C 0x9D (action=0x05, flags=0x20) clearing client
/// grid & hover Tooltip `[0x007BCBF4]`, and frees unit. NEVER uses S2C 0x0A.
/// ESI = pPlayer, EDI = pItem, stack = [pGame] (ret 4).
pub fn removePlayerItem(p_game: usize, p_player: usize, p_item: *UnitAny) void {
    const args = [3]u32{
        @intCast(p_game),
        @intCast(p_player),
        @intFromPtr(p_item),
    };
    asm volatile (
        \\pushl %%esi
        \\pushl %%edi
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\pushl 8(%[a])
        \\popl %%edi
        \\popl %%esi
        \\movl $0x0055E000, %%eax
        \\call *%%eax
        \\popl %%edi
        \\popl %%esi
        :
        : [a] "r" (&args),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// 0x00557FD0: `ITEMS_RemoveAndFree` (silent unit free for rollback cleanup)
pub fn removeItemAndFree(p_game: usize, p_item: *UnitAny) void {
    const args = [2]u32{
        @intCast(p_game),
        @intFromPtr(p_item),
    };
    asm volatile (
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\popl %%edx
        \\popl %%ecx
        \\movl $0x00557FD0, %%eax
        \\call *%%eax
        :
        : [a] "r" (&args),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// 0x00624690: `UNITS_SetMode(__stdcall pUnit, mode)`
pub fn setUnitMode(p_unit: *UnitAny, mode: u32) void {
    const Fn = *const fn (*UnitAny, u32) callconv(.winapi) void;
    const f: Fn = @ptrFromInt(ADDR_SET_UNIT_MODE);
    f(p_unit, mode);
}

/// 0x00560200: `ITEMS_PutInInv` (silent placement into Stash at exact `(pos_x, pos_y)` with `bUpdateClient=0`).
/// Preserves any distinct item currently held on the player's cursor (`Inventory + 0x20`):
/// Verified at `0x00560359..0x0056035C` (`call 0x0063C180(pInv, NULL)`): `0x0063C180` checks
/// `[pInv+0x20]` and only runs `0x0063AAF0` (which clears cursor & unlinks `pOwnerInventory`)
/// when `[pInv+0x20] != NULL`. Temporarily clearing `[pInv+0x20]` before the call and restoring
/// it immediately afterward prevents `0x00560200` from destroying a player-held cursor item
/// during cross-page item transport.
pub fn putItemInStashSilent(
    p_game: usize,
    p_player: usize,
    p_item: *UnitAny,
    pos_x: u32,
    pos_y: u32,
) bool {
    if (p_player <= MIN_VALID_PTR) return false;
    if (getItemData(p_item)) |idata| {
        idata.item_location = ITEM_LOC_STASH;
    } else {
        return false;
    }
    setUnitMode(p_item, ITEM_MODE_CURSOR);

    const player: *UnitAny = @ptrFromInt(p_player);
    const inv = player.pInventory;
    const saved_cursor: ?*UnitAny = if (inv) |iv| iv.pCursorItem else null;
    const preserve_cursor = saved_cursor != null and saved_cursor.? != p_item;
    if (preserve_cursor) {
        inv.?.pCursorItem = null;
    }
    defer {
        if (preserve_cursor) {
            inv.?.pCursorItem = saved_cursor;
        }
    }

    const args = [5]u32{
        pos_y,
        pos_x,
        p_item.dwUnitId,
        @intCast(p_player),
        @intCast(p_game),
    };
    const ret = asm volatile (
        \\pushl $0             // pTargetInv = null (player inventory)
        \\pushl $0             // bUpdateClient = 0 (batch send S2C 0x9C after Phase 2)
        \\pushl $0             // bAutoFindSlot = 0 (exact x, y coordinates)
        \\pushl (%[a])         // nPosY
        \\pushl 4(%[a])        // nPosX
        \\pushl 8(%[a])        // dwItemGuid
        \\pushl 12(%[a])       // pPlayer
        \\pushl 16(%[a])       // pGame
        \\movl $0x55b, %%edx
        \\movl $0x6e11d8, %%ecx
        \\movl $0x00560200, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> u32),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return ret != 0;
}

/// 0x00562660: `ITEMS_SocketAttach`
/// Verified against Game.exe 1.14d @ `0x00562668..0x005627E3`:
/// - `ECX = pGame`, `EDX = pPlayer`
/// - Stack args (ret 0x1C / 28 bytes):
///   `[childGuid, parentGuid, &outRes, 0, bClearCursor=0, bCheckParentMode=0, 0]`
/// - Note: caller MUST set `child->dwMode = 4` (`ITEM_MODE_CURSOR`) prior to calling
///   (checked at `0x005626E4: cmp dword ptr [edi+0x10], 4`).
/// - `arg5 = 0` ensures `0x005627CB..0x005627DE` NEVER clears the player's live cursor item!
pub fn attachSocketedItem(
    p_game: usize,
    p_player: usize,
    parent_guid: u32,
    child_guid: u32,
) bool {
    var out_res: u32 = 0;
    const args = [5]u32{
        @intFromPtr(&out_res),
        parent_guid,
        child_guid,
        @intCast(p_player),
        @intCast(p_game),
    };
    const ret = asm volatile (
        \\pushl $0             // arg7 = 0
        \\pushl $0             // arg6 = 0 (skip parent dwMode restriction)
        \\pushl $0             // arg5 = 0 (DO NOT clear player cursor item!)
        \\pushl $0             // arg4 = 0
        \\pushl (%[a])         // arg3 = &out_res
        \\pushl 4(%[a])        // arg2 = parentGuid
        \\pushl 8(%[a])        // arg1 = childGuid
        \\movl 12(%[a]), %%edx // EDX = pPlayer
        \\movl 16(%[a]), %%ecx // ECX = pGame
        \\movl $0x00562660, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> u32),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return ret != 0;
}

/// 0x0062BED0: `ITEMS_RecalcRuneword(__stdcall pItem)`
pub fn recalculateItemRuneword(p_item: *UnitAny) void {
    const Fn = *const fn (*UnitAny) callconv(.winapi) void;
    const f: Fn = @ptrFromInt(ADDR_ITEMS_RECALC_RUNEWORD);
    f(p_item);
}

/// 0x0053ED50: `SEND_ItemAdd` — sends S2C 0x9C action=0x04 (+ socketed 0x9D action=0x13 automatically)
pub fn sendItemAddPacket(p_player: usize, p_item: *UnitAny) void {
    const p_client = getClientFromPlayer(p_player);
    if (p_client == 0) return;

    const args = [3]u32{
        @intFromPtr(p_item),
        @intCast(p_client),
        @intCast(p_player),
    };
    asm volatile (
        \\pushl $0
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\pushl 8(%[a])
        \\popl %%edx
        \\popl %%ecx
        \\movl $0x0053ED50, %%eax
        \\call *%%eax
        :
        : [a] "r" (&args),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Read 1.14d unchanged-save skip counter at `0x00883D6C`.
pub inline fn readSaveUnchangedCounter() u32 {
    return @as(*align(1) const volatile u32, @ptrFromInt(ADDR_SAVE_UNCHANGED_COUNTER)).*;
}

/// Interpret `SAVE_SavePlayer (0x00532400)` outcome cleanly:
/// - `ret != 0`: new `.d2s` bytes were serialized and dispatched to realm/disk.
/// - `ret == 0` with `unchanged_after != unchanged_before`: Blizzard's `0x00532155..0x00532193`
///   byte-comparison proved `.d2s` is already identical to the persisted snapshot (no-op success).
/// - `ret == 0` with counter unchanged: genuine failure (e.g. `0x7310CC == 0` or `D2S_SPLICE_ERR`).
pub fn isSavePlayerSuccess(ret: u32, unchanged_before: u32, unchanged_after: u32) bool {
    return ret != 0 or unchanged_after != unchanged_before;
}

/// 0x00532400: `SAVE_SavePlayer`
/// Verified against Game.exe 1.14d callers (`0x0052C92D..0x0052C93B`, `0x0052EA28..0x0052EA38`,
/// `0x0057FD77..0x0057FD83`) and `0x00538830` (`lea eax, [ecx+0x0D]`):
/// `ECX = pGame`, `EDX = pPlayer`, `stack = [szCharName (pClient + 0x0D), bFlag=0]` (`ret 8`).
/// Always invoke with `sess.in_internal_save = true` reentrancy guard!
pub fn invokeSavePlayer(p_game: usize, p_player: usize) bool {
    const p_client = getClientFromPlayer(p_player);
    if (p_game <= MIN_VALID_PTR or p_player <= MIN_VALID_PTR or p_client == 0) return false;

    const unchanged_before = readSaveUnchangedCounter();
    const p_char_name = p_client + OFFSET_CLIENT_CHAR_NAME;
    const args = [3]u32{
        @intCast(p_char_name),
        @intCast(p_player),
        @intCast(p_game),
    };
    const ret = asm volatile (
        \\pushl $0
        \\pushl (%[a])         // arg1 = szCharName (pClient + 0x0D)
        \\movl 4(%[a]), %%edx  // EDX = pPlayer
        \\movl 8(%[a]), %%ecx  // ECX = pGame
        \\movl $0x00532400, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> u32),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    const unchanged_after = readSaveUnchangedCounter();
    return isSavePlayerSuccess(ret, unchanged_before, unchanged_after);
}

test "isSavePlayerSuccess treats unchanged-save skip counter increment as success while failing closed on real errors" {
    try std.testing.expect(isSavePlayerSuccess(1, 10, 10));
    try std.testing.expect(isSavePlayerSuccess(0, 10, 11));
    try std.testing.expect(isSavePlayerSuccess(0, 0xFFFF_FFFF, 0));
    try std.testing.expect(!isSavePlayerSuccess(0, 10, 10));
}

test "ItemSaveData layout matches Game.exe 0x0062AE20 offsets" {
    try std.testing.expectEqual(@as(usize, 0x00), @offsetOf(ItemSaveData, "nClassId"));
    try std.testing.expectEqual(@as(usize, 0x04), @offsetOf(ItemSaveData, "nPosX"));
    try std.testing.expectEqual(@as(usize, 0x06), @offsetOf(ItemSaveData, "nPosY"));
    try std.testing.expectEqual(@as(usize, 0x08), @offsetOf(ItemSaveData, "nLocation"));
    try std.testing.expectEqual(@as(usize, 0x0C), @offsetOf(ItemSaveData, "dwItemFlags"));
    try std.testing.expectEqual(@as(usize, 0x10), @offsetOf(ItemSaveData, "nStorePage"));
    try std.testing.expectEqual(@as(usize, 0x11), @offsetOf(ItemSaveData, "nBodyLoc"));
    try std.testing.expectEqual(@as(usize, 0x14), @offsetOf(ItemSaveData, "nSocketedCount"));
}
