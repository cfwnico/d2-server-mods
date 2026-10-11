const std = @import("std");
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const logger = @import("logger.zig");

pub var g_config: cfg.Config = cfg.Config{};

fn getPlayerName(pClient: usize) []const u8 {
    if (d2.getPlayerFromClient(@ptrFromInt(pClient), 1)) |pPlayer| {
        if (pPlayer.pPlayerData) |pData| {
            return std.mem.sliceTo(&pData.szName, 0);
        }
    }
    return "Unknown";
}

/// Called during client join event at 0x0052D6F2 (inside D2GAME_ClientJoin).
/// Pushes configured join announcements to the newly joined player.
pub fn onPlayerJoin(pGame: *d2.D2GameStrc, pClient: usize) callconv(.c) void {
    _ = pGame;
    if (pClient <= 0x10000) return;

    // Hot-reload check on join
    if (cfg.reloadIfChanged()) |new_cfg| {
        g_config = new_cfg;
    }

    if (!g_config.enabled or !g_config.join.enabled or g_config.join.count == 0) {
        return;
    }

    const name = if (g_config.log_verbose) getPlayerName(pClient) else "";

    var i: u32 = 0;
    while (i < g_config.join.count) : (i += 1) {
        const item = &g_config.join.items[i];
        if (item.packet_len > 0) {
            d2.sendPacketToClient(pClient, item.packetSlice(), item.color);
        }
    }

    if (g_config.log_verbose) {
        logger.logMsg("Player '{s}' joined game: sent {d} join announcement(s)\n", .{ name, g_config.join.count });
    }
}

/// Called each frame during QSERVER_TickAllGames at 0x0052FD19.
/// Evaluates room lifetime frames against the periodic interval and broadcasts announcements.
pub fn onGameTick(pGame: *d2.D2GameStrc) callconv(.c) void {
    const frame = pGame.dwGameFrame;

    // Periodically check if INI was modified (every 50 frames ~ 2 seconds)
    if (frame % 50 == 0) {
        if (cfg.reloadIfChanged()) |new_cfg| {
            g_config = new_cfg;
        }
    }

    if (!g_config.enabled or !g_config.periodic.enabled or g_config.periodic.count == 0) {
        return;
    }

    const interval_sec = g_config.periodic.interval_seconds;
    if (interval_sec == 0) return;

    const interval_frames = interval_sec * 25; // 25 fps
    if (interval_frames == 0) return;

    // Check if the current frame matches the periodic interval (fires exactly once per interval)
    if (frame > 0 and (frame % interval_frames == 0)) {
        const count = g_config.periodic.count;

        switch (g_config.periodic.mode) {
            0 => {
                // Mode 0: Sequential Round-Robin
                const cycle_num = frame / interval_frames;
                const idx = (cycle_num - 1) % count;
                const item = &g_config.periodic.items[idx];
                if (item.packet_len > 0) {
                    d2.broadcastGameMessage(pGame, item.packetSlice(), item.color);
                    if (g_config.log_verbose) {
                        logger.logMsg("Periodic broadcast (frame {d}, mode=sequential, item {d}/{d}): \"{s}\"\n", .{
                            frame,
                            idx + 1,
                            count,
                            item.logSlice(),
                        });
                    }
                }
            },
            1 => {
                // Mode 1: Pseudo-Random Selection
                // Seed using frame count mixed with Weyl constant 0x9E3779B9
                const pseudo_rand = (frame ^ 0x9E3779B9) *% 1103515245 +% 12345;
                const idx = (pseudo_rand >> 16) % count;
                const item = &g_config.periodic.items[idx];
                if (item.packet_len > 0) {
                    d2.broadcastGameMessage(pGame, item.packetSlice(), item.color);
                    if (g_config.log_verbose) {
                        logger.logMsg("Periodic broadcast (frame {d}, mode=random, item {d}/{d}): \"{s}\"\n", .{
                            frame,
                            idx + 1,
                            count,
                            item.logSlice(),
                        });
                    }
                }
            },
            2 => {
                // Mode 2: Broadcast All items in sequence
                var j: u32 = 0;
                while (j < count) : (j += 1) {
                    const item = &g_config.periodic.items[j];
                    if (item.packet_len > 0) {
                        d2.broadcastGameMessage(pGame, item.packetSlice(), item.color);
                    }
                }
                if (g_config.log_verbose) {
                    logger.logMsg("Periodic broadcast (frame {d}, mode=all): broadcast {d} item(s)\n", .{ frame, count });
                }
            },
            else => {
                // Default: Play item 0
                const item = &g_config.periodic.items[0];
                if (item.packet_len > 0) {
                    d2.broadcastGameMessage(pGame, item.packetSlice(), item.color);
                }
            },
        }
    }
}
