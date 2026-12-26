const std = @import("std");
const win = std.os.windows;
const config = @import("config.zig");
const logger = @import("logger.zig");
const envelope = @import("envelope.zig");
const command = @import("command.zig");
const session = @import("session.zig");
const patcher = @import("patcher.zig");
const wire_client = @import("wire_client.zig");
const d2 = @import("d2engine.zig");
const swap_txn = @import("swap_txn.zig");
const token = @import("token.zig");
const safety = @import("safety.zig");

const PAGE_NOACCESS: u32 = 0x01;
const PAGE_READONLY: u32 = 0x02;
const PAGE_READWRITE: u32 = 0x04;
const PAGE_WRITECOPY: u32 = 0x08;
const PAGE_EXECUTE_READ: u32 = 0x20;
const PAGE_EXECUTE_READWRITE: u32 = 0x40;
const PAGE_EXECUTE_WRITECOPY: u32 = 0x80;
const PAGE_GUARD: u32 = 0x100;
const PAGE_READABLE_MASK: u32 = PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY |
    PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;

const MEM_COMMIT: u32 = 0x1000;
const DLL_PROCESS_DETACH: win.DWORD = 0;
const DLL_PROCESS_ATTACH: win.DWORD = 1;

const MEMORY_BASIC_INFORMATION = extern struct {
    BaseAddress: ?*anyopaque,
    AllocationBase: ?*anyopaque,
    AllocationProtect: u32,
    RegionSize: usize,
    State: u32,
    Protect: u32,
    Type: u32,
};

extern "kernel32" fn VirtualQuery(
    lpAddress: ?*const anyopaque,
    lpBuffer: *MEMORY_BASIC_INFORMATION,
    dwLength: usize,
) callconv(.winapi) usize;

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn GetCurrentProcess() callconv(.winapi) ?*anyopaque;
extern "kernel32" fn FlushInstructionCache(
    hProcess: ?*anyopaque,
    lpBaseAddress: ?*const anyopaque,
    dwSize: usize,
) callconv(.winapi) win.BOOL;
extern "kernel32" fn DisableThreadLibraryCalls(hLibModule: win.HINSTANCE) callconv(.winapi) win.BOOL;
extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

/// Production memory-protection adapter satisfying `patcher.zig` seam.
pub const Win32Memory = struct {
    fn isReadableRange(addr: u32, len: usize) bool {
        var cur: usize = @as(usize, addr);
        var remaining: usize = len;
        while (remaining > 0) {
            var mbi: MEMORY_BASIC_INFORMATION = undefined;
            if (VirtualQuery(@ptrFromInt(cur), &mbi, @sizeOf(MEMORY_BASIC_INFORMATION)) == 0) {
                return false;
            }
            if (mbi.State != MEM_COMMIT) return false;
            if ((mbi.Protect & PAGE_GUARD) != 0 or (mbi.Protect & PAGE_NOACCESS) != 0) return false;
            if ((mbi.Protect & PAGE_READABLE_MASK) == 0) return false;

            const base_ptr = mbi.BaseAddress orelse return false;
            const base = @intFromPtr(base_ptr);
            if (cur < base) return false;
            const offset = cur - base;
            if (offset >= mbi.RegionSize) return false;

            const avail = mbi.RegionSize - offset;
            if (avail >= remaining) return true;
            if (avail > std.math.maxInt(usize) - cur) return false;
            remaining -= avail;
            cur += avail;
        }
        return true;
    }

    pub fn read(_: Win32Memory, addr: u32, out: []u8) bool {
        if (out.len == 0) return true;
        if (!isReadableRange(addr, out.len)) return false;
        const src: [*]const u8 = @ptrFromInt(@as(usize, addr));
        @memcpy(out, src[0..out.len]);
        return true;
    }

    pub fn writeExecutable(_: Win32Memory, addr: u32, bytes: []const u8) bool {
        if (bytes.len == 0) return true;
        var old_protect: u32 = 0;
        const target: [*]u8 = @ptrFromInt(@as(usize, addr));

        if (VirtualProtect(target, bytes.len, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
            return false;
        }
        @memcpy(target[0..bytes.len], bytes);

        var dummy: u32 = 0;
        _ = VirtualProtect(target, bytes.len, old_protect, &dummy);
        _ = FlushInstructionCache(GetCurrentProcess(), target, bytes.len);
        return true;
    }
};

// ============================================================================
// Global Plugin State (Frozen Config + Session Pool + Sidecar Client + Wave 2 Seam)
// ============================================================================

pub var g_config: config.Config = .{};
pub var g_hooks_active: bool = false;
pub var g_sessions: session.SessionTable = std.mem.zeroes(session.SessionTable);
pub var g_wire_client: wire_client.WireClient = std.mem.zeroes(wire_client.WireClient);
pub var g_txn_scratch: swap_txn.TxnScratch = undefined;
pub var g_ext_hooks: swap_txn.ExtensionHooks = .{};

// Chained previous targets used by naked assembly trampolines
pub export var prev_save_load_char: usize = d2.ADDR_ORIG_SAVE_LOAD_CHAR;
pub export var prev_save_player: usize = 0;
pub export var prev_stash_open: usize = d2.ADDR_ORIG_STASH_OPEN;
pub export var prev_packet_0x15: usize = d2.ADDR_ORIG_SCMD_0x15;
pub export var prev_packet_0x18: usize = d2.ADDR_ORIG_SCMD_0x18;
pub export var prev_packet_0x19: usize = d2.ADDR_ORIG_SCMD_0x19;
pub export var prev_packet_0x1F: usize = d2.ADDR_ORIG_SCMD_0x1F;
pub export var prev_save_write_items: usize = d2.ADDR_ORIG_SAVE_WRITE_ITEMS;
pub export var prev_save_write_single: usize = d2.ADDR_ORIG_SAVE_WRITE_SINGLE;
pub export var prev_hc_death_save: usize = d2.ADDR_SAVE_SAVE_PLAYER;

// Hook ownership trackers (verified vanilla bytes from Game.exe; NEVER touches 0x00405755, 0x006E0F90, 0x006E0EB0)
var h_save_load_char = patcher.CallSiteHook{
    .site = d2.ADDR_SAVE_LOAD_CHAR_CALL,
    .expected_vanilla_target = d2.ADDR_ORIG_SAVE_LOAD_CHAR,
};
var h_stash_open = patcher.DataSlotHook{
    .slot_addr = d2.ADDR_STASH_OPEN_SLOT,
    .expected_vanilla_fn = d2.ADDR_ORIG_STASH_OPEN,
};
var h_clear_interact = patcher.InlineDetourHook(6){
    .site = d2.ADDR_SUNIT_CLEAR_INTERACT,
    .expected_orig = .{ 0x55, 0x8B, 0xEC, 0x8B, 0x45, 0x08 },
};
var h_packet_0x15 = patcher.DataSlotHook{
    .slot_addr = d2.ADDR_PACKET_TABLE_0x15,
    .expected_vanilla_fn = d2.ADDR_ORIG_SCMD_0x15,
};
var h_packet_0x18 = patcher.DataSlotHook{
    .slot_addr = d2.ADDR_PACKET_TABLE_0x18,
    .expected_vanilla_fn = d2.ADDR_ORIG_SCMD_0x18,
};
var h_packet_0x19 = patcher.DataSlotHook{
    .slot_addr = d2.ADDR_PACKET_TABLE_0x19,
    .expected_vanilla_fn = d2.ADDR_ORIG_SCMD_0x19,
};
var h_packet_0x1F = patcher.DataSlotHook{
    .slot_addr = d2.ADDR_PACKET_TABLE_0x1F,
    .expected_vanilla_fn = d2.ADDR_ORIG_SCMD_0x1F,
};
var h_save_player = patcher.InlineDetourHook(6){
    .site = d2.ADDR_SAVE_SAVE_PLAYER,
    .expected_orig = .{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x58 },
    .allow_chaining = true,
};
var h_save_write_items = patcher.CallSiteHook{
    .site = d2.ADDR_SAVE_WRITE_ITEMS_CALL,
    .expected_vanilla_target = d2.ADDR_ORIG_SAVE_WRITE_ITEMS,
};
var h_save_write_single = patcher.CallSiteHook{
    .site = d2.ADDR_SAVE_WRITE_SINGLE_CALL,
    .expected_vanilla_target = d2.ADDR_ORIG_SAVE_WRITE_SINGLE,
};
var h_trade_snapshot = patcher.InlineDetourHook(5){
    .site = safety.ADDR_TRADE_SNAPSHOT_ENTRY,
    .expected_orig = safety.TRADE_SNAPSHOT_ORIG_BYTES,
};
var h_hc_death_save = patcher.CallSiteHook{
    .site = safety.ADDR_HC_DEATH_SAVE_CALL,
    .expected_vanilla_target = d2.ADDR_SAVE_SAVE_PLAYER,
};
var h_client_leave = patcher.InlineDetourHook(6){
    .site = d2.ADDR_CLIENT_LEAVE,
    .expected_orig = .{ 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x28 },
};
var h_game_cleanup = patcher.InlineDetourHook(8){
    .site = d2.ADDR_GAME_CLEANUP,
    .expected_orig = .{ 0x53, 0x56, 0x8B, 0x35, 0x38, 0x3D, 0x88, 0x00 },
};

// ============================================================================
// Live 1.14d Engine Adapter + Sidecar Store Adapter for `swap_txn.zig`
// ============================================================================

pub const LiveEngineAdapter = struct {
    pub fn serializeLiveStash(
        _: LiveEngineAdapter,
        _: usize,
        p_player: usize,
        is_token_fn: *const fn (usize) bool,
        out_buf: []u8,
    ) ?[]const u8 {
        if (p_player <= d2.MIN_VALID_PTR) return null;
        const player: *d2.UnitAny = @ptrFromInt(p_player);
        const inv = player.pInventory orelse return envelope.encodeEmpty(out_buf) catch null;

        var builder = envelope.EnvelopeBuilder.init(out_buf) catch return null;
        var item_tmp: [2048]u8 = undefined;

        var curr = inv.pFirstItem;
        var guard: usize = 0;
        while (curr) |item| : (guard += 1) {
            if (guard > 512) break;
            const idata = d2.getItemData(item) orelse break;
            const next_item = idata.pNextItem;

            if (d2.isStashItemUnit(item) and !is_token_fn(@intFromPtr(item))) {
                const raw_group = d2.serializeItemGroup(item, &item_tmp) orelse return null;
                builder.addItemGroup(raw_group) catch return null;
            }

            curr = next_item;
        }
        return builder.finish();
    }

    pub fn flushD2s(_: LiveEngineAdapter, p_game: usize, p_player: usize) bool {
        return d2.invokeSavePlayer(p_game, p_player);
    }

    /// Phase 1 unload: collect stash items (skipping cursor dwMode==4 & tokens), then remove via 0x0055E000.
    pub fn unloadLiveStash(
        _: LiveEngineAdapter,
        p_game: usize,
        p_player: usize,
        is_token_fn: *const fn (usize) bool,
    ) void {
        if (p_player <= d2.MIN_VALID_PTR) return;
        const player: *d2.UnitAny = @ptrFromInt(p_player);
        const inv = player.pInventory orelse return;

        var to_remove: [64]*d2.UnitAny = undefined;
        var count: usize = 0;

        var curr = inv.pFirstItem;
        var guard: usize = 0;
        while (curr) |item| : (guard += 1) {
            if (guard > 512) break;
            const idata = d2.getItemData(item) orelse break;
            const next_item = idata.pNextItem;

            if (d2.isStashItemUnit(item) and !is_token_fn(@intFromPtr(item))) {
                if (count < to_remove.len) {
                    to_remove[count] = item;
                    count += 1;
                }
            }
            curr = next_item;
        }

        for (to_remove[0..count]) |item| {
            d2.removePlayerItem(p_game, p_player, item);
        }
    }

    /// Phase 2 load: deserialize each item group (`0x0062E410` + `0x00558CB0` + `0x00560200(silent)`
    /// + socketed `0x00562660` + runeword `0x0062BED0`), then batch-sync S2C `0x9C` via `0x0053ED50`.
    pub fn loadStashFromBody(
        _: LiveEngineAdapter,
        p_game: usize,
        p_player: usize,
        body: []const u8,
        expected_count: u16,
    ) bool {
        var created: [envelope.MAX_ITEMS]*d2.UnitAny = undefined;
        var created_count: usize = 0;

        var it = envelope.GroupIterator{ .body = body };
        while (it.next()) |group| {
            if (created_count >= envelope.MAX_ITEMS) return false;

            var parent_save: d2.ItemSaveData = undefined;
            if (!d2.deserializeItemHeader(group, &parent_save)) return false;

            var consumed: u32 = 0;
            const parent = d2.createServerItemFromStream(p_game, group, &parent_save, &consumed) orelse return false;
            if (consumed == 0 or consumed > group.len) {
                d2.removeItemAndFree(p_game, parent);
                return false;
            }

            if (!d2.putItemInStashSilent(
                p_game,
                p_player,
                parent,
                @as(u32, parent_save.nPosX),
                @as(u32, parent_save.nPosY),
            )) {
                d2.removeItemAndFree(p_game, parent);
                return false;
            }

            created[created_count] = parent;
            created_count += 1;

            // Attach socketed child items contained within the same serialized group
            var offset: usize = consumed;
            var sock_idx: u32 = 0;
            while (sock_idx < parent_save.nSocketedCount) : (sock_idx += 1) {
                if (offset >= group.len) return false;
                var child_save: d2.ItemSaveData = undefined;
                if (!d2.deserializeItemHeader(group[offset..], &child_save)) return false;

                var child_consumed: u32 = 0;
                const child = d2.createServerItemFromStream(
                    p_game,
                    group[offset..],
                    &child_save,
                    &child_consumed,
                ) orelse return false;
                if (child_consumed == 0 or offset + child_consumed > group.len) {
                    d2.removeItemAndFree(p_game, child);
                    return false;
                }

                // 0x00562660 requires child->dwMode == 4 (verified @ 0x005626E4)
                d2.setUnitMode(child, d2.ITEM_MODE_CURSOR);
                if (!d2.attachSocketedItem(p_game, p_player, parent.dwUnitId, child.dwUnitId)) {
                    d2.removeItemAndFree(p_game, child);
                    return false;
                }
                offset += child_consumed;
            }

            if (d2.getItemData(parent)) |idata| {
                if ((idata.dwItemFlags & d2.ITEMFLAG_RUNEWORD) != 0) {
                    d2.recalculateItemRuneword(parent);
                }
            }
        }

        if (created_count != expected_count) return false;

        // All items ready in memory: batch-send S2C 0x9C (auto-emits socketed 0x9D action=0x13)
        for (created[0..created_count]) |item| {
            d2.sendItemAddPacket(p_player, item);
        }
        return true;
    }
};

pub const LiveStoreAdapter = struct {
    pub fn getPage(
        _: LiveStoreAdapter,
        account: []const u8,
        char_name: []const u8,
        mode_scope: []const u8,
        page_no: u8,
        out_buf: []u8,
    ) swap_txn.StoreError!swap_txn.StorePageReply {
        const res = g_wire_client.getPage(account, char_name, mode_scope, page_no, out_buf) catch |err| {
            return switch (err) {
                wire_client.ClientError.VersionConflict => swap_txn.StoreError.VersionConflict,
                else => swap_txn.StoreError.SidecarUnavailable,
            };
        };
        return .{ .owner_version = res.owner_version, .payload = out_buf[0..res.payload_len] };
    }

    pub fn commitSwap(
        _: LiveStoreAdapter,
        account: []const u8,
        char_name: []const u8,
        mode_scope: []const u8,
        expected_ver: u64,
        write_page_no: u8,
        write_payload: []const u8,
        target_page_no: u8,
        out_buf: []u8,
    ) swap_txn.StoreError!swap_txn.StorePageReply {
        const res = g_wire_client.commitSwap(
            account,
            char_name,
            mode_scope,
            expected_ver,
            write_page_no,
            write_payload,
            target_page_no,
            out_buf,
        ) catch |err| {
            return switch (err) {
                wire_client.ClientError.VersionConflict => swap_txn.StoreError.VersionConflict,
                else => swap_txn.StoreError.SidecarUnavailable,
            };
        };
        return .{ .owner_version = res.owner_version, .payload = out_buf[0..res.payload_len] };
    }
};

// ============================================================================
// Public Core Swap Entrypoint (shared by `.p` commands & Wave 2 `token.zig`)
// ============================================================================

pub fn requestPlayerPageSwap(sess: *session.PlayerSession, target_page: u8) void {
    const now = GetTickCount();
    if (command.isInCooldown(now, sess.last_swap_tick_ms, sess.has_swapped, g_config.cooldown_ms)) {
        d2.sendServerMessage(sess.p_player, "[Stash] Please wait a moment before switching pages.", d2.COLOR_RED);
        return;
    }

    if (!d2.isPlayerInTown(sess.p_player) or !sess.stash_open or !d2.isPlayerStashInteractActive(sess.p_player)) {
        d2.sendServerMessage(sess.p_player, "[Stash] Open your stash in town to switch pages.", d2.COLOR_RED);
        return;
    }

    if (sess.mode_scope.isHardcore()) {
        const unit: *const d2.UnitAny = @ptrFromInt(sess.p_player);
        if (session.isHardcoreDead(d2.readClientFlags(sess.p_client), unit.dwMode)) {
            d2.sendServerMessage(sess.p_player, "[Stash] Hardcore character is dead.", d2.COLOR_RED);
            return;
        }
    }

    if (g_ext_hooks.can_swap_page(sess.p_game, sess.p_player, sess, target_page)) |reason| {
        d2.sendServerMessage(sess.p_player, reason, d2.COLOR_RED);
        return;
    }

    if (!sess.meta_loaded) {
        if (g_wire_client.loadMeta(sess.account(), sess.charName(), sess.modeScopeStr())) |ver| {
            sess.owner_version = ver;
            sess.meta_loaded = true;
        } else |_| {
            logSessionEvent(.err, "SIDECAR_ERR", sess, sess.current_page, target_page, "load_meta_failed");
            d2.sendServerMessage(sess.p_player, "[Stash] Storage unavailable. Swap aborted.", d2.COLOR_RED);
            return;
        }
    }

    const from_page = sess.current_page;
    const res = swap_txn.executePageSwap(
        sess,
        target_page,
        g_config.max_pages,
        &g_txn_scratch,
        &g_ext_hooks,
        LiveEngineAdapter{},
        LiveStoreAdapter{},
        true,
    );

    switch (res) {
        .ok => {
            sess.last_swap_tick_ms = now;
            sess.has_swapped = true;
            var msg_buf: [64]u8 = undefined;
            const banner = command.formatPageBanner(&msg_buf, sess.current_page, g_config.max_pages);
            d2.sendServerMessage(sess.p_player, banner, d2.COLOR_GOLD);
        },
        .noop_same_page => {
            var msg_buf: [64]u8 = undefined;
            const banner = command.formatPageBanner(&msg_buf, sess.current_page, g_config.max_pages);
            d2.sendServerMessage(sess.p_player, banner, d2.COLOR_GOLD);
        },
        else => {
            if (safety.classifyTxnFault(res)) |fault| {
                logSessionEvent(fault.level, fault.event, sess, from_page, target_page, fault.detail);
                d2.sendServerMessage(sess.p_player, fault.user_msg, d2.COLOR_RED);
            } else {
                d2.sendServerMessage(sess.p_player, "[Stash] Unable to switch stash page.", d2.COLOR_RED);
            }
        },
    }
}

const LiveAuditSink = struct {
    pub fn logAudit(
        _: LiveAuditSink,
        level: logger.Level,
        ev: []const u8,
        sess: *const session.PlayerSession,
        from_page: u8,
        to_page: u8,
        detail_str: []const u8,
    ) void {
        logSessionEvent(level, ev, sess, from_page, to_page, detail_str);
    }

    pub fn sendRedMessage(_: LiveAuditSink, p_player: usize, msg: []const u8) void {
        d2.sendServerMessage(p_player, msg, d2.COLOR_RED);
    }
};

fn logSessionEvent(
    level: logger.Level,
    event: []const u8,
    sess: *const session.PlayerSession,
    from_page: u8,
    to_page: u8,
    detail: []const u8,
) void {
    logger.logAudit(.{
        .level = level,
        .event = event,
        .gs_id = g_config.gsId(),
        .account = sess.account(),
        .char_name = sess.charName(),
        .scope = sess.modeScopeStr(),
        .from_page = from_page,
        .to_page = to_page,
        .owner_ver = sess.owner_version,
        .detail = detail,
    });
}

// ============================================================================
// Hook Callbacks (called from naked trampolines)
// ============================================================================

fn ensurePlayerSession(p_game: usize, p_player: usize, p_client: usize) ?*session.PlayerSession {
    if (!g_config.enabled) return null;
    if (!d2.isGameExpansion(p_game)) return null; // Classic bypass

    if (g_sessions.findByPlayer(p_player)) |existing| {
        existing.p_game = p_game;
        existing.w_game_id = d2.readGameId(p_game);
        existing.dw_game_hash_key = d2.readGameHashKey(p_game);
        if (p_client != 0) {
            existing.p_client = p_client;
            existing.dw_client_id = d2.readClientId(p_client);
        }
        return existing;
    }

    const client = if (p_client != 0) p_client else d2.getClientFromPlayer(p_player);
    if (client == 0) return null;

    const unit: *const d2.UnitAny = @ptrFromInt(p_player);
    const scope = session.ModeScope.fromFlags(
        d2.isGameHardcore(p_game, client),
        d2.isGameLadder(p_game),
    );
    const raw_acct = d2.readClientAccountRaw(client);
    const raw_char = d2.readClientCharNameRaw(client, p_player);

    const sess = g_sessions.createOrReset(
        p_game,
        p_player,
        client,
        unit.dwUnitId,
        raw_acct,
        raw_char,
        scope,
    ) orelse return null;

    // Record scalar IDs verified against Game.exe 1.14d:
    // - D2ClientStrc + 0x00 (dwClientId, ClientLeave EDX @ 0x00539E3B)
    // - D2GameStrc   + 0x28 (wGameId @ 0x0052E811) & + 0x00 (dwGameHashKey, GameCleanup ECX @ 0x0052E680)
    sess.dw_client_id = d2.readClientId(client);
    sess.w_game_id = d2.readGameId(p_game);
    sess.dw_game_hash_key = d2.readGameHashKey(p_game);

    // Ensure reused slot never inherits stale page-turn token pointers
    token.clearSessionTokens(sess);

    if (g_wire_client.loadMeta(sess.account(), sess.charName(), sess.modeScopeStr())) |ver| {
        sess.owner_version = ver;
        sess.meta_loaded = true;
    } else |_| {
        logSessionEvent(.warn, "SIDECAR_ERR", sess, 1, 1, "join_load_meta_deferred");
    }
    return sess;
}

export fn onPlayerLoaded(p_game: usize, p_client: usize) callconv(.c) void {
    if (!g_config.enabled or !d2.isGameExpansion(p_game)) return;
    const player = d2.getPlayerFromClient(p_client) orelse return;
    _ = ensurePlayerSession(p_game, @intFromPtr(player), p_client);
}

export fn onStashOpen(p_event: usize) callconv(.c) void {
    if (!g_config.enabled or p_event <= d2.MIN_VALID_PTR) return;
    const ev: *const d2.ObjectInteractEvent = @ptrFromInt(p_event);
    if (ev.dwObjectTxtId != d2.OBJECT_TXT_STASH) return;
    if (ev.pGame <= d2.MIN_VALID_PTR or ev.pPlayer <= d2.MIN_VALID_PTR) return;
    if (!d2.isGameExpansion(ev.pGame)) return;
    if (!d2.isPlayerStashInteractActive(ev.pPlayer)) return;

    const sess = ensurePlayerSession(ev.pGame, ev.pPlayer, 0) orelse return;
    sess.markStashOpened();
    g_ext_hooks.inject_tokens(ev.pGame, ev.pPlayer, sess, g_config.max_pages);

    var msg_buf: [64]u8 = undefined;
    const banner = command.formatPageBanner(&msg_buf, sess.current_page, g_config.max_pages);
    d2.sendServerMessage(ev.pPlayer, banner, d2.COLOR_GOLD);
}

export fn onClearInteract(p_player: usize) callconv(.c) void {
    if (!g_config.enabled or p_player <= d2.MIN_VALID_PTR) return;
    const sess = g_sessions.findByPlayer(p_player) orelse return;
    if (!sess.stash_open) return;

    // Close stash while REMEMBERING `sess.current_page`; flush extended page immediately
    sess.markStashClosed();
    if (sess.hc_archived or safety.isLiveHardcoreDead(p_player, sess.mode_scope.isHardcore())) return;
    if (sess.isOnExtendedPage()) {
        const res = swap_txn.flushExtendedPage(
            sess,
            &g_txn_scratch,
            &g_ext_hooks,
            LiveEngineAdapter{},
            LiveStoreAdapter{},
            true,
        );
        if (res != .ok) {
            if (safety.classifyTxnFault(res)) |fault| {
                logSessionEvent(fault.level, fault.event, sess, sess.current_page, sess.current_page, fault.detail);
            } else {
                logSessionEvent(.err, safety.EVENT_SIDECAR_ERR, sess, sess.current_page, sess.current_page, "close_flush_failed");
            }
        }
    }
}

export fn onPacket0x15(p_game: usize, p_player: usize, p_packet: usize, n_len: u32) callconv(.c) i32 {
    if (!g_config.enabled or !d2.isGameExpansion(p_game)) return 0;
    if (p_player <= d2.MIN_VALID_PTR or p_packet <= d2.MIN_VALID_PTR or n_len < 5) return 0;

    const pkt: [*]const u8 = @ptrFromInt(p_packet);
    if (pkt[0] != 0x15) return 0;

    // Message string starts at offset 3 (verified in SCMD_0x15 @ 0x0054A615)
    const max_str = @min(@as(usize, n_len - 3), 255);
    const msg_slice = session.boundedCStr(pkt[3 .. 3 + max_str]);

    const parsed = command.parseChatCommand(msg_slice, g_config.max_pages);
    if (parsed == .not_command) return 0; // Pass through to vanilla chat

    const sess = ensurePlayerSession(p_game, p_player, 0) orelse return 1;

    switch (parsed) {
        .not_command => return 0,
        .help => {
            if (!d2.isPlayerInTown(p_player)) {
                d2.sendServerMessage(p_player, "[Stash] Use .p commands in town.", d2.COLOR_RED);
            } else {
                d2.sendServerMessage(p_player, command.HELP_MESSAGE, d2.COLOR_GOLD);
            }
        },
        .query => {
            if (!d2.isPlayerInTown(p_player)) {
                d2.sendServerMessage(p_player, "[Stash] Use .p commands in town.", d2.COLOR_RED);
            } else {
                var buf: [64]u8 = undefined;
                d2.sendServerMessage(p_player, command.formatPageBanner(&buf, sess.current_page, g_config.max_pages), d2.COLOR_GOLD);
            }
        },
        .invalid_page => {
            var buf: [64]u8 = undefined;
            d2.sendServerMessage(p_player, command.formatInvalidPageMsg(&buf, g_config.max_pages), d2.COLOR_RED);
        },
        .next_page => {
            const target = command.nextPage(sess.current_page, g_config.max_pages);
            requestPlayerPageSwap(sess, target);
        },
        .prev_page => {
            const target = command.prevPage(sess.current_page, g_config.max_pages);
            requestPlayerPageSwap(sess, target);
        },
        .goto_page => |target| {
            requestPlayerPageSwap(sess, target);
        },
    }

    return 1; // Silently consume `.p` command (zero public chat / bubble)
}

export fn onPacket0x18(p_game: usize, p_player: usize, p_packet: usize, n_len: u32) callconv(.c) i32 {
    if (!g_config.enabled or !d2.isGameExpansion(p_game)) return 0;
    if (p_player <= d2.MIN_VALID_PTR or p_packet <= d2.MIN_VALID_PTR or n_len != 17) return 0;

    const raw: [*]const u8 = @ptrFromInt(p_packet);
    const pkt = token.parsePacket0x18(raw[0..17]) orelse return 0;
    if (pkt.buffer_id != token.BUFFER_ID_STASH) return 0;

    const sess = g_sessions.findByPlayer(p_player) orelse return 0;

    const cursor_item = token.getServerUnit(p_game, d2.UNIT_TYPE_ITEM, pkt.cursor_item_id);
    var item_w: u8 = 1;
    var item_h: u8 = 1;
    if (cursor_item) |ci| {
        const dims = token.getItemDimensions(ci);
        if (dims.w > 0) item_w = dims.w;
        if (dims.h > 0) item_h = dims.h;
    }

    switch (token.decidePacket0x18(sess, pkt.x, pkt.y, item_w, item_h, pkt.buffer_id)) {
        .block_token_overlap => |msg| {
            d2.sendServerMessage(p_player, msg, d2.COLOR_RED);
            return 1;
        },
        .pass_through => {},
    }

    if (cursor_item) |ci| {
        if (!safety.enforceLiveExtendedPageItemFilter(sess, @intFromPtr(ci), LiveAuditSink{})) {
            return 1;
        }
    }

    if (sess.isOnExtendedPage()) {
        sess.dirty = true;
    }
    return 0;
}

export fn onPacket0x19(p_game: usize, p_player: usize, p_packet: usize, n_len: u32) callconv(.c) i32 {
    if (!g_config.enabled or !d2.isGameExpansion(p_game)) return 0;
    if (p_player <= d2.MIN_VALID_PTR or p_packet <= d2.MIN_VALID_PTR or n_len != 5) return 0;

    const raw: [*]const u8 = @ptrFromInt(p_packet);
    const pkt = token.parsePacket0x19(raw[0..5]) orelse return 0;

    const sess = g_sessions.findByPlayer(p_player) orelse return 0;

    switch (token.decidePacket0x19(sess, pkt.picked_item_id)) {
        .turn_page => |dir| {
            const target = token.targetPageForDir(dir, sess.current_page, g_config.max_pages);
            requestPlayerPageSwap(sess, target);
            return 1;
        },
        .pass_through => {},
    }

    if (sess.isOnExtendedPage()) {
        if (token.getServerUnit(p_game, d2.UNIT_TYPE_ITEM, pkt.picked_item_id)) |picked_item| {
            if (d2.isStashItemUnit(picked_item)) {
                sess.dirty = true;
            }
        }
    }
    return 0;
}

export fn onPacket0x1F(p_game: usize, p_player: usize, p_packet: usize, n_len: u32) callconv(.c) i32 {
    if (!g_config.enabled or !d2.isGameExpansion(p_game)) return 0;
    if (p_player <= d2.MIN_VALID_PTR or p_packet <= d2.MIN_VALID_PTR or n_len != 17) return 0;

    const raw: [*]const u8 = @ptrFromInt(p_packet);
    const pkt = token.parsePacket0x1F(raw[0..17]) orelse return 0;

    const sess = g_sessions.findByPlayer(p_player) orelse return 0;

    switch (token.decidePacket0x1F(sess, pkt.cursor_item_id, pkt.target_item_id, pkt.x, pkt.y)) {
        .turn_page_preserve_cursor => |dir| {
            const target = token.targetPageForDir(dir, sess.current_page, g_config.max_pages);
            requestPlayerPageSwap(sess, target);
            return 1;
        },
        .pass_through => {},
    }

    if (sess.isOnExtendedPage()) {
        if (token.getServerUnit(p_game, d2.UNIT_TYPE_ITEM, pkt.target_item_id)) |target_item| {
            if (d2.isStashItemUnit(target_item)) {
                if (token.getServerUnit(p_game, d2.UNIT_TYPE_ITEM, pkt.cursor_item_id)) |cursor_item| {
                    if (!safety.enforceLiveExtendedPageItemFilter(sess, @intFromPtr(cursor_item), LiveAuditSink{})) {
                        return 1;
                    }
                }
                sess.dirty = true;
            }
        }
    }
    return 0;
}

export fn onPreTradeSnapshot(p_game: usize, p_player: usize) callconv(.c) i32 {
    if (!g_config.enabled) return 1;
    const is_lod = d2.isGameExpansion(p_game);
    const maybe_sess = if (is_lod and p_player > d2.MIN_VALID_PTR) g_sessions.findByPlayer(p_player) else null;
    const report = safety.handlePreTradeSwitchback(
        is_lod,
        maybe_sess,
        g_config.max_pages,
        &g_txn_scratch,
        &g_ext_hooks,
        LiveEngineAdapter{},
        LiveStoreAdapter{},
        LiveAuditSink{},
    );
    return if (report.outcome.allowsTrade()) 1 else 0;
}

export fn onHardcoreDeathSave(p_game: usize, p_player: usize) callconv(.c) void {
    if (!g_config.enabled) return;
    const is_lod = d2.isGameExpansion(p_game);
    const maybe_sess = if (is_lod and p_player > d2.MIN_VALID_PTR)
        (g_sessions.findByPlayer(p_player) orelse ensurePlayerSession(p_game, p_player, 0))
    else
        null;
    _ = safety.handleHardcoreDeath(
        is_lod,
        maybe_sess,
        safety.LiveArchiveStore{ .client = &g_wire_client },
        LiveAuditSink{},
    );
}

export fn onBeforeSavePlayer(p_game: usize, p_player: usize) callconv(.c) i32 {
    if (!g_config.enabled or p_player <= d2.MIN_VALID_PTR) return 0;
    if (!d2.isGameExpansion(p_game)) return 0;
    const sess = g_sessions.findByPlayer(p_player) orelse return 0;
    if (sess.in_internal_save) return 0;
    // Skip Sidecar writeback after HC death archive or live HC death so archived/dead
    // owners are never written; .d2s serialization below still substitutes pure base_page_cache.
    if (sess.hc_archived or safety.isLiveHardcoreDead(p_player, sess.mode_scope.isHardcore())) return 0;
    if (!sess.isOnExtendedPage()) return 0;

    return switch (swap_txn.beginSaveHookFlush(
        sess,
        &g_txn_scratch,
        &g_ext_hooks,
        LiveEngineAdapter{},
        LiveStoreAdapter{},
    )) {
        .noop, .committed_pre => 0,
        .defer_post_d2s => {
            sess.pre_save_unchanged_counter = d2.readSaveUnchangedCounter();
            return 1;
        },
        .fault => |res| {
            if (safety.classifyTxnFault(res)) |fault| {
                logSessionEvent(fault.level, fault.event, sess, sess.current_page, sess.current_page, fault.detail);
            } else {
                logSessionEvent(.err, safety.EVENT_SIDECAR_ERR, sess, sess.current_page, sess.current_page, "save_hook_pre_flush_failed");
            }
            return 0;
        },
    };
}

export fn onAfterSavePlayer(p_game: usize, p_player: usize, save_ret: i32, deferred_commit: i32) callconv(.c) void {
    if (deferred_commit == 0) return;
    if (!g_config.enabled or p_player <= d2.MIN_VALID_PTR) return;
    if (!d2.isGameExpansion(p_game)) return;
    const sess = g_sessions.findByPlayer(p_player) orelse return;
    if (sess.in_internal_save) return;
    if (sess.hc_archived or safety.isLiveHardcoreDead(p_player, sess.mode_scope.isHardcore())) return;

    const d2s_ok = d2.isSavePlayerSuccess(
        @bitCast(save_ret),
        sess.pre_save_unchanged_counter,
        d2.readSaveUnchangedCounter(),
    );
    const res = swap_txn.finishSaveHookFlush(
        sess,
        d2s_ok,
        &g_txn_scratch,
        &g_ext_hooks,
        LiveEngineAdapter{},
        LiveStoreAdapter{},
    );
    if (res != .ok) {
        if (safety.classifyTxnFault(res)) |fault| {
            logSessionEvent(fault.level, fault.event, sess, sess.current_page, sess.current_page, fault.detail);
        } else {
            logSessionEvent(.err, safety.EVENT_SIDECAR_ERR, sess, sess.current_page, sess.current_page, "save_hook_post_flush_failed");
        }
    }
}

/// Filter invoked from `Hook_SaveWriteSingleItem (0x005319E6 -> 0x005316D0)`.
/// Verifies item ownership via `ItemData + 0x5C (pOwnerInventory)` against `player->pInventory`
/// (verified in Game.exe 1.14d @ `0x0063AB1F..0x0063AB25` and `0x0063C1CE`) so mercenary,
/// corpse, and iron-golem inventories are never affected.
export fn shouldSkipItemInD2sSave(p_player: usize, p_item: usize) callconv(.c) i32 {
    if (!g_config.enabled or p_player <= d2.MIN_VALID_PTR or p_item <= d2.MIN_VALID_PTR) return 0;
    const sess = g_sessions.findByPlayer(p_player) orelse return 0;

    const player: *const d2.UnitAny = @ptrFromInt(p_player);
    const player_inv = player.pInventory orelse return 0;

    const item: *const d2.UnitAny = @ptrFromInt(p_item);
    const idata = d2.getItemDataConst(item) orelse return 0;
    const owner_inv = idata.pOwnerInventory orelse return 0;
    if (owner_inv != player_inv) return 0;

    if (!d2.isStashItemUnit(item)) return 0;

    // On Extended Page: skip ALL live stash items (equipment + tokens) so base_page_cache substitutes cleanly
    if (sess.isOnExtendedPage()) return 1;

    // On Base Page: skip ONLY page-turn tokens so .d2s remains 100% pure
    if (g_ext_hooks.is_token_item(p_item)) return 1;

    return 0;
}

export fn onAfterWritePlayerItems(
    p_player: usize,
    p_inventory: usize,
    p_out_buf: usize,
    n_max_len: u32,
    written: i32,
) callconv(.c) i32 {
    if (written < 4 or !g_config.enabled or p_player <= d2.MIN_VALID_PTR or p_out_buf <= d2.MIN_VALID_PTR) {
        return written;
    }
    const sess = g_sessions.findByPlayer(p_player) orelse return written;
    if (!sess.isOnExtendedPage() or !sess.base_page_cache.valid) return written;

    const player: *const d2.UnitAny = @ptrFromInt(p_player);
    const player_inv = player.pInventory orelse return written;
    if (@intFromPtr(player_inv) != p_inventory) return written;

    const out_ptr: [*]u8 = @ptrFromInt(p_out_buf);
    const new_len = swap_txn.spliceBasePageIntoD2sStream(
        out_ptr[0..@intCast(n_max_len)],
        @intCast(written),
        &sess.base_page_cache,
    ) orelse {
        // Fail-Closed: NEVER allow an empty Page 1 to be written into .d2s on splice failure!
        logSessionEvent(.err, "D2S_SPLICE_ERR", sess, sess.current_page, 1, "base_page_splice_failed");
        return -1;
    };

    return @intCast(new_len);
}

/// Post-Hook cleanup executed AFTER `ClientLeave (0x00539DA0)` returns (so `0x00539E03 SavePlayer`
/// sees live session, `base_page_cache`, and `TokenRegistry`).
/// `EDX` of `ClientLeave` is scalar `dwClientId` (`D2ClientStrc + 0x00`), NOT a `D2ClientStrc*`.
export fn onClientLeavePost(_: usize, dw_client_id: u32) callconv(.c) void {
    if (dw_client_id == 0) return;
    for (&g_sessions.slots) |*slot| {
        if (slot.in_use and slot.dw_client_id == dw_client_id) {
            token.clearSessionTokens(slot);
        }
    }
    _ = g_sessions.removeByClientId(dw_client_id);
}

/// Post-Hook cleanup executed AFTER `GameCleanup (0x0052E770)` returns.
/// `ECX` of `GameCleanup` is `dwGameHashKey` (`D2GameStrc + 0x00`, verified @ `0x0052E680`),
/// with `wGameId` (`D2GameStrc + 0x28`, verified @ `0x0052E811`) fallback when hash key is zero.
export fn onGameCleanupPost(dw_game_key: u32) callconv(.c) void {
    if (dw_game_key == 0) return;
    var matched_by_hash = false;
    for (&g_sessions.slots) |*slot| {
        if (slot.in_use and slot.dw_game_hash_key == dw_game_key) {
            token.clearSessionTokens(slot);
            matched_by_hash = true;
        }
    }
    if (matched_by_hash) {
        _ = g_sessions.removeByGameHashKey(dw_game_key);
        return;
    }
    if (dw_game_key <= std.math.maxInt(u16)) {
        const w_id: u16 = @intCast(dw_game_key);
        for (&g_sessions.slots) |*slot| {
            if (slot.in_use and slot.w_game_id == w_id) {
                token.clearSessionTokens(slot);
            }
        }
        _ = g_sessions.removeByGameId(w_id);
    }
}

// ============================================================================
// Naked Assembly Trampolines (100% ABI-verified against Game.exe 1.14d)
// ============================================================================

/// 0x00539804: `call 0x005345A0` (`SAVE_LoadCharacter`, ECX=pGame, EDX=pClient, 6 stack args, ret 24)
pub export fn Hook_SaveLoadChar() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\pushl %%ecx
        \\pushl %%edx
        \\pushl 28(%%ebp)
        \\pushl 24(%%ebp)
        \\pushl 20(%%ebp)
        \\pushl 16(%%ebp)
        \\pushl 12(%%ebp)
        \\pushl 8(%%ebp)
        \\call *_prev_save_load_char
        \\testl %%eax, %%eax
        \\jnz .Lskip_load
        \\pushl %%eax
        \\pushl -8(%%ebp)
        \\pushl -4(%%ebp)
        \\call %[cb:P]
        \\addl $8, %%esp
        \\popl %%eax
        \\.Lskip_load:
        \\movl %%ebp, %%esp
        \\popl %%ebp
        \\ret $24
        :
        : [cb] "X" (&onPlayerLoaded),
    );
}

/// 0x00732D98: `.data` slot -> `STASH_Open` (`0x00564CD0`, ECX=pObjectInteractEvent, ret 0)
pub export fn Hook_StashOpen() callconv(.naked) void {
    asm volatile (
        \\pushl %%ecx
        \\call *_prev_stash_open
        \\popl %%ecx
        \\pushl %%eax
        \\pushl %%ecx
        \\call %[cb:P]
        \\addl $4, %%esp
        \\popl %%eax
        \\ret
        :
        : [cb] "X" (&onStashOpen),
    );
}

/// 0x00554190: `SUNIT_ClearInteract` (__stdcall pPlayer, 6B stolen: `55 8B EC 8B 45 08`)
pub export fn Hook_ClearInteract() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 40(%%esp)
        \\call %[cb:P]
        \\addl $4, %%esp
        \\popfl
        \\popal
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\movl 8(%%ebp), %%eax
        \\pushl %[resume_addr]
        \\ret
        :
        : [cb] "X" (&onClearInteract),
          [resume_addr] "i" (d2.ADDR_SUNIT_CLEAR_INTERACT_RESUME),
    );
}

/// 0x006E0DC0: `.data` packet slot -> C2S 0x15 (`__fastcall(pGame, pPlayer, pPacket, nLen)`, ret 8)
pub export fn Hook_Packet0x15() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)
        \\pushl 44(%%esp)
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[cb:P]
        \\addl $16, %%esp
        \\testl %%eax, %%eax
        \\jnz .Lconsumed
        \\popfl
        \\popal
        \\jmp *_prev_packet_0x15
        \\.Lconsumed:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [cb] "X" (&onPacket0x15),
    );
}

/// 0x006E0DD8: `.data` packet slot -> C2S 0x18 (`__fastcall(pGame, pPlayer, pPacket, nLen)`, ret 8)
pub export fn Hook_Packet0x18() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)
        \\pushl 44(%%esp)
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[cb:P]
        \\addl $16, %%esp
        \\testl %%eax, %%eax
        \\jnz .Lconsumed_18
        \\popfl
        \\popal
        \\jmp *_prev_packet_0x18
        \\.Lconsumed_18:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [cb] "X" (&onPacket0x18),
    );
}

/// 0x006E0DE0: `.data` packet slot -> C2S 0x19 (`__fastcall(pGame, pPlayer, pPacket, nLen)`, ret 8)
pub export fn Hook_Packet0x19() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)
        \\pushl 44(%%esp)
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[cb:P]
        \\addl $16, %%esp
        \\testl %%eax, %%eax
        \\jnz .Lconsumed_19
        \\popfl
        \\popal
        \\jmp *_prev_packet_0x19
        \\.Lconsumed_19:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [cb] "X" (&onPacket0x19),
    );
}

/// 0x006E0E10: `.data` packet slot -> C2S 0x1F (`__fastcall(pGame, pPlayer, pPacket, nLen)`, ret 8)
pub export fn Hook_Packet0x1F() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)
        \\pushl 44(%%esp)
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[cb:P]
        \\addl $16, %%esp
        \\testl %%eax, %%eax
        \\jnz .Lconsumed_1f
        \\popfl
        \\popal
        \\jmp *_prev_packet_0x1F
        \\.Lconsumed_1f:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [cb] "X" (&onPacket0x1F),
    );
}

/// 0x00566B30: Trade Snapshot Entry (MSVC LTCG: EDI=pGame, EBX=pPlayer, 0 stack args, returns AL)
/// Stolen 5B: `55 8B EC 51 53` (`push ebp; mov ebp, esp; push ecx; push ebx`)
pub export fn Hook_TradeSnapshot() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl %%ebx
        \\pushl %%edi
        \\call %[cb:P]
        \\addl $8, %%esp
        \\testl %%eax, %%eax
        \\jz .Ltrade_blocked
        \\popfl
        \\popal
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\pushl %%ecx
        \\pushl %%ebx
        \\pushl %[resume_addr]
        \\ret
        \\.Ltrade_blocked:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret
        :
        : [cb] "X" (&onPreTradeSnapshot),
          [resume_addr] "i" (safety.ADDR_TRADE_SNAPSHOT_RESUME),
    );
}

/// 0x0057FD83: `call 0x00532400` (HC Death Immediate Save, ECX=pGame, EDX=pPlayer, stack=[pClient, 0], ret 8)
pub export fn Hook_HcDeathSave() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[cb:P]
        \\addl $8, %%esp
        \\popfl
        \\popal
        \\jmp *_prev_hc_death_save
        :
        : [cb] "X" (&onHardcoreDeathSave),
    );
}

/// Callable trampoline executing the 6 stolen bytes of `SAVE_SavePlayer (0x00532400)`
/// (`55 8B EC 83 EC 58`) and resuming at `0x00532406` with zero register clobber.
fn Orig_SavePlayer_Trampoline() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\subl $0x58, %%esp
        \\pushl %[resume_addr]
        \\ret
        :
        : [resume_addr] "i" (d2.ADDR_SAVE_SAVE_PLAYER_RESUME),
    );
}

/// 0x00532400: `SAVE_SavePlayer` (ECX=pGame, EDX=pPlayer, stack=[szCharName, bFlag], ret 8)
/// True Pre + Call Original + Post wrapper enforcing ADR-0005 Anti-Dupe-First ordering:
/// - `.sidecar_first` (net withdraw/mixed): Sidecar commits in `onBeforeSavePlayer` BEFORE `.d2s`.
/// - `.d2s_first` (net deposit): original `SAVE_SavePlayer` writes `.d2s` FIRST, then
///   `onAfterSavePlayer` commits Sidecar (only if `EAX != 0`) BEFORE `0x0053A028` releases `charlock`.
pub export fn Hook_SavePlayer() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\pushl %%ecx
        \\pushl %%edx
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[pre_cb:P]
        \\addl $8, %%esp
        \\pushl %%eax
        \\pushl 12(%%ebp)
        \\pushl 8(%%ebp)
        \\movl -8(%%ebp), %%edx
        \\movl -4(%%ebp), %%ecx
        \\call *_prev_save_player
        \\pushl %%eax
        \\pushl -12(%%ebp)
        \\pushl %%eax
        \\pushl -8(%%ebp)
        \\pushl -4(%%ebp)
        \\call %[post_cb:P]
        \\addl $16, %%esp
        \\popl %%eax
        \\movl %%ebp, %%esp
        \\popl %%ebp
        \\ret $8
        :
        : [pre_cb] "X" (&onBeforeSavePlayer),
          [post_cb] "X" (&onAfterSavePlayer),
    );
}

/// 0x00531BF6: `call 0x005317B0` (`SAVE_WriteItems`, ECX=pGame, EDX=pPlayer, 6 stack args, ret 24)
pub export fn Hook_SaveWriteItems() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\pushl %%ecx
        \\pushl %%edx
        \\pushl 28(%%ebp)
        \\pushl 24(%%ebp)
        \\pushl 20(%%ebp)
        \\pushl 16(%%ebp)
        \\pushl 12(%%ebp)
        \\pushl 8(%%ebp)
        \\call *_prev_save_write_items
        \\testl %%eax, %%eax
        \\jle .Lwrite_done
        \\pushl %%eax
        \\pushl 16(%%ebp)
        \\pushl 12(%%ebp)
        \\pushl 8(%%ebp)
        \\pushl -8(%%ebp)
        \\call %[cb:P]
        \\addl $20, %%esp
        \\.Lwrite_done:
        \\movl %%ebp, %%esp
        \\popl %%ebp
        \\ret $24
        :
        : [cb] "X" (&onAfterWritePlayerItems),
    );
}

/// 0x005319E6: `call 0x005316D0` (`SAVE_WriteSingleItem`, ECX=pGame, EDX=pPlayer, 6 stack args, ret 24)
/// Stack at entry: `[esp+0]=retAddr`, `[esp+4]=pItem`. After pushing ECX+EDX, `[esp+12]=pItem`.
pub export fn Hook_SaveWriteSingleItem() callconv(.naked) void {
    asm volatile (
        \\pushl %%ecx
        \\pushl %%edx
        \\pushl 12(%%esp)
        \\pushl %%edx
        \\call %[cb:P]
        \\addl $8, %%esp
        \\popl %%edx
        \\popl %%ecx
        \\testl %%eax, %%eax
        \\jz .Lpass_item
        \\xorl %%eax, %%eax
        \\ret $24
        \\.Lpass_item:
        \\jmp *_prev_save_write_single
        :
        : [cb] "X" (&shouldSkipItemInD2sSave),
    );
}

/// Callable trampoline executing the 6 stolen bytes of `ClientLeave (0x00539DA0)`
/// (`55 8B EC 83 EC 28`) and resuming at `0x00539DA6` with zero register clobber.
fn Orig_ClientLeave_Trampoline() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\subl $0x28, %%esp
        \\pushl %[resume_addr]
        \\ret
        :
        : [resume_addr] "i" (d2.ADDR_CLIENT_LEAVE_RESUME),
    );
}

/// 0x00539DA0: `ClientLeave` (ECX=pGame, EDX=dwClientId, stack=[bSave], ret 4)
/// Post-Hook wrapper: runs original `ClientLeave` (including `0x00539E03 SavePlayer`) FIRST,
/// then cleans session & token registry after exit-save completes!
pub export fn Hook_ClientLeave() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\pushl %%edx
        \\pushl %%ecx
        \\pushl 8(%%ebp)
        \\call %[orig_fn:P]
        \\pushl %%eax
        \\pushl -4(%%ebp)
        \\pushl -8(%%ebp)
        \\call %[post_cb:P]
        \\addl $8, %%esp
        \\popl %%eax
        \\movl %%ebp, %%esp
        \\popl %%ebp
        \\ret $4
        :
        : [orig_fn] "X" (&Orig_ClientLeave_Trampoline),
          [post_cb] "X" (&onClientLeavePost),
    );
}

/// Callable trampoline executing the 8 stolen bytes of `GameCleanup (0x0052E770)`
/// (`53 56 8B 35 38 3D 88 00`) and resuming at `0x0052E778` with zero register clobber.
fn Orig_GameCleanup_Trampoline() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebx
        \\pushl %%esi
        \\movl 0x00883D38, %%esi
        \\pushl %[resume_addr]
        \\ret
        :
        : [resume_addr] "i" (d2.ADDR_GAME_CLEANUP_RESUME),
    );
}

/// 0x0052E770: `GameCleanup` (ECX=dwGameHashKey, 0 stack args, ret 0)
/// Post-Hook wrapper: runs original `GameCleanup` FIRST, then reaps any remaining game sessions.
pub export fn Hook_GameCleanup() callconv(.naked) void {
    asm volatile (
        \\pushl %%ebp
        \\movl %%esp, %%ebp
        \\pushl %%ecx
        \\call %[orig_fn:P]
        \\pushl %%eax
        \\pushl -4(%%ebp)
        \\call %[post_cb:P]
        \\addl $4, %%esp
        \\popl %%eax
        \\movl %%ebp, %%esp
        \\popl %%ebp
        \\ret
        :
        : [orig_fn] "X" (&Orig_GameCleanup_Trampoline),
          [post_cb] "X" (&onGameCleanupPost),
    );
}

// ============================================================================
// DllMain (1.14d Pre-Check + Atomic 14-Hook Install / Rollback + Safe Detach)
// ============================================================================

fn logHookInstall(name: []const u8, status: patcher.InstallStatus) bool {
    const ok = status.isOk();
    logger.logAudit(.{
        .level = if (ok) .info else .err,
        .event = if (ok) "HOOK_OK" else "HOOK_FAIL",
        .gs_id = g_config.gsId(),
        .detail = name,
    });
    return ok;
}

/// Uninstall all 14 hooks in strict reverse install order (idempotent; skips unowned hooks).
fn uninstallAllHooks(mem: Win32Memory) void {
    // Phase B reverse (.data slots)
    _ = h_packet_0x1F.uninstall(mem);
    _ = h_packet_0x19.uninstall(mem);
    _ = h_packet_0x18.uninstall(mem);
    _ = h_packet_0x15.uninstall(mem);
    _ = h_stash_open.uninstall(mem);
    // Phase A reverse (call-sites & inline detours)
    _ = h_hc_death_save.uninstall(mem);
    _ = h_save_write_single.uninstall(mem);
    _ = h_save_write_items.uninstall(mem);
    _ = h_save_load_char.uninstall(mem);
    _ = h_game_cleanup.uninstall(mem);
    _ = h_client_leave.uninstall(mem);
    _ = h_trade_snapshot.uninstall(mem);
    _ = h_save_player.uninstall(mem);
    _ = h_clear_interact.uninstall(mem);
}

/// Verify read-only 1.14d `Game.exe` code signatures BEFORE touching any `.text` or `.data` byte.
/// Note: upstream `d2gs.dll` (`srvtrace`) may pre-hook `SAVE_SavePlayer (0x00532400)` with a
/// 6-byte `E9 rel32 90` detour; accept chainable `E9 rel32 90` there while verifying the
/// untouched 1.14d body bytes at `0x00532406` (`A1 E0 9D 74 00`).
fn verify114dSignatures(mem: Win32Memory) bool {
    const save_player_body_sig = [5]u8{ 0xA1, 0xE0, 0x9D, 0x74, 0x00 };
    return patcher.verifyBytes(mem, h_clear_interact.site, &h_clear_interact.expected_orig) and
        h_save_player.matchesSignature(mem) and
        patcher.verifyBytes(mem, d2.ADDR_SAVE_SAVE_PLAYER_RESUME, &save_player_body_sig) and
        patcher.verifyBytes(mem, h_trade_snapshot.site, &h_trade_snapshot.expected_orig) and
        patcher.verifyBytes(mem, h_client_leave.site, &h_client_leave.expected_orig) and
        patcher.verifyBytes(mem, h_game_cleanup.site, &h_game_cleanup.expected_orig);
}

/// Atomically install all 14 hooks (Phase A: 9 code hooks verifying 1.14d Game.exe FIRST,
/// Phase B: 5 `.data` table hooks). On ANY failure, immediately rolls back all previously
/// installed hooks in reverse order and leaves the plugin inactive (Fail-Open).
fn installAllHooksAtomic(mem: Win32Memory) bool {
    if (!verify114dSignatures(mem)) {
        logger.logAudit(.{
            .level = .err,
            .event = "HOOK_ROLLBACK",
            .gs_id = g_config.gsId(),
            .detail = "non_114d_signature_mismatch",
        });
        return false;
    }

    const failed_name: ?[]const u8 = blk: {
        // Phase A: exact-prologue InlineDetourHooks & CallSiteHooks (code section)
        if (!logHookInstall("clear_interact", h_clear_interact.install(mem, @intCast(@intFromPtr(&Hook_ClearInteract))))) break :blk "clear_interact";
        if (!logHookInstall("save_player", h_save_player.installChained(
            mem,
            @intCast(@intFromPtr(&Hook_SavePlayer)),
            @intFromPtr(&Orig_SavePlayer_Trampoline),
            &prev_save_player,
        ))) break :blk "save_player";
        if (h_save_player.prev_target != 0) {
            var chain_buf: [64]u8 = undefined;
            const chain_msg = std.fmt.bufPrint(&chain_buf, "save_player_chained=0x{X:0>8}", .{h_save_player.prev_target}) catch "save_player_chained";
            logger.logAudit(.{
                .level = .info,
                .event = "HOOK_CHAINED",
                .gs_id = g_config.gsId(),
                .detail = chain_msg,
            });
        }
        if (!logHookInstall("trade_snapshot", h_trade_snapshot.install(mem, @intCast(@intFromPtr(&Hook_TradeSnapshot))))) break :blk "trade_snapshot";
        if (!logHookInstall("client_leave", h_client_leave.install(mem, @intCast(@intFromPtr(&Hook_ClientLeave))))) break :blk "client_leave";
        if (!logHookInstall("game_cleanup", h_game_cleanup.install(mem, @intCast(@intFromPtr(&Hook_GameCleanup))))) break :blk "game_cleanup";
        if (!logHookInstall("save_load_char", h_save_load_char.install(mem, @intCast(@intFromPtr(&Hook_SaveLoadChar)), &prev_save_load_char))) break :blk "save_load_char";
        if (!logHookInstall("save_write_items", h_save_write_items.install(mem, @intCast(@intFromPtr(&Hook_SaveWriteItems)), &prev_save_write_items))) break :blk "save_write_items";
        if (!logHookInstall("save_write_single", h_save_write_single.install(mem, @intCast(@intFromPtr(&Hook_SaveWriteSingleItem)), &prev_save_write_single))) break :blk "save_write_single";
        if (!logHookInstall("hc_death_save", h_hc_death_save.install(mem, @intCast(@intFromPtr(&Hook_HcDeathSave)), &prev_hc_death_save))) break :blk "hc_death_save";

        // Phase B: .data table DataSlotHooks (only after all 9 code hooks verified 1.14d)
        if (!logHookInstall("stash_open", h_stash_open.install(mem, @intCast(@intFromPtr(&Hook_StashOpen)), &prev_stash_open))) break :blk "stash_open";
        if (!logHookInstall("packet_0x15", h_packet_0x15.install(mem, @intCast(@intFromPtr(&Hook_Packet0x15)), &prev_packet_0x15))) break :blk "packet_0x15";
        if (!logHookInstall("packet_0x18", h_packet_0x18.install(mem, @intCast(@intFromPtr(&Hook_Packet0x18)), &prev_packet_0x18))) break :blk "packet_0x18";
        if (!logHookInstall("packet_0x19", h_packet_0x19.install(mem, @intCast(@intFromPtr(&Hook_Packet0x19)), &prev_packet_0x19))) break :blk "packet_0x19";
        if (!logHookInstall("packet_0x1F", h_packet_0x1F.install(mem, @intCast(@intFromPtr(&Hook_Packet0x1F)), &prev_packet_0x1F))) break :blk "packet_0x1F";
        break :blk null;
    };

    if (failed_name) |name| {
        uninstallAllHooks(mem);
        logger.logAudit(.{
            .level = .err,
            .event = "HOOK_ROLLBACK",
            .gs_id = g_config.gsId(),
            .detail = name,
        });
        return false;
    }

    return true;
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: ?*anyopaque) callconv(.winapi) win.BOOL {
    const mem = Win32Memory{};

    if (reason == DLL_PROCESS_ATTACH) {
        _ = DisableThreadLibraryCalls(hinst);
        logger.initLock();

        // Freeze read-only configuration once at startup
        g_config = config.Config.load();
        var sum_buf: [256]u8 = undefined;
        logger.logAudit(.{
            .level = .info,
            .event = "STARTUP_CFG",
            .gs_id = g_config.gsId(),
            .detail = g_config.formatSummary(&sum_buf),
        });

        if (!g_config.enabled) {
            logger.logAudit(.{
                .level = .info,
                .event = "DISABLED",
                .gs_id = g_config.gsId(),
                .detail = "plugin_disabled_by_config",
            });
            return .TRUE;
        }

        // Only initialize CRITICAL_SECTION under loader lock; WSAStartup is deferred lazily
        // to the first Sidecar RPC outside DllMain.
        _ = g_wire_client.init(g_config);

        // Attach Wave 2 page-turn token & anti-dupe safety modules to core seam
        token.setTokensEnabled(g_config.enable_tokens);
        g_ext_hooks.is_token_item = &token.isTokenItem;
        g_ext_hooks.inject_tokens = &token.injectTokens;
        g_ext_hooks.remove_tokens = &token.removeTokens;
        safety.attachSafetyHooks(&g_ext_hooks);

        if (installAllHooksAtomic(mem)) {
            g_hooks_active = true;
        } else {
            // Fail-Open: keep Game.exe running cleanly with zero partial hooks
            g_hooks_active = false;
            g_config.enabled = false;
        }
    } else if (reason == DLL_PROCESS_DETACH and reserved == null) {
        if (g_hooks_active) {
            uninstallAllHooks(mem);
            g_hooks_active = false;
        }

        token.clearAllTokens();
        g_wire_client.deinit();
        logger.logAudit(.{
            .level = .info,
            .event = "DETACHED",
            .gs_id = g_config.gsId(),
            .detail = "hooks_restored",
        });
        logger.closeLog();
    }

    return .TRUE;
}
