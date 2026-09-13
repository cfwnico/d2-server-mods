const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const pinned = @import("pinned_scrolls.zig");

pub const MAX_SESSIONS: usize = 64;
pub const MAX_PAGES: usize = 100;

pub const StoredItem = struct {
    pItem: *d2.UnitAny,
    x: u32,
    y: u32,
};

pub const STASH_MAGIC: [8]u8 = "D2STASH\x00".*;
pub const STASH_VERSION: u32 = 1;

pub const StashHeader = extern struct {
    magic: [8]u8,
    version: u32,
    page_count: u32,
};

pub const StashPageHeader = extern struct {
    page_num: u32,
    item_count: u32,
};

pub const StashItemHeader = extern struct {
    x: u32,
    y: u32,
    data_len: u32,
};

pub const PageData = struct {
    items: [48]StoredItem = undefined,
    count: usize = 0,
};

pub const PlayerSession = struct {
    used: bool = false,
    stash_loaded: bool = false,
    player_guid: u32 = 0,
    last_game_ptr: usize = 0,
    last_player_ptr: usize = 0,
    last_client_ptr: usize = 0,
    current_page: u32 = 1,
    max_pages: u32 = 20,
    last_turn_tick: u32 = 0,
    is_swapping: bool = false,
    account_name: [32]u8 = [_]u8{0} ** 32,
    char_name: [16]u8 = [_]u8{0} ** 16,
    pages: [MAX_PAGES + 1]PageData = [_]PageData{.{}} ** (MAX_PAGES + 1),
};

var g_sessions: [MAX_SESSIONS]PlayerSession = [_]PlayerSession{.{}} ** MAX_SESSIONS;
pub var g_config: cfg.Config = .{};

pub fn init() void {
    g_config = cfg.Config.load();
    d2.logMsg("StashManager initialized: Enabled={d}, ExpandedPages={d}", .{
        @as(u32, if (g_config.enabled) 1 else 0),
        g_config.expanded_pages,
    });
}

pub fn getSession(pPlayer: ?*d2.UnitAny) ?*PlayerSession {
    const player = pPlayer orelse return null;
    if (@intFromPtr(player) < 0x10000) return null;
    const guid = player.dwUnitId;
    var name_buf: [16]u8 = [_]u8{0} ** 16;
    if (player.pUnitData) |pData| {
        if (@intFromPtr(pData) >= 0x10000) {
            const pPlrData: *d2.PlayerData = @ptrCast(@alignCast(pData));
            @memcpy(&name_buf, &pPlrData.szName);
        }
    }
    const name_slice = std.mem.sliceTo(&name_buf, 0);

    for (&g_sessions) |*s| {
        if (s.used and (s.player_guid == guid or (name_slice.len > 0 and std.mem.eql(u8, std.mem.sliceTo(&s.char_name, 0), name_slice)))) {
            return s;
        }
    }
    return null;
}

pub fn getOrCreateSession(pPlayer: *d2.UnitAny, pGame: ?*anyopaque) *PlayerSession {
    const guid = pPlayer.dwUnitId;
    const player_ptr = @intFromPtr(pPlayer);
    const game_ptr = if (pGame) |g| @intFromPtr(g) else 0;
    var client_ptr: usize = 0;
    var name_buf: [16]u8 = [_]u8{0} ** 16;
    if (pPlayer.pUnitData) |pData| {
        const pPlrData: *d2.PlayerData = @ptrCast(@alignCast(pData));
        @memcpy(&name_buf, &pPlrData.szName);
        client_ptr = pPlrData.pClient;
    }
    const name_slice = std.mem.sliceTo(&name_buf, 0);

    // Search existing
    for (&g_sessions) |*s| {
        if (s.used and (s.player_guid == guid or (name_slice.len > 0 and std.mem.eql(u8, std.mem.sliceTo(&s.char_name, 0), name_slice)))) {
            // Check if game or player pointer changed -> new game session!
            const is_new_game = (game_ptr != 0 and s.last_game_ptr != 0 and s.last_game_ptr != game_ptr) or
                                (s.last_player_ptr != player_ptr) or
                                (client_ptr != 0 and s.last_client_ptr != 0 and s.last_client_ptr != client_ptr);

            if (is_new_game) {
                d2.logMsg("Player {s} joined new game (pGame 0x{X:08}->0x{X:08}, pPlayer 0x{X:08}->0x{X:08}, pClient 0x{X:08}->0x{X:08}), resetting to Page 1", .{
                    name_slice,
                    s.last_game_ptr,
                    game_ptr,
                    s.last_player_ptr,
                    player_ptr,
                    s.last_client_ptr,
                    client_ptr,
                });
                s.player_guid = guid;
                if (game_ptr != 0) s.last_game_ptr = game_ptr;
                s.last_player_ptr = player_ptr;
                s.last_client_ptr = client_ptr;
                s.current_page = 1;
                s.is_swapping = false;
                s.stash_loaded = false;
                for (&s.pages) |*p| {
                    p.count = 0;
                }
            } else {
                if (game_ptr != 0 and s.last_game_ptr == 0) s.last_game_ptr = game_ptr;
                if (client_ptr != 0 and s.last_client_ptr == 0) s.last_client_ptr = client_ptr;
            }
            if (s.account_name[0] == 0) {
                updateAccountAndQuota(pPlayer, s);
            }
            return s;
        }
    }

    // Allocate free slot
    for (&g_sessions) |*s| {
        if (!s.used) {
            s.* = PlayerSession{
                .used = true,
                .stash_loaded = false,
                .player_guid = guid,
                .last_game_ptr = game_ptr,
                .last_player_ptr = player_ptr,
                .last_client_ptr = client_ptr,
                .current_page = 1,
                .last_turn_tick = 0,
                .is_swapping = false,
            };
            for (&s.pages) |*p| {
                p.count = 0;
            }

            updateAccountAndQuota(pPlayer, s);
            return s;
        }
    }

    return &g_sessions[0];
}

fn updateAccountAndQuota(pPlayer: *d2.UnitAny, s: *PlayerSession) void {
    if (pPlayer.pUnitData) |pData| {
        const pPlrData: *d2.PlayerData = @ptrCast(@alignCast(pData));
        @memcpy(s.char_name[0..16], pPlrData.szName[0..16]);

        if (pPlrData.pClient != 0) {
            const pAcc: [*:0]const u8 = @ptrFromInt(pPlrData.pClient + 0x1D);
            const acc_slice = std.mem.sliceTo(pAcc, 0);
            const copy_len = @min(acc_slice.len, s.account_name.len - 1);
            @memcpy(s.account_name[0..copy_len], acc_slice[0..copy_len]);
            s.account_name[copy_len] = 0;
        }
    }

    const acc_slice = std.mem.sliceTo(&s.account_name, 0);
    s.max_pages = g_config.getMaxPagesForAccount(acc_slice);

    d2.logMsg("Player {s} (acc: '{s}') session ready: max_pages={d} (whitelisted: {})", .{
        std.mem.sliceTo(&s.char_name, 0),
        acc_slice,
        s.max_pages,
        g_config.isAccountWhitelisted(acc_slice),
    });
}

pub fn cleanupSession(player_guid: u32) void {
    for (&g_sessions) |*s| {
        if (s.used and s.player_guid == player_guid) {
            s.used = false;
            break;
        }
    }
}

pub fn turnPage(pGame: ?*anyopaque, pPlayer: *d2.UnitAny, delta: i32) void {
    if (!g_config.enabled) return;

    const s = getOrCreateSession(pPlayer, pGame);
    if (!s.stash_loaded) {
        loadStashFile(pGame, pPlayer, s);
    }
    const now = d2.getTick();

    // 1. Cooldown check (Anti-Macro)
    if (s.last_turn_tick != 0 and now >= s.last_turn_tick) {
        if (now - s.last_turn_tick < g_config.cooldown_ms) {
            d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Slow down, page turning is on cooldown.", 0x02);
            return;
        }
    }

    // 2. Cursor item check (Strict Anti-Duplication)
    const pInv = pPlayer.pInventory orelse return;
    if (pInv.pCursorItem != null) {
        d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Please put down the item on your cursor first!", 0x02);
        return;
    }

    // 3. Trading / NPC Shop check
    if (pPlayer.dwMode == 0) {
        d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Cannot change page while interacting.", 0x02);
        return;
    }

    // 4. Concurrency lock
    if (s.is_swapping) return;
    s.is_swapping = true;
    defer s.is_swapping = false;

    // 5. Account quota check
    if (s.max_pages <= 1) {
        d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Expanded stash is not unlocked for this account.", 0x02);
        return;
    }

    // 6. Calculate target page
    var target: i32 = @as(i32, @intCast(s.current_page)) + delta;
    const max_p: i32 = @as(i32, @intCast(s.max_pages));

    if (target > max_p) {
        if (g_config.wrap_around) {
            target = 1;
        } else {
            d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Already at the last page.", 0x02);
            return;
        }
    } else if (target < 1) {
        if (g_config.wrap_around) {
            target = max_p;
        } else {
            d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Already at the first page.", 0x02);
            return;
        }
    }

    const new_page: u32 = @intCast(target);
    executePageSwap(pGame, pPlayer, s, new_page);
    s.last_turn_tick = d2.getTick();
}

pub fn jumpToPage(pGame: ?*anyopaque, pPlayer: *d2.UnitAny, target_page: u32) void {
    if (!g_config.enabled) return;

    const s = getOrCreateSession(pPlayer, pGame);
    if (!s.stash_loaded) {
        loadStashFile(pGame, pPlayer, s);
    }
    if (s.max_pages <= 1) {
        d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Expanded stash is not unlocked for this account.", 0x02);
        return;
    }

    if (target_page < 1 or target_page > s.max_pages) {
        var msg_buf: [64]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "[Stash] Invalid page. Available: 1 to {d}.", .{s.max_pages}) catch return;
        d2.sendServerMessage(@intFromPtr(pPlayer), msg, 0x02);
        return;
    }

    if (s.current_page == target_page) {
        var msg_buf: [64]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "[Stash] Already on page {d} / {d}.", .{ target_page, s.max_pages }) catch return;
        d2.sendServerMessage(@intFromPtr(pPlayer), msg, 0x02);
        return;
    }

    const delta = @as(i32, @intCast(target_page)) - @as(i32, @intCast(s.current_page));
    turnPage(pGame, pPlayer, delta);
}

fn executePageSwap(pGame: ?*anyopaque, pPlayer: *d2.UnitAny, s: *PlayerSession, new_page: u32) void {
    _ = pGame;
    const old_page = s.current_page;
    if (old_page == new_page) return;

    d2.logMsg("Player {s} flipping stash from page {d} to {d} (max {d})", .{
        std.mem.sliceTo(&s.char_name, 0),
        old_page,
        new_page,
        s.max_pages,
    });

    const pInv = pPlayer.pInventory orelse return;
    d2.logMsg("pInv: dwItemCount={d}, pFirstItem=0x{X:08}", .{
        pInv.dwItemCount,
        if (pInv.pFirstItem) |p| @intFromPtr(p) else 0,
    });

    // 1. Gather all items currently in stash (old_page)
    var items_to_remove: [48]StoredItem = undefined;
    var remove_count: usize = 0;

    var curr = pInv.pFirstItem;
    var scan_idx: usize = 0;
    while (curr) |item| {
        const next = getNextItem(item);
        scan_idx += 1;
        if (item.pUnitData) |pData| {
            const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
            var x: u32 = 0;
            var y: u32 = 0;
            if (item.pPath) |path| {
                x = path.xPos;
                y = path.yPos;
            }
            d2.logMsg("Item #{d}: ID=0x{X:08} class={d} body_loc={d} item_loc={d} game_page={d} node_page={d} pos=({d},{d}) isStash={}", .{
                scan_idx,
                item.dwUnitId,
                item.dwTxtFileNo,
                pItemData.body_location,
                pItemData.item_location,
                pItemData.game_page,
                pItemData.node_page,
                x,
                y,
                d2.isStashItem(item),
            });
        }
        if (d2.isStashItem(item)) {
            if (item.pPath) |path| {
                if (remove_count < 48) {
                    items_to_remove[remove_count] = StoredItem{
                        .pItem = item,
                        .x = path.xPos,
                        .y = path.yPos,
                    };
                    remove_count += 1;
                }
            }
        }
        curr = next;
    }

    // 2. Hide from client screen and unlink from server inventory
    for (items_to_remove[0..remove_count]) |st| {
        d2.sendItemRemovePacket(pPlayer, st.pItem);
        _ = d2.removeItem(pInv, st.pItem);
    }

    // Save into old_page slot
    if (old_page <= s.max_pages and old_page <= MAX_PAGES) {
        s.pages[old_page].count = remove_count;
        @memcpy(s.pages[old_page].items[0..remove_count], items_to_remove[0..remove_count]);
    }
    d2.logMsg("Unlinked and saved {d} items from page {d}", .{ remove_count, old_page });

    // 3. Switch current page to new_page
    s.current_page = new_page;

    // 4. Restore new_page items into pInv and display on client
    if (new_page <= s.max_pages and new_page <= MAX_PAGES) {
        const target_store = &s.pages[new_page];
        var restored_count: usize = 0;
        for (target_store.items[0..target_store.count]) |st| {
            if (d2.placeItem(pInv, st.pItem, st.x, st.y, 4)) {
                d2.sendItemAddPacket(pPlayer, st.pItem);
                restored_count += 1;
            } else {
                d2.logMsg("Warning: Failed to place item 0x{X:08} to page {d} at ({d},{d})", .{
                    st.pItem.dwUnitId, new_page, st.x, st.y,
                });
            }
        }
        d2.logMsg("Restored {d}/{d} items to page {d}", .{ restored_count, target_store.count, new_page });
    }

    // 5. Persist stash to disk
    if (s.stash_loaded) {
        saveStashFile(pPlayer, s);
    }

    // 6. Send high-visibility Green Announcement via Packet 0x26
    var notify_buf: [64]u8 = undefined;
    const notify_msg = std.fmt.bufPrint(&notify_buf, "[Stash] Page {d} / {d}", .{ s.current_page, s.max_pages }) catch "[Stash] Page Turned";
    d2.sendServerMessage(@intFromPtr(pPlayer), notify_msg, 0x02); // 0x02 = Set Item Green
}

fn getNextItem(pItem: *d2.UnitAny) ?*d2.UnitAny {
    const pData = pItem.pUnitData orelse return null;
    const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
    return pItemData.pNextItem;
}

var s_saving_player: ?*d2.UnitAny = null;
var s_saving_orig_page: u32 = 1;
var s_saving_is_exit: bool = false;

/// Called right before SaveToFileBnet serializes the player into .d2s
pub fn onPreSave(pPlayer: ?*d2.UnitAny, is_exit: u32) callconv(.c) void {
    const player = pPlayer orelse return;
    if (@intFromPtr(player) < 0x10000) return;

    s_saving_player = player;
    s_saving_orig_page = 1;
    s_saving_is_exit = (is_exit != 0);

    const s = getSession(player) orelse return;
    d2.logMsg("PreSave: Player {s} saving (is_exit={d}, current_page={d})", .{
        std.mem.sliceTo(&s.char_name, 0),
        is_exit,
        s.current_page,
    });

    if (s.current_page > 1) {
        // Player is currently on Page > 1!
        // Temporarily swap pInv back to Page 1 so Blizzard's serializer saves Page 1 into .d2s!
        s_saving_orig_page = s.current_page;
        d2.logMsg("PreSave: Player {s} on Page {d}, swapping to Page 1 for save", .{
            std.mem.sliceTo(&s.char_name, 0),
            s.current_page,
        });
        swapMemoryToPage1(player, s);
        s.current_page = 1;
    }

    // Persist Pages 2..max_pages to .stash file!
    if (s.stash_loaded) {
        saveStashFile(player, s);
    } else {
        d2.logMsg("PreSave: stash was not loaded, skipping saveStashFile to protect data", .{});
    }
}

/// Called right after SaveToFileBnet finishes persisting the .d2s save
pub fn onPostSave() callconv(.c) void {
    const player = s_saving_player orelse return;
    defer s_saving_player = null;
    const is_exit = s_saving_is_exit;
    s_saving_is_exit = false;

    const s = getSession(player) orelse return;

    if (is_exit) {
        d2.logMsg("PostSave: Player {s} exited game (is_exit=1). Kept on Page 1, reset session.", .{
            std.mem.sliceTo(&s.char_name, 0),
        });
        s.current_page = 1;
        s.is_swapping = false;
        s.last_game_ptr = 0;
        s.stash_loaded = false;
        for (&s.pages) |*p| {
            p.count = 0;
        }
        return;
    }

    const orig_page = s_saving_orig_page;
    if (orig_page == 1) return;

    d2.logMsg("PostSave: Autosave done. Swapping player {s} back to Page {d}", .{
        std.mem.sliceTo(&s.char_name, 0),
        orig_page,
    });
    swapMemoryFromPage1To(player, s, orig_page);
    s.current_page = orig_page;
}

pub fn swapMemoryToPage1(pPlayer: *d2.UnitAny, s: *PlayerSession) void {
    const pInv = pPlayer.pInventory orelse return;
    const curr_page = s.current_page;
    if (curr_page == 1) return;

    // 1. Gather all items currently in stash (curr_page) and store into s.pages[curr_page]
    var curr_items: [48]StoredItem = undefined;
    var curr_count: usize = 0;
    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (d2.isStashItem(item)) {
            if (item.pPath) |path| {
                if (curr_count < 48) {
                    curr_items[curr_count] = StoredItem{
                        .pItem = item,
                        .x = path.xPos,
                        .y = path.yPos,
                    };
                    curr_count += 1;
                }
            }
            _ = d2.removeItem(pInv, item);
        }
        curr = next;
    }
    if (curr_page <= MAX_PAGES) {
        s.pages[curr_page].count = curr_count;
        @memcpy(s.pages[curr_page].items[0..curr_count], curr_items[0..curr_count]);
    }

    // 2. Put Page 1 items back into pInv
    const p1 = &s.pages[1];
    var placed_p1: usize = 0;
    for (p1.items[0..p1.count]) |st| {
        if (d2.placeItem(pInv, st.pItem, st.x, st.y, 4)) {
            placed_p1 += 1;
        } else {
            d2.logMsg("Warning: swapMemoryToPage1 failed to place item 0x{X:08} at ({d},{d})", .{
                st.pItem.dwUnitId, st.x, st.y,
            });
        }
    }
    d2.logMsg("swapMemoryToPage1: placed {d}/{d} items into Page 1 pInv", .{ placed_p1, p1.count });
}

pub fn swapMemoryFromPage1To(pPlayer: *d2.UnitAny, s: *PlayerSession, target_page: u32) void {
    const pInv = pPlayer.pInventory orelse return;
    if (target_page == 1 or target_page > MAX_PAGES) return;

    // 1. Remove Page 1 items from pInv
    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (d2.isStashItem(item)) {
            _ = d2.removeItem(pInv, item);
        }
        curr = next;
    }

    // 2. Put target_page items back into pInv
    const pt = &s.pages[target_page];
    var placed_pt: usize = 0;
    for (pt.items[0..pt.count]) |st| {
        if (d2.placeItem(pInv, st.pItem, st.x, st.y, 4)) {
            placed_pt += 1;
        } else {
            d2.logMsg("Warning: swapMemoryFromPage1To failed to place item 0x{X:08} at ({d},{d})", .{
                st.pItem.dwUnitId, st.x, st.y,
            });
        }
    }
    d2.logMsg("swapMemoryFromPage1To: placed {d}/{d} items into Page {d} pInv", .{ placed_pt, pt.count, target_page });
}

fn getStashFilePath(buf: []u8, s: *const PlayerSession, is_tmp: bool) ?[*:0]const u8 {
    const acc_slice = std.mem.sliceTo(&s.account_name, 0);
    const char_slice = std.mem.sliceTo(&s.char_name, 0);
    if (char_slice.len == 0) return null;

    const acc = if (acc_slice.len > 0) acc_slice else "default";

    var lower_acc: [32]u8 = undefined;
    var lower_char: [16]u8 = undefined;

    const acc_len = @min(acc.len, lower_acc.len);
    for (acc[0..acc_len], 0..) |c, i| {
        lower_acc[i] = std.ascii.toLower(c);
    }

    const char_len = @min(char_slice.len, lower_char.len);
    for (char_slice[0..char_len], 0..) |c, i| {
        lower_char[i] = std.ascii.toLower(c);
    }

    const ext = if (is_tmp) ".stash.tmp" else ".stash";
    const path = std.fmt.bufPrintZ(buf, "Z:\\mods\\stash\\{s}_{s}{s}", .{
        lower_acc[0..acc_len],
        lower_char[0..char_len],
        ext,
    }) catch return null;
    return path.ptr;
}

pub fn saveStashFile(pPlayer: *d2.UnitAny, s: *PlayerSession) void {
    if (!s.stash_loaded) {
        d2.logMsg("saveStashFile: stash not loaded yet, aborting save to protect data", .{});
        return;
    }

    if (s.account_name[0] == 0) {
        updateAccountAndQuota(pPlayer, s);
    }

    var path_buf: [260:0]u8 = undefined;
    var tmp_path_buf: [260:0]u8 = undefined;

    const stash_path = getStashFilePath(&path_buf, s, false) orelse {
        d2.logMsg("saveStashFile: failed to resolve stash path", .{});
        return;
    };
    const tmp_path = getStashFilePath(&tmp_path_buf, s, true) orelse {
        d2.logMsg("saveStashFile: failed to resolve tmp stash path", .{});
        return;
    };

    d2.createDir("Z:\\mods\\stash");

    const hFile = d2.openFileForWrite(tmp_path) orelse {
        d2.logMsg("saveStashFile: failed to create tmp file {s}", .{tmp_path});
        return;
    };

    // 1. Write Header
    const hdr = StashHeader{
        .magic = STASH_MAGIC,
        .version = STASH_VERSION,
        .page_count = s.max_pages,
    };
    if (!d2.writeFile(hFile, std.mem.asBytes(&hdr))) {
        d2.logMsg("saveStashFile: failed to write header", .{});
        d2.closeHandle(hFile);
        return;
    }

    // 2. Write Pages 2..max_pages
    var total_items_saved: usize = 0;
    var p_idx: u32 = 2;
    while (p_idx <= s.max_pages and p_idx <= MAX_PAGES) : (p_idx += 1) {
        const page = &s.pages[p_idx];
        const page_hdr = StashPageHeader{
            .page_num = p_idx,
            .item_count = @intCast(page.count),
        };
        if (!d2.writeFile(hFile, std.mem.asBytes(&page_hdr))) {
            d2.logMsg("saveStashFile: failed to write page {d} header", .{p_idx});
            d2.closeHandle(hFile);
            return;
        }

        for (page.items[0..page.count]) |st| {
            var item_buf: [2048]u8 = undefined;
            const bytes_written = d2.serializeItem(st.pItem, &item_buf, @intCast(item_buf.len));
            if (bytes_written <= 0) {
                d2.logMsg("saveStashFile: serializeItem failed for item 0x{X:08} on page {d}", .{
                    st.pItem.dwUnitId, p_idx,
                });
                continue;
            }

            if (st.pItem.pInventory != null) {
                d2.logMsg("saveStashFile: Serialized socketed item 0x{X:08} on page {d}: bytes={d}", .{
                    st.pItem.dwUnitId, p_idx, bytes_written,
                });
            }

            const item_hdr = StashItemHeader{
                .x = st.x,
                .y = st.y,
                .data_len = @intCast(bytes_written),
            };
            if (!d2.writeFile(hFile, std.mem.asBytes(&item_hdr))) {
                d2.closeHandle(hFile);
                return;
            }
            if (!d2.writeFile(hFile, item_buf[0..@intCast(bytes_written)])) {
                d2.closeHandle(hFile);
                return;
            }
            total_items_saved += 1;
        }
    }

    d2.closeHandle(hFile);

    // Atomic Replace
    if (d2.moveFile(tmp_path, stash_path)) {
        d2.logMsg("saveStashFile: Successfully saved {d} items across pages 2..{d} to {s}", .{
            total_items_saved, s.max_pages, stash_path,
        });
    } else {
        d2.logMsg("saveStashFile: FAILED to move {s} to {s}!", .{ tmp_path, stash_path });
    }
}

pub fn loadStashFile(pGame: ?*anyopaque, pPlayer: *d2.UnitAny, s: *PlayerSession) void {
    if (s.stash_loaded) return;
    const game = pGame orelse return;

    if (s.account_name[0] == 0) {
        updateAccountAndQuota(pPlayer, s);
    }

    var path_buf: [260:0]u8 = undefined;
    const stash_path = getStashFilePath(&path_buf, s, false) orelse {
        d2.logMsg("loadStashFile: failed to resolve stash path", .{});
        return;
    };

    const hFile = d2.openFileForRead(stash_path);
    if (hFile == null) {
        d2.logMsg("loadStashFile: No .stash file at {s} (fresh stash)", .{stash_path});
        s.stash_loaded = true;
        return;
    }
    defer d2.closeHandle(hFile.?);

    var hdr: StashHeader = undefined;
    const hdr_read = d2.readFile(hFile.?, std.mem.asBytes(&hdr)) orelse {
        d2.logMsg("loadStashFile: failed to read header", .{});
        s.stash_loaded = true;
        return;
    };
    if (hdr_read < @sizeOf(StashHeader)) {
        d2.logMsg("loadStashFile: header too short ({d} bytes)", .{hdr_read});
        s.stash_loaded = true;
        return;
    }

    if (!std.mem.eql(u8, &hdr.magic, &STASH_MAGIC)) {
        d2.logMsg("loadStashFile: Invalid magic in .stash file!", .{});
        s.stash_loaded = false;
        return;
    }

    if (hdr.version != STASH_VERSION) {
        d2.logMsg("loadStashFile: Unsupported version {d} in .stash file!", .{hdr.version});
        s.stash_loaded = false;
        return;
    }

    // Clear pages 2..max_pages before loading
    var clr: u32 = 2;
    while (clr <= MAX_PAGES) : (clr += 1) {
        s.pages[clr].count = 0;
    }

    var total_items_loaded: usize = 0;

    while (true) {
        var page_hdr: StashPageHeader = undefined;
        const p_read = d2.readFile(hFile.?, std.mem.asBytes(&page_hdr)) orelse break;
        if (p_read < @sizeOf(StashPageHeader)) break;

        const page_num = page_hdr.page_num;
        const item_count = page_hdr.item_count;

        var i: u32 = 0;
        while (i < item_count) : (i += 1) {
            var item_hdr: StashItemHeader = undefined;
            const i_read = d2.readFile(hFile.?, std.mem.asBytes(&item_hdr)) orelse break;
            if (i_read < @sizeOf(StashItemHeader)) break;

            if (item_hdr.data_len == 0 or item_hdr.data_len > 2048) {
                d2.logMsg("loadStashFile: Invalid data_len {d} on page {d}", .{ item_hdr.data_len, page_num });
                break;
            }

            var item_buf: [2048]u8 = undefined;
            const d_read = d2.readFile(hFile.?, item_buf[0..item_hdr.data_len]) orelse break;
            if (d_read < item_hdr.data_len) break;

            if (page_num >= 2 and page_num <= MAX_PAGES and page_num <= s.max_pages) {
                var item_hdr_buf: [64]u8 = undefined;
                @memset(&item_hdr_buf, 0);

                if (!d2.readItemHeader(&item_buf, item_hdr.data_len, &item_hdr_buf)) {
                    d2.logMsg("loadStashFile: readItemHeader failed on page {d} item {d}", .{ page_num, i });
                    continue;
                }

                var bytes_consumed: u32 = 0;
                const pItem = d2.loadItemUnit(game, &item_buf, item_hdr.data_len, &item_hdr_buf, &bytes_consumed);
                if (pItem) |item| {
                    if (item.pPath) |path| {
                        path.xPos = item_hdr.x;
                        path.yPos = item_hdr.y;
                    }
                    if (item.pUnitData) |pData| {
                        const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
                        pItemData.body_location = 0;
                        pItemData.item_location = 4;
                        pItemData.node_page = 4;
                        pItemData.game_page = 5;
                        pItemData.nPlayerGUID = pPlayer.dwUnitId;
                    }

                    // Check if parent item has socketed child items
                    const socket_count = @as(*align(1) const u32, @ptrCast(&item_hdr_buf[0x14])).*;
                    if (socket_count > 0 and bytes_consumed > 0 and bytes_consumed < item_hdr.data_len) {
                        d2.logMsg("loadStashFile: Item 0x{X:08} has {d} socketed items (total len={d}, base consumed={d})", .{
                            item.dwUnitId, socket_count, item_hdr.data_len, bytes_consumed,
                        });
                        var stream_offset = bytes_consumed;
                        var s_idx: u32 = 0;
                        while (s_idx < socket_count and stream_offset < item_hdr.data_len) : (s_idx += 1) {
                            const remaining = item_hdr.data_len - stream_offset;
                            var child_hdr_buf: [64]u8 = undefined;
                            @memset(&child_hdr_buf, 0);
                            if (!d2.readItemHeader(item_buf[stream_offset..].ptr, remaining, &child_hdr_buf)) {
                                d2.logMsg("loadStashFile: readItemHeader failed for socket {d}/{d}", .{ s_idx + 1, socket_count });
                                break;
                            }
                            var child_consumed: u32 = 0;
                            const pChild = d2.loadItemUnit(game, item_buf[stream_offset..].ptr, remaining, &child_hdr_buf, &child_consumed);
                            if (pChild) |child| {
                                d2.attachSocketItem(game, pPlayer, child, item);
                                d2.logMsg("loadStashFile: Attached socket item {d}/{d} (ID=0x{X:08}, len={d}) to parent 0x{X:08}", .{
                                    s_idx + 1, socket_count, child.dwUnitId, child_consumed, item.dwUnitId,
                                });
                            } else {
                                d2.logMsg("loadStashFile: loadItemUnit failed for socket {d}/{d}", .{ s_idx + 1, socket_count });
                            }
                            if (child_consumed == 0) break;
                            stream_offset += child_consumed;
                        }

                        // Runeword check after all sockets attached
                        if (item.pUnitData) |pData| {
                            const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
                            if ((pItemData.dwItemFlags & 0x04000000) != 0) {
                                if (d2.isRunewordComplete(item) == 0) {
                                    d2.applyRuneword(game, pPlayer, item);
                                    d2.logMsg("loadStashFile: Applied runeword properties to item 0x{X:08}", .{ item.dwUnitId });
                                }
                            }
                        }
                    }

                    const cnt = s.pages[page_num].count;
                    if (cnt < 48) {
                        s.pages[page_num].items[cnt] = StoredItem{
                            .pItem = item,
                            .x = item_hdr.x,
                            .y = item_hdr.y,
                        };
                        s.pages[page_num].count = cnt + 1;
                        total_items_loaded += 1;
                    }
                } else {
                    d2.logMsg("loadStashFile: loadItemUnit failed on page {d} at ({d},{d})", .{
                        page_num, item_hdr.x, item_hdr.y,
                    });
                }
            }
        }

    }

    s.stash_loaded = true;
    d2.logMsg("loadStashFile: Successfully loaded {d} items across pages 2..{d} for {s}", .{
        total_items_loaded, s.max_pages, std.mem.sliceTo(&s.char_name, 0),
    });
}


