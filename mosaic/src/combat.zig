const std = @import("std");
const win = std.os.windows;
const cfg = @import("config.zig");
const d2 = @import("d2engine.zig");
const nhd = @import("nhd_table.zig");
const patcher = @import("patcher.zig");
const policy = @import("policy.zig");
const runeword = @import("runeword.zig");

extern "kernel32" fn GetTickCount() callconv(.winapi) u32;
extern "kernel32" fn TlsAlloc() callconv(.winapi) u32;
extern "kernel32" fn TlsGetValue(dwTlsIndex: u32) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn TlsSetValue(dwTlsIndex: u32, lpTlsValue: ?*anyopaque) callconv(.winapi) win.BOOL;
extern "kernel32" fn TlsFree(dwTlsIndex: u32) callconv(.winapi) win.BOOL;

const TLS_OUT_OF_INDEXES: u32 = 0xFFFF_FFFF;

var g_config_ptr: *const cfg.Config = undefined;
var g_nhd_table = nhd.DefaultNhdTable{};

/// Per-release stack context stored via explicit Win32 TLS (safe under dynamic LoadLibrary/Wine).
const ReleaseContext = struct {
    preserve: bool = false,
    event_scheduled: bool = false,
    p_game: usize = 0,
    p_unit: usize = 0,
    last_preserved_statlist: usize = 0,
};

var g_tls_ctx_slot: u32 = TLS_OUT_OF_INDEXES;
var g_tls_prng_slot: u32 = TLS_OUT_OF_INDEXES;

pub fn initConfig(config_ptr: *const cfg.Config) void {
    g_config_ptr = config_ptr;
}

pub fn allocTlsSlots() bool {
    g_tls_ctx_slot = TlsAlloc();
    g_tls_prng_slot = TlsAlloc();
    if (g_tls_ctx_slot == TLS_OUT_OF_INDEXES) {
        freeTlsSlots();
        return false;
    }
    return true;
}

pub fn freeTlsSlots() void {
    if (g_tls_ctx_slot != TLS_OUT_OF_INDEXES) {
        _ = TlsFree(g_tls_ctx_slot);
        g_tls_ctx_slot = TLS_OUT_OF_INDEXES;
    }
    if (g_tls_prng_slot != TLS_OUT_OF_INDEXES) {
        _ = TlsFree(g_tls_prng_slot);
        g_tls_prng_slot = TLS_OUT_OF_INDEXES;
    }
}

pub fn clearNhdTable() void {
    g_nhd_table.clear();
}

inline fn getCurrentReleaseCtx() ?*ReleaseContext {
    if (g_tls_ctx_slot == TLS_OUT_OF_INDEXES) return null;
    const raw = TlsGetValue(g_tls_ctx_slot) orelse return null;
    return @ptrCast(@alignCast(raw));
}

fn nextRoll0To99(p_game: usize, p_unit: usize) u32 {
    var x: u32 = if (g_tls_prng_slot != TLS_OUT_OF_INDEXES)
        @intCast(@intFromPtr(TlsGetValue(g_tls_prng_slot)))
    else
        0;
    if (x == 0) {
        x = GetTickCount() ^ d2.getGameFrame(p_game) ^ d2.getUnitId(p_unit) ^ 0x6D2B_79F5;
        if (x == 0) x = 0xA341_316C;
    }
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    if (g_tls_prng_slot != TLS_OUT_OF_INDEXES) {
        _ = TlsSetValue(g_tls_prng_slot, @ptrFromInt(@as(usize, x)));
    }
    return x % 100;
}

// ============================================================================
// Active Mosaic Claw Counting & Charge Preservation Hooks (ZERO logging / I/O)
// ============================================================================

fn evaluateEquippedClaw(p_player: usize, p_item: usize) bool {
    if (p_item <= d2.MIN_VALID_PTR) return false;
    if (d2.getUnitType(p_item) != d2.UNIT_TYPE_ITEM) return false;

    const is_h2h = d2.fnCheckItemTypeId(p_item, policy.ITEMTYPE_HAND_TO_HAND) != 0;
    if (!is_h2h) return false;

    const is_usable = d2.fnIsItemUsable(p_item) != 0;
    if (!is_usable) return false;

    // Verify item StatList is actually mounted on this player (rules out red/unmet-req weapons).
    const mounted_owner = d2.fnStatListGetOwner(p_item, null);
    if (mounted_owner != p_player) return false;

    const flags = d2.fnGetItemFlags(p_item);
    const quality = d2.getItemQuality(p_item);
    const num_sockets = d2.fnGetNumSockets(p_item);

    // Collect socketed rune class IDs in insertion order.
    var rune_buf: [policy.MAX_SOCKETS_CHECK]i32 = undefined;
    var rune_len: usize = 0;
    const p_item_inv = d2.getUnitInventory(p_item);
    if (p_item_inv <= d2.MIN_VALID_PTR) return false;

    var p_node = d2.fnInvGetFirstItem(p_item_inv);
    while (p_node > d2.MIN_VALID_PTR) : (p_node = d2.fnInvGetNextItem(p_node)) {
        const p_sock_unit = d2.fnInvGetUnitFromNode(p_node);
        if (p_sock_unit <= d2.MIN_VALID_PTR) return false;
        if (rune_len >= rune_buf.len) return false;
        rune_buf[rune_len] = @bitCast(d2.getUnitClassId(p_sock_unit));
        rune_len += 1;
    }

    const config = g_config_ptr;
    var base_stats_buf: [64]policy.StatEntry = undefined;
    var base_stats_slice: []const policy.StatEntry = &[_]policy.StatEntry{};
    if ((flags & policy.ITEMFLAG_RUNEWORD) == 0 and config.downgrade_on_load) {
        const p_base40 = d2.fnStatListGetByStateAndFlag(p_item, 0, d2.STATLIST_FLAG_BASE_ITEM);
        if (p_base40 != 0) {
            const cnt = d2.fnStatListCopyStats(p_base40, &base_stats_buf, base_stats_buf.len);
            if (cnt > 0) {
                base_stats_slice = base_stats_buf[0..@intCast(cnt)];
            }
        }
    }

    return policy.isValidActiveMosaicClaw(
        .{
            .is_h2h = is_h2h,
            .is_usable = is_usable,
            .is_mounted_on_owner = (mounted_owner == p_player),
            .quality = quality,
            .item_flags = flags,
            .num_sockets = num_sockets,
            .socketed_runes = rune_buf[0..rune_len],
            .base_stats = base_stats_slice,
        },
        runeword.getRuneIds(),
        config.downgrade_on_load,
    );
}

fn countActiveMosaicClaws(p_player: usize) u32 {
    if (p_player <= d2.MIN_VALID_PTR) return 0;
    if (d2.getUnitType(p_player) != d2.UNIT_TYPE_PLAYER) return 0;

    const p_inv = d2.getUnitInventory(p_player);
    if (p_inv <= d2.MIN_VALID_PTR) return 0;

    // Strictly check only active hands: BODYLOC_RARM (4) and BODYLOC_LARM (5).
    // W-key swap moves inactive weapons to 11/12; inventory items are never counted.
    const rarm = d2.fnInvGetItemFromBodyLoc(p_inv, policy.BODYLOC_RARM);
    const larm = d2.fnInvGetItemFromBodyLoc(p_inv, policy.BODYLOC_LARM);

    var count: u32 = 0;
    if (rarm > d2.MIN_VALID_PTR and evaluateEquippedClaw(p_player, rarm)) {
        count += 1;
    }
    if (larm > d2.MIN_VALID_PTR and larm != rarm and evaluateEquippedClaw(p_player, larm)) {
        count += 1;
    }
    return count;
}

fn hookReleaseProgressiveCharges(p_game: usize, p_unit: usize, p_damage: usize) callconv(.c) void {
    runeword.ensureTableInit();

    var should_preserve = false;
    if (p_game > d2.MIN_VALID_PTR and p_unit > d2.MIN_VALID_PTR and d2.isDamageHitConfirmed(p_damage)) {
        const claws = countActiveMosaicClaws(p_unit);
        if (claws > 0) {
            const roll = nextRoll0To99(p_game, p_unit);
            should_preserve = policy.shouldPreserveCharges(true, claws, g_config_ptr.no_consume_chance, roll);
        }
    }

    var cur_ctx = ReleaseContext{
        .preserve = should_preserve,
        .event_scheduled = false,
        .p_game = p_game,
        .p_unit = p_unit,
        .last_preserved_statlist = 0,
    };
    const prev_ptr = if (g_tls_ctx_slot != TLS_OUT_OF_INDEXES) TlsGetValue(g_tls_ctx_slot) else null;
    if (g_tls_ctx_slot != TLS_OUT_OF_INDEXES) {
        _ = TlsSetValue(g_tls_ctx_slot, @ptrCast(&cur_ctx));
    }
    defer if (g_tls_ctx_slot != TLS_OUT_OF_INDEXES) {
        _ = TlsSetValue(g_tls_ctx_slot, prev_ptr);
    };

    d2.callReleaseProgressiveCharges(p_game, p_unit, p_damage);
}

/// Naked trampoline replacing all 6 call sites of `SKILLS_ReleaseProgressiveCharges` (`0x005D5220`):
/// `__fastcall(ECX=pGame, EDX=pUnit, stack: pDamage) -> void` (`ret 4`).
pub export fn Hook_ReleaseProgressiveCharges() callconv(.naked) void {
    asm volatile (
        \\movl 4(%%esp), %%eax
        \\pushl %%eax
        \\pushl %%edx
        \\pushl %%ecx
        \\call %[handler:P]
        \\addl $12, %%esp
        \\ret $4
        :
        : [handler] "X" (&hookReleaseProgressiveCharges),
    );
}

/// Intercepts `0x005D5472: call 0x006277E0` (`D2Common_RemoveStatListFromUnit`).
/// When Charge Preservation triggered, skips removal, resets expire frame on every
/// active progressive StatList, and schedules `EVENT_SetEvent(0x0C)` once per release.
pub fn hookRemoveProgressiveStatList(p_unit: usize, p_statlist: usize) callconv(.winapi) void {
    if (getCurrentReleaseCtx()) |ctx| {
        if (ctx.preserve and ctx.p_unit == p_unit) {
            const new_expire = d2.getGameFrame(ctx.p_game) +% g_config_ptr.refresh_duration_frames;
            d2.fnStatListSetExpireFrame(p_statlist, new_expire);
            if (!ctx.event_scheduled) {
                d2.eventSetEvent(
                    ctx.p_game,
                    p_unit,
                    d2.EVENTTYPE_STATREGEN_EXPIRE,
                    new_expire,
                    0,
                    0,
                );
                ctx.event_scheduled = true;
            }
            ctx.last_preserved_statlist = p_statlist;
            return;
        }
    }
    d2.fnRemoveStatListFromUnit(p_unit, p_statlist);
}

/// Intercepts `0x005D5478: call 0x00626CD0` (`STATLIST_FreeStatList`).
/// Skips freeing the exact StatList preserved in `hookRemoveProgressiveStatList`.
pub fn hookFreeProgressiveStatList(p_statlist: usize) callconv(.winapi) void {
    if (getCurrentReleaseCtx()) |ctx| {
        if (ctx.preserve and ctx.last_preserved_statlist == p_statlist) {
            ctx.last_preserved_statlist = 0;
            return;
        }
    }
    d2.fnFreeStatList(p_statlist);
}

/// Intercepts `0x005D5498: call 0x0063A2D0` (`STATES_ClearProgressiveStates`).
/// Skips clearing `STATE_PROGRESSIVE*` bits (and avoids sending `S2C 0xA9` EndState)
/// when Charge Preservation kept all active progressive StatLists intact.
pub export fn hookClearProgressiveStates(p_unit: usize) callconv(.winapi) void {
    if (getCurrentReleaseCtx()) |ctx| {
        if (ctx.preserve and ctx.p_unit == p_unit) {
            return;
        }
    }
    d2.fnStatesClearProgressive(p_unit);
}

// ============================================================================
// Independent NextHitDelay Hooks (Assassin 4 NHD Missiles Only; ZERO logging / I/O)
// ============================================================================

inline fn buildNhdKey(p_game: usize, p_missile: usize, p_target: usize, missile_class_id: u32) nhd.NhdKey {
    const caster = d2.getMissileCaster(p_missile);
    return .{
        .game_ptr = @intCast(p_game),
        .target_unit_id = d2.getUnitId(p_target),
        .caster_unit_id = caster.unit_id,
        .missile_class_id = @intCast(missile_class_id),
        .target_unit_type = @truncate(d2.getUnitType(p_target)),
        .caster_unit_type = caster.unit_type,
    };
}

/// Returns 1 if handled via IndependentNhdTable (skip vanilla `STATE_JUSTHIT`),
/// or 0 to fall through to vanilla `0x005ADB00`.
fn hookNhdApply(p_missile: usize, p_target: usize) callconv(.c) u32 {
    if (p_missile <= d2.MIN_VALID_PTR or p_target <= d2.MIN_VALID_PTR) return 0;

    const missile_class_id = d2.getUnitClassId(p_missile);
    if (!nhd.isAssassinNhdMissile(missile_class_id)) return 0;

    const info = d2.getMissileNhdInfo(missile_class_id) orelse return 1;
    if (info.next_hit == 0 or info.next_delay == 0) return 1;

    const p_game = d2.getMissileGame(p_missile);
    if (p_game <= d2.MIN_VALID_PTR) return 1;

    const key = buildNhdKey(p_game, p_missile, p_target, missile_class_id);
    g_nhd_table.recordHit(key, d2.getGameFrame(p_game), @as(u32, info.next_delay));
    return 1;
}

/// Naked trampoline replacing `call 0x005ADB00` at `0x005AE07A`, `0x005AE0EE`, `0x005B02BB`.
/// Custom convention: `ECX = pMissile`, `EBX = pTarget`, no stack args, `ret`.
pub export fn Hook_NhdApply() callconv(.naked) void {
    asm volatile (
        \\pushl %%ecx
        \\pushl %%ebx
        \\pushl %%ecx
        \\call %[handler:P]
        \\addl $8, %%esp
        \\popl %%ecx
        \\testl %%eax, %%eax
        \\jnz 1f
        \\movl %[orig_fn], %%eax
        \\jmp *%%eax
        \\1:
        \\ret
        :
        : [handler] "X" (&hookNhdApply),
          [orig_fn] "i" (patcher.ADDR_NHD_APPLY_FUNC),
    );
}

fn hookNhdCheck(p_game: usize, p_missile: usize, p_target: usize, state_id: u32) callconv(.c) i32 {
    if (p_missile > d2.MIN_VALID_PTR and p_target > d2.MIN_VALID_PTR and p_game > d2.MIN_VALID_PTR) {
        const missile_class_id = d2.getUnitClassId(p_missile);
        if (nhd.isAssassinNhdMissile(missile_class_id)) {
            const key = buildNhdKey(p_game, p_missile, p_target, missile_class_id);
            return if (g_nhd_table.isBlocked(key, d2.getGameFrame(p_game))) 1 else 0;
        }
    }
    return d2.fnStatesCheckState(p_target, state_id);
}

/// Naked trampoline replacing `0x005A8764: call 0x00639DF0` inside `0x005A8730`.
/// Caller frame: `[EBP+0x08] = pGame`, `[EBP+0x0C] = pMissile`, `[ESP+4] = pTarget`, `[ESP+8] = 0x56`.
pub export fn Hook_NhdCheck1() callconv(.naked) void {
    asm volatile (
        \\movl 8(%%esp), %%eax
        \\movl 4(%%esp), %%edx
        \\pushl %%eax
        \\pushl %%edx
        \\pushl 12(%%ebp)
        \\pushl 8(%%ebp)
        \\call %[handler:P]
        \\addl $16, %%esp
        \\ret $8
        :
        : [handler] "X" (&hookNhdCheck),
    );
}

/// Naked trampoline replacing `0x005ADF90: call 0x00639DF0` inside `0x005ADF10`.
/// Caller frame: `[EBP-0x0C] = pGame`, `EDI = pMissile`, `[ESP+4] = pTarget`, `[ESP+8] = 0x56`.
pub export fn Hook_NhdCheck2() callconv(.naked) void {
    asm volatile (
        \\movl 8(%%esp), %%eax
        \\movl 4(%%esp), %%edx
        \\pushl %%eax
        \\pushl %%edx
        \\pushl %%edi
        \\pushl -12(%%ebp)
        \\call %[handler:P]
        \\addl $16, %%esp
        \\ret $8
        :
        : [handler] "X" (&hookNhdCheck),
    );
}
