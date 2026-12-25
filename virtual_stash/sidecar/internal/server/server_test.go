package server

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/envelope"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/proto"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/store"
)

type fakeStore struct {
	mu       sync.Mutex
	pingErr  error
	versions map[proto.OwnerKey]uint64
	pages    map[proto.OwnerKey]map[uint8][]byte
}

func newFakeStore() *fakeStore {
	return &fakeStore{
		versions: make(map[proto.OwnerKey]uint64),
		pages:    make(map[proto.OwnerKey]map[uint8][]byte),
	}
}

func (f *fakeStore) Ping(_ context.Context) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.pingErr
}

func (f *fakeStore) LoadMeta(_ context.Context, key proto.OwnerKey) (uint64, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.versions[key], nil
}

func (f *fakeStore) GetPage(_ context.Context, key proto.OwnerKey, pageNo uint8) (uint64, []byte, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	ver := f.versions[key]
	if ver == 0 {
		return 0, nil, nil
	}
	if pm, ok := f.pages[key]; ok {
		return ver, append([]byte(nil), pm[pageNo]...), nil
	}
	return ver, nil, nil
}

func (f *fakeStore) CommitSwap(_ context.Context, params store.CommitSwapParams) (store.CommitSwapResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()

	cur := f.versions[params.Key]
	if params.ExpectedOwnerVersion == 0 {
		if cur != 0 {
			return store.CommitSwapResult{}, store.ErrVersionConflict
		}
		cur = 1
	} else {
		if cur != params.ExpectedOwnerVersion {
			return store.CommitSwapResult{}, store.ErrVersionConflict
		}
		cur++
	}
	f.versions[params.Key] = cur

	if params.WritePageNo >= proto.MinExtPage {
		if f.pages[params.Key] == nil {
			f.pages[params.Key] = make(map[uint8][]byte)
		}
		f.pages[params.Key][params.WritePageNo] = append([]byte(nil), params.WritePayload...)
	}

	var target []byte
	if params.TargetPageNo >= proto.MinExtPage && f.pages[params.Key] != nil {
		target = append([]byte(nil), f.pages[params.Key][params.TargetPageNo]...)
	}
	return store.CommitSwapResult{NewOwnerVersion: cur, TargetPayload: target}, nil
}

func (f *fakeStore) ArchiveHC(_ context.Context, key proto.OwnerKey, _ string) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.versions[key] == 0 {
		return "", nil
	}
	delete(f.versions, key)
	delete(f.pages, key)
	return "11111111-2222-4333-8444-555555555555", nil
}

func appendStr(dst []byte, s string) []byte {
	dst = append(dst, byte(len(s)))
	return append(dst, s...)
}

func startTestTCPServer(t *testing.T, st StashStore, token string) (string, func()) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	srv := NewTCPServer(st, token, slog.New(slog.NewTextHandler(io.Discard, nil)))
	done := make(chan struct{})
	go func() {
		defer close(done)
		_ = srv.Serve(ln)
	}()
	cleanup := func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		_ = srv.Shutdown(ctx)
		<-done
	}
	return ln.Addr().String(), cleanup
}

func roundTrip(t *testing.T, conn net.Conn, op byte, reqID uint32, payload []byte) proto.Frame {
	t.Helper()
	if err := proto.WriteFrame(conn, proto.Frame{
		Version: proto.ProtoVersion,
		Op:      op,
		ReqID:   reqID,
		Payload: payload,
	}); err != nil {
		t.Fatalf("WriteFrame op=0x%02x: %v", op, err)
	}
	resp, err := proto.ReadFrame(conn)
	if err != nil {
		t.Fatalf("ReadFrame op=0x%02x: %v", op, err)
	}
	if resp.Version != proto.ProtoVersion || resp.Op != op || resp.ReqID != reqID {
		t.Fatalf("unexpected response header: %+v", resp)
	}
	return resp
}

func TestTCPServer_AuthAndFullProtocol(t *testing.T) {
	st := newFakeStore()
	addr, cleanup := startTestTCPServer(t, st, "top-secret-key")
	defer cleanup()

	t.Run("rejects op before HELLO and closes socket", func(t *testing.T) {
		conn, err := net.Dial("tcp", addr)
		if err != nil {
			t.Fatalf("dial: %v", err)
		}
		defer func() { _ = conn.Close() }()

		var p []byte
		p = appendStr(p, "acct")
		p = appendStr(p, "char")
		p = appendStr(p, "sc_nl_lod")

		resp := roundTrip(t, conn, proto.OpLoadMeta, 10, p)
		if resp.Payload[0] != proto.StatusUnauthorized {
			t.Fatalf("status = %d, want %d", resp.Payload[0], proto.StatusUnauthorized)
		}
		// Server must disconnect after rejecting unauthenticated request.
		_ = conn.SetReadDeadline(time.Now().Add(time.Second))
		var one [1]byte
		if _, err := conn.Read(one[:]); !errors.Is(err, io.EOF) {
			t.Fatalf("expected EOF after unauthorized close, got %v", err)
		}
	})

	t.Run("rejects bad HELLO token and closes socket", func(t *testing.T) {
		conn, err := net.Dial("tcp", addr)
		if err != nil {
			t.Fatalf("dial: %v", err)
		}
		defer func() { _ = conn.Close() }()

		var p []byte
		p = appendStr(p, "wrong-secret")
		p = appendStr(p, "gs1")

		resp := roundTrip(t, conn, proto.OpHello, 11, p)
		if resp.Payload[0] != proto.StatusUnauthorized {
			t.Fatalf("status = %d, want %d", resp.Payload[0], proto.StatusUnauthorized)
		}
		_ = conn.SetReadDeadline(time.Now().Add(time.Second))
		var one [1]byte
		if _, err := conn.Read(one[:]); !errors.Is(err, io.EOF) {
			t.Fatalf("expected EOF after bad HELLO, got %v", err)
		}
	})

	t.Run("authenticated workflow", func(t *testing.T) {
		conn, err := net.Dial("tcp", addr)
		if err != nil {
			t.Fatalf("dial: %v", err)
		}
		defer func() { _ = conn.Close() }()

		var hello []byte
		hello = appendStr(hello, "top-secret-key")
		hello = appendStr(hello, "gs1")
		resp := roundTrip(t, conn, proto.OpHello, 1, hello)
		if !bytes.Equal(resp.Payload, []byte{proto.StatusOK}) {
			t.Fatalf("HELLO resp = %x", resp.Payload)
		}

		// LOAD_META nonexistent -> 0
		var keyBuf []byte
		keyBuf = appendStr(keyBuf, "alice")
		keyBuf = appendStr(keyBuf, "sorc")
		keyBuf = appendStr(keyBuf, "hc_lad_lod")

		resp = roundTrip(t, conn, proto.OpLoadMeta, 2, keyBuf)
		if resp.Payload[0] != proto.StatusOK || binary.LittleEndian.Uint64(resp.Payload[1:9]) != 0 {
			t.Fatalf("LOAD_META resp = %x", resp.Payload)
		}

		// COMMIT_SWAP write page 2
		env2, err := envelope.Encode([][]byte{[]byte("JM\x10\x20\x30\x40")})
		if err != nil {
			t.Fatalf("Encode: %v", err)
		}
		var commit []byte
		commit = append(commit, keyBuf...)
		commit = binary.LittleEndian.AppendUint64(commit, 0)
		commit = append(commit, 2)
		commit = binary.LittleEndian.AppendUint32(commit, uint32(len(env2)))
		commit = append(commit, env2...)
		commit = append(commit, 2)

		resp = roundTrip(t, conn, proto.OpCommitSwap, 3, commit)
		if resp.Payload[0] != proto.StatusOK {
			t.Fatalf("COMMIT_SWAP status = %d", resp.Payload[0])
		}
		if gotVer := binary.LittleEndian.Uint64(resp.Payload[1:9]); gotVer != 1 {
			t.Fatalf("new_owner_version = %d, want 1", gotVer)
		}
		gotLen := binary.LittleEndian.Uint32(resp.Payload[9:13])
		if int(gotLen) != len(env2) || !bytes.Equal(resp.Payload[13:], env2) {
			t.Fatalf("target payload mismatch")
		}

		// Stale expected_owner_ver=0 -> ERR_VERSION_CONFLICT
		resp = roundTrip(t, conn, proto.OpCommitSwap, 4, commit)
		if resp.Payload[0] != proto.StatusVersionConflict {
			t.Fatalf("stale COMMIT_SWAP status = %d, want %d", resp.Payload[0], proto.StatusVersionConflict)
		}

		// GET_PAGE 2
		getReq := append(append([]byte(nil), keyBuf...), 2)
		resp = roundTrip(t, conn, proto.OpGetPage, 5, getReq)
		if resp.Payload[0] != proto.StatusOK || binary.LittleEndian.Uint64(resp.Payload[1:9]) != 1 || !bytes.Equal(resp.Payload[13:], env2) {
			t.Fatalf("GET_PAGE mismatch")
		}

		// ARCHIVE_HC active -> UUID
		resp = roundTrip(t, conn, proto.OpArchiveHC, 6, keyBuf)
		if resp.Payload[0] != proto.StatusOK || resp.Payload[1] != 36 {
			t.Fatalf("ARCHIVE_HC active resp = %x", resp.Payload)
		}

		// ARCHIVE_HC again -> uuid_len = 0
		resp = roundTrip(t, conn, proto.OpArchiveHC, 7, keyBuf)
		if !bytes.Equal(resp.Payload, []byte{proto.StatusOK, 0}) {
			t.Fatalf("ARCHIVE_HC empty resp = %x", resp.Payload)
		}
	})
}

func TestHealthHandler(t *testing.T) {
	st := newFakeStore()
	h := NewHealthHandler(st, slog.New(slog.NewTextHandler(io.Discard, nil)))

	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/healthz", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("healthy status = %d, want 200", rec.Code)
	}

	st.pingErr = errors.New("pg down")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/healthz", nil))
	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("unhealthy status = %d, want 503", rec.Code)
	}
}
