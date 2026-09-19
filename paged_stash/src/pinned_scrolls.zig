const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const stash = @import("stash_manager.zig");

// Item codes in D2 (4-byte ASCII packed in little-endian):
// 'tsc ' = Town Portal Scroll
// 'isc ' = Identify Scroll
pub const CODE_TSC: u32 = @as(u32, 't') | (@as(u32, 's') << 8) | (@as(u32, 'c') << 16) | (@as(u32, ' ') << 24);
pub const CODE_ISC: u32 = @as(u32, 'i') | (@as(u32, 's') << 8) | (@as(u32, 'c') << 16) | (@as(u32, ' ') << 24);

pub const PIN_TP_X: u32 = 4;
pub const PIN_TP_Y: u32 = 7;
pub const PIN_ID_X: u32 = 5;
pub const PIN_ID_Y: u32 = 7;

/// Check if an item unit is one of our pinned virtual button scrolls
pub fn isPinnedScroll(pItem: *d2.UnitAny) bool {
    if (pItem.dwType != 4) return false;
    const pData = pItem.pUnitData orelse return false;
    const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
    if (pItemData.dwSeed[0] != d2.PINNED_SCROLL_SEED) return false;

    if (pItem.pPath) |path| {
        if ((path.xPos == PIN_TP_X and path.yPos == PIN_TP_Y) or
            (path.xPos == PIN_ID_X and path.yPos == PIN_ID_Y))
        {
            return true;
        }
    }
    return false;
}

pub const Pos = struct { x: u32, y: u32 };

/// Check if an item at (item_x, item_y) with size (w, h) overlaps (4,7) or (5,7)
pub fn checkItemCollidesWithPins(item_x: u32, item_y: u32, w: u8, h: u8) bool {
    var dy: u32 = 0;
    while (dy < h) : (dy += 1) {
        var dx: u32 = 0;
        while (dx < w) : (dx += 1) {
            const cx = item_x + dx;
            const cy = item_y + dy;
            if ((cx == PIN_TP_X and cy == PIN_TP_Y) or (cx == PIN_ID_X and cy == PIN_ID_Y)) {
                return true;
            }
        }
    }
    return false;
}

/// Find a free (w x h) slot on target_page (Pages 2..max_pages)
pub fn findFreeSlotOnPage(s: *stash.PlayerSession, target_page: u32, w: u8, h: u8) ?Pos {
    if (target_page > s.max_pages or target_page > stash.MAX_PAGES) return null;
    const page_store = &s.pages[target_page];

    var occupied: [8][6]bool = [_][6]bool{[_]bool{false} ** 6} ** 8;
    // (4, 7) and (5, 7) are reserved for scrolls across all pages
    occupied[PIN_TP_Y][PIN_TP_X] = true;
    occupied[PIN_ID_Y][PIN_ID_X] = true;

    // Mark cells occupied by items already stored on target_page
    for (page_store.items[0..page_store.count]) |st| {
        const dims = d2.getItemDimensions(st.pItem);
        var dy: u32 = 0;
        while (dy < dims.h) : (dy += 1) {
            var dx: u32 = 0;
            while (dx < dims.w) : (dx += 1) {
                const ox = st.x + dx;
                const oy = st.y + dy;
                if (ox < 6 and oy < 8) {
                    occupied[oy][ox] = true;
                }
            }
        }
    }

    // Search for the first top-left (x, y) where the (w x h) rectangle fits
    var y: u32 = 0;
    while (y + h <= 8) : (y += 1) {
        var x: u32 = 0;
        while (x + w <= 6) : (x += 1) {
            var fits = true;
            var dy: u32 = 0;
            check_loop: while (dy < h) : (dy += 1) {
                var dx: u32 = 0;
                while (dx < w) : (dx += 1) {
                    if (occupied[y + dy][x + dx]) {
                        fits = false;
                        break :check_loop;
                    }
                }
            }
            if (fits) {
                return Pos{ .x = x, .y = y };
            }
        }
    }

    return null;
}

/// Relocate any non-pinned item sitting on or overlapping (4,7) or (5,7) to Page 2
pub fn resolveStashCollisions(pPlayer: *d2.UnitAny, s: *stash.PlayerSession) void {
    const pInv = pPlayer.pInventory orelse return;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (d2.isStashItem(item) and !isPinnedScroll(item)) {
            if (item.pPath) |path| {
                const dims = d2.getItemDimensions(item);
                if (checkItemCollidesWithPins(path.xPos, path.yPos, dims.w, dims.h)) {
                    d2.logDebug("Found conflict item 0x{X:08} ({d}x{d}) at ({d},{d}) on Page 1", .{
                        item.dwUnitId, dims.w, dims.h, path.xPos, path.yPos,
                    });

                    // Search for free slot on Page 2 (or Page 3.. if Page 2 is full)
                    var target_p: u32 = 2;
                    var placed_pos: ?Pos = null;
                    while (target_p <= s.max_pages and target_p <= stash.MAX_PAGES) : (target_p += 1) {
                        if (findFreeSlotOnPage(s, target_p, dims.w, dims.h)) |pos| {
                            placed_pos = pos;
                            break;
                        }
                    }

                    if (placed_pos) |pos| {
                        d2.logDebug("Displacing conflict item 0x{X:08} from Page 1 ({d},{d}) to Page {d} ({d},{d})", .{
                            item.dwUnitId, path.xPos, path.yPos, target_p, pos.x, pos.y,
                        });

                        // 1. Unlink and remove from client screen
                        d2.sendItemRemovePacket(pPlayer, item);
                        _ = d2.removeItem(pInv, item);

                        // 2. Update position
                        path.xPos = pos.x;
                        path.yPos = pos.y;

                        // 3. Store into target page
                        const pStore = &s.pages[target_p];
                        if (pStore.count < 48) {
                            pStore.items[pStore.count] = stash.StoredItem{
                                .pItem = item,
                                .x = pos.x,
                                .y = pos.y,
                            };
                            pStore.count += 1;
                        }

                        // 4. In-game gold notification
                        d2.sendServerMessage(@intFromPtr(pPlayer), "[Stash] Equipment moved to next page to reserve scroll slots.", 0x04);

                        // 5. Commit immediately to .stash
                        s.is_dirty = true;
                        stash.saveStashFile(pPlayer, s);
                    } else {
                        d2.logMsg("CRITICAL: Failed to find free space for conflict item 0x{X:08} across pages 2..{d}!", .{
                            item.dwUnitId, s.max_pages,
                        });
                    }
                }
            }
        }
        curr = next;
    }
}

/// Remove pinned scrolls from player stash if the feature is disabled in config
pub fn removePinnedScrollsIfDisabled(pPlayer: *d2.UnitAny) void {
    if (stash.g_config.enable_pinned_scrolls) return;
    const pInv = pPlayer.pInventory orelse return;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (isPinnedScroll(item)) {
            _ = d2.removeItem(pInv, item);
            d2.sendItemRemovePacket(pPlayer, item);
            d2.logMsg("removePinnedScrollsIfDisabled: removed pinned scroll GUID 0x{X:08}", .{item.dwUnitId});
        }
        curr = next;
    }
}

/// Ensure the two pinned scrolls exist in the stash at (4,7) and (5,7)
pub fn ensurePinnedScrolls(pGame: ?*anyopaque, pPlayer: *d2.UnitAny) void {
    if (pGame == null) return;
    const pInv = pPlayer.pInventory orelse return;

    const s = stash.getOrCreateSession(pPlayer, pGame);
    if (!s.stash_loaded) {
        stash.loadStashFile(pGame, pPlayer, s);
    }
    if (s.max_pages <= 1 or !stash.g_config.enable_pinned_scrolls) {
        removePinnedScrollsIfDisabled(pPlayer);
        return;
    }

    var has_tp = false;
    var has_id = false;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (isPinnedScroll(item)) {
            if (item.pPath) |path| {
                if (path.xPos == PIN_TP_X and path.yPos == PIN_TP_Y) has_tp = true;
                if (path.xPos == PIN_ID_X and path.yPos == PIN_ID_Y) has_id = true;
            }
        }
        curr = next;
    }

    if (has_tp and has_id) return;

    // Resolve any conflicting equipment sitting on (4,7) or (5,7) on Page 1
    resolveStashCollisions(pPlayer, s);

    // Spawn TP scroll at (4,7) if missing
    if (!has_tp) {
        spawnPinnedScroll(pGame, pPlayer, CODE_TSC, PIN_TP_X, PIN_TP_Y);
    }

    // Spawn ID scroll at (5,7) if missing
    if (!has_id) {
        spawnPinnedScroll(pGame, pPlayer, CODE_ISC, PIN_ID_X, PIN_ID_Y);
    }
}

fn spawnPinnedScroll(pGame: ?*anyopaque, pPlayer: *d2.UnitAny, itemCode: u32, x: u32, y: u32) void {
    const pInv = pPlayer.pInventory orelse return;
    const pItem = d2.generateItemUnit(pGame, pPlayer, itemCode, 1) orelse {
        d2.logMsg("Failed to generate pinned scroll for code 0x{X:08}!", .{itemCode});
        return;
    };

    // Set pinned seed and properties
    if (pItem.pUnitData) |pData| {
        const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
        pItemData.dwSeed[0] = d2.PINNED_SCROLL_SEED;
        pItemData.node_page = 4; // Stash
        pItemData.item_location = 0;
    }

    if (pItem.pPath) |pPath| {
        pPath.xPos = x;
        pPath.yPos = y;
    }

    // Link item into pInv at (x, y) page 4 (Stash)
    if (!d2.placeItem(pInv, pItem, x, y, 4)) {
        d2.logMsg("Warning: d2.placeItem failed for pinned scroll 0x{X:08} at ({d},{d})", .{ itemCode, x, y });
    }

    d2.logMsg("Spawned pinned scroll 0x{X:08} at ({d},{d}) (GUID 0x{X:08})", .{
        itemCode, x, y, pItem.dwUnitId,
    });

    // Sync to client
    d2.sendItemAddPacket(pPlayer, pItem);
}

// Temporary storage during .d2s serialization (thread-local for multi-game safety)
threadlocal var s_pinned_tp: ?*d2.UnitAny = null;
threadlocal var s_pinned_id: ?*d2.UnitAny = null;

/// Unlink pinned scrolls from pInv so Blizzard's SaveToFileBnet never serializes them to .d2s
pub fn unlinkPinnedScrollsForSave(pPlayer: *d2.UnitAny) void {
    const pInv = pPlayer.pInventory orelse return;
    s_pinned_tp = null;
    s_pinned_id = null;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (isPinnedScroll(item)) {
            if (item.pPath) |path| {
                if (path.xPos == PIN_TP_X and path.yPos == PIN_TP_Y) {
                    s_pinned_tp = item;
                    _ = d2.removeItem(pInv, item);
                } else if (path.xPos == PIN_ID_X and path.yPos == PIN_ID_Y) {
                    s_pinned_id = item;
                    _ = d2.removeItem(pInv, item);
                }
            }
        }
        curr = next;
    }
}

/// Re-link pinned scrolls back into pInv after SaveToFileBnet finishes
pub fn relinkPinnedScrollsAfterSave(pPlayer: *d2.UnitAny) void {
    const pInv = pPlayer.pInventory orelse return;

    if (s_pinned_tp) |tp| {
        _ = d2.placeItem(pInv, tp, PIN_TP_X, PIN_TP_Y, 4);
    }
    if (s_pinned_id) |id| {
        _ = d2.placeItem(pInv, id, PIN_ID_X, PIN_ID_Y, 4);
    }
    s_pinned_tp = null;
    s_pinned_id = null;
}

fn getNextItem(pItem: *d2.UnitAny) ?*d2.UnitAny {
    const pData = pItem.pUnitData orelse return null;
    const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
    return pItemData.pNextItem;
}

/// Handle Packet 0x13 (Interact with Entity / Stash Chest)
/// Only triggers stash logic for Object interactions (entity_type == 2, class 267 = bank).
pub fn onInteractPacket(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) void {
    if (pGame == 0 or pPlayer == 0 or pPacket == 0 or nPacketLen < 9) return;

    // Packet 0x13 layout: [opcode: 1][entity_type: 4][entity_id: 4]
    const pkt_bytes: [*]const u8 = @ptrFromInt(pPacket);
    const entity_type: u32 = @as(*align(1) const u32, @ptrCast(&pkt_bytes[1])).*;
    const entity_id: u32 = @as(*align(1) const u32, @ptrCast(&pkt_bytes[5])).*;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const s = stash.getSession(pPlayerUnit);

    if (entity_type != 2) {
        // Non-object interaction (NPC dialog, monster, item on ground)
        if (s) |session| session.is_stash_open = false;
        return;
    }

    // Check if target object is the Stash chest (class 267 = bank)
    const pTarget = d2.getUnit(@ptrFromInt(pGame), 2, entity_id);
    if (pTarget) |target| {
        if (target.dwTxtFileNo == 267) {
            const session = s orelse stash.getOrCreateSession(pPlayerUnit, @ptrFromInt(pGame));
            session.is_stash_open = true;
            session.stash_guid = entity_id;
            if (d2.getObjectPos(target)) |pos| {
                session.stash_x = pos.x;
                session.stash_y = pos.y;
            } else if (d2.getPlayerPos(pPlayerUnit)) |pos| {
                session.stash_x = pos.x;
                session.stash_y = pos.y;
            }
            d2.logDebug("Player {s} opened stash chest (GUID 0x{X:08}, pos=({d},{d}))", .{
                std.mem.sliceTo(&session.char_name, 0),
                entity_id,
                session.stash_x,
                session.stash_y,
            });

            if (pPlayerUnit.pInventory != null) {
                if (!session.stash_loaded) {
                    stash.loadStashFile(@ptrFromInt(pGame), pPlayerUnit, session);
                }
                if (session.max_pages > 1) {
                    if (stash.g_config.enable_pinned_scrolls) {
                        ensurePinnedScrolls(@ptrFromInt(pGame), pPlayerUnit);
                    } else {
                        removePinnedScrollsIfDisabled(pPlayerUnit);
                    }
                }
            }
            return;
        }
    }

    // Interacted with non-stash object (waypoint, chest, well, portal)
    if (s) |session| session.is_stash_open = false;
}

/// Handle Packet 0x19 (Pick up item to cursor)
/// Returns 1 if handled/blocked by pinned scroll, 0 to allow normal pickup.
pub fn handleItemPickup(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) i32 {
    if (!stash.g_config.enable_pinned_scrolls) return 0;
    _ = pGame;
    _ = nPacketLen;
    if (pPacket == 0 or pPlayer == 0) return 0;

    const pkt_bytes: [*]const u8 = @ptrFromInt(pPacket);
    if (pkt_bytes[0] != 0x19) return 0;

    const pItemGuid: *align(1) const u32 = @ptrCast(&pkt_bytes[1]);
    const item_guid = pItemGuid.*;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const pInv = pPlayerUnit.pInventory orelse return 0;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (item.dwUnitId == item_guid) {
            if (isPinnedScroll(item)) {
                d2.logMsg("handleItemPickup [0x19]: Blocked pickup of pinned scroll (GUID 0x{X:08})", .{item_guid});
                d2.sendItemAddPacket(pPlayerUnit, item);
                return 1; // Block Blizzard's 0x0054ACD0 handler!
            }
            break;
        }
        curr = next;
    }

    return 0; // Not a pinned scroll, let vanilla handle
}

/// Handle Packet 0x1F (Swap item on cursor with item in container)
/// Returns 1 if handled/blocked by pinned scroll, 0 to allow normal swap.
pub fn handleItemSwap(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) i32 {
    if (!stash.g_config.enable_pinned_scrolls) return 0;
    _ = pGame;
    _ = nPacketLen;
    if (pPacket == 0 or pPlayer == 0) return 0;

    const pkt_bytes: [*]const u8 = @ptrFromInt(pPacket);
    if (pkt_bytes[0] != 0x1F) return 0;

    // Packet 0x1F layout: [0x1F] [cursor_guid: 4] [stash_guid: 4] [x: 4] [y: 4]
    const pCursorGuid: *align(1) const u32 = @ptrCast(&pkt_bytes[1]);
    const pStashGuid: *align(1) const u32 = @ptrCast(&pkt_bytes[5]);
    const cursor_guid = pCursorGuid.*;
    const stash_guid = pStashGuid.*;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const pInv = pPlayerUnit.pInventory orelse return 0;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (item.dwUnitId == stash_guid or item.dwUnitId == cursor_guid) {
            if (isPinnedScroll(item)) {
                d2.logMsg("handleItemSwap [0x1F]: Blocked swap with pinned scroll (GUID 0x{X:08})", .{item.dwUnitId});
                d2.sendItemAddPacket(pPlayerUnit, item);
                return 1; // Block Blizzard's 0x0054B0F0 handler!
            }
        }
        curr = next;
    }

    return 0; // Not a pinned scroll, let vanilla handle
}

/// Handle Packet 0x20 and Packet 0x26 (Right-click use item)
/// Returns 1 if handled by pinned scroll (suppress vanilla use), 0 otherwise.
pub fn handleItemUse(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) i32 {
    if (!stash.g_config.enable_pinned_scrolls) return 0;
    _ = nPacketLen;
    if (pPacket == 0 or pPlayer == 0) return 0;

    const pkt_bytes: [*]const u8 = @ptrFromInt(pPacket);
    const op = pkt_bytes[0];
    if (op != 0x20 and op != 0x26) return 0;

    // Both 0x20 and 0x26 store dwItemId at offset [1..4]
    const pItemGuid: *align(1) const u32 = @ptrCast(&pkt_bytes[1]);
    const item_guid = pItemGuid.*;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const pInv = pPlayerUnit.pInventory orelse return 0;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (item.dwUnitId == item_guid) {
            if (isPinnedScroll(item)) {
                d2.logMsg("handleItemUse [0x{X:02}]: Clicked pinned scroll (GUID 0x{X:08})", .{ op, item_guid });
                if (item.pPath) |path| {
                    if (path.xPos == PIN_TP_X and path.yPos == PIN_TP_Y) {
                        // Left scroll: Previous Page
                        stash.turnPage(@ptrFromInt(pGame), pPlayerUnit, -1);
                        return 1; // Handled, block vanilla use
                    } else if (path.xPos == PIN_ID_X and path.yPos == PIN_ID_Y) {
                        // Right scroll: Next Page
                        stash.turnPage(@ptrFromInt(pGame), pPlayerUnit, 1);
                        return 1; // Handled, block vanilla use
                    }
                }
            }
            break;
        }
        curr = next;
    }

    return 0; // Not a pinned scroll, let vanilla handle it
}
