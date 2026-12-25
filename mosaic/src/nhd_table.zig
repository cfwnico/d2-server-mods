const std = @import("std");

/// Verified 1.14d Missiles.txt ClassIDs for the 4 Assassin charge-up NHD missiles:
/// - L560: clawsofthunderbolt         Id=558  NextHit=1  NextDelay=4
/// - L561: clawsofthundernova         Id=559  NextHit=1  NextDelay=4
/// - L570: royalstrikechainlightning  Id=568  NextHit=1  NextDelay=4
/// - L571: royalstrikechaosice        Id=569  NextHit=1  NextDelay=4
pub const MISSILE_CLAWS_OF_THUNDER_BOLT: u32 = 558;
pub const MISSILE_CLAWS_OF_THUNDER_NOVA: u32 = 559;
pub const MISSILE_ROYAL_STRIKE_CHAIN_LIGHTNING: u32 = 568;
pub const MISSILE_ROYAL_STRIKE_CHAOS_ICE: u32 = 569;

pub fn isAssassinNhdMissile(missile_class_id: u32) bool {
    return switch (missile_class_id) {
        MISSILE_CLAWS_OF_THUNDER_BOLT,
        MISSILE_CLAWS_OF_THUNDER_NOVA,
        MISSILE_ROYAL_STRIKE_CHAIN_LIGHTNING,
        MISSILE_ROYAL_STRIKE_CHAOS_ICE,
        => true,
        else => false,
    };
}

/// Composite key isolating independent NextHitDelay across:
/// - game rooms (`game_ptr`)
/// - targets (`target_unit_type`, `target_unit_id`) — prevents Player vs Monster ID overlap in PvP
/// - casters (`caster_unit_type`, `caster_unit_id`) — prevents Player vs Shadow Master ID overlap
/// - missile types (`missile_class_id`)
pub const NhdKey = struct {
    game_ptr: u32 = 0,
    target_unit_id: u32 = 0,
    caster_unit_id: u32 = 0,
    missile_class_id: u16 = 0,
    target_unit_type: u8 = 0,
    caster_unit_type: u8 = 0,

    pub fn eql(self: NhdKey, other: NhdKey) bool {
        return self.game_ptr == other.game_ptr and
            self.target_unit_id == other.target_unit_id and
            self.caster_unit_id == other.caster_unit_id and
            self.missile_class_id == other.missile_class_id and
            self.target_unit_type == other.target_unit_type and
            self.caster_unit_type == other.caster_unit_type;
    }

    fn hash(self: NhdKey) u32 {
        const packed_meta: u32 = @as(u32, self.missile_class_id) |
            (@as(u32, self.target_unit_type) << 16) |
            (@as(u32, self.caster_unit_type) << 24);
        var h: u32 = self.game_ptr ^ 0x9E37_79B9;
        h = (h ^ self.target_unit_id) *% 0x85EB_CA6B;
        h = (h ^ self.caster_unit_id) *% 0xC2B2_AE35;
        h = (h ^ packed_meta) *% 0x27D4_EB2D;
        return h ^ (h >> 16);
    }
};

const Entry = struct {
    key: NhdKey = .{},
    expire_frame: u32 = 0,
    occupied: bool = false,

    fn matches(self: *const Entry, key: NhdKey) bool {
        return self.occupied and self.key.eql(key);
    }
};

/// Wrap-safe frame comparison: returns true iff `now` is strictly before `expire`.
pub fn isFrameActive(now: u32, expire: u32) bool {
    const diff: i32 = @bitCast(expire -% now);
    return diff > 0;
}

/// Fixed-capacity, zero-heap, thread-safe 4-way set-associative table tracking
/// per-(pGame, targetType/Id, casterType/Id, missileClassId) NextHitDelay expiration frames.
pub fn IndependentNhdTable(comptime num_sets: usize, comptime ways: usize) type {
    comptime {
        std.debug.assert(num_sets > 0 and (num_sets & (num_sets - 1)) == 0);
        std.debug.assert(ways > 0);
    }

    return struct {
        const Self = @This();
        const SET_MASK: u32 = @intCast(num_sets - 1);

        lock: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
        sets: [num_sets][ways]Entry = [_][ways]Entry{[_]Entry{.{}} ** ways} ** num_sets,

        fn acquire(self: *Self) void {
            while (self.lock.swap(true, .acquire)) {
                std.atomic.spinLoopHint();
            }
        }

        fn release(self: *Self) void {
            self.lock.store(false, .release);
        }

        pub fn clear(self: *Self) void {
            self.acquire();
            defer self.release();
            for (&self.sets) |*set| {
                for (set) |*entry| {
                    entry.* = .{};
                }
            }
        }

        /// Returns true if the target is still inside the independent NHD cooldown
        /// window for `key`.
        pub fn isBlocked(self: *Self, key: NhdKey, current_frame: u32) bool {
            self.acquire();
            defer self.release();

            const set_idx: usize = @intCast(key.hash() & SET_MASK);
            const set = &self.sets[set_idx];
            for (set) |*entry| {
                if (entry.matches(key)) {
                    if (isFrameActive(current_frame, entry.expire_frame)) {
                        return true;
                    }
                    entry.occupied = false;
                    return false;
                }
            }
            return false;
        }

        /// Records an independent NHD expiration at `current_frame +% delay_frames`.
        /// If `delay_frames == 0`, does nothing.
        pub fn recordHit(self: *Self, key: NhdKey, current_frame: u32, delay_frames: u32) void {
            if (delay_frames == 0) return;

            self.acquire();
            defer self.release();

            const expire_frame = current_frame +% delay_frames;
            const set_idx: usize = @intCast(key.hash() & SET_MASK);
            const set = &self.sets[set_idx];

            var free_slot: ?usize = null;
            var earliest_idx: usize = 0;
            var earliest_rem: i32 = std.math.maxInt(i32);

            for (set, 0..) |*entry, i| {
                if (entry.matches(key)) {
                    entry.expire_frame = expire_frame;
                    return;
                }
                if (!entry.occupied) {
                    if (free_slot == null) free_slot = i;
                    continue;
                }
                const rem: i32 = @bitCast(entry.expire_frame -% current_frame);
                if (rem <= 0) {
                    entry.occupied = false;
                    if (free_slot == null) free_slot = i;
                    continue;
                }
                if (rem < earliest_rem) {
                    earliest_rem = rem;
                    earliest_idx = i;
                }
            }

            const target_idx = free_slot orelse earliest_idx;
            set[target_idx] = .{
                .key = key,
                .expire_frame = expire_frame,
                .occupied = true,
            };
        }
    };
}

/// Default production table: 1024 sets x 4 ways = 4096 entries (~96 KB static BSS).
pub const DefaultNhdTable = IndependentNhdTable(1024, 4);

// ============================================================================
// Host Unit Tests
// ============================================================================

test "isAssassinNhdMissile matches exactly the 4 verified Assassin NHD missiles" {
    try std.testing.expect(isAssassinNhdMissile(558));
    try std.testing.expect(isAssassinNhdMissile(559));
    try std.testing.expect(isAssassinNhdMissile(568));
    try std.testing.expect(isAssassinNhdMissile(569));

    try std.testing.expect(!isAssassinNhdMissile(556)); // fistsoffireexplode
    try std.testing.expect(!isAssassinNhdMissile(557)); // fistsoffirefirewall
    try std.testing.expect(!isAssassinNhdMissile(560)); // bladesoficeexplode
    try std.testing.expect(!isAssassinNhdMissile(563)); // royalstrikemeteor
    try std.testing.expect(!isAssassinNhdMissile(567)); // royalstrikemeteorfire
    try std.testing.expect(!isAssassinNhdMissile(0));
    try std.testing.expect(!isAssassinNhdMissile(649)); // viper poison cloud
}

test "IndependentNhdTable isolates missiles, casters, targets, and game rooms" {
    var tbl = IndependentNhdTable(64, 4){};

    const k_cot_nova = NhdKey{ .game_ptr = 0x1000, .target_unit_type = 1, .target_unit_id = 42, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 559 };
    const k_cot_bolt = NhdKey{ .game_ptr = 0x1000, .target_unit_type = 1, .target_unit_id = 42, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 558 };
    const k_ps_cl = NhdKey{ .game_ptr = 0x1000, .target_unit_type = 1, .target_unit_id = 42, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 568 };
    const k_ps_ice = NhdKey{ .game_ptr = 0x1000, .target_unit_type = 1, .target_unit_id = 42, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 569 };
    const k_other_caster = NhdKey{ .game_ptr = 0x1000, .target_unit_type = 1, .target_unit_id = 42, .caster_unit_type = 0, .caster_unit_id = 2, .missile_class_id = 559 };
    const k_other_game = NhdKey{ .game_ptr = 0x2000, .target_unit_type = 1, .target_unit_id = 42, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 559 };

    tbl.recordHit(k_cot_nova, 100, 4);

    try std.testing.expect(tbl.isBlocked(k_cot_nova, 100));
    try std.testing.expect(tbl.isBlocked(k_cot_nova, 103));
    try std.testing.expect(!tbl.isBlocked(k_cot_nova, 104));

    try std.testing.expect(!tbl.isBlocked(k_cot_bolt, 100));
    try std.testing.expect(!tbl.isBlocked(k_ps_cl, 100));
    try std.testing.expect(!tbl.isBlocked(k_ps_ice, 100));
    try std.testing.expect(!tbl.isBlocked(k_other_caster, 100));
    try std.testing.expect(!tbl.isBlocked(k_other_game, 100));
}

test "IndependentNhdTable isolates identical unit IDs across different unit types (PvP / Shadow Master)" {
    var tbl = IndependentNhdTable(16, 4){};

    // Player (type 0, id 1) hits Monster (type 1, id 1)
    const k_player_hits_monster = NhdKey{
        .game_ptr = 0x1000,
        .target_unit_type = 1,
        .target_unit_id = 1,
        .caster_unit_type = 0,
        .caster_unit_id = 1,
        .missile_class_id = 558,
    };
    // Player (type 0, id 1) hits another Player (type 0, id 1) in PvP — same target_unit_id, different target_unit_type
    const k_player_hits_player = NhdKey{
        .game_ptr = 0x1000,
        .target_unit_type = 0,
        .target_unit_id = 1,
        .caster_unit_type = 0,
        .caster_unit_id = 1,
        .missile_class_id = 558,
    };
    // Shadow Master (type 1, id 1) hits Monster (type 1, id 1) — same caster_unit_id, different caster_unit_type
    const k_shadow_hits_monster = NhdKey{
        .game_ptr = 0x1000,
        .target_unit_type = 1,
        .target_unit_id = 1,
        .caster_unit_type = 1,
        .caster_unit_id = 1,
        .missile_class_id = 558,
    };

    tbl.recordHit(k_player_hits_monster, 200, 4);
    try std.testing.expect(tbl.isBlocked(k_player_hits_monster, 201));
    try std.testing.expect(!tbl.isBlocked(k_player_hits_player, 201));
    try std.testing.expect(!tbl.isBlocked(k_shadow_hits_monster, 201));
}

test "IndependentNhdTable overwrites existing key and handles 32-bit frame wraparound" {
    var tbl = IndependentNhdTable(16, 4){};
    const key = NhdKey{ .game_ptr = 0xABCD, .target_unit_type = 1, .target_unit_id = 7, .caster_unit_type = 0, .caster_unit_id = 3, .missile_class_id = 558 };

    const start: u32 = 0xFFFF_FFFE;
    tbl.recordHit(key, start, 4); // expires at 0x0000_0002
    try std.testing.expect(tbl.isBlocked(key, 0xFFFF_FFFE));
    try std.testing.expect(tbl.isBlocked(key, 0xFFFF_FFFF));
    try std.testing.expect(tbl.isBlocked(key, 0x0000_0000));
    try std.testing.expect(tbl.isBlocked(key, 0x0000_0001));
    try std.testing.expect(!tbl.isBlocked(key, 0x0000_0002));

    tbl.recordHit(key, 50, 4);
    tbl.recordHit(key, 52, 4); // now expires at 56
    try std.testing.expect(tbl.isBlocked(key, 55));
    try std.testing.expect(!tbl.isBlocked(key, 56));
}

test "IndependentNhdTable evicts earliest-expiring entry on set collision without crashing" {
    var tbl = IndependentNhdTable(1, 2){};
    const k1 = NhdKey{ .game_ptr = 1, .target_unit_type = 1, .target_unit_id = 1, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 558 };
    const k2 = NhdKey{ .game_ptr = 1, .target_unit_type = 1, .target_unit_id = 2, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 558 };
    const k3 = NhdKey{ .game_ptr = 1, .target_unit_type = 1, .target_unit_id = 3, .caster_unit_type = 0, .caster_unit_id = 1, .missile_class_id = 558 };

    tbl.recordHit(k1, 100, 4); // expires 104 (earliest)
    tbl.recordHit(k2, 102, 4); // expires 106
    tbl.recordHit(k3, 103, 4); // evicts k1, keeps k2 and k3

    try std.testing.expect(!tbl.isBlocked(k1, 103));
    try std.testing.expect(tbl.isBlocked(k2, 103));
    try std.testing.expect(tbl.isBlocked(k3, 103));
}
