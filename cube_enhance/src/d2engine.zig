const std = @import("std");
const win = std.os.windows;

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

pub const UnitAny = extern struct {
    dwType: DWORD, // 0x00 (0=player, 1=monster/npc, 4=item)
    dwTxtFileNo: DWORD, // 0x04 (class ID)
    pMemPool: ?*anyopaque, // 0x08 (memory pool pointer)
    dwUnitId: DWORD, // 0x0C (GUID)
    dwMode: DWORD, // 0x10
    pUnitData: ?*anyopaque, // 0x14 (if type==4 -> ItemData, if type==0 -> PlayerData)
    dwAct: DWORD, // 0x18
    pAct: ?*anyopaque, // 0x1C
    dwSeed: [2]DWORD, // 0x20
    _28: DWORD, // 0x28
    pPath: ?*anyopaque, // 0x2C
    _30: [5]DWORD, // 0x30
    pStats: ?*anyopaque, // 0x44
    _48: [6]DWORD, // 0x48 (0x5C is pStatList on 1.14d)
    pInventory: ?*Inventory, // 0x60
    _64: [6]DWORD, // 0x64
    pTimerArgs: ?*anyopaque, // 0x7C
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00 (Character name, null-terminated)
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: usize, // 0x9C (D2ClientStrc* handle; +0x1D is szAccountName)

    comptime {
        std.debug.assert(@offsetOf(PlayerData, "szName") == 0x00);
        std.debug.assert(@offsetOf(PlayerData, "pClient") == 0x9C);
    }
};

pub const OFFSET_CLIENT_ACCOUNT_NAME: usize = 0x1D;

pub const StatEntry = extern struct {
    param: WORD, // 0x00
    statId: WORD, // 0x02
    value: i32, // 0x04
};

pub const StatList = extern struct {
    pMemPool: ?*anyopaque, // 0x00
    _04: DWORD, // 0x04
    unitType: DWORD, // 0x08
    unitId: DWORD, // 0x0C
    dwFlags: DWORD, // 0x10 (0x40 = base properties list)
    nState: DWORD, // 0x14 (0 = base)
    _18: [3]DWORD, // 0x18..0x23
    pStatArray: ?[*]StatEntry, // 0x24
    wStatCount: i16, // 0x28
    wStatCapacity: i16, // 0x2A
    pNextStatList: ?*anyopaque, // 0x2C
    _30: DWORD, // 0x30
    pParentList: ?*anyopaque, // 0x34
};

pub const Inventory = extern struct {
    dwSignature: DWORD, // 0x00 (0x1020304)
    bGame1C: ?*anyopaque, // 0x04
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
    dwQuality: DWORD, // 0x00 (7 = Unique, 6 = Rare, 5 = Set, 4 = Magic, etc.)
    dwSeed: [2]DWORD, // 0x04
    nPlayerGUID: DWORD, // 0x0C
    nModSeed: DWORD, // 0x10
    eItemCmd: DWORD, // 0x14
    dwItemFlags: DWORD, // 0x18 (0x10=identified, 0x100=personalized, 0x800=socketed, 0x400000=ethereal)
    _1C: [2]DWORD, // 0x1C
    dwActionStamp: DWORD, // 0x24
    dwFileIndex: DWORD, // 0x28 (UniqueItems.txt row index if Unique)
    dwItemLevel: DWORD, // 0x2C (ilvl)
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
    szPlayerName: [16]u8, // 0x4A (Personalized name string)
    wRuneWordIndex: WORD, // 0x5A
    pOwnerInventory: ?*Inventory, // 0x5C
    pPrevItem: ?*UnitAny, // 0x60
    pNextItem: ?*UnitAny, // 0x64
    game_location: BYTE, // 0x68
    node_page: BYTE, // 0x69
    _6A: WORD, // 0x6A
    pPrevItemInPage: ?*UnitAny, // 0x6C
    pNextItemInPage: ?*UnitAny, // 0x70

    comptime {
        std.debug.assert(@offsetOf(ItemData, "dwItemFlags") == 0x18);
        std.debug.assert(@offsetOf(ItemData, "dwFileIndex") == 0x28);
        std.debug.assert(@offsetOf(ItemData, "dwItemLevel") == 0x2C);
        std.debug.assert(@offsetOf(ItemData, "item_location") == 0x45);
        std.debug.assert(@offsetOf(ItemData, "szPlayerName") == 0x4A);
        std.debug.assert(@offsetOf(ItemData, "pOwnerInventory") == 0x5C);
        std.debug.assert(@offsetOf(ItemData, "pNextItem") == 0x64);
    }
};

pub const ItemGenerationData = extern struct {
    pUnit: ?*UnitAny, // 0x00
    pNext: ?*anyopaque, // 0x04
    pGame: ?*anyopaque, // 0x08
    nItemLevel: i32, // 0x0C
    field_0x10: DWORD, // 0x10
    nItemClassId: i32, // 0x14
    dwMode: i32, // 0x18
    nPosX: i32, // 0x1C
    nPosY: i32, // 0x20
    pDrlgRoom: ?*anyopaque, // 0x24
    usually_one: i16, // 0x28
    wItemFormat: WORD, // 0x2A
    somethingCustom: BOOL, // 0x2C
    eQuality: DWORD, // 0x30 (7 = Unique)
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
    _68: [24]u8, // 0x68 .. 0x7F
    nFlags: DWORD, // 0x80

    comptime {
        std.debug.assert(@sizeOf(ItemGenerationData) == 0x84);
        std.debug.assert(@offsetOf(ItemGenerationData, "nItemClassId") == 0x14);
        std.debug.assert(@offsetOf(ItemGenerationData, "dwFileIndex") == 0x40);
        std.debug.assert(@offsetOf(ItemGenerationData, "eItemFlag") == 0x44);
        std.debug.assert(@offsetOf(ItemGenerationData, "szCustomName") == 0x58);
    }
};

pub const ITEMFLAG_IDENTIFIED: u32 = 0x00000010;
pub const ITEMFLAG_PERSONALIZED: u32 = 0x00000100;
pub const ITEMFLAG_SOCKETED: u32 = 0x00000800;
pub const ITEMFLAG_ETHEREAL: u32 = 0x00400000;

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

/// Memory addresses in 1.14d Game.exe (inline-asm literal targets noted beside their wrappers)
pub const ADDR_PACKET_TABLE_0x4F: usize = 0x006E0F90;
pub const ADDR_ORIG_SCMD_0x4F: usize = 0x0054C7C0;
const ADDR_GET_ITEM_TEXT: usize = 0x006335F0;
const ADDR_GET_UNIT_STAT: usize = 0x00625480;
const ADDR_SET_UNIT_STAT: usize = 0x00627260;
const ADDR_SET_ITEM_SOCKETS: usize = 0x0062BE00;
const ADDR_ADD_SOCKET_ITEM: usize = 0x0063B210;
const ADDR_SET_UNIT_MODE: usize = 0x00624690;
const ADDR_RECALCULATE_ITEM: usize = 0x0062BED0;
const ADDR_CREATE_INVENTORY: usize = 0x0063ABD0;
const ADDR_UNIQUE_ITEMS_TABLE: usize = 0x0096C854;
const ADDR_UNIQUE_ITEMS_COUNT: usize = 0x0096C858;
const ADDR_GET_ITEM_TYPE: usize = 0x00628700;
const ADDR_STATLIST_GET_STATLIST: usize = 0x006257D0;
const ADDR_STATLIST_ALLOC: usize = 0x006251F0;
const ADDR_STATLIST_ATTACH: usize = 0x00626E10;
const ADDR_STATLIST_SET_STAT: usize = 0x00627150;

pub var g_next_cube_handler: usize = ADDR_ORIG_SCMD_0x4F;
var g_orig_cube_handler: usize = 0;
var g_installed_cube_handler: usize = 0;

// ============================================================================
// Pure Internal Seams (Host-Testable)
// ============================================================================

pub const PlayerIdentity = struct {
    account: []const u8 = "?",
    character: []const u8 = "?",
};

/// Extract null-terminated printable ASCII name into dst; returns "?" if empty or invalid.
pub fn sanitizeName(raw: []const u8, dst: []u8) []const u8 {
    var out_len: usize = 0;
    for (raw) |b| {
        if (b == 0) break;
        if (b < 0x20 or b >= 0x7F) break;
        if (out_len < dst.len) {
            dst[out_len] = b;
            out_len += 1;
        } else {
            break;
        }
    }
    return if (out_len > 0) dst[0..out_len] else "?";
}

/// Pure Packet 0x26 wire encoder per 1.14d client length parser (0x0052B98E).
/// Total length strictly equals 12 + min(payload.len, 200).
pub fn encodePacket0x26(buf: *[256]u8, payload: []const u8, color: u8) []const u8 {
    @memset(buf, 0);
    buf[0] = 0x26; // Opcode
    buf[1] = 0x04; // System Announcement
    buf[2] = 0x00; // Language (must be 0x00)
    buf[3] = 0x00;
    buf[8] = color;
    buf[9] = 0x00;
    buf[10] = 0x00; // Empty sender terminator

    const max_len = @min(payload.len, 200);
    @memcpy(buf[11 .. 11 + max_len], payload[0..max_len]);
    buf[11 + max_len] = 0x00;

    return buf[0 .. 12 + max_len];
}

/// Pure lookup on a slice of StatEntry with exact (statId, param) matching.
/// Never treats param == 0 as a wildcard (so Amazon class/tab skills with param 0 never collide).
pub fn findStatInEntries(entries: []const StatEntry, statId: u16, param: u16) ?i32 {
    for (entries) |entry| {
        if (entry.statId == statId and entry.param == param) {
            return entry.value;
        }
    }
    return null;
}

/// Read exact (statId, param) stat value from a raw StatList (typically the 0x40 base properties list).
pub fn getStatListStat(pRawList: *anyopaque, statId: u16, param: u16) ?i32 {
    if (@intFromPtr(pRawList) <= 0x10000) return null;
    const pStatList: *const StatList = @ptrCast(@alignCast(pRawList));
    const entries = pStatList.pStatArray orelse return null;
    if (@intFromPtr(entries) <= 0x10000) return null;
    const count: usize = if (pStatList.wStatCount > 0) @intCast(pStatList.wStatCount) else 0;
    return findStatInEntries(entries[0..count], statId, param);
}

// ============================================================================
// Hook Installation & Teardown
// ============================================================================

/// Hook Packet 0x4F by updating the C2S jump table entry (chainable with prior hooks).
pub fn hookPacket0x4F(new_handler: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: *usize = @ptrFromInt(ADDR_PACKET_TABLE_0x4F);

    if (VirtualProtect(target, @sizeOf(usize), PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const prev = target.*;
    if (prev > 0x10000) {
        g_next_cube_handler = prev;
        g_orig_cube_handler = prev;
    } else {
        g_next_cube_handler = ADDR_ORIG_SCMD_0x4F;
        g_orig_cube_handler = ADDR_ORIG_SCMD_0x4F;
    }
    const handler_addr = @intFromPtr(new_handler);
    target.* = handler_addr;
    g_installed_cube_handler = handler_addr;

    var dummy: u32 = 0;
    _ = VirtualProtect(target, @sizeOf(usize), old_protect, &dummy);
    return true;
}

/// Restore original Packet 0x4F jump table entry on DLL_PROCESS_DETACH ONLY if still at chain head.
pub fn unhookPacket0x4F() void {
    if (g_orig_cube_handler <= 0x10000 or g_installed_cube_handler <= 0x10000) return;
    var old_protect: u32 = 0;
    const target: *usize = @ptrFromInt(ADDR_PACKET_TABLE_0x4F);
    if (VirtualProtect(target, @sizeOf(usize), PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return;
    }
    if (target.* == g_installed_cube_handler) {
        target.* = g_orig_cube_handler;
    }
    var dummy: u32 = 0;
    _ = VirtualProtect(target, @sizeOf(usize), old_protect, &dummy);
    g_orig_cube_handler = 0;
    g_installed_cube_handler = 0;
}

// ============================================================================
// Player & Network Helpers
// ============================================================================

fn getClientPtr(pPlayer: usize) usize {
    if (pPlayer <= 0x10000) return 0;
    const pPlayerUnit: *const UnitAny = @ptrFromInt(pPlayer);
    const pDataRaw = pPlayerUnit.pUnitData orelse return 0;
    if (@intFromPtr(pDataRaw) <= 0x10000) return 0;
    const pPlrData: *const PlayerData = @ptrCast(@alignCast(pDataRaw));
    const pClient = pPlrData.pClient;
    return if (pClient > 0x10000) pClient else 0;
}

fn sendRawPacket(pClient: usize, packet: []const u8) void {
    if (pClient <= 0x10000 or packet.len == 0) return;
    const args = [3]u32{
        @intCast(packet.len),
        @intFromPtr(packet.ptr),
        pClient,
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

/// Safely extract player's account name and character name for audit logs.
pub fn getPlayerIdentity(pPlayer: usize, acc_buf: *[24]u8, char_buf: *[24]u8) PlayerIdentity {
    var id = PlayerIdentity{};
    if (pPlayer <= 0x10000) return id;

    const pPlayerUnit: *const UnitAny = @ptrFromInt(pPlayer);
    const pDataRaw = pPlayerUnit.pUnitData orelse return id;
    if (@intFromPtr(pDataRaw) <= 0x10000) return id;

    const pPlrData: *const PlayerData = @ptrCast(@alignCast(pDataRaw));
    id.character = sanitizeName(&pPlrData.szName, char_buf);

    if (pPlrData.pClient > 0x10000) {
        const acc_ptr: [*]const u8 = @ptrFromInt(pPlrData.pClient + OFFSET_CLIENT_ACCOUNT_NAME);
        id.account = sanitizeName(acc_ptr[0..24], acc_buf);
    }
    return id;
}

/// Send in-game server announcement message via Packet 0x26.
pub fn sendServerMessage(pPlayer: usize, msg: []const u8, color: u8) void {
    const pClient = getClientPtr(pPlayer);
    if (pClient == 0) return;

    var buf: [256]u8 = undefined;
    const frame = encodePacket0x26(&buf, msg, color);
    sendRawPacket(pClient, frame);
}

fn sendItemRemovePacket(pPlayer: *UnitAny, pItem: *UnitAny) void {
    const pClient = getClientPtr(@intFromPtr(pPlayer));
    if (pClient == 0) return;

    const buf = [6]u8{
        0x0A,
        0x04,
        @truncate(pItem.dwUnitId),
        @truncate(pItem.dwUnitId >> 8),
        @truncate(pItem.dwUnitId >> 16),
        @truncate(pItem.dwUnitId >> 24),
    };
    sendRawPacket(pClient, &buf);
}

fn sendItemAddPacket(pPlayer: *UnitAny, pItem: *UnitAny) void {
    const pClient = getClientPtr(@intFromPtr(pPlayer));
    if (pClient == 0) return;

    const args = [3]u32{
        @intFromPtr(pItem),
        pClient,
        @intFromPtr(pPlayer),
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

/// Seamlessly refresh modified item inside its container (Cube/Inventory) on client screen.
/// Sends Packet 0x0A (erase old unit) followed by Packet 0x9C Action 4 (re-add to container).
pub fn refreshItemClient(pPlayer: *UnitAny, pItem: *UnitAny) void {
    sendItemRemovePacket(pPlayer, pItem);
    sendItemAddPacket(pPlayer, pItem);
}

// ============================================================================
// Item & StatList Operations
// ============================================================================

/// Find an item in a player's inventory linked list by dwUnitId.
pub fn findPlayerItemByGuid(pPlayer: *UnitAny, unit_id: u32) ?*UnitAny {
    const pInv = pPlayer.pInventory orelse return null;
    var curr = pInv.pFirstItem;
    var safety: usize = 0;
    while (curr) |item| : (safety += 1) {
        if (safety > 512) break;
        if (item.dwType == 4 and item.dwUnitId == unit_id) {
            return item;
        }
        if (item.pUnitData) |data| {
            if (@intFromPtr(data) <= 0x10000) break;
            const idata: *ItemData = @ptrCast(@alignCast(data));
            curr = idata.pNextItem;
        } else {
            break;
        }
    }
    return null;
}

/// Sum a specific root stat across all gems/runes/jewels socketed inside `pItem`.
pub fn sumSocketedItemsStat(pItem: *UnitAny, statId: u32, subStat: u32) i32 {
    const itemInv = pItem.pInventory orelse return 0;
    var total: i32 = 0;
    var curr = itemInv.pFirstItem;
    var safety: usize = 0;
    while (curr) |gem| : (safety += 1) {
        if (safety > 16) break;
        total += @as(i32, @bitCast(getUnitStat(gem, statId, subStat)));
        if (gem.pUnitData) |data| {
            if (@intFromPtr(data) <= 0x10000) break;
            const gData: *ItemData = @ptrCast(@alignCast(data));
            curr = gData.pNextItem;
        } else {
            break;
        }
    }
    return total;
}

/// Remove and free an item unit: ECX=pGame, EDX=pItem
pub fn removeItemAndFree(pGame: ?*anyopaque, pItem: *UnitAny) void {
    const args = [2]u32{
        @intFromPtr(pGame),
        @intFromPtr(pItem),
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

/// Spawn item using Blizzard's ItemGenerationData: ECX=pGame, EDX=&genCtx, stack: 1
pub fn spawnItemWithStruct(pGame: ?*anyopaque, genCtx: *ItemGenerationData) ?*UnitAny {
    const args = [2]u32{
        @intFromPtr(pGame),
        @intFromPtr(genCtx),
    };
    const raw = asm volatile (
        \\pushl $1
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\popl %%edx
        \\popl %%ecx
        \\movl $0x00558D90, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw <= 0x10000) null else @ptrFromInt(raw);
}

/// Get 4-byte packed item code from ItemTxt table record offset 0x80
pub fn getItemCode(classId: u32) u32 {
    const GetItemTxtFn = *const fn (u32) callconv(.winapi) ?*anyopaque;
    const getTxt: GetItemTxtFn = @ptrFromInt(ADDR_GET_ITEM_TEXT);
    if (getTxt(classId)) |raw_txt| {
        if (@intFromPtr(raw_txt) <= 0x10000) return 0;
        const p: *align(1) const u32 = @ptrCast(@as([*]const u8, @ptrCast(raw_txt)) + 0x80);
        return p.*;
    }
    return 0;
}

/// Get item type ID (row in ItemTypes.txt) from ItemTxt record offset 0x11E (stdcall)
pub fn getItemType(classId: u32) i16 {
    const Fn = *const fn (u32) callconv(.winapi) i16;
    const ptr: Fn = @ptrFromInt(ADDR_GET_ITEM_TYPE);
    return ptr(classId);
}

/// Set item inventory page (3 = Cube) directly
pub fn setItemPage(pItem: *UnitAny, page: u8) void {
    const pData = pItem.pUnitData orelse return;
    if (@intFromPtr(pData) <= 0x10000) return;
    const pItemData: *ItemData = @ptrCast(@alignCast(pData));
    pItemData.item_location = page;
}

/// Insert item into player inventory / cube and sync network packet to client
pub fn insertItemToInventory(pGame: ?*anyopaque, pPlayer: ?*UnitAny, itemGuid: u32) u32 {
    const args = [3]u32{
        itemGuid,
        @intFromPtr(pPlayer),
        @intFromPtr(pGame),
    };
    const ret = asm volatile (
        \\pushl $0
        \\pushl $1
        \\pushl $1
        \\pushl $0
        \\pushl $0
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\pushl 8(%[a])
        \\movl $0x55b, %%edx
        \\movl $0x6e11d8, %%ecx
        \\movl $0x00560200, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> u32),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return ret;
}

/// Emergency fallback: drop item on ground near player (ECX=pGame, EDX=pItem @ 0x00555600)
pub fn dropItemToGround(pGame: ?*anyopaque, pItem: *UnitAny) void {
    const args = [2]u32{
        @intFromPtr(pGame),
        @intFromPtr(pItem),
    };
    asm volatile (
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\popl %%edx
        \\popl %%ecx
        \\movl $0x00555600, %%eax
        \\call *%%eax
        :
        : [a] "r" (&args),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Play cube sound: ECX=pPlayer, EDX=4, stack=[pPlayer]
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

/// Get unit stat: stdcall(pUnit, statId, subStat) -> u32
pub fn getUnitStat(pUnit: ?*UnitAny, statId: u32, subStat: u32) u32 {
    const Fn = *const fn (?*UnitAny, DWORD, DWORD) callconv(.winapi) DWORD;
    const ptr: Fn = @ptrFromInt(ADDR_GET_UNIT_STAT);
    return ptr(pUnit, statId, subStat);
}

/// Set unit stat: stdcall(pUnit, statId, value, param)
pub fn setUnitStat(pUnit: *UnitAny, statId: u32, value: u32, param: u32) void {
    const Fn = *const fn (*UnitAny, DWORD, DWORD, DWORD) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_SET_UNIT_STAT);
    ptr(pUnit, statId, value, param);
}

fn getStatList(pUnit: *UnitAny, nState: u32, dwFlags: u32) ?*anyopaque {
    const Fn = *const fn (*UnitAny, DWORD, DWORD) callconv(.winapi) ?*anyopaque;
    const ptr: Fn = @ptrFromInt(ADDR_STATLIST_GET_STATLIST);
    return ptr(pUnit, nState, dwFlags);
}

fn allocStatList(pMemPool: ?*anyopaque, dwFlags: u32, nState: u32, unitType: u32, unitId: u32) ?*anyopaque {
    const Fn = *const fn (?*anyopaque, DWORD, DWORD, DWORD, DWORD) callconv(.winapi) ?*anyopaque;
    const ptr: Fn = @ptrFromInt(ADDR_STATLIST_ALLOC);
    return ptr(pMemPool, dwFlags, nState, unitType, unitId);
}

fn attachStatList(pUnit: *UnitAny, pStatList: *anyopaque, bUpdate: u32) void {
    const Fn = *const fn (*UnitAny, *anyopaque, DWORD) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_STATLIST_ATTACH);
    ptr(pUnit, pStatList, bUpdate);
}

/// Set stat on a specific StatList: stdcall(pStatList, statId, value, param) -> void
pub fn setStatListStat(pStatList: *anyopaque, statId: u32, value: u32, param: u32) void {
    const Fn = *const fn (*anyopaque, DWORD, DWORD, DWORD) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_STATLIST_SET_STAT);
    ptr(pStatList, statId, value, param);
}

/// Ensure the item has its base properties StatList (flags 0x40).
/// This StatList is serialized by 0x006313E0 for Packet 0x9C tooltips and .d2s saves.
pub fn ensureItemStatList0x40(pItem: *UnitAny) ?*anyopaque {
    if (getStatList(pItem, 0, 0x40)) |pList| {
        return pList;
    }
    const pMemPool = pItem.pMemPool orelse return null;
    const pNewList = allocStatList(pMemPool, 0x40, 0, pItem.dwType, pItem.dwUnitId) orelse return null;
    attachStatList(pItem, pNewList, 1);
    return pNewList;
}

/// Set item aura (Stat 151) atomically across 0x40 child StatList and root StatList.
/// Returns false if the 0x40 StatList cannot be obtained (caller MUST NOT consume catalysts).
pub fn setItemAura(pItem: *UnitAny, skill_id: u32, level: u32) bool {
    const pRawList = ensureItemStatList0x40(pItem) orelse return false;

    // Clear existing Stat 151 entries on 0x40 & root to prevent duplicates when re-enchanting
    const pStatList: *StatList = @ptrCast(@alignCast(pRawList));
    var old_params: [8]u16 = undefined;
    var old_count: usize = 0;
    if (pStatList.pStatArray) |entries| {
        if (@intFromPtr(entries) > 0x10000) {
            const count: usize = if (pStatList.wStatCount > 0) @intCast(pStatList.wStatCount) else 0;
            for (0..count) |i| {
                if (entries[i].statId == 151 and old_count < old_params.len) {
                    old_params[old_count] = entries[i].param;
                    old_count += 1;
                }
            }
        }
    }
    for (old_params[0..old_count]) |old_param| {
        setStatListStat(pRawList, 151, 0, old_param);
        setUnitStat(pItem, 151, 0, old_param);
    }

    setStatListStat(pRawList, 151, level, skill_id);
    setUnitStat(pItem, 151, level, skill_id);

    if (pItem.pUnitData) |pData| {
        if (@intFromPtr(pData) > 0x10000) {
            const pItemData: *ItemData = @ptrCast(@alignCast(pData));
            pItemData.dwItemFlags |= ITEMFLAG_IDENTIFIED;
        }
    }

    return true;
}

/// Pure signed-safe stat delta application: interprets raw DWORD stat bits as i32
/// via @bitCast so negative root stats never trigger ReleaseSafe @intCast panics.
pub fn applySignedStatDelta(cur_raw: u32, diff: i32) u32 {
    const cur_signed: i32 = @bitCast(cur_raw);
    const updated: i32 = cur_signed +| diff;
    return @bitCast(updated);
}

/// Apply an additive delta to a single stat across both 0x40 child StatList and root StatList.
/// Preserves bonuses from socketed gems/jewels on root StatList and handles negative stats safely.
pub fn addItemStatDelta(pItem: *UnitAny, pRawList0x40: *anyopaque, statId: u16, param: u16, diff: i32) void {
    const cur_0x40 = getStatListStat(pRawList0x40, statId, param) orelse 0;
    const new_0x40: u32 = @bitCast(cur_0x40 +| diff);
    setStatListStat(pRawList0x40, statId, new_0x40, param);

    const new_root = applySignedStatDelta(getUnitStat(pItem, statId, param), diff);
    setUnitStat(pItem, statId, new_root, param);
}

/// Set item sockets: stdcall(pItem, nSockets)
pub fn setItemSockets(pItem: *UnitAny, nSockets: u32) void {
    const Fn = *const fn (*UnitAny, DWORD) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_SET_ITEM_SOCKETS);
    ptr(pItem, nSockets);
}

/// Add socket item into socket container: stdcall(pInventory, pSocketItem, 1) -> u32
pub fn addSocketItem(pInventory: ?*anyopaque, pSocketItem: *UnitAny) u32 {
    const Fn = *const fn (?*anyopaque, *UnitAny, DWORD) callconv(.winapi) u32;
    const ptr: Fn = @ptrFromInt(ADDR_ADD_SOCKET_ITEM);
    return ptr(pInventory, pSocketItem, 1);
}

/// Add stats from socketed item to target item: ECX=pGame, EDX=pSocketItem, stack=[pTargetItem, 0]
pub fn addStatsFromSocketItem(pGame: ?*anyopaque, pSocketItem: *UnitAny, pTargetItem: *UnitAny) void {
    const args = [3]u32{
        @intFromPtr(pTargetItem),
        @intFromPtr(pGame),
        @intFromPtr(pSocketItem),
    };
    asm volatile (
        \\pushl $0
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\pushl 8(%[a])
        \\popl %%edx
        \\popl %%ecx
        \\movl $0x0055C2C0, %%eax
        \\call *%%eax
        :
        : [a] "r" (&args),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Set unit mode: stdcall(pUnit, mode)
pub fn setUnitMode(pUnit: *UnitAny, mode: u32) void {
    const Fn = *const fn (*UnitAny, DWORD) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_SET_UNIT_MODE);
    ptr(pUnit, mode);
}

/// Create and attach Inventory to a Unit: stdcall(pMemPool, pOwnerUnit) -> ?*Inventory
pub fn createInventory(pMemPool: ?*anyopaque, pOwner: *UnitAny) ?*Inventory {
    const Fn = *const fn (?*anyopaque, *UnitAny) callconv(.winapi) ?*Inventory;
    const ptr: Fn = @ptrFromInt(ADDR_CREATE_INVENTORY);
    return ptr(pMemPool, pOwner);
}

/// Safely remove item from player inventory, notify client (Packet 0x9D), and free item unit
/// ESI = pPlayer, EDI = pItem, stack = [pGame] (ret 4)
/// NOTE: Reads all 3 arguments via a single stack-array pointer and pushes them BEFORE
/// modifying ESI/EDI, preventing both LLVM register exhaustion and register-aliasing clobbers.
pub fn removePlayerItem(pGame: ?*anyopaque, pPlayer: *UnitAny, pItem: *UnitAny) void {
    const args = [3]u32{
        @intFromPtr(pGame),
        @intFromPtr(pPlayer),
        @intFromPtr(pItem),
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

/// Recalculate item stats / requirements: stdcall(pItem)
pub fn recalculateItem(pItem: *UnitAny) void {
    const Fn = *const fn (*UnitAny) callconv(.winapi) void;
    const ptr: Fn = @ptrFromInt(ADDR_RECALCULATE_ITEM);
    ptr(pItem);
}

/// Get Unique item name string by dwFileIndex from the engine's data table
pub fn getUniqueItemName(fileIndex: u32) ?[:0]const u8 {
    const pTable: *const usize = @ptrFromInt(ADDR_UNIQUE_ITEMS_TABLE);
    const pCount: *const u32 = @ptrFromInt(ADDR_UNIQUE_ITEMS_COUNT);
    if (pTable.* <= 0x10000 or fileIndex >= pCount.*) return null;

    const record_addr = pTable.* + fileIndex * 0x14C;
    const name_ptr: [*:0]const u8 = @ptrFromInt(record_addr + 2);

    const len = std.mem.indexOfScalar(u8, name_ptr[0..32], 0) orelse return null;
    if (len == 0) return null;
    return name_ptr[0..len :0];
}

test "encodePacket0x26 matches 1.14d byte-level contract" {
    var buf: [256]u8 = undefined;
    const frame = encodePacket0x26(&buf, "Hello", 0x02);
    try std.testing.expectEqual(@as(usize, 17), frame.len); // 12 + 5
    try std.testing.expectEqual(@as(u8, 0x26), frame[0]);
    try std.testing.expectEqual(@as(u8, 0x04), frame[1]);
    try std.testing.expectEqual(@as(u8, 0x00), frame[2]);
    try std.testing.expectEqual(@as(u8, 0x02), frame[8]);
    try std.testing.expectEqual(@as(u8, 0x00), frame[10]);
    try std.testing.expectEqualStrings("Hello", frame[11..16]);
    try std.testing.expectEqual(@as(u8, 0x00), frame[16]);
}

test "sanitizeName extracts printable ASCII and rejects control bytes" {
    var dst: [16]u8 = undefined;
    try std.testing.expectEqualStrings("cfw_GM", sanitizeName("cfw_GM\x00junk", &dst));
    try std.testing.expectEqualStrings("?", sanitizeName("\x00\x00", &dst));
    try std.testing.expectEqualStrings("?", sanitizeName("\x01bad", &dst));
}

test "findStatInEntries uses exact (statId, param) match without param==0 wildcard" {
    const entries = [_]StatEntry{
        .{ .param = 1, .statId = 83, .value = 3 }, // +3 Sorceress Skills (param=1)
        .{ .param = 0, .statId = 39, .value = 25 }, // +25 Fire Res (param=0)
    };
    // Querying Amazon Skills (statId=83, param=0) MUST NOT match Sorceress Skills (param=1)
    try std.testing.expect(findStatInEntries(&entries, 83, 0) == null);
    try std.testing.expectEqual(@as(?i32, 3), findStatInEntries(&entries, 83, 1));
    try std.testing.expectEqual(@as(?i32, 25), findStatInEntries(&entries, 39, 0));
}

test "applySignedStatDelta handles negative raw stat bit patterns without panic" {
    const neg15: u32 = @bitCast(@as(i32, -15));
    const res1 = applySignedStatDelta(neg15, 5);
    try std.testing.expectEqual(@as(i32, -10), @as(i32, @bitCast(res1)));

    const pos20: u32 = 20;
    const res2 = applySignedStatDelta(pos20, 10);
    try std.testing.expectEqual(@as(i32, 30), @as(i32, @bitCast(res2)));
}
