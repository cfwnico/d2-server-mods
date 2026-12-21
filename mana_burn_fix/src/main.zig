const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const logger = @import("logger.zig");

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        logger.logMsg("=====================================================\n", .{});
        logger.logMsg("Initializing Mana Burn Bugfix Mod (v1.0.0 - Native Pure)\n", .{});
        logger.logMsg("Mode: Pure Server-Side / Zero-INI / Blizzard Vanilla Design\n", .{});

        if (d2.applyManaBurnFix()) {
            logger.logMsg("Mana Burn Bugfix applied successfully. 256x drain multiplier eliminated.\n", .{});
        } else {
            logger.logMsg("FATAL: Failed to apply Mana Burn Bugfix patch!\n", .{});
        }
        logger.logMsg("=====================================================\n", .{});

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.restoreManaBurnFix();
        logger.logMsg("Mana Burn Bugfix Mod detached. Restored original instructions.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
