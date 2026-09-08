const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const types = @import("recipe_types.zig");
const unique_reroll = @import("recipes/unique_reroll.zig");
const add_aura = @import("recipes/add_aura.zig");
const ebug_socket = @import("recipes/ebug_socket.zig");



extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;
extern "kernel32" fn CreateFileA(
    lpFileName: [*:0]const u8,
    dwDesiredAccess: win.DWORD,
    dwShareMode: win.DWORD,
    lpSecurityAttributes: ?*anyopaque,
    dwCreationDisposition: win.DWORD,
    dwFlagsAndAttributes: win.DWORD,
    hTemplateFile: ?*anyopaque,
) callconv(.winapi) ?*anyopaque;

extern "kernel32" fn WriteFile(
    hFile: *anyopaque,
    lpBuffer: [*]const u8,
    nNumberOfBytesToWrite: win.DWORD,
    lpNumberOfBytesWritten: ?*win.DWORD,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(.winapi) win.BOOL;
extern "kernel32" fn SetFilePointer(
    hFile: *anyopaque,
    lDistanceToMove: win.LONG,
    lpDistanceToMoveHigh: ?*win.LONG,
    dwMoveMethod: win.DWORD,
) callconv(.winapi) win.DWORD;

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

var g_crit_section: [24]u8 align(4) = [_]u8{0} ** 24;
var g_crit_inited: bool = false;

/// Hot-reload debounce: reload config at most once every 3 seconds to avoid
/// blocking the transmute pipeline with 20+ synchronous INI reads per click.
var g_last_config_tick: u32 = 0;
const CONFIG_RELOAD_INTERVAL_MS: u32 = 3000;

var g_log_handle: ?*anyopaque = null;
var g_log_init: bool = false;

pub var g_config: cfg.Config = .{};

pub fn initLock() void {
    if (!g_crit_inited) {
        InitializeCriticalSection(&g_crit_section);
        g_crit_inited = true;
    }
}

fn getLogHandle() ?*anyopaque {
    if (g_log_init) return g_log_handle;
    g_log_init = true;

    const targets = [_][*:0]const u8{
        "Z:\\mods\\Cube_Enhance.log",
        "Cube_Enhance.log",
        ".\\mods\\Cube_Enhance.log",
    };
    for (targets) |path| {
        // OPEN_ALWAYS (4), FILE_SHARE_READ|FILE_SHARE_WRITE (3)
        const h = CreateFileA(path, 0x40000000, 3, null, 4, 0x80, null);
        if (h != null and @intFromPtr(h.?) != 0xFFFFFFFF) {
            g_log_handle = h;
            return h;
        }
    }
    return null;
}

pub fn logMsg(comptime fmt: []const u8, args: anytype) void {
    if (g_crit_inited) EnterCriticalSection(&g_crit_section);
    defer if (g_crit_inited) LeaveCriticalSection(&g_crit_section);

    var buf: [512:0]u8 = undefined;
    const msg = std.fmt.bufPrintZ(&buf, "[Cube_Enhance] " ++ fmt, args) catch return;

    OutputDebugStringA(msg.ptr);

    if (getLogHandle()) |h| {
        _ = SetFilePointer(h, 0, null, 2); // FILE_END
        var written: win.DWORD = 0;
        _ = WriteFile(h, msg.ptr, @intCast(msg.len), &written, null);
    }
}

/// Scan player inventory for items inside the Horadric Cube (item_location == 3)
fn scanCube(pGame: usize, pPlayer: usize, ctx: *types.RecipeContext) bool {
    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const pInv = pPlayerUnit.pInventory orelse return false;

    ctx.pGame = pGame;
    ctx.pPlayer = pPlayer;
    ctx.player_unit = pPlayerUnit;
    ctx.cube_count = 0;

    var curr = pInv.pFirstItem;
    var safety: usize = 0;
    while (curr) |item| : (safety += 1) {
        if (safety > 512) break;
        if (item.dwType == 4) {
            if (item.pUnitData) |data| {
                const idata: *d2.ItemData = @ptrCast(@alignCast(data));
                if (idata.item_location == 3) {
                    if (ctx.cube_count < 16) {
                        ctx.cube_items[ctx.cube_count] = types.CubeItem{
                            .unit = item,
                            .data = idata,
                            .code = d2.getItemCode(item.dwTxtFileNo),
                            .class_id = item.dwTxtFileNo,
                            .quality = idata.dwQuality,
                            .ilvl = idata.dwItemLevel,
                        };
                        ctx.cube_count += 1;
                    } else {
                        return false;
                    }
                }
            }
        }
        if (item.pUnitData) |data| {
            const idata: *d2.ItemData = @ptrCast(@alignCast(data));
            curr = idata.pNextItem;
        } else {
            break;
        }
    }

    return true;
}

/// Main C2S Packet 0x4F interception callback
pub fn onCubePacket(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) i32 {
    // Packet 0x4F is strictly 7 bytes in 1.14d Game.exe
    if (pGame == 0 or pPlayer == 0 or pPacket == 0 or nPacketLen != 7) return 0;

    const pPktBytes: [*]const u8 = @ptrFromInt(pPacket);
    if (pPktBytes[0] != 0x4F) return 0;

    // Action word at pPacket+1 (0x0018 is the Transmute button in Horadric Cube)
    const action: u16 = @as(u16, pPktBytes[1]) | (@as(u16, pPktBytes[2]) << 8);
    if (action != 0x0018) return 0;

    // Protect global config and cube operations with critical section
    if (g_crit_inited) EnterCriticalSection(&g_crit_section);
    defer if (g_crit_inited) LeaveCriticalSection(&g_crit_section);

    // Hot-reload config at most every CONFIG_RELOAD_INTERVAL_MS.
    // Wrapping subtraction (-%) handles the rare GetTickCount 32-bit rollover correctly.
    const now_tick = GetTickCount();
    if (now_tick -% g_last_config_tick >= CONFIG_RELOAD_INTERVAL_MS) {
        g_config = cfg.Config.load();
        g_last_config_tick = now_tick;
    }
    if (!g_config.enabled) return 0;

    var ctx: types.RecipeContext = undefined;
    if (!scanCube(pGame, pPlayer, &ctx)) return 0;

    // =========================================================================
    // Recipe Pipeline Dispatcher
    // =========================================================================

    // 1. Unique Reroll Recipe
    if (g_config.unique_reroll.enabled) {
        if (unique_reroll.tryMatch(&ctx, &g_config.unique_reroll)) |match| {
            if (unique_reroll.execute(&ctx, match, g_config.debug_log)) {
                return 1; // Handled: block vanilla 0x0054C7C0
            }
        }
    }

    // 2. Aura Recipes 1~4
    const aura_recipes = [_]*const cfg.AuraRecipeConfig{
        &g_config.aura_recipe1,
        &g_config.aura_recipe2,
        &g_config.aura_recipe3,
        &g_config.aura_recipe4,
    };
    for (aura_recipes, 0..) |rcfg, idx| {
        if (rcfg.enabled) {
            if (add_aura.tryMatch(&ctx, rcfg)) |match| {
                if (add_aura.execute(&ctx, match, rcfg, idx + 1, g_config.debug_log)) {
                    return 1; // Handled: block vanilla 0x0054C7C0
                }
            }
        }
    }

    // 3. 1.11 Classic Ebug Socketing (Post-execution Hook)
    // Non-intrusive: let Blizzard native engine run socketing formula and RNG.
    // We only post-process to add the classic +50% Def if an ethereal defense item was socketed.
    if (g_config.ebug_socket.enabled) {
        if (ebug_socket.findEbugCandidate(&ctx)) |candidate| {
            // Call original Blizzard 1.14d cube transmute handler (0x0054C7C0)
            d2.callOriginalPacket0x4F(pGame, pPlayer, pPacket, nPacketLen);

            // Post-execution: check if native engine just socketed this item, and apply +50% Def
            ebug_socket.postProcessEbug(pGame, pPlayer, ctx.player_unit, candidate, g_config.debug_log);

            return 1; // Handled: we already executed vanilla 0x0054C7C0
        }
    }

    // Pass through to vanilla cube processing (0 = execute 0x0054C7C0)
    return 0;
}
