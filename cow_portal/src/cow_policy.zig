/// Pure in-process Cow Portal quest-bit policy.
///
/// Plug-and-play semantics: once the plugin is loaded, all characters on all
/// difficulties bypass the Cow King killed lockout (`Quest 4, Bit 10`) while
/// preserving vanilla prerequisites (difficulty completion, Act 1 Town, and
/// once-per-session portal Bit 11).
pub const QUEST_COW: u32 = 4; // Act 1 Cow Quest
pub const QFLAG_COW_KING_KILLED: u32 = 10; // Bit 10: Cow King killed lockout bit

pub const Action = enum {
    /// Delegate directly to vanilla `testQuestBit` / `setQuestBit`.
    passthrough,
    /// Clear any historical `Quest 4, Bit 10` flag (when `pQuestData` is non-null)
    /// and bypass the Cow King killed check / block setting the killed bit.
    clear_and_bypass,
};

/// Decide whether a quest-bit check or set call targets the Cow King lockout bit.
pub fn decide(quest_id: u32, bit: u32) Action {
    return if (quest_id == QUEST_COW and bit == QFLAG_COW_KING_KILLED)
        .clear_and_bypass
    else
        .passthrough;
}

test "decide intercepts Quest 4 Bit 10 (Cow King killed lockout)" {
    const testing = @import("std").testing;

    try testing.expectEqual(Action.clear_and_bypass, decide(QUEST_COW, QFLAG_COW_KING_KILLED));
}

test "decide passes through unrelated quests and bits" {
    const testing = @import("std").testing;

    // Bit 11 = Cow Portal already opened in this game session (vanilla)
    try testing.expectEqual(Action.passthrough, decide(QUEST_COW, 11));
    // Quest 40 Bit 0 = Baal killed prerequisite (vanilla)
    try testing.expectEqual(Action.passthrough, decide(40, 0));
    // Quest 26 Bit 0 = Classic Diablo killed prerequisite (vanilla)
    try testing.expectEqual(Action.passthrough, decide(26, 0));
    // Same bit index on a different quest
    try testing.expectEqual(Action.passthrough, decide(1, QFLAG_COW_KING_KILLED));
}
