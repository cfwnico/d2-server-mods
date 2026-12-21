const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const dispatcher = @import("dispatcher.zig");
const logger = @import("logger.zig");

pub export fn Hook_SCMD_0x4F() callconv(.naked) void {
    asm volatile (
        // 1. Save all general registers and flags
        \\pushal
        \\pushfl

        // 2. Call onCubePacketPre(pGame, pPlayer, pPacket, nPacketLen)
        // Stack offset: 36 bytes pushed (pushal 32 + pushfl 4)
        // [esp + 36]: return address to Game.exe
        // [esp + 40]: pPacket
        // [esp + 44]: nPacketLen
        \\pushl 44(%%esp) // nPacketLen
        \\pushl 44(%%esp) // pPacket
        \\pushl %%edx     // pPlayer
        \\pushl %%ecx     // pGame
        \\call %[pre_handler:P]
        \\add $16, %%esp

        // If pre_handler returned 1 (handled by custom recipe):
        \\test %%eax, %%eax
        \\jnz .Lhandled

        // Restore flags and registers so native 0x0054C7C0 gets exact original state
        \\popfl
        \\popal

        // Preserve pGame (ecx) and pPlayer (edx) across native/chained call:
        \\pushl %%ecx      // [esp + 4]: saved pGame
        \\pushl %%edx      // [esp + 0]: saved pPlayer

        // Push args for original/chained 0x4F handler (stdcall ret 8):
        \\pushl 16(%%esp)  // nPacketLen
        \\pushl 16(%%esp)  // pPacket
        \\movl %[next_ptr:P], %%eax
        \\movl (%%eax), %%eax
        \\call *%%eax

        // Restore pPlayer and pGame for post_handler:
        \\popl %%edx       // restore pPlayer
        \\popl %%ecx       // restore pGame

        // Call onCubePacketPost(pGame, pPlayer):
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[post_handler:P]
        \\add $8, %%esp

        // Return to Game.exe popping pPacket and nPacketLen:
        \\xorl %%eax, %%eax
        \\ret $8

        \\.Lhandled:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [pre_handler] "X" (&dispatcher.onCubePacketPre),
          [post_handler] "X" (&dispatcher.onCubePacketPost),
          [next_ptr] "X" (&d2.g_next_cube_handler),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        logger.initLock();
        var sum_buf: [256]u8 = undefined;
        const summary = dispatcher.init(&sum_buf);

        // Install hook unconditionally so runtime INI hot-reload can toggle Enable=0/1 safely.
        const ok_hook = d2.hookPacket0x4F(&Hook_SCMD_0x4F);
        logger.logMsg("Loaded: {s} | Hook(0x4F={s})\n", .{
            summary,
            if (ok_hook) "OK" else "FAIL",
        });
        if (!ok_hook) {
            logger.logMsg("ERROR: FAILED to hook Packet 0x4F at 0x{X:08}!\n", .{d2.ADDR_PACKET_TABLE_0x4F});
        }
        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        d2.unhookPacket0x4F();
        logger.closeLog();
    }

    return .TRUE;
}
