const std = @import("std");

/// Pure in-process SplitMix32 / MurmurHash3 avalanche PRNG shared by Rune Exchange and Diablo Clone.
pub const Prng = struct {
    state: u32 = 0x9e3779b9, // Golden ratio constant avoids zero-state lockup

    /// Advance state with caller-supplied entropy and tick, returning an avalanche-mixed 32-bit value.
    pub fn next(self: *Prng, entropy: u32, tick: u32) u32 {
        self.state ^= tick;
        self.state ^= entropy;
        self.state +%= 0x9e3779b9;

        var mix: u32 = self.state;
        mix ^= mix >> 16;
        mix *%= 0x85ebca6b;
        mix ^= mix >> 13;
        mix *%= 0xc2b2ae35;
        mix ^= mix >> 16;
        return mix;
    }

    /// Roll a percentage probability in [0, 100]. 0 always fails; >= 100 always succeeds.
    pub fn rollChance(self: *Prng, pct: u32, entropy: u32, tick: u32) bool {
        if (pct >= 100) return true;
        if (pct == 0) return false;

        const mix = self.next(entropy, tick);
        const roll = (mix % 100) + 1;
        return roll <= pct;
    }
};

test "Prng boundary probabilities 0 and 100" {
    var rng = Prng{};
    for (0..64) |i| {
        const v: u32 = @intCast(i);
        try std.testing.expect(!rng.rollChance(0, v, v * 17));
        try std.testing.expect(rng.rollChance(100, v, v * 17));
        try std.testing.expect(rng.rollChance(150, v, v * 17));
    }
}

test "Prng determinism and avalanche on sequential inputs" {
    var a = Prng{};
    var b = Prng{};

    const v1 = a.next(1001, 5000);
    const v2 = b.next(1001, 5000);
    try std.testing.expectEqual(v1, v2);

    // Consecutive item IDs with identical tick should still produce distinct avalanche outputs
    const v3 = a.next(1002, 5000);
    try std.testing.expect(v1 != v3);
}

test "Prng 50% roll hits both true and false over sample" {
    var rng = Prng{};
    var hits: usize = 0;
    for (0..200) |i| {
        const idx: u32 = @intCast(i);
        if (rng.rollChance(50, idx, idx * 31 + 7)) hits += 1;
    }
    try std.testing.expect(hits > 50 and hits < 150);
}
