const std = @import("std");

pub const MAGIC = [4]u8{ 'D', '2', 'V', 'S' };
pub const SCHEMA_VERSION: u16 = 1;
pub const HEADER_SIZE: usize = 24;
pub const MAX_ITEMS: u16 = 48;
pub const MAX_PAYLOAD_LEN: u32 = 65536;
pub const MAX_ENVELOPE_SIZE: usize = HEADER_SIZE + MAX_PAYLOAD_LEN;
pub const MIN_GROUP_LEN: usize = 4;

pub const EnvelopeError = error{
    TooShort,
    BadMagic,
    UnsupportedVersion,
    TooManyItems,
    PayloadTooLarge,
    LengthMismatch,
    CrcMismatch,
    CorruptFrame,
    BadItemMagic,
    ItemCountMismatch,
    BufferTooSmall,
    InvalidGroup,
};

pub const Header = struct {
    schema_version: u16,
    flags: u16,
    item_count: u16,
    reserved: u16,
    payload_len: u32,
    crc32: u32,
    reserved2: u32,
};

pub const ParsedEnvelope = struct {
    header: Header,
    body: []const u8,

    pub fn groupIterator(self: *const ParsedEnvelope) GroupIterator {
        return .{ .body = self.body, .offset = 0 };
    }
};

pub const GroupIterator = struct {
    body: []const u8,
    offset: usize = 0,

    pub fn next(self: *GroupIterator) ?[]const u8 {
        if (self.offset >= self.body.len) return null;
        if (self.offset + 2 > self.body.len) return null;
        const group_len = std.mem.readInt(u16, self.body[self.offset..][0..2], .little);
        const start = self.offset + 2;
        const end = start + group_len;
        if (end > self.body.len) return null;
        self.offset = end;
        return self.body[start..end];
    }
};

/// Compute standard IEEE CRC32 over header[0..16] + body[0..payload_len].
pub fn computeEnvelopeCrc32(header_prefix: *const [16]u8, body: []const u8) u32 {
    var hasher = std.hash.Crc32.init();
    hasher.update(header_prefix);
    hasher.update(body);
    return hasher.final();
}

/// FNV-1a 64-bit fingerprint over body bytes for fast dirty detection.
pub fn computeBodyFingerprint(body: []const u8) u64 {
    var h: u64 = 0xcbf29ce484222325;
    for (body) |b| {
        h ^= b;
        h *%= 0x100000001b3;
    }
    return h;
}

/// Write a valid 24-byte empty D2VS envelope into `out`.
pub fn encodeEmpty(out: []u8) EnvelopeError![]const u8 {
    var builder = try EnvelopeBuilder.init(out);
    return builder.finish();
}

/// Incremental builder for D2VS envelopes directly into a caller-supplied buffer.
pub const EnvelopeBuilder = struct {
    buf: []u8,
    body_len: usize = 0,
    item_count: u16 = 0,
    flags: u16 = 0,

    pub fn init(buf: []u8) EnvelopeError!EnvelopeBuilder {
        if (buf.len < HEADER_SIZE) return EnvelopeError.BufferTooSmall;
        return .{ .buf = buf };
    }

    pub fn addItemGroup(self: *EnvelopeBuilder, raw_jm_group: []const u8) EnvelopeError!void {
        if (self.item_count >= MAX_ITEMS) return EnvelopeError.TooManyItems;
        if (raw_jm_group.len < MIN_GROUP_LEN or raw_jm_group.len > std.math.maxInt(u16)) {
            return EnvelopeError.InvalidGroup;
        }
        if (raw_jm_group[0] != 'J' or raw_jm_group[1] != 'M') {
            return EnvelopeError.BadItemMagic;
        }

        const frame_size = 2 + raw_jm_group.len;
        if (self.body_len + frame_size > MAX_PAYLOAD_LEN) {
            return EnvelopeError.PayloadTooLarge;
        }
        if (HEADER_SIZE + self.body_len + frame_size > self.buf.len) {
            return EnvelopeError.BufferTooSmall;
        }

        const dst_off = HEADER_SIZE + self.body_len;
        std.mem.writeInt(u16, self.buf[dst_off..][0..2], @intCast(raw_jm_group.len), .little);
        @memcpy(self.buf[dst_off + 2 .. dst_off + frame_size], raw_jm_group);

        self.body_len += frame_size;
        self.item_count += 1;
    }

    pub fn bodySlice(self: *const EnvelopeBuilder) []const u8 {
        return self.buf[HEADER_SIZE .. HEADER_SIZE + self.body_len];
    }

    pub fn finish(self: *EnvelopeBuilder) []const u8 {
        @memcpy(self.buf[0..4], &MAGIC);
        std.mem.writeInt(u16, self.buf[4..6], SCHEMA_VERSION, .little);
        std.mem.writeInt(u16, self.buf[6..8], self.flags, .little);
        std.mem.writeInt(u16, self.buf[8..10], self.item_count, .little);
        std.mem.writeInt(u16, self.buf[10..12], 0, .little);
        std.mem.writeInt(u32, self.buf[12..16], @intCast(self.body_len), .little);

        const body = self.buf[HEADER_SIZE .. HEADER_SIZE + self.body_len];
        const crc = computeEnvelopeCrc32(self.buf[0..16], body);
        std.mem.writeInt(u32, self.buf[16..20], crc, .little);
        std.mem.writeInt(u32, self.buf[20..24], 0, .little);

        return self.buf[0 .. HEADER_SIZE + self.body_len];
    }
};

/// Strict Fail-Closed validation and parsing of a D2VS envelope.
/// Verifies:
/// 1. Total length == 24 + payload_len
/// 2. magic == "D2VS", schema_version == 1
/// 3. item_count <= 48, payload_len <= 65536
/// 4. IEEE CRC32 over header[0..16] + body[0..payload_len] matches header[16..20]
/// 5. Exactly `item_count` frames exist, sum(2 + group_len) == payload_len,
///    each group_len >= 4 and starts with "JM".
pub fn validateAndParse(raw: []const u8) EnvelopeError!ParsedEnvelope {
    if (raw.len < HEADER_SIZE) return EnvelopeError.TooShort;
    if (!std.mem.eql(u8, raw[0..4], &MAGIC)) return EnvelopeError.BadMagic;

    const schema_version = std.mem.readInt(u16, raw[4..6], .little);
    if (schema_version != SCHEMA_VERSION) return EnvelopeError.UnsupportedVersion;

    const flags = std.mem.readInt(u16, raw[6..8], .little);
    const item_count = std.mem.readInt(u16, raw[8..10], .little);
    const reserved = std.mem.readInt(u16, raw[10..12], .little);
    const payload_len = std.mem.readInt(u32, raw[12..16], .little);
    const stored_crc = std.mem.readInt(u32, raw[16..20], .little);
    const reserved2 = std.mem.readInt(u32, raw[20..24], .little);

    if (item_count > MAX_ITEMS) return EnvelopeError.TooManyItems;
    if (payload_len > MAX_PAYLOAD_LEN) return EnvelopeError.PayloadTooLarge;
    if (raw.len != HEADER_SIZE + @as(usize, payload_len)) return EnvelopeError.LengthMismatch;

    const body = raw[HEADER_SIZE..];
    const calc_crc = computeEnvelopeCrc32(raw[0..16], body);
    if (calc_crc != stored_crc) return EnvelopeError.CrcMismatch;

    var offset: usize = 0;
    var count: u16 = 0;
    while (offset < body.len) {
        if (count >= item_count) return EnvelopeError.ItemCountMismatch;
        if (offset + 2 > body.len) return EnvelopeError.CorruptFrame;

        const group_len = std.mem.readInt(u16, body[offset..][0..2], .little);
        if (group_len < MIN_GROUP_LEN) return EnvelopeError.CorruptFrame;

        const start = offset + 2;
        const end = start + group_len;
        if (end > body.len) return EnvelopeError.CorruptFrame;

        if (body[start] != 'J' or body[start + 1] != 'M') {
            return EnvelopeError.BadItemMagic;
        }

        offset = end;
        count += 1;
    }

    if (count != item_count or offset != body.len) {
        return EnvelopeError.ItemCountMismatch;
    }

    return .{
        .header = .{
            .schema_version = schema_version,
            .flags = flags,
            .item_count = item_count,
            .reserved = reserved,
            .payload_len = payload_len,
            .crc32 = stored_crc,
            .reserved2 = reserved2,
        },
        .body = body,
    };
}

// ============================================================================
// Host Unit Tests
// ============================================================================

test "encodeEmpty produces valid 24-byte D2VS envelope" {
    var buf: [64]u8 = undefined;
    const raw = try encodeEmpty(&buf);
    try std.testing.expectEqual(@as(usize, 24), raw.len);
    try std.testing.expectEqualSlices(u8, "D2VS", raw[0..4]);

    const parsed = try validateAndParse(raw);
    try std.testing.expectEqual(@as(u16, 1), parsed.header.schema_version);
    try std.testing.expectEqual(@as(u16, 0), parsed.header.item_count);
    try std.testing.expectEqual(@as(u32, 0), parsed.header.payload_len);
    try std.testing.expectEqual(@as(usize, 0), parsed.body.len);

    var it = parsed.groupIterator();
    try std.testing.expect(it.next() == null);
}

test "EnvelopeBuilder encodes and validates full 48-item page round-trip" {
    const buf = try std.testing.allocator.alloc(u8, MAX_ENVELOPE_SIZE);
    defer std.testing.allocator.free(buf);

    var builder = try EnvelopeBuilder.init(buf);
    var sample: [32]u8 = undefined;
    for (0..48) |i| {
        @memset(&sample, @intCast(i + 1));
        sample[0] = 'J';
        sample[1] = 'M';
        try builder.addItemGroup(&sample);
    }

    // 49th item must be rejected
    try std.testing.expectError(EnvelopeError.TooManyItems, builder.addItemGroup(&sample));

    const encoded = builder.finish();
    const parsed = try validateAndParse(encoded);
    try std.testing.expectEqual(@as(u16, 48), parsed.header.item_count);
    try std.testing.expectEqual(@as(u32, 48 * (2 + 32)), parsed.header.payload_len);

    var it = parsed.groupIterator();
    var seen: usize = 0;
    while (it.next()) |grp| {
        try std.testing.expectEqual(@as(usize, 32), grp.len);
        try std.testing.expectEqual(@as(u8, 'J'), grp[0]);
        try std.testing.expectEqual(@as(u8, 'M'), grp[1]);
        try std.testing.expectEqual(@as(u8, @intCast(seen + 1)), grp[2]);
        seen += 1;
    }
    try std.testing.expectEqual(@as(usize, 48), seen);
}

test "EnvelopeBuilder rejects payload exceeding 65536 bytes" {
    const buf = try std.testing.allocator.alloc(u8, MAX_ENVELOPE_SIZE + 4096);
    defer std.testing.allocator.free(buf);

    var builder = try EnvelopeBuilder.init(buf);
    var big_group: [2048]u8 = [_]u8{0x55} ** 2048;
    big_group[0] = 'J';
    big_group[1] = 'M';

    // 31 * 2050 = 63550 <= 65536
    for (0..31) |_| {
        try builder.addItemGroup(&big_group);
    }
    // 32nd * 2050 = 65600 > 65536 -> must fail
    try std.testing.expectError(EnvelopeError.PayloadTooLarge, builder.addItemGroup(&big_group));
}

test "validateAndParse fails closed on bit-flip CRC corruption in header or body" {
    var buf: [128]u8 = undefined;
    var builder = try EnvelopeBuilder.init(&buf);
    try builder.addItemGroup("JM\x10\x20\x30\x40");
    const encoded = builder.finish();

    var corrupted: [128]u8 = undefined;
    @memcpy(corrupted[0..encoded.len], encoded);

    // Flip 1 bit in body
    corrupted[HEADER_SIZE + 3] ^= 0x01;
    try std.testing.expectError(EnvelopeError.CrcMismatch, validateAndParse(corrupted[0..encoded.len]));

    // Restore body, flip 1 bit in header flags
    @memcpy(corrupted[0..encoded.len], encoded);
    corrupted[6] ^= 0x80;
    try std.testing.expectError(EnvelopeError.CrcMismatch, validateAndParse(corrupted[0..encoded.len]));
}

test "validateAndParse rejects bad magic, version, length mismatch, frame mismatch, and non-JM" {
    var buf: [128]u8 = undefined;
    var builder = try EnvelopeBuilder.init(&buf);
    try builder.addItemGroup("JM\xAA\xBB\xCC");
    const encoded = builder.finish();

    // Bad magic
    var bad: [128]u8 = undefined;
    @memcpy(bad[0..encoded.len], encoded);
    bad[0] = 'X';
    try std.testing.expectError(EnvelopeError.BadMagic, validateAndParse(bad[0..encoded.len]));

    // Bad schema version
    @memcpy(bad[0..encoded.len], encoded);
    std.mem.writeInt(u16, bad[4..6], 2, .little);
    try std.testing.expectError(EnvelopeError.UnsupportedVersion, validateAndParse(bad[0..encoded.len]));

    // Truncated length
    try std.testing.expectError(EnvelopeError.LengthMismatch, validateAndParse(encoded[0 .. encoded.len - 1]));

    // Manually craft valid CRC with non-JM item magic
    @memcpy(bad[0..encoded.len], encoded);
    bad[HEADER_SIZE + 2] = 'N';
    bad[HEADER_SIZE + 3] = 'O';
    const bad_crc = computeEnvelopeCrc32(bad[0..16], bad[HEADER_SIZE..encoded.len]);
    std.mem.writeInt(u32, bad[16..20], bad_crc, .little);
    try std.testing.expectError(EnvelopeError.BadItemMagic, validateAndParse(bad[0..encoded.len]));

    // Manually craft valid CRC with wrong group_len exceeding body
    @memcpy(bad[0..encoded.len], encoded);
    std.mem.writeInt(u16, bad[HEADER_SIZE..][0..2], 99, .little);
    const crc2 = computeEnvelopeCrc32(bad[0..16], bad[HEADER_SIZE..encoded.len]);
    std.mem.writeInt(u32, bad[16..20], crc2, .little);
    try std.testing.expectError(EnvelopeError.CorruptFrame, validateAndParse(bad[0..encoded.len]));

    // Manually craft valid CRC with item_count mismatch (header says 2, body has 1)
    @memcpy(bad[0..encoded.len], encoded);
    std.mem.writeInt(u16, bad[8..10], 2, .little);
    const crc3 = computeEnvelopeCrc32(bad[0..16], bad[HEADER_SIZE..encoded.len]);
    std.mem.writeInt(u32, bad[16..20], crc3, .little);
    try std.testing.expectError(EnvelopeError.ItemCountMismatch, validateAndParse(bad[0..encoded.len]));
}
