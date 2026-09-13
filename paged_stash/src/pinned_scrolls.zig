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
    _ = pItem;
    return false;
}

const Pos = struct { x: u32, y: u32 };

/// Find an unoccupied 1x1 cell in the 6x8 stash grid on Page 1
fn findFreeStashSlot(pInv: *d2.Inventory) ?Pos {
    var occupied: [8][6]bool = [_][6]bool{[_]bool{false} ** 6} ** 8;
    // Pinned scroll positions are reserved
    occupied[PIN_TP_Y][PIN_TP_X] = true;
    occupied[PIN_ID_Y][PIN_ID_X] = true;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (item.pUnitData) |pData| {
            const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
            if (pItemData.node_page == 4 and !isPinnedScroll(item)) {
                if (item.pPath) |path| {
                    if (path.xPos < 6 and path.yPos < 8) {
                        occupied[path.yPos][path.xPos] = true;
                    }
                }
            }
        }
        curr = next;
    }

    var y: u32 = 0;
    while (y < 8) : (y += 1) {
        var x: u32 = 0;
        while (x < 6) : (x += 1) {
            if (!occupied[y][x]) {
                return Pos{ .x = x, .y = y };
            }
        }
    }
    return null;
}

/// Relocate an existing non-pinned item if it sits at (x,y)
fn relocateItemIfConflict(pInv: *d2.Inventory, x: u32, y: u32) void {
    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (!isPinnedScroll(item)) {
            if (item.pUnitData) |pData| {
                const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
                if (pItemData.node_page == 4) {
                    if (item.pPath) |path| {
                        if (path.xPos == x and path.yPos == y) {
                            if (findFreeStashSlot(pInv)) |free_pos| {
                                path.xPos = free_pos.x;
                                path.yPos = free_pos.y;
                                d2.logMsg("Relocated conflict item from ({d},{d}) to ({d},{d})", .{ x, y, free_pos.x, free_pos.y });
                            }
                        }
                    }
                }
            }
        }
        curr = next;
    }
}

/// Ensure the two pinned scrolls exist in the stash at (4,7) and (5,7)
pub fn ensurePinnedScrolls(pGame: ?*anyopaque, pPlayer: *d2.UnitAny) void {
    _ = pGame;
    _ = pPlayer;
    return;
}

fn spawnPinnedScroll(pGame: ?*anyopaque, pPlayer: *d2.UnitAny, itemCode: u32, x: u32, y: u32) void {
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

    d2.logMsg("Spawned pinned scroll 0x{X:08} at ({d},{d}) (GUID 0x{X:08})", .{
        itemCode, x, y, pItem.dwUnitId,
    });

    // Sync to client
    d2.sendItemAddPacket(pPlayer, pItem);
}

fn getNextItem(pItem: *d2.UnitAny) ?*d2.UnitAny {
    const pData = pItem.pUnitData orelse return null;
    const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
    return pItemData.pNextItem;
}

/// Handle Packet 0x13 (Interact with Entity / Stash Chest)
pub fn onInteractPacket(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) void {
    _ = pPacket;
    _ = nPacketLen;
    if (pGame == 0 or pPlayer == 0) return;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    if (pPlayerUnit.pInventory == null) return;

    d2.logMsg("onInteractPacket [0x13]: pPlayer=0x{X:08}", .{pPlayer});

    const s = stash.getOrCreateSession(pPlayerUnit, @ptrFromInt(pGame));
    if (!s.stash_loaded) {
        stash.loadStashFile(@ptrFromInt(pGame), pPlayerUnit, s);
    }
    if (s.max_pages > 1 and stash.g_config.enable_pinned_scrolls) {
        ensurePinnedScrolls(@ptrFromInt(pGame), pPlayerUnit);
    }
}

/// Handle Packet 0x5D (Client Ping / Keep-alive — fires immediately on connect and every few seconds)
pub fn onPingPacket(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) void {
    _ = pPacket;
    _ = nPacketLen;
    if (pGame == 0 or pPlayer == 0) return;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    if (pPlayerUnit.pInventory == null) return;

    const s = stash.getOrCreateSession(pPlayerUnit, @ptrFromInt(pGame));
    if (!s.stash_loaded) {
        stash.loadStashFile(@ptrFromInt(pGame), pPlayerUnit, s);
    }
    if (s.max_pages > 1 and stash.g_config.enable_pinned_scrolls) {
        ensurePinnedScrolls(@ptrFromInt(pGame), pPlayerUnit);
    }
}

/// Handle Packet 0x20 (Right-click use item)
/// Returns 1 if handled by pinned scroll (suppress vanilla use), 0 otherwise.
pub fn handleItemUse(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) i32 {
    _ = nPacketLen;
    if (pPacket == 0 or pPlayer == 0) return 0;

    const pkt_bytes: [*]const u8 = @ptrFromInt(pPacket);
    if (pkt_bytes[0] != 0x20) return 0;

    // Extract dwItemId from packet [1..4]
    const pItemGuid: *align(1) const u32 = @ptrCast(&pkt_bytes[1]);
    const item_guid = pItemGuid.*;

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const pInv = pPlayerUnit.pInventory orelse return 0;

    var curr = pInv.pFirstItem;
    while (curr) |item| {
        const next = getNextItem(item);
        if (item.dwUnitId == item_guid) {
            if (isPinnedScroll(item)) {
                d2.logMsg("handleItemUse [0x20]: Clicked pinned scroll (GUID 0x{X:08})", .{item_guid});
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
