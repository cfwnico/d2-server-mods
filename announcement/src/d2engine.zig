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
    dwAct: DWORD, // 0x18
    pAct: ?*anyopaque, // 0x1C
    dwSeed: [2]DWORD, // 0x20
    _28: DWORD, // 0x28
    pPath: ?*anyopaque, // 0x2C
    _30: [5]DWORD, // 0x30
    pStats: ?*anyopaque, // 0x44
    _48: [5]DWORD, // 0x48 .. 0x58
    pStatList: ?*anyopaque, // 0x5C
    pInventory: ?*anyopaque, // 0x60
    _64: [0x80]u8, // 0x64 .. 0xE3
    pHashNext: ?*UnitAny, // 0xE4 (next unit in same hash bucket)
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: ?*anyopaque, // 0x9C (Client handle)
};

pub const D2GameStrc = extern struct {
    _00: [0x6D]u8, // 0x00 .. 0x6C
    nDifficulty: u8, // 0x6D (0=Normal, 1=Nightmare, 2=Hell)
    _6E: [0x3A]u8, // 0x6E .. 0xA7
    dwGameFrame: u32, // 0xA8 (Game frame counter, 25 fps)
};

comptime {
    std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
    std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
    std.debug.assert(@offsetOf(UnitAny, "pPlayerData") == 0x14);
    std.debug.assert(@offsetOf(UnitAny, "pHashNext") == 0xE4);
    std.debug.assert(@offsetOf(PlayerData, "pClient") == 0x9C);
    std.debug.assert(@offsetOf(D2GameStrc, "nDifficulty") == 0x6D);
    std.debug.assert(@offsetOf(D2GameStrc, "dwGameFrame") == 0xA8);
}

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

// Memory addresses in 1.14d Game.exe
// Call site inside D2GAME_ClientJoin (0x0052D5B0): 0x0052D6F2 (call 0x0054AA40)
// ECX = pGame, EDX = pEventData, ESI = pClient
pub const ADDR_CLIENT_JOIN_EVENT_CALL: usize = 0x0052D6F2; // 5 bytes: E8 49 D3 01 00
pub const ADDR_ORIG_CLIENT_JOIN_EVENT_FUNC: usize = 0x0054AA40;

// Call site inside QSERVER_TickAllGames (0x0052FC20): 0x0052FD19 (call 0x0052D870)
// ECX = pGame
pub const ADDR_GAME_TICK_CALL: usize = 0x0052FD19; // 5 bytes: E8 52 DB FF FF
pub const ADDR_ORIG_GAME_UPDATE_FUNC: usize = 0x0052D870;

pub const ADDR_GET_PLAYER_FROM_CLIENT: usize = 0x00537860; // UnitAny* __stdcall(pClient, bActiveOnly)
pub const ADDR_SEND_PACKET_HELPER: usize = 0x0053B280; // EDI=pClient, stack: [len, pData]
pub const ADDR_CMDLINE_ASSERT: usize = 0x00405755; // 2 bytes: 7c 1f

pub const getPlayerFromClient: *const fn (?*anyopaque, BOOL) callconv(.winapi) ?*UnitAny = @ptrFromInt(ADDR_GET_PLAYER_FROM_CLIENT);

/// Bypass Blizzard's 256-byte command line assertion at 0x00405755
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

/// Send in-game server announcement message via Packet 0x26
/// Color codes: 0x00=White, 0x01=Red, 0x02=Green, 0x03=Blue, 0x04=Gold, 0x08=Orange, 0x09=Yellow
pub fn sendPacketToClient(pClient: usize, msg: []const u8, color: u8) void {
    if (pClient <= 0x10000) return; // Strict safety check: must be a valid user-space pointer

    var buf: [256]u8 = undefined;
    @memset(buf[0..256], 0);

    buf[0] = 0x26; // Packet 0x26
    buf[1] = 0x04; // Chat type 4: System Announcement (chat window)
    buf[2] = 0x00; // Fixed: offset 2 must be 0x00 per Packet 0x26 spec (color is at offset 8)
    buf[3] = 0x00;
    // bytes 4..7: dwUnitId = 0 (System)
    buf[8] = color;
    buf[9] = 0x00;
    buf[10] = 0x00; // Empty sender name ("\0")

    const max_len = @min(msg.len, 200);
    @memcpy(buf[11 .. 11 + max_len], msg[0..max_len]);
    buf[11 + max_len] = 0x00; // Null-terminator for message

    const total_len: u32 = @intCast(12 + max_len);

    var args = [3]u32{
        total_len,
        @intFromPtr(&buf),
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

/// Send in-game server announcement message to an individual player
pub fn sendServerMessage(pPlayer: *UnitAny, msg: []const u8, color: u8) void {
    const pData = pPlayer.pPlayerData orelse return;
    const pClient = pData.pClient orelse return;
    const client_addr = @intFromPtr(pClient);
    sendPacketToClient(client_addr, msg, color);
}

/// Broadcast in-game server announcement message to all players in the game room safely.
/// Players are indexed in D2GameStrc unit hash table: offset 0x1120, 128 buckets.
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
                if (unit.pPlayerData) |pData| {
                    if (pData.pClient) |client| {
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
                                sendPacketToClient(client_addr, msg, color);
                            }
                        }
                    }
                }
            }
            // Advance to next unit in this bucket (offset 0xE4 = pHashNext)
            const next_unit_ptr: *const ?*UnitAny = @ptrFromInt(@intFromPtr(unit) + 0xE4);
            pUnit = next_unit_ptr.*;
        }
    }
}
