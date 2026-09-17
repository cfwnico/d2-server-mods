const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const dispatcher = @import("dispatcher.zig");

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

        // If pre_handler returned 1 (handled by custom recipe like Unique Reroll or Aura):
        \\test %%eax, %%eax
        \\jnz .Lhandled

        // If pre_handler returned 0:
        // Restore flags and registers so native 0x0054C7C0 gets exact original state
        \\popfl
        \\popal

        // Stack is now back to entry:
        // [esp + 0]: return address to Game.exe
        // [esp + 4]: pPacket
        // [esp + 8]: nPacketLen
        // ECX = pGame, EDX = pPlayer

        // We want to CALL 0x0054C7C0 (stdcall with 2 args, ret 8) and regain control afterwards!
        // Preserve pGame (ecx) and pPlayer (edx) across the call:
        \\pushl %%ecx      // [esp + 4]: saved pGame
        \\pushl %%edx      // [esp + 0]: saved pPlayer

        // Push args for 0x0054C7C0:
        // [esp + 8]: return address
        // [esp + 12]: pPacket
        // [esp + 16]: nPacketLen
        \\pushl 16(%%esp)  // nPacketLen
        \\pushl 16(%%esp)  // pPacket
        \\movl $0x0054C7C0, %%eax
        \\call *%%eax
        // 0x0054C7C0 completed and executed ret 8, popping the 2 pushed args!

        // Stack is now:
        // [esp + 0]: saved pPlayer
        // [esp + 4]: saved pGame
        // [esp + 8]: return address to Game.exe
        // [esp + 12]: pPacket
        // [esp + 16]: nPacketLen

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
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        dispatcher.initLock();
        dispatcher.logMsg("Initializing Cube Enhance Mod...\n", .{});
        dispatcher.g_config = cfg.Config.load();

        dispatcher.logMsg("Config: GlobalEnable={}, DebugLog={}\n", .{
            dispatcher.g_config.enabled,
            dispatcher.g_config.debug_log,
        });
        dispatcher.logMsg("Unique Reroll: Enable={}, Input1='{s}', Input2='{s}'\n", .{
            dispatcher.g_config.unique_reroll.enabled,
            std.mem.sliceTo(&dispatcher.g_config.unique_reroll.input1_str, 0),
            std.mem.sliceTo(&dispatcher.g_config.unique_reroll.input2_str, 0),
        });

        if (dispatcher.g_config.enabled) {
            if (d2.hookPacket0x4F(&Hook_SCMD_0x4F)) {
                dispatcher.logMsg("Successfully hooked Packet 0x4F at 0x{X:08}!\n", .{d2.ADDR_PACKET_TABLE_0x4F});
            } else {
                dispatcher.logMsg("FAILED to hook Packet 0x4F at 0x{X:08}!\n", .{d2.ADDR_PACKET_TABLE_0x4F});
            }
        } else {
            dispatcher.logMsg("Cube Enhance Mod is DISABLED via config.\n", .{});
        }
    }

    return .TRUE;
}
