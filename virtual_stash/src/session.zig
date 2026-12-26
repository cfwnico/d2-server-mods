const std = @import("std");
const envelope = @import("envelope.zig");

pub const MAX_ACCOUNT_LEN: usize = 50;
pub const MAX_CHAR_NAME_LEN: usize = 15;
pub const MAX_SESSIONS: usize = 64;

pub const ModeScope = enum {
    sc_nl_lod,
    sc_lad_lod,
    hc_nl_lod,
    hc_lad_lod,

    pub fn fromFlags(is_hardcore: bool, is_ladder: bool) ModeScope {
        if (is_hardcore) {
            return if (is_ladder) .hc_lad_lod else .hc_nl_lod;
        }
        return if (is_ladder) .sc_lad_lod else .sc_nl_lod;
    }

    pub fn asStr(self: ModeScope) []const u8 {
        return switch (self) {
            .sc_nl_lod => "sc_nl_lod",
            .sc_lad_lod => "sc_lad_lod",
            .hc_nl_lod => "hc_nl_lod",
            .hc_lad_lod => "hc_lad_lod",
        };
    }

    pub fn isHardcore(self: ModeScope) bool {
        return self == .hc_nl_lod or self == .hc_lad_lod;
    }
};

/// LoD-only filter: `D2GameStrc + 0x70 (bExpansion) != 0`.
pub fn isLodGame(b_expansion: u8) bool {
    return b_expansion != 0;
}

/// Hardcore dead gate per Spec §3.1:
/// `((D2ClientStrc + 0x0A) & 0x000C) == 0x000C` or `pPlayer->dwMode in {0x00, 0x11}`.
pub fn isHardcoreDead(client_flags: u16, player_mode: u32) bool {
    if ((client_flags & 0x000C) == 0x000C) return true;
    return player_mode == 0x00 or player_mode == 0x11;
}

/// Read a bounded C-string from raw memory slice up to the first NUL byte.
pub fn boundedCStr(raw: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, raw, 0)) |nul| {
        return raw[0..nul];
    }
    return raw;
}

/// Normalize an account or character name into lowercase ASCII and enforce
/// strict whitelist `[a-z0-9_-]`. Returns normalized slice or null if invalid/empty.
pub fn normalizeIdentifier(raw: []const u8, dst: []u8) ?[]const u8 {
    const s = boundedCStr(raw);
    if (s.len == 0 or s.len > dst.len) return null;

    for (s, 0..) |ch, i| {
        const lower = std.ascii.toLower(ch);
        const ok = (lower >= 'a' and lower <= 'z') or
            (lower >= '0' and lower <= '9') or
            lower == '_' or lower == '-';
        if (!ok) return null;
        dst[i] = lower;
    }
    return dst[0..s.len];
}

/// Snapshot metadata captured when entering a page, used to detect dirty changes
/// and compute Anti-Dupe-First commit ordering (net deposit vs net withdraw).
pub const PageSnapshotMeta = struct {
    item_count: u16 = 0,
    body_len: u32 = 0,
    fingerprint: u64 = 0,
};

/// Cached pure base-page (Page 1) framed `"JM"` item groups (`[u16 group_len][JM...]`).
/// Never contains page-turn tokens. Used for transparent `.d2s` base-page substitution
/// while the player is viewing an extended page (>= 2).
pub const BasePageCache = struct {
    valid: bool = false,
    item_count: u16 = 0,
    body_len: u32 = 0,
    body: [envelope.MAX_PAYLOAD_LEN]u8 = [_]u8{0} ** envelope.MAX_PAYLOAD_LEN,

    pub fn clear(self: *BasePageCache) void {
        self.valid = false;
        self.item_count = 0;
        self.body_len = 0;
    }

    pub fn update(self: *BasePageCache, item_count: u16, framed_body: []const u8) bool {
        if (item_count > envelope.MAX_ITEMS or framed_body.len > self.body.len) {
            return false;
        }
        @memcpy(self.body[0..framed_body.len], framed_body);
        self.item_count = item_count;
        self.body_len = @intCast(framed_body.len);
        self.valid = true;
        return true;
    }

    pub fn bodySlice(self: *const BasePageCache) []const u8 {
        return self.body[0..self.body_len];
    }

    pub fn groupIterator(self: *const BasePageCache) envelope.GroupIterator {
        return .{ .body = self.bodySlice(), .offset = 0 };
    }
};

pub const PlayerSession = struct {
    in_use: bool = false,

    // Live 1.14d engine pointers & scalar IDs (opaque values for host-testability)
    p_game: usize = 0,
    p_player: usize = 0,
    p_client: usize = 0,
    player_unit_id: u32 = 0,
    /// `D2ClientStrc + 0x00` (`dwClientId`, passed in `EDX` to `ClientLeave @ 0x00539DA0`).
    dw_client_id: u32 = 0,
    /// `D2GameStrc + 0x28` (`wGameId`, 1..1024 game table slot).
    w_game_id: u16 = 0,
    /// `D2GameStrc + 0x00` (`dwGameHashKey`, passed in `ECX` to `GameCleanup @ 0x0052E770`).
    dw_game_hash_key: u32 = 0,

    // Normalized composite key (account, char_name, mode_scope)
    account_buf: [MAX_ACCOUNT_LEN]u8 = [_]u8{0} ** MAX_ACCOUNT_LEN,
    account_len: u8 = 0,
    char_name_buf: [MAX_CHAR_NAME_LEN]u8 = [_]u8{0} ** MAX_CHAR_NAME_LEN,
    char_name_len: u8 = 0,
    mode_scope: ModeScope = .sc_nl_lod,

    // Page & persistence state (same game remembers page; new game starts at 1)
    current_page: u8 = 0,
    owner_version: u64 = 0,
    meta_loaded: bool = false,
    stash_open: bool = false,
    dirty: bool = false,
    hc_archived: bool = false,

    // Interaction & debounce state
    last_swap_tick_ms: u32 = 0,
    has_swapped: bool = false,
    token_occupied_warned: bool = false,

    // Reentrancy guard for internal SAVE_SavePlayer flushes
    in_internal_save: bool = false,
    /// Snapshot of 1.14d unchanged-save skip counter `[0x00883D6C]` captured in `onBeforeSavePlayer`
    /// so `onAfterSavePlayer` distinguishes unchanged `.d2s` (ret=0 + counter++) from real save failure.
    pre_save_unchanged_counter: u32 = 0,

    // Anti-dupe comparison baseline captured on entering current extended page
    enter_snapshot: PageSnapshotMeta = .{},

    // Pure Page 1 cache for zero-.d2s-pollution substitution
    base_page_cache: BasePageCache = .{},

    pub fn account(self: *const PlayerSession) []const u8 {
        return self.account_buf[0..self.account_len];
    }

    pub fn charName(self: *const PlayerSession) []const u8 {
        return self.char_name_buf[0..self.char_name_len];
    }

    pub fn modeScopeStr(self: *const PlayerSession) []const u8 {
        return self.mode_scope.asStr();
    }

    pub fn isOnExtendedPage(self: *const PlayerSession) bool {
        return self.current_page >= 2;
    }

    pub fn markStashOpened(self: *PlayerSession) void {
        self.stash_open = true;
    }

    pub fn markStashClosed(self: *PlayerSession) void {
        // Same-game page memory: keep `current_page` unchanged on close!
        self.stash_open = false;
    }

    pub fn reset(self: *PlayerSession) void {
        self.in_use = false;
        self.p_game = 0;
        self.p_player = 0;
        self.p_client = 0;
        self.player_unit_id = 0;
        self.dw_client_id = 0;
        self.w_game_id = 0;
        self.dw_game_hash_key = 0;
        self.account_len = 0;
        self.char_name_len = 0;
        self.mode_scope = .sc_nl_lod;
        self.current_page = 1;
        self.owner_version = 0;
        self.meta_loaded = false;
        self.stash_open = false;
        self.dirty = false;
        self.hc_archived = false;
        self.last_swap_tick_ms = 0;
        self.has_swapped = false;
        self.token_occupied_warned = false;
        self.in_internal_save = false;
        self.enter_snapshot = .{};
        self.base_page_cache.clear();
    }
};

pub const SessionTable = struct {
    slots: [MAX_SESSIONS]PlayerSession = [_]PlayerSession{.{}} ** MAX_SESSIONS,

    pub fn createOrReset(
        self: *SessionTable,
        p_game: usize,
        p_player: usize,
        p_client: usize,
        player_unit_id: u32,
        raw_account: []const u8,
        raw_char_name: []const u8,
        mode_scope: ModeScope,
    ) ?*PlayerSession {
        var norm_acct: [MAX_ACCOUNT_LEN]u8 = undefined;
        const acct_slice = normalizeIdentifier(raw_account, &norm_acct) orelse return null;

        var norm_char: [MAX_CHAR_NAME_LEN]u8 = undefined;
        const char_slice = normalizeIdentifier(raw_char_name, &norm_char) orelse return null;

        // Reuse existing slot for same client or player if stale
        var target_slot: ?*PlayerSession = null;
        for (&self.slots) |*slot| {
            if (slot.in_use and ((p_client != 0 and slot.p_client == p_client) or
                (p_player != 0 and slot.p_player == p_player)))
            {
                target_slot = slot;
                break;
            }
        }
        if (target_slot == null) {
            for (&self.slots) |*slot| {
                if (!slot.in_use) {
                    target_slot = slot;
                    break;
                }
            }
        }

        const sess = target_slot orelse return null;
        sess.reset();
        sess.in_use = true;
        sess.p_game = p_game;
        sess.p_player = p_player;
        sess.p_client = p_client;
        sess.player_unit_id = player_unit_id;
        @memcpy(sess.account_buf[0..acct_slice.len], acct_slice);
        sess.account_len = @intCast(acct_slice.len);
        @memcpy(sess.char_name_buf[0..char_slice.len], char_slice);
        sess.char_name_len = @intCast(char_slice.len);
        sess.mode_scope = mode_scope;
        sess.current_page = 1; // New game always starts at Page 1 (Base)
        return sess;
    }

    pub fn findByPlayer(self: *SessionTable, p_player: usize) ?*PlayerSession {
        if (p_player == 0) return null;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.p_player == p_player) return slot;
        }
        return null;
    }

    pub fn findByClient(self: *SessionTable, p_client: usize) ?*PlayerSession {
        if (p_client == 0) return null;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.p_client == p_client) return slot;
        }
        return null;
    }

    pub fn removeByClient(self: *SessionTable, p_client: usize) bool {
        if (p_client == 0) return false;
        var removed = false;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.p_client == p_client) {
                slot.reset();
                removed = true;
            }
        }
        return removed;
    }

    pub fn removeByPlayer(self: *SessionTable, p_player: usize) bool {
        if (p_player == 0) return false;
        var removed = false;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.p_player == p_player) {
                slot.reset();
                removed = true;
            }
        }
        return removed;
    }

    pub fn removeByGame(self: *SessionTable, p_game: usize) usize {
        if (p_game == 0) return 0;
        var removed: usize = 0;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.p_game == p_game) {
                slot.reset();
                removed += 1;
            }
        }
        return removed;
    }

    pub fn removeByClientId(self: *SessionTable, dw_client_id: u32) bool {
        if (dw_client_id == 0) return false;
        var removed = false;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.dw_client_id == dw_client_id) {
                slot.reset();
                removed = true;
            }
        }
        return removed;
    }

    pub fn removeByGameId(self: *SessionTable, w_game_id: u16) usize {
        if (w_game_id == 0) return 0;
        var removed: usize = 0;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.w_game_id == w_game_id) {
                slot.reset();
                removed += 1;
            }
        }
        return removed;
    }

    pub fn removeByGameHashKey(self: *SessionTable, dw_game_hash_key: u32) usize {
        if (dw_game_hash_key == 0) return 0;
        var removed: usize = 0;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.dw_game_hash_key == dw_game_hash_key) {
                slot.reset();
                removed += 1;
            }
        }
        return removed;
    }

    pub fn activeCount(self: *const SessionTable) usize {
        var count: usize = 0;
        for (&self.slots) |*slot| {
            if (slot.in_use) count += 1;
        }
        return count;
    }
};

// ============================================================================
// Host Unit Tests
// ============================================================================

test "LoD filter, 4 active mode scopes, and HC death gate" {
    try std.testing.expect(!isLodGame(0));
    try std.testing.expect(isLodGame(1));

    try std.testing.expectEqualStrings("sc_nl_lod", ModeScope.fromFlags(false, false).asStr());
    try std.testing.expectEqualStrings("sc_lad_lod", ModeScope.fromFlags(false, true).asStr());
    try std.testing.expectEqualStrings("hc_nl_lod", ModeScope.fromFlags(true, false).asStr());
    try std.testing.expectEqualStrings("hc_lad_lod", ModeScope.fromFlags(true, true).asStr());

    try std.testing.expect(!isHardcoreDead(0x0004, 1)); // HC alive
    try std.testing.expect(isHardcoreDead(0x000C, 1)); // HC dead flag
    try std.testing.expect(isHardcoreDead(0x0004, 0x00)); // mode death
    try std.testing.expect(isHardcoreDead(0x0004, 0x11)); // mode dead
}

test "normalizeIdentifier lowercases and enforces [a-z0-9_-] whitelist" {
    var out: [50]u8 = undefined;
    try std.testing.expectEqualStrings("my_acct-01", normalizeIdentifier("My_Acct-01\x00junk!", &out).?);
    try std.testing.expect(normalizeIdentifier("", &out) == null);
    try std.testing.expect(normalizeIdentifier("\x00abc", &out) == null);
    try std.testing.expect(normalizeIdentifier("bad name", &out) == null);
    try std.testing.expect(normalizeIdentifier("drop;table", &out) == null);
    try std.testing.expect(normalizeIdentifier("foo/bar", &out) == null);

    var short_out: [4]u8 = undefined;
    try std.testing.expect(normalizeIdentifier("abcde", &short_out) == null);
}

test "SessionTable tracks same-game page memory, new-game reset to 1, and game cleanup" {
    const table = try std.testing.allocator.create(SessionTable);
    defer std.testing.allocator.destroy(table);
    table.* = .{};

    const s1 = table.createOrReset(0x1000, 0x2000, 0x3000, 7, "Player_One", "Sorc-1", .sc_lad_lod).?;
    try std.testing.expectEqualStrings("player_one", s1.account());
    try std.testing.expectEqualStrings("sorc-1", s1.charName());
    try std.testing.expectEqualStrings("sc_lad_lod", s1.modeScopeStr());
    try std.testing.expectEqual(@as(u8, 1), s1.current_page);

    // Same game remembers page across close/reopen
    s1.markStashOpened();
    s1.current_page = 4;
    s1.markStashClosed();
    try std.testing.expect(!s1.stash_open);
    try std.testing.expectEqual(@as(u8, 4), s1.current_page);

    // Cache base page
    var env_buf: [64]u8 = undefined;
    var b = try envelope.EnvelopeBuilder.init(&env_buf);
    try b.addItemGroup("JM\x01\x02\x03\x04");
    try std.testing.expect(s1.base_page_cache.update(1, b.bodySlice()));
    try std.testing.expect(s1.base_page_cache.valid);

    // New game join resets page back to 1
    const s1_new = table.createOrReset(0x9000, 0x2000, 0x3000, 8, "Player_One", "Sorc-1", .sc_lad_lod).?;
    try std.testing.expectEqual(@as(u8, 1), s1_new.current_page);
    try std.testing.expect(!s1_new.base_page_cache.valid);
    try std.testing.expectEqual(@as(usize, 1), table.activeCount());

    // Game cleanup reaps all sessions in that game
    try std.testing.expectEqual(@as(usize, 1), table.removeByGame(0x9000));
    try std.testing.expectEqual(@as(usize, 0), table.activeCount());
}

test "SessionTable removes sessions by scalar dw_client_id, w_game_id, and dw_game_hash_key" {
    const table = try std.testing.allocator.create(SessionTable);
    defer std.testing.allocator.destroy(table);
    table.* = .{};

    const s1 = table.createOrReset(0x1000, 0x2001, 0x3001, 10, "AcctA", "CharA", .sc_nl_lod).?;
    s1.dw_client_id = 42;
    s1.w_game_id = 7;
    s1.dw_game_hash_key = 0x1122_3344;

    const s2 = table.createOrReset(0x1000, 0x2002, 0x3002, 11, "AcctB", "CharB", .sc_nl_lod).?;
    s2.dw_client_id = 43;
    s2.w_game_id = 7;
    s2.dw_game_hash_key = 0x1122_3344;

    const s3 = table.createOrReset(0x2000, 0x2003, 0x3003, 12, "AcctC", "CharC", .hc_lad_lod).?;
    s3.dw_client_id = 99;
    s3.w_game_id = 8;
    s3.dw_game_hash_key = 0x5566_7788;

    try std.testing.expectEqual(@as(usize, 3), table.activeCount());

    // Zero IDs are no-ops
    try std.testing.expect(!table.removeByClientId(0));
    try std.testing.expectEqual(@as(usize, 0), table.removeByGameId(0));
    try std.testing.expectEqual(@as(usize, 0), table.removeByGameHashKey(0));

    // Remove s1 by scalar dw_client_id (ClientLeave EDX)
    try std.testing.expect(table.removeByClientId(42));
    try std.testing.expect(!table.removeByClientId(42));
    try std.testing.expectEqual(@as(usize, 2), table.activeCount());
    try std.testing.expect(table.findByPlayer(0x2001) == null);

    // Remove remaining game 7 session by w_game_id
    try std.testing.expectEqual(@as(usize, 1), table.removeByGameId(7));
    try std.testing.expectEqual(@as(usize, 1), table.activeCount());
    try std.testing.expect(table.findByPlayer(0x2002) == null);

    // Remove game 8 session by dw_game_hash_key (GameCleanup ECX)
    try std.testing.expectEqual(@as(usize, 1), table.removeByGameHashKey(0x5566_7788));
    try std.testing.expectEqual(@as(usize, 0), table.activeCount());
}
