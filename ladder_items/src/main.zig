const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const ladder = @import("ladder.zig");

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        ladder.initLock();
        ladder.logMsg("Initializing Ladder Items Mod...\n", .{});
        ladder.g_config = cfg.Config.load();

        ladder.logMsg("Config: Enable={}, Runewords={}, CubeRecipes={}, UniqueItems={}, DebugLog={}\n", .{
            ladder.g_config.enabled,
            ladder.g_config.enable_runewords,
            ladder.g_config.enable_cube_recipes,
            ladder.g_config.enable_unique_items,
            ladder.g_config.debug_log,
        });

        if (ladder.g_config.enabled) {
            const hThread = d2.CreateThread(null, 0, &ladder.initWorkerThread, null, 0, null);
            if (hThread != null) {
                ladder.logMsg("Successfully created background table watcher thread!\n", .{});
            } else {
                ladder.logMsg("CRITICAL ERROR: Failed to create table watcher thread!\n", .{});
            }
        } else {
            ladder.logMsg("Ladder Items Mod is DISABLED via config.\n", .{});
        }
    }

    return .TRUE;
}
