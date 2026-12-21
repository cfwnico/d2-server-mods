const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg_mod = @import("config.zig");
const dc_core = @import("dc_core.zig");
const prng_mod = @import("prng.zig");
const logger = @import("logger.zig");

// ============================================================================
// Pure Domain Tables & Packet Parsing (In-Process)
// ============================================================================

// 170 elite base codes (from weapons.txt, armor.txt, misc.txt) as sorted little-endian u32 for binary search.
// Each u32 packs a 4-byte item code, e.g. "7ar " -> 0x20726137 (little-endian).
const elite_codes_sorted = [_]u32{
    0x20316D63, 0x20326D63, 0x20336963, 0x20336D63, 0x20376237, 0x20376837, 0x20376C36, 0x20376D37,
    0x20376F37, 0x20377037, 0x20377336, 0x20377337, 0x20386237, 0x20387337, 0x20396875, 0x20613237,
    0x20616237, 0x20616575, 0x20616737, 0x20616837, 0x20616A37, 0x20616C37, 0x20616C75, 0x20616D37,
    0x20617037, 0x20617437, 0x20617737, 0x20626162, 0x20626170, 0x2062626F, 0x20626336, 0x2062656E,
    0x20626637, 0x20626836, 0x20626875, 0x20626C36, 0x20626C75, 0x20626D61, 0x20626D75, 0x20627264,
    0x20627336, 0x20627337, 0x20627475, 0x20627675, 0x20627737, 0x20636162, 0x20636170, 0x2063626F,
    0x20636637, 0x20636875, 0x20636C75, 0x20636D61, 0x20636D75, 0x20637264, 0x20637337, 0x20637475,
    0x20637575, 0x20637675, 0x20637737, 0x20646162, 0x20646170, 0x2064626F, 0x2064656E, 0x20646737,
    0x20646C75, 0x20646D61, 0x20647264, 0x20647737, 0x20656162, 0x20656170, 0x2065626F, 0x2065656E,
    0x20656D61, 0x20657264, 0x20666162, 0x20666170, 0x2066626F, 0x2066656E, 0x20666D61, 0x20667264,
    0x20667837, 0x20676437, 0x2067656E, 0x20676875, 0x20676C75, 0x20676D75, 0x20676E75, 0x20677275,
    0x20677475, 0x20677675, 0x20683237, 0x20687375, 0x20687475, 0x20687737, 0x20696437, 0x20696737,
    0x20697037, 0x20697575, 0x206B6237, 0x206B7075, 0x206B7375, 0x206B7437, 0x206C6237, 0x206C6337,
    0x206C6375, 0x206C6637, 0x206C6737, 0x206C6875, 0x206C6D75, 0x206C7075, 0x206C7575, 0x206D6337,
    0x206D6737, 0x206D6875, 0x206D6C75, 0x206D7337, 0x206E6875, 0x206E6972, 0x206E7275, 0x206E7737,
    0x206F7637, 0x20706175, 0x20706B75, 0x20706D37, 0x20707337, 0x20707475, 0x20726137, 0x20726175,
    0x20726237, 0x20726337, 0x20726B37, 0x20727137, 0x20727337, 0x20727437, 0x20736236, 0x20736237,
    0x20736336, 0x20736337, 0x20736737, 0x20736C36, 0x20736C37, 0x20737137, 0x20737275, 0x20737336,
    0x20737337, 0x20737437, 0x20737475, 0x20737736, 0x20737737, 0x20746237, 0x20746975, 0x20746C75,
    0x20746D37, 0x20747337, 0x20756D61, 0x20757475, 0x20776237, 0x2077656A, 0x20776737, 0x20776C36,
    0x20776C37, 0x20776F75, 0x20777336, 0x20777437, 0x20777937, 0x20786137, 0x20786836, 0x20786C36,
    0x20786D36, 0x20787236,
};

comptime {
    for (1..elite_codes_sorted.len) |i| {
        std.debug.assert(elite_codes_sorted[i - 1] < elite_codes_sorted[i]);
    }
}

/// Check if an item code belongs to the elite/jewelry set using binary search (O(log n)).
pub fn isElite(code: [4]u8) bool {
    const key = std.mem.readInt(u32, &code, .little);
    var lo: usize = 0;
    var hi: usize = elite_codes_sorted.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (elite_codes_sorted[mid] < key) {
            lo = mid + 1;
        } else if (elite_codes_sorted[mid] > key) {
            hi = mid;
        } else {
            return true;
        }
    }
    return false;
}

pub const SellPacket = struct {
    npc_id: u32,
    item_id: u32,
};

/// Single-source Packet 0x33 parser (strict 17-byte C2S NpcSell frame).
pub fn parseSellPacket(bytes: []const u8) ?SellPacket {
    if (bytes.len != 0x11 or bytes[0] != 0x33) return null;
    return .{
        .npc_id = std.mem.readInt(u32, bytes[1..5], .little),
        .item_id = std.mem.readInt(u32, bytes[5..9], .little),
    };
}

// ============================================================================
// Bilingual Announcements (Chinese + English, 2 clean lines per notice)
// ============================================================================

const MSG_DC_WALK_CN = "暗黑破坏神出现在地表";
const MSG_DC_WALK_EN = "Diablo Walks the Earth";
const MSG_SHOP_FULL_CN = "[符文置换] 商人杂项页已满！请先买走部分物品腾出空间。";
const MSG_SHOP_FULL_EN = "[Rune Exchange] Shop is full! Please buy some items to free space.";

// ============================================================================
// Deep Unified Coordinator (Seam-Injected Runtime)
// ============================================================================

pub const SellContext = struct {
    game_token: u32,
    game_difficulty: u8,
    npc_ptr: usize,
    npc_class_id: u32,
    npc_id: u32,
    item_ptr: usize,
    item_id: u32,
    item_code: [4]u8,
    item_quality: u32,
    account: []const u8,
    character: []const u8,
};

pub fn Coordinator(comptime Runtime: type) type {
    return struct {
        const Self = @This();

        config: cfg_mod.Config = .{},
        rng: prng_mod.Prng = .{},
        dc_registry: dc_core.DCRegistry = .{},

        fn refreshConfigLocked(self: *Self, rt: *Runtime) cfg_mod.Config {
            if (rt.reloadConfigIfChanged()) |new_cfg| {
                self.config = new_cfg;
                var sum_buf: [256]u8 = undefined;
                const summary = self.config.formatSummary(&sum_buf);
                rt.logSystem("Config hot-reloaded: {s}\n", .{summary});
            }
            return self.config;
        }

        fn sendBilingualPlayer(rt: *Runtime, pPlayer: usize, cn: []const u8, en: []const u8, color: u8) void {
            rt.sendPlayerMsg(pPlayer, cn, color);
            rt.sendPlayerMsg(pPlayer, en, color);
        }

        fn broadcastBilingualRoom(rt: *Runtime, pGame: usize, cn: []const u8, en: []const u8, color: u8) void {
            rt.broadcastRoomMsg(pGame, cn, color);
            rt.broadcastRoomMsg(pGame, en, color);
        }

        /// Unified non-buyback sell sequence shared by DC and Rune Exchange:
        /// 1) Save original item flags & apply ITEMFLAG_NON_BUYBACK (0x00400100)
        /// 2) Forward to next sell handler in chain (unlocked!)
        /// 3) If rejected (res != 0), IMMEDIATELY restore original flags so unsold item is unharmed
        fn executeNonBuybackSell(
            rt: *Runtime,
            pGame: usize,
            pPlayer: usize,
            ctx: *const SellContext,
            pPacket: usize,
            nPacketLen: u32,
        ) i32 {
            const old_flags = rt.setNonBuybackFlags(ctx.item_ptr);
            const orig_res = rt.callNextSellHandler(pGame, pPlayer, pPacket, nPacketLen);
            if (orig_res != 0) {
                if (old_flags) |flags| {
                    rt.restoreItemFlags(ctx.item_ptr, flags);
                }
                rt.logPlayer(
                    ctx.account,
                    ctx.character,
                    "Game token 0x{X:08}: Original sell handler rejected '{s}' (ID {d}) with code {d}; item flags restored.\n",
                    .{ ctx.game_token, &ctx.item_code, ctx.item_id, orig_res },
                );
            }
            return orig_res;
        }

        /// Main Packet 0x33 handler. Returns true if handled, false to pass through to native sell.
        pub fn handleSell(
            self: *Self,
            rt: *Runtime,
            pGame: usize,
            pPlayer: usize,
            pkt_bytes: []const u8,
            pPacket: usize,
        ) bool {
            rt.lockState();
            const active_cfg = self.refreshConfigLocked(rt);
            rt.unlockState();

            if (!active_cfg.enabled and !active_cfg.dc.enabled) return false;

            const pkt = parseSellPacket(pkt_bytes) orelse return false;

            var acc_buf: [32]u8 = undefined;
            var char_buf: [16]u8 = undefined;
            const ctx = rt.resolveSellContext(pGame, pPlayer, pkt, &acc_buf, &char_buf) orelse return false;

            const entropy = @as(u32, @truncate(pPlayer)) +% ctx.npc_id +% ctx.item_id;

            // ----------------------------------------------------------------
            // 1) Diablo Clone trigger check (e.g. 33# Zod sold in Hell)
            // ----------------------------------------------------------------
            if (active_cfg.dc.enabled) {
                const tick = rt.getTickCount();
                rt.lockState();
                const decision = self.dc_registry.tryReserveTrigger(
                    active_cfg.dc,
                    ctx.item_code,
                    ctx.game_difficulty,
                    ctx.game_token,
                    entropy,
                    tick,
                    &self.rng,
                );
                rt.unlockState();

                switch (decision) {
                    .not_applicable => {},
                    .wrong_difficulty => |d| {
                        if (active_cfg.dc.debug_log) {
                            rt.logPlayer(
                                ctx.account,
                                ctx.character,
                                "Game token 0x{X:08}: Trigger item '{s}' sold, but difficulty {d} != required {d}. Normal sale.\n",
                                .{ ctx.game_token, &ctx.item_code, d.actual, d.required },
                            );
                        }
                        return false;
                    },
                    .already_triggered => {
                        if (active_cfg.dc.debug_log) {
                            rt.logPlayer(
                                ctx.account,
                                ctx.character,
                                "Game token 0x{X:08}: DC already triggered in this room! Normal sale.\n",
                                .{ctx.game_token},
                            );
                        }
                        return false;
                    },
                    .roll_failed => |r| {
                        if (active_cfg.dc.debug_log) {
                            rt.logPlayer(
                                ctx.account,
                                ctx.character,
                                "Game token 0x{X:08}: DC roll failed ({d}% chance). Normal sale.\n",
                                .{ ctx.game_token, r.chance },
                            );
                        }
                        return false;
                    },
                    .ready => |r| {
                        if (r.evicted) |ev| {
                            rt.logSystem(
                                "DC Registry full ({d}/{d})! LRU evicting slot {d} (token 0x{X:08}, access #{d}) for new token 0x{X:08}\n",
                                .{ dc_core.MAX_GAMES, dc_core.MAX_GAMES, ev.slot, ev.old_token, ev.old_access, ev.new_token },
                            );
                        }

                        const orig_res = executeNonBuybackSell(rt, pGame, pPlayer, &ctx, pPacket, @intCast(pkt_bytes.len));
                        if (orig_res != 0) {
                            rt.lockState();
                            self.dc_registry.rollbackTrigger(ctx.game_token);
                            rt.unlockState();
                            return true; // Do not re-dispatch already-called next handler
                        }

                        rt.lockState();
                        self.dc_registry.confirmTriggered(ctx.game_token);
                        rt.unlockState();

                        rt.logPlayer(
                            ctx.account,
                            ctx.character,
                            "Game token 0x{X:08}: Key item '{s}' (ID {d}) consumed by NPC {d}! DC EVENT TRIGGERED!\n",
                            .{ ctx.game_token, &ctx.item_code, ctx.item_id, ctx.npc_id },
                        );

                        broadcastBilingualRoom(rt, pGame, MSG_DC_WALK_CN, MSG_DC_WALK_EN, d2.COLOR_GOLD);
                        return true;
                    },
                }
            }

            // ----------------------------------------------------------------
            // 2) Rune Exchange check (Elite unique items -> random rune)
            // ----------------------------------------------------------------
            if (!active_cfg.enabled) return false;
            if (active_cfg.only_akara and ctx.npc_class_id != d2.NPC_CLASS_AKARA) return false;

            const is_eligible = active_cfg.test_mode or (ctx.item_quality == 7 and isElite(ctx.item_code));
            if (!is_eligible) return false;

            const orig_res = executeNonBuybackSell(rt, pGame, pPlayer, &ctx, pPacket, @intCast(pkt_bytes.len));
            if (orig_res != 0) {
                return true; // Already called next handler; flags restored
            }

            const tick = rt.getTickCount();
            rt.lockState();
            const mix = self.rng.next(entropy, tick);
            const picked = active_cfg.pickRune(mix);
            rt.unlockState();

            if (rt.generateNpcRune(ctx.npc_ptr, pGame, picked.code, 90)) {
                rt.logPlayer(
                    ctx.account,
                    ctx.character,
                    "Exchanged '{s}' (ID {d}) -> Rune #{d} ({s}) at NPC {d} (seed: 0x{X:08})\n",
                    .{ &ctx.item_code, ctx.item_id, picked.rune_id, cfg_mod.runeName(picked.rune_id), ctx.npc_id, mix },
                );

                var cn_buf: [128]u8 = undefined;
                const cn_msg = std.fmt.bufPrint(
                    &cn_buf,
                    "[符文置换] {d}# 符文已刷新至杂项页，请切换到杂项页购买。",
                    .{picked.rune_id},
                ) catch "[符文置换] 符文已刷新至杂项页，请切换到杂项页购买。";

                var en_buf: [128]u8 = undefined;
                const en_msg = std.fmt.bufPrint(
                    &en_buf,
                    "[Rune Exchange] Rune #{d} spawned in Misc tab! Switch to Misc tab to buy.",
                    .{picked.rune_id},
                ) catch "[Rune Exchange] Rune spawned in Misc tab! Switch to Misc tab to buy.";

                sendBilingualPlayer(rt, pPlayer, cn_msg, en_msg, d2.COLOR_GREEN);
            } else {
                rt.logPlayer(
                    ctx.account,
                    ctx.character,
                    "ERROR: Failed to generate Rune #{d} — NPC Misc page is full!\n",
                    .{picked.rune_id},
                );
                sendBilingualPlayer(rt, pPlayer, MSG_SHOP_FULL_CN, MSG_SHOP_FULL_EN, d2.COLOR_RED);
            }

            return true;
        }

        /// Main D2Game_SpawnSuperUnique intercept handler.
        /// Returns non-null spawned Diablo Clone unit address, or null to let normal SuperUnique spawn.
        pub fn handleSuperUniqueSpawn(
            self: *Self,
            rt: *Runtime,
            pGame: usize,
            pRoom: usize,
            x: i32,
            y: i32,
            super_unique_id: u32,
        ) ?usize {
            const token = rt.getGameToken(pGame) orelse return null;

            rt.lockState();
            const active_cfg = self.refreshConfigLocked(rt);
            const claimed_spawn = self.dc_registry.tryClaimSpawn(active_cfg.dc, token);
            rt.unlockState();

            if (!claimed_spawn) return null;

            rt.logSystem(
                "Game token 0x{X:08}: SuperUnique ID {d} at ({d}, {d}) intercepted! Spawning Diablo Clone (ID {d})...\n",
                .{ token, super_unique_id, x, y, d2.MONSTER_CLASS_DIABLO_CLONE },
            );

            // Spawn FIRST before committing DC state, SuperUnique bitmask, or broadcasting!
            // If SpawnMonster returns null, release the in-flight claim so DC stays pending.
            const clone_ptr = rt.spawnDiabloClone(pGame, pRoom, x, y) orelse {
                rt.lockState();
                self.dc_registry.releaseSpawnClaim(token);
                rt.unlockState();
                rt.logSystem(
                    "Game token 0x{X:08}: WARNING: SpawnMonster returned NULL for Diablo Clone! Keeping DC pending and falling back to normal SuperUnique.\n",
                    .{token},
                );
                return null;
            };

            rt.lockState();
            self.dc_registry.commitSpawned(token);
            rt.unlockState();

            if (!rt.markSuperUniqueSpawned(pGame, super_unique_id)) {
                rt.logSystem(
                    "Game token 0x{X:08}: WARNING: SuperUnique ID {d} out of bitmask bounds (max {d}).\n",
                    .{ token, super_unique_id, d2.MAX_SUPER_UNIQUE_ID },
                );
            }

            rt.logSystem(
                "Game token 0x{X:08}: Diablo Clone successfully spawned at Unit 0x{X:08}!\n",
                .{ token, clone_ptr },
            );

            broadcastBilingualRoom(rt, pGame, MSG_DC_WALK_CN, MSG_DC_WALK_EN, d2.COLOR_GOLD);
            return clone_ptr;
        }
    };
}

// ============================================================================
// Production Adapter (1.14d Engine + Dedicated State Lock + Buffered Logger)
// ============================================================================

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn GetTickCount() callconv(.winapi) u32;

const ProdRuntime = struct {
    cs_buf: [6]u32 = [_]u32{0} ** 6,
    cs_inited: bool = false,

    pub fn initLock(self: *ProdRuntime) void {
        if (!self.cs_inited) {
            InitializeCriticalSection(@ptrCast(&self.cs_buf));
            self.cs_inited = true;
        }
    }

    pub fn lockState(self: *ProdRuntime) void {
        if (self.cs_inited) EnterCriticalSection(@ptrCast(&self.cs_buf));
    }

    pub fn unlockState(self: *ProdRuntime) void {
        if (self.cs_inited) LeaveCriticalSection(@ptrCast(&self.cs_buf));
    }

    pub fn reloadConfigIfChanged(_: *ProdRuntime) ?cfg_mod.Config {
        return cfg_mod.reloadIfChanged();
    }

    pub fn getTickCount(_: *ProdRuntime) u32 {
        return GetTickCount();
    }

    pub fn resolveSellContext(
        _: *ProdRuntime,
        pGame: usize,
        pPlayer: usize,
        pkt: SellPacket,
        acc_buf: *[32]u8,
        char_buf: *[16]u8,
    ) ?SellContext {
        if (pGame <= 0x10000 or pPlayer <= 0x10000) return null;

        const pNpc = d2.getServerUnit(@ptrFromInt(pGame), 1, pkt.npc_id) orelse {
            logger.debugMsg("Sell Packet 0x33: NPC unit {d} not found in game\n", .{pkt.npc_id});
            return null;
        };
        const pItem = d2.getServerUnit(@ptrFromInt(pGame), 4, pkt.item_id) orelse {
            logger.debugMsg("Sell Packet 0x33: Item unit {d} not found in game\n", .{pkt.item_id});
            return null;
        };

        const item_code = d2.getItemCode(pItem.dwTxtFileNo) orelse [_]u8{ ' ', ' ', ' ', ' ' };
        var quality: u32 = 0;
        if (pItem.pUnitData) |pData| {
            const pItemData: *const d2.ItemData = @ptrCast(@alignCast(pData));
            quality = pItemData.dwQuality;
        }

        const pGameStrc: *const d2.D2GameStrc = @ptrFromInt(pGame);
        const identity = d2.getPlayerIdentity(pPlayer, acc_buf, char_buf);

        return .{
            .game_token = pGameStrc.nToken,
            .game_difficulty = pGameStrc.nDifficulty,
            .npc_ptr = @intFromPtr(pNpc),
            .npc_class_id = pNpc.dwTxtFileNo,
            .npc_id = pkt.npc_id,
            .item_ptr = @intFromPtr(pItem),
            .item_id = pkt.item_id,
            .item_code = item_code,
            .item_quality = quality,
            .account = identity.account,
            .character = identity.character,
        };
    }

    pub fn getGameToken(_: *ProdRuntime, pGame: usize) ?u32 {
        if (pGame <= 0x10000) return null;
        const pGameStrc: *const d2.D2GameStrc = @ptrFromInt(pGame);
        return pGameStrc.nToken;
    }

    pub fn setNonBuybackFlags(_: *ProdRuntime, item_ptr: usize) ?u32 {
        if (item_ptr <= 0x10000) return null;
        const pItem: *d2.UnitAny = @ptrFromInt(item_ptr);
        const pData = pItem.pUnitData orelse return null;
        const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
        const old_flags = pItemData.dwItemFlags;
        pItemData.dwItemFlags |= d2.ITEMFLAG_NON_BUYBACK;
        return old_flags;
    }

    pub fn restoreItemFlags(_: *ProdRuntime, item_ptr: usize, old_flags: u32) void {
        if (item_ptr <= 0x10000) return;
        const pItem: *d2.UnitAny = @ptrFromInt(item_ptr);
        const pData = pItem.pUnitData orelse return;
        const pItemData: *d2.ItemData = @ptrCast(@alignCast(pData));
        pItemData.dwItemFlags = old_flags;
    }

    pub fn callNextSellHandler(_: *ProdRuntime, pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: u32) i32 {
        return d2.callNextSellHandler(pGame, pPlayer, pPacket, nPacketLen);
    }

    pub fn generateNpcRune(_: *ProdRuntime, npc_ptr: usize, pGame: usize, rune_code: u32, item_level: u32) bool {
        if (npc_ptr <= 0x10000 or pGame <= 0x10000) return false;
        const pNpc: *d2.UnitAny = @ptrFromInt(npc_ptr);
        return d2.generateNpcItem(pNpc, @ptrFromInt(pGame), rune_code, item_level) != null;
    }

    pub fn spawnDiabloClone(_: *ProdRuntime, pGame: usize, pRoom: usize, x: i32, y: i32) ?usize {
        const u = d2.spawnDiabloClone(pGame, pRoom, x, y) orelse return null;
        return @intFromPtr(u);
    }

    pub fn markSuperUniqueSpawned(_: *ProdRuntime, pGame: usize, super_unique_id: u32) bool {
        return d2.markSuperUniqueSpawned(pGame, super_unique_id);
    }

    pub fn sendPlayerMsg(_: *ProdRuntime, pPlayer: usize, msg: []const u8, color: u8) void {
        d2.sendServerMessage(pPlayer, msg, color);
    }

    pub fn broadcastRoomMsg(_: *ProdRuntime, pGame: usize, msg: []const u8, color: u8) void {
        d2.broadcastGameMessage(pGame, msg, color);
    }

    pub fn logSystem(_: *ProdRuntime, comptime fmt: []const u8, args: anytype) void {
        logger.logMsg(fmt, args);
    }

    pub fn logPlayer(_: *ProdRuntime, acc: []const u8, char_name: []const u8, comptime fmt: []const u8, args: anytype) void {
        logger.logPlayerMsg(acc, char_name, fmt, args);
    }
};

var g_runtime: ProdRuntime = .{};
var g_coordinator: Coordinator(ProdRuntime) = .{};

pub fn init(summary_buf: *[256]u8) []const u8 {
    g_runtime.initLock();
    g_coordinator.config = cfg_mod.Config.load();
    return g_coordinator.config.formatSummary(summary_buf);
}

/// C-ABI callback invoked by Hook_SCMD_0x33 naked trampoline.
pub fn onSellPacket(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: u32) callconv(.c) i32 {
    defer logger.flushLogBuffer();
    if (pPacket <= 0x10000 or nPacketLen != 0x11) return 0;

    const pkt_ptr: [*]const u8 = @ptrFromInt(pPacket);
    const handled = g_coordinator.handleSell(&g_runtime, pGame, pPlayer, pkt_ptr[0..nPacketLen], pPacket);
    return if (handled) 1 else 0;
}

/// C-ABI callback invoked by Hook_D2Game_SpawnSuperUnique naked trampoline.
pub fn onSuperUniqueSpawnCheck(
    pGame: usize,
    pRoom: usize,
    x: i32,
    y: i32,
    super_unique_id: u32,
) callconv(.c) ?*d2.UnitAny {
    defer logger.flushLogBuffer();
    const ptr = g_coordinator.handleSuperUniqueSpawn(&g_runtime, pGame, pRoom, x, y, super_unique_id) orelse return null;
    return @ptrFromInt(ptr);
}

// ============================================================================
// Host Unit Tests via Mock Adapter (Exercises Full Coordinator Seam)
// ============================================================================

const MockMsg = struct {
    target: usize = 0,
    color: u8 = 0,
    buf: [160]u8 = [_]u8{0} ** 160,
    len: usize = 0,

    fn slice(self: *const MockMsg) []const u8 {
        return self.buf[0..self.len];
    }
};

const MockRuntime = struct {
    pending_reload: ?cfg_mod.Config = null,
    tick: u32 = 1000,
    game_token: u32 = 0xABCD0001,
    game_difficulty: u8 = 2,
    npc_class_id: u32 = 148,
    item_code: [4]u8 = "uar ".*, // Sacred Armor (elite)
    item_quality: u32 = 7, // Unique
    item_flags: u32 = 0x00000010, // Normal non-ethereal identified item
    account: []const u8 = "testAcc",
    character: []const u8 = "SorcA",

    next_sell_result: i32 = 0,
    generate_rune_ok: bool = true,
    spawn_dc_result: ?usize = 0xDEAD0333,

    // Recorded side effects
    sell_calls: usize = 0,
    generated_rune_code: u32 = 0,
    marked_su_count: usize = 0,
    marked_su_id: u32 = 0,
    player_msgs: [8]MockMsg = .{MockMsg{}} ** 8,
    player_msg_count: usize = 0,
    room_msgs: [8]MockMsg = .{MockMsg{}} ** 8,
    room_msg_count: usize = 0,
    player_log_count: usize = 0,
    last_log_acc: [32]u8 = [_]u8{0} ** 32,
    last_log_acc_len: usize = 0,
    last_log_char: [16]u8 = [_]u8{0} ** 16,
    last_log_char_len: usize = 0,
    lock_depth: i32 = 0,
    engine_called_while_locked: bool = false,

    pub fn lockState(self: *MockRuntime) void {
        self.lock_depth += 1;
    }

    pub fn unlockState(self: *MockRuntime) void {
        self.lock_depth -= 1;
    }

    pub fn reloadConfigIfChanged(self: *MockRuntime) ?cfg_mod.Config {
        const c = self.pending_reload;
        self.pending_reload = null;
        return c;
    }

    pub fn getTickCount(self: *MockRuntime) u32 {
        self.tick += 13;
        return self.tick;
    }

    pub fn resolveSellContext(
        self: *MockRuntime,
        _: usize,
        _: usize,
        pkt: SellPacket,
        _: *[32]u8,
        _: *[16]u8,
    ) ?SellContext {
        return .{
            .game_token = self.game_token,
            .game_difficulty = self.game_difficulty,
            .npc_ptr = 0x20000,
            .npc_class_id = self.npc_class_id,
            .npc_id = pkt.npc_id,
            .item_ptr = 0x30000,
            .item_id = pkt.item_id,
            .item_code = self.item_code,
            .item_quality = self.item_quality,
            .account = self.account,
            .character = self.character,
        };
    }

    pub fn getGameToken(self: *MockRuntime, _: usize) ?u32 {
        return self.game_token;
    }

    pub fn setNonBuybackFlags(self: *MockRuntime, _: usize) ?u32 {
        const old = self.item_flags;
        self.item_flags |= d2.ITEMFLAG_NON_BUYBACK;
        return old;
    }

    pub fn restoreItemFlags(self: *MockRuntime, _: usize, old_flags: u32) void {
        self.item_flags = old_flags;
    }

    pub fn callNextSellHandler(self: *MockRuntime, _: usize, _: usize, _: usize, _: u32) i32 {
        if (self.lock_depth != 0) self.engine_called_while_locked = true;
        self.sell_calls += 1;
        return self.next_sell_result;
    }

    pub fn generateNpcRune(self: *MockRuntime, _: usize, _: usize, rune_code: u32, _: u32) bool {
        if (self.lock_depth != 0) self.engine_called_while_locked = true;
        self.generated_rune_code = rune_code;
        return self.generate_rune_ok;
    }

    pub fn spawnDiabloClone(self: *MockRuntime, _: usize, _: usize, _: i32, _: i32) ?usize {
        if (self.lock_depth != 0) self.engine_called_while_locked = true;
        return self.spawn_dc_result;
    }

    pub fn markSuperUniqueSpawned(self: *MockRuntime, _: usize, su_id: u32) bool {
        self.marked_su_count += 1;
        self.marked_su_id = su_id;
        return true;
    }

    pub fn sendPlayerMsg(self: *MockRuntime, pPlayer: usize, msg: []const u8, color: u8) void {
        if (self.player_msg_count < self.player_msgs.len) {
            var slot = &self.player_msgs[self.player_msg_count];
            slot.target = pPlayer;
            slot.color = color;
            const n = @min(msg.len, slot.buf.len);
            @memcpy(slot.buf[0..n], msg[0..n]);
            slot.len = n;
            self.player_msg_count += 1;
        }
    }

    pub fn broadcastRoomMsg(self: *MockRuntime, pGame: usize, msg: []const u8, color: u8) void {
        if (self.room_msg_count < self.room_msgs.len) {
            var slot = &self.room_msgs[self.room_msg_count];
            slot.target = pGame;
            slot.color = color;
            const n = @min(msg.len, slot.buf.len);
            @memcpy(slot.buf[0..n], msg[0..n]);
            slot.len = n;
            self.room_msg_count += 1;
        }
    }

    pub fn logSystem(_: *MockRuntime, comptime _: []const u8, _: anytype) void {}

    pub fn logPlayer(self: *MockRuntime, acc: []const u8, char_name: []const u8, comptime _: []const u8, _: anytype) void {
        self.player_log_count += 1;
        const na = @min(acc.len, self.last_log_acc.len);
        @memcpy(self.last_log_acc[0..na], acc[0..na]);
        self.last_log_acc_len = na;
        const nc = @min(char_name.len, self.last_log_char.len);
        @memcpy(self.last_log_char[0..nc], char_name[0..nc]);
        self.last_log_char_len = nc;
    }
};

fn makeSellPacketBytes(npc_id: u32, item_id: u32) [0x11]u8 {
    var pkt = [_]u8{0} ** 0x11;
    pkt[0] = 0x33;
    std.mem.writeInt(u32, pkt[1..5], npc_id, .little);
    std.mem.writeInt(u32, pkt[5..9], item_id, .little);
    return pkt;
}

test "isElite identifies elite armor/jewelry and rejects normal base" {
    try std.testing.expect(isElite("uar ".*)); // Sacred Armor
    try std.testing.expect(isElite("rin ".*)); // Ring
    try std.testing.expect(isElite("amu ".*)); // Amulet
    try std.testing.expect(!isElite("r33 ".*)); // Zod Rune
    try std.testing.expect(!isElite("cap ".*)); // Normal Cap
}

test "Rune Exchange happy path sends bilingual green notices, records acc/char, and keeps lock released during engine calls" {
    var rt = MockRuntime{};
    var coord = Coordinator(MockRuntime){ .config = cfg_mod.Config.parseIniBytes("") };
    const pkt = makeSellPacketBytes(50, 9001);

    const handled = coord.handleSell(&rt, 0x10000, 0x20000, &pkt, 0x40000);
    try std.testing.expect(handled);
    try std.testing.expectEqual(@as(usize, 1), rt.sell_calls);
    try std.testing.expect(rt.generated_rune_code != 0);
    try std.testing.expect(!rt.engine_called_while_locked);
    try std.testing.expectEqual(@as(i32, 0), rt.lock_depth);

    // 2 bilingual green messages (CN + EN)
    try std.testing.expectEqual(@as(usize, 2), rt.player_msg_count);
    try std.testing.expectEqual(d2.COLOR_GREEN, rt.player_msgs[0].color);
    try std.testing.expectEqual(d2.COLOR_GREEN, rt.player_msgs[1].color);
    try std.testing.expect(std.mem.indexOf(u8, rt.player_msgs[0].slice(), "[符文置换]") != null);
    try std.testing.expect(std.mem.indexOf(u8, rt.player_msgs[1].slice(), "[Rune Exchange]") != null);

    // Player acc & char logged
    try std.testing.expectEqual(@as(usize, 1), rt.player_log_count);
    try std.testing.expectEqualStrings("testAcc", rt.last_log_acc[0..rt.last_log_acc_len]);
    try std.testing.expectEqualStrings("SorcA", rt.last_log_char[0..rt.last_log_char_len]);
}

test "Rune Exchange shop full sends bilingual red warning" {
    var rt = MockRuntime{ .generate_rune_ok = false };
    var coord = Coordinator(MockRuntime){ .config = cfg_mod.Config.parseIniBytes("") };
    const pkt = makeSellPacketBytes(50, 9002);

    try std.testing.expect(coord.handleSell(&rt, 0x10000, 0x20000, &pkt, 0x40000));
    try std.testing.expectEqual(@as(usize, 2), rt.player_msg_count);
    try std.testing.expectEqual(d2.COLOR_RED, rt.player_msgs[0].color);
    try std.testing.expectEqual(d2.COLOR_RED, rt.player_msgs[1].color);
    try std.testing.expectEqualStrings(MSG_SHOP_FULL_CN, rt.player_msgs[0].slice());
    try std.testing.expectEqualStrings(MSG_SHOP_FULL_EN, rt.player_msgs[1].slice());
}

test "REGRESSION: rejected sell restores original dwItemFlags (item does not become permanently ethereal)" {
    var rt = MockRuntime{
        .item_flags = 0x00000010, // Identified, NOT ethereal, NOT cannot-store
        .next_sell_result = 1, // Native engine rejects sale!
    };
    var coord = Coordinator(MockRuntime){ .config = cfg_mod.Config.parseIniBytes("") };
    const pkt = makeSellPacketBytes(50, 9003);

    try std.testing.expect(coord.handleSell(&rt, 0x10000, 0x20000, &pkt, 0x40000));
    // Item flags MUST be restored to original 0x00000010 (no 0x00400100 contamination!)
    try std.testing.expectEqual(@as(u32, 0x00000010), rt.item_flags);
    try std.testing.expectEqual(@as(u32, 0), rt.generated_rune_code);
}

test "REGRESSION: rejected DC sell restores item flags AND rolls back room DC trigger" {
    var rt = MockRuntime{
        .item_code = "r33 ".*,
        .item_flags = 0x00000010,
        .next_sell_result = 1, // First attempt rejected
    };
    var coord = Coordinator(MockRuntime){ .config = cfg_mod.Config.parseIniBytes("") };
    const pkt = makeSellPacketBytes(50, 9004);

    try std.testing.expect(coord.handleSell(&rt, 0x10000, 0x20000, &pkt, 0x40000));
    try std.testing.expectEqual(@as(u32, 0x00000010), rt.item_flags);
    try std.testing.expectEqual(@as(usize, 0), rt.room_msg_count);

    // Retry succeeds in same room because trigger was cleanly rolled back!
    rt.next_sell_result = 0;
    try std.testing.expect(coord.handleSell(&rt, 0x10000, 0x20000, &pkt, 0x40000));
    try std.testing.expectEqual(@as(usize, 2), rt.room_msg_count);
    try std.testing.expectEqualStrings(MSG_DC_WALK_CN, rt.room_msgs[0].slice());
    try std.testing.expectEqualStrings(MSG_DC_WALK_EN, rt.room_msgs[1].slice());
    try std.testing.expectEqual(@as(usize, 0), rt.player_msg_count);
}

test "REGRESSION: SpawnMonster returning null does NOT corrupt SuperUnique bitmask, room DC state, or send fake broadcast" {
    var rt = MockRuntime{
        .item_code = "r33 ".*,
        .spawn_dc_result = null, // First SuperUnique spawn fails!
    };
    var coord = Coordinator(MockRuntime){ .config = cfg_mod.Config.parseIniBytes("") };
    const pkt = makeSellPacketBytes(50, 9005);

    // Trigger DC
    try std.testing.expect(coord.handleSell(&rt, 0x10000, 0x20000, &pkt, 0x40000));
    rt.room_msg_count = 0; // Reset counter after trigger broadcast

    // First SuperUnique attempt fails to spawn DC
    const res1 = coord.handleSuperUniqueSpawn(&rt, 0x10000, 0x50000, 100, 200, 4);
    try std.testing.expect(res1 == null);
    try std.testing.expectEqual(@as(usize, 0), rt.marked_su_count); // Bitmask untouched!
    try std.testing.expectEqual(@as(usize, 0), rt.room_msg_count); // No bogus broadcast!

    // Next SuperUnique succeeds -> NOW DC spawns, bitmask marked, bilingual broadcast sent
    rt.spawn_dc_result = 0xDEAD0333;
    const res2 = coord.handleSuperUniqueSpawn(&rt, 0x10000, 0x50000, 120, 220, 5);
    try std.testing.expectEqual(@as(?usize, 0xDEAD0333), res2);
    try std.testing.expectEqual(@as(usize, 1), rt.marked_su_count);
    try std.testing.expectEqual(@as(u32, 5), rt.marked_su_id);
    try std.testing.expectEqual(@as(usize, 2), rt.room_msg_count);
    try std.testing.expect(!rt.engine_called_while_locked);

    // Subsequent SuperUnique passes through normally
    try std.testing.expect(coord.handleSuperUniqueSpawn(&rt, 0x10000, 0x50000, 130, 230, 6) == null);
}

test "REGRESSION: hot-reload disabling DC is honored inside handleSuperUniqueSpawn" {
    var rt = MockRuntime{ .item_code = "r33 ".* };
    var coord = Coordinator(MockRuntime){ .config = cfg_mod.Config.parseIniBytes("") };
    const pkt = makeSellPacketBytes(50, 9006);

    try std.testing.expect(coord.handleSell(&rt, 0x10000, 0x20000, &pkt, 0x40000));

    // Hot-reload disables DC before any SuperUnique is encountered
    rt.pending_reload = cfg_mod.Config.parseIniBytes("[DiabloClone]\nEnable=0\n");
    try std.testing.expect(coord.handleSuperUniqueSpawn(&rt, 0x10000, 0x50000, 100, 200, 4) == null);
    try std.testing.expectEqual(@as(usize, 0), rt.marked_su_count);
}
