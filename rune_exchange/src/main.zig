const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const exchange = @import("exchange.zig");
const dc_core = @import("dc_core.zig");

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
        // [esp + 36] = ret_addr
        // [esp + 40] = x
        // [esp + 44] = y
        // [esp + 48] = superUniqueId
        \\pushl 48(%%esp)         // arg5: superUniqueId
        \\pushl 48(%%esp)         // arg4: y ([esp + 44 + 4 = 48])
        \\pushl 48(%%esp)         // arg3: x ([esp + 40 + 8 = 48])
        \\pushl %%edx             // arg2: pRoom
        \\pushl %%ecx             // arg1: pGame
        \\call %[on_superunique:P]
        \\add $20, %%esp
        \\test %%eax, %%eax
        \\jnz .Ldc_spawned
        // Normal SuperUnique spawn: restore registers and execute original 9 bytes from 0x005A49B0:
        // push ebp
        // mov ebp, esp
        // sub esp, 0x110
        \\popfl
        \\popal
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\subl $0x110, %%esp
        \\pushl $0x005A49B9
        \\ret
        \\.Ldc_spawned:
        // Diablo Clone spawned! Overwrite saved EAX in pushal frame (offset 28 from ESP after popfl)
        \\popfl
        \\movl %%eax, 28(%%esp)
        \\popal
        \\ret $12
        :
        : [on_superunique] "X" (&dc_core.onSuperUniqueSpawnCheck),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        exchange.initLock();
        exchange.logMsg("Initializing Rune Exchange & Diablo Clone Unified Mod...\n", .{});
        exchange.g_config = cfg.Config.load();

        exchange.logMsg("Config [RuneExchange]: Enable={d}, TestMode={d}, OnlyAkara={d}, MinRune={d}, MaxRune={d}\n", .{
            @as(u32, if (exchange.g_config.enabled) 1 else 0),
            @as(u32, if (exchange.g_config.test_mode) 1 else 0),
            @as(u32, if (exchange.g_config.only_akara) 1 else 0),
            exchange.g_config.min_rune,
            exchange.g_config.max_rune,
        });

        exchange.logMsg("Config [DiabloClone]: Enable={d}, TriggerItem='{s}', Chance={d}%, Diff={d}\n", .{
            @as(u32, if (exchange.g_config.dc.enabled) 1 else 0),
            &exchange.g_config.dc.trigger_item_code,
            exchange.g_config.dc.trigger_chance,
            exchange.g_config.dc.required_difficulty,
        });

        if (exchange.g_config.enabled or exchange.g_config.dc.enabled) {
            if (d2.hookPacket0x33(&Hook_SCMD_0x33)) {
                exchange.logMsg("Successfully hooked Packet 0x33 at 0x{X:08}!\n", .{d2.ADDR_PACKET_TABLE_0x33});
            } else {
                exchange.logMsg("FAILED to hook Packet 0x33 at 0x{X:08}!\n", .{d2.ADDR_PACKET_TABLE_0x33});
            }
        }

        if (exchange.g_config.dc.enabled) {
            if (d2.hookSpawnSuperUnique(&Hook_D2Game_SpawnSuperUnique)) {
                exchange.logMsg("Successfully hooked D2Game_SpawnSuperUnique at 0x{X:08}!\n", .{d2.ADDR_SPAWN_SUPER_UNIQUE});
            } else {
                exchange.logMsg("FAILED to hook D2Game_SpawnSuperUnique at 0x{X:08}!\n", .{d2.ADDR_SPAWN_SUPER_UNIQUE});
            }
        }
        exchange.flushLogBuffer(); // Flush init-time log messages to disk
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        exchange.closeLog();
    }

    return .TRUE;
}
