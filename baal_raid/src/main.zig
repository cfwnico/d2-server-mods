const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const raid = @import("raid_manager.zig");

pub var g_orig_0x4F_handler: usize = d2.ADDR_ORIG_SCMD_0x4F;
pub var g_orig_0x13_handler: usize = d2.ADDR_ORIG_SCMD_0x13;

/// Hook Trampoline for Packet 0x4F (Horadric Cube Transmute)
pub export fn Hook_SCMD_0x4F() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // Stack layout after pushal (32) + pushfl (4) = 36 bytes:
        // [esp + 36] = ret_addr
        // [esp + 40] = pPacket
        // [esp + 44] = nPacketLen
        \\pushl 44(%%esp) // nPacketLen
        \\pushl 44(%%esp) // pPacket
        \\pushl %%edx     // pPlayer
        \\pushl %%ecx     // pGame
        \\call %[handler:P]
        \\add $16, %%esp
        \\test %%eax, %%eax
        \\jnz .Lhandled_4F
        \\popfl
        \\popal
        \\movl %[orig_handler], %%eax
        \\jmp *%%eax
        \\.Lhandled_4F:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&raid.onCubePacketPre),
          [orig_handler] "m" (g_orig_0x4F_handler),
    );
}

/// Hook Trampoline for Packet 0x13 (Entity Interact / Red Portal Restriction)
pub export fn Hook_SCMD_0x13() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // [esp + 36] = ret_addr
        // [esp + 40] = pPacket
        // [esp + 44] = nPacketLen
        \\pushl 44(%%esp) // nPacketLen
        \\pushl 44(%%esp) // pPacket
        \\pushl %%edx     // pPlayer
        \\pushl %%ecx     // pGame
        \\call %[handler:P]
        \\add $16, %%esp
        \\test %%eax, %%eax
        \\jnz .Lblocked_13
        \\popfl
        \\popal
        \\movl %[orig_handler], %%eax
        \\jmp *%%eax
        \\.Lblocked_13:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&raid.onInteractPacket),
          [orig_handler] "m" (g_orig_0x13_handler),
    );
}

/// Relocated original prologue of SERVER_SpawnPortal (0x0056D130)
pub export fn SpawnPortal_Relocated() callconv(.naked) void {
    asm volatile (
        \\push %ebp
        \\mov %esp, %ebp
        \\sub $0x10, %esp
        \\push $0x0056D136
        \\ret
    );
}

/// Hook Shim for SERVER_SpawnPortal (0x0056D130)
pub export fn Hook_SpawnPortalShim() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // 36 bytes pushed:
        // [esp + 36] = ret_addr
        // [esp + 40] = pRoom
        // [esp + 44] = nX
        // [esp + 48] = nY
        // [esp + 52] = eDestLevel
        // [esp + 56] = ppPortal
        // [esp + 60] = nClassId
        // [esp + 64] = bIgnore
        \\pushl 64(%%esp) // bIgnore
        \\pushl 64(%%esp) // nClassId
        \\pushl 64(%%esp) // ppPortal
        \\pushl 64(%%esp) // eDestLevel
        \\pushl 64(%%esp) // nY
        \\pushl 64(%%esp) // nX
        \\pushl 64(%%esp) // pRoom
        \\pushl %%edx     // pUnit
        \\pushl %%ecx     // pGame
        \\call %[handler:P]
        \\add $36, %%esp
        \\test %%eax, %%eax
        \\jnz .Lportal_blocked
        \\popfl
        \\popal
        \\jmp %[reloc:P]
        \\.Lportal_blocked:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $28
        :
        : [handler] "X" (&raid.onSpawnPortal),
          [reloc] "X" (&SpawnPortal_Relocated),
    );
}

/// Hook Trampoline at 0x0054E67E (Baal waves 1..5)
pub export fn Hook_PresetSpawnCall() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // [esp + 36] = ret_addr
        // [esp + 40] = nPosX
        // [esp + 44] = nPosY
        // [esp + 48] = dwSuperUniqueId
        \\pushl 48(%%esp) // arg5: dwSuperUniqueId
        \\pushl 48(%%esp) // arg4: nPosY
        \\pushl 48(%%esp) // arg3: nPosX
        \\pushl %%edx     // arg2: pRoom
        \\pushl %%ecx     // arg1: pGame
        \\call %[on_spawn:P]
        \\add $20, %%esp
        \\popfl
        \\movl %%eax, 28(%%esp)
        \\popal
        \\ret $12
        :
        : [on_spawn] "X" (&raid.onPresetSpawnSuperUnique),
    );
}

/// Hook Trampoline at 0x0054E761 (Worldstone Chamber Baal)
pub export fn Hook_PresetMonsterSpawnCall() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // [esp + 36] = ret_addr
        // [esp + 40] = pGame
        // [esp + 44] = pRoom
        // [esp + 48] = nPosX
        // [esp + 52] = nPosY
        // [esp + 56] = dwMode
        \\pushl 56(%%esp) // arg6: dwMode
        \\pushl %%edi     // arg5: dwClassId
        \\pushl 60(%%esp) // arg4: nPosY
        \\pushl 60(%%esp) // arg3: nPosX
        \\pushl 60(%%esp) // arg2: pRoom
        \\pushl 60(%%esp) // arg1: pGame
        \\call %[on_spawn:P]
        \\add $24, %%esp
        \\popfl
        \\movl %%eax, 28(%%esp)
        \\popal
        \\ret $20
        :
        : [on_spawn] "X" (&raid.onPresetSpawnMonster),
    );
}

/// Relocated original prologue of SERVER_KillMonster (0x0057CCB0)
pub export fn KillMonster_Relocated() callconv(.naked) void {
    asm volatile (
        \\push %ebp
        \\mov %esp, %ebp
        \\sub $0x20, %esp
        \\push $0x0057CCB6
        \\ret
    );
}

/// Hook Shim for SERVER_KillMonster (0x0057CCB0)
pub export fn Hook_KillMonsterShim() callconv(.naked) void {
    asm volatile (
        \\push %ecx         // save pGame
        \\push %edx         // save pVictim
        \\pushl 16(%%esp)   // bRemove
        \\pushl 16(%%esp)   // pAttacker
        \\mov 8(%%esp), %%edx
        \\mov 12(%%esp), %%ecx
        \\call %[reloc:P]
        \\pop %%edx         // restore pVictim
        \\pop %%ecx         // restore pGame
        \\push %%edx
        \\push %%ecx
        \\call %[handler:P]
        \\add $8, %%esp
        \\ret $8
        :
        : [reloc] "X" (&KillMonster_Relocated),
          [handler] "X" (&raid.onKillMonster),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Hook Trampoline for Game Tick (inside QSERVER_TickAllGames at 0x0052FD19)
pub export fn Hook_GameTick() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl %%ecx // pGame
        \\call %[handler:P]
        \\add $4, %%esp
        \\popfl
        \\popal
        \\movl $0x0052D870, %%eax
        \\jmp *%%eax
        :
        : [handler] "X" (&raid.onGameTick),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        logger.logMsg("Initializing Baal Raid Mod...\n", .{});

        raid.g_config = cfg.Config.load();
        const cur_cfg = raid.g_config;

        logger.logMsg("Config: Enabled={d}, HellOnly={d}, SingleOnly={d}, AutoExitSec={d}, Recipe='{s}', DestLvl={d}\n", .{
            @as(u32, if (cur_cfg.enabled) 1 else 0),
            @as(u32, if (cur_cfg.hell_only) 1 else 0),
            @as(u32, if (cur_cfg.single_player_only) 1 else 0),
            cur_cfg.auto_exit_seconds,
            &cur_cfg.recipe.input1_code,
            cur_cfg.recipe.portal_dest_level,
        });

        // 1. Hook Packet 0x4F (Cube Transmute)
        const pTable0x4F: *const usize = @ptrFromInt(d2.ADDR_PACKET_TABLE_0x4F);
        if (pTable0x4F.* != 0) {
            g_orig_0x4F_handler = pTable0x4F.*;
        }
        if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x4F, @intFromPtr(&Hook_SCMD_0x4F))) {
            logger.logMsg("Successfully hooked Packet 0x4F at 0x{X:08} (chained from 0x{X:08})!\n", .{
                d2.ADDR_PACKET_TABLE_0x4F,
                g_orig_0x4F_handler,
            });
        } else {
            logger.logMsg("FAILED to hook Packet 0x4F!\n", .{});
        }

        // 2. Hook Packet 0x13 (Entity Interact)
        const pTable0x13: *const usize = @ptrFromInt(d2.ADDR_PACKET_TABLE_0x13);
        if (pTable0x13.* != 0) {
            g_orig_0x13_handler = pTable0x13.*;
        }
        if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x13, @intFromPtr(&Hook_SCMD_0x13))) {
            logger.logMsg("Successfully hooked Packet 0x13 at 0x{X:08} (chained from 0x{X:08})!\n", .{
                d2.ADDR_PACKET_TABLE_0x13,
                g_orig_0x13_handler,
            });
        } else {
            logger.logMsg("FAILED to hook Packet 0x13!\n", .{});
        }

        // 3. Hook SERVER_SpawnPortal (0x0056D130)
        if (d2.hookJmp6(d2.ADDR_SPAWN_PORTAL_ENTRY, &Hook_SpawnPortalShim)) {
            logger.logMsg("Successfully hooked SpawnPortal at 0x{X:08}!\n", .{d2.ADDR_SPAWN_PORTAL_ENTRY});
        } else {
            logger.logMsg("FAILED to hook SpawnPortal!\n", .{});
        }

        // 4. Hook Baal waves 1..5 (0x0054E67E)
        if (d2.hookCallSite(d2.ADDR_CALL_SITE_PRESET_SPAWN, &Hook_PresetSpawnCall)) {
            logger.logMsg("Successfully hooked PresetSpawnCall at 0x{X:08}!\n", .{d2.ADDR_CALL_SITE_PRESET_SPAWN});
        } else {
            logger.logMsg("FAILED to hook PresetSpawnCall!\n", .{});
        }

        // 5. Hook Worldstone Chamber Baal (0x0054E761)
        if (d2.hookCallSite(d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN, &Hook_PresetMonsterSpawnCall)) {
            logger.logMsg("Successfully hooked PresetMonsterSpawnCall at 0x{X:08}!\n", .{d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN});
        } else {
            logger.logMsg("FAILED to hook PresetMonsterSpawnCall!\n", .{});
        }

        // 6. Hook SERVER_KillMonster (0x0057CCB0)
        if (d2.hookJmp6(d2.ADDR_KILLMONSTER_ENTRY, &Hook_KillMonsterShim)) {
            logger.logMsg("Successfully hooked KillMonster at 0x{X:08}!\n", .{d2.ADDR_KILLMONSTER_ENTRY});
        } else {
            logger.logMsg("FAILED to hook KillMonster!\n", .{});
        }

        // 7. Hook Game Tick (0x0052FD19)
        if (d2.hookCallSite(d2.ADDR_GAME_TICK_CALL, &Hook_GameTick)) {
            logger.logMsg("Successfully hooked GameTick at 0x{X:08}!\n", .{d2.ADDR_GAME_TICK_CALL});
        } else {
            logger.logMsg("FAILED to hook GameTick!\n", .{});
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.hookAddress(d2.ADDR_PACKET_TABLE_0x4F, g_orig_0x4F_handler);
        _ = d2.hookAddress(d2.ADDR_PACKET_TABLE_0x13, g_orig_0x13_handler);
        _ = d2.unhookJmp6(d2.ADDR_SPAWN_PORTAL_ENTRY, &d2.ORIG_SPAWN_PORTAL_ENTRY_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_CALL_SITE_PRESET_SPAWN, &d2.ORIG_CALL_SITE_PRESET_SPAWN_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN, &d2.ORIG_CALL_SITE_PRESET_MONSTER_BYTES);
        _ = d2.unhookJmp6(d2.ADDR_KILLMONSTER_ENTRY, &d2.ORIG_KILLMONSTER_ENTRY_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_GAME_TICK_CALL, &d2.ORIG_GAME_TICK_CALL_BYTES);

        logger.logMsg("Baal Raid Mod detached. Restored all hooks.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
