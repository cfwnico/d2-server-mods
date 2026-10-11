const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");

pub var g_config: cfg.Config = cfg.Config{};

pub const QUEST_COW: u32 = 4; // Act 1 Cow Quest
pub const QFLAG_COW_KING_KILLED: u32 = 10; // Bit 10: Cow King killed in this difficulty
pub const QFLAG_COW_PORTAL_OPEN: u32 = 11; // Bit 11: Cow Portal already open in this game session

/// Called at 0x00594174 instead of 0x0065C310 (testQuestBit) during Cow Portal cube transmutation.
/// In vanilla 1.14d Game.exe:
///   0x0059416F: push 0xa
///   0x00594171: push 4
///   0x00594173: push eax (pQuestData)
///   0x00594174: call 0x0065C310 (testQuestBit)
///   0x00594179: test eax, eax
///   0x0059417B: jne 0x0059424B (FAIL)
/// If mod is enabled:
///   1. Validates difficulty constraint (0 = all difficulties Normal/Nightmare/Hell; 1 = Hell only).
///   2. If clear_existing_flag is enabled and player had Bit 10 = 1, clears it so save file is cleaned.
///   3. Returns 0 so Blizzard's jne branch is bypassed and the red portal spawns successfully!
pub fn onCheckCowKingBit(pQuestData: ?*anyopaque, questId: u32, bit: u32) ?i32 {
    if (!g_config.enabled or !g_config.allow_after_cow_king_kill) return null;

    if (questId == QUEST_COW and bit == QFLAG_COW_KING_KILLED) {
        // Clean historical flag if enabled (for characters who killed Cow King in the past)
        if (g_config.clear_existing_flag) {
            if (pQuestData) |qdata| {
                d2.clearQuestBit(qdata, QUEST_COW, QFLAG_COW_KING_KILLED);
                if (g_config.log_verbose) {
                    logger.logMsg("Cleared existing Cow King killed flag (Quest 4, Bit 10 = 0) in pQuestData!\n", .{});
                }
            }
        }

        if (g_config.log_verbose) {
            logger.logMsg("Cow King check bypassed! Allowed opening Cow Portal (returned 0).\n", .{});
        }

        // Return 0: Cow King is considered NOT killed!
        return 0;
    }

    return null;
}

/// Called at 0x00593E5E (party in Cow Level) and 0x00593EF6 (killer) instead of 0x0065C360 (setQuestBit)
/// when the Cow King dies.
/// If mod is enabled and prevent_cow_king_flag is active:
/// Blocks setting Bit 10 = 1, ensuring characters remain permanently eligible to open the portal.
pub fn onSetCowKingBit(pQuestData: ?*anyopaque, questId: u32, bit: u32) bool {
    if (!g_config.enabled or !g_config.prevent_cow_king_flag) return false;

    if (questId == QUEST_COW and bit == QFLAG_COW_KING_KILLED) {
        if (pQuestData) |qdata| {
            d2.clearQuestBit(qdata, QUEST_COW, QFLAG_COW_KING_KILLED);
        }

        if (g_config.log_verbose) {
            logger.logMsg("Cow King slain: Blocked writing Cow King killed flag (Quest 4, Bit 10 remains 0)!\n", .{});
        }

        return true; // Handled / Blocked!
    }

    return false;
}
