const std = @import("std");
const d2 = @import("d2engine.zig");
const stash = @import("stash_manager.zig");
const pinned = @import("pinned_scrolls.zig");

/// Parse and handle Packet 0x14 / 0x15 (Player chat message)
/// Returns 1 if handled as stash command (mute/suppress chat broadcast), 0 otherwise.
pub fn onChatPacket(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) i32 {
    if (pPacket == 0 or pPlayer == 0 or nPacketLen < 4) return 0;

    const pkt_bytes: [*]const u8 = @ptrFromInt(pPacket);
    const opcode = pkt_bytes[0];
    if (opcode != 0x14 and opcode != 0x15) return 0;

    // Chat string starts at offset 3
    const max_len = @min(nPacketLen - 3, 255);
    const raw_msg = pkt_bytes[3 .. 3 + max_len];
    const msg = std.mem.sliceTo(raw_msg, 0);

    if (msg.len == 0) return 0;

    d2.logMsg("onChatPacket [0x{X:02}]: msg='{s}' (pPlayer=0x{X:08})", .{ opcode, msg, pPlayer });

    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    const prefix = stash.g_config.command_prefix;

    if (msg[0] != prefix) return 0; // Not a command

    d2.logMsg("Stash command detected: '{s}'", .{msg});

    // Ensure scrolls exist if whitelisted
    const s = stash.getOrCreateSession(pPlayerUnit, @ptrFromInt(pGame));
    if (s.max_pages > 1 and stash.g_config.enable_pinned_scrolls) {
        pinned.ensurePinnedScrolls(@ptrFromInt(pGame), pPlayerUnit);
    }

    const cmd_text = std.mem.trim(u8, msg[1..], " \t\r\n");

    // 1. Check for ".p+" or ".next" or ".+"
    if (std.mem.eql(u8, cmd_text, "p+") or
        std.mem.eql(u8, cmd_text, "+") or
        std.mem.eql(u8, cmd_text, "next"))
    {
        stash.turnPage(@ptrFromInt(pGame), pPlayerUnit, 1);
        return 1;
    }

    // 2. Check for ".p-" or ".prev" or ".-"
    if (std.mem.eql(u8, cmd_text, "p-") or
        std.mem.eql(u8, cmd_text, "-") or
        std.mem.eql(u8, cmd_text, "prev"))
    {
        stash.turnPage(@ptrFromInt(pGame), pPlayerUnit, -1);
        return 1;
    }

    // 3. Check for ".stash" status query
    if (std.mem.eql(u8, cmd_text, "stash") or std.mem.eql(u8, cmd_text, "page")) {
        var buf: [128]u8 = undefined;
        const info = std.fmt.bufPrint(&buf, "[Stash] Page {d} / {d} (Capacity: {d} pages)", .{
            s.current_page,
            s.max_pages,
            s.max_pages,
        }) catch return 1;
        d2.sendServerMessage(pPlayer, info, 0x02);
        return 1;
    }

    // 4. Check for ".page <N>" or ".p <N>"
    if (std.mem.startsWith(u8, cmd_text, "page ") or std.mem.startsWith(u8, cmd_text, "p ")) {
        const space_idx = std.mem.indexOfScalar(u8, cmd_text, ' ') orelse return 1;
        const num_str = std.mem.trim(u8, cmd_text[space_idx + 1 ..], " \t\r\n");
        const target_p = std.fmt.parseInt(u32, num_str, 10) catch {
            d2.sendServerMessage(pPlayer, "[Stash] Usage: .page <number> (e.g. .page 5)", 0x02);
            return 1;
        };
        stash.jumpToPage(@ptrFromInt(pGame), pPlayerUnit, target_p);
        return 1;
    }

    return 0; // Not a stash command, pass to vanilla
}
