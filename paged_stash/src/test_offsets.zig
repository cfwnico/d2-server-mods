const std = @import("std");
const d2 = @import("d2engine.zig");

pub fn main() void {
    std.debug.print("ItemData size: {d}\n", .{@sizeOf(d2.ItemData)});
    std.debug.print("body_location: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "body_location")});
    std.debug.print("item_location: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "item_location")});
    std.debug.print("pOwnerInventory: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "pOwnerInventory")});
    std.debug.print("pPrevItem: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "pPrevItem")});
    std.debug.print("pNextItem: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "pNextItem")});
    std.debug.print("game_page: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "game_page")});
    std.debug.print("node_page: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "node_page")});
    std.debug.print("pPrevItemInPage: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "pPrevItemInPage")});
    std.debug.print("pNextItemInPage: 0x{X:02}\n", .{@offsetOf(d2.ItemData, "pNextItemInPage")});
}
