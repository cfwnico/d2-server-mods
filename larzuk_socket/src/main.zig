const std = @import("std");
const win = std.os.windows;
const policy = @import("larzuk_policy.zig");
const patcher = @import("patcher.zig");

const PAGE_NOACCESS: u32 = 0x01;
const PAGE_READONLY: u32 = 0x02;
const PAGE_READWRITE: u32 = 0x04;
const PAGE_WRITECOPY: u32 = 0x08;
const PAGE_EXECUTE_READ: u32 = 0x20;
const PAGE_EXECUTE_READWRITE: u32 = 0x40;
const PAGE_EXECUTE_WRITECOPY: u32 = 0x80;
const PAGE_GUARD: u32 = 0x100;
const PAGE_READABLE_MASK: u32 = PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY |
    PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;

const MEM_COMMIT: u32 = 0x1000;
const DLL_PROCESS_DETACH: win.DWORD = 0;
const DLL_PROCESS_ATTACH: win.DWORD = 1;

const UNIT_TYPE_ITEM: u32 = 4;
const PUT_ITEM_DEBUG_FILE: u32 = 0x006E15F0;
const PUT_ITEM_DEBUG_LINE: u32 = 0x0C36;

const MEMORY_BASIC_INFORMATION = extern struct {
    BaseAddress: ?*anyopaque,
    AllocationBase: ?*anyopaque,
    AllocationProtect: u32,
    RegionSize: usize,
    State: u32,
    Protect: u32,
    Type: u32,
};

const D2GameStrc = extern struct {
    _00: [0x6D]u8,
    nDifficulty: u8, // 0x6D (0=Normal, 1=Nightmare, 2=Hell)
};

comptime {
    if (@sizeOf(usize) == 4) {
        std.debug.assert(@sizeOf(MEMORY_BASIC_INFORMATION) == 28);
    }
    std.debug.assert(@offsetOf(D2GameStrc, "nDifficulty") == 0x6D);
}

extern "kernel32" fn VirtualQuery(
    lpAddress: ?*const anyopaque,
    lpBuffer: *MEMORY_BASIC_INFORMATION,
    dwLength: usize,
) callconv(.winapi) usize;

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn GetCurrentProcess() callconv(.winapi) ?*anyopaque;

extern "kernel32" fn FlushInstructionCache(
    hProcess: ?*anyopaque,
    lpBaseAddress: ?*const anyopaque,
    dwSize: usize,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn DisableThreadLibraryCalls(
    hLibModule: win.HINSTANCE,
) callconv(.winapi) win.BOOL;

// Vanilla 1.14d __stdcall function pointers
const testQuestBitFn: *const fn (*anyopaque, u32, u32) callconv(.winapi) i32 = @ptrFromInt(@as(usize, patcher.ADDR_TEST_QUEST_BIT));
const setQuestBitFn: *const fn (*anyopaque, u32, u32) callconv(.winapi) void = @ptrFromInt(@as(usize, patcher.ADDR_SET_QUEST_BIT));
const setItemLocationFn: *const fn (*anyopaque, u32) callconv(.winapi) void = @ptrFromInt(@as(usize, patcher.ADDR_SET_ITEM_LOCATION));

/// Production memory-protection adapter satisfying the `patcher` seam.
const Win32Memory = struct {
    fn isReadableRange(addr: u32, len: usize) bool {
        var cur: usize = @as(usize, addr);
        var remaining: usize = len;
        while (remaining > 0) {
            var mbi: MEMORY_BASIC_INFORMATION = undefined;
            if (VirtualQuery(@ptrFromInt(cur), &mbi, @sizeOf(MEMORY_BASIC_INFORMATION)) == 0) {
                return false;
            }
            if (mbi.State != MEM_COMMIT) return false;
            if ((mbi.Protect & PAGE_GUARD) != 0 or (mbi.Protect & PAGE_NOACCESS) != 0) return false;
            if ((mbi.Protect & PAGE_READABLE_MASK) == 0) return false;

            const base_ptr = mbi.BaseAddress orelse return false;
            const base = @intFromPtr(base_ptr);
            if (cur < base) return false;
            const offset = cur - base;
            if (offset >= mbi.RegionSize) return false;

            const avail = mbi.RegionSize - offset;
            if (avail >= remaining) return true;
            if (avail > std.math.maxInt(usize) - cur) return false;
            remaining -= avail;
            cur += avail;
        }
        return true;
    }

    pub fn read(_: Win32Memory, addr: u32, out: []u8) bool {
        if (out.len == 0) return true;
        if (!isReadableRange(addr, out.len)) return false;
        const src: [*]const u8 = @ptrFromInt(@as(usize, addr));
        @memcpy(out, src[0..out.len]);
        return true;
    }

    pub fn writeExecutable(_: Win32Memory, addr: u32, bytes: []const u8) bool {
        if (bytes.len == 0) return true;

        var old_protect: u32 = 0;
        const target: [*]u8 = @ptrFromInt(@as(usize, addr));

        if (VirtualProtect(target, bytes.len, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
            return false;
        }

        @memcpy(target[0..bytes.len], bytes);

        var dummy: u32 = 0;
        _ = VirtualProtect(target, bytes.len, old_protect, &dummy);
        _ = FlushInstructionCache(GetCurrentProcess(), target, bytes.len);
        return true;
    }
};

/// Production D2 1.14d FFI adapter satisfying the `larzuk_policy` engine seam.
/// All inline-asm calls pack arguments into a stack array referenced through
/// EAX, avoiding both `%esp`-relative `"m"` operand UB after `pushl` and
/// register-clobbering conflicts on `ECX`/`EDX`.
const D2EngineAdapter = struct {
    pGame: *D2GameStrc,
    pPlayer: *anyopaque,
    quest_data: ?*anyopaque = null,
    quest_data_loaded: bool = false,

    fn ensureQuestData(self: *D2EngineAdapter) ?*anyopaque {
        if (!self.quest_data_loaded) {
            const raw = fastcall2(
                patcher.ADDR_GET_QUEST_DATA_FOR_GAME,
                @intFromPtr(self.pGame),
                @intFromPtr(self.pPlayer),
            );
            self.quest_data = if (raw == 0) null else @ptrFromInt(raw);
            self.quest_data_loaded = true;
        }
        return self.quest_data;
    }

    pub fn hasQuestData(self: *D2EngineAdapter) bool {
        return self.ensureQuestData() != null;
    }

    pub fn testQuestBit(self: *D2EngineAdapter, quest_id: u32, bit: u32) bool {
        const qdata = self.ensureQuestData() orelse return false;
        return testQuestBitFn(qdata, quest_id, bit) != 0;
    }

    pub fn setQuestBit(self: *D2EngineAdapter, quest_id: u32, bit: u32) void {
        const qdata = self.ensureQuestData() orelse return;
        setQuestBitFn(qdata, quest_id, bit);
    }

    pub fn consumeQuestReward(self: *D2EngineAdapter) void {
        _ = fastcall2(
            patcher.ADDR_LARZUK_CONSUME_REWARD_FUNC,
            @intFromPtr(self.pGame),
            @intFromPtr(self.pPlayer),
        );
    }

    pub fn findItem(self: *D2EngineAdapter, item_id: u32) ?*anyopaque {
        const raw = fastcall3(
            patcher.ADDR_GET_UNIT,
            @intFromPtr(self.pGame),
            UNIT_TYPE_ITEM,
            item_id,
        );
        return if (raw == 0) null else @ptrFromInt(raw);
    }

    pub fn removeItemFromTradeNode(self: *D2EngineAdapter, pItem: *anyopaque) void {
        _ = fastcall3(
            patcher.ADDR_REMOVE_FROM_TRADE,
            @intFromPtr(self.pGame),
            @intFromPtr(pItem),
            @intFromPtr(self.pPlayer),
        );
    }

    pub fn setItemLocation(_: *D2EngineAdapter, pItem: *anyopaque, location: u8) void {
        setItemLocationFn(pItem, location);
    }

    pub fn putItemInInventory(self: *D2EngineAdapter, item_id: u32) bool {
        const args = [6]u32{
            item_id,
            @intFromPtr(self.pPlayer),
            @intFromPtr(self.pGame),
            PUT_ITEM_DEBUG_FILE,
            PUT_ITEM_DEBUG_LINE,
            patcher.ADDR_PUT_ITEM_IN_INV,
        };
        const raw = asm volatile (
            \\movl %[a], %%eax
            \\pushl $0           // pInventory (null = default player inventory)
            \\pushl $1           // bSend (sync packet to client)
            \\pushl $1           // bAutoPut (auto-find free slot)
            \\pushl $0           // nY
            \\pushl $0           // nX
            \\pushl (%%eax)      // dwItemId
            \\pushl 4(%%eax)     // pPlayer
            \\pushl 8(%%eax)     // pGame
            \\movl 12(%%eax), %%ecx
            \\movl 16(%%eax), %%edx
            \\call *20(%%eax)
            : [ret] "={eax}" (-> usize),
            : [a] "r" (&args),
            : .{ .ecx = true, .edx = true, .memory = true }
        );
        return raw != 0;
    }

    fn fastcall2(func_addr: u32, ecx_val: u32, edx_val: u32) usize {
        const args = [3]u32{ ecx_val, edx_val, func_addr };
        return asm volatile (
            \\movl %[a], %%eax
            \\movl (%%eax), %%ecx
            \\movl 4(%%eax), %%edx
            \\call *8(%%eax)
            : [ret] "={eax}" (-> usize),
            : [a] "r" (&args),
            : .{ .ecx = true, .edx = true, .memory = true }
        );
    }

    fn fastcall3(func_addr: u32, ecx_val: u32, edx_val: u32, stack_arg: u32) usize {
        const args = [4]u32{ ecx_val, edx_val, stack_arg, func_addr };
        return asm volatile (
            \\movl %[a], %%eax
            \\pushl 8(%%eax)
            \\movl (%%eax), %%ecx
            \\movl 4(%%eax), %%edx
            \\call *12(%%eax)
            : [ret] "={eax}" (-> usize),
            : [a] "r" (&args),
            : .{ .ecx = true, .edx = true, .memory = true }
        );
    }
};

fn onPlayerJoinEntry(pGame: ?*D2GameStrc, pPlayer: ?*anyopaque) callconv(.c) void {
    const game = pGame orelse return;
    const player = pPlayer orelse return;
    var engine = D2EngineAdapter{ .pGame = game, .pPlayer = player };
    policy.handlePlayerJoin(&engine, game.nDifficulty);
}

fn onLarzukSocketRewardEntry(pGame: ?*D2GameStrc, pPlayer: ?*anyopaque) callconv(.c) void {
    const game = pGame orelse return;
    const player = pPlayer orelse return;
    var engine = D2EngineAdapter{ .pGame = game, .pPlayer = player };
    policy.handleLarzukSocketReward(&engine, game.nDifficulty);
}

fn safeReturnTradeItemEntry(pGame: ?*D2GameStrc, pPlayer: ?*anyopaque, dwItemId: u32) callconv(.c) void {
    const game = pGame orelse return;
    const player = pPlayer orelse return;
    var engine = D2EngineAdapter{ .pGame = game, .pPlayer = player };
    _ = policy.handleSafeReturnTradeItem(&engine, dwItemId);
}

/// Naked assembly hook at 0x0052D5E1 (inside D2GAME_ClientJoin).
/// Intercepts fastcall(ECX=pGame, EDX=pPlayer), runs player-join unlock,
/// and tail-jumps to `ADDR_CLIENT_JOIN_TARGET` without clobbering any register or flags.
pub export fn Hook_PlayerJoin() callconv(.naked) void {
    asm volatile (std.fmt.comptimePrint(
            \\pushal
            \\pushfl
            \\pushl %%edx
            \\pushl %%ecx
            \\call %[on_join:P]
            \\addl $8, %%esp
            \\popfl
            \\popal
            \\pushl $0x{X:08}
            \\ret
        , .{patcher.ADDR_CLIENT_JOIN_TARGET})
        :
        : [on_join] "X" (&onPlayerJoinEntry),
    );
}

/// Naked assembly hook at 0x0057A477 (Call Site of ConsumeQuestReward).
/// Intercepts fastcall(ECX=pGame, EDX=pPlayer) and returns cleanly to 0x0057A47C.
pub export fn Hook_LarzukSocketReward() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[on_socket:P]
        \\addl $8, %%esp
        \\popfl
        \\popal
        \\ret
        :
        : [on_socket] "X" (&onLarzukSocketRewardEntry),
    );
}

/// Naked assembly hook at 0x0057A2F7 and 0x0057A34F (Call Sites of DropItemAtPlayerCoords).
/// Intercepts ECX=pGame, EDX=pPlayer, [ESP+4]=dwItemId and returns item safely to inventory.
pub export fn Hook_SafeReturnItem() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\movl 0x28(%%esp), %%eax
        \\pushl %%eax
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[safe_return:P]
        \\addl $12, %%esp
        \\popfl
        \\popal
        \\ret $4
        :
        : [safe_return] "X" (&safeReturnTradeItemEntry),
    );
}

var g_hooks = patcher.LarzukHooks{};

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: ?*anyopaque) callconv(.winapi) win.BOOL {
    const mem = Win32Memory{};

    if (reason == DLL_PROCESS_ATTACH) {
        _ = DisableThreadLibraryCalls(hinst);
        _ = g_hooks.install(mem, .{
            .join_hook = @intCast(@intFromPtr(&Hook_PlayerJoin)),
            .socket_reward_hook = @intCast(@intFromPtr(&Hook_LarzukSocketReward)),
            .safe_return_hook = @intCast(@intFromPtr(&Hook_SafeReturnItem)),
        });
    } else if (reason == DLL_PROCESS_DETACH and reserved == null) {
        // Only unhook on explicit FreeLibrary; during process termination
        // other threads may still be suspended inside hooked call sites.
        _ = g_hooks.uninstall(mem);
    }

    return .TRUE;
}
