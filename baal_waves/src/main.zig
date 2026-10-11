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

/// Naked assembly hook at 0x0054E761 (Call Site of D2Game_SpawnPresetMonster)
/// Intercepts the original stdcall:
///   EDI = classId (e.g. 544 for Baal Crab)
///   Stack: [pGame, pRoom, nPosX, nPosY, dwMode]
/// Invokes spawner.onPresetSpawnMonster(pGame, pRoom, nPosX, nPosY, dwClassId, dwMode)
/// Replaces returned UnitAny* in saved EAX, cleans up 5 stack arguments with ret 20
pub export fn Hook_PresetMonsterSpawnCall() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // Stack layout after pushal (32 bytes) + pushfl (4 bytes) = 36 bytes:
        // [esp + 36] = ret_addr (0x0054E766)
        // [esp + 40] = pGame
        // [esp + 44] = pRoom
        // [esp + 48] = nPosX
        // [esp + 52] = nPosY
        // [esp + 56] = dwMode
        \\pushl 56(%%esp)         // arg6: dwMode
        \\pushl %%edi             // arg5: dwClassId (from EDI)
        \\pushl 60(%%esp)         // arg4: nPosY ([esp + 52 + 8 = 60])
        \\pushl 60(%%esp)         // arg3: nPosX ([esp + 48 + 12 = 60])
        \\pushl 60(%%esp)         // arg2: pRoom ([esp + 44 + 16 = 60])
        \\pushl 60(%%esp)         // arg1: pGame ([esp + 40 + 20 = 60])
        \\call %[on_spawn:P]
        \\add $24, %%esp
        \\popfl
        \\movl %%eax, 28(%%esp)
        \\popal
        \\ret $20
        :
        : [on_spawn] "X" (&spawner.onPresetSpawnMonster),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        logger.logMsg("Initializing Baal Waves Mod...\n", .{});

        spawner.g_config = cfg.Config.load();

        logger.logMsg("Config: Enabled={d}, HellOnly={d}, Multiplier={d}x, ChamberBaal={d}x, Spread={d}/{d}, Verbose={d}\n", .{
            @as(u32, if (spawner.g_config.enabled) 1 else 0),
            @as(u32, if (spawner.g_config.hell_only) 1 else 0),
            spawner.g_config.multiplier,
            spawner.g_config.chamber_baal_count,
            spawner.g_config.spawn_spread,
            spawner.g_config.chamber_baal_spread,
            @as(u32, if (spawner.g_config.log_verbose) 1 else 0),
        });

        if (d2.hookCallSitePresetSpawn(&Hook_PresetSpawnCall)) {
            logger.logMsg("Successfully hooked PresetSpawnCall at 0x{X:08}!\n", .{
                d2.ADDR_CALL_SITE_PRESET_SPAWN,
            });
        } else {
            logger.logMsg("FAILED to hook PresetSpawnCall at 0x{X:08}!\n", .{
                d2.ADDR_CALL_SITE_PRESET_SPAWN,
            });
        }

        if (d2.hookCallSitePresetMonsterSpawn(&Hook_PresetMonsterSpawnCall)) {
            logger.logMsg("Successfully hooked PresetMonsterSpawnCall at 0x{X:08}!\n", .{
                d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN,
            });
        } else {
            logger.logMsg("FAILED to hook PresetMonsterSpawnCall at 0x{X:08}!\n", .{
                d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN,
            });
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.unhookCallSitePresetSpawn();
        _ = d2.unhookCallSitePresetMonsterSpawn();
        logger.logMsg("Baal Waves Mod detached. Restored original call sites.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
