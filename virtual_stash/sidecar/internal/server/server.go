package server

import (
	"context"
	"crypto/subtle"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"sync"
	"time"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/proto"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/store"
)

const (
	HelloTimeout       = 5 * time.Second
	RequestReadTimeout = 5 * time.Second
	WriteTimeout       = 5 * time.Second
	DBQueryTimeout     = 5 * time.Second
	HealthTimeout      = 2 * time.Second
	TCPKeepAlivePeriod = 30 * time.Second
)

// StashStore defines the persistence operations required by the sidecar server.
type StashStore interface {
	Ping(ctx context.Context) error
	LoadMeta(ctx context.Context, key proto.OwnerKey) (uint64, error)
	GetPage(ctx context.Context, key proto.OwnerKey, pageNo uint8) (uint64, []byte, error)
	CommitSwap(ctx context.Context, params store.CommitSwapParams) (store.CommitSwapResult, error)
	ArchiveHC(ctx context.Context, key proto.OwnerKey, gsID string) (string, error)
}

// TCPServer serves the fixed-length binary TCP wire protocol for virtual_stash DLL clients.
type TCPServer struct {
	store     StashStore
	authToken string
	logger    *slog.Logger

	mu       sync.Mutex
	listener net.Listener
	conns    map[net.Conn]struct{}
	closed   bool
	wg       sync.WaitGroup
}

// NewTCPServer creates a new binary protocol TCP server.
func NewTCPServer(st StashStore, authToken string, logger *slog.Logger) *TCPServer {
	if logger == nil {
		logger = slog.Default()
	}
	return &TCPServer{
		store:     st,
		authToken: authToken,
		logger:    logger,
		conns:     make(map[net.Conn]struct{}),
	}
}

// Serve accepts incoming connections on ln until Close/Shutdown is called.
func (s *TCPServer) Serve(ln net.Listener) error {
	s.mu.Lock()
	s.listener = ln
	s.mu.Unlock()

	for {
		conn, err := ln.Accept()
		if err != nil {
			s.mu.Lock()
			closed := s.closed
			s.mu.Unlock()
			if closed || errors.Is(err, net.ErrClosed) {
				return nil
			}
			return fmt.Errorf("accept tcp conn: %w", err)
		}

		if tc, ok := conn.(*net.TCPConn); ok {
			_ = tc.SetKeepAlive(true)
			_ = tc.SetKeepAlivePeriod(TCPKeepAlivePeriod)
			_ = tc.SetNoDelay(true)
		}

		s.trackConn(conn, true)
		s.wg.Add(1)
		go func(c net.Conn) {
			defer s.wg.Done()
			defer s.trackConn(c, false)
			defer func() { _ = c.Close() }()
			s.handleConn(c)
		}(conn)
	}
}

// Shutdown stops accepting new connections and waits for active handlers until ctx expires.
func (s *TCPServer) Shutdown(ctx context.Context) error {
	s.mu.Lock()
	s.closed = true
	ln := s.listener
	activeConns := make([]net.Conn, 0, len(s.conns))
	for c := range s.conns {
		activeConns = append(activeConns, c)
	}
	s.mu.Unlock()

	var closeErr error
	if ln != nil {
		closeErr = ln.Close()
	}
	for _, c := range activeConns {
		_ = c.SetReadDeadline(time.Now())
	}

	done := make(chan struct{})
	go func() {
		s.wg.Wait()
		close(done)
	}()

	select {
	case <-done:
		return closeErr
	case <-ctx.Done():
		for _, c := range activeConns {
			_ = c.Close()
		}
		return ctx.Err()
	}
}

func (s *TCPServer) trackConn(c net.Conn, add bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if add {
		s.conns[c] = struct{}{}
	} else {
		delete(s.conns, c)
	}
}

type connSession struct {
	authenticated bool
	gsID          string
	remoteAddr    string
}

func (s *TCPServer) handleConn(conn net.Conn) {
	sess := connSession{remoteAddr: conn.RemoteAddr().String()}

	for {
		if !sess.authenticated {
			_ = conn.SetReadDeadline(time.Now().Add(HelloTimeout))
		} else {
			_ = conn.SetReadDeadline(time.Time{})
		}

		frameLen, err := proto.ReadFrameLen(conn)
		if err != nil {
			if !errors.Is(err, io.EOF) && !errors.Is(err, net.ErrClosed) {
				s.logger.Debug("closing connection on frame header read error",
					"remote", sess.remoteAddr, "gs_id", sess.gsID, "err", err)
			}
			return
		}

		_ = conn.SetReadDeadline(time.Now().Add(RequestReadTimeout))
		req, err := proto.ReadFrameBody(conn, frameLen)
		if err != nil {
			s.logger.Debug("closing connection on frame body read error",
				"remote", sess.remoteAddr, "gs_id", sess.gsID, "err", err)
			return
		}

		respPayload, closeAfter := s.dispatch(&sess, req)

		_ = conn.SetWriteDeadline(time.Now().Add(WriteTimeout))
		respFrame := proto.Frame{
			Version: proto.ProtoVersion,
			Op:      req.Op,
			ReqID:   req.ReqID,
			Payload: respPayload,
		}
		if err := proto.WriteFrame(conn, respFrame); err != nil {
			s.logger.Debug("closing connection on frame write error",
				"remote", sess.remoteAddr, "gs_id", sess.gsID, "err", err)
			return
		}
		if closeAfter {
			return
		}
	}
}

func (s *TCPServer) dispatch(sess *connSession, req proto.Frame) ([]byte, bool) {
	if req.Version != proto.ProtoVersion {
		return proto.EncodeErrorPayload(proto.StatusBadRequest, "unsupported proto_ver"), true
	}

	if req.Op == proto.OpHello {
		return s.handleHello(sess, req.Payload)
	}

	if !sess.authenticated {
		return proto.EncodeErrorPayload(proto.StatusUnauthorized, "HELLO authentication required"), true
	}

	ctx, cancel := context.WithTimeout(context.Background(), DBQueryTimeout)
	defer cancel()

	switch req.Op {
	case proto.OpLoadMeta:
		return s.handleLoadMeta(ctx, req.Payload), false
	case proto.OpGetPage:
		return s.handleGetPage(ctx, req.Payload), false
	case proto.OpCommitSwap:
		return s.handleCommitSwap(ctx, sess.gsID, req.Payload), false
	case proto.OpArchiveHC:
		return s.handleArchiveHC(ctx, sess.gsID, req.Payload), false
	default:
		return proto.EncodeErrorPayload(proto.StatusBadRequest, fmt.Sprintf("unknown op 0x%02x", req.Op)), false
	}
}

func (s *TCPServer) handleHello(sess *connSession, payload []byte) ([]byte, bool) {
	hello, err := proto.DecodeHelloReq(payload)
	if err != nil {
		return proto.EncodeErrorPayload(proto.StatusBadRequest, err.Error()), true
	}
	if subtle.ConstantTimeCompare([]byte(hello.AuthToken), []byte(s.authToken)) != 1 {
		s.logger.Warn("rejected HELLO with invalid auth_token",
			"remote", sess.remoteAddr, "gs_id", hello.GSID)
		return proto.EncodeErrorPayload(proto.StatusUnauthorized, "invalid auth_token"), true
	}
	sess.authenticated = true
	sess.gsID = hello.GSID
	s.logger.Info("client authenticated", "remote", sess.remoteAddr, "gs_id", sess.gsID)
	return proto.EncodeHelloOK(), false
}

func (s *TCPServer) handleLoadMeta(ctx context.Context, payload []byte) []byte {
	key, err := proto.DecodeLoadMetaReq(payload)
	if err != nil {
		return proto.EncodeErrorPayload(proto.StatusBadRequest, err.Error())
	}
	ownerVer, err := s.store.LoadMeta(ctx, key)
	if err != nil {
		s.logger.Error("LOAD_META failed", "account", key.Account, "char", key.CharName, "scope", key.ModeScope, "err", err)
		return proto.EncodeErrorPayload(proto.StatusInternal, "database error")
	}
	return proto.EncodeLoadMetaOK(ownerVer)
}

func (s *TCPServer) handleGetPage(ctx context.Context, payload []byte) []byte {
	req, err := proto.DecodeGetPageReq(payload)
	if err != nil {
		return proto.EncodeErrorPayload(proto.StatusBadRequest, err.Error())
	}
	ownerVer, data, err := s.store.GetPage(ctx, req.Key, req.PageNo)
	if err != nil {
		s.logger.Error("GET_PAGE failed",
			"account", req.Key.Account, "char", req.Key.CharName, "scope", req.Key.ModeScope, "page", req.PageNo, "err", err)
		return proto.EncodeErrorPayload(proto.StatusInternal, "database error")
	}
	return proto.EncodeGetPageOK(ownerVer, data)
}

func (s *TCPServer) handleCommitSwap(ctx context.Context, gsID string, payload []byte) []byte {
	req, err := proto.DecodeCommitSwapReq(payload)
	if err != nil {
		return proto.EncodeErrorPayload(proto.StatusBadRequest, err.Error())
	}

	res, err := s.store.CommitSwap(ctx, store.CommitSwapParams{
		Key:                  req.Key,
		ExpectedOwnerVersion: req.ExpectedOwnerVersion,
		WritePageNo:          req.WritePageNo,
		WritePayload:         req.WritePayload,
		WriteEnvelope:        req.WriteEnvelope,
		TargetPageNo:         req.TargetPageNo,
		GSID:                 gsID,
	})
	if errors.Is(err, store.ErrVersionConflict) {
		s.logger.Warn("COMMIT_SWAP version conflict",
			"gs_id", gsID, "account", req.Key.Account, "char", req.Key.CharName, "scope", req.Key.ModeScope,
			"expected_ver", req.ExpectedOwnerVersion)
		return proto.EncodeErrorPayload(proto.StatusVersionConflict, "owner version conflict")
	}
	if err != nil {
		s.logger.Error("COMMIT_SWAP failed",
			"gs_id", gsID, "account", req.Key.Account, "char", req.Key.CharName, "scope", req.Key.ModeScope,
			"write_page", req.WritePageNo, "target_page", req.TargetPageNo, "err", err)
		return proto.EncodeErrorPayload(proto.StatusInternal, "database error")
	}

	return proto.EncodeCommitSwapOK(res.NewOwnerVersion, res.TargetPayload)
}

func (s *TCPServer) handleArchiveHC(ctx context.Context, gsID string, payload []byte) []byte {
	key, err := proto.DecodeArchiveHCReq(payload)
	if err != nil {
		return proto.EncodeErrorPayload(proto.StatusBadRequest, err.Error())
	}

	archiveID, err := s.store.ArchiveHC(ctx, key, gsID)
	if err != nil {
		s.logger.Error("ARCHIVE_HC failed",
			"gs_id", gsID, "account", key.Account, "char", key.CharName, "scope", key.ModeScope, "err", err)
		return proto.EncodeErrorPayload(proto.StatusInternal, "database error")
	}
	if archiveID != "" {
		s.logger.Info("HC character archived",
			"gs_id", gsID, "account", key.Account, "char", key.CharName, "scope", key.ModeScope, "archive_id", archiveID)
	}
	return proto.EncodeArchiveHCOK(archiveID)
}

// NewHealthHandler returns an HTTP handler serving GET /healthz with PostgreSQL SELECT 1 probe.
func NewHealthHandler(st StashStore, logger *slog.Logger) http.Handler {
	if logger == nil {
		logger = slog.Default()
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			w.WriteHeader(http.StatusMethodNotAllowed)
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), HealthTimeout)
		defer cancel()

		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		if err := st.Ping(ctx); err != nil {
			logger.Warn("healthz probe failed", "err", err)
			w.WriteHeader(http.StatusServiceUnavailable)
			_, _ = w.Write([]byte("unhealthy\n"))
			return
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok\n"))
	})
	return mux
}
