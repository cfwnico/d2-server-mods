const std = @import("std");
const cfg = @import("config.zig");
const d2 = @import("d2engine.zig");
const logger = @import("logger.zig");
const policy = @import("policy.zig");

/// Immutable pointer to startup-frozen config set once during `DLL_PROCESS_ATTACH`.
var g_config_ptr: *const cfg.Config = undefined;

// One-time lazy Runes.txt registration state (protected by atomic spinlock; ZERO I/O inside lock)
var g_init_lock = std.atomic.Value(bool).init(false);
var g_table_init_done = std.atomic.Value(bool).init(false);
var g_mosaic_slot_ptr: ?*d2.D2RunesTxt = null;
var g_mosaic_slot_addr: usize = 0;
var g_orig_slot_snapshot: d2.D2RunesTxt = undefined;
var g_slot_modified: bool = false;
var g_rune_ids = policy.MosaicRuneIds{};

pub fn initConfig(config_ptr: *const cfg.Config) void {
    g_config_ptr = config_ptr;
}

pub fn getRuneIds() policy.MosaicRuneIds {
    return g_rune_ids;
}

fn acquireInitLock() void {
    while (g_init_lock.swap(true, .acquire)) {
        std.atomic.spinLoopHint();
    }
}

fn releaseInitLock() void {
    g_init_lock.store(false, .release);
}

const InitOutcome = union(enum) {
    already_done,
    tables_not_ready,
    rune_lookup_failed: policy.MosaicRuneIds,
    prop_lookup_failed,
    slot_not_found: struct { slot: u32, count: usize },
    slot_not_dormant: struct { slot: u32, idx: usize, name_buf: [64]u8, name_len: usize, complete: u8 },
    registered: struct {
        idx: usize,
        name_buf: [64]u8,
        name_len: usize,
        w_string_id: u16,
        runes: policy.MosaicRuneIds,
        props: policy.MosaicPropertyIds,
    },
};

fn copySlotName(src: *const [64]u8, dst: *[64]u8) usize {
    const nul = std.mem.indexOfScalar(u8, src, 0) orelse src.len;
    @memcpy(dst[0..nul], src[0..nul]);
    return nul;
}

fn initRunewordTableLocked() InitOutcome {
    acquireInitLock();
    defer releaseInitLock();

    if (g_table_init_done.load(.monotonic)) return .already_done;

    const runes_tbl = d2.getRunesTable() orelse return .tables_not_ready;
    const props_tbl = d2.getPropertiesTable() orelse return .tables_not_ready;

    // Resolve Mal (r23), Gul (r25), Amn (r11) into locals before mutating any global state.
    const resolved_runes = policy.MosaicRuneIds{
        .mal = d2.fnGetItemClassIdByCode(policy.packItemCode("r23 ")),
        .gul = d2.fnGetItemClassIdByCode(policy.packItemCode("r25 ")),
        .amn = d2.fnGetItemClassIdByCode(policy.packItemCode("r11 ")),
    };
    if (!resolved_runes.isValid()) {
        g_table_init_done.store(true, .release);
        return .{ .rune_lookup_failed = resolved_runes };
    }

    // Resolve all 6 Mosaic Properties.txt indices dynamically.
    const prop_ids = policy.resolveMosaicPropertyIds(props_tbl) orelse {
        g_table_init_done.store(true, .release);
        return .prop_lookup_failed;
    };

    const config = g_config_ptr;

    // Locate target dormant slot by szName ("Runeword<N>"), with safe 1-indexed fallback.
    var target_idx: ?usize = null;
    for (runes_tbl, 0..) |*rec, i| {
        if (policy.matchesRunewordSlotName(&rec.szName, config.runeword_slot)) {
            target_idx = i;
            break;
        }
    }
    if (target_idx == null and config.runeword_slot >= 1 and config.runeword_slot <= runes_tbl.len) {
        target_idx = config.runeword_slot - 1;
    }

    const idx = target_idx orelse {
        g_table_init_done.store(true, .release);
        return .{ .slot_not_found = .{ .slot = config.runeword_slot, .count = runes_tbl.len } };
    };

    const rec = &runes_tbl[idx];
    var name_buf: [64]u8 = [_]u8{0} ** 64;
    const name_len = copySlotName(&rec.szName, &name_buf);

    // Strict dormant-slot safety check: NEVER overwrite a vanilla enabled runeword!
    if (rec.nComplete != 0) {
        g_table_init_done.store(true, .release);
        return .{ .slot_not_dormant = .{
            .slot = config.runeword_slot,
            .idx = idx,
            .name_buf = name_buf,
            .name_len = name_len,
            .complete = rec.nComplete,
        } };
    }

    // All validations succeeded: publish rune IDs and snapshot before writing slot fields.
    g_rune_ids = resolved_runes;
    g_orig_slot_snapshot = rec.*;
    g_mosaic_slot_ptr = rec;
    g_mosaic_slot_addr = @intFromPtr(rec);

    // Populate all Mosaic fields BEFORE publishing nComplete=1 with release semantics.
    rec.nServer = 0;
    if (config.runeword_string_id != 0) {
        rec.wStringId = config.runeword_string_id;
    }
    rec.wIType = .{ policy.ITEMTYPE_HAND_TO_HAND, 0, 0, 0, 0, 0 };
    rec.wEType = .{ 0, 0, 0 };
    rec.nRune = .{ resolved_runes.mal, resolved_runes.gul, resolved_runes.amn, -1, -1, -1 };
    rec.pProperties = .{
        .{ .nProperty = prop_ids.skilltab, .nLayer = policy.SKILLTAB_LAYER_ASSASSIN_MARTIAL_ARTS, .nMin = 2, .nMax = 2 },
        .{ .nProperty = prop_ids.swing_ias, .nLayer = 0, .nMin = 20, .nMax = 20 },
        .{ .nProperty = prop_ids.dmg_percent, .nLayer = 0, .nMin = 200, .nMax = 250 },
        .{ .nProperty = prop_ids.extra_fire, .nLayer = 0, .nMin = 8, .nMax = 15 },
        .{ .nProperty = prop_ids.extra_cold, .nLayer = 0, .nMin = 8, .nMax = 15 },
        .{ .nProperty = prop_ids.extra_ltng, .nLayer = 0, .nMin = 8, .nMax = 15 },
        .{ .nProperty = -1, .nLayer = 0, .nMin = 0, .nMax = 0 },
    };

    // Release-publish nComplete = 1 last so concurrent readers see fully initialized fields.
    @atomicStore(u8, &rec.nComplete, 1, .release);

    g_slot_modified = true;
    g_table_init_done.store(true, .release);

    return .{ .registered = .{
        .idx = idx,
        .name_buf = name_buf,
        .name_len = name_len,
        .w_string_id = rec.wStringId,
        .runes = resolved_runes,
        .props = prop_ids,
    } };
}

/// Ensures the configured dormant `Runes.txt` slot is populated with D2R 2.6 Mosaic.
/// Fast-paths via a single acquire load once initialized; performs all logging outside the spinlock.
pub fn ensureTableInit() void {
    if (g_table_init_done.load(.acquire)) return;

    switch (initRunewordTableLocked()) {
        .already_done, .tables_not_ready => {},
        .rune_lookup_failed => |r| logger.logMsg(
            "ERROR: Failed to resolve Mal/Gul/Amn class IDs (mal={d}, gul={d}, amn={d}); Mosaic disabled.\n",
            .{ r.mal, r.gul, r.amn },
        ),
        .prop_lookup_failed => logger.logMsg(
            "ERROR: Failed to resolve Mosaic Properties.txt indices; Mosaic registration aborted.\n",
            .{},
        ),
        .slot_not_found => |s| logger.logMsg(
            "ERROR: RunewordSlot={d} not found in Runes.txt (count={d}); Mosaic registration aborted.\n",
            .{ s.slot, s.count },
        ),
        .slot_not_dormant => |s| logger.logMsg(
            "ERROR: RunewordSlot={d} (idx={d}, name={s}) is already active (nComplete={d}); refusing to overwrite vanilla runeword.\n",
            .{ s.slot, s.idx, s.name_buf[0..s.name_len], s.complete },
        ),
        .registered => |info| logger.logMsg(
            "Registered Mosaic in Runes.txt idx={d} ({s}) wStringId={d} runes=[{d},{d},{d}] props=[tab={d},ias={d},ed={d},f={d},c={d},l={d}].\n",
            .{
                info.idx,
                info.name_buf[0..info.name_len],
                info.w_string_id,
                info.runes.mal,
                info.runes.gul,
                info.runes.amn,
                info.props.skilltab,
                info.props.swing_ias,
                info.props.dmg_percent,
                info.props.extra_fire,
                info.props.extra_cold,
                info.props.extra_ltng,
            },
        ),
    }
}

pub fn restoreTableOnDetach() void {
    const restored_addr: ?usize = blk: {
        acquireInitLock();
        defer releaseInitLock();

        var addr: ?usize = null;
        if (g_slot_modified) {
            if (g_mosaic_slot_ptr) |rec| {
                @atomicStore(u8, &rec.nComplete, 0, .release);
                rec.* = g_orig_slot_snapshot;
                addr = g_mosaic_slot_addr;
            }
            g_slot_modified = false;
            g_mosaic_slot_ptr = null;
            g_mosaic_slot_addr = 0;
        }
        g_rune_ids = .{};
        g_table_init_done.store(false, .release);
        break :blk addr;
    };

    if (restored_addr) |addr| {
        logger.logMsg("Detached: restored original D2RunesTxt snapshot at 0x{X:08}.\n", .{addr});
    }
}

// ============================================================================
// Safe Downgrade Migration (DowngradeOnLoad = 1)
// ============================================================================

/// Strips `ITEMFLAG_RUNEWORD`, merges all stats from `0xAB` (`STATE_RUNEWORD`)
/// into `0x40` base StatList (allocating & attaching `0x40` if absent), removes
/// and frees `0xAB`, preserves 3 runes & PersonalizeName, and logs migration.
fn downgradeMosaicItem(p_item: usize, comptime origin: []const u8) void {
    if (p_item <= d2.MIN_VALID_PTR) return;

    const p_rw_list = d2.fnStatListGetByStateOrFlag(p_item, d2.STATE_RUNEWORD, d2.STATLIST_FLAG_BASE_ITEM);
    var merged_count: i32 = 0;

    if (p_rw_list != 0) {
        var entries: [64]policy.StatEntry = undefined;
        const count = d2.fnStatListCopyStats(p_rw_list, &entries, entries.len);

        var p_base40 = d2.fnStatListGetByStateAndFlag(p_item, 0, d2.STATLIST_FLAG_BASE_ITEM);
        if (p_base40 == 0) {
            p_base40 = d2.fnStatListAlloc(
                d2.getUnitMemPool(p_item),
                d2.STATLIST_FLAG_BASE_ITEM,
                0,
                d2.getUnitType(p_item),
                d2.getUnitId(p_item),
            );
            if (p_base40 == 0) {
                logger.logMsg(
                    "ERROR: Downgrade ({s}) aborted for unitId=0x{X:08}: failed to allocate 0x40 StatList.\n",
                    .{ origin, d2.getUnitId(p_item) },
                );
                return;
            }
            d2.fnStatListAttach(p_item, p_base40, 1);
        }

        if (count > 0) {
            const n: usize = @intCast(count);
            for (entries[0..n]) |entry| {
                _ = d2.fnStatListAddStat(p_base40, @as(i32, entry.stat_id), entry.value, @as(u32, entry.param));
            }
            merged_count = count;
        }

        d2.fnRemoveStatListFromUnit(p_item, p_rw_list);
        d2.fnFreeStatList(p_rw_list);
    }

    d2.fnSetItemFlag(p_item, policy.ITEMFLAG_RUNEWORD, 0);

    const config = g_config_ptr;
    if (config.personalize_name_len > 0) {
        const flags = d2.fnGetItemFlags(p_item);
        if ((flags & policy.ITEMFLAG_PERSONALIZED) == 0) {
            d2.fnSetItemFlag(p_item, policy.ITEMFLAG_PERSONALIZED, 1);
            d2.fnSetEarName(p_item, config.personalizeNameZ());
        }
    }

    logger.logMsg(
        "Safe Downgrade Migration ({s}): unitId=0x{X:08}, classId={d}, mergedStats={d}\n",
        .{ origin, d2.getUnitId(p_item), d2.getUnitClassId(p_item), merged_count },
    );
}

// ============================================================================
// Runeword Load & Craft Hooks (__stdcall / .winapi)
// ============================================================================

/// Intercepts `.d2s` runeword validation at `0x0053379A` and `0x0056AD78`.
pub fn hookLoadCheckRuneword(p_item: usize) callconv(.winapi) usize {
    ensureTableInit();
    const rec_addr = d2.fnFindRunewordTxtRecord(p_item);
    if (g_config_ptr.downgrade_on_load and rec_addr != 0 and rec_addr == g_mosaic_slot_addr) {
        downgradeMosaicItem(p_item, "load");
    }
    return rec_addr;
}

/// Intercepts socketing runeword lookup at `0x00562802`.
pub fn hookSocketCheckRuneword(p_item: usize) callconv(.winapi) usize {
    ensureTableInit();
    return d2.fnFindRunewordTxtRecord(p_item);
}

/// Intercepts `ITEMS_CreateRuneword` at `0x00562823`:
/// - Unconditionally overwrites personalization with `PersonalizeName` when non-empty.
/// - When `DowngradeOnLoad = 1`, immediately downgrades newly crafted Mosaic to safe form.
/// - Vanilla post-call logic (`0x00562828..0x0056289E`) syncs the full item to client.
pub fn hookCreateRuneword(p_item: usize, p_socket_item: usize, arg3: u32) callconv(.winapi) i32 {
    ensureTableInit();
    const is_mosaic = (g_mosaic_slot_addr != 0 and d2.fnFindRunewordTxtRecord(p_item) == g_mosaic_slot_addr);
    const created = d2.fnCreateRuneword(p_item, p_socket_item, arg3);

    if (created != 0 and is_mosaic) {
        const config = g_config_ptr;
        if (config.personalize_name_len > 0) {
            d2.fnSetItemFlag(p_item, policy.ITEMFLAG_PERSONALIZED, 1);
            d2.fnSetEarName(p_item, config.personalizeNameZ());
        }
        if (config.downgrade_on_load) {
            downgradeMosaicItem(p_item, "craft");
        }
    }
    return created;
}
