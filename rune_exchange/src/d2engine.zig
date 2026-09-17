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
    pUnitData: ?*anyopaque, // 0x14 (if type==4 -> ItemData, if type==0 -> PlayerData)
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
    _80: [0x64]u8, // 0x80 .. 0xE4 (100 bytes)
    pListNext: ?*UnitAny, // 0xE4 (hash table next unit in bucket)
};

comptime {
    std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
    std.debug.assert(@offsetOf(UnitAny, "dwTxtFileNo") == 0x04);
    std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
    std.debug.assert(@offsetOf(UnitAny, "dwMode") == 0x10);
    std.debug.assert(@offsetOf(UnitAny, "pUnitData") == 0x14);
    std.debug.assert(@offsetOf(UnitAny, "pInventory") == 0x60);
    std.debug.assert(@offsetOf(UnitAny, "pListNext") == 0xE4);
}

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

comptime {
    std.debug.assert(@offsetOf(ItemData, "dwQuality") == 0x00);
    std.debug.assert(@offsetOf(ItemData, "dwItemFlags") == 0x18);
    std.debug.assert(@offsetOf(ItemData, "pOwnerInventory") == 0x5C);
    std.debug.assert(@offsetOf(ItemData, "pNextItem") == 0x64);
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

/// Memory addresses in 1.14d Game.exe
pub const ADDR_PACKET_TABLE_0x33: usize = 0x006E0EB0;
pub const ADDR_ORIG_SCMD_0x33: usize = 0x0054BB20;
pub const ADDR_SERVER_SPAWN_MONSTER: usize = 0x005A4440;
pub const ADDR_SPAWN_SUPER_UNIQUE: usize = 0x005A49B0;
pub const ADDR_SEND_PACKET_HELPER: usize = 0x0053B280;
pub const ADDR_SUNIT_GET_SERVER_UNIT: usize = 0x00552F60;
pub const ADDR_ITEMS_REMOVE_AND_FREE: usize = 0x00557FD0;
pub const ADDR_GET_ITEM_CLASSID_BY_CODE: usize = 0x00633680;
pub const ADDR_GET_ITEM_TEXT: usize = 0x006335F0;
pub const ADDR_GENERATE_NPC_ITEM: usize = 0x00576330;

// ============================================================================
// Fastcall Calling Convention Helper for x86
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
        .int => @as(u32, @bitCast(@as(i32, @intCast(val)))),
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

pub fn fastcall(comptime addr: u32, comptime FnType: type) type {
    const info = @typeInfo(FnType).@"fn";
    const params = info.params;
    const n = params.len;
    const RetType = info.return_type orelse void;
    const has_ret = RetType != void;
    const Tuple = std.meta.ArgsTuple(FnType);

    return struct {
        pub inline fn call(args: Tuple) RetType {
            var buf: ArgsArray(FnType) = undefined;
            inline for (0..n) |i| {
                buf[i] = argToU32(params[i].type.?, args[i]);
            }

            const asm_str = comptime buildFastcallAsm(n);

            if (comptime has_ret) {
                const raw = asm volatile (asm_str
                    : [ret] "={eax}" (-> u32),
                    : [buf] "r" (&buf),
                      [func] "r" (addr),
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
                      [func] "r" (addr),
                    : .{ .ecx = true, .edx = true, .memory = true }
                );
            }
        }
    };
}

/// SERVER_SpawnMonster @ 0x005A4440
pub const SpawnMonster = fastcall(0x005A4440, fn (?*anyopaque, ?*anyopaque, i32, i32, u32, u32, u32, i32, i32, u32, [*]const u8) ?*UnitAny);

/// Next handler in Packet 0x33 sell dispatch chain (default to original 0x0054BB20)
pub export var g_next_sell_handler: usize = ADDR_ORIG_SCMD_0x33;

/// Hook installation helper: patches the pointer at `0x006E0EB0`
pub fn hookPacket0x33(new_handler: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: *usize = @ptrFromInt(ADDR_PACKET_TABLE_0x33);

    if (VirtualProtect(target, @sizeOf(usize), PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const prev = target.*;
    if (prev != 0 and prev != @intFromPtr(new_handler)) {
        g_next_sell_handler = prev;
    }
    target.* = @intFromPtr(new_handler);

    var dummy: u32 = 0;
    _ = VirtualProtect(target, @sizeOf(usize), old_protect, &dummy);
    return true;
}

/// Bypass Blizzard's 256-byte command line assertion at 0x00405755:
/// In retail Game.exe, 0x00405755 is `jl 0x405776` (7c 1f) checking `strlen(cmdline) < 256`.
/// When multiple mod DLLs are passed via `--loaddll`, the total command line exceeds 256 bytes,
/// causing a fatal halt. Patching `7c 1f` to `eb 1f` (jmp 0x405776) safely bypasses this assert.
pub fn patchCommandLineAssert() bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(0x00405755);

    if (VirtualProtect(target, 2, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    target[0] = 0xEB; // JMP rel8
    target[1] = 0x1F;

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 2, old_protect, &dummy);
    return true;
}

/// Hook installation for D2Game_SpawnSuperUnique at 0x005A49B0:
/// Replaces first 9 bytes with `jmp rel32` + 4 NOPs
pub fn hookSpawnSuperUnique(new_handler: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_SPAWN_SUPER_UNIQUE);

    if (VirtualProtect(target, 9, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const rel: i32 = @as(i32, @intCast(@as(isize, @bitCast(@intFromPtr(new_handler))) - @as(isize, @bitCast(ADDR_SPAWN_SUPER_UNIQUE)) - 5));
    const rb: [4]u8 = @bitCast(rel);

    target[0] = 0xE9; // JMP rel32
    target[1] = rb[0];
    target[2] = rb[1];
    target[3] = rb[2];
    target[4] = rb[3];
    target[5] = 0x90; // NOP
    target[6] = 0x90; // NOP
    target[7] = 0x90; // NOP
    target[8] = 0x90; // NOP

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 9, old_protect, &dummy);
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
    // bytes 4..7: unit_id = 0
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
    // Use pushal/popal to save and restore ALL general-purpose registers around the call.
    // This protects against 0x0053B280's non-standard calling convention potentially
    // clobbering callee-saved registers (ebx, esi, ebp), without exhausting x86 register pool.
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
pub fn sendServerMessage(pPlayer: usize, msg: []const u8, color: u8) void {
    const pPlayerUnit: *const UnitAny = @ptrFromInt(pPlayer);
    const pUnitData = pPlayerUnit.pUnitData orelse return;
    const pClient: usize = @as(*align(1) const usize, @ptrFromInt(@intFromPtr(pUnitData) + 0x9C)).*;
    sendPacketToClient(pClient, msg, color);
}

/// Broadcast in-game server announcement message to all players in the game room safely.
/// Players are indexed in D2GameStrc unit hash table: offset 0x1120, 128 buckets.
pub fn broadcastGameMessage(pGame: usize, msg: []const u8, color: u8) void {
    if (pGame == 0) return;

    var sent_clients: [16]usize = [_]usize{0} ** 16;
    var client_count: usize = 0;

    var bucket: usize = 0;
    while (bucket < 128) : (bucket += 1) {
        const bucket_addr = pGame + 0x1120 + bucket * @sizeOf(usize);
        var pUnit: ?*UnitAny = @as(*const ?*UnitAny, @ptrFromInt(bucket_addr)).*;
        while (pUnit) |unit| {
            if (unit.dwType == 0) { // Player
                if (unit.pUnitData) |pData| {
                    const pClient: usize = @as(*align(1) const usize, @ptrFromInt(@intFromPtr(pData) + 0x9C)).*;
                    if (pClient > 0x10000) {
                        // Avoid duplicate sends to the same client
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
            pUnit = unit.pListNext;
        }
    }
}

/// SUNIT_GetServerUnit: (pGame [ECX], eUnitType [EDX], dwUnitId [stack])
pub fn getServerUnit(pGame: ?*anyopaque, unit_type: u32, unit_id: u32) ?*UnitAny {
    var buf = [2]u32{ unit_id, ADDR_SUNIT_GET_SERVER_UNIT };
    const raw = asm volatile (
        \\pushl (%[buf])
        \\movl %[g], %%ecx
        \\movl %[t], %%edx
        \\call *4(%[buf])
        : [ret] "={eax}" (-> usize),
        : [buf] "r" (&buf),
          [g] "r" (@intFromPtr(pGame)),
          [t] "r" (unit_type),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}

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

/// Get item class ID by 4-byte packed code (stdcall, 1 arg, ret 4)
pub fn getItemClassIdByCode(code: u32) i32 {
    const Fn = *const fn (u32) callconv(.winapi) i32;
    const ptr: Fn = @ptrFromInt(ADDR_GET_ITEM_CLASSID_BY_CODE);
    return ptr(code);
}

/// Generate NPC Item: ECX=pNpc, EDX=itemCode, stack: [pGame, 1, itemLevel, difficulty, page]
pub fn generateNpcItem(pNpc: *UnitAny, pGame: ?*anyopaque, itemCode: u32, itemLevel: u32) ?*UnitAny {
    var buf = [6]u32{
        @intFromPtr(pGame),
        1, // is_vendor = 1
        itemLevel,
        0, // difficulty
        0, // page
        ADDR_GENERATE_NPC_ITEM,
    };
    const raw = asm volatile (
        \\pushl 16(%[buf])
        \\pushl 12(%[buf])
        \\pushl 8(%[buf])
        \\pushl 4(%[buf])
        \\pushl (%[buf])
        \\movl %[npc], %%ecx
        \\movl %[code], %%edx
        \\call *20(%[buf])
        : [ret] "={eax}" (-> usize),
        : [buf] "r" (&buf),
          [npc] "r" (@intFromPtr(pNpc)),
          [code] "r" (itemCode),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw == 0) null else @ptrFromInt(raw);
}
