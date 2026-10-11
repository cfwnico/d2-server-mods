const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");
const cow_hook = @import("cow_hook.zig");

const ORIG_CHECK_BYTES: [5]u8 = [_]u8{ 0xE8, 0x97, 0x81, 0x0C, 0x00 };
const ORIG_PARTY_SET_BYTES: [5]u8 = [_]u8{ 0xE8, 0xFD, 0x84, 0x0C, 0x00 };
const ORIG_KILLER_SET_BYTES: [5]u8 = [_]u8{ 0xE8, 0x65, 0x84, 0x0C, 0x00 };

/// Intercepts testQuestBit call at 0x00594174 (inside Cow Portal handler 0x00594140)
/// stdcall(pQuestData, questId, bit) -> BOOL
pub export fn Hook_CheckCowKingBit(pQuestData: ?*anyopaque, questId: u32, bit: u32) callconv(.winapi) i32 {
    if (cow_hook.onCheckCowKingBit(pQuestData, questId, bit)) |res| {
        return res;
    }
    return d2.testQuestBit(pQuestData, questId, bit);
}

/// Intercepts setQuestBit call at 0x00593E5E (Cow Level party members when Cow King dies)
/// stdcall(pQuestData, questId, bit) -> void
pub export fn Hook_PartySetCowKingBit(pQuestData: ?*anyopaque, questId: u32, bit: u32) callconv(.winapi) void {
    if (cow_hook.onSetCowKingBit(pQuestData, questId, bit)) {
        return;
    }
    d2.setQuestBit(pQuestData, questId, bit);
}

/// Intercepts setQuestBit call at 0x00593EF6 (Cow King killer when Cow King dies)
/// stdcall(pQuestData, questId, bit) -> void
pub export fn Hook_KillerSetCowKingBit(pQuestData: ?*anyopaque, questId: u32, bit: u32) callconv(.winapi) void {
    if (cow_hook.onSetCowKingBit(pQuestData, questId, bit)) {
        return;
    }
    d2.setQuestBit(pQuestData, questId, bit);
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        // Patch Blizzard's 256-byte command line assert early before WinMain
        _ = d2.patchCommandLineAssert();

        logger.initLock();
        logger.logMsg("Initializing Cow Portal Repeatable Mod (v1.0.0)...\n", .{});

        cow_hook.g_config = cfg.Config.load();

        logger.logMsg("Config: Enabled={d}, AllowAfterCowKingKill={d}, PreventCowKingFlag={d}, ClearExistingFlag={d}, DifficultyMode={d}, LogVerbose={d}\n", .{
            @as(u32, if (cow_hook.g_config.enabled) 1 else 0),
            @as(u32, if (cow_hook.g_config.allow_after_cow_king_kill) 1 else 0),
            @as(u32, if (cow_hook.g_config.prevent_cow_king_flag) 1 else 0),
            @as(u32, if (cow_hook.g_config.clear_existing_flag) 1 else 0),
            cow_hook.g_config.difficulty_mode,
            @as(u32, if (cow_hook.g_config.log_verbose) 1 else 0),
        });

        // 1. Hook Cow Portal Check Call Site (0x00594174)
        if (d2.hookCallSite(d2.ADDR_COW_PORTAL_CHECK_CALL, &Hook_CheckCowKingBit)) {
            logger.logMsg("Successfully hooked CowPortalCheck at 0x{X:08}!\n", .{d2.ADDR_COW_PORTAL_CHECK_CALL});
        } else {
            logger.logMsg("FAILED to hook CowPortalCheck at 0x{X:08}!\n", .{d2.ADDR_COW_PORTAL_CHECK_CALL});
        }

        // 2. Hook Cow King Party Set Call Site (0x00593E5E)
        if (d2.hookCallSite(d2.ADDR_COW_KING_PARTY_SET_CALL, &Hook_PartySetCowKingBit)) {
            logger.logMsg("Successfully hooked CowKingPartySet at 0x{X:08}!\n", .{d2.ADDR_COW_KING_PARTY_SET_CALL});
        } else {
            logger.logMsg("FAILED to hook CowKingPartySet at 0x{X:08}!\n", .{d2.ADDR_COW_KING_PARTY_SET_CALL});
        }

        // 3. Hook Cow King Killer Set Call Site (0x00593EF6)
        if (d2.hookCallSite(d2.ADDR_COW_KING_KILLER_SET_CALL, &Hook_KillerSetCowKingBit)) {
            logger.logMsg("Successfully hooked CowKingKillerSet at 0x{X:08}!\n", .{d2.ADDR_COW_KING_KILLER_SET_CALL});
        } else {
            logger.logMsg("FAILED to hook CowKingKillerSet at 0x{X:08}!\n", .{d2.ADDR_COW_KING_KILLER_SET_CALL});
        }

        logger.flushLogBuffer();
    }

    if (reason == 0) { // DLL_PROCESS_DETACH
        _ = d2.unhookCallSite(d2.ADDR_COW_PORTAL_CHECK_CALL, &ORIG_CHECK_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_COW_KING_PARTY_SET_CALL, &ORIG_PARTY_SET_BYTES);
        _ = d2.unhookCallSite(d2.ADDR_COW_KING_KILLER_SET_CALL, &ORIG_KILLER_SET_BYTES);
        logger.logMsg("Cow Portal Repeatable Mod detached. Restored original call sites.\n", .{});
        logger.closeLog();
    }

    return .TRUE;
}
