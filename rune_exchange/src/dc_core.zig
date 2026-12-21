const std = @import("std");
const cfg_mod = @import("config.zig");
const prng_mod = @import("prng.zig");

/// Per-room Diablo Clone lifecycle state (limit 1 DC per room).
pub const GameDCState = struct {
    token: u32 = 0,
    used: bool = false,
    dc_pending: bool = false, // Sold key item, waiting to replace next SuperUnique
    dc_spawning: bool = false, // In-flight SpawnMonster claim (prevents concurrent double-DC)
    dc_triggered: bool = false, // Triggered (or in-flight) in this room
    dc_spawned: bool = false, // Monster 333 has been spawned into game
    last_access: u32 = 0, // Monotonic counter for LRU eviction
};

pub const EvictionInfo = struct {
    slot: usize,
    old_token: u32,
    old_access: u32,
    new_token: u32,
};

pub const TriggerDecision = union(enum) {
    not_applicable,
    wrong_difficulty: struct { actual: u8, required: u8 },
    already_triggered,
    roll_failed: struct { chance: u32 },
    ready: struct { evicted: ?EvictionInfo },
};

pub const MAX_GAMES: usize = 64;

/// Pure in-process 64-slot LRU registry for per-room Diablo Clone state.
pub const DCRegistry = struct {
    slots: [MAX_GAMES]GameDCState = .{GameDCState{}} ** MAX_GAMES,
    access_counter: u32 = 0,

    pub fn getOrCreate(self: *DCRegistry, token: u32) struct { state: *GameDCState, evicted: ?EvictionInfo } {
        self.access_counter +%= 1;

        for (&self.slots) |*e| {
            if (e.used and e.token == token) {
                e.last_access = self.access_counter;
                return .{ .state = e, .evicted = null };
            }
        }
        for (&self.slots) |*e| {
            if (!e.used) {
                e.* = .{ .token = token, .used = true, .last_access = self.access_counter };
                return .{ .state = e, .evicted = null };
            }
        }

        // Full: LRU eviction of least recently accessed slot
        var oldest_idx: usize = 0;
        var oldest_access: u32 = self.slots[0].last_access;
        for (1..MAX_GAMES) |i| {
            if (self.slots[i].last_access < oldest_access) {
                oldest_access = self.slots[i].last_access;
                oldest_idx = i;
            }
        }
        const info = EvictionInfo{
            .slot = oldest_idx,
            .old_token = self.slots[oldest_idx].token,
            .old_access = oldest_access,
            .new_token = token,
        };
        self.slots[oldest_idx] = .{ .token = token, .used = true, .last_access = self.access_counter };
        return .{ .state = &self.slots[oldest_idx], .evicted = info };
    }

    /// Look up existing room state and refresh LRU recency so active rooms are not evicted.
    pub fn get(self: *DCRegistry, token: u32) ?*GameDCState {
        for (&self.slots) |*e| {
            if (e.used and e.token == token) {
                self.access_counter +%= 1;
                e.last_access = self.access_counter;
                return e;
            }
        }
        return null;
    }

    /// Evaluate whether selling `item_code` should trigger Diablo Clone in this room.
    /// On `.ready`, atomically reserves `dc_triggered = true` to prevent double-triggers;
    /// caller MUST call `confirmTriggered` after sell succeeds or `rollbackTrigger` on rejection.
    pub fn tryReserveTrigger(
        self: *DCRegistry,
        dc_cfg: cfg_mod.DCConfig,
        item_code: [4]u8,
        difficulty: u8,
        token: u32,
        entropy: u32,
        tick: u32,
        rng: *prng_mod.Prng,
    ) TriggerDecision {
        if (!dc_cfg.enabled) return .not_applicable;
        if (!std.mem.eql(u8, &item_code, &dc_cfg.trigger_item_code)) return .not_applicable;

        if (difficulty != dc_cfg.required_difficulty) {
            return .{ .wrong_difficulty = .{
                .actual = difficulty,
                .required = dc_cfg.required_difficulty,
            } };
        }

        const res = self.getOrCreate(token);
        if (res.state.dc_triggered) {
            return .already_triggered;
        }

        if (!rng.rollChance(dc_cfg.trigger_chance, entropy, tick)) {
            return .{ .roll_failed = .{ .chance = dc_cfg.trigger_chance } };
        }

        // Reserve room trigger before releasing lock for engine sell call
        res.state.dc_triggered = true;
        return .{ .ready = .{ .evicted = res.evicted } };
    }

    pub fn confirmTriggered(self: *DCRegistry, token: u32) void {
        if (self.get(token)) |st| {
            st.dc_triggered = true;
            st.dc_pending = true;
        }
    }

    pub fn rollbackTrigger(self: *DCRegistry, token: u32) void {
        if (self.get(token)) |st| {
            st.dc_triggered = false;
            st.dc_pending = false;
        }
    }

    /// Returns true if this room currently has a pending, unspawned Diablo Clone replacement.
    pub fn isPendingSpawn(self: *DCRegistry, dc_cfg: cfg_mod.DCConfig, token: u32) bool {
        if (!dc_cfg.enabled) return false;
        const st = self.get(token) orelse return false;
        return st.dc_pending and !st.dc_spawned and !st.dc_spawning;
    }

    /// Atomically claim the pending spawn before releasing the state lock for SpawnMonster,
    /// preventing concurrent SuperUnique spawns in the same room from spawning two Diablo Clones.
    pub fn tryClaimSpawn(self: *DCRegistry, dc_cfg: cfg_mod.DCConfig, token: u32) bool {
        if (!dc_cfg.enabled) return false;
        const st = self.get(token) orelse return false;
        if (!st.dc_pending or st.dc_spawned or st.dc_spawning) return false;
        st.dc_spawning = true;
        return true;
    }

    /// Release an in-flight spawn claim if SpawnMonster returned null, preserving pending DC.
    pub fn releaseSpawnClaim(self: *DCRegistry, token: u32) void {
        if (self.get(token)) |st| {
            st.dc_spawning = false;
        }
    }

    /// Commit spawn ONLY after SpawnMonster returns a valid Diablo Clone unit.
    pub fn commitSpawned(self: *DCRegistry, token: u32) void {
        if (self.get(token)) |st| {
            st.dc_spawning = false;
            st.dc_pending = false;
            st.dc_spawned = true;
        }
    }
};

test "DCRegistry trigger lifecycle, rollback on reject, and single-room limit" {
    var reg = DCRegistry{};
    var rng = prng_mod.Prng{};
    const dc_cfg = cfg_mod.DCConfig{}; // enabled=true, r33 , chance=100, diff=2

    // Non-matching item -> not_applicable
    try std.testing.expectEqual(
        TriggerDecision.not_applicable,
        reg.tryReserveTrigger(dc_cfg, "uar ".*, 2, 0x1001, 1, 10, &rng),
    );

    // Wrong difficulty -> wrong_difficulty
    switch (reg.tryReserveTrigger(dc_cfg, "r33 ".*, 1, 0x1001, 1, 10, &rng)) {
        .wrong_difficulty => |d| {
            try std.testing.expectEqual(@as(u8, 1), d.actual);
            try std.testing.expectEqual(@as(u8, 2), d.required);
        },
        else => return error.UnexpectedDecision,
    }

    // Reserve succeeds, then rollback allows triggering again
    switch (reg.tryReserveTrigger(dc_cfg, "r33 ".*, 2, 0x1001, 1, 10, &rng)) {
        .ready => {},
        else => return error.UnexpectedDecision,
    }
    reg.rollbackTrigger(0x1001);
    try std.testing.expect(!reg.isPendingSpawn(dc_cfg, 0x1001));

    // Re-trigger and confirm
    switch (reg.tryReserveTrigger(dc_cfg, "r33 ".*, 2, 0x1001, 2, 20, &rng)) {
        .ready => {},
        else => return error.UnexpectedDecision,
    }
    reg.confirmTriggered(0x1001);
    try std.testing.expect(reg.isPendingSpawn(dc_cfg, 0x1001));

    // Second trigger in same room rejected
    try std.testing.expectEqual(
        TriggerDecision.already_triggered,
        reg.tryReserveTrigger(dc_cfg, "r33 ".*, 2, 0x1001, 3, 30, &rng),
    );

    // Spawn claim prevents concurrent double-DC; release restores pending on failure
    try std.testing.expect(reg.tryClaimSpawn(dc_cfg, 0x1001));
    try std.testing.expect(!reg.tryClaimSpawn(dc_cfg, 0x1001));
    reg.releaseSpawnClaim(0x1001);
    try std.testing.expect(reg.tryClaimSpawn(dc_cfg, 0x1001));

    // Commit spawn transitions pending -> false
    reg.commitSpawned(0x1001);
    try std.testing.expect(!reg.isPendingSpawn(dc_cfg, 0x1001));
    try std.testing.expect(!reg.tryClaimSpawn(dc_cfg, 0x1001));
}

test "DCRegistry LRU eviction preserves room refreshed via get()" {
    var reg = DCRegistry{};

    // Fill all 64 slots: tokens 1..64
    for (1..MAX_GAMES + 1) |i| {
        const res = reg.getOrCreate(@intCast(i));
        try std.testing.expect(res.evicted == null);
    }

    // Touch token 1 via get() so token 2 becomes the least recently accessed
    try std.testing.expect(reg.get(1) != null);

    // Inserting token 65 should evict token 2 (slot 1), NOT token 1 (slot 0)
    const ev = reg.getOrCreate(65);
    try std.testing.expect(ev.evicted != null);
    try std.testing.expectEqual(@as(u32, 2), ev.evicted.?.old_token);
    try std.testing.expect(reg.get(1) != null);
    try std.testing.expect(reg.get(2) == null);
    try std.testing.expect(reg.get(65) != null);
}
