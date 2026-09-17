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
    pUnitData: ?*anyopaque, // 0x14 (ItemData if type==4, PlayerData if type==0)
    dwAct: DWORD, // 0x18
    pAct: ?*anyopaque, // 0x1C
    dwSeed: [2]DWORD, // 0x20
    _28: DWORD, // 0x28
    pPath: ?*StaticPath, // 0x2C (Path / position)
    _30: [5]DWORD, // 0x30
    pStats: ?*anyopaque, // 0x44
    _48: [6]DWORD, // 0x48
    pInventory: ?*Inventory, // 0x60
    _64: [6]DWORD, // 0x64
    pTimerArgs: ?*anyopaque, // 0x7C
};

pub const StaticPath = extern struct {
    pRoom1: ?*anyopaque, // 0x00
    _04: [2]DWORD, // 0x04..0x0B
    xPos: DWORD, // 0x0C (Grid X)
    yPos: DWORD, // 0x10 (Grid Y)
};

pub const Inventory = extern struct {
    dwSignature: DWORD, // 0x00 (0x1020304)
    bGame1C: ?*anyopaque, // 0x04
    pOwner: ?*UnitAny, // 0x08
    pFirstItem: ?*UnitAny, // 0x0C
    pLastItem: ?*UnitAny, // 0x10
    _14: [2]DWORD, // 0x14
    dwLeftItemUid: DWORD, // 0x1C
    pCursorItem: ?*UnitAny, // 0x20 (item held on mouse cursor)
    dwOwnerId: DWORD, // 0x24
    dwItemCount: DWORD, // 0x28
};

pub const ItemData = extern struct {
    dwQuality: DWORD, // 0x00 (1=inferior, 2=normal, 4=magic, 5=set, 6=rare, 7=unique)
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
    wMagicPrefix: [3]WORD, // 0x38 (0x38..0x3E)
    wMagicSuffix: [3]WORD, // 0x3E (0x3E..0x44)
    body_location: BYTE, // 0x44 (Equipment slot: 1=Helm, 4=Right Hand, etc., 0=None)
    item_location: BYTE, // 0x45 (0=Container, 1=Equipped, 2=Belt, 3=Ground, 4=Cursor)
    _46: BYTE, // 0x46
    _47: BYTE, // 0x47
    bEarLevel: BYTE, // 0x48
    bVariant: BYTE, // 0x49
    szPlayerName: [16]u8, // 0x4A..0x5A
    wRuneWordIndex: WORD, // 0x5A..0x5C
    pOwnerInventory: ?*Inventory, // 0x5C..0x60
    pPrevItem: ?*UnitAny, // 0x60..0x64
    pNextItem: ?*UnitAny, // 0x64..0x68
    game_page: BYTE, // 0x68 (page + 1: 1=Inventory, 4=Cube, 5=Stash)
    node_page: BYTE, // 0x69 (1=Grid container)
    _6A: WORD, // 0x6A..0x6C
    pPrevItemInPage: ?*UnitAny, // 0x6C..0x70
    pNextItemInPage: ?*UnitAny, // 0x70..0x74
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00 (Character name)
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: usize, // 0x9C (Client handle)
};

pub const D2GameStrc = extern struct {
    _00: [0x1C]u8,
    pMemoryPool: ?*anyopaque, // 0x1C
};

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;
extern "kernel32" fn CreateFileA(
    lpFileName: [*:0]const u8,
    dwDesiredAccess: u32,
    dwShareMode: u32,
    lpSecurityAttributes: ?*anyopaque,
    dwCreationDisposition: u32,
    dwFlagsAndAttributes: u32,
    hTemplateFile: ?*anyopaque,
) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn WriteFile(
    hFile: ?*anyopaque,
    lpBuffer: [*]const u8,
    nNumberOfBytesToWrite: u32,
    lpNumberOfBytesWritten: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) win.BOOL;
extern "kernel32" fn SetFilePointer(
    hFile: ?*anyopaque,
    lDistanceToMove: i32,
    lpDistanceToMoveHigh: ?*i32,
    dwMoveMethod: u32,
) callconv(.winapi) u32;
extern "kernel32" fn CloseHandle(hObject: ?*anyopaque) callconv(.winapi) win.BOOL;
extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

extern "kernel32" fn ReadFile(
    hFile: ?*anyopaque,
    lpBuffer: [*]u8,
    nNumberOfBytesToRead: u32,
    lpNumberOfBytesRead: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn MoveFileExA(
    lpExistingFileName: [*:0]const u8,
    lpNewFileName: [*:0]const u8,
    dwFlags: u32,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn DeleteFileA(lpFileName: [*:0]const u8) callconv(.winapi) win.BOOL;

extern "kernel32" fn CreateDirectoryA(
    lpPathName: [*:0]const u8,
    lpSecurityAttributes: ?*anyopaque,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

pub const GENERIC_READ: u32 = 0x80000000;
pub const GENERIC_WRITE: u32 = 0x40000000;
pub const FILE_SHARE_READ: u32 = 0x00000001;
pub const FILE_SHARE_WRITE: u32 = 0x00000002;
pub const CREATE_ALWAYS: u32 = 2;
pub const OPEN_EXISTING: u32 = 3;
pub const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;
pub const MOVEFILE_REPLACE_EXISTING: u32 = 0x1;
pub const MOVEFILE_COPY_ALLOWED: u32 = 0x2;
pub const INVALID_HANDLE_VALUE: ?*anyopaque = @ptrFromInt(0xFFFFFFFF);

pub fn readFile(hFile: ?*anyopaque, buf: []u8) ?u32 {
    var bytes_read: u32 = 0;
    if (ReadFile(hFile, buf.ptr, @intCast(buf.len), &bytes_read, null) == .FALSE) {
        return null;
    }
    return bytes_read;
}

pub fn writeFile(hFile: ?*anyopaque, data: []const u8) bool {
    var written: u32 = 0;
    return WriteFile(hFile, data.ptr, @intCast(data.len), &written, null) != .FALSE;
}

pub fn deleteFile(path: [*:0]const u8) bool {
    return DeleteFileA(path) != .FALSE;
}

pub fn moveFile(src: [*:0]const u8, dst: [*:0]const u8) bool {
    if (MoveFileExA(src, dst, MOVEFILE_REPLACE_EXISTING | MOVEFILE_COPY_ALLOWED) != .FALSE) {
        return true;
    }
    _ = DeleteFileA(dst);
    return MoveFileExA(src, dst, MOVEFILE_REPLACE_EXISTING | MOVEFILE_COPY_ALLOWED) != .FALSE;
}

pub fn createDir(path: [*:0]const u8) void {
    _ = CreateDirectoryA(path, null);
}

pub fn openFileForRead(path: [*:0]const u8) ?*anyopaque {
    const h = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, null, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, null);
    if (h == null or @intFromPtr(h.?) == 0xFFFFFFFF) return null;
    return h;
}

pub fn openFileForWrite(path: [*:0]const u8) ?*anyopaque {
    const h = CreateFileA(path, GENERIC_WRITE, 0, null, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, null);
    if (h == null or @intFromPtr(h.?) == 0xFFFFFFFF) return null;
    return h;
}

pub fn closeHandle(h: ?*anyopaque) void {
    if (h) |val| {
        _ = CloseHandle(val);
    }
}

/// Memory addresses in 1.14d Game.exe
pub const ADDR_PACKET_TABLE_0x01: usize = 0x006E0D20; // Walk to coordinates
pub const ADDR_ORIG_SCMD_0x01: usize = 0x005497E0;
pub const ADDR_PACKET_TABLE_0x03: usize = 0x006E0D30; // Run to coordinates
pub const ADDR_ORIG_SCMD_0x03: usize = 0x005498D0;
pub const ADDR_PACKET_TABLE_0x13: usize = 0x006E0DB0; // Interact with entity (chest/stash/npc)
pub const ADDR_ORIG_SCMD_0x13: usize = 0x0054AA90;
pub const ADDR_PACKET_TABLE_0x14: usize = 0x006E0DB8; // In-game chat / overhead message
pub const ADDR_ORIG_SCMD_0x14: usize = 0x0054A290;
pub const ADDR_PACKET_TABLE_0x15: usize = 0x006E0DC0; // Chat message
pub const ADDR_ORIG_SCMD_0x15: usize = 0x0054A5D0;
pub const ADDR_PACKET_TABLE_0x19: usize = 0x006E0DE0; // Pick up item to cursor
pub const ADDR_ORIG_SCMD_0x19: usize = 0x0054ACD0;
pub const ADDR_PACKET_TABLE_0x1F: usize = 0x006E0E10; // Swap item in container
pub const ADDR_ORIG_SCMD_0x1F: usize = 0x0054B0F0;
pub const ADDR_PACKET_TABLE_0x20: usize = 0x006E0E18; // Use item (right-click)
pub const ADDR_ORIG_SCMD_0x20: usize = 0x0054B1E0;
pub const ADDR_PACKET_TABLE_0x26: usize = 0x006E0E48; // Use item at coords (right-click)
pub const ADDR_ORIG_SCMD_0x26: usize = 0x0054B560;

pub const ADDR_GET_UNIT: usize = 0x00552F60;
pub const ADDR_SEND_PACKET_HELPER: usize = 0x0053B280;
pub const ADDR_SEND_ITEM_REMOVE: usize = 0x0053D090; // Packet 0x9D Action 6 (Remove from container/stash)
pub const ADDR_SEND_ITEM_ADD: usize = 0x0053ED50; // Packet 0x9C Action 4 (Add to container/stash)
pub const ADDR_ITEMS_REMOVE_AND_FREE: usize = 0x00557FD0;
pub const ADDR_CREATE_ITEM_INSTANCE: usize = 0x00558D90;
pub const ADDR_GET_ITEM_CLASSID_BY_CODE: usize = 0x00633680;
pub const ADDR_GET_ITEM_TEXT: usize = 0x006335F0;
pub const ADDR_GET_ITEM_PAGE: usize = 0x00627D40;
pub const ADDR_SET_ITEM_PAGE: usize = 0x00627D70;
pub const ADDR_INV_REMOVE_ITEM: usize = 0x0063AD90;
pub const ADDR_INV_PLACE_ITEM: usize = 0x0063BCC0;
pub const ADDR_ITEMS_SERIALIZE: usize = 0x006313E0;
pub const ADDR_ITEM_READ_HEADER: usize = 0x0062AE20;
pub const ADDR_GAME_LOAD_ITEM: usize = 0x00558CB0;

pub const ItemGenerationData = extern struct {
    pUnit: ?*UnitAny = null, // 0x00
    pNext: ?*anyopaque = null, // 0x04
    pGame: ?*anyopaque = null, // 0x08
    nItemLevel: i32 = 1, // 0x0C
    field_0x10: u32 = 0, // 0x10
    nItemClassId: i32 = 0, // 0x14
    dwMode: i32 = 0, // 0x18
    nPosX: i32 = 0, // 0x1C
    nPosY: i32 = 0, // 0x20
    pDrlgRoom: ?*anyopaque = null, // 0x24
    usually_one: i16 = 1, // 0x28
    wItemFormat: u16 = 0x60, // 0x2A
    somethingCustom: i32 = 0, // 0x2C
    eQuality: u32 = 2, // 0x30
    nPriceMaybe: i32 = 0, // 0x34
    durability: u32 = 0, // 0x38
    maxDurability: u32 = 0, // 0x3C
    dwFileIndex: u32 = 0, // 0x40
    eItemFlag: u32 = 0, // 0x44
    nInitSeed: i32 = 0, // 0x48
    nModSeed: i32 = 0, // 0x4C
    bGrade: u8 = 0, // 0x50
    _51: [7]u8 = [_]u8{0} ** 7, // 0x51
    szCustomName: [16]u8 = [_]u8{0} ** 16, // 0x58
    _68: [24]u8 = [_]u8{0} ** 24, // 0x68 .. 0x7F
    nFlags: u32 = 0, // 0x80

    comptime {
        std.debug.assert(@offsetOf(ItemGenerationData, "nItemClassId") == 0x14);
        std.debug.assert(@offsetOf(ItemGenerationData, "pDrlgRoom") == 0x24);
        std.debug.assert(@offsetOf(ItemGenerationData, "wItemFormat") == 0x2A);
        std.debug.assert(@offsetOf(ItemGenerationData, "eQuality") == 0x30);
        std.debug.assert(@offsetOf(ItemGenerationData, "dwFileIndex") == 0x40);
        std.debug.assert(@offsetOf(ItemGenerationData, "nInitSeed") == 0x48);
        std.debug.assert(@offsetOf(ItemGenerationData, "szCustomName") == 0x58);
        std.debug.assert(@offsetOf(ItemGenerationData, "nFlags") == 0x80);
        std.debug.assert(@sizeOf(ItemGenerationData) == 0x84);
    }
};

pub const ItemDimensions = struct {
    w: u8,
    h: u8,
};

/// Query item dimensions (invwidth x invheight) from D2Common items table (0x006335F0)
pub fn getItemDimensions(pItem: *UnitAny) ItemDimensions {
    if (pItem.dwType != 4) return .{ .w = 1, .h = 1 };
    const Fn = *const fn (u32) callconv(.winapi) ?*anyopaque;
    const getItemRecord: Fn = @ptrFromInt(ADDR_GET_ITEM_TEXT);
    const rec_ptr = getItemRecord(pItem.dwTxtFileNo);
    if (rec_ptr) |rec| {
        const pRec: [*]const u8 = @ptrCast(rec);
        const w = pRec[0x10F];
        const h = pRec[0x110];
        if (w > 0 and h > 0 and w <= 10 and h <= 10) {
            return .{ .w = w, .h = h };
        }
    }
    return .{ .w = 1, .h = 1 };
}

/// Special signature seed for pinned scrolls to prevent recursive displacement
pub const PINNED_SCROLL_SEED: u32 = 0x50414745; // ASCII "PAGE"

pub fn getTick() u32 {
    return GetTickCount();
}

pub var g_debug_log: bool = false;

pub fn logMsg(comptime fmt: []const u8, args: anytype) void {
    var buf: [512:0]u8 = undefined;
    const msg = std.fmt.bufPrintZ(&buf, "[paged_stash] " ++ fmt, args) catch return;
    OutputDebugStringA(msg.ptr);

    const paths = [_][*:0]const u8{ "Z:\\mods\\paged_stash.log", "paged_stash.log" };
    for (paths) |p| {
        const hFile = CreateFileA(p, 0x40000000, 1, null, 4, 0x80, null);
        if (hFile != null and @intFromPtr(hFile.?) != 0xFFFFFFFF) {
            defer _ = CloseHandle(hFile.?);
            _ = SetFilePointer(hFile.?, 0, null, 2);
            var written: u32 = 0;
            _ = WriteFile(hFile.?, msg.ptr, @intCast(msg.len), &written, null);
            _ = WriteFile(hFile.?, "\n", 1, &written, null);
            break; // Only write to first available log path
        }
    }
}

pub fn logDebug(comptime fmt: []const u8, args: anytype) void {
    if (!g_debug_log) return;
    logMsg(fmt, args);
}

pub fn hookAddress(target_addr: usize, new_handler: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: *usize = @ptrFromInt(target_addr);

    if (VirtualProtect(target, @sizeOf(usize), PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    target.* = @intFromPtr(new_handler);

    var dummy: u32 = 0;
    _ = VirtualProtect(target, @sizeOf(usize), old_protect, &dummy);
    return true;
}

pub const ADDR_SAVE_CALL_SITE: usize = 0x005324D2;
pub const ADDR_PLAYER_JOIN_CALL_SITE: usize = 0x0052D5D0;

pub fn hookCall(call_site: usize, new_target: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const pRel: *align(1) i32 = @ptrFromInt(call_site + 1);

    if (VirtualProtect(pRel, 4, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const next_ip: i64 = @as(i64, @intCast(call_site)) + 5;
    const target_ip: i64 = @as(i64, @intCast(@intFromPtr(new_target)));
    pRel.* = @intCast(target_ip - next_ip);

    var dummy: u32 = 0;
    _ = VirtualProtect(pRel, 4, old_protect, &dummy);
    return true;
}

/// Send in-game server announcement message (Packet 0x26)
/// color: 0x02 = Set Item Green, 0x04 = Gold
pub fn sendServerMessage(pPlayer: usize, msg: []const u8, color: u8) void {
    const pPlayerUnit: *const UnitAny = @ptrFromInt(pPlayer);
    const pUnitData = pPlayerUnit.pUnitData orelse return;
    const pClient: usize = @as(*align(1) const usize, @ptrFromInt(@intFromPtr(pUnitData) + 0x9C)).*;
    if (pClient == 0) return;

    var buf: [256]u8 = undefined;
    @memset(buf[0..256], 0);

    buf[0] = 0x26; // Opcode
    buf[1] = 0x04; // Type: System Announcement
    buf[2] = color; // Color code (0x02 = Green)
    buf[3] = 0x00;
    // bytes 4..7: unit_id = 0 (system sender)
    buf[8] = color; // Color code (0x02 = Green)
    buf[9] = 0x00;
    buf[10] = 0x00; // Empty sender name ("\0")

    const max_len = @min(msg.len, 200);
    @memcpy(buf[11 .. 11 + max_len], msg[0..max_len]);
    buf[11 + max_len] = 0x00;

    const total_len: u32 = @intCast(12 + max_len);

    var args = [3]u32{
        total_len,
        @intFromPtr(&buf),
        ADDR_SEND_PACKET_HELPER,
    };
    asm volatile (
        \\pushl (%[args])
        \\pushl 4(%[args])
        \\movl %[client], %%edi
        \\call *8(%[args])
        :
        : [args] "r" (&args),
          [client] "r" (pClient),
        : .{ .eax = true, .ecx = true, .edx = true, .edi = true, .memory = true }
    );
}

/// Send Packet 0x0A (Remove Unit: 0x0A, Type=4, ID=dwUnitId)
pub fn sendItemRemovePacket(pPlayer: *UnitAny, pItem: *UnitAny) void {
    const pUnitData = pPlayer.pUnitData orelse return;
    const pClient: usize = @as(*align(1) const usize, @ptrFromInt(@intFromPtr(pUnitData) + 0x9C)).*;
    if (pClient == 0) return;

    var buf = [6]u8{
        0x0A, // Packet 0x0A: Remove Unit
        0x04, // Unit Type: UNIT_ITEM (4)
        @truncate(pItem.dwUnitId),
        @truncate(pItem.dwUnitId >> 8),
        @truncate(pItem.dwUnitId >> 16),
        @truncate(pItem.dwUnitId >> 24),
    };

    var args = [3]u32{
        6,
        @intFromPtr(&buf),
        ADDR_SEND_PACKET_HELPER,
    };
    asm volatile (
        \\pushl (%[args])
        \\pushl 4(%[args])
        \\movl %[client], %%edi
        \\call *8(%[args])
        :
        : [args] "r" (&args),
          [client] "r" (pClient),
        : .{ .eax = true, .ecx = true, .edx = true, .edi = true, .memory = true }
    );
}

/// Send Packet 0x9C Action 4 (Add item to container/stash) via 0x0053ED50
pub fn sendItemAddPacket(pPlayer: *UnitAny, pItem: *UnitAny) void {
    const pUnitData = pPlayer.pUnitData orelse return;
    const pClient: usize = @as(*align(1) const usize, @ptrFromInt(@intFromPtr(pUnitData) + 0x9C)).*;
    if (pClient == 0) return;

    asm volatile (
        \\pushl $0
        \\pushl %[item]
        \\movl %[player], %%edx
        \\movl %[client], %%ecx
        \\movl $0x0053ED50, %%eax
        \\call *%%eax
        :
        : [item] "r" (@intFromPtr(pItem)),
          [player] "r" (@intFromPtr(pPlayer)),
          [client] "r" (pClient),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Get item class ID by 4-byte packed code
pub fn getItemClassIdByCode(code: u32) i32 {
    const Fn = *const fn (u32) callconv(.winapi) i32;
    const ptr: Fn = @ptrFromInt(ADDR_GET_ITEM_CLASSID_BY_CODE);
    return ptr(code);
}

/// Generate item unit via ITEM_CreateItemInstance (0x00558D90): ECX=pGame, EDX=&gen, push 1
pub fn generateItemUnit(pGame: ?*anyopaque, pPlayer: *UnitAny, itemCode: u32, ilvl: u32) ?*UnitAny {
    const game = pGame orelse {
        logMsg("generateItemUnit: pGame is NULL, skipping spawn", .{});
        return null;
    };

    const classId = getItemClassIdByCode(itemCode);
    if (classId < 0) {
        logMsg("generateItemUnit: invalid item code 0x{X:08}", .{itemCode});
        return null;
    }

    var gen: ItemGenerationData = std.mem.zeroes(ItemGenerationData);
    gen.pUnit = pPlayer;
    gen.pGame = game;
    gen.nItemLevel = @intCast(ilvl);
    gen.nItemClassId = classId;
    gen.dwMode = 0; // 0 = in inventory
    gen.nPosX = 0;
    gen.nPosY = 0;
    gen.pDrlgRoom = null;
    gen.usually_one = 1;
    gen.wItemFormat = 0x60; // 96
    gen.eQuality = 2; // normal quality
    gen.nInitSeed = @bitCast(PINNED_SCROLL_SEED);
    gen.nModSeed = @bitCast(PINNED_SCROLL_SEED);

    var args = [2]u32{
        1, // stack param: push 1
        ADDR_CREATE_ITEM_INSTANCE,
    };

    const raw = asm volatile (
        \\pushl (%[args])
        \\movl %[gen_ptr], %%edx
        \\movl %[game_ptr], %%ecx
        \\call *4(%[args])
        : [ret] "={eax}" (-> usize),
        : [args] "r" (&args),
          [gen_ptr] "r" (@intFromPtr(&gen)),
          [game_ptr] "r" (@intFromPtr(game)),
        : .{ .ecx = true, .edx = true, .memory = true }
    );

    logMsg("generateItemUnit: code 0x{X:08} -> classId {d}, unit=0x{X:08}", .{ itemCode, classId, raw });

    if (raw == 0) {
        logMsg("generateItemUnit: ADDR_CREATE_ITEM_INSTANCE returned NULL for classId {d} (0x{X:08})", .{ classId, itemCode });
        return null;
    }

    return @ptrFromInt(raw);
}

/// Query UnitAny pointer by GUID via D2Game GetUnit (0x00552F60)
/// Fastcall: ECX=pGame, EDX=dwType, Stack: push dwUnitId. Callee cleans stack (ret 4).
pub fn getUnit(pGame: ?*anyopaque, dwType: u32, dwUnitId: u32) ?*UnitAny {
    const game = pGame orelse return null;
    var args = [2]u32{
        dwUnitId,
        ADDR_GET_UNIT,
    };
    const raw = asm volatile (
        \\pushl (%[args])
        \\movl %[typ], %%edx
        \\movl %[game], %%ecx
        \\call *4(%[args])
        : [ret] "={eax}" (-> usize),
        : [args] "r" (&args),
          [typ] "r" (dwType),
          [game] "r" (@intFromPtr(game)),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

/// Get player coordinates (x, y) from DynamicPath (pPlayer.pPath)
pub fn getPlayerPos(pPlayer: *const UnitAny) ?struct { x: u16, y: u16 } {
    const pPath = pPlayer.pPath orelse return null;
    const pBytes: [*]const u8 = @ptrCast(pPath);
    const x = @as(*align(1) const u16, @ptrCast(&pBytes[2])).*;
    const y = @as(*align(1) const u16, @ptrCast(&pBytes[6])).*;
    return .{ .x = x, .y = y };
}

/// Get object coordinates (x, y) from StaticPath (pObject.pPath)
pub fn getObjectPos(pObject: *const UnitAny) ?struct { x: u32, y: u32 } {
    const pPath = pObject.pPath orelse return null;
    return .{ .x = pPath.xPos, .y = pPath.yPos };
}


pub fn isStashItem(pItem: *UnitAny) bool {
    if (pItem.dwType != 4) return false;
    const pData = pItem.pUnitData orelse return false;
    const pItemData: *ItemData = @ptrCast(@alignCast(pData));

    // NEVER touch equipped items (body_location 1..10)
    if (pItemData.body_location != 0) return false;

    // Stash items in D2:
    // 1. item_location == 4 (NODEPAGE_STASH)
    // 2. Or game_page == 5 (vanilla loader page: 4 + 1)
    // 3. Or game_page == 7 (placeItem page: 6 + 1)
    if (pItemData.item_location == 4) return true;
    if (pItemData.game_page == 5 or pItemData.game_page == 7) return true;

    return false;
}

pub fn getItemPage(pItem: *UnitAny) u8 {
    if (pItem.dwType != 4) return 0;
    const pData = pItem.pUnitData orelse return 0;
    const pItemData: *ItemData = @ptrCast(@alignCast(pData));

    if (pItemData.body_location != 0) return 0;
    if (pItemData.item_location == 4 or pItemData.game_page == 5 or pItemData.game_page == 7) {
        return 4;
    }
    return 0;
}

pub fn removeItem(pInv: *Inventory, pItem: *UnitAny) ?*UnitAny {
    const Fn = *const fn (*Inventory, *UnitAny) callconv(.winapi) ?*UnitAny;
    const ptr: Fn = @ptrFromInt(ADDR_INV_REMOVE_ITEM);
    return ptr(pInv, pItem);
}

pub fn placeItem(pInv: *Inventory, pItem: *UnitAny, x: u32, y: u32, page: u32) bool {
    // ADDR_INV_PLACE_ITEM (0x0063BCC0) stdcall 7 arguments:
    // arg1: pInv, arg2: pItem, arg3: x, arg4: y, arg5: inv_grid_idx (12 for LoD Big Stash 6x8), arg6: nFlags (1), arg7: page (4 for stash)
    const Fn = *const fn (*Inventory, *UnitAny, u32, u32, u32, u32, u32) callconv(.winapi) BOOL;
    const ptr: Fn = @ptrFromInt(ADDR_INV_PLACE_ITEM);
    return ptr(pInv, pItem, x, y, 12, 1, page) != 0;
}

/// Serialize a UnitAny item into a D2 bitstream (with "JM" header)
pub fn serializeItem(pItem: *UnitAny, pBuffer: [*]u8, max_len: u32) i32 {
    const Fn = *const fn (*UnitAny, [*]u8, u32, u32, u32, u32) callconv(.winapi) i32;
    const ptr: Fn = @ptrFromInt(ADDR_ITEMS_SERIALIZE);
    return ptr(pItem, pBuffer, max_len, 1, 1, 0);
}

/// Read item bitstream header into a 64-byte buffer. Returns true on success.
pub fn readItemHeader(pData: [*]const u8, nMaxBytes: u32, pItemHeader: [*]u8) bool {
    const Fn = *const fn ([*]const u8, u32, u32, [*]u8, u32) callconv(.winapi) u32;
    const ptr: Fn = @ptrFromInt(ADDR_ITEM_READ_HEADER);
    return ptr(pData, nMaxBytes, 1, pItemHeader, 0x60) != 0;
}

/// Instantiate an item UnitAny from bitstream into pGame.
/// Fastcall: ECX=pGame, EDX=0 (pRoom1=NULL for detached unit). Stack: 6 args (24 bytes).
pub fn loadItemUnit(
    pGame: *anyopaque,
    pData: [*]const u8,
    nMaxBytes: u32,
    pItemHeader: [*]u8,
    pBytesConsumed: *u32,
) ?*UnitAny {
    var args = [6]u32{
        @intFromPtr(pData),
        nMaxBytes,
        1, // bUnk = 1
        @intFromPtr(pItemHeader),
        @intFromPtr(pBytesConsumed),
        0x60, // nVersion = 0x60 (96)
    };
    const raw = asm volatile (
        \\pushl 20(%[args])
        \\pushl 16(%[args])
        \\pushl 12(%[args])
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\xorl %%edx, %%edx
        \\movl %[game], %%ecx
        \\movl $0x00558CB0, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [args] "r" (&args),
          [game] "r" (@intFromPtr(pGame)),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

pub const ADDR_ATTACH_SOCKET_ITEM: usize = 0x00531210;
pub const ADDR_IS_RUNEWORD_COMPLETE: usize = 0x0062BED0;
pub const ADDR_APPLY_RUNEWORD: usize = 0x00563470;

/// Attach a socketed child item (gem/rune/jewel) into a parent item's socket inventory.
/// Fastcall: ECX=pGame, EDX=pPlayer. Stack: push pParent, push pChild. Call 0x00531210.
pub fn attachSocketItem(pGame: *anyopaque, pPlayer: *UnitAny, pChild: *UnitAny, pParent: *UnitAny) void {
    var args = [3]u32{
        @intFromPtr(pParent),
        @intFromPtr(pChild),
        ADDR_ATTACH_SOCKET_ITEM,
    };
    asm volatile (
        \\pushl (%[args])
        \\pushl 4(%[args])
        \\movl %[player], %%edx
        \\movl %[game], %%ecx
        \\call *8(%[args])
        :
        : [args] "r" (&args),
          [player] "r" (@intFromPtr(pPlayer)),
          [game] "r" (@intFromPtr(pGame)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Check if a runeword is complete. Returns 0 if valid/complete.
/// Stdcall: push pParent, call 0x0062BED0.
pub fn isRunewordComplete(pItem: *UnitAny) i32 {
    const Fn = *const fn (*UnitAny) callconv(.winapi) i32;
    const ptr: Fn = @ptrFromInt(ADDR_IS_RUNEWORD_COMPLETE);
    return ptr(pItem);
}

/// Apply / calculate runeword properties on parent item after all sockets are populated.
/// Fastcall: ECX=pGame, EDX=pPlayer. Stack: push pParent. Call 0x00563470.
pub fn applyRuneword(pGame: *anyopaque, pPlayer: *UnitAny, pParent: *UnitAny) void {
    var args = [2]u32{
        @intFromPtr(pParent),
        ADDR_APPLY_RUNEWORD,
    };
    asm volatile (
        \\pushl (%[args])
        \\movl %[player], %%edx
        \\movl %[game], %%ecx
        \\call *4(%[args])
        :
        : [args] "r" (&args),
          [player] "r" (@intFromPtr(pPlayer)),
          [game] "r" (@intFromPtr(pGame)),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Remove and free an item unit: Fastcall ECX=pGame, EDX=pItem. Calls 0x00557FD0.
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
