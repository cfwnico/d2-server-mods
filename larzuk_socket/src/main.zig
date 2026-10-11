const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const socket_hook = @import("socket_hook.zig");

const ORIG_JOIN_BYTES: [5]u8 = [_]u8{ 0xE8, 0x3A, 0xE0, 0x02, 0x00 };
const ORIG_SOCKET_BYTES: [5]u8 = [_]u8{ 0xE8, 0x44, 0xD3, 0x00, 0x00 };
const ORIG_FAIL_BYTES_A2F7: [5]u8 = [_]u8{ 0xE8, 0x04, 0x99, 0xFE, 0xFF };
const ORIG_FAIL_BYTES_A34F: [5]u8 = [_]u8{ 0xE8, 0xAC, 0x98, 0xFE, 0xFF };

/// Naked assembly hook at 0x0052D5E1 (inside D2GAME_ClientJoin)
/// Intercepts fastcall:
///   ECX = pGame
///   EDX = pPlayer (already resolved by Blizzard)
/// Executes socket_hook.onPlayerJoin(pGame, pPlayer)
/// Tail-calls original 0x0055B620
pub export fn Hook_PlayerJoin() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl %edx         // arg2: pPlayer
        \\pushl %ecx         // arg1: pGame
        \\call %[on_join:P]
        \\addl $8, %esp
        \\popfl
        \\popal
        // Tail-call original 0x0055B620
        \\movl $0x0055b620, %eax
        \\jmp *%eax
        :
        : [on_join] "X" (&socket_hook.onPlayerJoin),
    );
}

/// Naked assembly hook at 0x0057A477 (Call Site of ConsumeQuestReward in Larzuk socket interaction)
/// Intercepts fastcall:
///   ECX = pGame
///   EDX = pPlayer
/// Executes socket_hook.onLarzukSocketReward(pGame, pPlayer)
/// Cleans up and returns to 0x0057A47C
pub export fn Hook_LarzukSocketReward() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl %edx         // arg2: pPlayer
        \\pushl %ecx         // arg1: pGame
        \\call %[on_socket:P]
        \\addl $8, %esp
        \\popfl
        \\popal
        \\ret
        :
        : [on_socket] "X" (&socket_hook.onLarzukSocketReward),
    );
}

/// Naked assembly hook at 0x0057A2F7 and 0x0057A34F (Call Sites of 0x00563C00 DropItemAtPlayerCoords)
/// In vanilla 1.14d, when an item cannot be socketed (already socketed, invalid type, etc.),
/// Blizzard drops the item onto the ground. In Harrogath town, dropping an item causes
/// client assertion line 316 (0x6FB55ADB: "Unable to find room for unit...").
/// Intercepts:
///   ECX = pGame
///   EDX = pPlayer
///   [ESP + 4] = dwItemId (pushed before call)
/// Safely returns the item to inventory without dropping it on the ground.
pub export fn Hook_SafeReturnItem() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\movl 0x28(%esp), %eax // dwItemId pushed before call: pushal(32)+pushfl(4)+ret(4) = 40 (0x28)
        \\pushl %eax            // arg3: dwItemId
        \\pushl %edx            // arg2: pPlayer
        \\pushl %ecx            // arg1: pGame
        \\call %[safe_return:P]
        \\addl $12, %esp
        \\popfl
        \\popal
        \\ret $4
        :
        : [safe_return] "X" (&socket_hook.safeReturnTradeItem),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        logger.logMsg("Initializing Larzuk Infinite Socket Mod (v1.0.0)...\n", .{});

        socket_hook.g_config = cfg.Config.load();

        logger.logMsg("Config: Enabled={d}, HellOnly={d}, RequireShenkKill={d}, LogVerbose={d}\n", .{
            @as(u32, if (socket_hook.g_config.enabled) 1 else 0),
            @as(u32, if (socket_hook.g_config.hell_only) 1 else 0),
            @as(u32, if (socket_hook.g_config.require_shenk_kill) 1 else 0),
            @as(u32, if (socket_hook.g_config.log_verbose) 1 else 0),
        });

        // 1. Hook Player Join Call Site (0x0052D5E1)
        if (d2.hookCallSite(d2.ADDR_CLIENT_JOIN_CALL, &Hook_PlayerJoin)) {
            logger.logMsg("Successfully hooked PlayerJoin at 0x{X:08}!\n", .{d2.ADDR_CLIENT_JOIN_CALL});
        } else {
            logger.logMsg("FAILED to hook PlayerJoin at 0x{X:08}!\n", .{d2.ADDR_CLIENT_JOIN_CALL});
        }

        // 2. Hook Larzuk Socket Consume Call Site (0x0057A477)
        if (d2.hookCallSite(d2.ADDR_LARZUK_CONSUME_REWARD_CALL, &Hook_LarzukSocketReward)) {
            logger.logMsg("Successfully hooked LarzukSocketReward at 0x{X:08}!\n", .{d2.ADDR_LARZUK_CONSUME_REWARD_CALL});
        } else {
            logger.logMsg("FAILED to hook LarzukSocketReward at 0x{X:08}!\n", .{d2.ADDR_LARZUK_CONSUME_REWARD_CALL});
        }

        // 3. Hook Larzuk Socket Rejection Call Sites (0x0057A2F7 & 0x0057A34F) to prevent town crash 6fb55adb
        if (d2.hookCallSite(d2.ADDR_LARZUK_FAIL_CALL_A2F7, &Hook_SafeReturnItem)) {
            logger.logMsg("Successfully hooked Larzuk SafeReturnItem at 0x{X:08}!\n", .{d2.ADDR_LARZUK_FAIL_CALL_A2F7});
        } else {
            logger.logMsg("FAILED to hook Larzuk SafeReturnItem at 0x{X:08}!\n", .{d2.ADDR_LARZUK_FAIL_CALL_A2F7});
        }

        if (d2.hookCallSite(d2.ADDR_LARZUK_FAIL_CALL_A34F, &Hook_SafeReturnItem)) {
            logger.logMsg("Successfully hooked Larzuk SafeReturnItem at 0x{X:08}!\n", .{d2.ADDR_LARZUK_FAIL_CALL_A34F});
        } else {
            logger.logMsg("FAILED to hook Larzuk SafeReturnItem at 0x{X:08}!\n", .{d2.ADDR_LARZUK_FAIL_CALL_A34F});
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.unhookCallSite(d2.ADDR_CLIENT_JOIN_CALL, &ORIG_JOIN_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_LARZUK_CONSUME_REWARD_CALL, &ORIG_SOCKET_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_LARZUK_FAIL_CALL_A2F7, &ORIG_FAIL_BYTES_A2F7);
        _ = d2.unhookCallSite(d2.ADDR_LARZUK_FAIL_CALL_A34F, &ORIG_FAIL_BYTES_A34F);
        logger.logMsg("Larzuk Infinite Socket Mod detached. Restored original call sites.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
