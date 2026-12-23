const std = @import("std");

/// Pure in-process Larzuk infinite socket policy.
///
/// Plug-and-play semantics (zero INI, zero log):
/// - Hell difficulty only (Normal and Nightmare retain vanilla one-time rewards).
/// - Requires Hell Shenk defeat (Act 5 Quest 1, Bit 0 == 1).
/// - Restores Bit 1 on Hell game join if already consumed so Larzuk's "Add Sockets"
///   option stays permanently available.
/// - Preserves Bit 0 and Bit 1 on Hell socket completion instead of consuming reward.
/// - Safely returns rejected items back to player inventory without ever invoking
///   vanilla town ground-drop (`0x00563C00`), preventing client assertion `6fb55adb`.
pub const DIFFICULTY_NORMAL: u8 = 0;
pub const DIFFICULTY_NIGHTMARE: u8 = 1;
pub const DIFFICULTY_HELL: u8 = 2;

pub const QUEST_A5Q1: u32 = 0x23; // Act 5 Quest 1: Siege on Harrogath (Shenk / Larzuk)
pub const QFLAG_SHENK_KILLED: u32 = 0; // Bit 0: Shenk the Overseer defeated
pub const QFLAG_SOCKET_REWARD: u32 = 1; // Bit 1: Larzuk socket reward available

pub const ITEM_LOCATION_INVENTORY: u8 = 0;

/// Called when a player joins a game before quest info packets are dispatched.
/// If in Hell and Shenk has been defeated, ensures Bit 1 (socket reward available)
/// is set so Larzuk's dialog displays "Add Sockets".
pub fn handlePlayerJoin(engine: anytype, difficulty: u8) void {
    if (difficulty != DIFFICULTY_HELL) return;
    if (!engine.hasQuestData()) return;

    if (!engine.testQuestBit(QUEST_A5Q1, QFLAG_SHENK_KILLED)) {
        return;
    }

    if (!engine.testQuestBit(QUEST_A5Q1, QFLAG_SOCKET_REWARD)) {
        engine.setQuestBit(QUEST_A5Q1, QFLAG_SOCKET_REWARD);
    }
}

/// Called when a player completes a Larzuk socket action.
/// - Normal / Nightmare: delegates to vanilla `consumeQuestReward` (one-time rule).
/// - Hell: preserves Bit 0 (Shenk killed) and Bit 1 (reward available) without
///   consuming the quest reward.
pub fn handleLarzukSocketReward(engine: anytype, difficulty: u8) void {
    if (difficulty != DIFFICULTY_HELL) {
        engine.consumeQuestReward();
        return;
    }

    if (engine.hasQuestData()) {
        engine.setQuestBit(QUEST_A5Q1, QFLAG_SHENK_KILLED);
        engine.setQuestBit(QUEST_A5Q1, QFLAG_SOCKET_REWARD);
    }
}

/// Called when Larzuk rejects an item (already socketed, invalid type, etc.)
/// in place of vanilla `DropItemAtPlayerCoords` (`0x00563C00`).
/// Detaches the item from the trade node, resets its location to inventory (0),
/// and puts it back into the player's inventory. Never drops to town ground.
pub fn handleSafeReturnTradeItem(engine: anytype, item_id: u32) bool {
    const item = engine.findItem(item_id) orelse return false;
    engine.removeItemFromTradeNode(item);
    engine.setItemLocation(item, ITEM_LOCATION_INVENTORY);
    return engine.putItemInInventory(item_id);
}

// ============================================================================
// Host Unit Tests (In-Memory Engine Adapter at the Engine Seam)
// ============================================================================

const ActionTag = enum {
    set_quest_bit,
    consume_quest_reward,
    find_item,
    remove_from_trade,
    set_item_location,
    put_in_inventory,
};

const RecordedAction = struct {
    tag: ActionTag,
    arg0: u32 = 0,
    arg1: u32 = 0,
};

const FakeEngine = struct {
    has_quest_data: bool = true,
    shenk_killed: bool = false,
    socket_reward: bool = false,
    existing_item_id: ?u32 = null,
    put_in_inventory_ok: bool = true,

    actions: [16]RecordedAction = undefined,
    action_count: usize = 0,

    fn record(self: *FakeEngine, tag: ActionTag, arg0: u32, arg1: u32) void {
        self.actions[self.action_count] = .{ .tag = tag, .arg0 = arg0, .arg1 = arg1 };
        self.action_count += 1;
    }

    pub fn hasQuestData(self: *FakeEngine) bool {
        return self.has_quest_data;
    }

    pub fn testQuestBit(self: *FakeEngine, quest_id: u32, bit: u32) bool {
        std.debug.assert(quest_id == QUEST_A5Q1);
        return switch (bit) {
            QFLAG_SHENK_KILLED => self.shenk_killed,
            QFLAG_SOCKET_REWARD => self.socket_reward,
            else => false,
        };
    }

    pub fn setQuestBit(self: *FakeEngine, quest_id: u32, bit: u32) void {
        self.record(.set_quest_bit, quest_id, bit);
        if (quest_id == QUEST_A5Q1) {
            if (bit == QFLAG_SHENK_KILLED) self.shenk_killed = true;
            if (bit == QFLAG_SOCKET_REWARD) self.socket_reward = true;
        }
    }

    pub fn consumeQuestReward(self: *FakeEngine) void {
        self.record(.consume_quest_reward, 0, 0);
        self.socket_reward = false;
    }

    pub fn findItem(self: *FakeEngine, item_id: u32) ?u32 {
        self.record(.find_item, item_id, 0);
        if (self.existing_item_id) |id| {
            if (id == item_id) return id;
        }
        return null;
    }

    pub fn removeItemFromTradeNode(self: *FakeEngine, item: u32) void {
        self.record(.remove_from_trade, item, 0);
    }

    pub fn setItemLocation(self: *FakeEngine, item: u32, location: u8) void {
        self.record(.set_item_location, item, location);
    }

    pub fn putItemInInventory(self: *FakeEngine, item_id: u32) bool {
        self.record(.put_in_inventory, item_id, 0);
        return self.put_in_inventory_ok;
    }
};

test "handlePlayerJoin restores Bit 1 in Hell when Shenk was killed and reward was consumed" {
    var engine = FakeEngine{ .shenk_killed = true, .socket_reward = false };

    handlePlayerJoin(&engine, DIFFICULTY_HELL);

    try std.testing.expect(engine.socket_reward);
    try std.testing.expectEqual(@as(usize, 1), engine.action_count);
    try std.testing.expectEqual(RecordedAction{
        .tag = .set_quest_bit,
        .arg0 = QUEST_A5Q1,
        .arg1 = QFLAG_SOCKET_REWARD,
    }, engine.actions[0]);
}

test "handlePlayerJoin is a no-op when reward is already active" {
    var engine = FakeEngine{ .shenk_killed = true, .socket_reward = true };

    handlePlayerJoin(&engine, DIFFICULTY_HELL);

    try std.testing.expectEqual(@as(usize, 0), engine.action_count);
}

test "handlePlayerJoin does not unlock when Shenk is not killed, outside Hell, or quest data is missing" {
    var no_shenk = FakeEngine{ .shenk_killed = false, .socket_reward = false };
    handlePlayerJoin(&no_shenk, DIFFICULTY_HELL);
    try std.testing.expect(!no_shenk.socket_reward);
    try std.testing.expectEqual(@as(usize, 0), no_shenk.action_count);

    var normal = FakeEngine{ .shenk_killed = true, .socket_reward = false };
    handlePlayerJoin(&normal, DIFFICULTY_NORMAL);
    try std.testing.expect(!normal.socket_reward);
    try std.testing.expectEqual(@as(usize, 0), normal.action_count);

    var nightmare = FakeEngine{ .shenk_killed = true, .socket_reward = false };
    handlePlayerJoin(&nightmare, DIFFICULTY_NIGHTMARE);
    try std.testing.expect(!nightmare.socket_reward);
    try std.testing.expectEqual(@as(usize, 0), nightmare.action_count);

    var missing_qdata = FakeEngine{ .has_quest_data = false, .shenk_killed = true, .socket_reward = false };
    handlePlayerJoin(&missing_qdata, DIFFICULTY_HELL);
    try std.testing.expectEqual(@as(usize, 0), missing_qdata.action_count);
}

test "handleLarzukSocketReward preserves Bit 0 and Bit 1 in Hell without consuming reward" {
    var engine = FakeEngine{ .shenk_killed = true, .socket_reward = true };

    handleLarzukSocketReward(&engine, DIFFICULTY_HELL);

    try std.testing.expect(engine.shenk_killed);
    try std.testing.expect(engine.socket_reward);
    try std.testing.expectEqual(@as(usize, 2), engine.action_count);
    try std.testing.expectEqual(RecordedAction{
        .tag = .set_quest_bit,
        .arg0 = QUEST_A5Q1,
        .arg1 = QFLAG_SHENK_KILLED,
    }, engine.actions[0]);
    try std.testing.expectEqual(RecordedAction{
        .tag = .set_quest_bit,
        .arg0 = QUEST_A5Q1,
        .arg1 = QFLAG_SOCKET_REWARD,
    }, engine.actions[1]);
}

test "handleLarzukSocketReward delegates to vanilla consumeQuestReward in Normal and Nightmare" {
    for ([_]u8{ DIFFICULTY_NORMAL, DIFFICULTY_NIGHTMARE }) |diff| {
        var engine = FakeEngine{ .shenk_killed = true, .socket_reward = true };

        handleLarzukSocketReward(&engine, diff);

        try std.testing.expect(!engine.socket_reward);
        try std.testing.expectEqual(@as(usize, 1), engine.action_count);
        try std.testing.expectEqual(ActionTag.consume_quest_reward, engine.actions[0].tag);
    }
}

test "handleLarzukSocketReward safely skips bit writes when Hell quest data is null" {
    var engine = FakeEngine{ .has_quest_data = false, .shenk_killed = true, .socket_reward = true };

    handleLarzukSocketReward(&engine, DIFFICULTY_HELL);

    try std.testing.expectEqual(@as(usize, 0), engine.action_count);
}

test "handleSafeReturnTradeItem detaches from trade, sets inventory location, and inserts into inventory" {
    var engine = FakeEngine{ .existing_item_id = 42, .put_in_inventory_ok = true };

    const ok = handleSafeReturnTradeItem(&engine, 42);

    try std.testing.expect(ok);
    try std.testing.expectEqual(@as(usize, 4), engine.action_count);
    try std.testing.expectEqual(RecordedAction{ .tag = .find_item, .arg0 = 42 }, engine.actions[0]);
    try std.testing.expectEqual(RecordedAction{ .tag = .remove_from_trade, .arg0 = 42 }, engine.actions[1]);
    try std.testing.expectEqual(RecordedAction{
        .tag = .set_item_location,
        .arg0 = 42,
        .arg1 = ITEM_LOCATION_INVENTORY,
    }, engine.actions[2]);
    try std.testing.expectEqual(RecordedAction{ .tag = .put_in_inventory, .arg0 = 42 }, engine.actions[3]);
}

test "handleSafeReturnTradeItem returns false when item missing or inventory full without dropping" {
    var missing = FakeEngine{ .existing_item_id = 99 };
    try std.testing.expect(!handleSafeReturnTradeItem(&missing, 42));
    try std.testing.expectEqual(@as(usize, 1), missing.action_count);
    try std.testing.expectEqual(ActionTag.find_item, missing.actions[0].tag);

    var full_inv = FakeEngine{ .existing_item_id = 42, .put_in_inventory_ok = false };
    try std.testing.expect(!handleSafeReturnTradeItem(&full_inv, 42));
    try std.testing.expectEqual(@as(usize, 4), full_inv.action_count);
    try std.testing.expectEqual(ActionTag.put_in_inventory, full_inv.actions[3].tag);
}
