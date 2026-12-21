const std = @import("std");

/// Pure in-process SplitMix32 / MurmurHash3 avalanche PRNG shared across Cube Enhance recipes.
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

    /// Return a value in the inclusive range [min_val, max_val].
    pub fn nextInRange(self: *Prng, min_val: u32, max_val: u32, entropy: u32, tick: u32) u32 {
        if (max_val <= min_val) return min_val;
        const span: u32 = (max_val - min_val) + 1;
        return min_val + (self.next(entropy, tick) % span);
    }
};

test "Prng determinism and avalanche on sequential inputs" {
    var a = Prng{};
    var b = Prng{};

    const v1 = a.next(1001, 5000);
    const v2 = b.next(1001, 5000);
    try std.testing.expectEqual(v1, v2);

    // Consecutive calls with identical tick and entropy still diverge via Weyl state step
    const v3 = a.next(1001, 5000);
    try std.testing.expect(v1 != v3);
}

test "Prng nextInRange respects inclusive bounds" {
    var rng = Prng{};
    try std.testing.expectEqual(@as(u32, 5), rng.nextInRange(5, 5, 1, 10));
    try std.testing.expectEqual(@as(u32, 8), rng.nextInRange(8, 3, 1, 10));

    var seen_min = false;
    var seen_max = false;
    for (0..100) |i| {
        const val = rng.nextInRange(1, 3, @intCast(i), 12345);
        try std.testing.expect(val >= 1 and val <= 3);
        if (val == 1) seen_min = true;
        if (val == 3) seen_max = true;
    }
    try std.testing.expect(seen_min and seen_max);
}
