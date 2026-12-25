const std = @import("std");
const builtin = @import("builtin");
const win = std.os.windows;

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

// ============================================================================
// 1.14d Game.exe Core Data Structures & Offsets
// ============================================================================

pub const UnitAny = extern struct {
    dwType: DWORD, // 0x00 (0=player, 1=monster/npc, 4=item)
    dwTxtFileNo: DWORD, // 0x04 (class ID)
    _08: DWORD, // 0x08
    dwUnitId: DWORD, // 0x0C (GUID)
    dwMode: DWORD, // 0x10
    pUnitData: ?*anyopaque, // 0x14 (type==4 -> ItemData, type==0 -> PlayerData)
    dwAct: DWORD, // 0x18
    pAct: ?*anyopaque, // 0x1C
    dwSeed: [2]DWORD, // 0x20
    _28: DWORD, // 0x28
    pPath: ?*anyopaque, // 0x2C
    _30: [5]DWORD, // 0x30
    pStats: ?*anyopaque, // 0x44
    _48: [6]DWORD, // 0x48
    pInventory: ?*Inventory, // 0x60
    _64: [6]DWORD, // 0x64
    pTimerArgs: ?*anyopaque, // 0x7C
    _80: [0x64]u8, // 0x80 .. 0xE3 (100 bytes)
    pListNext: ?*UnitAny, // 0xE4 (hash table next unit in bucket)
};

pub const Inventory = extern struct {
    dwSignature: DWORD, // 0x00
    bGame1C: ?*anyopaque, // 0x04
    pOwner: ?*UnitAny, // 0x08
    pFirstItem: ?*UnitAny, // 0x0C
    pLastItem: ?*UnitAny, // 0x10
};

pub const ItemData = extern struct {
    dwQuality: DWORD, // 0x00 (7 = Unique)
    dwSeed: [2]DWORD, // 0x04
    nPlayerGUID: DWORD, // 0x0C
    nModSeed: DWORD, // 0x10
    eItemCmd: DWORD, // 0x14
    dwItemFlags: DWORD, // 0x18
    _1C: [2]DWORD, // 0x1C
    dwActionStamp: DWORD, // 0x24
    dwFileIndex: DWORD, // 0x28 (UniqueItems.txt row)
    dwItemLevel: DWORD, // 0x2C
    _30: [11]DWORD, // 0x30 .. 0x5B
    pOwnerInventory: ?*Inventory, // 0x5C
    pPrevItem: ?*UnitAny, // 0x60
    pNextItem: ?*UnitAny, // 0x64
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00 (Character name, null-terminated)
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: usize, // 0x9C (D2ClientStrc* handle; +0x1D is szAccountName)
};

pub const D2GameStrc = extern struct {
    nToken: u32, // 0x00
    pHashLink1: u32, // 0x04
    _08: [0x14]u8, // 0x08 .. 0x1B
    pMemoryPool: ?*anyopaque, // 0x1C
    _20: [0x4D]u8, // 0x20 .. 0x6C
    nDifficulty: u8, // 0x6D (0=Normal, 1=Nightmare, 2=Hell)
};

comptime {
    if (builtin.cpu.arch == .x86) {
        std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
        std.debug.assert(@offsetOf(UnitAny, "dwTxtFileNo") == 0x04);
        std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
        std.debug.assert(@offsetOf(UnitAny, "dwMode") == 0x10);
        std.debug.assert(@offsetOf(UnitAny, "pUnitData") == 0x14);
        std.debug.assert(@offsetOf(UnitAny, "pInventory") == 0x60);
        std.debug.assert(@offsetOf(UnitAny, "pListNext") == 0xE4);

        std.debug.assert(@offsetOf(ItemData, "dwQuality") == 0x00);
        std.debug.assert(@offsetOf(ItemData, "dwItemFlags") == 0x18);
        std.debug.assert(@offsetOf(ItemData, "pOwnerInventory") == 0x5C);
        std.debug.assert(@offsetOf(ItemData, "pNextItem") == 0x64);

        std.debug.assert(@offsetOf(PlayerData, "szName") == 0x00);
        std.debug.assert(@offsetOf(PlayerData, "pClient") == 0x9C);

        std.debug.assert(@offsetOf(D2GameStrc, "nToken") == 0x00);
        std.debug.assert(@offsetOf(D2GameStrc, "nDifficulty") == 0x6D);
    }
}

// Structure member offsets beyond mapped prefix structs
pub const OFFSET_GAME_PLAYER_HASH: usize = 0x1120; // 128 unit buckets in D2GameStrc
pub const OFFSET_GAME_SUPER_UNIQUE_BITS: usize = 0x1D30; // SuperUnique spawned bitmask in D2GameStrc
pub const OFFSET_ITEM_TXT_CODE: usize = 0x80; // 4-byte item code in ItemsTxt record
pub const OFFSET_CLIENT_ACCOUNT_NAME: usize = 0x1D; // szAccountName in D2ClientStrc

// Game constants
pub const ITEMFLAG_NON_BUYBACK: u32 = 0x00400100; // ITEMFLAG_ETHEREAL (0x400000) | ITEMFLAG_CANNOT_STORE (0x100)
pub const NPC_CLASS_AKARA: u32 = 148;
pub const MONSTER_CLASS_DIABLO_CLONE: u32 = 333;
pub const MAX_SUPER_UNIQUE_ID: u32 = 128; // Vanilla 1.14d SuperUniques.txt has 66 entries (0..65)

// Packet 0x26 chat colors
pub const COLOR_RED: u8 = 0x01;
pub const COLOR_GREEN: u8 = 0x02;
pub const COLOR_GOLD: u8 = 0x04;

// Memory addresses in 1.14d Game.exe (fixed ImageBase 0x00400000, no ASLR)
pub const ADDR_PACKET_TABLE_0x33: usize = 0x006E0EB0;
pub const ADDR_ORIG_SCMD_0x33: usize = 0x0054BB20;
pub const ADDR_SERVER_SPAWN_MONSTER: usize = 0x005A4440;
pub const ADDR_SPAWN_SUPER_UNIQUE: usize = 0x005A49B0;
pub const ADDR_SEND_PACKET_HELPER: usize = 0x0053B280;
pub const ADDR_SUNIT_GET_SERVER_UNIT: usize = 0x00552F60;
pub const ADDR_GET_ITEM_TEXT: usize = 0x006335F0;
pub const ADDR_GENERATE_NPC_ITEM: usize = 0x00576330;

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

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

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

// ============================================================================
// Pure Internal Seams (Host-Testable)
// ============================================================================

/// Pure Packet 0x26 wire encoder (internal seam for byte-level protocol regression testing).
/// Layout: [0]=0x26, [1]=0x04, [2..3]=0x00, [4..7]=0, [8]=color, [9..10]=0, [11..]=payload + '\0'.
/// Total length strictly equals 12 + min(payload.len, 200) per 1.14d client parser 0x0052B98E.
pub fn encodePacket0x26(buf: *[256]u8, payload: []const u8, color: u8) []const u8 {
    @memset(buf, 0);
    buf[0] = 0x26;
    buf[1] = 0x04; // Chat type 4: System Announcement
    buf[2] = 0x00; // Must stay 0x00 per Packet 0x26 spec
    buf[3] = 0x00;
    buf[8] = color;
    buf[9] = 0x00;
    buf[10] = 0x00; // Empty sender string terminator

    const max_len = @min(payload.len, 200);
    @memcpy(buf[11 .. 11 + max_len], payload[0..max_len]);
    buf[11 + max_len] = 0x00;

    return buf[0 .. 12 + max_len];
}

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

// ============================================================================
// UTF-8 -> GBK (CP936) Encoding for D2 1.14d Chat Engine
// ============================================================================

/// Convert UTF-8 string to GBK (CP936) bytes required by D2's in-game chat renderer.
/// Pure ASCII passes through untouched without Win32 calls.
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

// ============================================================================
// Unified x86 Fastcall Invoker (Static + Dynamic Targets)
// ============================================================================

fn argToU32(comptime T: type, val: T) u32 {
    return switch (@typeInfo(T)) {
        .pointer => @intFromPtr(val),
        .optional => |opt| switch (@typeInfo(opt.child)) {
            .pointer => if (val) |p| @intFromPtr(p) else 0,
            .@"fn" => if (val) |p| @intFromPtr(p) else 0,
            else => @bitCast(val),
        },
        .@"enum" => @intFromEnum(val),
        .bool => if (val) @as(u32, 1) else 0,
        .int => |info| blk: {
            if (info.signedness == .signed) {
                const s32: i32 = @truncate(val);
                break :blk @as(u32, @bitCast(s32));
            } else {
                break :blk @as(u32, @truncate(val));
            }
        },
        else => @compileError("unsupported arg type for fastcall: " ++ @typeName(T)),
    };
}

fn buildFastcallAsm(comptime n: usize) []const u8 {
    comptime {
        var s: []const u8 = "";
        var i: usize = n;
        while (i > 2) {
            i -= 1;
            s = s ++ std.fmt.comptimePrint("pushl {d}(%[buf])\n", .{i * 4});
        }
        if (n >= 1) s = s ++ "movl (%[buf]), %ecx\n";
        if (n >= 2) s = s ++ "movl 4(%[buf]), %edx\n";
        s = s ++ "call *%[func]\n";
        return s;
    }
}

fn ArgsArray(comptime FnType: type) type {
    const info = @typeInfo(FnType).@"fn";
    const n = info.params.len;
    return [if (n > 0) n else 1]u32;
}

/// Invoke an x86 __fastcall function at a runtime-supplied address.
pub inline fn fastcallDynamic(
    comptime FnType: type,
    func_addr: u32,
    args: std.meta.ArgsTuple(FnType),
) (@typeInfo(FnType).@"fn".return_type orelse void) {
    const info = @typeInfo(FnType).@"fn";
    const params = info.params;
    const n = params.len;
    const RetType = info.return_type orelse void;
    const has_ret = RetType != void;

    var buf: ArgsArray(FnType) = undefined;
    inline for (0..n) |i| {
        buf[i] = argToU32(params[i].type.?, args[i]);
    }

    const asm_str = comptime buildFastcallAsm(n);

    if (comptime has_ret) {
        const raw = asm volatile (asm_str
            : [ret] "={eax}" (-> u32),
            : [buf] "r" (&buf),
              [func] "r" (func_addr),
            : .{ .ecx = true, .edx = true, .memory = true }
        );
        return switch (@typeInfo(RetType)) {
            .pointer => @ptrFromInt(raw),
            .optional => |opt| switch (@typeInfo(opt.child)) {
                .pointer => if (raw == 0) null else @ptrFromInt(raw),
                else => @bitCast(raw),
            },
            .int => @bitCast(raw),
            .bool => raw != 0,
            else => @compileError("unsupported return type for fastcall: " ++ @typeName(RetType)),
        };
    } else {
        asm volatile (asm_str
            :
            : [buf] "r" (&buf),
              [func] "r" (func_addr),
            : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
        );
    }
}

pub fn fastcall(comptime addr: u32, comptime FnType: type) type {
    const RetType = @typeInfo(FnType).@"fn".return_type orelse void;
    const Tuple = std.meta.ArgsTuple(FnType);
    return struct {
        pub inline fn call(args: Tuple) RetType {
            return fastcallDynamic(FnType, addr, args);
        }
    };
}

const SpawnMonsterFn = fastcall(
    ADDR_SERVER_SPAWN_MONSTER,
    fn (?*anyopaque, ?*anyopaque, i32, i32, u32, u32, u32, i32, i32, u32, [*]const u8) ?*UnitAny,
);
const GetServerUnitFn = fastcall(
    ADDR_SUNIT_GET_SERVER_UNIT,
    fn (?*anyopaque, u32, u32) ?*UnitAny,
);
const GenerateNpcItemFn = fastcall(
    ADDR_GENERATE_NPC_ITEM,
    fn (*UnitAny, u32, ?*anyopaque, u32, u32, u32, u32) ?*UnitAny,
);
const NextSellHandlerFn = fn (usize, usize, usize, u32) i32;

// ============================================================================
// Hook Installation, Chaining & Clean Unhook
// ============================================================================

/// Next handler in Packet 0x33 sell dispatch chain (default to original 0x0054BB20).
pub export var g_next_sell_handler: usize = ADDR_ORIG_SCMD_0x33;

var g_sell_hook_installed: bool = false;
var g_sell_hook_addr: usize = 0;

var g_su_hook_installed: bool = false;
var g_su_orig_bytes: [9]u8 = [_]u8{0} ** 9;
var g_su_patched_bytes: [9]u8 = [_]u8{0} ** 9;

/// Encode a 5-byte x86 `JMP rel32` (0xE9) instruction using wrapping unsigned
/// arithmetic so high DLL base addresses (>= 0x80000000 under Wine/LAA) never
/// overflow under `ReleaseSafe`.
pub fn encodeRel32Jmp(site: u32, target: u32) [5]u8 {
    const rel: u32 = target -% site -% 5;
    var out: [5]u8 = undefined;
    out[0] = 0xE9;
    std.mem.writeInt(u32, out[1..5], rel, .little);
    return out;
}

/// Decode the target virtual address of a 5-byte x86 `JMP rel32` instruction.
pub fn decodeRel32JmpTarget(site: u32, instr: *const [5]u8) ?u32 {
    if (instr[0] != 0xE9) return null;
    const rel = std.mem.readInt(u32, instr[1..5], .little);
    return site +% 5 +% rel;
}

/// Install chained hook at Packet 0x33 dispatch table entry `0x006E0EB0`.
pub fn hookPacket0x33(new_handler: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: *usize = @ptrFromInt(ADDR_PACKET_TABLE_0x33);

    if (VirtualProtect(target, @sizeOf(usize), PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const prev = target.*;
    const handler_addr = @intFromPtr(new_handler);
    if (prev != 0 and prev != handler_addr) {
        g_next_sell_handler = prev;
    }
    target.* = handler_addr;
    g_sell_hook_addr = handler_addr;
    g_sell_hook_installed = true;

    var dummy: u32 = 0;
    _ = VirtualProtect(target, @sizeOf(usize), old_protect, &dummy);
    return true;
}

/// Restore previous Packet 0x33 handler on DLL_PROCESS_DETACH (only if we are still at head of chain).
pub fn unhookPacket0x33() void {
    if (!g_sell_hook_installed) return;
    var old_protect: u32 = 0;
    const target: *usize = @ptrFromInt(ADDR_PACKET_TABLE_0x33);

    if (VirtualProtect(target, @sizeOf(usize), PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return;
    }
    if (target.* == g_sell_hook_addr) {
        target.* = g_next_sell_handler;
    }
    var dummy: u32 = 0;
    _ = VirtualProtect(target, @sizeOf(usize), old_protect, &dummy);
    g_sell_hook_installed = false;
}

/// Install inline jump hook at D2Game_SpawnSuperUnique (`0x005A49B0`), saving original 9 bytes.
pub fn hookSpawnSuperUnique(new_handler: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_SPAWN_SUPER_UNIQUE);

    if (VirtualProtect(target, 9, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    if (!g_su_hook_installed) {
        @memcpy(&g_su_orig_bytes, target[0..9]);
    }

    const jmp = encodeRel32Jmp(@truncate(ADDR_SPAWN_SUPER_UNIQUE), @truncate(@intFromPtr(new_handler)));
    @memcpy(g_su_patched_bytes[0..5], &jmp);
    g_su_patched_bytes[5] = 0x90;
    g_su_patched_bytes[6] = 0x90;
    g_su_patched_bytes[7] = 0x90;
    g_su_patched_bytes[8] = 0x90;
    @memcpy(target[0..9], &g_su_patched_bytes);
    g_su_hook_installed = true;

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 9, old_protect, &dummy);
    return true;
}

/// Restore saved 9 prologue bytes of D2Game_SpawnSuperUnique on DLL_PROCESS_DETACH
/// (only if our exact patched bytes are still present).
pub fn unhookSpawnSuperUnique() void {
    if (!g_su_hook_installed) return;
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_SPAWN_SUPER_UNIQUE);

    if (VirtualProtect(target, 9, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return;
    }
    if (std.mem.eql(u8, target[0..9], &g_su_patched_bytes)) {
        @memcpy(target[0..9], &g_su_orig_bytes);
    }
    var dummy: u32 = 0;
    _ = VirtualProtect(target, 9, old_protect, &dummy);
    g_su_hook_installed = false;
}

// ============================================================================
// Engine Operations (Sole Owner of 1.14d Memory Reads/Writes & Calls)
// ============================================================================

/// Call the next handler in the Packet 0x33 sell dispatch chain.
/// Return value: 0 = success (item sold, gold credited), non-zero = rejected.
pub fn callNextSellHandler(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: u32) i32 {
    return fastcallDynamic(
        NextSellHandlerFn,
        @intCast(g_next_sell_handler),
        .{ pGame, pPlayer, pPacket, nPacketLen },
    );
}

/// SUNIT_GetServerUnit: look up server unit by type (0=player, 1=npc/monster, 4=item) and GUID.
pub fn getServerUnit(pGame: ?*anyopaque, unit_type: u32, unit_id: u32) ?*UnitAny {
    return GetServerUnitFn.call(.{ pGame, unit_type, unit_id });
}

/// Look up the 4-byte item code (e.g. "uar ", "r33 ") for an item class ID from ItemsTxt.
pub fn getItemCode(txt_file_no: u32) ?[4]u8 {
    const GetItemTxtFn = *const fn (u32) callconv(.winapi) ?*anyopaque;
    const getTxt: GetItemTxtFn = @ptrFromInt(ADDR_GET_ITEM_TEXT);
    const raw_txt = getTxt(txt_file_no) orelse return null;
    const txt_bytes: [*]const u8 = @ptrCast(raw_txt);
    var code: [4]u8 = undefined;
    @memcpy(&code, txt_bytes[OFFSET_ITEM_TXT_CODE .. OFFSET_ITEM_TXT_CODE + 4]);
    return code;
}

/// Generate an item into an NPC's shop inventory (ilvl 90 supports all runes 1#~33#).
pub fn generateNpcItem(pNpc: *UnitAny, pGame: ?*anyopaque, item_code: u32, item_level: u32) ?*UnitAny {
    return GenerateNpcItemFn.call(.{
        pNpc,
        item_code,
        pGame,
        1, // is_vendor = 1
        item_level,
        0, // difficulty
        0, // page
    });
}

/// Mark a SuperUnique ID as spawned in D2GameStrc+0x1D30 bitmask with bounds checking.
pub fn markSuperUniqueSpawned(pGame: usize, super_unique_id: u32) bool {
    if (pGame <= 0x10000 or super_unique_id >= MAX_SUPER_UNIQUE_ID) return false;
    const pGameBytes: [*]u8 = @ptrFromInt(pGame);
    const byte_idx = super_unique_id >> 3;
    const bit_mask = @as(u8, 1) << @as(u3, @truncate(super_unique_id & 7));
    pGameBytes[OFFSET_GAME_SUPER_UNIQUE_BITS + byte_idx] |= bit_mask;
    return true;
}

/// Spawn Diablo Clone (Monster ID 333) at (x, y) in pRoom.
pub fn spawnDiabloClone(pGame: usize, pRoom: usize, x: i32, y: i32) ?*UnitAny {
    if (pGame <= 0x10000 or pRoom <= 0x10000) return null;
    const minion_mods: [9]u8 = .{ 1, 0, 0, 0, 0, 0, 0, 0, 0 };
    const guid: u32 = 0xFFFFFFFF; // Allocate sequential unit GUID
    return SpawnMonsterFn.call(.{
        @as(?*anyopaque, @ptrFromInt(pGame)),
        @as(?*anyopaque, @ptrFromInt(pRoom)),
        x,
        y,
        MONSTER_CLASS_DIABLO_CLONE,
        guid,
        0, // seed
        0, // isChampion
        0, // isSuperUnique
        0, // superUniqueId
        &minion_mods,
    });
}

/// Read player's account name (D2ClientStrc+0x1D) and character name (PlayerData+0x00) safely.
pub fn getPlayerIdentity(pPlayer: usize, acc_buf: *[32]u8, char_buf: *[16]u8) PlayerIdentity {
    if (pPlayer <= 0x10000) return .{};
    const pPlayerUnit: *const UnitAny = @ptrFromInt(pPlayer);
    const pDataRaw = pPlayerUnit.pUnitData orelse return .{};
    if (@intFromPtr(pDataRaw) <= 0x10000) return .{};

    const pPlrData: *const PlayerData = @ptrCast(@alignCast(pDataRaw));
    const char_name = sanitizeName(&pPlrData.szName, char_buf);

    var acc_name: []const u8 = "?";
    const pClient = pPlrData.pClient;
    if (pClient > 0x10000) {
        const pAccBytes: [*]const u8 = @ptrFromInt(pClient + OFFSET_CLIENT_ACCOUNT_NAME);
        acc_name = sanitizeName(pAccBytes[0..32], acc_buf);
    }

    return .{ .account = acc_name, .character = char_name };
}

/// Send in-game server announcement via Packet 0x26 (UTF-8 automatically converted to GBK CP936).
pub fn sendPacketToClient(pClient: usize, msg: []const u8, color: u8) void {
    if (pClient <= 0x10000) return;

    var gbk_buf: [256]u8 = undefined;
    const gbk_len = ensureGbkEncoding(msg, &gbk_buf);

    var pkt_buf: [256]u8 = undefined;
    const frame = encodePacket0x26(&pkt_buf, gbk_buf[0..gbk_len], color);

    var args = [3]u32{
        @intCast(frame.len),
        @intFromPtr(frame.ptr),
        ADDR_SEND_PACKET_HELPER,
    };
    // Full pushal/popal protection around non-standard EDI-based 0x0053B280 calling convention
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

/// Send in-game server announcement message to an individual player (with safe pointer checks).
pub fn sendServerMessage(pPlayer: usize, msg: []const u8, color: u8) void {
    if (pPlayer <= 0x10000) return;
    const pPlayerUnit: *const UnitAny = @ptrFromInt(pPlayer);
    const pDataRaw = pPlayerUnit.pUnitData orelse return;
    if (@intFromPtr(pDataRaw) <= 0x10000) return;
    const pPlrData: *const PlayerData = @ptrCast(@alignCast(pDataRaw));
    sendPacketToClient(pPlrData.pClient, msg, color);
}

/// Broadcast in-game server announcement to all unique clients in the game room safely.
pub fn broadcastGameMessage(pGame: usize, msg: []const u8, color: u8) void {
    if (pGame <= 0x10000) return;

    var sent_clients: [16]usize = [_]usize{0} ** 16;
    var client_count: usize = 0;

    var bucket: usize = 0;
    while (bucket < 128) : (bucket += 1) {
        const bucket_addr = pGame + OFFSET_GAME_PLAYER_HASH + bucket * @sizeOf(usize);
        var pUnit: ?*UnitAny = @as(*const ?*UnitAny, @ptrFromInt(bucket_addr)).*;
        while (pUnit) |unit| {
            if (unit.dwType == 0) {
                if (unit.pUnitData) |pDataRaw| {
                    if (@intFromPtr(pDataRaw) > 0x10000) {
                        const pPlrData: *const PlayerData = @ptrCast(@alignCast(pDataRaw));
                        const pClient = pPlrData.pClient;
                        if (pClient > 0x10000) {
                            var already_sent = false;
                            for (sent_clients[0..client_count]) |c| {
                                if (c == pClient) {
                                    already_sent = true;
                                    break;
                                }
                            }
                            if (!already_sent and client_count < 16) {
                                sent_clients[client_count] = pClient;
                                client_count += 1;
                                sendPacketToClient(pClient, msg, color);
                            }
                        }
                    }
                }
            }
            pUnit = unit.pListNext;
        }
    }
}

// ============================================================================
// Pure Internal Seam Tests (Candidate 05)
// ============================================================================

test "encodePacket0x26 strictly aligns header, buf[2]==0x00, color at [8], and length 12+N" {
    var buf: [256]u8 = undefined;
    const frame = encodePacket0x26(&buf, "Diablo Walks the Earth", COLOR_GOLD);
    try std.testing.expectEqual(@as(usize, 12 + 22), frame.len);
    try std.testing.expectEqual(@as(u8, 0x26), frame[0]);
    try std.testing.expectEqual(@as(u8, 0x04), frame[1]);
    try std.testing.expectEqual(@as(u8, 0x00), frame[2]); // Regression lock for historic buf[2] bug
    try std.testing.expectEqual(@as(u8, 0x00), frame[3]);
    try std.testing.expectEqual(@as(u8, COLOR_GOLD), frame[8]);
    try std.testing.expectEqual(@as(u8, 0x00), frame[10]);
    try std.testing.expectEqualStrings("Diablo Walks the Earth", frame[11 .. 11 + 22]);
    try std.testing.expectEqual(@as(u8, 0x00), frame[frame.len - 1]);
}

test "encodePacket0x26 caps payload at 200 bytes" {
    var buf: [256]u8 = undefined;
    const long_msg = [_]u8{'A'} ** 240;
    const frame = encodePacket0x26(&buf, &long_msg, COLOR_GREEN);
    try std.testing.expectEqual(@as(usize, 212), frame.len);
    try std.testing.expectEqual(@as(u8, 0x00), frame[211]);
}

test "sanitizeName extracts valid ASCII and rejects empty or control bytes" {
    var dst: [16]u8 = undefined;
    try std.testing.expectEqualStrings("SorcA", sanitizeName("SorcA\x00garbage", &dst));
    try std.testing.expectEqualStrings("?", sanitizeName("\x00\x00", &dst));
    try std.testing.expectEqualStrings("?", sanitizeName("\x01bad", &dst));
}

test "encodeRel32Jmp handles high Wine/LAA base addresses without overflow" {
    const site: u32 = @truncate(ADDR_SPAWN_SUPER_UNIQUE);
    const targets = [_]u32{ 0x00401000, 0x10002000, 0x80000000, 0x80001234, 0xF1234567 };
    for (targets) |target| {
        const jmp = encodeRel32Jmp(site, target);
        try std.testing.expectEqual(@as(u8, 0xE9), jmp[0]);
        try std.testing.expectEqual(@as(?u32, target), decodeRel32JmpTarget(site, &jmp));
    }
}
