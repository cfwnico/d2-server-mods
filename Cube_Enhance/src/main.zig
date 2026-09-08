const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const dispatcher = @import("dispatcher.zig");

pub export fn Hook_SCMD_0x4F() callconv(.naked) void {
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
        \\movl $0x0054C7C0, %%eax
        \\jmp *%%eax
        \\.Lhandled:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&dispatcher.onCubePacket),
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
