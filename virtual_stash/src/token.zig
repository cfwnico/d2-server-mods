const std = @import("std");
const builtin = @import("builtin");
const command = @import("command.zig");
const session = @import("session.zig");
const d2 = @import("d2engine.zig");

// ============================================================================
// Constants & Token Recipe (Spec §5.1)
// ============================================================================

/// Stash grid dimensions (LoD 6x8) and C2S 0x18 buffer ID.
pub const STASH_COLS: u8 = 6;
pub const STASH_ROWS: u8 = 8;
pub const BUFFER_ID_STASH: u32 = 4;

/// Fixed bottom-right coordinates for page-turn tokens.
pub const PREV_X: u8 = 4;
pub const PREV_Y: u8 = 7;
pub const NEXT_X: u8 = 5;
pub const NEXT_Y: u8 = 7;

/// Non-compact, non-right-click-usable base item: Jewel ("jew ").
pub const TOKEN_ITEM_CODE_STR = "jew ";
pub const TOKEN_ITEM_CODE: u32 = std.mem.readInt(u32, TOKEN_ITEM_CODE_STR, .little); // 0x2077656A

/// Normal white quality (zero affixes).
pub const TOKEN_QUALITY: u32 = 2;

/// Variant graphic indices (`ItemData + 0x49`).
pub const PREV_VAR_GFX: u8 = 1; // Sapphire blue
pub const NEXT_VAR_GFX: u8 = 4; // Orange-red

/// Item flags (`ItemData + 0x18`) preventing identification clutter, NPC sell (0x33),
/// and enabling dynamic 7-bit ASCII personalized title (`ItemData + 0x4A`).
pub const ITEMFLAG_IDENTIFIED: u32 = 0x00000010;
pub const ITEMFLAG_NOSELL: u32 = 0x00001000;
pub const ITEMFLAG_PERSONALIZED: u32 = 0x01000000;
pub const TOKEN_FLAGS: u32 = ITEMFLAG_IDENTIFIED | ITEMFLAG_NOSELL | ITEMFLAG_PERSONALIZED;

/// Maximum personalized name length excluding NUL terminator (`ItemData.szPlayerName: [16]u8`).
pub const MAX_PERSONALIZED_NAME_LEN: usize = 15;

/// Verified 1.14d Game.exe VAs used by `LiveTokenEngine` (and documented for Wave 3 `d2engine.zig`).
pub const ADDR_GET_ITEM_ID_FROM_CODE: u32 = 0x00633680; // __stdcall(dwCode: u32) -> i32 (ret 4)
pub const ADDR_ITEMS_CREATE: u32 = 0x00558D90; // __fastcall(ECX=pGame, EDX=*ItemGenerationData, stack=[1]) -> ?*UnitAny (ret 4)
pub const ADDR_ITEMS_SET_PERSONALIZED_NAME: u32 = 0x00628370; // __stdcall(pItem, szName) -> void (ret 8)
pub const ADDR_ITEMS_SET_VAR_GFX: u32 = 0x00628420; // __stdcall(pItem, varGfx) -> void (ret 8)
pub const ADDR_ITEMS_GET_DIMENSIONS: u32 = 0x006286C0; // __stdcall(pItem, *u8 w, *u8 h, szFile, nLine) -> void (ret 20)
pub const ADDR_SUNIT_GET_SERVER_UNIT: u32 = 0x00552F60; // __fastcall(ECX=pGame, EDX=unitType, stack=[unitId]) -> ?*UnitAny (ret 4)
pub const OFFSET_STATIC_PATH_X: usize = 0x0C; // verified via UNITS_GetX @ 0x0045AE12
pub const OFFSET_STATIC_PATH_Y: usize = 0x10; // verified via UNITS_GetY @ 0x0045AE42

/// User-facing messages (concise ASCII for 1.14d Packet 0x26).
pub const OCCUPIED_WARNING_MSG =
    "[Stash] Bottom-right slot occupied; clear & reopen stash for nav token, or use .p <page>.";
pub const BLOCK_PLACE_ON_TOKEN_MSG =
    "[Stash] Slot reserved for page-turn token.";

pub const TokenDir = enum {
    prev,
    next,

    pub fn coordX(self: TokenDir) u8 {
        return switch (self) {
            .prev => PREV_X,
            .next => NEXT_X,
        };
    }

    pub fn coordY(self: TokenDir) u8 {
        return switch (self) {
            .prev => PREV_Y,
            .next => NEXT_Y,
        };
    }

    pub fn varGfx(self: TokenDir) u8 {
        return switch (self) {
            .prev => PREV_VAR_GFX,
            .next => NEXT_VAR_GFX,
        };
    }
};

/// Compute wrap-around target page for a token direction (matches `.p+` / `.p-`).
pub fn targetPageForDir(dir: TokenDir, cur_page: u8, max_pages: u8) u8 {
    return switch (dir) {
        .prev => command.prevPage(cur_page, max_pages),
        .next => command.nextPage(cur_page, max_pages),
    };
}

/// Format dynamic 7-bit ASCII personalized name for a page-turn token into `buf[0..16]`.
/// Strictly `<= 15` bytes + NUL terminator:
/// - Primary: `<< Prev P<cur>/<max>` / `Next P<cur>/<max> >>` (e.g. `<< Prev P1/10`, `Next P1/10 >>`)
/// - When length exceeds 15 bytes (or two-digit combinations needing compact form): omits `P`,
///   producing `<< Prev <cur>/<max>` / `Next <cur>/<max> >>` (e.g. `<< Prev 10/50`, `Next 10/50 >>`).
pub fn formatTokenName(dir: TokenDir, cur_page: u8, max_pages: u8, buf: *[16]u8) [:0]const u8 {
    @memset(buf, 0);

    var tmp: [32]u8 = undefined;
    const with_p = switch (dir) {
        .prev => std.fmt.bufPrint(&tmp, "<< Prev P{d}/{d}", .{ cur_page, max_pages }) catch "",
        .next => std.fmt.bufPrint(&tmp, "Next P{d}/{d} >>", .{ cur_page, max_pages }) catch "",
    };

    // Spec §5.1: omit `P` whenever the formatted string exceeds 15 bytes, or when both
    // cur_page and max_pages are multi-digit (matches Spec §5.1 examples `<< Prev 10/50` / `Next 10/50 >>`).
    const use_compact = with_p.len == 0 or with_p.len > MAX_PERSONALIZED_NAME_LEN or (cur_page >= 10 and max_pages >= 10);

    const chosen = if (!use_compact)
        with_p
    else blk: {
        const no_p = switch (dir) {
            .prev => std.fmt.bufPrint(&tmp, "<< Prev {d}/{d}", .{ cur_page, max_pages }) catch "",
            .next => std.fmt.bufPrint(&tmp, "Next {d}/{d} >>", .{ cur_page, max_pages }) catch "",
        };
        if (no_p.len > 0 and no_p.len <= MAX_PERSONALIZED_NAME_LEN) {
            break :blk no_p;
        }
        const ultra = switch (dir) {
            .prev => std.fmt.bufPrint(&tmp, "<< {d}/{d}", .{ cur_page, max_pages }) catch "<<",
            .next => std.fmt.bufPrint(&tmp, "{d}/{d} >>", .{ cur_page, max_pages }) catch ">>",
        };
        break :blk ultra[0..@min(ultra.len, MAX_PERSONALIZED_NAME_LEN)];
    };

    const len = @min(chosen.len, MAX_PERSONALIZED_NAME_LEN);
    @memcpy(buf[0..len], chosen[0..len]);
    buf[len] = 0;
    return buf[0..len :0];
}

// ============================================================================
// Legacy Character Slot-Occupancy Avoidance & Command-Only Planner (Pure)
// ============================================================================

pub const TokenInjectionPlan = struct {
    inject_prev: bool = false,
    inject_next: bool = false,
    should_warn_occupied: bool = false,
};

/// Pure planner for token injection with legacy-character occupancy avoidance:
/// - `enable_tokens == false`: never inject, never warn (full 48-slot command-only mode).
/// - `enable_tokens == true`: inject each slot independently only if unoccupied; never displace
///   existing player items; warn once (`!already_warned`) if either slot is occupied.
pub fn planTokenInjection(
    enable_tokens: bool,
    prev_slot_occupied: bool,
    next_slot_occupied: bool,
    already_warned: bool,
) TokenInjectionPlan {
    if (!enable_tokens) {
        return .{
            .inject_prev = false,
            .inject_next = false,
            .should_warn_occupied = false,
        };
    }

    const any_occupied = prev_slot_occupied or next_slot_occupied;
    return .{
        .inject_prev = !prev_slot_occupied,
        .inject_next = !next_slot_occupied,
        .should_warn_occupied = any_occupied and !already_warned,
    };
}

/// Pure rectangle-vs-cell overlap test using widened `i64` arithmetic so malformed
/// packet coordinates cannot overflow.
pub fn rectContainsCell(x: i32, y: i32, w: u8, h: u8, cell_x: u8, cell_y: u8) bool {
    if (w == 0 or h == 0) return false;
    const x0: i64 = x;
    const y0: i64 = y;
    const x1: i64 = x0 + @as(i64, w);
    const y1: i64 = y0 + @as(i64, h);
    const cx: i64 = cell_x;
    const cy: i64 = cell_y;
    return cx >= x0 and cx < x1 and cy >= y0 and cy < y1;
}

// ============================================================================
// Per-Session Active Token Registry (Compact, Zero-Allocation, Host-Testable)
// ============================================================================

pub const SessionTokenSlot = struct {
    in_use: bool = false,
    sess_key: usize = 0,
    prev_token_ptr: usize = 0,
    prev_token_uid: u32 = 0,
    next_token_ptr: usize = 0,
    next_token_uid: u32 = 0,

    pub fn hasPrev(self: *const SessionTokenSlot) bool {
        return self.prev_token_ptr != 0 or self.prev_token_uid != 0;
    }

    pub fn hasNext(self: *const SessionTokenSlot) bool {
        return self.next_token_ptr != 0 or self.next_token_uid != 0;
    }

    pub fn isEmpty(self: *const SessionTokenSlot) bool {
        return !self.hasPrev() and !self.hasNext();
    }

    pub fn matchPtr(self: *const SessionTokenSlot, p_item: usize) ?TokenDir {
        if (p_item == 0) return null;
        if (self.prev_token_ptr == p_item) return .prev;
        if (self.next_token_ptr == p_item) return .next;
        return null;
    }

    pub fn matchUid(self: *const SessionTokenSlot, uid: u32) ?TokenDir {
        if (uid == 0) return null;
        if (self.prev_token_uid == uid) return .prev;
        if (self.next_token_uid == uid) return .next;
        return null;
    }

    pub fn matchActiveCoord(self: *const SessionTokenSlot, x: i32, y: i32) ?TokenDir {
        if (self.hasPrev() and x == PREV_X and y == PREV_Y) return .prev;
        if (self.hasNext() and x == NEXT_X and y == NEXT_Y) return .next;
        return null;
    }

    pub fn reset(self: *SessionTokenSlot) void {
        self.* = .{};
    }
};

pub const TokenRegistry = struct {
    slots: [session.MAX_SESSIONS]SessionTokenSlot = [_]SessionTokenSlot{.{}} ** session.MAX_SESSIONS,

    pub fn findSlot(self: *TokenRegistry, sess_key: usize) ?*SessionTokenSlot {
        if (sess_key == 0) return null;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.sess_key == sess_key) return slot;
        }
        return null;
    }

    pub fn findSlotConst(self: *const TokenRegistry, sess_key: usize) ?*const SessionTokenSlot {
        if (sess_key == 0) return null;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.sess_key == sess_key) return slot;
        }
        return null;
    }

    pub fn getOrCreateSlot(self: *TokenRegistry, sess_key: usize) ?*SessionTokenSlot {
        if (sess_key == 0) return null;
        if (self.findSlot(sess_key)) |existing| return existing;
        for (&self.slots) |*slot| {
            if (!slot.in_use) {
                slot.reset();
                slot.in_use = true;
                slot.sess_key = sess_key;
                return slot;
            }
        }
        return null;
    }

    pub fn setToken(self: *TokenRegistry, sess_key: usize, dir: TokenDir, p_item: usize, unit_id: u32) bool {
        if (sess_key == 0 or (p_item == 0 and unit_id == 0)) return false;
        const slot = self.getOrCreateSlot(sess_key) orelse return false;
        switch (dir) {
            .prev => {
                slot.prev_token_ptr = p_item;
                slot.prev_token_uid = unit_id;
            },
            .next => {
                slot.next_token_ptr = p_item;
                slot.next_token_uid = unit_id;
            },
        }
        return true;
    }

    pub fn clearToken(self: *TokenRegistry, sess_key: usize, dir: TokenDir) void {
        const slot = self.findSlot(sess_key) orelse return;
        switch (dir) {
            .prev => {
                slot.prev_token_ptr = 0;
                slot.prev_token_uid = 0;
            },
            .next => {
                slot.next_token_ptr = 0;
                slot.next_token_uid = 0;
            },
        }
        if (slot.isEmpty()) {
            slot.reset();
        }
    }

    pub fn clearSession(self: *TokenRegistry, sess_key: usize) void {
        if (sess_key == 0) return;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.sess_key == sess_key) {
                slot.reset();
            }
        }
    }

    pub fn clearAll(self: *TokenRegistry) void {
        for (&self.slots) |*slot| {
            slot.reset();
        }
    }

    pub fn isTokenItem(self: *const TokenRegistry, p_item: usize) bool {
        if (p_item == 0) return false;
        for (&self.slots) |*slot| {
            if (slot.in_use and slot.matchPtr(p_item) != null) return true;
        }
        return false;
    }

    pub fn isTokenUnitId(self: *const TokenRegistry, sess_key: usize, uid: u32) bool {
        if (uid == 0) return false;
        const slot = self.findSlotConst(sess_key) orelse return false;
        return slot.matchUid(uid) != null;
    }

    pub fn getTokenDirByUid(self: *const TokenRegistry, sess_key: usize, uid: u32) ?TokenDir {
        if (uid == 0) return null;
        const slot = self.findSlotConst(sess_key) orelse return null;
        return slot.matchUid(uid);
    }

    pub fn getTokenDirByPtr(self: *const TokenRegistry, sess_key: usize, p_item: usize) ?TokenDir {
        if (p_item == 0) return null;
        const slot = self.findSlotConst(sess_key) orelse return null;
        return slot.matchPtr(p_item);
    }

    pub fn activeSessionCount(self: *const TokenRegistry) usize {
        var count: usize = 0;
        for (&self.slots) |*slot| {
            if (slot.in_use) count += 1;
        }
        return count;
    }
};

// ============================================================================
// Packet Wire Parsers & Interception Policy Engine (Pure, Host-Testable)
// ============================================================================

/// Verified 1.14d C2S 0x18 layout (`SCMD_0x18 @ 0x0054ABB0`, exact length 17 bytes).
pub const Packet0x18 = struct {
    cursor_item_id: u32,
    x: i32,
    y: i32,
    buffer_id: u32,
};

/// Verified 1.14d C2S 0x19 layout (`SCMD_0x19 @ 0x0054ACD0`, exact length 5 bytes).
pub const Packet0x19 = struct {
    picked_item_id: u32,
};

/// Verified 1.14d C2S 0x1F layout (`SCMD_0x1F @ 0x0054B0F0`, exact length 17 bytes).
pub const Packet0x1F = struct {
    cursor_item_id: u32,
    target_item_id: u32,
    x: i32,
    y: i32,
};

pub fn parsePacket0x18(raw: []const u8) ?Packet0x18 {
    if (raw.len != 17 or raw[0] != 0x18) return null;
    return .{
        .cursor_item_id = std.mem.readInt(u32, raw[1..5], .little),
        .x = std.mem.readInt(i32, raw[5..9], .little),
        .y = std.mem.readInt(i32, raw[9..13], .little),
        .buffer_id = std.mem.readInt(u32, raw[13..17], .little),
    };
}

pub fn parsePacket0x19(raw: []const u8) ?Packet0x19 {
    if (raw.len != 5 or raw[0] != 0x19) return null;
    return .{
        .picked_item_id = std.mem.readInt(u32, raw[1..5], .little),
    };
}

pub fn parsePacket0x1F(raw: []const u8) ?Packet0x1F {
    if (raw.len != 17 or raw[0] != 0x1F) return null;
    return .{
        .cursor_item_id = std.mem.readInt(u32, raw[1..5], .little),
        .target_item_id = std.mem.readInt(u32, raw[5..9], .little),
        .x = std.mem.readInt(i32, raw[9..13], .little),
        .y = std.mem.readInt(i32, raw[13..17], .little),
    };
}

pub const Packet0x19Decision = union(enum) {
    pass_through,
    /// Consume C2S 0x19 (return 0, do NOT pick token onto cursor) and turn page.
    turn_page: TokenDir,
};

pub const Packet0x1FDecision = union(enum) {
    pass_through,
    /// Consume C2S 0x1F (return 0), leave held cursor item intact for cross-page transport, and turn page.
    turn_page_preserve_cursor: TokenDir,
};

pub const Packet0x18Decision = union(enum) {
    pass_through,
    /// Consume C2S 0x18 (return 0) and send the returned concise error message.
    block_token_overlap: []const u8,
};

/// Pure C2S 0x19 decision against an explicit `TokenRegistry`.
pub fn decidePacket0x19In(
    reg: *const TokenRegistry,
    sess: *const session.PlayerSession,
    picked_item_id: u32,
) Packet0x19Decision {
    if (picked_item_id == 0) return .pass_through;
    if (reg.getTokenDirByUid(@intFromPtr(sess), picked_item_id)) |dir| {
        return .{ .turn_page = dir };
    }
    return .pass_through;
}

/// Pure C2S 0x1F decision against an explicit `TokenRegistry`.
/// Matches active token by `target_item_id` first (handles multi-slot held items whose
/// placement origin differs from `(4,7)/(5,7)`), then by active token coordinates `(x, y)`,
/// and finally guards against a token somehow appearing as `cursor_item_id`.
pub fn decidePacket0x1FIn(
    reg: *const TokenRegistry,
    sess: *const session.PlayerSession,
    cursor_item_id: u32,
    target_item_id: u32,
    x: i32,
    y: i32,
) Packet0x1FDecision {
    const slot = reg.findSlotConst(@intFromPtr(sess)) orelse return .pass_through;

    if (slot.matchUid(target_item_id)) |dir| {
        return .{ .turn_page_preserve_cursor = dir };
    }
    if (slot.matchActiveCoord(x, y)) |dir| {
        return .{ .turn_page_preserve_cursor = dir };
    }
    if (slot.matchUid(cursor_item_id)) |dir| {
        return .{ .turn_page_preserve_cursor = dir };
    }
    return .pass_through;
}

/// Pure C2S 0x18 decision against an explicit `TokenRegistry`.
/// Blocks placement into Stash (`buffer_id == 4`) whenever the item's footprint
/// `[x .. x + item_w - 1, y .. y + item_h - 1]` overlaps any currently active token cell.
pub fn decidePacket0x18In(
    reg: *const TokenRegistry,
    sess: *const session.PlayerSession,
    x: i32,
    y: i32,
    item_w: u8,
    item_h: u8,
    buffer_id: u32,
) Packet0x18Decision {
    if (buffer_id != BUFFER_ID_STASH) return .pass_through;
    if (item_w == 0 or item_h == 0) return .pass_through;

    const slot = reg.findSlotConst(@intFromPtr(sess)) orelse return .pass_through;
    if (slot.hasPrev() and rectContainsCell(x, y, item_w, item_h, PREV_X, PREV_Y)) {
        return .{ .block_token_overlap = BLOCK_PLACE_ON_TOKEN_MSG };
    }
    if (slot.hasNext() and rectContainsCell(x, y, item_w, item_h, NEXT_X, NEXT_Y)) {
        return .{ .block_token_overlap = BLOCK_PLACE_ON_TOKEN_MSG };
    }
    return .pass_through;
}

// ============================================================================
// Generic EngineAdapter Orchestration (Host-Testable Injection & Removal)
// ============================================================================

pub const SpawnedToken = struct {
    p_item: usize,
    unit_id: u32,
};

/// Idempotent, legacy-safe token injection using a generic `EngineAdapter`.
///
/// Required `engine` methods:
/// - `isUnitInStash(p_player: usize, p_item: usize) bool`
/// - `isStashCellOccupied(p_player: usize, cell_x: u8, cell_y: u8, reg: *const TokenRegistry) bool`
/// - `spawnAndPlaceToken(p_game: usize, p_player: usize, dir: TokenDir, name_z: [:0]const u8) ?SpawnedToken`
/// - `removeToken(p_game: usize, p_player: usize, p_item: usize) void`
/// - `sendWarningMessage(p_player: usize, msg: []const u8) void`
pub fn injectTokensWithEngine(
    reg: *TokenRegistry,
    enable_tokens: bool,
    p_game: usize,
    p_player: usize,
    sess: *session.PlayerSession,
    max_pages: u8,
    engine: anytype,
) TokenInjectionPlan {
    const sess_key = @intFromPtr(sess);

    if (!enable_tokens) {
        removeTokensWithEngine(reg, p_game, p_player, sess, engine);
        return planTokenInjection(false, false, false, sess.token_occupied_warned);
    }

    // Check whether existing tracked tokens are still live in stash (e.g. reopen on same page).
    // Clear any stale pointer entries first so occupancy checks remain accurate.
    var prev_alive = false;
    var next_alive = false;
    if (reg.findSlot(sess_key)) |slot| {
        if (slot.prev_token_ptr != 0) {
            if (engine.isUnitInStash(p_player, slot.prev_token_ptr)) {
                prev_alive = true;
            } else {
                reg.clearToken(sess_key, .prev);
            }
        }
        if (reg.findSlot(sess_key)) |slot2| {
            if (slot2.next_token_ptr != 0) {
                if (engine.isUnitInStash(p_player, slot2.next_token_ptr)) {
                    next_alive = true;
                } else {
                    reg.clearToken(sess_key, .next);
                }
            }
        }
    }

    const prev_occupied = if (prev_alive) false else engine.isStashCellOccupied(p_player, PREV_X, PREV_Y, reg);
    const next_occupied = if (next_alive) false else engine.isStashCellOccupied(p_player, NEXT_X, NEXT_Y, reg);

    const plan = planTokenInjection(true, prev_occupied, next_occupied, sess.token_occupied_warned);

    var name_buf: [16]u8 = undefined;
    if (plan.inject_prev and !prev_alive) {
        const name_z = formatTokenName(.prev, sess.current_page, max_pages, &name_buf);
        if (engine.spawnAndPlaceToken(p_game, p_player, .prev, name_z)) |tok| {
            _ = reg.setToken(sess_key, .prev, tok.p_item, tok.unit_id);
        }
    }
    if (plan.inject_next and !next_alive) {
        const name_z = formatTokenName(.next, sess.current_page, max_pages, &name_buf);
        if (engine.spawnAndPlaceToken(p_game, p_player, .next, name_z)) |tok| {
            _ = reg.setToken(sess_key, .next, tok.p_item, tok.unit_id);
        }
    }

    if (plan.should_warn_occupied) {
        sess.token_occupied_warned = true;
        engine.sendWarningMessage(p_player, OCCUPIED_WARNING_MSG);
    }

    return plan;
}

/// Safely remove all live tokens tracked for `sess` and unregister them BEFORE engine removal.
pub fn removeTokensWithEngine(
    reg: *TokenRegistry,
    p_game: usize,
    p_player: usize,
    sess: *session.PlayerSession,
    engine: anytype,
) void {
    const sess_key = @intFromPtr(sess);
    const slot = reg.findSlot(sess_key) orelse return;
    const prev_ptr = slot.prev_token_ptr;
    const next_ptr = slot.next_token_ptr;

    // Unregister first so reentrancy or concurrent serialization never sees stale pointers.
    reg.clearSession(sess_key);

    if (prev_ptr != 0 and engine.isUnitInStash(p_player, prev_ptr)) {
        engine.removeToken(p_game, p_player, prev_ptr);
    }
    if (next_ptr != 0 and engine.isUnitInStash(p_player, next_ptr)) {
        engine.removeToken(p_game, p_player, next_ptr);
    }
}

// ============================================================================
// Global Registry State & `swap_txn.ExtensionHooks` Live Bindings
// ============================================================================

pub var g_registry: TokenRegistry = .{};
pub var g_tokens_enabled: bool = true;

/// Configure token mode once at startup (`token.setTokensEnabled(g_config.enable_tokens)`).
pub fn setTokensEnabled(enabled: bool) void {
    g_tokens_enabled = enabled;
}

/// Directly mountable on `swap_txn.ExtensionHooks.is_token_item`.
pub fn isTokenItem(p_item: usize) bool {
    return g_registry.isTokenItem(p_item);
}

pub fn isTokenUnitId(sess: *const session.PlayerSession, uid: u32) bool {
    return g_registry.isTokenUnitId(@intFromPtr(sess), uid);
}

pub fn clearSessionTokens(sess: *const session.PlayerSession) void {
    g_registry.clearSession(@intFromPtr(sess));
}

pub fn clearSessionTokensByKey(sess_key: usize) void {
    g_registry.clearSession(sess_key);
}

pub fn clearAllTokens() void {
    g_registry.clearAll();
}

pub fn decidePacket0x19(sess: *const session.PlayerSession, picked_item_id: u32) Packet0x19Decision {
    return decidePacket0x19In(&g_registry, sess, picked_item_id);
}

pub fn decidePacket0x1F(
    sess: *const session.PlayerSession,
    cursor_item_id: u32,
    target_item_id: u32,
    x: i32,
    y: i32,
) Packet0x1FDecision {
    return decidePacket0x1FIn(&g_registry, sess, cursor_item_id, target_item_id, x, y);
}

pub fn decidePacket0x18(
    sess: *const session.PlayerSession,
    x: i32,
    y: i32,
    item_w: u8,
    item_h: u8,
    buffer_id: u32,
) Packet0x18Decision {
    return decidePacket0x18In(&g_registry, sess, x, y, item_w, item_h, buffer_id);
}

/// Directly mountable on `swap_txn.ExtensionHooks.inject_tokens`.
pub fn injectTokens(p_game: usize, p_player: usize, sess: *session.PlayerSession, max_pages: u8) void {
    _ = injectTokensWithEngine(&g_registry, g_tokens_enabled, p_game, p_player, sess, max_pages, LiveTokenEngine{});
}

/// Directly mountable on `swap_txn.ExtensionHooks.remove_tokens`.
pub fn removeTokens(p_game: usize, p_player: usize, sess: *session.PlayerSession) void {
    removeTokensWithEngine(&g_registry, p_game, p_player, sess, LiveTokenEngine{});
}

// ============================================================================
// Live 1.14d Engine Adapter (32-bit x86 Game.exe)
// ============================================================================

/// 1.14d Blizzard `ItemGenerationData` (0x84 bytes) passed to `ITEMS_Create @ 0x00558D90`.
pub const ItemGenerationData = extern struct {
    pUnit: ?*d2.UnitAny, // 0x00
    pNext: ?*anyopaque, // 0x04
    pGame: ?*anyopaque, // 0x08
    nItemLevel: i32, // 0x0C
    field_0x10: u32, // 0x10
    nItemClassId: i32, // 0x14
    dwMode: i32, // 0x18
    nPosX: i32, // 0x1C
    nPosY: i32, // 0x20
    pDrlgRoom: ?*anyopaque, // 0x24
    usually_one: i16, // 0x28
    wItemFormat: u16, // 0x2A
    somethingCustom: i32, // 0x2C
    eQuality: u32, // 0x30
    nPriceMaybe: i32, // 0x34
    durability: u32, // 0x38
    maxDurability: u32, // 0x3C
    dwFileIndex: u32, // 0x40
    eItemFlag: u32, // 0x44
    nInitSeed: i32, // 0x48
    nModSeed: i32, // 0x4C
    bGrade: u8, // 0x50
    _51: [7]u8, // 0x51 .. 0x57
    szCustomName: [16]u8, // 0x58 .. 0x67
    _68: [24]u8, // 0x68 .. 0x7F
    nFlags: u32, // 0x80
};

comptime {
    if (@sizeOf(usize) == 4) {
        std.debug.assert(@sizeOf(ItemGenerationData) == 0x84);
        std.debug.assert(@offsetOf(ItemGenerationData, "pGame") == 0x08);
        std.debug.assert(@offsetOf(ItemGenerationData, "nItemClassId") == 0x14);
        std.debug.assert(@offsetOf(ItemGenerationData, "eQuality") == 0x30);
        std.debug.assert(@offsetOf(ItemGenerationData, "eItemFlag") == 0x44);
        std.debug.assert(@offsetOf(ItemGenerationData, "szCustomName") == 0x58);
    }
}

pub const ItemDimensions = struct {
    w: u8,
    h: u8,
};

var g_cached_jewel_class_id: i32 = -1;

/// 0x00633680: `DATATBLS_GetItemIdFromItemCode(__stdcall dwCode) -> i32`
pub fn getItemIdFromCode(dw_code: u32) i32 {
    if (builtin.cpu.arch != .x86) return -1;
    const Fn = *const fn (u32) callconv(.winapi) i32;
    const f: Fn = @ptrFromInt(ADDR_GET_ITEM_ID_FROM_CODE);
    return f(dw_code);
}

/// 0x00628370: `ITEMS_SetPersonalizedName(__stdcall pItem, szName) -> void`
pub fn setItemPersonalizedName(p_item: *d2.UnitAny, name_z: [*:0]const u8) void {
    if (builtin.cpu.arch != .x86) return;
    const Fn = *const fn (*d2.UnitAny, [*:0]const u8) callconv(.winapi) void;
    const f: Fn = @ptrFromInt(ADDR_ITEMS_SET_PERSONALIZED_NAME);
    f(p_item, name_z);
}

/// 0x00628420: `ITEMS_SetVarGfx(__stdcall pItem, varGfx) -> void`
pub fn setItemVarGfx(p_item: *d2.UnitAny, var_gfx: u8) void {
    if (builtin.cpu.arch != .x86) return;
    const Fn = *const fn (*d2.UnitAny, u8) callconv(.winapi) void;
    const f: Fn = @ptrFromInt(ADDR_ITEMS_SET_VAR_GFX);
    f(p_item, var_gfx);
}

/// 0x006286C0: `ITEMS_GetDimensions(__stdcall pItem, *u8 w, *u8 h, szFile, nLine) -> void`
pub fn getItemDimensions(p_item: *d2.UnitAny) ItemDimensions {
    if (builtin.cpu.arch != .x86) return .{ .w = 1, .h = 1 };
    var w: u8 = 0;
    var h: u8 = 0;
    const Fn = *const fn (*d2.UnitAny, *u8, *u8, ?*const anyopaque, u32) callconv(.winapi) void;
    const f: Fn = @ptrFromInt(ADDR_ITEMS_GET_DIMENSIONS);
    f(p_item, &w, &h, null, 0);
    return .{ .w = w, .h = h };
}

/// 0x00552F60: `SUNIT_GetServerUnit(__fastcall ECX=pGame, EDX=unitType, stack=[unitId]) -> ?*UnitAny`
pub fn getServerUnit(p_game: usize, unit_type: u32, unit_id: u32) ?*d2.UnitAny {
    if (builtin.cpu.arch != .x86) return null;
    if (p_game <= d2.MIN_VALID_PTR) return null;
    const args = [3]u32{
        unit_id,
        unit_type,
        @intCast(p_game),
    };
    const raw = asm volatile (
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\pushl 8(%[a])
        \\popl %%ecx
        \\popl %%edx
        \\movl $0x00552F60, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw <= d2.MIN_VALID_PTR) null else @ptrFromInt(raw);
}

/// 0x00558D90: `ITEMS_Create(__fastcall ECX=pGame, EDX=&genCtx, stack=[1]) -> ?*UnitAny`
pub fn createItemWithGenData(p_game: usize, gen: *ItemGenerationData) ?*d2.UnitAny {
    if (builtin.cpu.arch != .x86) return null;
    if (p_game <= d2.MIN_VALID_PTR) return null;
    const args = [2]u32{
        @intCast(p_game),
        @intFromPtr(gen),
    };
    const raw = asm volatile (
        \\pushl $1
        \\pushl (%[a])
        \\pushl 4(%[a])
        \\popl %%edx
        \\popl %%ecx
        \\movl $0x00558D90, %%eax
        \\call *%%eax
        : [ret] "={eax}" (-> usize),
        : [a] "r" (&args),
        : .{ .ecx = true, .edx = true, .memory = true }
    );
    return if (raw <= d2.MIN_VALID_PTR) null else @ptrFromInt(raw);
}

fn readItemStaticPos(p_item: *const d2.UnitAny) ?struct { x: i32, y: i32 } {
    const raw_path = p_item.pPath orelse return null;
    const base = @intFromPtr(raw_path);
    if (base <= d2.MIN_VALID_PTR) return null;
    const px: *align(1) const i32 = @ptrFromInt(base + OFFSET_STATIC_PATH_X);
    const py: *align(1) const i32 = @ptrFromInt(base + OFFSET_STATIC_PATH_Y);
    return .{ .x = px.*, .y = py.* };
}

pub const LiveTokenEngine = struct {
    pub fn isUnitInStash(_: LiveTokenEngine, p_player: usize, p_target_item: usize) bool {
        if (builtin.cpu.arch != .x86) return false;
        if (p_player <= d2.MIN_VALID_PTR or p_target_item <= d2.MIN_VALID_PTR) return false;
        const player: *const d2.UnitAny = @ptrFromInt(p_player);
        const inv = player.pInventory orelse return false;

        var curr = inv.pFirstItem;
        var guard: usize = 0;
        while (curr) |item| : (guard += 1) {
            if (guard > 512) break;
            if (@intFromPtr(item) == p_target_item and d2.isStashItemUnit(item)) {
                return true;
            }
            const idata = d2.getItemData(item) orelse break;
            curr = idata.pNextItem;
        }
        return false;
    }

    pub fn isStashCellOccupied(
        _: LiveTokenEngine,
        p_player: usize,
        cell_x: u8,
        cell_y: u8,
        reg: *const TokenRegistry,
    ) bool {
        if (builtin.cpu.arch != .x86) return false;
        if (p_player <= d2.MIN_VALID_PTR) return false;
        const player: *const d2.UnitAny = @ptrFromInt(p_player);
        const inv = player.pInventory orelse return false;

        var curr = inv.pFirstItem;
        var guard: usize = 0;
        while (curr) |item| : (guard += 1) {
            if (guard > 512) break;
            const idata = d2.getItemData(item) orelse break;
            const next_item = idata.pNextItem;

            if (d2.isStashItemUnit(item) and !reg.isTokenItem(@intFromPtr(item))) {
                if (readItemStaticPos(item)) |pos| {
                    const dims = getItemDimensions(item);
                    const w: u8 = if (dims.w > 0) dims.w else 1;
                    const h: u8 = if (dims.h > 0) dims.h else 1;
                    if (rectContainsCell(pos.x, pos.y, w, h, cell_x, cell_y)) {
                        return true;
                    }
                }
            }

            curr = next_item;
        }
        return false;
    }

    pub fn spawnAndPlaceToken(
        _: LiveTokenEngine,
        p_game: usize,
        p_player: usize,
        dir: TokenDir,
        name_z: [:0]const u8,
    ) ?SpawnedToken {
        if (builtin.cpu.arch != .x86) return null;
        if (p_game <= d2.MIN_VALID_PTR or p_player <= d2.MIN_VALID_PTR) return null;

        if (g_cached_jewel_class_id < 0) {
            g_cached_jewel_class_id = getItemIdFromCode(TOKEN_ITEM_CODE);
            if (g_cached_jewel_class_id < 0) return null;
        }

        var gen = std.mem.zeroes(ItemGenerationData);
        gen.pGame = @ptrFromInt(p_game);
        gen.nItemLevel = 1;
        gen.nItemClassId = g_cached_jewel_class_id;
        gen.dwMode = @intCast(d2.ITEM_MODE_CURSOR);
        gen.usually_one = 1;
        gen.wItemFormat = 0x65; // LoD 1.14d item format
        gen.somethingCustom = 1;
        gen.eQuality = TOKEN_QUALITY; // Normal white (zero affixes)
        gen.eItemFlag = TOKEN_FLAGS;
        @memcpy(gen.szCustomName[0..name_z.len], name_z);
        gen.szCustomName[name_z.len] = 0;

        const item = createItemWithGenData(p_game, &gen) orelse return null;
        const idata = d2.getItemData(item) orelse {
            d2.removeItemAndFree(p_game, item);
            return null;
        };

        // Enforce exact recipe fields after engine generation
        idata.dwQuality = TOKEN_QUALITY;
        idata.dwItemFlags |= TOKEN_FLAGS;
        setItemPersonalizedName(item, name_z.ptr);
        setItemVarGfx(item, dir.varGfx());

        if (!d2.putItemInStashSilent(p_game, p_player, item, dir.coordX(), dir.coordY())) {
            d2.removeItemAndFree(p_game, item);
            return null;
        }

        d2.sendItemAddPacket(p_player, item);
        return .{
            .p_item = @intFromPtr(item),
            .unit_id = item.dwUnitId,
        };
    }

    pub fn removeToken(_: LiveTokenEngine, p_game: usize, p_player: usize, p_item: usize) void {
        if (builtin.cpu.arch != .x86) return;
        if (p_game <= d2.MIN_VALID_PTR or p_player <= d2.MIN_VALID_PTR or p_item <= d2.MIN_VALID_PTR) return;
        d2.removePlayerItem(p_game, p_player, @ptrFromInt(p_item));
    }

    pub fn sendWarningMessage(_: LiveTokenEngine, p_player: usize, msg: []const u8) void {
        if (builtin.cpu.arch != .x86) return;
        d2.sendServerMessage(p_player, msg, d2.COLOR_GOLD);
    }
};

// ============================================================================
// Host Unit Tests
// ============================================================================

test "token recipe constants match Spec §5.1 exactly" {
    try std.testing.expectEqual(@as(u8, 4), PREV_X);
    try std.testing.expectEqual(@as(u8, 7), PREV_Y);
    try std.testing.expectEqual(@as(u8, 5), NEXT_X);
    try std.testing.expectEqual(@as(u8, 7), NEXT_Y);
    try std.testing.expectEqual(@as(u32, 0x2077656A), TOKEN_ITEM_CODE);
    try std.testing.expectEqual(@as(u32, 2), TOKEN_QUALITY);
    try std.testing.expectEqual(@as(u8, 1), PREV_VAR_GFX);
    try std.testing.expectEqual(@as(u8, 4), NEXT_VAR_GFX);
    try std.testing.expectEqual(@as(u32, 0x01001010), TOKEN_FLAGS);
    try std.testing.expectEqual(@as(u8, 4), TokenDir.prev.coordX());
    try std.testing.expectEqual(@as(u8, 7), TokenDir.prev.coordY());
    try std.testing.expectEqual(@as(u8, 1), TokenDir.prev.varGfx());
    try std.testing.expectEqual(@as(u8, 5), TokenDir.next.coordX());
    try std.testing.expectEqual(@as(u8, 7), TokenDir.next.coordY());
    try std.testing.expectEqual(@as(u8, 4), TokenDir.next.varGfx());
}

test "formatTokenName satisfies <=15B 7-bit ASCII invariant across all 1..50 page pairs" {
    var buf: [16]u8 = undefined;

    // Exact Spec §5.1 examples
    try std.testing.expectEqualStrings("<< Prev P1/10", formatTokenName(.prev, 1, 10, &buf));
    try std.testing.expectEqualStrings("Next P1/10 >>", formatTokenName(.next, 1, 10, &buf));
    try std.testing.expectEqualStrings("<< Prev 10/50", formatTokenName(.prev, 10, 50, &buf));
    try std.testing.expectEqualStrings("Next 10/50 >>", formatTokenName(.next, 10, 50, &buf));
    try std.testing.expectEqualStrings("<< Prev 50/50", formatTokenName(.prev, 50, 50, &buf));
    try std.testing.expectEqualStrings("Next 50/50 >>", formatTokenName(.next, 50, 50, &buf));

    // Extreme u8 boundary (255/255) still fits <= 15 bytes via P-omission
    const prev_max = formatTokenName(.prev, 255, 255, &buf);
    try std.testing.expect(prev_max.len <= MAX_PERSONALIZED_NAME_LEN);
    try std.testing.expectEqualStrings("<< Prev 255/255", prev_max);
    const next_max = formatTokenName(.next, 255, 255, &buf);
    try std.testing.expect(next_max.len <= MAX_PERSONALIZED_NAME_LEN);
    try std.testing.expectEqualStrings("Next 255/255 >>", next_max);

    // Exhaustive verification for all 1 <= cur <= max <= 50
    var max_p: u8 = 1;
    while (max_p <= 50) : (max_p += 1) {
        var cur_p: u8 = 1;
        while (cur_p <= max_p) : (cur_p += 1) {
            for ([_]TokenDir{ .prev, .next }) |dir| {
                const name = formatTokenName(dir, cur_p, max_p, &buf);
                try std.testing.expect(name.len > 0 and name.len <= MAX_PERSONALIZED_NAME_LEN);
                try std.testing.expectEqual(@as(u8, 0), buf[name.len]);
                for (name) |ch| {
                    try std.testing.expect(ch >= 0x20 and ch < 0x7F);
                }
            }
        }
    }
}

test "planTokenInjection covers all 4 occupancy combinations and enable_tokens=false" {
    // enable_tokens = true, already_warned = false
    try std.testing.expectEqual(
        TokenInjectionPlan{ .inject_prev = true, .inject_next = true, .should_warn_occupied = false },
        planTokenInjection(true, false, false, false),
    );
    try std.testing.expectEqual(
        TokenInjectionPlan{ .inject_prev = false, .inject_next = true, .should_warn_occupied = true },
        planTokenInjection(true, true, false, false),
    );
    try std.testing.expectEqual(
        TokenInjectionPlan{ .inject_prev = true, .inject_next = false, .should_warn_occupied = true },
        planTokenInjection(true, false, true, false),
    );
    try std.testing.expectEqual(
        TokenInjectionPlan{ .inject_prev = false, .inject_next = false, .should_warn_occupied = true },
        planTokenInjection(true, true, true, false),
    );

    // enable_tokens = true, already_warned = true -> suppress duplicate warnings
    try std.testing.expectEqual(
        TokenInjectionPlan{ .inject_prev = false, .inject_next = true, .should_warn_occupied = false },
        planTokenInjection(true, true, false, true),
    );
    try std.testing.expectEqual(
        TokenInjectionPlan{ .inject_prev = false, .inject_next = false, .should_warn_occupied = false },
        planTokenInjection(true, true, true, true),
    );

    // enable_tokens = false (48-slot command-only mode) -> never inject, never warn
    for ([_]bool{ false, true }) |prev_occ| {
        for ([_]bool{ false, true }) |next_occ| {
            try std.testing.expectEqual(
                TokenInjectionPlan{ .inject_prev = false, .inject_next = false, .should_warn_occupied = false },
                planTokenInjection(false, prev_occ, next_occ, false),
            );
        }
    }
}

test "rectContainsCell checks single/multi-slot footprints and resists integer overflow" {
    try std.testing.expect(rectContainsCell(4, 7, 1, 1, PREV_X, PREV_Y));
    try std.testing.expect(!rectContainsCell(4, 7, 1, 1, NEXT_X, NEXT_Y));
    // 2x4 armor at (3, 4) covers x=[3,4], y=[4,5,6,7] -> overlaps (4,7)
    try std.testing.expect(rectContainsCell(3, 4, 2, 4, PREV_X, PREV_Y));
    try std.testing.expect(!rectContainsCell(3, 4, 2, 4, NEXT_X, NEXT_Y));
    // 2x4 armor at (2, 4) covers x=[2,3], y=[4..7] -> misses both tokens
    try std.testing.expect(!rectContainsCell(2, 4, 2, 4, PREV_X, PREV_Y));
    // 2x3 item at (4, 4) covers y=[4..6] -> stops right above row 7
    try std.testing.expect(!rectContainsCell(4, 4, 2, 3, PREV_X, PREV_Y));
    try std.testing.expect(!rectContainsCell(4, 4, 2, 3, NEXT_X, NEXT_Y));
    // Degenerate zero size and extreme coordinates
    try std.testing.expect(!rectContainsCell(4, 7, 0, 1, PREV_X, PREV_Y));
    try std.testing.expect(!rectContainsCell(std.math.maxInt(i32), std.math.maxInt(i32), 2, 4, PREV_X, PREV_Y));
    try std.testing.expect(!rectContainsCell(std.math.minInt(i32), 7, 2, 1, PREV_X, PREV_Y));
}

test "TokenRegistry isolates sessions, recognizes token ptrs/uids, and cleans up cleanly" {
    var reg = TokenRegistry{};
    const s1 = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(s1);
    const s2 = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(s2);
    s1.* = .{};
    s2.* = .{};

    const k1 = @intFromPtr(s1);
    const k2 = @intFromPtr(s2);

    try std.testing.expect(reg.setToken(k1, .prev, 0x1001, 101));
    try std.testing.expect(reg.setToken(k1, .next, 0x1002, 102));
    try std.testing.expect(reg.setToken(k2, .prev, 0x2001, 201));
    try std.testing.expectEqual(@as(usize, 2), reg.activeSessionCount());

    // Exact ptr identification
    try std.testing.expect(reg.isTokenItem(0x1001));
    try std.testing.expect(reg.isTokenItem(0x1002));
    try std.testing.expect(reg.isTokenItem(0x2001));
    try std.testing.expect(!reg.isTokenItem(0x9999));
    try std.testing.expect(!reg.isTokenItem(0));

    // Per-session unitId isolation
    try std.testing.expect(reg.isTokenUnitId(k1, 101));
    try std.testing.expect(reg.isTokenUnitId(k1, 102));
    try std.testing.expect(!reg.isTokenUnitId(k1, 201));
    try std.testing.expect(reg.isTokenUnitId(k2, 201));
    try std.testing.expect(!reg.isTokenUnitId(k2, 101));

    // Clear session 1 leaves session 2 intact
    reg.clearSession(k1);
    try std.testing.expectEqual(@as(usize, 1), reg.activeSessionCount());
    try std.testing.expect(!reg.isTokenItem(0x1001));
    try std.testing.expect(!reg.isTokenItem(0x1002));
    try std.testing.expect(!reg.isTokenUnitId(k1, 101));
    try std.testing.expect(reg.isTokenItem(0x2001));
    try std.testing.expect(reg.isTokenUnitId(k2, 201));
}

test "decidePacket0x19 intercepts token clicks and passes through normal items" {
    var reg = TokenRegistry{};
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};

    try std.testing.expect(reg.setToken(@intFromPtr(sess), .prev, 0xA001, 5001));
    try std.testing.expect(reg.setToken(@intFromPtr(sess), .next, 0xA002, 5002));

    try std.testing.expectEqual(Packet0x19Decision{ .turn_page = .prev }, decidePacket0x19In(&reg, sess, 5001));
    try std.testing.expectEqual(Packet0x19Decision{ .turn_page = .next }, decidePacket0x19In(&reg, sess, 5002));
    try std.testing.expectEqual(Packet0x19Decision.pass_through, decidePacket0x19In(&reg, sess, 7777));
    try std.testing.expectEqual(Packet0x19Decision.pass_through, decidePacket0x19In(&reg, sess, 0));

    // Wire parser verification
    var pkt: [5]u8 = .{ 0x19, 0, 0, 0, 0 };
    std.mem.writeInt(u32, pkt[1..5], 5002, .little);
    const parsed = parsePacket0x19(&pkt).?;
    try std.testing.expectEqual(@as(u32, 5002), parsed.picked_item_id);
    try std.testing.expect(parsePacket0x19(pkt[0..4]) == null);
}

test "decidePacket0x1F preserves cursor item for cross-page transport on uid or coord hit" {
    var reg = TokenRegistry{};
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};

    try std.testing.expect(reg.setToken(@intFromPtr(sess), .prev, 0xB001, 6001));
    try std.testing.expect(reg.setToken(@intFromPtr(sess), .next, 0xB002, 6002));

    // Holding 2x4 armor (uid=9999) and clicking prev token (origin (4,4) != (4,7), matched by target_item_id)
    try std.testing.expectEqual(
        Packet0x1FDecision{ .turn_page_preserve_cursor = .prev },
        decidePacket0x1FIn(&reg, sess, 9999, 6001, 4, 4),
    );
    // Clicking active next token coordinate (5, 7) even if target_item_id wasn't matched
    try std.testing.expectEqual(
        Packet0x1FDecision{ .turn_page_preserve_cursor = .next },
        decidePacket0x1FIn(&reg, sess, 9999, 0, NEXT_X, NEXT_Y),
    );
    // Swapping normal item in normal slot passes through
    try std.testing.expectEqual(
        Packet0x1FDecision.pass_through,
        decidePacket0x1FIn(&reg, sess, 9999, 8888, 0, 0),
    );

    // If prev token was NOT injected (legacy occupied slot), clicking (4,7) passes through!
    reg.clearToken(@intFromPtr(sess), .prev);
    try std.testing.expectEqual(
        Packet0x1FDecision.pass_through,
        decidePacket0x1FIn(&reg, sess, 9999, 8888, PREV_X, PREV_Y),
    );

    // Wire parser verification
    var pkt: [17]u8 = [_]u8{0} ** 17;
    pkt[0] = 0x1F;
    std.mem.writeInt(u32, pkt[1..5], 9999, .little);
    std.mem.writeInt(u32, pkt[5..9], 6002, .little);
    std.mem.writeInt(i32, pkt[9..13], 5, .little);
    std.mem.writeInt(i32, pkt[13..17], 7, .little);
    const parsed = parsePacket0x1F(&pkt).?;
    try std.testing.expectEqual(@as(u32, 9999), parsed.cursor_item_id);
    try std.testing.expectEqual(@as(u32, 6002), parsed.target_item_id);
    try std.testing.expectEqual(@as(i32, 5), parsed.x);
    try std.testing.expectEqual(@as(i32, 7), parsed.y);
}

test "decidePacket0x18 blocks multi-slot stash overlaps and allows non-stash or free slots" {
    var reg = TokenRegistry{};
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};

    try std.testing.expect(reg.setToken(@intFromPtr(sess), .prev, 0xC001, 7001));
    try std.testing.expect(reg.setToken(@intFromPtr(sess), .next, 0xC002, 7002));

    // Direct 1x1 placement onto prev or next token in Stash (buffer 4) -> blocked
    switch (decidePacket0x18In(&reg, sess, 4, 7, 1, 1, BUFFER_ID_STASH)) {
        .block_token_overlap => |msg| try std.testing.expect(msg.len > 0),
        .pass_through => return error.TestUnexpectedResult,
    }
    switch (decidePacket0x18In(&reg, sess, 5, 7, 1, 1, BUFFER_ID_STASH)) {
        .block_token_overlap => |msg| try std.testing.expect(msg.len > 0),
        .pass_through => return error.TestUnexpectedResult,
    }

    // Multi-slot 2x4 armor at (3, 4) overlaps (4, 7) -> blocked
    switch (decidePacket0x18In(&reg, sess, 3, 4, 2, 4, BUFFER_ID_STASH)) {
        .block_token_overlap => {},
        .pass_through => return error.TestUnexpectedResult,
    }

    // Adjacent 2x4 armor at (2, 4) and 2x3 shield at (4, 4) -> allowed
    try std.testing.expectEqual(Packet0x18Decision.pass_through, decidePacket0x18In(&reg, sess, 2, 4, 2, 4, BUFFER_ID_STASH));
    try std.testing.expectEqual(Packet0x18Decision.pass_through, decidePacket0x18In(&reg, sess, 4, 4, 2, 3, BUFFER_ID_STASH));

    // Non-stash buffers (0=inventory, 3=cube) at (4, 7) -> always allowed
    try std.testing.expectEqual(Packet0x18Decision.pass_through, decidePacket0x18In(&reg, sess, 4, 7, 1, 1, 0));
    try std.testing.expectEqual(Packet0x18Decision.pass_through, decidePacket0x18In(&reg, sess, 4, 7, 1, 1, 3));

    // Legacy slot with only next token active: (4, 7) allowed, (5, 7) blocked
    reg.clearToken(@intFromPtr(sess), .prev);
    try std.testing.expectEqual(Packet0x18Decision.pass_through, decidePacket0x18In(&reg, sess, 4, 7, 1, 1, BUFFER_ID_STASH));
    switch (decidePacket0x18In(&reg, sess, 5, 7, 1, 1, BUFFER_ID_STASH)) {
        .block_token_overlap => {},
        .pass_through => return error.TestUnexpectedResult,
    }

    // Wire parser verification
    var pkt: [17]u8 = [_]u8{0} ** 17;
    pkt[0] = 0x18;
    std.mem.writeInt(u32, pkt[1..5], 42, .little);
    std.mem.writeInt(i32, pkt[5..9], 3, .little);
    std.mem.writeInt(i32, pkt[9..13], 4, .little);
    std.mem.writeInt(u32, pkt[13..17], BUFFER_ID_STASH, .little);
    const parsed = parsePacket0x18(&pkt).?;
    try std.testing.expectEqual(@as(u32, 42), parsed.cursor_item_id);
    try std.testing.expectEqual(@as(i32, 3), parsed.x);
    try std.testing.expectEqual(@as(i32, 4), parsed.y);
    try std.testing.expectEqual(BUFFER_ID_STASH, parsed.buffer_id);
}

const FakeTokenEngine = struct {
    const FakeItem = struct {
        active: bool = false,
        ptr: usize = 0,
        uid: u32 = 0,
        x: i32 = 0,
        y: i32 = 0,
        w: u8 = 1,
        h: u8 = 1,
        name_buf: [16]u8 = [_]u8{0} ** 16,
        name_len: usize = 0,
    };

    items: [16]FakeItem = [_]FakeItem{.{}} ** 16,
    next_ptr: usize = 0x50000,
    next_uid: u32 = 9000,
    spawn_calls: usize = 0,
    remove_calls: usize = 0,
    warning_calls: usize = 0,

    fn addPlayerItem(self: *FakeTokenEngine, x: i32, y: i32, w: u8, h: u8) usize {
        for (&self.items) |*it| {
            if (!it.active) {
                self.next_ptr += 0x10;
                self.next_uid += 1;
                it.* = .{
                    .active = true,
                    .ptr = self.next_ptr,
                    .uid = self.next_uid,
                    .x = x,
                    .y = y,
                    .w = w,
                    .h = h,
                };
                return it.ptr;
            }
        }
        unreachable;
    }

    fn deleteItem(self: *FakeTokenEngine, ptr: usize) void {
        for (&self.items) |*it| {
            if (it.active and it.ptr == ptr) {
                it.active = false;
            }
        }
    }

    pub fn isUnitInStash(self: *const FakeTokenEngine, _: usize, p_item: usize) bool {
        for (&self.items) |*it| {
            if (it.active and it.ptr == p_item) return true;
        }
        return false;
    }

    pub fn isStashCellOccupied(
        self: *const FakeTokenEngine,
        _: usize,
        cell_x: u8,
        cell_y: u8,
        reg: *const TokenRegistry,
    ) bool {
        for (&self.items) |*it| {
            if (!it.active) continue;
            if (reg.isTokenItem(it.ptr)) continue;
            if (rectContainsCell(it.x, it.y, it.w, it.h, cell_x, cell_y)) return true;
        }
        return false;
    }

    pub fn spawnAndPlaceToken(
        self: *FakeTokenEngine,
        _: usize,
        _: usize,
        dir: TokenDir,
        name_z: [:0]const u8,
    ) ?SpawnedToken {
        self.spawn_calls += 1;
        for (&self.items) |*it| {
            if (!it.active) {
                self.next_ptr += 0x10;
                self.next_uid += 1;
                it.* = .{
                    .active = true,
                    .ptr = self.next_ptr,
                    .uid = self.next_uid,
                    .x = dir.coordX(),
                    .y = dir.coordY(),
                    .w = 1,
                    .h = 1,
                };
                @memcpy(it.name_buf[0..name_z.len], name_z);
                it.name_len = name_z.len;
                return .{ .p_item = it.ptr, .unit_id = it.uid };
            }
        }
        return null;
    }

    pub fn removeToken(self: *FakeTokenEngine, _: usize, _: usize, p_item: usize) void {
        self.remove_calls += 1;
        self.deleteItem(p_item);
    }

    pub fn sendWarningMessage(self: *FakeTokenEngine, _: usize, _: []const u8) void {
        self.warning_calls += 1;
    }
};

test "injectTokensWithEngine & removeTokensWithEngine handle legacy occupancy, idempotent reopen, and page swap" {
    var reg = TokenRegistry{};
    var eng = FakeTokenEngine{};
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};
    sess.in_use = true;
    sess.current_page = 1;

    // Legacy 2x4 armor at (3, 4) covers (4, 7); (5, 7) is free
    const legacy_armor = eng.addPlayerItem(3, 4, 2, 4);

    // 1. First stash open: skip (4,7), inject next at (5,7), warn ONCE
    const plan1 = injectTokensWithEngine(&reg, true, 0x100, 0x200, sess, 10, &eng);
    try std.testing.expect(!plan1.inject_prev);
    try std.testing.expect(plan1.inject_next);
    try std.testing.expect(plan1.should_warn_occupied);
    try std.testing.expect(sess.token_occupied_warned);
    try std.testing.expectEqual(@as(usize, 1), eng.spawn_calls);
    try std.testing.expectEqual(@as(usize, 1), eng.warning_calls);
    try std.testing.expect(eng.isUnitInStash(0x200, legacy_armor)); // legacy item untouched!

    // 2. Reopen stash without moving armor: idempotent, no duplicate spawn, no duplicate warning
    const plan2 = injectTokensWithEngine(&reg, true, 0x100, 0x200, sess, 10, &eng);
    try std.testing.expect(!plan2.should_warn_occupied);
    try std.testing.expectEqual(@as(usize, 1), eng.spawn_calls);
    try std.testing.expectEqual(@as(usize, 1), eng.warning_calls);

    // 3. Player moves legacy armor away and reopens stash -> auto-completes missing prev token!
    eng.deleteItem(legacy_armor);
    const plan3 = injectTokensWithEngine(&reg, true, 0x100, 0x200, sess, 10, &eng);
    try std.testing.expect(plan3.inject_prev);
    try std.testing.expectEqual(@as(usize, 2), eng.spawn_calls);

    const slot_before = reg.findSlotConst(@intFromPtr(sess)).?;
    try std.testing.expect(slot_before.hasPrev() and slot_before.hasNext());
    const old_prev_ptr = slot_before.prev_token_ptr;
    const old_next_ptr = slot_before.next_token_ptr;

    // 4. Page swap: removeTokens -> change page to 10/50 -> re-inject
    removeTokensWithEngine(&reg, 0x100, 0x200, sess, &eng);
    try std.testing.expectEqual(@as(usize, 2), eng.remove_calls);
    try std.testing.expect(!reg.isTokenItem(old_prev_ptr));
    try std.testing.expect(!reg.isTokenItem(old_next_ptr));
    try std.testing.expect(!eng.isUnitInStash(0x200, old_prev_ptr));
    try std.testing.expect(!eng.isUnitInStash(0x200, old_next_ptr));

    sess.current_page = 10;
    _ = injectTokensWithEngine(&reg, true, 0x100, 0x200, sess, 50, &eng);
    try std.testing.expectEqual(@as(usize, 4), eng.spawn_calls);

    // Verify new token names on Page 10/50
    const slot_after = reg.findSlotConst(@intFromPtr(sess)).?;
    var found_prev = false;
    var found_next = false;
    for (&eng.items) |*it| {
        if (!it.active) continue;
        if (it.ptr == slot_after.prev_token_ptr) {
            try std.testing.expectEqualStrings("<< Prev 10/50", it.name_buf[0..it.name_len]);
            found_prev = true;
        } else if (it.ptr == slot_after.next_token_ptr) {
            try std.testing.expectEqualStrings("Next 10/50 >>", it.name_buf[0..it.name_len]);
            found_next = true;
        }
    }
    try std.testing.expect(found_prev and found_next);

    // 5. Command-only mode (enable_tokens = false) removes active tokens and injects nothing
    _ = injectTokensWithEngine(&reg, false, 0x100, 0x200, sess, 50, &eng);
    try std.testing.expectEqual(@as(usize, 4), eng.remove_calls);
    try std.testing.expectEqual(@as(usize, 0), reg.activeSessionCount());

    // 6. Wrap-around target page helper
    try std.testing.expectEqual(@as(u8, 10), targetPageForDir(.prev, 1, 10));
    try std.testing.expectEqual(@as(u8, 1), targetPageForDir(.next, 10, 10));
}

test "live wrappers match swap_txn.ExtensionHooks signatures and x86 bindings compile" {
    const swap_txn = @import("swap_txn.zig");
    const hooks = swap_txn.ExtensionHooks{
        .is_token_item = &isTokenItem,
        .inject_tokens = &injectTokens,
        .remove_tokens = &removeTokens,
    };
    try std.testing.expect(!hooks.is_token_item(0));
    _ = &getServerUnit;
    _ = &getItemDimensions;
    _ = &createItemWithGenData;
    _ = &setItemPersonalizedName;
    _ = &setItemVarGfx;
    _ = &getItemIdFromCode;
}
