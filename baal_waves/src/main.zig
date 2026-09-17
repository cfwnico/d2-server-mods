const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const spawner = @import("spawner.zig");

/// Naked assembly hook at 0x0054E67E (Call Site of D2Game_SpawnSuperUnique)
/// Intercepts the original fastcall:
///   ECX = pGame
///   EDX = pRoom
///   Stack: [nPosX, nPosY, dwSuperUniqueId]
/// Invokes spawner.onPresetSpawnSuperUnique(pGame, pRoom, nPosX, nPosY, dwSuperUniqueId)
/// Replaces returned UnitAny* in saved EAX, cleans up stack with ret 12
pub export fn Hook_PresetSpawnCall() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // Stack layout after pushal (32 bytes) + pushfl (4 bytes) = 36 bytes:
        // [esp + 36] = ret_addr (0x0054E683)
        // [esp + 40] = nPosX
        // [esp + 44] = nPosY
        // [esp + 48] = dwSuperUniqueId
        \\pushl 48(%%esp)         // arg5: dwSuperUniqueId
        \\pushl 48(%%esp)         // arg4: nPosY ([esp + 44 + 4 = 48])
        \\pushl 48(%%esp)         // arg3: nPosX ([esp + 40 + 8 = 48])
        \\pushl %%edx             // arg2: pRoom
        \\pushl %%ecx             // arg1: pGame
        \\call %[on_spawn:P]
        \\add $20, %%esp
        // Overwrite saved EAX in pushal frame (offset 28 from ESP after popfl)
        \\popfl
        \\movl %%eax, 28(%%esp)
        \\popal
        \\ret $12
        :
        : [on_spawn] "X" (&spawner.onPresetSpawnSuperUnique),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        logger.logMsg("========================================================================\n", .{});
        logger.logMsg("Initializing Baal Waves Monster Multiplier Mod (baal_waves)...\n", .{});

        spawner.g_config = cfg.Config.load();

        logger.logMsg("Config: Enabled={d}, HellOnly={d}, Multiplier={d}x, SpawnSpread={d}, LogVerbose={d}\n", .{
            @as(u32, if (spawner.g_config.enabled) 1 else 0),
            @as(u32, if (spawner.g_config.hell_only) 1 else 0),
            spawner.g_config.multiplier,
            spawner.g_config.spawn_spread,
            @as(u32, if (spawner.g_config.log_verbose) 1 else 0),
        });

        logger.logMsg("Per-wave overrides: W1={d}x, W2={d}x, W3={d}x, W4={d}x, W5={d}x (0 = use global)\n", .{
            spawner.g_config.wave_multipliers[0],
            spawner.g_config.wave_multipliers[1],
            spawner.g_config.wave_multipliers[2],
            spawner.g_config.wave_multipliers[3],
            spawner.g_config.wave_multipliers[4],
        });

        if (d2.hookCallSitePresetSpawn(&Hook_PresetSpawnCall)) {
            logger.logMsg("Successfully hooked Call Site at 0x{X:08} -> Hook_PresetSpawnCall!\n", .{
                d2.ADDR_CALL_SITE_PRESET_SPAWN,
            });
        } else {
            logger.logMsg("FAILED to hook Call Site at 0x{X:08}!\n", .{
                d2.ADDR_CALL_SITE_PRESET_SPAWN,
            });
        }

        logger.logMsg("========================================================================\n", .{});
        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.unhookCallSitePresetSpawn();
        logger.logMsg("Baal Waves Mod detached. Restored original call site.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
