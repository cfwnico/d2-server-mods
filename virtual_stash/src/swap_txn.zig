const std = @import("std");
const envelope = @import("envelope.zig");
const session = @import("session.zig");

pub const CommitOrder = enum {
    /// Net deposit into extended page (.d2s shrinks, PG grows):
    /// Flush `.d2s` FIRST, then `COMMIT_SWAP` to Sidecar/PG.
    d2s_first,
    /// Net withdraw from extended page or mixed/in-place mutation (PG shrinks/mutates):
    /// `COMMIT_SWAP` to Sidecar/PG FIRST, then flush `.d2s`.
    sidecar_first,
};

pub const TxnResult = enum {
    ok,
    noop_same_page,
    blocked_by_guard,
    invalid_target_page,
    serialize_failed,
    d2s_flush_failed,
    sidecar_err,
    cas_conflict,
    envelope_corrupt,
    deser_rolled_back,
    deser_rollback_failed,
};

pub const StoreError = error{
    VersionConflict,
    SidecarUnavailable,
};

pub const StorePageReply = struct {
    owner_version: u64,
    payload: []const u8,
};

/// Clean extension seam reserved for Wave 2 (`token.zig` & `safety.zig`).
/// Ticket 2 uses safe default implementations so core flows work standalone.
pub const ExtensionHooks = struct {
    /// [token.zig] Returns true if `p_item` is a virtual stash page-turn token.
    /// Excluded from D2VS serialization, `.d2s` base-page saves, and swap unload snapshots.
    is_token_item: *const fn (p_item: usize) bool = defaultIsTokenItem,

    /// [token.zig] Injects page-turn tokens after opening stash or loading a page.
    inject_tokens: *const fn (p_game: usize, p_player: usize, sess: *session.PlayerSession, max_pages: u8) void = defaultNoopInject,

    /// [token.zig] Removes live page-turn tokens before Phase 1 unload.
    remove_tokens: *const fn (p_game: usize, p_player: usize, sess: *session.PlayerSession) void = defaultNoopRemove,

    /// [safety.zig] Determines Anti-Dupe-First commit order when persisting a dirty extended page.
    decide_commit_order: *const fn (before: session.PageSnapshotMeta, after: session.PageSnapshotMeta) CommitOrder = defaultDecideCommitOrder,

    /// [safety.zig] Pre-swap guard (e.g., HC dead check, trade/state lock).
    /// Returns null when swap is permitted, or an error banner string to reject Fail-Closed.
    can_swap_page: *const fn (p_game: usize, p_player: usize, sess: *const session.PlayerSession, target_page: u8) ?[]const u8 = defaultCanSwapPage,
};

fn defaultIsTokenItem(_: usize) bool {
    return false;
}

fn defaultNoopInject(_: usize, _: usize, _: *session.PlayerSession, _: u8) void {}

fn defaultNoopRemove(_: usize, _: usize, _: *session.PlayerSession) void {}

/// ADR-0005 Anti-Dupe-First asymmetric commit ordering:
/// - Net deposit into extended page (`after.item_count > before.item_count`): flush `.d2s` first.
/// - Net withdraw or mixed mutation: commit Sidecar/PG first.
pub fn defaultDecideCommitOrder(before: session.PageSnapshotMeta, after: session.PageSnapshotMeta) CommitOrder {
    if (after.item_count > before.item_count) {
        return .d2s_first;
    }
    return .sidecar_first;
}

fn defaultCanSwapPage(_: usize, _: usize, sess: *const session.PlayerSession, _: u8) ?[]const u8 {
    if (sess.hc_archived) return "[Stash] Hardcore stash archived.";
    return null;
}

/// Pure host-testable `.d2s` transparent base-page splice helper.
/// Appends raw `"JM..."` item groups from `base_page_cache` onto the buffer produced
/// by `SAVE_WriteItems` (after live extended-page items were skipped) and updates `wCount`.
pub fn spliceBasePageIntoD2sStream(
    out_buf: []u8,
    written: usize,
    cache: *const session.BasePageCache,
) ?usize {
    if (!cache.valid) return written;
    if (written < 4 or written > out_buf.len) return null;
    if (out_buf[0] != 'J' or out_buf[1] != 'M') return null;

    var raw_total: usize = 0;
    var count_it = cache.groupIterator();
    var grp_count: u16 = 0;
    while (count_it.next()) |grp| {
        raw_total += grp.len;
        grp_count += 1;
    }
    if (grp_count != cache.item_count) return null;
    if (written + raw_total > out_buf.len) return null;

    var cursor = written;
    var copy_it = cache.groupIterator();
    while (copy_it.next()) |grp| {
        @memcpy(out_buf[cursor .. cursor + grp.len], grp);
        cursor += grp.len;
    }

    const old_count = std.mem.readInt(u16, out_buf[2..4], .little);
    const new_count: u32 = @as(u32, old_count) + @as(u32, cache.item_count);
    if (new_count > std.math.maxInt(u16)) return null;
    std.mem.writeInt(u16, out_buf[2..4], @intCast(new_count), .little);
    return cursor;
}

/// Scratch workspace passed by caller (allocated statically in `.bss` on 32-bit DLL
/// or heap in host tests to keep stack frames tiny).
pub const TxnScratch = struct {
    leave_envelope_buf: [envelope.MAX_ENVELOPE_SIZE]u8 = undefined,
    target_envelope_buf: [envelope.MAX_ENVELOPE_SIZE]u8 = undefined,
};

/// Flush `.d2s` safely with reentrancy guard so `SAVE_SavePlayer` hook does not recurse.
pub fn flushD2sGuarded(sess: *session.PlayerSession, engine: anytype) bool {
    if (sess.in_internal_save) return true;
    sess.in_internal_save = true;
    defer sess.in_internal_save = false;
    return engine.flushD2s(sess.p_game, sess.p_player);
}

/// Flush dirty extended page on stash close (keeping `sess.current_page` unchanged!)
/// or on `SAVE_SavePlayer` hook entry before `.d2s` serialization runs.
pub fn flushExtendedPage(
    sess: *session.PlayerSession,
    scratch: *TxnScratch,
    hooks: *const ExtensionHooks,
    engine: anytype,
    store: anytype,
    also_flush_d2s: bool,
) TxnResult {
    if (!sess.isOnExtendedPage()) return .ok;
    if (sess.hc_archived) return .blocked_by_guard;

    // Serialize current live stash items (excluding tokens)
    const serialized = engine.serializeLiveStash(
        sess.p_game,
        sess.p_player,
        hooks.is_token_item,
        &scratch.leave_envelope_buf,
    ) orelse return .serialize_failed;

    const cur_parsed = envelope.validateAndParse(serialized) catch return .serialize_failed;
    const after_meta = session.PageSnapshotMeta{
        .item_count = cur_parsed.header.item_count,
        .body_len = cur_parsed.header.payload_len,
        .fingerprint = envelope.computeBodyFingerprint(cur_parsed.body),
    };

    const changed = sess.dirty or
        after_meta.item_count != sess.enter_snapshot.item_count or
        after_meta.body_len != sess.enter_snapshot.body_len or
        after_meta.fingerprint != sess.enter_snapshot.fingerprint;

    if (!changed) return .ok;

    const order = hooks.decide_commit_order(sess.enter_snapshot, after_meta);

    if (also_flush_d2s and order == .d2s_first) {
        if (!flushD2sGuarded(sess, engine)) return .d2s_flush_failed;
    }

    const reply = store.commitSwap(
        sess.account(),
        sess.charName(),
        sess.modeScopeStr(),
        sess.owner_version,
        sess.current_page,
        serialized,
        0, // target_page = 0 (persist only, stay on current page)
        &scratch.target_envelope_buf,
    ) catch |err| switch (err) {
        StoreError.VersionConflict => return .cas_conflict,
        StoreError.SidecarUnavailable => return .sidecar_err,
    };

    sess.owner_version = reply.owner_version;
    sess.enter_snapshot = after_meta;
    sess.dirty = false;

    if (also_flush_d2s and order == .sidecar_first) {
        if (!flushD2sGuarded(sess, engine)) return .d2s_flush_failed;
    }

    return .ok;
}

/// Outcome of the Pre-Save phase inside `Hook_SavePlayer (0x00532400)`.
pub const SaveHookPreOutcome = union(enum) {
    /// No extended-page changes to persist.
    noop,
    /// Net withdraw or mixed mutation (`.sidecar_first`): Sidecar committed BEFORE `.d2s` write.
    committed_pre,
    /// Net deposit (`.d2s_first`): let original `SAVE_SavePlayer` write `.d2s` FIRST,
    /// then call `finishSaveHookFlush` in the Post-Save phase before `charlock` release.
    defer_post_d2s,
    /// Pre-save serialization or Sidecar commit failed.
    fault: TxnResult,
};

/// Pre-Save coordinator for `Hook_SavePlayer (0x00532400)` implementing ADR-0005 Anti-Dupe-First:
/// - Net withdraw / mixed mutation (`.sidecar_first`): commits Sidecar BEFORE `.d2s` writes.
/// - Net deposit (`.d2s_first`): returns `.defer_post_d2s` so original `SAVE_SavePlayer` writes `.d2s`
///   FIRST, and Post-Save commits Sidecar only if `.d2s` succeeded.
pub fn beginSaveHookFlush(
    sess: *session.PlayerSession,
    scratch: *TxnScratch,
    hooks: *const ExtensionHooks,
    engine: anytype,
    store: anytype,
) SaveHookPreOutcome {
    if (!sess.isOnExtendedPage()) return .noop;
    if (sess.hc_archived) return .{ .fault = .blocked_by_guard };

    const serialized = engine.serializeLiveStash(
        sess.p_game,
        sess.p_player,
        hooks.is_token_item,
        &scratch.leave_envelope_buf,
    ) orelse return .{ .fault = .serialize_failed };

    const cur_parsed = envelope.validateAndParse(serialized) catch return .{ .fault = .serialize_failed };
    const after_meta = session.PageSnapshotMeta{
        .item_count = cur_parsed.header.item_count,
        .body_len = cur_parsed.header.payload_len,
        .fingerprint = envelope.computeBodyFingerprint(cur_parsed.body),
    };

    const changed = sess.dirty or
        after_meta.item_count != sess.enter_snapshot.item_count or
        after_meta.body_len != sess.enter_snapshot.body_len or
        after_meta.fingerprint != sess.enter_snapshot.fingerprint;

    if (!changed) return .noop;

    const order = hooks.decide_commit_order(sess.enter_snapshot, after_meta);
    if (order == .d2s_first) {
        return .defer_post_d2s;
    }

    const reply = store.commitSwap(
        sess.account(),
        sess.charName(),
        sess.modeScopeStr(),
        sess.owner_version,
        sess.current_page,
        serialized,
        0,
        &scratch.target_envelope_buf,
    ) catch |err| switch (err) {
        StoreError.VersionConflict => return .{ .fault = .cas_conflict },
        StoreError.SidecarUnavailable => return .{ .fault = .sidecar_err },
    };

    sess.owner_version = reply.owner_version;
    sess.enter_snapshot = after_meta;
    sess.dirty = false;
    return .committed_pre;
}

/// Post-Save coordinator for `Hook_SavePlayer (0x00532400)` completing a deferred `.d2s_first`
/// (net deposit) commit AFTER original `SAVE_SavePlayer` returns and BEFORE `charlock` release.
pub fn finishSaveHookFlush(
    sess: *session.PlayerSession,
    d2s_save_succeeded: bool,
    scratch: *TxnScratch,
    hooks: *const ExtensionHooks,
    engine: anytype,
    store: anytype,
) TxnResult {
    if (!d2s_save_succeeded) return .d2s_flush_failed;
    if (!sess.isOnExtendedPage()) return .ok;
    if (sess.hc_archived) return .blocked_by_guard;

    const serialized = engine.serializeLiveStash(
        sess.p_game,
        sess.p_player,
        hooks.is_token_item,
        &scratch.leave_envelope_buf,
    ) orelse return .serialize_failed;

    const cur_parsed = envelope.validateAndParse(serialized) catch return .serialize_failed;
    const after_meta = session.PageSnapshotMeta{
        .item_count = cur_parsed.header.item_count,
        .body_len = cur_parsed.header.payload_len,
        .fingerprint = envelope.computeBodyFingerprint(cur_parsed.body),
    };

    const reply = store.commitSwap(
        sess.account(),
        sess.charName(),
        sess.modeScopeStr(),
        sess.owner_version,
        sess.current_page,
        serialized,
        0,
        &scratch.target_envelope_buf,
    ) catch |err| switch (err) {
        StoreError.VersionConflict => return .cas_conflict,
        StoreError.SidecarUnavailable => return .sidecar_err,
    };

    sess.owner_version = reply.owner_version;
    sess.enter_snapshot = after_meta;
    sess.dirty = false;
    return .ok;
}

/// Core two-phase zero-crash page swap transaction:
/// - Supports Base(1) -> Ext(P>=2), Ext(P>=2) -> Ext(Q>=2), and Ext(P>=2) -> Base(1).
/// - Validates target `D2VS` envelope completely BEFORE unloading live stash items.
/// - On Phase 2 mid-deserialization failure: unloads half-built items and rebuilds
///   previous page from `leave_envelope_buf` snapshot (database record left untouched).
pub fn executePageSwap(
    sess: *session.PlayerSession,
    target_page: u8,
    max_pages: u8,
    scratch: *TxnScratch,
    hooks: *const ExtensionHooks,
    engine: anytype,
    store: anytype,
    reinject_tokens: bool,
) TxnResult {
    if (target_page < 1 or target_page > max_pages) return .invalid_target_page;
    if (target_page == sess.current_page) return .noop_same_page;

    if (hooks.can_swap_page(sess.p_game, sess.p_player, sess, target_page) != null) {
        return .blocked_by_guard;
    }

    // 1. Snapshot current live stash page into `leave_envelope_buf` (excludes tokens)
    const leave_env_raw = engine.serializeLiveStash(
        sess.p_game,
        sess.p_player,
        hooks.is_token_item,
        &scratch.leave_envelope_buf,
    ) orelse return .serialize_failed;

    const leave_parsed = envelope.validateAndParse(leave_env_raw) catch return .serialize_failed;
    const after_meta = session.PageSnapshotMeta{
        .item_count = leave_parsed.header.item_count,
        .body_len = leave_parsed.header.payload_len,
        .fingerprint = envelope.computeBodyFingerprint(leave_parsed.body),
    };

    // 2. Persistence & Target Fetch (strictly BEFORE any live inventory unload!)
    var target_body: []const u8 = &[_]u8{};
    var target_item_count: u16 = 0;

    if (sess.current_page == 1 and target_page >= 2) {
        // Base(1) -> Ext(P):
        //   a) Update pure base_page_cache
        //   b) Flush .d2s so base page is persisted cleanly
        //   c) Fetch target page from Sidecar and pre-validate D2VS
        if (!sess.base_page_cache.update(leave_parsed.header.item_count, leave_parsed.body)) {
            return .serialize_failed;
        }
        if (!flushD2sGuarded(sess, engine)) return .d2s_flush_failed;

        const reply = store.getPage(
            sess.account(),
            sess.charName(),
            sess.modeScopeStr(),
            target_page,
            &scratch.target_envelope_buf,
        ) catch |err| switch (err) {
            StoreError.VersionConflict => return .cas_conflict,
            StoreError.SidecarUnavailable => return .sidecar_err,
        };

        sess.owner_version = reply.owner_version;
        if (reply.payload.len > 0) {
            const target_parsed = envelope.validateAndParse(reply.payload) catch return .envelope_corrupt;
            target_body = target_parsed.body;
            target_item_count = target_parsed.header.item_count;
        }
    } else if (sess.current_page >= 2 and target_page >= 2) {
        // Ext(P) -> Ext(Q): 1-RTT atomic COMMIT_SWAP with Anti-Dupe-First ordering
        const order = hooks.decide_commit_order(sess.enter_snapshot, after_meta);

        if (order == .d2s_first) {
            if (!flushD2sGuarded(sess, engine)) return .d2s_flush_failed;
        }

        const reply = store.commitSwap(
            sess.account(),
            sess.charName(),
            sess.modeScopeStr(),
            sess.owner_version,
            sess.current_page,
            leave_env_raw,
            target_page,
            &scratch.target_envelope_buf,
        ) catch |err| switch (err) {
            StoreError.VersionConflict => return .cas_conflict,
            StoreError.SidecarUnavailable => return .sidecar_err,
        };

        // Pre-validate target envelope BEFORE touching live inventory!
        if (reply.payload.len > 0) {
            const target_parsed = envelope.validateAndParse(reply.payload) catch {
                // Owner version advanced on server for write_page; keep local version in sync
                sess.owner_version = reply.owner_version;
                return .envelope_corrupt;
            };
            target_body = target_parsed.body;
            target_item_count = target_parsed.header.item_count;
        }
        sess.owner_version = reply.owner_version;

        if (order == .sidecar_first) {
            if (!flushD2sGuarded(sess, engine)) return .d2s_flush_failed;
        }
    } else {
        // Ext(P) -> Base(1): Anti-Dupe-First persist P, then restore pure base_page_cache
        const order = hooks.decide_commit_order(sess.enter_snapshot, after_meta);

        if (order == .d2s_first) {
            if (!flushD2sGuarded(sess, engine)) return .d2s_flush_failed;
        }

        const reply = store.commitSwap(
            sess.account(),
            sess.charName(),
            sess.modeScopeStr(),
            sess.owner_version,
            sess.current_page,
            leave_env_raw,
            0, // target_page = 0 (returning to local base_page_cache)
            &scratch.target_envelope_buf,
        ) catch |err| switch (err) {
            StoreError.VersionConflict => return .cas_conflict,
            StoreError.SidecarUnavailable => return .sidecar_err,
        };
        sess.owner_version = reply.owner_version;

        if (order == .sidecar_first) {
            if (!flushD2sGuarded(sess, engine)) return .d2s_flush_failed;
        }

        if (sess.base_page_cache.valid) {
            target_body = sess.base_page_cache.bodySlice();
            target_item_count = sess.base_page_cache.item_count;
        }
    }

    // 3. Phase 1: Remove tokens + unload live stash items via 0x0055E000 (cursor item untouched!)
    hooks.remove_tokens(sess.p_game, sess.p_player, sess);
    engine.unloadLiveStash(sess.p_game, sess.p_player, hooks.is_token_item);

    // 4. Phase 2: Load target page items silently, then batch-sync S2C 0x9C
    if (!engine.loadStashFromBody(sess.p_game, sess.p_player, target_body, target_item_count)) {
        // Phase 2 failure rollback: wipe half-loaded items and rebuild leaving page from snapshot!
        engine.unloadLiveStash(sess.p_game, sess.p_player, hooks.is_token_item);
        const restored = engine.loadStashFromBody(
            sess.p_game,
            sess.p_player,
            leave_parsed.body,
            leave_parsed.header.item_count,
        );
        if (reinject_tokens) {
            hooks.inject_tokens(sess.p_game, sess.p_player, sess, max_pages);
        }
        return if (restored) .deser_rolled_back else .deser_rollback_failed;
    }

    // 5. Commit session state & optionally re-inject tokens
    sess.current_page = target_page;
    sess.dirty = false;
    sess.enter_snapshot = .{
        .item_count = target_item_count,
        .body_len = @intCast(target_body.len),
        .fingerprint = envelope.computeBodyFingerprint(target_body),
    };

    if (reinject_tokens) {
        hooks.inject_tokens(sess.p_game, sess.p_player, sess, max_pages);
    }

    return .ok;
}

/// Convenience helper for Wave 2 `safety.zig` (e.g., silent return to Page 1 before Trade at 0x00566B30).
pub fn silentReturnToBasePage(
    sess: *session.PlayerSession,
    max_pages: u8,
    scratch: *TxnScratch,
    hooks: *const ExtensionHooks,
    engine: anytype,
    store: anytype,
) TxnResult {
    if (!sess.isOnExtendedPage()) return .noop_same_page;
    return executePageSwap(sess, 1, max_pages, scratch, hooks, engine, store, false);
}

// ============================================================================
// Host Unit Tests (FakeEngine + FakeStore verifying Anti-Dupe, Rollback, .d2s)
// ============================================================================

const OpLog = enum { flush_d2s, sidecar_get, sidecar_commit, unload, load };

const FakeHarness = struct {
    ops: [32]OpLog = undefined,
    op_len: usize = 0,
    live_items: [48][16]u8 = undefined,
    live_count: u16 = 0,
    fail_d2s: bool = false,
    fail_load_once: bool = false,
    fail_cas: bool = false,
    fail_sidecar: bool = false,
    corrupt_target_payload: bool = false,
    server_ver: u64 = 1,
    pages: [51][256]u8 = undefined,
    page_lens: [51]usize = [_]usize{0} ** 51,

    fn record(self: *FakeHarness, op: OpLog) void {
        if (self.op_len < self.ops.len) {
            self.ops[self.op_len] = op;
            self.op_len += 1;
        }
    }

    fn setLiveItems(self: *FakeHarness, count: u16, tag: u8) void {
        self.live_count = count;
        for (0..count) |i| {
            @memset(&self.live_items[i], tag);
            self.live_items[i][0] = 'J';
            self.live_items[i][1] = 'M';
            self.live_items[i][2] = @intCast(i + 1);
        }
    }

    fn seedServerPage(self: *FakeHarness, page_no: u8, count: u16, tag: u8) void {
        var b = envelope.EnvelopeBuilder.init(&self.pages[page_no]) catch unreachable;
        var item: [16]u8 = [_]u8{tag} ** 16;
        item[0] = 'J';
        item[1] = 'M';
        for (0..count) |i| {
            item[2] = @intCast(i + 1);
            b.addItemGroup(&item) catch unreachable;
        }
        const fin = b.finish();
        self.page_lens[page_no] = fin.len;
    }

    // EngineOps interface
    pub fn serializeLiveStash(
        self: *FakeHarness,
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

    pub fn flushD2s(self: *FakeHarness, _: usize, _: usize) bool {
        self.record(.flush_d2s);
        return !self.fail_d2s;
    }

    pub fn unloadLiveStash(self: *FakeHarness, _: usize, _: usize, _: *const fn (usize) bool) void {
        self.record(.unload);
        self.live_count = 0;
    }

    pub fn loadStashFromBody(self: *FakeHarness, _: usize, _: usize, body: []const u8, _: u16) bool {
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

    // StoreOps interface
    pub fn getPage(
        self: *FakeHarness,
        _: []const u8,
        _: []const u8,
        _: []const u8,
        page_no: u8,
        out_buf: []u8,
    ) StoreError!StorePageReply {
        self.record(.sidecar_get);
        if (self.fail_sidecar) return StoreError.SidecarUnavailable;
        const n = self.page_lens[page_no];
        @memcpy(out_buf[0..n], self.pages[page_no][0..n]);
        if (self.corrupt_target_payload and n > 24) {
            out_buf[25] ^= 0xFF;
        }
        return .{ .owner_version = self.server_ver, .payload = out_buf[0..n] };
    }

    pub fn commitSwap(
        self: *FakeHarness,
        _: []const u8,
        _: []const u8,
        _: []const u8,
        expected_ver: u64,
        write_page_no: u8,
        write_payload: []const u8,
        target_page_no: u8,
        out_buf: []u8,
    ) StoreError!StorePageReply {
        self.record(.sidecar_commit);
        if (self.fail_sidecar) return StoreError.SidecarUnavailable;
        if (self.fail_cas or expected_ver != self.server_ver) return StoreError.VersionConflict;

        if (write_page_no >= 2) {
            @memcpy(self.pages[write_page_no][0..write_payload.len], write_payload);
            self.page_lens[write_page_no] = write_payload.len;
        }
        self.server_ver += 1;

        var target_len: usize = 0;
        if (target_page_no >= 2) {
            target_len = self.page_lens[target_page_no];
            @memcpy(out_buf[0..target_len], self.pages[target_page_no][0..target_len]);
            if (self.corrupt_target_payload and target_len > 24) {
                out_buf[25] ^= 0xFF;
            }
        }
        return .{ .owner_version = self.server_ver, .payload = out_buf[0..target_len] };
    }
};

test "Base -> Ext -> Ext -> Base obeys Anti-Dupe-First commit order (net deposit vs net withdraw)" {
    const scratch = try std.testing.allocator.create(TxnScratch);
    defer std.testing.allocator.destroy(scratch);
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};
    sess.in_use = true;
    sess.current_page = 1;
    sess.owner_version = 1;

    var h = FakeHarness{};
    const hooks = ExtensionHooks{};
    h.setLiveItems(2, 0xAA); // 2 items on Base page
    h.seedServerPage(2, 1, 0xBB); // 1 item on Page 2
    h.seedServerPage(3, 3, 0xCC); // 3 items on Page 3

    // 1. Page 1 -> Page 2: caches base page, flushes .d2s, fetches page 2, swaps
    try std.testing.expectEqual(TxnResult.ok, executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true));
    try std.testing.expectEqual(@as(u8, 2), sess.current_page);
    try std.testing.expectEqual(@as(u16, 1), h.live_count);
    try std.testing.expect(sess.base_page_cache.valid);
    try std.testing.expectEqual(@as(u16, 2), sess.base_page_cache.item_count);

    // 2. Net DEPOSIT on Page 2 (1 -> 3 items): MUST flush .d2s BEFORE sidecar commit
    h.op_len = 0;
    h.setLiveItems(3, 0xBB);
    try std.testing.expectEqual(TxnResult.ok, executePageSwap(sess, 3, 10, scratch, &hooks, &h, &h, true));
    try std.testing.expectEqual(@as(u8, 3), sess.current_page);
    try std.testing.expectEqual(OpLog.flush_d2s, h.ops[0]);
    try std.testing.expectEqual(OpLog.sidecar_commit, h.ops[1]);

    // 3. Net WITHDRAW on Page 3 (3 -> 1 item) returning to Page 1: MUST commit Sidecar BEFORE .d2s flush
    h.op_len = 0;
    h.setLiveItems(1, 0xCC);
    try std.testing.expectEqual(TxnResult.ok, executePageSwap(sess, 1, 10, scratch, &hooks, &h, &h, true));
    try std.testing.expectEqual(@as(u8, 1), sess.current_page);
    try std.testing.expectEqual(@as(u16, 2), h.live_count); // restored Page 1's 2 items
    try std.testing.expectEqual(OpLog.sidecar_commit, h.ops[0]);
    try std.testing.expectEqual(OpLog.flush_d2s, h.ops[1]);
}

test "CAS conflict and corrupt target envelope Fail-Closed without unloading live stash" {
    const scratch = try std.testing.allocator.create(TxnScratch);
    defer std.testing.allocator.destroy(scratch);
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};
    sess.in_use = true;
    sess.current_page = 2;
    sess.owner_version = 1;

    var h = FakeHarness{};
    const hooks = ExtensionHooks{};
    h.setLiveItems(4, 0xDD);
    h.seedServerPage(3, 2, 0xEE);

    // CAS conflict aborts before unload
    h.fail_cas = true;
    try std.testing.expectEqual(TxnResult.cas_conflict, executePageSwap(sess, 3, 10, scratch, &hooks, &h, &h, true));
    try std.testing.expectEqual(@as(u8, 2), sess.current_page);
    try std.testing.expectEqual(@as(u16, 4), h.live_count);
    h.fail_cas = false;

    // Corrupt target D2VS fails closed before unload
    h.corrupt_target_payload = true;
    try std.testing.expectEqual(TxnResult.envelope_corrupt, executePageSwap(sess, 3, 10, scratch, &hooks, &h, &h, true));
    try std.testing.expectEqual(@as(u8, 2), sess.current_page);
    try std.testing.expectEqual(@as(u16, 4), h.live_count);
}

test "Phase 2 deserialization failure rolls back to leaving page snapshot" {
    const scratch = try std.testing.allocator.create(TxnScratch);
    defer std.testing.allocator.destroy(scratch);
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};
    sess.in_use = true;
    sess.current_page = 1;
    sess.owner_version = 1;

    var h = FakeHarness{};
    const hooks = ExtensionHooks{};
    h.setLiveItems(3, 0x55);
    h.seedServerPage(2, 2, 0x66);
    h.fail_load_once = true;

    try std.testing.expectEqual(TxnResult.deser_rolled_back, executePageSwap(sess, 2, 10, scratch, &hooks, &h, &h, true));
    try std.testing.expectEqual(@as(u8, 1), sess.current_page);
    try std.testing.expectEqual(@as(u16, 3), h.live_count);
    try std.testing.expectEqual(@as(u8, 0x55), h.live_items[0][3]);
}

test "spliceBasePageIntoD2sStream appends pure JM records and updates wCount" {
    var cache = try std.testing.allocator.create(session.BasePageCache);
    defer std.testing.allocator.destroy(cache);
    cache.* = .{};

    var env_buf: [128]u8 = undefined;
    var b = try envelope.EnvelopeBuilder.init(&env_buf);
    try b.addItemGroup("JM\x11\x22\x33");
    try b.addItemGroup("JM\x44\x55\x66\x77");
    try std.testing.expect(cache.update(2, b.bodySlice()));

    // Simulated SAVE_WriteItems output: "JM", wCount=1, 1 non-stash item "JM\xAA\xBB"
    var d2s_buf: [64]u8 = undefined;
    d2s_buf[0] = 'J';
    d2s_buf[1] = 'M';
    std.mem.writeInt(u16, d2s_buf[2..4], 1, .little);
    @memcpy(d2s_buf[4..8], "JM\xAA\xBB");

    const new_len = spliceBasePageIntoD2sStream(&d2s_buf, 8, cache).?;
    try std.testing.expectEqual(@as(usize, 8 + 5 + 6), new_len);
    try std.testing.expectEqual(@as(u16, 3), std.mem.readInt(u16, d2s_buf[2..4], .little));
    try std.testing.expectEqualSlices(u8, "JM\xAA\xBBJM\x11\x22\x33JM\x44\x55\x66\x77", d2s_buf[4..new_len]);
}

test "beginSaveHookFlush + finishSaveHookFlush enforce true Anti-Dupe commit ordering" {
    const scratch = try std.testing.allocator.create(TxnScratch);
    defer std.testing.allocator.destroy(scratch);
    const sess = try std.testing.allocator.create(session.PlayerSession);
    defer std.testing.allocator.destroy(sess);
    sess.* = .{};
    sess.in_use = true;
    sess.current_page = 2;
    sess.owner_version = 5;

    var h = FakeHarness{};
    h.server_ver = 5;
    const hooks = ExtensionHooks{};

    // Enter page 2 with 2 items
    h.setLiveItems(2, 0x22);
    const init_raw = h.serializeLiveStash(0, 0, hooks.is_token_item, &scratch.leave_envelope_buf).?;
    const init_parsed = try envelope.validateAndParse(init_raw);
    sess.enter_snapshot = .{
        .item_count = init_parsed.header.item_count,
        .body_len = init_parsed.header.payload_len,
        .fingerprint = envelope.computeBodyFingerprint(init_parsed.body),
    };

    // 1. Unchanged page -> noop (zero RPCs)
    h.op_len = 0;
    try std.testing.expectEqual(SaveHookPreOutcome.noop, beginSaveHookFlush(sess, scratch, &hooks, &h, &h));
    try std.testing.expectEqual(@as(usize, 0), h.op_len);

    // 2. Net DEPOSIT (2 -> 4 items): Pre MUST defer Sidecar so original .d2s runs FIRST!
    h.setLiveItems(4, 0x22);
    sess.dirty = true;
    try std.testing.expectEqual(SaveHookPreOutcome.defer_post_d2s, beginSaveHookFlush(sess, scratch, &hooks, &h, &h));
    try std.testing.expectEqual(@as(usize, 0), h.op_len); // Sidecar NOT touched before .d2s!

    // 2a. If original .d2s FAILED, Post aborts without writing Sidecar (Fail-Closed anti-dupe)
    try std.testing.expectEqual(TxnResult.d2s_flush_failed, finishSaveHookFlush(sess, false, scratch, &hooks, &h, &h));
    try std.testing.expectEqual(@as(usize, 0), h.op_len);
    try std.testing.expect(sess.dirty);
    try std.testing.expectEqual(@as(u64, 5), sess.owner_version);

    // 2b. When original .d2s SUCCEEDS, Post commits Sidecar and advances version
    try std.testing.expectEqual(TxnResult.ok, finishSaveHookFlush(sess, true, scratch, &hooks, &h, &h));
    try std.testing.expectEqual(@as(usize, 1), h.op_len);
    try std.testing.expectEqual(OpLog.sidecar_commit, h.ops[0]);
    try std.testing.expect(!sess.dirty);
    try std.testing.expectEqual(@as(u64, 6), sess.owner_version);
    try std.testing.expectEqual(@as(u16, 4), sess.enter_snapshot.item_count);

    // 3. Net WITHDRAW (4 -> 1 item): Pre commits Sidecar IMMEDIATELY BEFORE .d2s!
    h.op_len = 0;
    h.setLiveItems(1, 0x22);
    sess.dirty = true;
    try std.testing.expectEqual(SaveHookPreOutcome.committed_pre, beginSaveHookFlush(sess, scratch, &hooks, &h, &h));
    try std.testing.expectEqual(@as(usize, 1), h.op_len);
    try std.testing.expectEqual(OpLog.sidecar_commit, h.ops[0]);
    try std.testing.expect(!sess.dirty);
    try std.testing.expectEqual(@as(u64, 7), sess.owner_version);
    try std.testing.expectEqual(@as(u16, 1), sess.enter_snapshot.item_count);
}
