const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const announce_hook = @import("announce_hook.zig");

/// Naked assembly hook at 0x0052D6F2 (inside D2GAME_ClientJoin)
/// Intercepts call to 0x0054AA40 (event broadcast) or a previously chained hook:
///   ECX = pGame
///   EDX = pEventData
///   ESI = pClient
/// Executes previous handler first, then runs announce_hook.onPlayerJoin(pGame, pClient).
pub export fn Hook_ClientJoinEvent() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // Call previous handler (vanilla 0x0054AA40 or chained plugin) with ECX=pGame, EDX=pEventData
        \\pushl %edx
        \\pushl %ecx
        \\call *_prev_client_join_call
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
/// Intercepts call to 0x0052D870 (D2GAME_UpdateGame) or a previously chained hook:
///   ECX = pGame
/// Executes announce_hook.onGameTick(pGame), then tail-calls previous handler.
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
        // Tail-call previous handler (vanilla 0x0052D870 or chained plugin such as baal_waves)
        \\jmp *_prev_game_tick_call
        :
        : [on_tick] "X" (&announce_hook.onGameTick),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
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
        if (d2.hookCallSiteChained(
            d2.ADDR_CLIENT_JOIN_EVENT_CALL,
            &Hook_ClientJoinEvent,
            &d2.prev_client_join_call,
            &d2.join_hook_state,
        )) {
            logger.logMsg("Successfully hooked ClientJoinEvent at 0x{X:08}! (prev_hook=0x{X:08})\n", .{
                d2.ADDR_CLIENT_JOIN_EVENT_CALL,
                d2.prev_client_join_call,
            });
        } else {
            logger.logMsg("FAILED to hook ClientJoinEvent at 0x{X:08}!\n", .{d2.ADDR_CLIENT_JOIN_EVENT_CALL});
        }

        // 2. Hook Game Tick Call Site (0x0052FD19)
        if (d2.hookCallSiteChained(
            d2.ADDR_GAME_TICK_CALL,
            &Hook_GameUpdate,
            &d2.prev_game_tick_call,
            &d2.tick_hook_state,
        )) {
            logger.logMsg("Successfully hooked GameUpdate Tick at 0x{X:08}! (prev_hook=0x{X:08})\n", .{
                d2.ADDR_GAME_TICK_CALL,
                d2.prev_game_tick_call,
            });
        } else {
            logger.logMsg("FAILED to hook GameUpdate Tick at 0x{X:08}!\n", .{d2.ADDR_GAME_TICK_CALL});
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.unhookCallSiteChained(d2.ADDR_CLIENT_JOIN_EVENT_CALL, &d2.join_hook_state);
        _ = d2.unhookCallSiteChained(d2.ADDR_GAME_TICK_CALL, &d2.tick_hook_state);
        logger.logMsg("Server Announcement Mod detached. Restored owned call sites.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
