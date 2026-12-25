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

pub const getPlayerFromClient: *const fn (?*anyopaque, BOOL) callconv(.winapi) ?*UnitAny = @ptrFromInt(ADDR_GET_PLAYER_FROM_CLIENT);

/// Chained previous targets for shared 1.14d call sites (default to vanilla functions).
pub export var prev_client_join_call: usize = ADDR_ORIG_CLIENT_JOIN_EVENT_FUNC;
pub export var prev_game_tick_call: usize = ADDR_ORIG_GAME_UPDATE_FUNC;

pub const CallSiteHookState = struct {
    orig_bytes: [5]u8 = [_]u8{0} ** 5,
    patched_bytes: [5]u8 = [_]u8{0} ** 5,
    installed: bool = false,
};

pub var join_hook_state: CallSiteHookState = .{};
pub var tick_hook_state: CallSiteHookState = .{};

/// Encode a 32-bit x86 `CALL rel32` instruction using wrapping unsigned
/// arithmetic so high DLL base addresses (>= 0x80000000 under Wine/LAA) never
/// overflow under `ReleaseSafe`.
pub fn encodeRel32Call(call_site: u32, target: u32) [5]u8 {
    const rel: u32 = target -% call_site -% 5;
    var out: [5]u8 = undefined;
    out[0] = 0xE8;
    std.mem.writeInt(u32, out[1..5], rel, .little);
    return out;
}

/// Decode the target virtual address of a 5-byte x86 `CALL rel32` instruction.
pub fn decodeRel32CallTarget(call_site: u32, instr: *const [5]u8) ?u32 {
    if (instr[0] != 0xE8) return null;
    const rel = std.mem.readInt(u32, instr[1..5], .little);
    return call_site +% 5 +% rel;
}

comptime {
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(@truncate(ADDR_CLIENT_JOIN_EVENT_CALL), @truncate(ADDR_ORIG_CLIENT_JOIN_EVENT_FUNC)), &[_]u8{ 0xE8, 0x49, 0xD3, 0x01, 0x00 }));
    std.debug.assert(std.mem.eql(u8, &encodeRel32Call(@truncate(ADDR_GAME_TICK_CALL), @truncate(ADDR_ORIG_GAME_UPDATE_FUNC)), &[_]u8{ 0xE8, 0x52, 0xDB, 0xFF, 0xFF }));
}

/// Pure call-site chaining logic operating on a 5-byte instruction buffer (host-testable).
pub fn applyChainedCallPatch(
    call_site: u32,
    hook_addr: u32,
    site_bytes: *[5]u8,
    prev_target_out: *usize,
    state: *CallSiteHookState,
) bool {
    const prev = decodeRel32CallTarget(call_site, site_bytes) orelse return false;
    if (prev == hook_addr) {
        return true;
    }

    const patched = encodeRel32Call(call_site, hook_addr);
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

/// Hook a 5-byte `CALL rel32` site with chaining and original-opcode validation.
pub fn hookCallSiteChained(
    addr: usize,
    hook_fn: *const anyopaque,
    prev_target_out: *usize,
    state: *CallSiteHookState,
) bool {
    var old_protect: u32 = 0;
    const target: *[5]u8 = @ptrFromInt(addr);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const ok = applyChainedCallPatch(
        @truncate(addr),
        @truncate(@intFromPtr(hook_fn)),
        target,
        prev_target_out,
        state,
    );

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return ok;
}

/// Restore previous 5 bytes of a chained call site (only if still head of chain).
pub fn unhookCallSiteChained(addr: usize, state: *CallSiteHookState) bool {
    if (!state.installed) return true;
    var old_protect: u32 = 0;
    const target: *[5]u8 = @ptrFromInt(addr);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const restored = revertChainedCallPatch(target, state);

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return restored;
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

test "encodeRel32Call handles high Wine/LAA base addresses without overflow" {
    const site: u32 = @truncate(ADDR_GAME_TICK_CALL);
    const high_targets = [_]u32{ 0x80000000, 0x80001234, 0xF000BEEF, 0xFFFFF000 };
    for (high_targets) |target| {
        const instr = encodeRel32Call(site, target);
        try std.testing.expectEqual(@as(u8, 0xE8), instr[0]);
        try std.testing.expectEqual(@as(?u32, target), decodeRel32CallTarget(site, &instr));
    }
}

test "chained call-site hooks support two plugins in either order and safe LIFO/out-of-order unhook" {
    const site: u32 = @truncate(ADDR_GAME_TICK_CALL);
    const vanilla: u32 = @truncate(ADDR_ORIG_GAME_UPDATE_FUNC);
    const hook_a: u32 = 0x80102030;
    const hook_b: u32 = 0x82304050;

    var mem_bytes = encodeRel32Call(site, vanilla);
    var prev_a: usize = vanilla;
    var state_a: CallSiteHookState = .{};
    var prev_b: usize = vanilla;
    var state_b: CallSiteHookState = .{};

    // Plugin A installs first
    try std.testing.expect(applyChainedCallPatch(site, hook_a, &mem_bytes, &prev_a, &state_a));
    try std.testing.expectEqual(@as(usize, vanilla), prev_a);
    try std.testing.expectEqual(@as(?u32, hook_a), decodeRel32CallTarget(site, &mem_bytes));

    // Self-rehook is a no-op and never introduces a cycle
    try std.testing.expect(applyChainedCallPatch(site, hook_a, &mem_bytes, &prev_a, &state_a));
    try std.testing.expectEqual(@as(usize, vanilla), prev_a);

    // Plugin B installs second on top of A
    try std.testing.expect(applyChainedCallPatch(site, hook_b, &mem_bytes, &prev_b, &state_b));
    try std.testing.expectEqual(@as(usize, hook_a), prev_b);
    try std.testing.expectEqual(@as(?u32, hook_b), decodeRel32CallTarget(site, &mem_bytes));

    // Out-of-order detach of A must NOT clobber B
    try std.testing.expect(!revertChainedCallPatch(&mem_bytes, &state_a));
    try std.testing.expectEqual(@as(?u32, hook_b), decodeRel32CallTarget(site, &mem_bytes));

    // Detach of B restores A's call bytes (not vanilla)
    try std.testing.expect(revertChainedCallPatch(&mem_bytes, &state_b));
    try std.testing.expectEqual(@as(?u32, hook_a), decodeRel32CallTarget(site, &mem_bytes));
}

test "applyChainedCallPatch rejects non-CALL bytes" {
    var bad_bytes = [_]u8{ 0x90, 0x90, 0x90, 0x90, 0x90 };
    var prev: usize = ADDR_ORIG_GAME_UPDATE_FUNC;
    var state: CallSiteHookState = .{};
    try std.testing.expect(!applyChainedCallPatch(@truncate(ADDR_GAME_TICK_CALL), 0x80001234, &bad_bytes, &prev, &state));
    try std.testing.expect(!state.installed);
    try std.testing.expectEqual(ADDR_ORIG_GAME_UPDATE_FUNC, prev);
}
