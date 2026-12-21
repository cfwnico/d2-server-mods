const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const exchange = @import("exchange.zig");
const logger = @import("logger.zig");

pub export fn Hook_SCMD_0x33() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)
        \\pushl 44(%%esp)
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[handler:P]
        \\add $16, %%esp
        \\test %%eax, %%eax
        \\jnz .Lhandled
        \\popfl
        \\popal
        \\movl %[next_ptr:P], %%eax
        \\movl (%%eax), %%eax
        \\jmp *%%eax
        \\.Lhandled:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&exchange.onSellPacket),
          [next_ptr] "X" (&d2.g_next_sell_handler),
    );
}

pub export fn Hook_D2Game_SpawnSuperUnique() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        // Stack layout after pushal (32 bytes) + pushfl (4 bytes) = 36 bytes:
        // [esp + 36] = ret_addr, [esp + 40] = x, [esp + 44] = y, [esp + 48] = superUniqueId
        \\pushl 48(%%esp)         // arg5: superUniqueId
        \\pushl 48(%%esp)         // arg4: y
        \\pushl 48(%%esp)         // arg3: x
        \\pushl %%edx             // arg2: pRoom
        \\pushl %%ecx             // arg1: pGame
        \\call %[on_superunique:P]
        \\add $20, %%esp
        \\test %%eax, %%eax
        \\jnz .Ldc_spawned
        // Normal SuperUnique spawn: restore registers and replay original 9 prologue bytes of 0x005A49B0
        \\popfl
        \\popal
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\subl $0x110, %%esp
        \\pushl $0x005A49B9
        \\ret
        \\.Ldc_spawned:
        // Diablo Clone spawned! Overwrite saved EAX in pushal frame (offset 28 after popfl)
        \\popfl
        \\movl %%eax, 28(%%esp)
        \\popal
        \\ret $12
        :
        : [on_superunique] "X" (&exchange.onSuperUniqueSpawnCheck),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Bypass Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        var sum_buf: [256]u8 = undefined;
        const summary = exchange.init(&sum_buf);

        // Install BOTH hooks unconditionally so runtime INI hot-reload can toggle either feature safely.
        const ok_sell = d2.hookPacket0x33(&Hook_SCMD_0x33);
        const ok_su = d2.hookSpawnSuperUnique(&Hook_D2Game_SpawnSuperUnique);

        logger.logMsg("Loaded: {s} | Hooks(0x33={s}, SpawnSU={s})\n", .{
            summary,
            if (ok_sell) "OK" else "FAIL",
            if (ok_su) "OK" else "FAIL",
        });
        if (!ok_sell) {
            logger.logMsg("ERROR: FAILED to hook Packet 0x33 at 0x{X:08}!\n", .{d2.ADDR_PACKET_TABLE_0x33});
        }
        if (!ok_su) {
            logger.logMsg("ERROR: FAILED to hook D2Game_SpawnSuperUnique at 0x{X:08}!\n", .{d2.ADDR_SPAWN_SUPER_UNIQUE});
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        d2.unhookSpawnSuperUnique();
        d2.unhookPacket0x33();
        logger.closeLog();
    }

    return .TRUE;
}
