const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const spawner = @import("spawner.zig");

/// Naked assembly hook at 0x0054E67E (Call Site of D2Game_SpawnSuperUnique)
/// Intercepts Baal SuperUnique waves 1..5:
///   ECX = pGame
///   EDX = pRoom
///   Stack: [nPosX, nPosY, dwSuperUniqueId]
/// Invokes spawner.onPresetSpawnSuperUnique(pGame, pRoom, nPosX, nPosY, dwSuperUniqueId)
/// Replaces returned UnitAny* in saved EAX, cleans up stack with ret 12
pub export fn Hook_PresetSpawnCall() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 48(%%esp)         // arg5: dwSuperUniqueId
        \\pushl 48(%%esp)         // arg4: nPosY ([esp + 44 + 4 = 48])
        \\pushl 48(%%esp)         // arg3: nPosX ([esp + 40 + 8 = 48])
        \\pushl %%edx             // arg2: pRoom
        \\pushl %%ecx             // arg1: pGame
        \\call %[on_spawn:P]
        \\add $20, %%esp
        \\popfl
        \\movl %%eax, 28(%%esp)
        \\popal
        \\ret $12
        :
        : [on_spawn] "X" (&spawner.onPresetSpawnSuperUnique),
    );
}

/// Naked assembly hook at 0x0054E761 (Call Site of D2Game_SpawnPresetMonster)
/// Intercepts Worldstone Chamber Baal:
///   EDI = classId (544 for Baal Crab)
///   Stack: [pGame, pRoom, nPosX, nPosY, dwMode]
/// Invokes spawner.onPresetSpawnMonster(pGame, pRoom, nPosX, nPosY, dwClassId, dwMode)
/// Replaces returned UnitAny* in saved EAX, cleans up 5 stack arguments with ret 20
pub export fn Hook_PresetMonsterSpawnCall() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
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

/// Relocated original prologue of SERVER_KillMonster (0x0057CCB0)
/// If a previous hook existed (e.g. d2gs.dll's killMonsterShim), chain into it!
/// Otherwise, execute the relocated original 6-byte prologue and jump to 0x0057CCB6.
pub export fn KillMonster_Relocated() callconv(.naked) void {
    asm volatile (
        \\cmpl $0, _prev_killmonster_entry
        \\jne 1f
        \\push %ebp
        \\mov %esp, %ebp
        \\sub $0x20, %esp
        \\push $0x0057CCB6
        \\ret
        \\1:
        \\jmp *_prev_killmonster_entry
    );
}

/// Hook Shim for SERVER_KillMonster (0x0057CCB0)
pub export fn Hook_KillMonsterShim() callconv(.naked) void {
    asm volatile (
        \\push %ebx
        \\push %esi
        \\push %edi
        \\mov %ecx, %esi     // ESI = pGame (callee-saved)
        \\mov %edx, %edi     // EDI = pVictim (callee-saved)

        // Pre-kill hook: disable Annihilus, Torch, Gheed during dungeon drops
        \\push %edi          // arg2: pVictim
        \\push %esi          // arg1: pGame
        \\call %[pre_handler:P]
        \\add $8, %%esp

        // Call reloc (SERVER_KillMonster)
        // Original stack args: bRemove is at [esp+20], pAttacker is at [esp+16]
        \\pushl 20(%%esp)    // bRemove
        \\pushl 20(%%esp)    // pAttacker
        \\mov %edi, %%edx    // EDX = pVictim
        \\mov %esi, %%ecx    // ECX = pGame
        \\call %[reloc:P]    // reloc will ret 8, popping the 2 pushed args

        // Post-kill hook: restore unique charm flags
        \\push %edi          // arg2: pVictim
        \\push %esi          // arg1: pGame
        \\call %[post_handler:P]
        \\add $8, %%esp

        // Call onKillMonster(pGame, pVictim)
        \\movl %%esp, %%ebx
        \\andl $0xFFFFFFF0, %%esp
        \\subl $16, %%esp
        \\movl %edi, 4(%%esp) // pVictim
        \\movl %esi, (%%esp)  // pGame
        \\call %[handler:P]
        \\movl %%ebx, %%esp

        \\pop %edi
        \\pop %esi
        \\pop %ebx
        \\ret $8
        :
        : [reloc] "X" (&KillMonster_Relocated),
          [pre_handler] "X" (&spawner.preKillMonster),
          [post_handler] "X" (&spawner.postKillMonster),
          [handler] "X" (&spawner.onKillMonster),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Hook Trampoline for Game Tick (inside QSERVER_TickAllGames at 0x0052FD19)
pub export fn Hook_GameTick() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\movl %%esp, %%ebx
        \\andl $0xFFFFFFF0, %%esp
        \\subl $16, %%esp
        \\movl %%ecx, (%%esp) // pGame
        \\call %[handler:P]
        \\movl %%ebx, %%esp
        \\popfl
        \\popal
        \\movl $0x0052D870, %%eax
        \\jmp *%%eax
        :
        : [handler] "X" (&spawner.onGameTick),
    );
}

/// Relocated original prologue of D2GAME_SpawnMonster (0x005B23C0)
/// Original bytes: 55 8B EC 83 EC 28 (6 bytes)
/// If a previous hook existed, chain into it.
/// Otherwise, execute relocated prologue and jump to 0x005B23C6.
pub export fn SpawnMonster_Relocated() callconv(.naked) void {
    asm volatile (
        \\cmpl $0, _prev_spawnmonster_entry
        \\jne 1f
        \\push %ebp
        \\mov %esp, %ebp
        \\sub $0x28, %esp
        \\push $0x005B23C6
        \\ret
        \\1:
        \\jmp *_prev_spawnmonster_entry
    );
}

/// Hook Shim for D2GAME_SpawnMonster (0x005B23C0)
/// Fastcall: ECX = pGame, EDX = pOwner
/// Stack:
///   [esp + 0x00]: caller ret addr
///   [esp + 0x04]: nClassId
///   [esp + 0x08]: nMode
///   [esp + 0x0C]: nX
///   [esp + 0x10]: nY
pub export fn Hook_SpawnMonsterShim() callconv(.naked) void {
    asm volatile (
        \\push %ebx
        \\push %esi
        \\push %edi
        \\mov %ecx, %esi     // ESI = pGame (callee-saved)
        \\mov %edx, %edi     // EDI = pOwner (callee-saved)

        \\pushl 16(%%esp)    // arg3: nClassId
        \\push %edi          // arg2: pOwner
        \\push %esi          // arg1: pGame
        \\call %[check_fn:P]
        \\add $12, %%esp

        \\test %eax, %eax
        \\jz 1f

        // Suppressed! Return NULL (EAX = 0) and clean up caller's 16 bytes of arguments (ret $16)
        \\xor %eax, %eax
        \\pop %edi
        \\pop %esi
        \\pop %ebx
        \\ret $16

        \\1:
        // Allowed! Restore registers and tail-call SpawnMonster_Relocated
        \\mov %esi, %ecx
        \\mov %edi, %edx
        \\pop %edi
        \\pop %esi
        \\pop %ebx
        \\jmp %[reloc:P]
        :
        : [check_fn] "X" (&spawner.onCheckSpawnMonster),
          [reloc] "X" (&SpawnMonster_Relocated),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Hook Shim for Game.exe Diablo AI at 0x005E924A
/// Intercepts Diablo boss AI call:
/// Fastcall: ECX = pGame, EDX = pMonster
/// Stack: 4 args (16 bytes = 0x10)
pub export fn Hook_DiabloAiShim() callconv(.naked) void {
    asm volatile (
        \\push %ebx
        \\push %esi
        \\push %edi
        \\mov %ecx, %esi     // ESI = pGame (callee-saved)
        \\mov %edx, %edi     // EDI = pMonster (callee-saved)

        \\push %edi          // arg2: pMonster
        \\push %esi          // arg1: pGame
        \\call %[check_fn:P]
        \\add $8, %%esp

        \\test %eax, %eax
        \\jz 1f

        // Suppressed! (In raid dungeon):
        // Bypass d2gs.dll Uber AI minion spawner, call standard Game.exe boss AI at 0x005E8810
        \\mov %esi, %ecx
        \\mov %edi, %edx
        \\pop %edi
        \\pop %esi
        \\pop %ebx
        \\mov $0x005E8810, %%eax
        \\jmp *%%eax

        \\1:
        // Allowed (outside raid dungeon):
        // Forward to d2gs.dll's Uber AI hook
        \\mov %esi, %ecx
        \\mov %edi, %edx
        \\pop %edi
        \\pop %esi
        \\pop %ebx
        \\jmp *_prev_diablo_ai_call
        :
        : [check_fn] "X" (&spawner.onCheckDiabloAi),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

/// Hook Shim for Game.exe Mephisto minion spawner at 0x005FD200
/// Fastcall: ECX = pGame, EDX = pMonster
/// Stack: 1 arg (ret 4)
pub export fn Hook_MephistoAiShim() callconv(.naked) void {
    asm volatile (
        \\push %ebx
        \\push %esi
        \\push %edi
        \\mov %ecx, %esi     // ESI = pGame (callee-saved)
        \\mov %edx, %edi     // EDI = pMonster (callee-saved)

        \\push %edi          // arg2: pMonster
        \\push %esi          // arg1: pGame
        \\call %[check_fn:P]
        \\add $8, %%esp

        \\test %eax, %eax
        \\jz 1f

        // Suppressed! (In raid dungeon):
        // Do nothing, restore stack and return immediately with ret $4 (Game.exe original behavior)
        \\pop %edi
        \\pop %esi
        \\pop %ebx
        \\ret $4

        \\1:
        // Allowed (outside raid dungeon):
        // Forward to d2gs.dll's Uber Mephisto skeleton spawner
        \\mov %esi, %ecx
        \\mov %edi, %edx
        \\pop %edi
        \\pop %esi
        \\pop %ebx
        \\jmp *_prev_mephisto_ai_call
        :
        : [check_fn] "X" (&spawner.onCheckMephistoAi),
        : .{ .eax = true, .ecx = true, .edx = true, .memory = true }
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        d2.initRng();
        _ = d2.initProhibitedCharmPointers();
        d2.setUniqueCharmsEnabled(true);
        logger.logMsg("Initializing Baal Waves & Raid Mod (PRNG dynamic entropy seeded, unique charm re-roll active)...\n", .{});

        spawner.g_config = cfg.Config.load();
        const cur_cfg = spawner.g_config;

        logger.logMsg("Config: Enabled={d}, HellOnly={d}, FallbackMult={d}x, AutoExitSec={d}, Ticket={s}, Waves={d}\n", .{
            @as(u32, if (cur_cfg.general.enabled) 1 else 0),
            @as(u32, if (cur_cfg.general.hell_only) 1 else 0),
            cur_cfg.general.fallback_multiplier,
            cur_cfg.general.auto_exit_seconds,
            cur_cfg.ticket.item_name,
            cur_cfg.waves.len,
        });

        // 1. Hook Baal waves 1..5 (0x0054E67E)
        if (d2.hookCallSite(d2.ADDR_CALL_SITE_PRESET_SPAWN, &Hook_PresetSpawnCall)) {
            logger.logMsg("Successfully hooked PresetSpawnCall at 0x{X:08}!\n", .{d2.ADDR_CALL_SITE_PRESET_SPAWN});
        } else {
            logger.logMsg("FAILED to hook PresetSpawnCall at 0x{X:08}!\n", .{d2.ADDR_CALL_SITE_PRESET_SPAWN});
        }

        // 2. Hook Worldstone Chamber Baal (0x0054E761)
        if (d2.hookCallSite(d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN, &Hook_PresetMonsterSpawnCall)) {
            logger.logMsg("Successfully hooked PresetMonsterSpawnCall at 0x{X:08}!\n", .{d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN});
        } else {
            logger.logMsg("FAILED to hook PresetMonsterSpawnCall at 0x{X:08}!\n", .{d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN});
        }

        // 3. Hook SERVER_KillMonster (0x0057CCB0)
        if (d2.hookJmp6(d2.ADDR_KILLMONSTER_ENTRY, &Hook_KillMonsterShim)) {
            logger.logMsg("Successfully hooked KillMonster at 0x{X:08}! (prev_hook=0x{X:08})\n", .{ d2.ADDR_KILLMONSTER_ENTRY, d2.prev_killmonster_entry });
        } else {
            logger.logMsg("FAILED to hook KillMonster at 0x{X:08}!\n", .{d2.ADDR_KILLMONSTER_ENTRY});
        }

        // 4. Hook Game Tick (0x0052FD19)
        if (d2.hookCallSite(d2.ADDR_GAME_TICK_CALL, &Hook_GameTick)) {
            logger.logMsg("Successfully hooked GameTick at 0x{X:08}!\n", .{d2.ADDR_GAME_TICK_CALL});
        } else {
            logger.logMsg("FAILED to hook GameTick at 0x{X:08}!\n", .{d2.ADDR_GAME_TICK_CALL});
        }

        // 5. Hook D2GAME_SpawnMonster (0x005B23C0)
        if (d2.hookJmp6(d2.ADDR_SPAWN_MONSTER_ENTRY, &Hook_SpawnMonsterShim)) {
            logger.logMsg("Successfully hooked SpawnMonster at 0x{X:08}! (prev_hook=0x{X:08})\n", .{ d2.ADDR_SPAWN_MONSTER_ENTRY, d2.prev_spawnmonster_entry });
        } else {
            logger.logMsg("FAILED to hook SpawnMonster at 0x{X:08}!\n", .{d2.ADDR_SPAWN_MONSTER_ENTRY});
        }

        // 6. Hook Diablo AI call (0x005E924A)
        if (d2.hookCallSite(d2.ADDR_DIABLO_AI_CALL, &Hook_DiabloAiShim)) {
            logger.logMsg("Successfully hooked DiabloAiCall at 0x{X:08}! (prev_hook=0x{X:08})\n", .{ d2.ADDR_DIABLO_AI_CALL, d2.prev_diablo_ai_call });
        } else {
            logger.logMsg("FAILED to hook DiabloAiCall at 0x{X:08}!\n", .{d2.ADDR_DIABLO_AI_CALL});
        }

        // 7. Hook Mephisto AI spawner (0x005FD200)
        if (d2.hookJmp5(d2.ADDR_MEPHISTO_AI_CALL, &Hook_MephistoAiShim)) {
            logger.logMsg("Successfully hooked MephistoAiCall at 0x{X:08}! (prev_hook=0x{X:08})\n", .{ d2.ADDR_MEPHISTO_AI_CALL, d2.prev_mephisto_ai_call });
        } else {
            logger.logMsg("FAILED to hook MephistoAiCall at 0x{X:08}!\n", .{d2.ADDR_MEPHISTO_AI_CALL});
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.unhookCallSite(d2.ADDR_CALL_SITE_PRESET_SPAWN, &d2.ORIG_CALL_SITE_PRESET_SPAWN_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_CALL_SITE_PRESET_MONSTER_SPAWN, &d2.ORIG_CALL_SITE_PRESET_MONSTER_BYTES);
        _ = d2.unhookJmp6(d2.ADDR_KILLMONSTER_ENTRY, &d2.ORIG_KILLMONSTER_ENTRY_BYTES);
        _ = d2.unhookJmp6(d2.ADDR_SPAWN_MONSTER_ENTRY, &d2.ORIG_SPAWN_MONSTER_ENTRY_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_DIABLO_AI_CALL, &d2.ORIG_DIABLO_AI_CALL_BYTES);
        _ = d2.unhookJmp5(d2.ADDR_MEPHISTO_AI_CALL, &d2.ORIG_MEPHISTO_AI_CALL_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_GAME_TICK_CALL, &d2.ORIG_GAME_TICK_CALL_BYTES);

        logger.logMsg("Baal Waves Mod detached. Restored all hooks.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
