const std = @import("std");
const builtin = @import("builtin");
const win = std.os.windows;
const proto = @import("wire_protocol.zig");
const cfg_mod = @import("config.zig");

const SOCKET = usize;
const INVALID_SOCKET: SOCKET = ~@as(SOCKET, 0);
const SOCKET_ERROR: i32 = -1;

const AF_INET: i32 = 2;
const SOCK_STREAM: i32 = 1;
const IPPROTO_TCP: i32 = 6;
const SOL_SOCKET: i32 = 0xFFFF;
const SO_ERROR: i32 = 0x1007;
const SO_SNDTIMEO: i32 = 0x1005;
const SO_RCVTIMEO: i32 = 0x1006;
const TCP_NODELAY: i32 = 1;
const FIONBIO: u32 = 0x8004667E;
const INADDR_NONE: u32 = 0xFFFFFFFF;
const WSAEWOULDBLOCK: i32 = 10035;
const WSAEINPROGRESS: i32 = 10036;

const SockAddrIn = extern struct {
    sin_family: u16,
    sin_port: u16,
    sin_addr: u32,
    sin_zero: [8]u8 = [_]u8{0} ** 8,
};

const TimeVal = extern struct {
    tv_sec: i32,
    tv_usec: i32,
};

const FdSet = extern struct {
    fd_count: u32,
    fd_array: [64]SOCKET = [_]SOCKET{0} ** 64,
};

const HostEnt = extern struct {
    h_name: ?[*:0]u8,
    h_aliases: ?[*]?[*:0]u8,
    h_addrtype: i16,
    h_length: i16,
    h_addr_list: ?[*]?[*]const u8,
};

extern "kernel32" fn InitializeCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCriticalSection: *anyopaque) callconv(.winapi) void;

extern "ws2_32" fn WSAStartup(wVersionRequested: u16, lpWSAData: *anyopaque) callconv(.winapi) i32;
extern "ws2_32" fn WSACleanup() callconv(.winapi) i32;
extern "ws2_32" fn WSAGetLastError() callconv(.winapi) i32;
extern "ws2_32" fn socket(af: i32, sock_type: i32, protocol: i32) callconv(.winapi) SOCKET;
extern "ws2_32" fn closesocket(s: SOCKET) callconv(.winapi) i32;
extern "ws2_32" fn connect(s: SOCKET, name: *const SockAddrIn, namelen: i32) callconv(.winapi) i32;
extern "ws2_32" fn send(s: SOCKET, buf: [*]const u8, len: i32, flags: i32) callconv(.winapi) i32;
extern "ws2_32" fn recv(s: SOCKET, buf: [*]u8, len: i32, flags: i32) callconv(.winapi) i32;
extern "ws2_32" fn ioctlsocket(s: SOCKET, cmd: u32, argp: *u32) callconv(.winapi) i32;
extern "ws2_32" fn select(
    nfds: i32,
    readfds: ?*FdSet,
    writefds: ?*FdSet,
    exceptfds: ?*FdSet,
    timeout: ?*const TimeVal,
) callconv(.winapi) i32;
extern "ws2_32" fn setsockopt(
    s: SOCKET,
    level: i32,
    optname: i32,
    optval: [*]const u8,
    optlen: i32,
) callconv(.winapi) i32;
extern "ws2_32" fn getsockopt(
    s: SOCKET,
    level: i32,
    optname: i32,
    optval: [*]u8,
    optlen: *i32,
) callconv(.winapi) i32;
extern "ws2_32" fn htons(hostshort: u16) callconv(.winapi) u16;
extern "ws2_32" fn inet_addr(cp: [*:0]const u8) callconv(.winapi) u32;
extern "ws2_32" fn gethostbyname(name: [*:0]const u8) callconv(.winapi) ?*HostEnt;

pub const ClientError = error{
    NotInitialized,
    AuthTokenEmpty,
    DnsFailed,
    SocketCreateFailed,
    ConnectTimeout,
    ConnectFailed,
    SocketOptionFailed,
    SendFailed,
    RecvFailed,
    ShortRead,
    ProtocolError,
    OutputBufferTooSmall,
    Unauthorized,
    BadRequest,
    VersionConflict,
    ServerInternal,
};

pub const PageResult = struct {
    owner_version: u64,
    payload_len: usize,
};

pub const ArchiveResult = struct {
    archive_id_buf: [64]u8 = [_]u8{0} ** 64,
    archive_id_len: usize = 0,

    pub fn slice(self: *const ArchiveResult) []const u8 {
        return self.archive_id_buf[0..self.archive_id_len];
    }
};

/// 32-bit Wine `ws2_32.dll` binary TCP client enforcing all 5 Spec §3.4 disciplines:
/// 1. `CRITICAL_SECTION` serializes complete `connect/HELLO + send + recv`.
/// 2. Non-blocking `connect` (`FIONBIO=1`) + `select(connect_timeout_ms)` + `SO_ERROR`.
/// 3. Restore blocking (`FIONBIO=0`) + `SO_SNDTIMEO`/`SO_RCVTIMEO = io_timeout_ms`.
/// 4. Immediate `closesocket` -> `INVALID_SOCKET` on any short read, timeout, or frame error.
/// 5. Strict Fail-Closed error propagation.
pub const WireClient = struct {
    cs_buf: [6]u32 = [_]u32{0} ** 6,
    cs_ready: bool = false,
    wsa_started: bool = false,
    sock_open: bool = false,
    sock: SOCKET = 0,
    next_req_id: u32 = 0,
    cfg: cfg_mod.Config = std.mem.zeroes(cfg_mod.Config),

    tx_buf: [proto.MAX_FRAME_LEN + 4]u8 = [_]u8{0} ** (proto.MAX_FRAME_LEN + 4),
    rx_buf: [proto.MAX_FRAME_LEN + 4]u8 = [_]u8{0} ** (proto.MAX_FRAME_LEN + 4),

    pub fn init(self: *WireClient, cfg: cfg_mod.Config) bool {
        self.cfg = cfg;
        if (builtin.os.tag != .windows) return false;

        // Only initialize CRITICAL_SECTION under DllMain loader lock.
        // WSAStartup is deferred lazily to first RPC (protected by `cs_buf`)
        // to avoid Windows loader-lock deadlocks.
        if (!self.cs_ready) {
            InitializeCriticalSection(@ptrCast(&self.cs_buf));
            self.cs_ready = true;
        }
        return true;
    }

    fn ensureWsaStartedLocked(self: *WireClient) ClientError!void {
        if (self.wsa_started) return;
        var wsa_data: [400]u8 align(4) = undefined;
        if (WSAStartup(0x0202, @ptrCast(&wsa_data)) != 0) {
            return ClientError.NotInitialized;
        }
        self.wsa_started = true;
    }

    pub fn deinit(self: *WireClient) void {
        if (builtin.os.tag != .windows) return;
        if (self.cs_ready) EnterCriticalSection(@ptrCast(&self.cs_buf));
        self.dropSocketLocked();
        if (self.wsa_started) {
            _ = WSACleanup();
            self.wsa_started = false;
        }
        if (self.cs_ready) LeaveCriticalSection(@ptrCast(&self.cs_buf));
    }

    fn dropSocketLocked(self: *WireClient) void {
        if (self.sock_open) {
            _ = closesocket(self.sock);
            self.sock = 0;
            self.sock_open = false;
        }
    }

    fn allocReqIdLocked(self: *WireClient) u32 {
        self.next_req_id +%= 1;
        if (self.next_req_id == 0) self.next_req_id = 1;
        return self.next_req_id;
    }

    fn resolveIpv4(host_z: [*:0]const u8) ClientError!u32 {
        const direct = inet_addr(host_z);
        if (direct != INADDR_NONE) return direct;

        const he = gethostbyname(host_z) orelse return ClientError.DnsFailed;
        const addr_list = he.h_addr_list orelse return ClientError.DnsFailed;
        const first = addr_list[0] orelse return ClientError.DnsFailed;
        return std.mem.readInt(u32, first[0..4], .little);
    }

    fn sendAllLocked(self: *WireClient, data: []const u8) ClientError!void {
        var sent_total: usize = 0;
        while (sent_total < data.len) {
            const chunk_len: i32 = @intCast(data.len - sent_total);
            const n = send(self.sock, data[sent_total..].ptr, chunk_len, 0);
            if (n <= 0) {
                self.dropSocketLocked();
                return ClientError.SendFailed;
            }
            sent_total += @intCast(n);
        }
    }

    fn recvExactLocked(self: *WireClient, dst: []u8) ClientError!void {
        var got_total: usize = 0;
        while (got_total < dst.len) {
            const want: i32 = @intCast(dst.len - got_total);
            const n = recv(self.sock, dst[got_total..].ptr, want, 0);
            if (n <= 0) {
                self.dropSocketLocked();
                return if (n == 0) ClientError.ShortRead else ClientError.RecvFailed;
            }
            got_total += @intCast(n);
        }
    }

    fn roundTripLocked(self: *WireClient, op: proto.Op, req_id: u32, req_frame: []const u8) ClientError![]const u8 {
        try self.sendAllLocked(req_frame);

        var hdr_raw: [proto.FRAME_HEADER_SIZE]u8 = undefined;
        try self.recvExactLocked(&hdr_raw);

        const hdr = proto.decodeFrameHeader(&hdr_raw) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };
        proto.validateResponseHeader(hdr, op, req_id) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };

        const payload_len = hdr.payloadLen();
        if (payload_len > self.rx_buf.len) {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        }
        try self.recvExactLocked(self.rx_buf[0..payload_len]);
        return self.rx_buf[0..payload_len];
    }

    fn ensureConnectedLocked(self: *WireClient) ClientError!void {
        try self.ensureWsaStartedLocked();
        if (self.sock_open) return;
        if (self.cfg.auth_token_len == 0) return ClientError.AuthTokenEmpty;

        const ipv4 = try resolveIpv4(self.cfg.hostZ());

        const s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
        if (s == INVALID_SOCKET) return ClientError.SocketCreateFailed;

        // 1. Set non-blocking mode for bounded connect()
        var non_blocking: u32 = 1;
        if (ioctlsocket(s, FIONBIO, &non_blocking) == SOCKET_ERROR) {
            _ = closesocket(s);
            return ClientError.SocketOptionFailed;
        }

        var addr = SockAddrIn{
            .sin_family = @intCast(AF_INET),
            .sin_port = htons(self.cfg.port),
            .sin_addr = ipv4,
        };

        const rc = connect(s, &addr, @sizeOf(SockAddrIn));
        if (rc == SOCKET_ERROR) {
            const wsa_err = WSAGetLastError();
            if (wsa_err != WSAEWOULDBLOCK and wsa_err != WSAEINPROGRESS) {
                _ = closesocket(s);
                return ClientError.ConnectFailed;
            }

            var write_fds = FdSet{ .fd_count = 1 };
            write_fds.fd_array[0] = s;
            var except_fds = FdSet{ .fd_count = 1 };
            except_fds.fd_array[0] = s;

            const timeout_ms = self.cfg.connect_timeout_ms;
            const tv = TimeVal{
                .tv_sec = @intCast(timeout_ms / 1000),
                .tv_usec = @intCast((timeout_ms % 1000) * 1000),
            };

            const sel = select(0, null, &write_fds, &except_fds, &tv);
            if (sel <= 0 or except_fds.fd_count != 0 or write_fds.fd_count == 0) {
                _ = closesocket(s);
                return if (sel == 0) ClientError.ConnectTimeout else ClientError.ConnectFailed;
            }

            var so_err: i32 = 0;
            var so_len: i32 = @sizeOf(i32);
            if (getsockopt(s, SOL_SOCKET, SO_ERROR, std.mem.asBytes(&so_err).ptr, &so_len) == SOCKET_ERROR or so_err != 0) {
                _ = closesocket(s);
                return ClientError.ConnectFailed;
            }
        }

        // 2. Restore blocking mode and apply SO_SNDTIMEO / SO_RCVTIMEO / TCP_NODELAY
        non_blocking = 0;
        if (ioctlsocket(s, FIONBIO, &non_blocking) == SOCKET_ERROR) {
            _ = closesocket(s);
            return ClientError.SocketOptionFailed;
        }

        const io_ms: u32 = self.cfg.io_timeout_ms;
        if (setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, std.mem.asBytes(&io_ms).ptr, @sizeOf(u32)) == SOCKET_ERROR or
            setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, std.mem.asBytes(&io_ms).ptr, @sizeOf(u32)) == SOCKET_ERROR)
        {
            _ = closesocket(s);
            return ClientError.SocketOptionFailed;
        }

        const nodelay: i32 = 1;
        _ = setsockopt(s, IPPROTO_TCP, TCP_NODELAY, std.mem.asBytes(&nodelay).ptr, @sizeOf(i32));

        self.sock = s;
        self.sock_open = true;

        // 3. Perform mandatory HELLO authentication
        const hello_req_id = self.allocReqIdLocked();
        const hello_frame = proto.encodeHelloReq(
            &self.tx_buf,
            hello_req_id,
            self.cfg.authToken(),
            self.cfg.gsId(),
        ) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };

        const hello_payload = self.roundTripLocked(.hello, hello_req_id, hello_frame) catch |err| {
            self.dropSocketLocked();
            return err;
        };

        const parsed = proto.decodeHelloResp(hello_payload) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };
        switch (parsed) {
            .ok => return,
            .err => |e| {
                self.dropSocketLocked();
                return mapServerError(e.status);
            },
        }
    }

    fn mapServerError(status: proto.Status) ClientError {
        return switch (status) {
            .ok => unreachable,
            .err_unauthorized => ClientError.Unauthorized,
            .err_bad_request => ClientError.BadRequest,
            .err_version_conflict => ClientError.VersionConflict,
            .err_internal => ClientError.ServerInternal,
        };
    }

    // ========================================================================
    // Public Serialized RPCs
    // ========================================================================

    pub fn loadMeta(
        self: *WireClient,
        account: []const u8,
        char_name: []const u8,
        mode_scope: []const u8,
    ) ClientError!u64 {
        if (builtin.os.tag != .windows or !self.cs_ready) return ClientError.NotInitialized;
        EnterCriticalSection(@ptrCast(&self.cs_buf));
        defer LeaveCriticalSection(@ptrCast(&self.cs_buf));

        try self.ensureConnectedLocked();
        const req_id = self.allocReqIdLocked();
        const frame = proto.encodeLoadMetaReq(&self.tx_buf, req_id, account, char_name, mode_scope) catch {
            return ClientError.ProtocolError;
        };
        const payload = try self.roundTripLocked(.load_meta, req_id, frame);
        const resp = proto.decodeLoadMetaResp(payload) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };
        return switch (resp) {
            .ok => |v| v.owner_version,
            .err => |e| mapServerError(e.status),
        };
    }

    pub fn getPage(
        self: *WireClient,
        account: []const u8,
        char_name: []const u8,
        mode_scope: []const u8,
        page_no: u8,
        out_payload: []u8,
    ) ClientError!PageResult {
        if (builtin.os.tag != .windows or !self.cs_ready) return ClientError.NotInitialized;
        EnterCriticalSection(@ptrCast(&self.cs_buf));
        defer LeaveCriticalSection(@ptrCast(&self.cs_buf));

        try self.ensureConnectedLocked();
        const req_id = self.allocReqIdLocked();
        const frame = proto.encodeGetPageReq(&self.tx_buf, req_id, account, char_name, mode_scope, page_no) catch {
            return ClientError.ProtocolError;
        };
        const payload = try self.roundTripLocked(.get_page, req_id, frame);
        const resp = proto.decodeGetPageResp(payload) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };
        switch (resp) {
            .ok => |v| {
                if (v.data.len > out_payload.len) return ClientError.OutputBufferTooSmall;
                @memcpy(out_payload[0..v.data.len], v.data);
                return .{ .owner_version = v.owner_version, .payload_len = v.data.len };
            },
            .err => |e| return mapServerError(e.status),
        }
    }

    pub fn commitSwap(
        self: *WireClient,
        account: []const u8,
        char_name: []const u8,
        mode_scope: []const u8,
        expected_owner_ver: u64,
        write_page_no: u8,
        write_payload: []const u8,
        target_page_no: u8,
        out_target_payload: []u8,
    ) ClientError!PageResult {
        if (builtin.os.tag != .windows or !self.cs_ready) return ClientError.NotInitialized;
        EnterCriticalSection(@ptrCast(&self.cs_buf));
        defer LeaveCriticalSection(@ptrCast(&self.cs_buf));

        try self.ensureConnectedLocked();
        const req_id = self.allocReqIdLocked();
        const frame = proto.encodeCommitSwapReq(
            &self.tx_buf,
            req_id,
            account,
            char_name,
            mode_scope,
            expected_owner_ver,
            write_page_no,
            write_payload,
            target_page_no,
        ) catch {
            return ClientError.ProtocolError;
        };
        const payload = try self.roundTripLocked(.commit_swap, req_id, frame);
        const resp = proto.decodeCommitSwapResp(payload) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };
        switch (resp) {
            .ok => |v| {
                if (v.target_payload.len > out_target_payload.len) return ClientError.OutputBufferTooSmall;
                @memcpy(out_target_payload[0..v.target_payload.len], v.target_payload);
                return .{ .owner_version = v.new_owner_version, .payload_len = v.target_payload.len };
            },
            .err => |e| return mapServerError(e.status),
        }
    }

    pub fn archiveHc(
        self: *WireClient,
        account: []const u8,
        char_name: []const u8,
        mode_scope: []const u8,
    ) ClientError!ArchiveResult {
        if (builtin.os.tag != .windows or !self.cs_ready) return ClientError.NotInitialized;
        EnterCriticalSection(@ptrCast(&self.cs_buf));
        defer LeaveCriticalSection(@ptrCast(&self.cs_buf));

        try self.ensureConnectedLocked();
        const req_id = self.allocReqIdLocked();
        const frame = proto.encodeArchiveHcReq(&self.tx_buf, req_id, account, char_name, mode_scope) catch {
            return ClientError.ProtocolError;
        };
        const payload = try self.roundTripLocked(.archive_hc, req_id, frame);
        const resp = proto.decodeArchiveHcResp(payload) catch {
            self.dropSocketLocked();
            return ClientError.ProtocolError;
        };
        switch (resp) {
            .ok => |v| {
                var res = ArchiveResult{};
                const n = @min(v.archive_id.len, res.archive_id_buf.len);
                @memcpy(res.archive_id_buf[0..n], v.archive_id[0..n]);
                res.archive_id_len = n;
                return res;
            },
            .err => |e| return mapServerError(e.status),
        }
    }
};
