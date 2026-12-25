const std = @import("std");
const builtin = @import("builtin");
const d2 = @import("d2engine.zig");
const envelope = @import("envelope.zig");
const logger = @import("logger.zig");
const session = @import("session.zig");
const swap_txn = @import("swap_txn.zig");
const wire_client = @import("wire_client.zig");

// ============================================================================
// Verified 1.14d Game.exe (ImageBase 0x00400000) Wave 2 Safety Addresses & Offsets
// ============================================================================

/// 0x00566B30: Player Trade Snapshot Entry (custom register ABI: EDI=pGame, EBX=pPlayer, 0 stack args, returns AL bool).
/// Stolen 5-byte prologue: `55 8B EC 51 53` (`push ebp; mov ebp, esp; push ecx; push ebx`).
/// Resume target: `0x00566B35` (`E8 66 B6 0B 00` -> `call 0x006221A0` `UNITS_GetPlayerData`).
/// Returning `AL = 0` aborts opening the trade cleanly at callers `0x00568266` and `0x005682A5`.
pub const ADDR_TRADE_SNAPSHOT_ENTRY: u32 = 0x00566B30;
pub const ADDR_TRADE_SNAPSHOT_RESUME: u32 = 0x00566B35;
pub const TRADE_SNAPSHOT_ORIG_BYTES = [5]u8{ 0x55, 0x8B, 0xEC, 0x51, 0x53 };

/// `PlayerData + 0x5C`: `pTrade` (`TradeStrc*`, non-null while a player trade is active).
/// Verified at `0x00566B3A` (`cmp dword ptr [eax+0x5c], 0`) and `0x00566C01`.
pub const OFFSET_PLAYERDATA_TRADE: usize = 0x5C;

/// 0x0057FD83: Hardcore Death Immediate Save Call-Site (`E8 78 26 FB FF` -> `call 0x00532400` `SAVE_SavePlayer`).
/// Register context at call-site: `ECX = pGame`, `EDX = pPlayer`, stack `[pClient, 0]` (`ret 8`).
/// Immediately preceded by `0x0057FD46` setting dead bit `0x0008` in `D2ClientStrc + 0x0A`
/// and `0x0057FD5B` checking hardcore bit `0x0004` (`(wFlags & 0x000C) == 0x000C`).
pub const ADDR_HC_DEATH_SAVE_CALL: u32 = 0x0057FD83;
pub const HC_DEATH_SAVE_ORIG_BYTES = [5]u8{ 0xE8, 0x78, 0x26, 0xFB, 0xFF };

/// UniqueItemsTxt table globals & record layout (verified at `0x0055CCE3..0x0055CD1C`,
/// `0x00483470`, and `0x00634CC0..0x00634DA9`).
pub const ADDR_UNIQUE_ITEMS_TXT_PTR: u32 = 0x0096C854; // also [0x00744304] + 0xC24
pub const ADDR_UNIQUE_ITEMS_TXT_COUNT: u32 = 0x0096C858; // also [0x00744304] + 0xC28
pub const ADDR_GET_UNIQUE_ITEMS_TXT: u32 = 0x00483470; // __fastcall(ECX=dwFileIndex) -> ?*UniqueItemsTxt
pub const UNIQUE_ITEMS_TXT_STRIDE: usize = 0x14C;
pub const UNIQUE_ITEMS_TXT_FLAGS_OFFSET: usize = 0x2C; // byte bitfield tested against [0x006CE270]
pub const ADDR_UNIQUE_CARRY1_MASK_RDATA: u32 = 0x006CE270; // .rdata u32 = 0x00000004
pub const UNIQUE_CARRY1_BITMASK: u8 = 0x04;

/// ItemsTxt table globals & record layout (verified at `0x0055CD24` and `0x006335F0..0x00633636`).
pub const ADDR_ITEMS_TXT_COUNT: u32 = 0x0096CA58;
pub const ADDR_ITEMS_TXT_PTR: u32 = 0x0096CA5C;
pub const ADDR_GET_ITEMS_TXT: u32 = 0x006335F0; // __stdcall(dwTxtFileNo) -> ?*ItemsTxt
pub const ITEMS_TXT_STRIDE: usize = 0x1A8;
pub const ITEMS_TXT_CODE_OFFSET: usize = 0x80; // u32 4-char code (e.g. "box " = 0x20786F62)
pub const ITEMS_TXT_BQUEST_OFFSET: usize = 0x12A; // u8 bQuest (non-zero for quest items & cube)

pub const ITEM_QUALITY_UNIQUE: u32 = 7;
pub const ITEM_CODE_HORADRIC_CUBE: u32 = 0x20786F62; // little-endian "box "

pub const PLAYER_MODE_DEATH: u32 = 0x00;
pub const PLAYER_MODE_DEAD: u32 = 0x11;
pub const CLIENT_FLAG_HC_DEAD_MASK: u16 = 0x000C; // 0x0004 (HC) | 0x0008 (Dead)

// Canonical Audit Event Tags (Spec §6.2)
pub const EVENT_CAS_CONFLICT = "CAS_CONFLICT";
pub const EVENT_ENVELOPE_CORRUPT = "ENVELOPE_CORRUPT";
pub const EVENT_DESER_ROLLBACK = "DESER_ROLLBACK";
pub const EVENT_SIDECAR_ERR = "SIDECAR_ERR";
pub const EVENT_HC_ARCHIVED = "HC_ARCHIVED";
pub const EVENT_BLOCKED_UNIQUE_ITEM = "BLOCKED_UNIQUE_ITEM";
pub const EVENT_D2S_FLUSH_ERR = "D2S_FLUSH_ERR";
pub const EVENT_SERIALIZE_ERR = "SERIALIZE_ERR";
pub const EVENT_SWAP_BLOCKED = "SWAP_BLOCKED";

// ============================================================================
// 1. Anti-Dupe-First Asymmetric Commit Ordering (ADR-0005)
// ============================================================================

pub const ChangeKind = enum {
    /// Identical item_count, body_len, and FNV-1a body fingerprint.
    unchanged,
    /// Extended page grew (`after.item_count > before.item_count`): `.d2s` shrank, PG grows.
    net_deposit,
    /// Extended page shrank (`after.item_count < before.item_count`): PG shrinks, `.d2s` grows.
    net_withdraw,
    /// Same item count but different bytes/length (swap/reorder/stack/socket mutation).
    mixed_mutation,
};

pub const CommitPlan = enum {
    /// No mutation detected and `force_dirty == false`: skip redundant cross-media writes.
    skip,
    /// Net deposit into extended page: flush `.d2s` FIRST, then `COMMIT_SWAP` to Sidecar/PG.
    d2s_first,
    /// Net withdraw, mixed mutation, or forced-dirty fallback: commit Sidecar/PG FIRST, then `.d2s`.
    sidecar_first,
};

pub fn classifyPageChange(
    before: session.PageSnapshotMeta,
    after: session.PageSnapshotMeta,
) ChangeKind {
    if (after.item_count == before.item_count and
        after.body_len == before.body_len and
        after.fingerprint == before.fingerprint)
    {
        return .unchanged;
    }
    if (after.item_count > before.item_count) {
        return .net_deposit;
    }
    if (after.item_count < before.item_count) {
        return .net_withdraw;
    }
    return .mixed_mutation;
}

/// Full 4-path commit planner covering net deposit (`d2s_first`), net withdraw (`sidecar_first`),
/// mixed mutation (`sidecar_first`), and unchanged (`skip` when clean, `sidecar_first` when dirty).
pub fn decideCommitPlan(
    before: session.PageSnapshotMeta,
    after: session.PageSnapshotMeta,
    force_dirty: bool,
) CommitPlan {
    return switch (classifyPageChange(before, after)) {
        .unchanged => if (force_dirty) .sidecar_first else .skip,
        .net_deposit => .d2s_first,
        .net_withdraw => .sidecar_first,
        .mixed_mutation => .sidecar_first,
    };
}

/// Drop-in callback compatible with `swap_txn.ExtensionHooks.decide_commit_order`.
/// Enforces Anti-Dupe-First asymmetric ordering whenever a write is scheduled:
/// - Net deposit (`after.item_count > before.item_count`): `.d2s_first`
/// - Net withdraw, mixed mutation, or unchanged forced commit: `.sidecar_first`
pub fn decideCommitOrder(
    before: session.PageSnapshotMeta,
    after: session.PageSnapshotMeta,
) swap_txn.CommitOrder {
    return switch (classifyPageChange(before, after)) {
        .net_deposit => .d2s_first,
        .net_withdraw, .mixed_mutation, .unchanged => .sidecar_first,
    };
}

// ============================================================================
// 2. Special Unique (`carry1`) & Quest/Cube Extended-Page Filter (ADR-0005 / Spec §4.2)
// ============================================================================

pub const ItemBlockReason = enum {
    none,
    unique_carry1,
    quest_or_cube_item,
};

pub const ItemFilterDecision = struct {
    allowed: bool,
    reason: ItemBlockReason = .none,
    audit_event: ?[]const u8 = null,
    audit_detail: []const u8 = "-",
    user_msg: ?[]const u8 = null,
};

pub const ItemAttributes = struct {
    quality: u32 = 0,
    unique_carry1: bool = false,
    b_quest: u8 = 0,
    item_code: u32 = 0,
};

pub const MSG_BLOCKED_UNIQUE_CARRY1 =
    "[Stash] Unique carry-one charms (Anni/Torch/Gheed) cannot be stored on extended pages.";
pub const MSG_BLOCKED_QUEST_OR_CUBE =
    "[Stash] Horadric Cube and quest items cannot be stored on extended pages.";

/// Pure predicate decoding `UniqueItemsTxt + 0x2C` bit 2 (`0x04`, from `[0x006CE270]`).
pub fn isUniqueCarry1Flag(unique_flags_byte: u8) bool {
    return (unique_flags_byte & UNIQUE_CARRY1_BITMASK) != 0;
}

/// Pure predicate checking `ItemsTxt + 0x12A (bQuest)` with defense-in-depth for `"box "`.
pub fn isQuestOrCubeRecord(item_b_quest: u8, item_code: u32) bool {
    return item_b_quest != 0 or item_code == ITEM_CODE_HORADRIC_CUBE;
}

/// Pure host-testable extended-page item admission filter:
/// - Base page (`current_page <= 1`): ALWAYS allowed.
/// - Extended page (`current_page >= 2`):
///   - Rejects `carry1` unique charms (`item_quality == 7 and unique_carry1`)
///   - Rejects Horadric Cube & quest items (`item_b_quest != 0`)
///   with red player notice and `BLOCKED_UNIQUE_ITEM` audit tag.
pub fn checkExtendedPageItemAllowed(
    current_page: u8,
    item_quality: u32,
    unique_carry1: bool,
    item_b_quest: u8,
) ItemFilterDecision {
    if (current_page <= 1) {
        return .{ .allowed = true };
    }

    if (item_quality == ITEM_QUALITY_UNIQUE and unique_carry1) {
        return .{
            .allowed = false,
            .reason = .unique_carry1,
            .audit_event = EVENT_BLOCKED_UNIQUE_ITEM,
            .audit_detail = "unique_carry1",
            .user_msg = MSG_BLOCKED_UNIQUE_CARRY1,
        };
    }

    if (item_b_quest != 0) {
        return .{
            .allowed = false,
            .reason = .quest_or_cube_item,
            .audit_event = EVENT_BLOCKED_UNIQUE_ITEM,
            .audit_detail = "quest_or_cube_item",
            .user_msg = MSG_BLOCKED_QUEST_OR_CUBE,
        };
    }

    return .{ .allowed = true };
}

/// Pure wrapper over `ItemAttributes` (including defense-in-depth `"box "` code check).
pub fn checkExtendedPageItemAttrs(current_page: u8, attrs: ItemAttributes) ItemFilterDecision {
    const effective_quest: u8 = if (isQuestOrCubeRecord(attrs.b_quest, attrs.item_code)) 1 else 0;
    return checkExtendedPageItemAllowed(
        current_page,
        attrs.quality,
        attrs.unique_carry1,
        effective_quest,
    );
}

/// Live 1.14d memory reader: inspects `UnitAny -> ItemData -> dwQuality / dwFileIndex`,
/// `UniqueItemsTxt` (`0x0096C854`/`0x0096C858`, stride `0x14C`, `+0x2C & 0x04`),
/// and `ItemsTxt` (`0x0096CA5C`/`0x0096CA58`, stride `0x1A8`, `+0x12A bQuest`, `+0x80 dwCode`).
pub fn inspectLiveItemAttributes(p_item: usize) ?ItemAttributes {
    if (comptime builtin.cpu.arch != .x86) return null;
    if (p_item <= d2.MIN_VALID_PTR) return null;

    const unit: *const d2.UnitAny = @ptrFromInt(p_item);
    if (unit.dwType != d2.UNIT_TYPE_ITEM) return null;

    const raw_data = unit.pUnitData orelse return null;
    if (@intFromPtr(raw_data) <= d2.MIN_VALID_PTR) return null;
    const idata: *const d2.ItemData = @ptrCast(@alignCast(raw_data));

    var attrs = ItemAttributes{
        .quality = idata.dwQuality,
    };

    // 1. Check UniqueItemsTxt carry1 flag when item is Unique (dwQuality == 7)
    if (idata.dwQuality == ITEM_QUALITY_UNIQUE) {
        const file_idx: i32 = @bitCast(idata.dwFileIndex);
        if (file_idx >= 0) {
            const u_count_ptr: *align(1) const u32 = @ptrFromInt(ADDR_UNIQUE_ITEMS_TXT_COUNT);
            const u_base_ptr: *align(1) const u32 = @ptrFromInt(ADDR_UNIQUE_ITEMS_TXT_PTR);
            const u_count = u_count_ptr.*;
            const u_base: usize = @intCast(u_base_ptr.*);
            const idx_u32: u32 = @intCast(file_idx);

            if (u_base > d2.MIN_VALID_PTR and idx_u32 < u_count) {
                const entry_addr = u_base + @as(usize, idx_u32) * UNIQUE_ITEMS_TXT_STRIDE;
                const flags_ptr: *align(1) const u8 = @ptrFromInt(entry_addr + UNIQUE_ITEMS_TXT_FLAGS_OFFSET);
                attrs.unique_carry1 = isUniqueCarry1Flag(flags_ptr.*);
            }
        }
    }

    // 2. Check ItemsTxt bQuest (+0x12A) and 4-byte item code (+0x80)
    const txt_id = unit.dwTxtFileNo;
    const i_count_ptr: *align(1) const u32 = @ptrFromInt(ADDR_ITEMS_TXT_COUNT);
    const i_base_ptr: *align(1) const u32 = @ptrFromInt(ADDR_ITEMS_TXT_PTR);
    const i_count = i_count_ptr.*;
    const i_base: usize = @intCast(i_base_ptr.*);

    if (i_base > d2.MIN_VALID_PTR and txt_id < i_count) {
        const entry_addr = i_base + @as(usize, txt_id) * ITEMS_TXT_STRIDE;
        const b_quest_ptr: *align(1) const u8 = @ptrFromInt(entry_addr + ITEMS_TXT_BQUEST_OFFSET);
        const code_ptr: *align(1) const u32 = @ptrFromInt(entry_addr + ITEMS_TXT_CODE_OFFSET);
        attrs.b_quest = b_quest_ptr.*;
        attrs.item_code = code_ptr.*;
    }

    return attrs;
}

/// Live 1.14d check combining `inspectLiveItemAttributes` and `checkExtendedPageItemAttrs`.
pub fn checkLiveItemAllowedOnPage(current_page: u8, p_item: usize) ItemFilterDecision {
    if (current_page <= 1) return .{ .allowed = true };
    const attrs = inspectLiveItemAttributes(p_item) orelse return .{ .allowed = true };
    return checkExtendedPageItemAttrs(current_page, attrs);
}

/// Live 1.14d enforcement helper deduplicating packet `0x18`/`0x1F` `carry1` & quest/cube checks.
pub fn enforceLiveExtendedPageItemFilter(
    sess: *const session.PlayerSession,
    p_item: usize,
    sink: anytype,
) bool {
    if (sess.current_page <= 1) return true;
    const attrs = inspectLiveItemAttributes(p_item) orelse return true;
    return enforceExtendedPageItemFilter(sess, attrs, sink);
}

/// Pure Hardcore write-block predicate used before flushing dirty extended pages.
/// Softcore characters (`!is_hardcore_scope` and `(client_flags & 0x0004) == 0`) are NEVER
/// blocked from flushing dirty extended-page edits when they die (`dwMode == 0x11`) and Save & Exit.
pub fn isHardcoreWriteBlocked(is_hardcore_scope: bool, client_flags: u16, dw_mode: u32) bool {
    const is_hc = is_hardcore_scope or ((client_flags & 0x0004) != 0);
    if (!is_hc) return false;
    return session.isHardcoreDead(client_flags, dw_mode);
}

/// Live 1.14d dual-condition Hardcore death check scoped strictly to Hardcore characters.
/// Safe on non-x86 host tests (returns `false` when `p_player <= MIN_VALID_PTR` or non-x86).
pub fn isLiveHardcoreDead(p_player: usize, is_hardcore_scope: bool) bool {
    if (comptime builtin.cpu.arch != .x86) return false;
    if (p_player <= d2.MIN_VALID_PTR) return false;

    const unit: *const d2.UnitAny = @ptrFromInt(p_player);
    const client = d2.getClientFromPlayer(p_player);
    const client_flags = if (client > d2.MIN_VALID_PTR) d2.readClientFlags(client) else 0;
    return isHardcoreWriteBlocked(is_hardcore_scope, client_flags, unit.dwMode);
}

/// Enforcement helper with generic audit/message sink (returns `true` if allowed, `false` if blocked).
pub fn enforceExtendedPageItemFilter(
    sess: *const session.PlayerSession,
    attrs: ItemAttributes,
    sink: anytype,
) bool {
    const decision = checkExtendedPageItemAttrs(sess.current_page, attrs);
    if (decision.allowed) return true;

    if (decision.audit_event) |ev| {
        sink.logAudit(
            .warn,
            ev,
            sess,
            sess.current_page,
            sess.current_page,
            decision.audit_detail,
        );
    }
    if (decision.user_msg) |msg| {
        sink.sendRedMessage(sess.p_player, msg);
    }
    return false;
}

// ============================================================================
// 3. Pre-Swap Safety Guard & Fault Classifier (Spec §3.1, §4.2, §6.2)
// ============================================================================

pub const SwapBlockReason = enum {
    hc_archived,
    hc_dead_flag,
    player_dead_mode,
    trade_in_progress,
};

pub const SwapGuardContext = struct {
    hc_archived: bool = false,
    client_flags: u16 = 0,
    player_mode: u32 = 1,
    is_trading: bool = false,
};

pub const MSG_GUARD_HC_ARCHIVED = "[Stash] Hardcore stash has been archived.";
pub const MSG_GUARD_HC_DEAD = "[Stash] Hardcore character is dead; extended stash locked.";
pub const MSG_GUARD_PLAYER_DEAD = "[Stash] Cannot switch stash pages while dead.";
pub const MSG_GUARD_TRADING = "[Stash] Cannot switch stash pages while trading.";

pub fn swapBlockMessage(reason: SwapBlockReason) []const u8 {
    return switch (reason) {
        .hc_archived => MSG_GUARD_HC_ARCHIVED,
        .hc_dead_flag => MSG_GUARD_HC_DEAD,
        .player_dead_mode => MSG_GUARD_PLAYER_DEAD,
        .trade_in_progress => MSG_GUARD_TRADING,
    };
}

/// Pure host-testable pre-swap safety guard covering:
/// 1. `sess.hc_archived`
/// 2. Hardcore dead flag `(tSaveFlags & 0x0C) == 0x0C`
/// 3. Player death/dead mode `dwMode in {0x00, 0x11}`
/// 4. Active trade snapshot (`PlayerData + 0x5C != 0`)
pub fn evaluateSwapGuard(ctx: SwapGuardContext) ?SwapBlockReason {
    if (ctx.hc_archived) return .hc_archived;
    if ((ctx.client_flags & CLIENT_FLAG_HC_DEAD_MASK) == CLIENT_FLAG_HC_DEAD_MASK) return .hc_dead_flag;
    if (ctx.player_mode == PLAYER_MODE_DEATH or ctx.player_mode == PLAYER_MODE_DEAD) return .player_dead_mode;
    if (ctx.is_trading) return .trade_in_progress;
    return null;
}

/// Live 1.14d check for active player trade (`PlayerData + 0x5C != 0`).
pub fn isPlayerTrading(p_player: usize) bool {
    if (comptime builtin.cpu.arch != .x86) return false;
    if (p_player <= d2.MIN_VALID_PTR) return false;

    const unit: *const d2.UnitAny = @ptrFromInt(p_player);
    const raw_data = unit.pUnitData orelse return false;
    const data_addr = @intFromPtr(raw_data);
    if (data_addr <= d2.MIN_VALID_PTR) return false;

    const p_trade_ptr: *align(1) const u32 = @ptrFromInt(data_addr + OFFSET_PLAYERDATA_TRADE);
    return p_trade_ptr.* != 0;
}

/// Drop-in callback compatible with `swap_txn.ExtensionHooks.can_swap_page`.
/// Safely skips live engine pointer reads when `p_player <= MIN_VALID_PTR` (e.g. host tests).
pub fn canSwapPageGuard(
    _: usize,
    p_player: usize,
    sess: *const session.PlayerSession,
    _: u8,
) ?[]const u8 {
    var ctx = SwapGuardContext{
        .hc_archived = sess.hc_archived,
    };

    if (comptime builtin.cpu.arch == .x86) {
        if (p_player > d2.MIN_VALID_PTR) {
            const unit: *const d2.UnitAny = @ptrFromInt(p_player);
            ctx.player_mode = unit.dwMode;

            const client = if (sess.p_client > d2.MIN_VALID_PTR)
                sess.p_client
            else
                d2.getClientFromPlayer(p_player);
            if (client > d2.MIN_VALID_PTR) {
                ctx.client_flags = d2.readClientFlags(client);
            }
            ctx.is_trading = isPlayerTrading(p_player);
        }
    }

    if (evaluateSwapGuard(ctx)) |reason| {
        return swapBlockMessage(reason);
    }
    return null;
}

/// Structured fault classification mapping `swap_txn.TxnResult` to Spec §6.2 audit tags
/// and user-friendly red messages for both normal swaps and Fail-Closed pre-trade switchbacks.
pub const FaultInfo = struct {
    event: []const u8,
    level: logger.Level,
    detail: []const u8,
    user_msg: []const u8,
    trade_detail: []const u8,
    trade_user_msg: []const u8,
    fail_closed: bool = true,
};

pub fn classifyTxnFault(res: swap_txn.TxnResult) ?FaultInfo {
    return switch (res) {
        .ok, .noop_same_page => null,
        .cas_conflict => .{
            .event = EVENT_CAS_CONFLICT,
            .level = .warn,
            .detail = "owner_version_conflict",
            .user_msg = "[Stash] Version conflict detected. Rejoin game to sync.",
            .trade_detail = "pre_trade_cas_conflict",
            .trade_user_msg = "[Stash] Trade blocked: stash version conflict. Rejoin game to sync.",
        },
        .envelope_corrupt => .{
            .event = EVENT_ENVELOPE_CORRUPT,
            .level = .err,
            .detail = "d2vs_validation_failed",
            .user_msg = "[Stash] Target page data failed integrity check.",
            .trade_detail = "pre_trade_envelope_corrupt",
            .trade_user_msg = "[Stash] Trade blocked: stash integrity check failed.",
        },
        .deser_rolled_back => .{
            .event = EVENT_DESER_ROLLBACK,
            .level = .err,
            .detail = "phase2_rolled_back",
            .user_msg = "[Stash] Failed to load target page; restored previous page.",
            .trade_detail = "pre_trade_deser_rolled_back",
            .trade_user_msg = "[Stash] Trade blocked: failed to restore Page 1; previous page preserved.",
        },
        .deser_rollback_failed => .{
            .event = EVENT_DESER_ROLLBACK,
            .level = .err,
            .detail = "phase2_rollback_failed",
            .user_msg = "[Stash] Critical load rollback error. Please rejoin game.",
            .trade_detail = "pre_trade_deser_rollback_failed",
            .trade_user_msg = "[Stash] Trade blocked: critical stash restore error. Please rejoin.",
        },
        .sidecar_err => .{
            .event = EVENT_SIDECAR_ERR,
            .level = .err,
            .detail = "sidecar_rpc_failed",
            .user_msg = "[Stash] Storage service unreachable. Swap aborted.",
            .trade_detail = "pre_trade_sidecar_err",
            .trade_user_msg = "[Stash] Trade blocked: storage service unreachable while saving extended page.",
        },
        .d2s_flush_failed => .{
            .event = EVENT_D2S_FLUSH_ERR,
            .level = .err,
            .detail = "save_player_failed",
            .user_msg = "[Stash] Character save failed. Swap aborted.",
            .trade_detail = "pre_trade_d2s_flush_failed",
            .trade_user_msg = "[Stash] Trade blocked: character save failed while switching to Page 1.",
        },
        .serialize_failed => .{
            .event = EVENT_SERIALIZE_ERR,
            .level = .err,
            .detail = "live_stash_serialize_failed",
            .user_msg = "[Stash] Failed to snapshot current stash page. Swap aborted.",
            .trade_detail = "pre_trade_serialize_failed",
            .trade_user_msg = "[Stash] Trade blocked: failed to snapshot extended page.",
        },
        .blocked_by_guard => .{
            .event = EVENT_SWAP_BLOCKED,
            .level = .warn,
            .detail = "pre_swap_guard_blocked",
            .user_msg = "[Stash] Stash page switch is currently blocked.",
            .trade_detail = "pre_trade_guard_blocked",
            .trade_user_msg = "[Stash] Trade blocked: extended stash page cannot be safely switched right now.",
        },
        .invalid_target_page => .{
            .event = EVENT_SWAP_BLOCKED,
            .level = .warn,
            .detail = "invalid_target_page",
            .user_msg = "[Stash] Invalid target stash page.",
            .trade_detail = "pre_trade_invalid_page",
            .trade_user_msg = "[Stash] Trade blocked: invalid stash page state.",
        },
    };
}

/// Convenience installer for Wave 3 integration into `main.g_ext_hooks`.
pub fn attachSafetyHooks(hooks: *swap_txn.ExtensionHooks) void {
    hooks.decide_commit_order = decideCommitOrder;
    hooks.can_swap_page = canSwapPageGuard;
}

// ============================================================================
// 4. Pre-Trade Silent Switchback Coordinator (Hook @ 0x00566B30)
// ============================================================================

pub const PreTradeOutcome = enum {
    /// Non-LoD game or no tracked session: bypass cleanly and allow trade.
    allow_bypass,
    /// Player is already on Base Page (Page 1): allow trade immediately.
    allow_already_base,
    /// Player was on an Extended Page (>= 2), persisted & silently switched back to Page 1: allow trade.
    allow_switched_to_base,
    /// Hardcore session already archived while still marked on extended page: Fail-Closed block.
    block_hc_archived,
    /// Persist or switchback failed (Sidecar/CAS/d2s/deser): Fail-Closed block trade!
    block_swap_failed,

    pub fn allowsTrade(self: PreTradeOutcome) bool {
        return switch (self) {
            .allow_bypass, .allow_already_base, .allow_switched_to_base => true,
            .block_hc_archived, .block_swap_failed => false,
        };
    }
};

pub const PreTradeReport = struct {
    outcome: PreTradeOutcome,
    txn_result: ?swap_txn.TxnResult = null,
    fault: ?FaultInfo = null,
};

/// Coordinates silent switchback to Page 1 before `0x00566B30` freezes a trade snapshot.
/// Strictly Fail-Closed: an unsaved extended page is NEVER permitted to enter trade!
pub fn handlePreTradeSwitchback(
    is_lod: bool,
    maybe_sess: ?*session.PlayerSession,
    max_pages: u8,
    scratch: *swap_txn.TxnScratch,
    hooks: *const swap_txn.ExtensionHooks,
    engine: anytype,
    store: anytype,
    sink: anytype,
) PreTradeReport {
    if (!is_lod) return .{ .outcome = .allow_bypass };
    const sess = maybe_sess orelse return .{ .outcome = .allow_bypass };
    if (!sess.isOnExtendedPage()) return .{ .outcome = .allow_already_base };

    const from_page = sess.current_page;

    if (sess.hc_archived) {
        sink.logAudit(
            .warn,
            EVENT_SWAP_BLOCKED,
            sess,
            from_page,
            1,
            "pre_trade_hc_archived",
        );
        sink.sendRedMessage(sess.p_player, MSG_GUARD_HC_ARCHIVED);
        return .{ .outcome = .block_hc_archived };
    }

    const res = swap_txn.silentReturnToBasePage(
        sess,
        max_pages,
        scratch,
        hooks,
        engine,
        store,
    );

    switch (res) {
        .ok, .noop_same_page => return .{
            .outcome = .allow_switched_to_base,
            .txn_result = res,
        },
        else => {
            const fault = classifyTxnFault(res) orelse unreachable;
            sink.logAudit(
                fault.level,
                fault.event,
                sess,
                from_page,
                1,
                fault.trade_detail,
            );
            sink.sendRedMessage(sess.p_player, fault.trade_user_msg);
            return .{
                .outcome = .block_swap_failed,
                .txn_result = res,
                .fault = fault,
            };
        },
    }
}

// ============================================================================
// 5. Hardcore Death Real-Time Archive Coordinator (Hook @ 0x0057FD83)
// ============================================================================

pub const ArchiveStoreError = error{
    SidecarUnavailable,
};

pub const HcArchiveOutcome = enum {
    skipped_not_applicable,
    skipped_softcore,
    already_archived,
    archived,
    locked_sidecar_failed,
};

pub const HcArchiveReport = struct {
    outcome: HcArchiveOutcome,
    archive_id_buf: [64]u8 = [_]u8{0} ** 64,
    archive_id_len: usize = 0,

    pub fn archiveId(self: *const HcArchiveReport) []const u8 {
        return self.archive_id_buf[0..self.archive_id_len];
    }
};

/// Production adapter bridging `wire_client.WireClient.archiveHc` into `handleHardcoreDeath`.
pub const LiveArchiveStore = struct {
    client: *wire_client.WireClient,

    pub fn archiveHc(
        self: LiveArchiveStore,
        account: []const u8,
        char_name: []const u8,
        mode_scope: []const u8,
    ) ArchiveStoreError!wire_client.ArchiveResult {
        return self.client.archiveHc(account, char_name, mode_scope) catch {
            return ArchiveStoreError.SidecarUnavailable;
        };
    }
};

/// Real-time Hardcore death archive coordinator:
/// - Bypassed for Classic (`!is_lod`), missing session, or Softcore scopes.
/// - Idempotent when `sess.hc_archived` is already `true`.
/// - Atomically archives active pages to `hc_archive` via Sidecar, locks `sess.hc_archived = true`,
///   and logs `HC_ARCHIVED` (with `archive_id`).
/// - On transient Sidecar failure, STILL immediately locks `sess.hc_archived = true` and emits
///   an `ERR` alert log so the dead HC character can never touch extended pages.
pub fn handleHardcoreDeath(
    is_lod: bool,
    maybe_sess: ?*session.PlayerSession,
    archive_store: anytype,
    sink: anytype,
) HcArchiveReport {
    if (!is_lod) return .{ .outcome = .skipped_not_applicable };
    const sess = maybe_sess orelse return .{ .outcome = .skipped_not_applicable };
    if (!sess.mode_scope.isHardcore()) return .{ .outcome = .skipped_softcore };
    if (sess.hc_archived) return .{ .outcome = .already_archived };

    const from_page = sess.current_page;

    const arch_res = archive_store.archiveHc(
        sess.account(),
        sess.charName(),
        sess.modeScopeStr(),
    ) catch {
        // Fail-Closed: lock session immediately even if Sidecar RPC transiently failed
        sess.hc_archived = true;
        sess.dirty = false;
        sink.logAudit(
            .err,
            EVENT_SIDECAR_ERR,
            sess,
            from_page,
            0,
            "hc_archive_failed_session_locked",
        );
        return .{ .outcome = .locked_sidecar_failed };
    };

    sess.hc_archived = true;
    sess.dirty = false;

    var report = HcArchiveReport{ .outcome = .archived };
    const id_slice = arch_res.slice();
    const copy_len = @min(id_slice.len, report.archive_id_buf.len);
    @memcpy(report.archive_id_buf[0..copy_len], id_slice[0..copy_len]);
    report.archive_id_len = copy_len;

    var detail_buf: [96]u8 = undefined;
    const detail = std.fmt.bufPrint(&detail_buf, "archive_id={s}", .{
        if (copy_len > 0) report.archiveId() else "unknown",
    }) catch "archive_id=truncated";

    sink.logAudit(.info, EVENT_HC_ARCHIVED, sess, from_page, 0, detail);
    return report;
}

// ============================================================================
// Comprehensive Host Unit Tests
// ============================================================================

const TestAuditEntry = struct {
    level: logger.Level = .info,
    event_buf: [32]u8 = [_]u8{0} ** 32,
    event_len: usize = 0,
    from_page: u8 = 0,
    to_page: u8 = 0,
    detail_buf: [96]u8 = [_]u8{0} ** 96,
    detail_len: usize = 0,

    fn event(self: *const TestAuditEntry) []const u8 {
        return self.event_buf[0..self.event_len];
    }

    fn detail(self: *const TestAuditEntry) []const u8 {
        return self.detail_buf[0..self.detail_len];
    }
};

const FakeSink = struct {
    audits: [16]TestAuditEntry = [_]TestAuditEntry{.{}} ** 16,
    audit_count: usize = 0,
    red_msg_count: usize = 0,
    last_red_msg_buf: [160]u8 = [_]u8{0} ** 160,
    last_red_msg_len: usize = 0,

    pub fn logAudit(
        self: *FakeSink,
        level: logger.Level,
        ev: []const u8,
        _: *const session.PlayerSession,
        from_page: u8,
        to_page: u8,
        detail_str: []const u8,
    ) void {
        if (self.audit_count >= self.audits.len) return;
        var entry = &self.audits[self.audit_count];
        entry.level = level;
        entry.from_page = from_page;
        entry.to_page = to_page;

        const elen = @min(ev.len, entry.event_buf.len);
        @memcpy(entry.event_buf[0..elen], ev[0..elen]);
        entry.event_len = elen;

        const dlen = @min(detail_str.len, entry.detail_buf.len);
        @memcpy(entry.detail_buf[0..dlen], detail_str[0..dlen]);
        entry.detail_len = dlen;

        self.audit_count += 1;
    }

    pub fn sendRedMessage(self: *FakeSink, _: usize, msg: []const u8) void {
        self.red_msg_count += 1;
        const n = @min(msg.len, self.last_red_msg_buf.len);
        @memcpy(self.last_red_msg_buf[0..n], msg[0..n]);
        self.last_red_msg_len = n;
    }

    fn lastRedMsg(self: *const FakeSink) []const u8 {
        return self.last_red_msg_buf[0..self.last_red_msg_len];
    }
};

const FakeArchiveStore = struct {
    calls: usize = 0,
    fail: bool = false,
    next_id: []const u8 = "550e8400-e29b-41d4-a716-446655440000",

    pub fn archiveHc(
        self: *FakeArchiveStore,
        _: []const u8,
        _: []const u8,
        _: []const u8,
    ) ArchiveStoreError!wire_client.ArchiveResult {
        self.calls += 1;
        if (self.fail) return ArchiveStoreError.SidecarUnavailable;
        var res = wire_client.ArchiveResult{};
        @memcpy(res.archive_id_buf[0..self.next_id.len], self.next_id);
        res.archive_id_len = self.next_id.len;
        return res;
    }
};

const HarnessOp = enum { flush_d2s, sidecar_get, sidecar_commit, unload, load };

const E2EHarness = struct {
    ops: [32]HarnessOp = undefined,
    op_len: usize = 0,
    live_items: [48][16]u8 = undefined,
    live_count: u16 = 0,
    fail_d2s: bool = false,
    fail_sidecar: bool = false,
    fail_cas: bool = false,
    corrupt_target: bool = false,
    fail_load_once: bool = false,
    server_ver: u64 = 1,
    pages: [51][256]u8 = undefined,
    page_lens: [51]usize = [_]usize{0} ** 51,

    fn record(self: *E2EHarness, op: HarnessOp) void {
        if (self.op_len < self.ops.len) {
            self.ops[self.op_len] = op;
            self.op_len += 1;
        }
    }

    fn setLiveItems(self: *E2EHarness, count: u16, tag: u8) void {
        self.live_count = count;
        for (0..count) |i| {
            @memset(&self.live_items[i], tag);
            self.live_items[i][0] = 'J';
            self.live_items[i][1] = 'M';
            self.live_items[i][2] = @intCast(i + 1);
        }
    }

    fn seedServerPage(self: *E2EHarness, page_no: u8, count: u16, tag: u8) void {
        var b = envelope.EnvelopeBuilder.init(&self.pages[page_no]) catch unreachable;
        var item: [16]u8 = [_]u8{tag} ** 16;
        item[0] = 'J';
        item[1] = 'M';
        for (0..count) |i| {
            item[2] = @intCast(i + 1);
            b.addItemGroup(&item) catch unreachable;
        }
        self.page_lens[page_no] = b.finish().len;
    }

    pub fn serializeLiveStash(
        self: *E2EHarness,
        _: usize,
        _: usize,
        _: *const fn (usize) bool,
        out_buf: []u8,
    ) ?[]const u8 {
        var b = envelope.EnvelopeBuilder.init(out_buf) catch return null;
        for (0..self.live_count) |i| {
            b.addItemGroup(&self.live_items[i]) catch return null;
        }
        return b.finish();
    }

    pub fn flushD2s(self: *E2EHarness, _: usize, _: usize) bool {
        self.record(.flush_d2s);
        return !self.fail_d2s;
    }

    pub fn unloadLiveStash(self: *E2EHarness, _: usize, _: usize, _: *const fn (usize) bool) void {
        self.record(.unload);
        self.live_count = 0;
    }

    pub fn loadStashFromBody(self: *E2EHarness, _: usize, _: usize, body: []const u8, _: u16) bool {
        self.record(.load);
        if (self.fail_load_once) {
            self.fail_load_once = false;
            return false;
        }
        var it = envelope.GroupIterator{ .body = body };
        var idx: u16 = 0;
        while (it.next()) |grp| {
            if (grp.len != 16 or idx >= 48) return false;
            @memcpy(&self.live_items[idx], grp);
            idx += 1;
        }
        self.live_count = idx;
        return true;
    }

    pub fn getPage(
        self: *E2EHarness,
        _: []const u8,
        _: []const u8,
        _: []const u8,
        page_no: u8,
        out_buf: []u8,
    ) swap_txn.StoreError!swap_txn.StorePageReply {
        self.record(.sidecar_get);
        if (self.fail_sidecar) return swap_txn.StoreError.SidecarUnavailable;
        const n = self.page_lens[page_no];
        @memcpy(out_buf[0..n], self.pages[page_no][0..n]);
        if (self.corrupt_target and n > 24) out_buf[25] ^= 0xFF;
        return .{ .owner_version = self.server_ver, .payload = out_buf[0..n] };
    }

    pub fn commitSwap(
        self: *E2EHarness,
        _: []const u8,
        _: []const u8,
        _: []const u8,
        expected_ver: u64,
        write_page_no: u8,
        write_payload: []const u8,
        target_page_no: u8,
        out_buf: []u8,
    ) swap_txn.StoreError!swap_txn.StorePageReply {
        self.record(.sidecar_commit);
        if (self.fail_sidecar) return swap_txn.StoreError.SidecarUnavailable;
        if (self.fail_cas or expected_ver != self.server_ver) return swap_txn.StoreError.VersionConflict;

        if (write_page_no >= 2) {
            @memcpy(self.pages[write_page_no][0..write_payload.len], write_payload);
            self.page_lens[write_page_no] = write_payload.len;
        }
        self.server_ver += 1;

        var target_len: usize = 0;
        if (target_page_no >= 2) {
            target_len = self.page_lens[target_page_no];
            @memcpy(out_buf[0..target_len], self.pages[target_page_no][0..target_len]);
            if (self.corrupt_target and target_len > 24) out_buf[25] ^= 0xFF;
        }
        return .{ .owner_version = self.server_ver, .payload = out_buf[0..target_len] };
    }
};

fn makeTestSession(alloc: std.mem.Allocator, scope: session.ModeScope, page: u8) !*session.PlayerSession {
    const sess = try alloc.create(session.PlayerSession);
    sess.* = .{};
    sess.in_use = true;
    sess.mode_scope = scope;
    sess.current_page = page;
    sess.owner_version = 1;
    @memcpy(sess.account_buf[0..5], "acct1");
    sess.account_len = 5;
    @memcpy(sess.char_name_buf[0..4], "sorc");
    sess.char_name_len = 4;
    return sess;
}

test "1. decideCommitOrder and decideCommitPlan cover all 4 Anti-Dupe-First scenarios" {
    const base = session.PageSnapshotMeta{ .item_count = 3, .body_len = 60, .fingerprint = 0x1111 };

    // Scenario A: Net deposit into extended page -> d2s_first
    const deposit = session.PageSnapshotMeta{ .item_count = 4, .body_len = 80, .fingerprint = 0x2222 };
    try std.testing.expectEqual(ChangeKind.net_deposit, classifyPageChange(base, deposit));
    try std.testing.expectEqual(CommitPlan.d2s_first, decideCommitPlan(base, deposit, false));
    try std.testing.expectEqual(swap_txn.CommitOrder.d2s_first, decideCommitOrder(base, deposit));

    // Scenario B: Net withdraw from extended page -> sidecar_first
    const withdraw = session.PageSnapshotMeta{ .item_count = 2, .body_len = 40, .fingerprint = 0x3333 };
    try std.testing.expectEqual(ChangeKind.net_withdraw, classifyPageChange(base, withdraw));
    try std.testing.expectEqual(CommitPlan.sidecar_first, decideCommitPlan(base, withdraw, false));
    try std.testing.expectEqual(swap_txn.CommitOrder.sidecar_first, decideCommitOrder(base, withdraw));

    // Scenario C: Mixed mutation (same item count, changed fingerprint or body length) -> sidecar_first
    const mixed_fp = session.PageSnapshotMeta{ .item_count = 3, .body_len = 60, .fingerprint = 0x9999 };
    const mixed_len = session.PageSnapshotMeta{ .item_count = 3, .body_len = 72, .fingerprint = 0x1111 };
    try std.testing.expectEqual(ChangeKind.mixed_mutation, classifyPageChange(base, mixed_fp));
    try std.testing.expectEqual(ChangeKind.mixed_mutation, classifyPageChange(base, mixed_len));
    try std.testing.expectEqual(CommitPlan.sidecar_first, decideCommitPlan(base, mixed_fp, false));
    try std.testing.expectEqual(swap_txn.CommitOrder.sidecar_first, decideCommitOrder(base, mixed_fp));
    try std.testing.expectEqual(swap_txn.CommitOrder.sidecar_first, decideCommitOrder(base, mixed_len));

    // Scenario D: Unchanged -> skip when clean, sidecar_first when dirty / forced
    try std.testing.expectEqual(ChangeKind.unchanged, classifyPageChange(base, base));
    try std.testing.expectEqual(CommitPlan.skip, decideCommitPlan(base, base, false));
    try std.testing.expectEqual(CommitPlan.sidecar_first, decideCommitPlan(base, base, true));
    try std.testing.expectEqual(swap_txn.CommitOrder.sidecar_first, decideCommitOrder(base, base));

    // Signature compatibility check with swap_txn.ExtensionHooks
    var hooks = swap_txn.ExtensionHooks{};
    attachSafetyHooks(&hooks);
    try std.testing.expectEqual(swap_txn.CommitOrder.d2s_first, hooks.decide_commit_order(base, deposit));
}

test "2. checkExtendedPageItemAllowed enforces Base vs Extended boundaries for carry1, cube, and quest items" {
    // Bitmask verification matching [0x006CE270] == 0x04
    try std.testing.expect(!isUniqueCarry1Flag(0x00));
    try std.testing.expect(!isUniqueCarry1Flag(0x03));
    try std.testing.expect(isUniqueCarry1Flag(0x04));
    try std.testing.expect(isUniqueCarry1Flag(0x07));

    // Base page (Page 1) ALWAYS allows Anni/Torch/Gheed, Horadric Cube, and quest items
    try std.testing.expect(checkExtendedPageItemAllowed(1, ITEM_QUALITY_UNIQUE, true, 0).allowed);
    try std.testing.expect(checkExtendedPageItemAllowed(1, 2, false, 1).allowed);
    try std.testing.expect(checkExtendedPageItemAllowed(1, ITEM_QUALITY_UNIQUE, true, 1).allowed);
    try std.testing.expect(checkExtendedPageItemAllowed(0, ITEM_QUALITY_UNIQUE, true, 1).allowed);

    // Extended pages (Page 2..50): regular items & non-carry1 uniques (e.g. Shako/SoJ) are allowed
    try std.testing.expect(checkExtendedPageItemAllowed(2, 2, false, 0).allowed);
    try std.testing.expect(checkExtendedPageItemAllowed(2, ITEM_QUALITY_UNIQUE, false, 0).allowed);
    try std.testing.expect(checkExtendedPageItemAllowed(2, 4, true, 0).allowed); // non-unique ignores carry1

    // Extended pages: carry1 unique (dwQuality == 7 && carry1) -> BLOCKED_UNIQUE_ITEM
    const block_u = checkExtendedPageItemAllowed(2, ITEM_QUALITY_UNIQUE, true, 0);
    try std.testing.expect(!block_u.allowed);
    try std.testing.expectEqual(ItemBlockReason.unique_carry1, block_u.reason);
    try std.testing.expectEqualStrings(EVENT_BLOCKED_UNIQUE_ITEM, block_u.audit_event.?);
    try std.testing.expect(block_u.user_msg != null);

    // Extended pages: quest item (bQuest != 0) -> BLOCKED_UNIQUE_ITEM
    const block_q = checkExtendedPageItemAllowed(50, 2, false, 1);
    try std.testing.expect(!block_q.allowed);
    try std.testing.expectEqual(ItemBlockReason.quest_or_cube_item, block_q.reason);
    try std.testing.expectEqualStrings(EVENT_BLOCKED_UNIQUE_ITEM, block_q.audit_event.?);
    try std.testing.expect(block_q.user_msg != null);

    // Defense-in-depth: Horadric Cube ("box ") blocked even if bQuest byte were 0
    const block_cube = checkExtendedPageItemAttrs(3, .{
        .quality = 2,
        .unique_carry1 = false,
        .b_quest = 0,
        .item_code = ITEM_CODE_HORADRIC_CUBE,
    });
    try std.testing.expect(!block_cube.allowed);
    try std.testing.expectEqual(ItemBlockReason.quest_or_cube_item, block_cube.reason);

    // Enforce helper logs audit + sends red message on block, stays quiet on allow
    const sess = try makeTestSession(std.testing.allocator, .sc_lad_lod, 2);
    defer std.testing.allocator.destroy(sess);
    var sink = FakeSink{};
    try std.testing.expect(!enforceExtendedPageItemFilter(sess, .{ .quality = 7, .unique_carry1 = true }, &sink));
    try std.testing.expectEqual(@as(usize, 1), sink.audit_count);
    try std.testing.expectEqualStrings(EVENT_BLOCKED_UNIQUE_ITEM, sink.audits[0].event());
    try std.testing.expectEqual(@as(usize, 1), sink.red_msg_count);

    try std.testing.expect(enforceExtendedPageItemFilter(sess, .{ .quality = 7, .unique_carry1 = false }, &sink));
    try std.testing.expectEqual(@as(usize, 1), sink.audit_count);
}

test "3. handlePreTradeSwitchback succeeds silently and Fail-Closes on Sidecar/CAS/HC errors" {
    const scratch = try std.testing.allocator.create(swap_txn.TxnScratch);
    defer std.testing.allocator.destroy(scratch);
    const sess = try makeTestSession(std.testing.allocator, .sc_lad_lod, 1);
    defer std.testing.allocator.destroy(sess);

    var hooks = swap_txn.ExtensionHooks{};
    attachSafetyHooks(&hooks);
    var h = E2EHarness{};
    var sink = FakeSink{};

    // Non-LoD or null session -> bypass & allow
    try std.testing.expectEqual(
        PreTradeOutcome.allow_bypass,
        handlePreTradeSwitchback(false, sess, 10, scratch, &hooks, &h, &h, &sink).outcome,
    );
    try std.testing.expectEqual(
        PreTradeOutcome.allow_bypass,
        handlePreTradeSwitchback(true, null, 10, scratch, &hooks, &h, &h, &sink).outcome,
    );

    // Already on Base Page 1 -> allow without swap
    try std.testing.expectEqual(
        PreTradeOutcome.allow_already_base,
        handlePreTradeSwitchback(true, sess, 10, scratch, &hooks, &h, &h, &sink).outcome,
    );

    // Move player to Page 3 first (Page 1 has 2 items 0xAA, Page 3 has 3 items 0xCC)
    h.setLiveItems(2, 0xAA);
    h.seedServerPage(3, 3, 0xCC);
    try std.testing.expectEqual(
        swap_txn.TxnResult.ok,
        swap_txn.executePageSwap(sess, 3, 10, scratch, &hooks, &h, &h, true),
    );
    try std.testing.expectEqual(@as(u8, 3), sess.current_page);

    // Case A: Sidecar failure -> STRICT Fail-Closed, trade blocked, Page 3 untouched
    h.fail_sidecar = true;
    const r_err = handlePreTradeSwitchback(true, sess, 10, scratch, &hooks, &h, &h, &sink);
    try std.testing.expect(!r_err.outcome.allowsTrade());
    try std.testing.expectEqual(PreTradeOutcome.block_swap_failed, r_err.outcome);
    try std.testing.expectEqual(@as(u8, 3), sess.current_page);
    try std.testing.expectEqual(@as(u16, 3), h.live_count);
    try std.testing.expectEqualStrings(EVENT_SIDECAR_ERR, sink.audits[0].event());
    try std.testing.expectEqual(@as(usize, 1), sink.red_msg_count);
    h.fail_sidecar = false;

    // Case B: CAS conflict -> STRICT Fail-Closed, trade blocked, CAS_CONFLICT audited
    h.fail_cas = true;
    const r_cas = handlePreTradeSwitchback(true, sess, 10, scratch, &hooks, &h, &h, &sink);
    try std.testing.expect(!r_cas.outcome.allowsTrade());
    try std.testing.expectEqual(PreTradeOutcome.block_swap_failed, r_cas.outcome);
    try std.testing.expectEqual(@as(u8, 3), sess.current_page);
    try std.testing.expectEqualStrings(EVENT_CAS_CONFLICT, sink.audits[1].event());
    h.fail_cas = false;

    // Case C: Sidecar healthy -> silently persists Page 3 & switches back to Page 1, trade allowed!
    h.setLiveItems(1, 0xCC); // player withdrew 2 items on Page 3
    h.op_len = 0;
    const r_ok = handlePreTradeSwitchback(true, sess, 10, scratch, &hooks, &h, &h, &sink);
    try std.testing.expect(r_ok.outcome.allowsTrade());
    try std.testing.expectEqual(PreTradeOutcome.allow_switched_to_base, r_ok.outcome);
    try std.testing.expectEqual(@as(u8, 1), sess.current_page);
    try std.testing.expectEqual(@as(u16, 2), h.live_count); // Page 1 restored!
    try std.testing.expectEqual(HarnessOp.sidecar_commit, h.ops[0]);
    try std.testing.expectEqual(HarnessOp.flush_d2s, h.ops[1]);

    // Case D: Archived HC session still marked on Page 2 -> Fail-Closed block
    sess.current_page = 2;
    sess.hc_archived = true;
    const r_hc = handlePreTradeSwitchback(true, sess, 10, scratch, &hooks, &h, &h, &sink);
    try std.testing.expect(!r_hc.outcome.allowsTrade());
    try std.testing.expectEqual(PreTradeOutcome.block_hc_archived, r_hc.outcome);
}

test "4. handleHardcoreDeath archives once, is idempotent, and locks session even on Sidecar failure" {
    var store = FakeArchiveStore{};
    var sink = FakeSink{};

    // Non-LoD or null session skipped
    const sc_sess = try makeTestSession(std.testing.allocator, .sc_lad_lod, 2);
    defer std.testing.allocator.destroy(sc_sess);
    try std.testing.expectEqual(
        HcArchiveOutcome.skipped_not_applicable,
        handleHardcoreDeath(false, sc_sess, &store, &sink).outcome,
    );
    try std.testing.expectEqual(
        HcArchiveOutcome.skipped_not_applicable,
        handleHardcoreDeath(true, null, &store, &sink).outcome,
    );

    // Softcore skipped
    try std.testing.expectEqual(
        HcArchiveOutcome.skipped_softcore,
        handleHardcoreDeath(true, sc_sess, &store, &sink).outcome,
    );
    try std.testing.expect(!sc_sess.hc_archived);
    try std.testing.expectEqual(@as(usize, 0), store.calls);

    // Hardcore death success -> archives, locks hc_archived, logs HC_ARCHIVED with archive_id
    const hc_sess = try makeTestSession(std.testing.allocator, .hc_lad_lod, 4);
    defer std.testing.allocator.destroy(hc_sess);
    hc_sess.dirty = true;
    const rep1 = handleHardcoreDeath(true, hc_sess, &store, &sink);
    try std.testing.expectEqual(HcArchiveOutcome.archived, rep1.outcome);
    try std.testing.expect(hc_sess.hc_archived);
    try std.testing.expect(!hc_sess.dirty);
    try std.testing.expectEqual(@as(usize, 1), store.calls);
    try std.testing.expectEqualStrings("550e8400-e29b-41d4-a716-446655440000", rep1.archiveId());
    try std.testing.expectEqual(@as(usize, 1), sink.audit_count);
    try std.testing.expectEqualStrings(EVENT_HC_ARCHIVED, sink.audits[0].event());
    try std.testing.expectEqualStrings("archive_id=550e8400-e29b-41d4-a716-446655440000", sink.audits[0].detail());

    // Idempotent re-entry: second death callback does NOT call Sidecar or duplicate log
    const rep2 = handleHardcoreDeath(true, hc_sess, &store, &sink);
    try std.testing.expectEqual(HcArchiveOutcome.already_archived, rep2.outcome);
    try std.testing.expectEqual(@as(usize, 1), store.calls);
    try std.testing.expectEqual(@as(usize, 1), sink.audit_count);

    // Transient Sidecar failure: STILL locks hc_archived = true and emits ERR alert
    const hc_sess2 = try makeTestSession(std.testing.allocator, .hc_nl_lod, 2);
    defer std.testing.allocator.destroy(hc_sess2);
    store.fail = true;
    const rep3 = handleHardcoreDeath(true, hc_sess2, &store, &sink);
    try std.testing.expectEqual(HcArchiveOutcome.locked_sidecar_failed, rep3.outcome);
    try std.testing.expect(hc_sess2.hc_archived);
    try std.testing.expectEqual(logger.Level.err, sink.audits[1].level);
    try std.testing.expectEqualStrings(EVENT_SIDECAR_ERR, sink.audits[1].event());
    try std.testing.expect(canSwapPageGuard(0, 0, hc_sess2, 3) != null);
}

test "5. evaluateSwapGuard and classifyTxnFault cover all guards and Spec 6.2 fault categories" {
    // Alive non-trading HC character permitted
    try std.testing.expect(evaluateSwapGuard(.{
        .hc_archived = false,
        .client_flags = 0x0004,
        .player_mode = 1,
        .is_trading = false,
    }) == null);

    // Blocked cases
    try std.testing.expectEqual(SwapBlockReason.hc_archived, evaluateSwapGuard(.{ .hc_archived = true }).?);
    try std.testing.expectEqual(SwapBlockReason.hc_dead_flag, evaluateSwapGuard(.{ .client_flags = 0x000C }).?);
    try std.testing.expectEqual(SwapBlockReason.player_dead_mode, evaluateSwapGuard(.{ .player_mode = 0x00 }).?);
    try std.testing.expectEqual(SwapBlockReason.player_dead_mode, evaluateSwapGuard(.{ .player_mode = 0x11 }).?);
    try std.testing.expectEqual(SwapBlockReason.trade_in_progress, evaluateSwapGuard(.{ .is_trading = true }).?);

    // Fault classifier checks
    try std.testing.expect(classifyTxnFault(.ok) == null);
    try std.testing.expect(classifyTxnFault(.noop_same_page) == null);

    const f_cas = classifyTxnFault(.cas_conflict).?;
    try std.testing.expectEqualStrings(EVENT_CAS_CONFLICT, f_cas.event);
    try std.testing.expectEqual(logger.Level.warn, f_cas.level);

    const f_env = classifyTxnFault(.envelope_corrupt).?;
    try std.testing.expectEqualStrings(EVENT_ENVELOPE_CORRUPT, f_env.event);
    try std.testing.expectEqual(logger.Level.err, f_env.level);

    const f_rb = classifyTxnFault(.deser_rolled_back).?;
    try std.testing.expectEqualStrings(EVENT_DESER_ROLLBACK, f_rb.event);
    try std.testing.expectEqual(logger.Level.err, f_rb.level);

    const f_sc = classifyTxnFault(.sidecar_err).?;
    try std.testing.expectEqualStrings(EVENT_SIDECAR_ERR, f_sc.event);
    try std.testing.expectEqual(logger.Level.err, f_sc.level);
}

test "6. E2E state machine with safety hooks: timeout, CAS conflict, corrupt envelope, Phase 2 rollback, and mixed mutation" {
    const scratch = try std.testing.allocator.create(swap_txn.TxnScratch);
    defer std.testing.allocator.destroy(scratch);
    const sess = try makeTestSession(std.testing.allocator, .hc_lad_lod, 1);
    defer std.testing.allocator.destroy(sess);

    var hooks = swap_txn.ExtensionHooks{};
    attachSafetyHooks(&hooks);
    var h = E2EHarness{};
    h.setLiveItems(2, 0x11);
    h.seedServerPage(2, 2, 0x22);
    h.seedServerPage(3, 4, 0x33);

    // A. Sidecar timeout on Page 1 -> Page 2: Fail-Closed, live stash untouched
    h.fail_sidecar = true;
    const r_timeout = swap_txn.executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true);
    try std.testing.expectEqual(swap_txn.TxnResult.sidecar_err, r_timeout);
    try std.testing.expectEqualStrings(EVENT_SIDECAR_ERR, classifyTxnFault(r_timeout).?.event);
    try std.testing.expectEqual(@as(u8, 1), sess.current_page);
    try std.testing.expectEqual(@as(u16, 2), h.live_count);
    h.fail_sidecar = false;

    // B. Corrupt target envelope on Page 1 -> Page 2: Fail-Closed BEFORE unload
    h.corrupt_target = true;
    h.op_len = 0;
    const r_corrupt = swap_txn.executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true);
    try std.testing.expectEqual(swap_txn.TxnResult.envelope_corrupt, r_corrupt);
    try std.testing.expectEqualStrings(EVENT_ENVELOPE_CORRUPT, classifyTxnFault(r_corrupt).?.event);
    try std.testing.expectEqual(@as(u8, 1), sess.current_page);
    try std.testing.expectEqual(@as(u16, 2), h.live_count);
    for (h.ops[0..h.op_len]) |op| {
        try std.testing.expect(op != .unload);
    }
    h.corrupt_target = false;

    // C. Phase 2 deserialization failure -> wipes half-loaded items & restores Page 1 snapshot
    h.fail_load_once = true;
    const r_rb = swap_txn.executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true);
    try std.testing.expectEqual(swap_txn.TxnResult.deser_rolled_back, r_rb);
    try std.testing.expectEqualStrings(EVENT_DESER_ROLLBACK, classifyTxnFault(r_rb).?.event);
    try std.testing.expectEqual(@as(u8, 1), sess.current_page);
    try std.testing.expectEqual(@as(u16, 2), h.live_count);
    try std.testing.expectEqual(@as(u8, 0x11), h.live_items[0][3]);

    // D. Normal Page 1 -> Page 2 succeeds
    try std.testing.expectEqual(
        swap_txn.TxnResult.ok,
        swap_txn.executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true),
    );
    try std.testing.expectEqual(@as(u8, 2), sess.current_page);

    // E. Mixed mutation on Page 2 (still 2 items, bytes changed 0x22 -> 0x77) -> sidecar_first!
    h.setLiveItems(2, 0x77);
    h.op_len = 0;
    try std.testing.expectEqual(
        swap_txn.TxnResult.ok,
        swap_txn.executePageSwap(sess, 3, 10, scratch, &hooks, &h, &h, true),
    );
    try std.testing.expectEqual(@as(u8, 3), sess.current_page);
    try std.testing.expectEqual(HarnessOp.sidecar_commit, h.ops[0]);
    try std.testing.expectEqual(HarnessOp.flush_d2s, h.ops[1]);

    // F. CAS conflict on Page 3 -> Page 2: Fail-Closed BEFORE unload
    h.fail_cas = true;
    h.op_len = 0;
    const r_cas = swap_txn.executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true);
    try std.testing.expectEqual(swap_txn.TxnResult.cas_conflict, r_cas);
    try std.testing.expectEqualStrings(EVENT_CAS_CONFLICT, classifyTxnFault(r_cas).?.event);
    try std.testing.expectEqual(@as(u8, 3), sess.current_page);
    try std.testing.expectEqual(@as(u16, 4), h.live_count);
    h.fail_cas = false;

    // G. HC death locks session; subsequent swap is immediately blocked by guard with zero I/O
    var arch_store = FakeArchiveStore{};
    var sink = FakeSink{};
    _ = handleHardcoreDeath(true, sess, &arch_store, &sink);
    h.op_len = 0;
    try std.testing.expectEqual(
        swap_txn.TxnResult.blocked_by_guard,
        swap_txn.executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true),
    );
    try std.testing.expectEqual(@as(usize, 0), h.op_len);
}

test "7. live 1.14d entrypoints guard null pointers and type-check on x86-windows" {
    _ = &inspectLiveItemAttributes;
    _ = &checkLiveItemAllowedOnPage;
    _ = &isPlayerTrading;
    _ = &LiveArchiveStore.archiveHc;

    try std.testing.expect(inspectLiveItemAttributes(0) == null);
    try std.testing.expect(checkLiveItemAllowedOnPage(1, 0).allowed);
    try std.testing.expect(checkLiveItemAllowedOnPage(2, 0).allowed);
    try std.testing.expect(!isPlayerTrading(0));
    try std.testing.expect(!isLiveHardcoreDead(0, true));
}

test "8. isHardcoreWriteBlocked never skips Softcore dead flush and blocks Hardcore dead" {
    // Softcore dead (dwMode == 0x11 or 0x00, or transient dead flag 0x0008 without HC bit 0x0004):
    // MUST allow flush on Save & Exit so dirty extended-page edits are never lost/duped.
    try std.testing.expect(!isHardcoreWriteBlocked(false, 0x0000, 0x11));
    try std.testing.expect(!isHardcoreWriteBlocked(false, 0x0008, 0x11));
    try std.testing.expect(!isHardcoreWriteBlocked(false, 0x0008, 0x00));
    try std.testing.expect(!isHardcoreWriteBlocked(false, 0x0020, 0x01));

    // Hardcore alive: allowed
    try std.testing.expect(!isHardcoreWriteBlocked(true, 0x0004, 0x01));
    try std.testing.expect(!isHardcoreWriteBlocked(true, 0x0024, 0x02));

    // Hardcore dead (by flags 0x000C or dwMode 0x11/0x00): blocked
    try std.testing.expect(isHardcoreWriteBlocked(true, 0x000C, 0x01));
    try std.testing.expect(isHardcoreWriteBlocked(true, 0x0004, 0x11));
    try std.testing.expect(isHardcoreWriteBlocked(true, 0x0004, 0x00));
    try std.testing.expect(isHardcoreWriteBlocked(false, 0x000C, 0x01));
}
