package store_test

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
	"os"
	"regexp"
	"sync"
	"testing"
	"time"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/envelope"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/proto"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/server"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/store"
)

const testEnvDBURL = "VS_TEST_DATABASE_URL"

var uuidV4Regex = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`)

func openTestStore(t *testing.T, historyKeep int) *store.Store {
	t.Helper()
	dbURL := os.Getenv(testEnvDBURL)
	if dbURL == "" {
		t.Skipf("skipping PostgreSQL integration test: %s not set", testEnvDBURL)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	st, err := store.New(ctx, dbURL, 8, historyKeep)
	if err != nil {
		t.Fatalf("store.New: %v", err)
	}
	t.Cleanup(st.Close)

	// Verify migration is idempotent.
	if err := st.Migrate(ctx); err != nil {
		t.Fatalf("Migrate #1: %v", err)
	}
	if err := st.Migrate(ctx); err != nil {
		t.Fatalf("Migrate #2: %v", err)
	}

	// Clean tables for deterministic test isolation.
	if _, err := st.Pool().Exec(ctx, `
		TRUNCATE TABLE
			virtual_stash.page_history,
			virtual_stash.hc_archive,
			virtual_stash.pages,
			virtual_stash.owners
		RESTART IDENTITY CASCADE
	`); err != nil {
		t.Fatalf("truncate tables: %v", err)
	}

	return st
}

func mustEnvelope(t *testing.T, items ...[]byte) ([]byte, envelope.Metadata) {
	t.Helper()
	raw, err := envelope.Encode(items)
	if err != nil {
		t.Fatalf("envelope.Encode: %v", err)
	}
	meta, err := envelope.Validate(raw)
	if err != nil {
		t.Fatalf("envelope.Validate: %v", err)
	}
	return raw, meta
}

func makeTestItem(seed byte, n int) []byte {
	b := make([]byte, 4+n)
	b[0] = 'J'
	b[1] = 'M'
	b[2] = seed
	b[3] = byte(n)
	for i := 4; i < len(b); i++ {
		b[i] = seed + byte(i)
	}
	return b
}

func TestStore_LoadMetaAndGetPageMissing(t *testing.T) {
	st := openTestStore(t, 10)
	ctx := context.Background()

	key := proto.OwnerKey{Account: "acct_missing", CharName: "hero1", ModeScope: "sc_nl_lod"}

	ver, err := st.LoadMeta(ctx, key)
	if err != nil {
		t.Fatalf("LoadMeta: %v", err)
	}
	if ver != 0 {
		t.Fatalf("LoadMeta missing = %d, want 0", ver)
	}

	// Ensure LoadMeta did NOT insert an empty owner row.
	var rowCount int
	if err := st.Pool().QueryRow(ctx, `SELECT count(*) FROM virtual_stash.owners`).Scan(&rowCount); err != nil {
		t.Fatalf("count owners: %v", err)
	}
	if rowCount != 0 {
		t.Fatalf("owners count after LoadMeta = %d, want 0", rowCount)
	}

	ver, data, err := st.GetPage(ctx, key, 2)
	if err != nil {
		t.Fatalf("GetPage missing owner: %v", err)
	}
	if ver != 0 || len(data) != 0 {
		t.Fatalf("GetPage missing owner = (%d, %d bytes), want (0, 0)", ver, len(data))
	}
}

func TestStore_ConcurrentCommitSwapVersionConflict(t *testing.T) {
	st := openTestStore(t, 10)
	ctx := context.Background()
	key := proto.OwnerKey{Account: "race_acct", CharName: "barb", ModeScope: "sc_lad_lod"}

	rawA, metaA := mustEnvelope(t, makeTestItem(0xA1, 10))
	rawB, metaB := mustEnvelope(t, makeTestItem(0xB2, 12))

	// Phase 1: two concurrent initial inserts (expected_owner_ver = 0).
	runRace := func(expectedVer uint64) (int, int) {
		start := make(chan struct{})
		var wg sync.WaitGroup
		results := make(chan error, 2)

		for i, payload := range [][]byte{rawA, rawB} {
			meta := metaA
			gs := "gs1"
			if i == 1 {
				meta = metaB
				gs = "gs2"
			}
			wg.Add(1)
			go func(p []byte, m envelope.Metadata, gsID string) {
				defer wg.Done()
				<-start
				_, err := st.CommitSwap(ctx, store.CommitSwapParams{
					Key:                  key,
					ExpectedOwnerVersion: expectedVer,
					WritePageNo:          2,
					WritePayload:         p,
					WriteEnvelope:        m,
					TargetPageNo:         0,
					GSID:                 gsID,
				})
				results <- err
			}(payload, meta, gs)
		}

		close(start)
		wg.Wait()
		close(results)

		var okCount, conflictCount int
		for err := range results {
			switch {
			case err == nil:
				okCount++
			case errors.Is(err, store.ErrVersionConflict):
				conflictCount++
			default:
				t.Fatalf("unexpected error in concurrent CommitSwap: %v", err)
			}
		}
		return okCount, conflictCount
	}

	ok0, conf0 := runRace(0)
	if ok0 != 1 || conf0 != 1 {
		t.Fatalf("initial race (ver=0): ok=%d conflict=%d, want 1 and 1", ok0, conf0)
	}

	// Phase 2: two concurrent updates on existing owner_version = 1.
	ok1, conf1 := runRace(1)
	if ok1 != 1 || conf1 != 1 {
		t.Fatalf("update race (ver=1): ok=%d conflict=%d, want 1 and 1", ok1, conf1)
	}

	ver, err := st.LoadMeta(ctx, key)
	if err != nil {
		t.Fatalf("LoadMeta: %v", err)
	}
	if ver != 2 {
		t.Fatalf("final owner_version = %d, want 2", ver)
	}
}

func TestStore_CommitSwapAtomicSwapAndHistoryPruning(t *testing.T) {
	const keepN = 10
	st := openTestStore(t, keepN)
	ctx := context.Background()
	key := proto.OwnerKey{Account: "hist_acct", CharName: "sorc", ModeScope: "sc_nl_lod"}

	// Seed page 3 first so we can test 1-RTT atomic write page 2 + read page 3.
	page3Raw, page3Meta := mustEnvelope(t, makeTestItem(0x77, 16))
	res, err := st.CommitSwap(ctx, store.CommitSwapParams{
		Key:                  key,
		ExpectedOwnerVersion: 0,
		WritePageNo:          3,
		WritePayload:         page3Raw,
		WriteEnvelope:        page3Meta,
		TargetPageNo:         0,
		GSID:                 "gs1",
	})
	if err != nil || res.NewOwnerVersion != 1 {
		t.Fatalf("seed page 3: res=%+v err=%v", res, err)
	}

	// Perform 15 distinct writes on page 2 while reading page 3 in the same transaction.
	// Also verify at least one CRC32 with high bit set (>= 0x80000000) works cleanly in PG INTEGER.
	ownerVer := res.NewOwnerVersion
	var sawHighBitCRC bool
	var writtenCRCs []int32

	for i := 0; i < 15; i++ {
		raw, meta := mustEnvelope(t, makeTestItem(byte(i+1), 4+i))
		if meta.CRC32&0x80000000 != 0 {
			sawHighBitCRC = true
		}
		writtenCRCs = append(writtenCRCs, int32(meta.CRC32))

		res, err = st.CommitSwap(ctx, store.CommitSwapParams{
			Key:                  key,
			ExpectedOwnerVersion: ownerVer,
			WritePageNo:          2,
			WritePayload:         raw,
			WriteEnvelope:        meta,
			TargetPageNo:         3,
			GSID:                 "gs2",
		})
		if err != nil {
			t.Fatalf("write #%d: %v", i, err)
		}
		ownerVer = res.NewOwnerVersion
		if !bytes.Equal(res.TargetPayload, page3Raw) {
			t.Fatalf("write #%d: 1-RTT target page 3 payload mismatch", i)
		}
	}
	if !sawHighBitCRC {
		t.Fatalf("expected at least one high-bit CRC32 across 15 payloads")
	}

	// Rewriting the exact same payload on page 2 should NOT add a duplicate history row.
	sameRaw, sameMeta := mustEnvelope(t, makeTestItem(15, 4+14))
	res, err = st.CommitSwap(ctx, store.CommitSwapParams{
		Key:                  key,
		ExpectedOwnerVersion: ownerVer,
		WritePageNo:          2,
		WritePayload:         sameRaw,
		WriteEnvelope:        sameMeta,
		TargetPageNo:         2,
		GSID:                 "gs2",
	})
	if err != nil {
		t.Fatalf("same-CRC rewrite: %v", err)
	}
	if !bytes.Equal(res.TargetPayload, sameRaw) {
		t.Fatalf("same-page target read mismatch")
	}

	// 15 distinct writes produce 14 pre-change snapshots, pruned to keepN (10) latest.
	// The kept CRCs in DESC order must be writtenCRCs[13], writtenCRCs[12], ..., writtenCRCs[4].
	rows, err := st.Pool().Query(ctx, `
		SELECT payload_crc32, page_version, captured_by_gs
		FROM virtual_stash.page_history
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3 AND page_no = 2
		ORDER BY history_id DESC
	`, key.Account, key.CharName, key.ModeScope)
	if err != nil {
		t.Fatalf("query page_history: %v", err)
	}
	defer rows.Close()

	var histCRCs []int32
	var histPageVers []int64
	for rows.Next() {
		var crc int32
		var pver int64
		var gs string
		if err := rows.Scan(&crc, &pver, &gs); err != nil {
			t.Fatalf("scan history: %v", err)
		}
		if gs != "gs2" {
			t.Fatalf("captured_by_gs = %q, want gs2", gs)
		}
		histCRCs = append(histCRCs, crc)
		histPageVers = append(histPageVers, pver)
	}
	if len(histCRCs) != keepN {
		t.Fatalf("history row count = %d, want %d", len(histCRCs), keepN)
	}
	for idx := 0; idx < keepN; idx++ {
		wantCRC := writtenCRCs[13-idx]
		wantPageVer := int64(14 - idx)
		if histCRCs[idx] != wantCRC || histPageVers[idx] != wantPageVer {
			t.Fatalf("history[%d] = (crc=%d, page_ver=%d), want (crc=%d, page_ver=%d)",
				idx, histCRCs[idx], histPageVers[idx], wantCRC, wantPageVer)
		}
	}
}

func TestStore_ArchiveHCAndScopeIsolation(t *testing.T) {
	st := openTestStore(t, 10)
	ctx := context.Background()

	hcKey := proto.OwnerKey{Account: "hc_user", CharName: "zon", ModeScope: "hc_lad_lod"}
	scKey := proto.OwnerKey{Account: "hc_user", CharName: "zon", ModeScope: "sc_lad_lod"}

	// Archiving nonexistent HC character returns empty UUID.
	archID, err := st.ArchiveHC(ctx, hcKey, "gs1")
	if err != nil {
		t.Fatalf("ArchiveHC empty: %v", err)
	}
	if archID != "" {
		t.Fatalf("ArchiveHC empty = %q, want empty", archID)
	}

	// Populate HC pages 2 & 5 and SC page 2.
	hcP2, hcP2Meta := mustEnvelope(t, makeTestItem(0x21, 8))
	hcP5, hcP5Meta := mustEnvelope(t, makeTestItem(0x25, 12), makeTestItem(0x26, 6))
	scP2, scP2Meta := mustEnvelope(t, makeTestItem(0x99, 5))

	r1, err := st.CommitSwap(ctx, store.CommitSwapParams{
		Key: hcKey, ExpectedOwnerVersion: 0, WritePageNo: 2, WritePayload: hcP2, WriteEnvelope: hcP2Meta, GSID: "gs1",
	})
	if err != nil {
		t.Fatalf("seed hc page 2: %v", err)
	}
	r2, err := st.CommitSwap(ctx, store.CommitSwapParams{
		Key: hcKey, ExpectedOwnerVersion: r1.NewOwnerVersion, WritePageNo: 5, WritePayload: hcP5, WriteEnvelope: hcP5Meta, GSID: "gs1",
	})
	if err != nil {
		t.Fatalf("seed hc page 5: %v", err)
	}
	if _, err := st.CommitSwap(ctx, store.CommitSwapParams{
		Key: scKey, ExpectedOwnerVersion: 0, WritePageNo: 2, WritePayload: scP2, WriteEnvelope: scP2Meta, GSID: "gs1",
	}); err != nil {
		t.Fatalf("seed sc page 2: %v", err)
	}

	// Trigger HC death archive.
	archID, err = st.ArchiveHC(ctx, hcKey, "gs2")
	if err != nil {
		t.Fatalf("ArchiveHC active: %v", err)
	}
	if !uuidV4Regex.MatchString(archID) {
		t.Fatalf("archive_id = %q is not valid UUID v4", archID)
	}

	// Active owners/pages for hcKey must be cleared.
	ver, err := st.LoadMeta(ctx, hcKey)
	if err != nil || ver != 0 {
		t.Fatalf("after archive LoadMeta = (%d, %v), want (0, nil)", ver, err)
	}
	ver, data, err := st.GetPage(ctx, hcKey, 2)
	if err != nil || ver != 0 || len(data) != 0 {
		t.Fatalf("after archive GetPage = (%d, %dB, %v), want (0, 0B, nil)", ver, len(data), err)
	}

	// Stale GS node trying to write with pre-death owner_version MUST fail with ErrVersionConflict.
	_, err = st.CommitSwap(ctx, store.CommitSwapParams{
		Key: hcKey, ExpectedOwnerVersion: r2.NewOwnerVersion, WritePageNo: 2, WritePayload: hcP2, WriteEnvelope: hcP2Meta, GSID: "gs1",
	})
	if !errors.Is(err, store.ErrVersionConflict) {
		t.Fatalf("stale write after ARCHIVE_HC: got %v, want %v", err, store.ErrVersionConflict)
	}

	// Verify hc_archive contains both archived pages intact.
	var archivedCount int
	if err := st.Pool().QueryRow(ctx, `
		SELECT count(*) FROM virtual_stash.hc_archive
		WHERE archive_id = $1::uuid AND account = $2 AND char_name = $3 AND mode_scope = $4 AND archived_by_gs = 'gs2'
	`, archID, hcKey.Account, hcKey.CharName, hcKey.ModeScope).Scan(&archivedCount); err != nil {
		t.Fatalf("query hc_archive: %v", err)
	}
	if archivedCount != 2 {
		t.Fatalf("archived page count = %d, want 2", archivedCount)
	}

	// Softcore scope for same account/char_name must remain completely untouched.
	scVer, scData, err := st.GetPage(ctx, scKey, 2)
	if err != nil || scVer != 1 || !bytes.Equal(scData, scP2) {
		t.Fatalf("SC scope affected by HC archive: ver=%d len=%d err=%v", scVer, len(scData), err)
	}
}

func TestEndToEnd_TCPAndHealthWithPostgres(t *testing.T) {
	st := openTestStore(t, 10)
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))

	// Verify /healthz against real PostgreSQL.
	rec := httptest.NewRecorder()
	server.NewHealthHandler(st, logger).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/healthz", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("/healthz status = %d, want 200", rec.Code)
	}

	// Start real TCP server backed by PostgreSQL store.
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	tcpSrv := server.NewTCPServer(st, "e2e-secret", logger)
	done := make(chan struct{})
	go func() {
		defer close(done)
		_ = tcpSrv.Serve(ln)
	}()
	defer func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		_ = tcpSrv.Shutdown(ctx)
		<-done
	}()

	conn, err := net.Dial("tcp", ln.Addr().String())
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer func() { _ = conn.Close() }()

	appendShort := func(dst []byte, s string) []byte {
		dst = append(dst, byte(len(s)))
		return append(dst, s...)
	}
	call := func(op byte, reqID uint32, payload []byte) proto.Frame {
		if err := proto.WriteFrame(conn, proto.Frame{Version: proto.ProtoVersion, Op: op, ReqID: reqID, Payload: payload}); err != nil {
			t.Fatalf("WriteFrame: %v", err)
		}
		resp, err := proto.ReadFrame(conn)
		if err != nil {
			t.Fatalf("ReadFrame: %v", err)
		}
		return resp
	}

	// HELLO
	var hello []byte
	hello = appendShort(hello, "e2e-secret")
	hello = appendShort(hello, "gs1")
	if r := call(proto.OpHello, 100, hello); r.Payload[0] != proto.StatusOK {
		t.Fatalf("HELLO failed: %x", r.Payload)
	}

	// COMMIT_SWAP write page 2
	env2, _ := mustEnvelope(t, makeTestItem(0x55, 20))
	var key []byte
	key = appendShort(key, "e2e_acct")
	key = appendShort(key, "necro")
	key = appendShort(key, "hc_nl_lod")

	var commit []byte
	commit = append(commit, key...)
	commit = binary.LittleEndian.AppendUint64(commit, 0)
	commit = append(commit, 2)
	commit = binary.LittleEndian.AppendUint32(commit, uint32(len(env2)))
	commit = append(commit, env2...)
	commit = append(commit, 0)

	r := call(proto.OpCommitSwap, 101, commit)
	if r.Payload[0] != proto.StatusOK || binary.LittleEndian.Uint64(r.Payload[1:9]) != 1 {
		t.Fatalf("COMMIT_SWAP failed: %x", r.Payload)
	}

	// GET_PAGE 2
	r = call(proto.OpGetPage, 102, append(append([]byte(nil), key...), 2))
	if r.Payload[0] != proto.StatusOK || !bytes.Equal(r.Payload[13:], env2) {
		t.Fatalf("GET_PAGE mismatch")
	}

	// ARCHIVE_HC
	r = call(proto.OpArchiveHC, 103, key)
	if r.Payload[0] != proto.StatusOK || !uuidV4Regex.MatchString(string(r.Payload[2:])) {
		t.Fatalf("ARCHIVE_HC invalid uuid: %q", string(r.Payload[2:]))
	}
}
