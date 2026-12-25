const std = @import("std");

pub const PROTO_VER: u8 = 1;
pub const FRAME_HEADER_SIZE: usize = 10; // [u32 frame_len][u8 proto_ver][u8 op][u32 req_id]
pub const FRAME_META_SIZE: usize = 6; // proto_ver(1) + op(1) + req_id(4)
pub const MAX_FRAME_LEN: u32 = 131072;

pub const Op = enum(u8) {
    hello = 0x01,
    load_meta = 0x02,
    get_page = 0x03,
    commit_swap = 0x04,
    archive_hc = 0x05,
};

pub const Status = enum(u8) {
    ok = 0x00,
    err_unauthorized = 0x01,
    err_bad_request = 0x02,
    err_version_conflict = 0x03,
    err_internal = 0x04,
};

pub const WireError = error{
    BufferTooSmall,
    StringTooLong,
    FrameTooShort,
    FrameTooLarge,
    UnsupportedVersion,
    UnknownOp,
    UnknownStatus,
    OpMismatch,
    ReqIdMismatch,
    TruncatedPayload,
    TrailingBytes,
};

pub const FrameHeader = struct {
    frame_len: u32,
    proto_ver: u8,
    op: Op,
    req_id: u32,

    pub fn payloadLen(self: FrameHeader) usize {
        return @as(usize, self.frame_len) - FRAME_META_SIZE;
    }
};

pub const ErrorBody = struct {
    status: Status,
    msg: []const u8,
};

pub const LoadMetaResp = union(enum) {
    ok: struct {
        owner_version: u64,
    },
    err: ErrorBody,
};

pub const GetPageResp = union(enum) {
    ok: struct {
        owner_version: u64,
        data: []const u8,
    },
    err: ErrorBody,
};

pub const CommitSwapResp = union(enum) {
    ok: struct {
        new_owner_version: u64,
        target_payload: []const u8,
    },
    err: ErrorBody,
};

pub const ArchiveHcResp = union(enum) {
    ok: struct {
        archive_id: []const u8,
    },
    err: ErrorBody,
};

pub const HelloResp = union(enum) {
    ok: void,
    err: ErrorBody,
};

// ============================================================================
// Low-level Writer / Reader helpers (Little-Endian)
// ============================================================================

const Writer = struct {
    buf: []u8,
    pos: usize = FRAME_HEADER_SIZE,

    fn init(buf: []u8) WireError!Writer {
        if (buf.len < FRAME_HEADER_SIZE) return WireError.BufferTooSmall;
        return .{ .buf = buf };
    }

    fn writeU8(self: *Writer, v: u8) WireError!void {
        if (self.pos + 1 > self.buf.len) return WireError.BufferTooSmall;
        self.buf[self.pos] = v;
        self.pos += 1;
    }

    fn writeU32(self: *Writer, v: u32) WireError!void {
        if (self.pos + 4 > self.buf.len) return WireError.BufferTooSmall;
        std.mem.writeInt(u32, self.buf[self.pos..][0..4], v, .little);
        self.pos += 4;
    }

    fn writeU64(self: *Writer, v: u64) WireError!void {
        if (self.pos + 8 > self.buf.len) return WireError.BufferTooSmall;
        std.mem.writeInt(u64, self.buf[self.pos..][0..8], v, .little);
        self.pos += 8;
    }

    fn writeShortStr(self: *Writer, s: []const u8) WireError!void {
        if (s.len > std.math.maxInt(u8)) return WireError.StringTooLong;
        if (self.pos + 1 + s.len > self.buf.len) return WireError.BufferTooSmall;
        self.buf[self.pos] = @intCast(s.len);
        self.pos += 1;
        @memcpy(self.buf[self.pos .. self.pos + s.len], s);
        self.pos += s.len;
    }

    fn writeBytes(self: *Writer, data: []const u8) WireError!void {
        if (self.pos + data.len > self.buf.len) return WireError.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + data.len], data);
        self.pos += data.len;
    }

    fn finish(self: *Writer, op: Op, req_id: u32) WireError![]const u8 {
        const frame_len_usize = self.pos - 4;
        if (frame_len_usize > MAX_FRAME_LEN) return WireError.FrameTooLarge;
        std.mem.writeInt(u32, self.buf[0..4], @intCast(frame_len_usize), .little);
        self.buf[4] = PROTO_VER;
        self.buf[5] = @intFromEnum(op);
        std.mem.writeInt(u32, self.buf[6..10], req_id, .little);
        return self.buf[0..self.pos];
    }
};

const Reader = struct {
    buf: []const u8,
    pos: usize = 0,

    fn readU8(self: *Reader) WireError!u8 {
        if (self.pos + 1 > self.buf.len) return WireError.TruncatedPayload;
        const v = self.buf[self.pos];
        self.pos += 1;
        return v;
    }

    fn readU16(self: *Reader) WireError!u16 {
        if (self.pos + 2 > self.buf.len) return WireError.TruncatedPayload;
        const v = std.mem.readInt(u16, self.buf[self.pos..][0..2], .little);
        self.pos += 2;
        return v;
    }

    fn readU32(self: *Reader) WireError!u32 {
        if (self.pos + 4 > self.buf.len) return WireError.TruncatedPayload;
        const v = std.mem.readInt(u32, self.buf[self.pos..][0..4], .little);
        self.pos += 4;
        return v;
    }

    fn readU64(self: *Reader) WireError!u64 {
        if (self.pos + 8 > self.buf.len) return WireError.TruncatedPayload;
        const v = std.mem.readInt(u64, self.buf[self.pos..][0..8], .little);
        self.pos += 8;
        return v;
    }

    fn readShortStr(self: *Reader) WireError![]const u8 {
        const len = try self.readU8();
        return self.readSlice(len);
    }

    fn readSlice(self: *Reader, len: usize) WireError![]const u8 {
        if (self.pos + len > self.buf.len) return WireError.TruncatedPayload;
        const s = self.buf[self.pos .. self.pos + len];
        self.pos += len;
        return s;
    }

    fn expectEnd(self: *const Reader) WireError!void {
        if (self.pos != self.buf.len) return WireError.TrailingBytes;
    }
};

// ============================================================================
// Frame Header Codec
// ============================================================================

pub fn decodeFrameHeader(raw: *const [FRAME_HEADER_SIZE]u8) WireError!FrameHeader {
    const frame_len = std.mem.readInt(u32, raw[0..4], .little);
    if (frame_len < FRAME_META_SIZE) return WireError.FrameTooShort;
    if (frame_len > MAX_FRAME_LEN) return WireError.FrameTooLarge;

    const proto_ver = raw[4];
    if (proto_ver != PROTO_VER) return WireError.UnsupportedVersion;

    const op = opFromU8(raw[5]) orelse return WireError.UnknownOp;
    const req_id = std.mem.readInt(u32, raw[6..10], .little);

    return .{
        .frame_len = frame_len,
        .proto_ver = proto_ver,
        .op = op,
        .req_id = req_id,
    };
}

pub fn validateResponseHeader(hdr: FrameHeader, expected_op: Op, expected_req_id: u32) WireError!void {
    if (hdr.op != expected_op) return WireError.OpMismatch;
    if (hdr.req_id != expected_req_id) return WireError.ReqIdMismatch;
}

// ============================================================================
// Request Encoders (5 Ops)
// ============================================================================

/// 0x01 HELLO: Req [str auth_token][str gs_id]
pub fn encodeHelloReq(out: []u8, req_id: u32, auth_token: []const u8, gs_id: []const u8) WireError![]const u8 {
    var w = try Writer.init(out);
    try w.writeShortStr(auth_token);
    try w.writeShortStr(gs_id);
    return w.finish(.hello, req_id);
}

/// 0x02 LOAD_META: Req [str account][str char_name][str mode_scope]
pub fn encodeLoadMetaReq(
    out: []u8,
    req_id: u32,
    account: []const u8,
    char_name: []const u8,
    mode_scope: []const u8,
) WireError![]const u8 {
    var w = try Writer.init(out);
    try w.writeShortStr(account);
    try w.writeShortStr(char_name);
    try w.writeShortStr(mode_scope);
    return w.finish(.load_meta, req_id);
}

/// 0x03 GET_PAGE: Req [str account][str char_name][str mode_scope][u8 page_no]
pub fn encodeGetPageReq(
    out: []u8,
    req_id: u32,
    account: []const u8,
    char_name: []const u8,
    mode_scope: []const u8,
    page_no: u8,
) WireError![]const u8 {
    var w = try Writer.init(out);
    try w.writeShortStr(account);
    try w.writeShortStr(char_name);
    try w.writeShortStr(mode_scope);
    try w.writeU8(page_no);
    return w.finish(.get_page, req_id);
}

/// 0x04 COMMIT_SWAP:
/// Req [str account][str char_name][str mode_scope][u64 expected_owner_ver]
///     [u8 write_page_no][u32 write_len][write_payload][u8 target_page_no]
pub fn encodeCommitSwapReq(
    out: []u8,
    req_id: u32,
    account: []const u8,
    char_name: []const u8,
    mode_scope: []const u8,
    expected_owner_ver: u64,
    write_page_no: u8,
    write_payload: []const u8,
    target_page_no: u8,
) WireError![]const u8 {
    var w = try Writer.init(out);
    try w.writeShortStr(account);
    try w.writeShortStr(char_name);
    try w.writeShortStr(mode_scope);
    try w.writeU64(expected_owner_ver);
    try w.writeU8(write_page_no);
    try w.writeU32(@intCast(write_payload.len));
    try w.writeBytes(write_payload);
    try w.writeU8(target_page_no);
    return w.finish(.commit_swap, req_id);
}

/// 0x05 ARCHIVE_HC: Req [str account][str char_name][str mode_scope]
pub fn encodeArchiveHcReq(
    out: []u8,
    req_id: u32,
    account: []const u8,
    char_name: []const u8,
    mode_scope: []const u8,
) WireError![]const u8 {
    var w = try Writer.init(out);
    try w.writeShortStr(account);
    try w.writeShortStr(char_name);
    try w.writeShortStr(mode_scope);
    return w.finish(.archive_hc, req_id);
}

// ============================================================================
// Response Decoders (5 Ops + Common Error Prefix)
// ============================================================================

fn opFromU8(v: u8) ?Op {
    return switch (v) {
        0x01 => .hello,
        0x02 => .load_meta,
        0x03 => .get_page,
        0x04 => .commit_swap,
        0x05 => .archive_hc,
        else => null,
    };
}

fn statusFromU8(v: u8) ?Status {
    return switch (v) {
        0x00 => .ok,
        0x01 => .err_unauthorized,
        0x02 => .err_bad_request,
        0x03 => .err_version_conflict,
        0x04 => .err_internal,
        else => null,
    };
}

fn parseStatusOrErr(r: *Reader) WireError!?ErrorBody {
    const raw_status = try r.readU8();
    const status = statusFromU8(raw_status) orelse return WireError.UnknownStatus;
    if (status == .ok) return null;

    const err_len = try r.readU16();
    const err_msg = try r.readSlice(err_len);
    try r.expectEnd();
    return .{ .status = status, .msg = err_msg };
}

/// 0x01 HELLO Resp(OK): empty
pub fn decodeHelloResp(payload: []const u8) WireError!HelloResp {
    var r = Reader{ .buf = payload };
    if (try parseStatusOrErr(&r)) |e| return .{ .err = e };
    try r.expectEnd();
    return .{ .ok = {} };
}

/// 0x02 LOAD_META Resp(OK): [u64 owner_version]
pub fn decodeLoadMetaResp(payload: []const u8) WireError!LoadMetaResp {
    var r = Reader{ .buf = payload };
    if (try parseStatusOrErr(&r)) |e| return .{ .err = e };
    const owner_version = try r.readU64();
    try r.expectEnd();
    return .{ .ok = .{ .owner_version = owner_version } };
}

/// 0x03 GET_PAGE Resp(OK): [u64 owner_version][u32 data_len][data]
pub fn decodeGetPageResp(payload: []const u8) WireError!GetPageResp {
    var r = Reader{ .buf = payload };
    if (try parseStatusOrErr(&r)) |e| return .{ .err = e };
    const owner_version = try r.readU64();
    const data_len = try r.readU32();
    const data = try r.readSlice(data_len);
    try r.expectEnd();
    return .{ .ok = .{ .owner_version = owner_version, .data = data } };
}

/// 0x04 COMMIT_SWAP Resp(OK): [u64 new_owner_version][u32 target_len][target_payload]
pub fn decodeCommitSwapResp(payload: []const u8) WireError!CommitSwapResp {
    var r = Reader{ .buf = payload };
    if (try parseStatusOrErr(&r)) |e| return .{ .err = e };
    const new_owner_version = try r.readU64();
    const target_len = try r.readU32();
    const target_payload = try r.readSlice(target_len);
    try r.expectEnd();
    return .{ .ok = .{ .new_owner_version = new_owner_version, .target_payload = target_payload } };
}

/// 0x05 ARCHIVE_HC Resp(OK): [str archive_id_uuid]
pub fn decodeArchiveHcResp(payload: []const u8) WireError!ArchiveHcResp {
    var r = Reader{ .buf = payload };
    if (try parseStatusOrErr(&r)) |e| return .{ .err = e };
    const archive_id = try r.readShortStr();
    try r.expectEnd();
    return .{ .ok = .{ .archive_id = archive_id } };
}

// ============================================================================
// Host Unit Tests
// ============================================================================

test "HELLO request wire layout matches exact byte contract" {
    var buf: [128]u8 = undefined;
    const frame = try encodeHelloReq(&buf, 0x11223344, "tok", "gs1");

    // Payload = [3,"tok"][3,"gs1"] = 8 bytes -> frame_len = 6 + 8 = 14
    try std.testing.expectEqual(@as(usize, 18), frame.len);
    const hdr = try decodeFrameHeader(frame[0..10]);
    try std.testing.expectEqual(@as(u32, 14), hdr.frame_len);
    try std.testing.expectEqual(@as(u8, 1), hdr.proto_ver);
    try std.testing.expectEqual(Op.hello, hdr.op);
    try std.testing.expectEqual(@as(u32, 0x11223344), hdr.req_id);
    try std.testing.expectEqual(@as(usize, 8), hdr.payloadLen());
    try std.testing.expectEqualSlices(u8, &[_]u8{ 3, 't', 'o', 'k', 3, 'g', 's', '1' }, frame[10..]);

    const ok = try decodeHelloResp(&[_]u8{0x00});
    try std.testing.expect(ok == .ok);

    const err_payload = [_]u8{ 0x01, 4, 0, 'd', 'e', 'n', 'y' };
    const err_res = try decodeHelloResp(&err_payload);
    try std.testing.expectEqual(Status.err_unauthorized, err_res.err.status);
    try std.testing.expectEqualStrings("deny", err_res.err.msg);
}

test "LOAD_META and GET_PAGE request/response encoding & decoding" {
    var buf: [256]u8 = undefined;
    const lm = try encodeLoadMetaReq(&buf, 7, "acc", "hero", "sc_lad_lod");
    const lm_hdr = try decodeFrameHeader(lm[0..10]);
    try validateResponseHeader(lm_hdr, .load_meta, 7);
    try std.testing.expectEqual(@as(usize, (1 + 3) + (1 + 4) + (1 + 10)), lm_hdr.payloadLen());

    var lm_resp: [9]u8 = undefined;
    lm_resp[0] = 0x00;
    std.mem.writeInt(u64, lm_resp[1..9], 42, .little);
    const parsed_lm = try decodeLoadMetaResp(&lm_resp);
    try std.testing.expectEqual(@as(u64, 42), parsed_lm.ok.owner_version);

    const gp = try encodeGetPageReq(&buf, 8, "acc", "hero", "sc_lad_lod", 3);
    const gp_hdr = try decodeFrameHeader(gp[0..10]);
    try validateResponseHeader(gp_hdr, .get_page, 8);
    try std.testing.expectEqual(@as(u8, 3), gp[gp.len - 1]);

    var gp_resp: [1 + 8 + 4 + 4]u8 = undefined;
    gp_resp[0] = 0x00;
    std.mem.writeInt(u64, gp_resp[1..9], 43, .little);
    std.mem.writeInt(u32, gp_resp[9..13], 4, .little);
    @memcpy(gp_resp[13..17], "D2VS");
    const parsed_gp = try decodeGetPageResp(&gp_resp);
    try std.testing.expectEqual(@as(u64, 43), parsed_gp.ok.owner_version);
    try std.testing.expectEqualSlices(u8, "D2VS", parsed_gp.ok.data);
}

test "COMMIT_SWAP and ARCHIVE_HC wire layout and CAS conflict error" {
    var buf: [256]u8 = undefined;
    const write_blob = "D2VS_MOCK_DATA";
    const cs = try encodeCommitSwapReq(&buf, 99, "acct", "sorc", "hc_nl_lod", 5, 2, write_blob, 3);
    const cs_hdr = try decodeFrameHeader(cs[0..10]);
    try validateResponseHeader(cs_hdr, .commit_swap, 99);

    // Check trailing fields of COMMIT_SWAP request
    var off: usize = 10;
    off += 1 + 4; // acct
    off += 1 + 4; // sorc
    off += 1 + 9; // hc_nl_lod
    try std.testing.expectEqual(@as(u64, 5), std.mem.readInt(u64, cs[off..][0..8], .little));
    off += 8;
    try std.testing.expectEqual(@as(u8, 2), cs[off]);
    off += 1;
    try std.testing.expectEqual(@as(u32, write_blob.len), std.mem.readInt(u32, cs[off..][0..4], .little));
    off += 4;
    try std.testing.expectEqualSlices(u8, write_blob, cs[off .. off + write_blob.len]);
    off += write_blob.len;
    try std.testing.expectEqual(@as(u8, 3), cs[off]);
    try std.testing.expectEqual(cs.len, off + 1);

    // OK COMMIT_SWAP response
    var cs_ok: [1 + 8 + 4 + 3]u8 = undefined;
    cs_ok[0] = 0x00;
    std.mem.writeInt(u64, cs_ok[1..9], 6, .little);
    std.mem.writeInt(u32, cs_ok[9..13], 3, .little);
    @memcpy(cs_ok[13..16], "XYZ");
    const parsed_cs = try decodeCommitSwapResp(&cs_ok);
    try std.testing.expectEqual(@as(u64, 6), parsed_cs.ok.new_owner_version);
    try std.testing.expectEqualSlices(u8, "XYZ", parsed_cs.ok.target_payload);

    // ERR_VERSION_CONFLICT response
    const cas_err = [_]u8{ 0x03, 8, 0 } ++ "conflict".*;
    const parsed_cas = try decodeCommitSwapResp(&cas_err);
    try std.testing.expectEqual(Status.err_version_conflict, parsed_cas.err.status);
    try std.testing.expectEqualStrings("conflict", parsed_cas.err.msg);

    // ARCHIVE_HC req & resp
    const hc = try encodeArchiveHcReq(&buf, 100, "acct", "hcguy", "hc_lad_lod");
    const hc_hdr = try decodeFrameHeader(hc[0..10]);
    try validateResponseHeader(hc_hdr, .archive_hc, 100);

    const uuid = "550e8400-e29b-41d4-a716-446655440000";
    var hc_resp: [1 + 1 + uuid.len]u8 = undefined;
    hc_resp[0] = 0x00;
    hc_resp[1] = uuid.len;
    @memcpy(hc_resp[2..], uuid);
    const parsed_hc = try decodeArchiveHcResp(&hc_resp);
    try std.testing.expectEqualStrings(uuid, parsed_hc.ok.archive_id);
}

test "frame header and payload decoders reject malformed, oversized, and truncated frames" {
    var hdr_bytes = [_]u8{0} ** 10;

    // frame_len < 6
    std.mem.writeInt(u32, hdr_bytes[0..4], 5, .little);
    hdr_bytes[4] = 1;
    hdr_bytes[5] = 1;
    try std.testing.expectError(WireError.FrameTooShort, decodeFrameHeader(&hdr_bytes));

    // frame_len > MAX_FRAME_LEN
    std.mem.writeInt(u32, hdr_bytes[0..4], MAX_FRAME_LEN + 1, .little);
    try std.testing.expectError(WireError.FrameTooLarge, decodeFrameHeader(&hdr_bytes));

    // bad proto_ver
    std.mem.writeInt(u32, hdr_bytes[0..4], 6, .little);
    hdr_bytes[4] = 2;
    try std.testing.expectError(WireError.UnsupportedVersion, decodeFrameHeader(&hdr_bytes));

    // unknown op
    hdr_bytes[4] = 1;
    hdr_bytes[5] = 0x99;
    try std.testing.expectError(WireError.UnknownOp, decodeFrameHeader(&hdr_bytes));

    // truncated payload / trailing bytes
    try std.testing.expectError(WireError.TruncatedPayload, decodeLoadMetaResp(&[_]u8{ 0x00, 1, 2, 3 }));
    try std.testing.expectError(WireError.TrailingBytes, decodeHelloResp(&[_]u8{ 0x00, 0xFF }));
}
