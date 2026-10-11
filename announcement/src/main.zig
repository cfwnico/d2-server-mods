const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const announce_hook = @import("announce_hook.zig");

const ORIG_JOIN_BYTES: [5]u8 = [_]u8{ 0xE8, 0x49, 0xD3, 0x01, 0x00 };
const ORIG_TICK_BYTES: [5]u8 = [_]u8{ 0xE8, 0x52, 0xDB, 0xFF, 0xFF };

/// Naked assembly hook at 0x0052D6F2 (inside D2GAME_ClientJoin)
/// Intercepts call to 0x0054AA40 (event broadcast):
///   ECX = pGame
///   EDX = pEventData
///   ESI = pClient
/// Executes original 0x0054AA40 first, then runs announce_hook.onPlayerJoin(pGame, pClient).
pub export fn Hook_ClientJoinEvent() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // Call original 0x0054AA40 with ECX=pGame, EDX=pEventData
        \\pushl %edx
        \\pushl %ecx
        \\movl $0x0054aa40, %eax
        \\call *%eax
        \\popl %ecx          // restore pGame
        \\popl %edx          // restore pEventData
        // Now invoke announcement join handler: onPlayerJoin(pGame, pClient)
        \\pushl %esi         // arg2: pClient
        \\pushl %ecx         // arg1: pGame
        \\call %[on_join:P]
        \\addl $8, %esp
        \\popfl
        \\popal
        \\ret
        :
        : [on_join] "X" (&announce_hook.onPlayerJoin),
    );
}

/// Naked assembly hook at 0x0052FD19 (inside QSERVER_TickAllGames)
/// Intercepts call to 0x0052D870 (D2GAME_UpdateGame):
///   ECX = pGame
/// Executes announce_hook.onGameTick(pGame), then tail-calls original 0x0052D870.
pub export fn Hook_GameUpdate() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // Call our periodic announcement tick handler
        \\pushl %ecx         // arg1: pGame
        \\call %[on_tick:P]
        \\addl $4, %esp
        \\popfl
        \\popal
        // Tail-call original 0x0052D870
        \\movl $0x0052d870, %eax
        \\jmp *%eax
        :
        : [on_tick] "X" (&announce_hook.onGameTick),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        logger.logMsg("Initializing Server Announcement Mod (v1.0.0)...\n", .{});

        announce_hook.g_config = cfg.Config.load();

        logger.logMsg("Config: Enabled={d}, JoinEnabled={d}, JoinCount={d}, PeriodicEnabled={d}, IntervalSec={d}, PeriodicMode={d}, PeriodicCount={d}, LogVerbose={d}\n", .{
            @as(u32, if (announce_hook.g_config.enabled) 1 else 0),
            @as(u32, if (announce_hook.g_config.join.enabled) 1 else 0),
            announce_hook.g_config.join.count,
            @as(u32, if (announce_hook.g_config.periodic.enabled) 1 else 0),
            announce_hook.g_config.periodic.interval_seconds,
            announce_hook.g_config.periodic.mode,
            announce_hook.g_config.periodic.count,
            @as(u32, if (announce_hook.g_config.log_verbose) 1 else 0),
        });

        // 1. Hook Client Join Event Call Site (0x0052D6F2)
        if (d2.hookCallSite(d2.ADDR_CLIENT_JOIN_EVENT_CALL, &Hook_ClientJoinEvent)) {
            logger.logMsg("Successfully hooked ClientJoinEvent at 0x{X:08}!\n", .{d2.ADDR_CLIENT_JOIN_EVENT_CALL});
        } else {
            logger.logMsg("FAILED to hook ClientJoinEvent at 0x{X:08}!\n", .{d2.ADDR_CLIENT_JOIN_EVENT_CALL});
        }

        // 2. Hook Game Tick Call Site (0x0052FD19)
        if (d2.hookCallSite(d2.ADDR_GAME_TICK_CALL, &Hook_GameUpdate)) {
            logger.logMsg("Successfully hooked GameUpdate Tick at 0x{X:08}!\n", .{d2.ADDR_GAME_TICK_CALL});
        } else {
            logger.logMsg("FAILED to hook GameUpdate Tick at 0x{X:08}!\n", .{d2.ADDR_GAME_TICK_CALL});
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.unhookCallSite(d2.ADDR_CLIENT_JOIN_EVENT_CALL, &ORIG_JOIN_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_GAME_TICK_CALL, &ORIG_TICK_BYTES);
        logger.logMsg("Server Announcement Mod detached. Restored original call sites.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
