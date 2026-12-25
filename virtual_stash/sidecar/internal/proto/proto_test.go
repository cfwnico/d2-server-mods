package proto

import (
	"bytes"
	"encoding/binary"
	"errors"
	"strings"
	"testing"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/envelope"
)

func appendShortStr(dst []byte, s string) []byte {
	dst = append(dst, byte(len(s)))
	return append(dst, s...)
}

func TestFrameRoundTripByteExact(t *testing.T) {
	var buf bytes.Buffer
	want := Frame{
		Version: ProtoVersion,
		Op:      OpLoadMeta,
		ReqID:   0x12345678,
		Payload: []byte{0xAA, 0xBB, 0xCC},
	}
	if err := WriteFrame(&buf, want); err != nil {
		t.Fatalf("WriteFrame: %v", err)
	}

	raw := buf.Bytes()
	if len(raw) != 13 {
		t.Fatalf("wire length = %d, want 13", len(raw))
	}
	// frame_len = 6 + 3 = 9 little-endian
	if gotLen := binary.LittleEndian.Uint32(raw[0:4]); gotLen != 9 {
		t.Fatalf("frame_len = %d, want 9", gotLen)
	}
	if raw[4] != ProtoVersion || raw[5] != OpLoadMeta {
		t.Fatalf("header meta = [%x, %x]", raw[4], raw[5])
	}
	if gotReqID := binary.LittleEndian.Uint32(raw[6:10]); gotReqID != 0x12345678 {
		t.Fatalf("req_id = 0x%x, want 0x12345678", gotReqID)
	}

	got, err := ReadFrame(&buf)
	if err != nil {
		t.Fatalf("ReadFrame: %v", err)
	}
	if got.Version != want.Version || got.Op != want.Op || got.ReqID != want.ReqID || !bytes.Equal(got.Payload, want.Payload) {
		t.Fatalf("roundtrip mismatch: got %+v, want %+v", got, want)
	}
}

func TestReadFrame_RejectsInvalidLengths(t *testing.T) {
	for _, badLen := range []uint32{0, 5, MaxFrameLen + 1} {
		var hdr [4]byte
		binary.LittleEndian.PutUint32(hdr[:], badLen)
		if _, err := ReadFrame(bytes.NewReader(hdr[:])); !errors.Is(err, ErrInvalidFrameLen) {
			t.Fatalf("frame_len=%d: got %v, want %v", badLen, err, ErrInvalidFrameLen)
		}
	}
}

func TestOwnerKeyValidation(t *testing.T) {
	validScopes := []string{"sc_nl_lod", "sc_lad_lod", "hc_nl_lod", "hc_lad_lod"}
	for _, sc := range validScopes {
		k := OwnerKey{Account: "acc_01-a", CharName: "hero-9_z", ModeScope: sc}
		if err := k.Validate(); err != nil {
			t.Fatalf("expected valid key %+v, got %v", k, err)
		}
	}

	invalidKeys := []OwnerKey{
		{Account: "", CharName: "hero", ModeScope: "sc_nl_lod"},
		{Account: "Alice", CharName: "hero", ModeScope: "sc_nl_lod"},
		{Account: "alice.1", CharName: "hero", ModeScope: "sc_nl_lod"},
		{Account: "alice", CharName: "Hero", ModeScope: "sc_nl_lod"},
		{Account: "alice", CharName: "hero;drop", ModeScope: "sc_nl_lod"},
		{Account: strings.Repeat("a", MaxIdentifierLen+1), CharName: "hero", ModeScope: "sc_nl_lod"},
		{Account: "alice", CharName: "hero", ModeScope: "sc_nl_classic"},
		{Account: "alice", CharName: "hero", ModeScope: "SC_NL_LOD"},
		{Account: "alice", CharName: "hero", ModeScope: ""},
	}
	for _, k := range invalidKeys {
		if err := k.Validate(); !errors.Is(err, ErrInvalidKey) {
			t.Fatalf("expected ErrInvalidKey for %+v, got %v", k, err)
		}
	}
}

func TestDecodeRequestsAndEncodeResponses(t *testing.T) {
	t.Run("HELLO", func(t *testing.T) {
		var p []byte
		p = appendShortStr(p, "s3cr3t-token")
		p = appendShortStr(p, "gs1")
		req, err := DecodeHelloReq(p)
		if err != nil {
			t.Fatalf("DecodeHelloReq: %v", err)
		}
		if req.AuthToken != "s3cr3t-token" || req.GSID != "gs1" {
			t.Fatalf("unexpected HelloReq: %+v", req)
		}
		if okResp := EncodeHelloOK(); !bytes.Equal(okResp, []byte{StatusOK}) {
			t.Fatalf("EncodeHelloOK = %x", okResp)
		}
	})

	t.Run("GET_PAGE bounds", func(t *testing.T) {
		build := func(page uint8) []byte {
			var p []byte
			p = appendShortStr(p, "acct1")
			p = appendShortStr(p, "sorc")
			p = appendShortStr(p, "sc_lad_lod")
			return append(p, page)
		}
		for _, okPage := range []uint8{2, 25, 50} {
			req, err := DecodeGetPageReq(build(okPage))
			if err != nil || req.PageNo != okPage {
				t.Fatalf("page %d: err=%v req=%+v", okPage, err, req)
			}
		}
		for _, badPage := range []uint8{0, 1, 51, 255} {
			if _, err := DecodeGetPageReq(build(badPage)); !errors.Is(err, ErrInvalidPageNumber) {
				t.Fatalf("page %d: got %v, want %v", badPage, err, ErrInvalidPageNumber)
			}
		}
	})

	t.Run("COMMIT_SWAP valid and invalid", func(t *testing.T) {
		validEnv, err := envelope.Encode([][]byte{[]byte("JM\x01\x02\x03\x04")})
		if err != nil {
			t.Fatalf("envelope.Encode: %v", err)
		}
		build := func(expectedVer uint64, writePage uint8, writeData []byte, targetPage uint8) []byte {
			var p []byte
			p = appendShortStr(p, "acct1")
			p = appendShortStr(p, "paladin")
			p = appendShortStr(p, "hc_lad_lod")
			p = binary.LittleEndian.AppendUint64(p, expectedVer)
			p = append(p, writePage)
			p = binary.LittleEndian.AppendUint32(p, uint32(len(writeData)))
			p = append(p, writeData...)
			p = append(p, targetPage)
			return p
		}

		req, err := DecodeCommitSwapReq(build(7, 2, validEnv, 3))
		if err != nil {
			t.Fatalf("DecodeCommitSwapReq valid: %v", err)
		}
		if req.ExpectedOwnerVersion != 7 || req.WritePageNo != 2 || req.TargetPageNo != 3 || req.WriteEnvelope.ItemCount != 1 {
			t.Fatalf("unexpected decoded CommitSwapReq: %+v", req)
		}

		// write_page_no=0 with empty payload is valid
		if _, err := DecodeCommitSwapReq(build(1, 0, nil, 2)); err != nil {
			t.Fatalf("write_page=0 empty payload should be valid: %v", err)
		}
		// write_page_no=0 with non-empty payload is invalid
		if _, err := DecodeCommitSwapReq(build(1, 0, validEnv, 2)); err == nil {
			t.Fatalf("write_page=0 with payload should fail")
		}
		// write_page_no=1 is invalid
		if _, err := DecodeCommitSwapReq(build(1, 1, validEnv, 2)); !errors.Is(err, ErrInvalidPageNumber) {
			t.Fatalf("write_page=1: got %v, want %v", err, ErrInvalidPageNumber)
		}
		// target_page_no=1 is invalid
		if _, err := DecodeCommitSwapReq(build(1, 2, validEnv, 1)); !errors.Is(err, ErrInvalidPageNumber) {
			t.Fatalf("target_page=1: got %v, want %v", err, ErrInvalidPageNumber)
		}
		// corrupt D2VS envelope is rejected
		badEnv := append([]byte(nil), validEnv...)
		badEnv[len(badEnv)-1] ^= 0xFF
		if _, err := DecodeCommitSwapReq(build(1, 2, badEnv, 0)); err == nil {
			t.Fatalf("corrupt envelope should fail")
		}
		// trailing byte is rejected
		if _, err := DecodeCommitSwapReq(append(build(1, 2, validEnv, 0), 0x99)); err == nil {
			t.Fatalf("trailing byte should fail")
		}
	})

	t.Run("Error and OK response encodings", func(t *testing.T) {
		errPayload := EncodeErrorPayload(StatusVersionConflict, "conflict")
		if errPayload[0] != StatusVersionConflict {
			t.Fatalf("status = %d", errPayload[0])
		}
		if errLen := binary.LittleEndian.Uint16(errPayload[1:3]); errLen != 8 {
			t.Fatalf("err_len = %d, want 8", errLen)
		}
		if string(errPayload[3:]) != "conflict" {
			t.Fatalf("err_msg = %q", string(errPayload[3:]))
		}

		metaPayload := EncodeLoadMetaOK(42)
		if len(metaPayload) != 9 || metaPayload[0] != StatusOK || binary.LittleEndian.Uint64(metaPayload[1:9]) != 42 {
			t.Fatalf("EncodeLoadMetaOK mismatch: %x", metaPayload)
		}

		pagePayload := EncodeGetPageOK(9, []byte{1, 2, 3})
		if len(pagePayload) != 16 || pagePayload[0] != StatusOK ||
			binary.LittleEndian.Uint64(pagePayload[1:9]) != 9 ||
			binary.LittleEndian.Uint32(pagePayload[9:13]) != 3 ||
			!bytes.Equal(pagePayload[13:], []byte{1, 2, 3}) {
			t.Fatalf("EncodeGetPageOK mismatch: %x", pagePayload)
		}

		archEmpty := EncodeArchiveHCOK("")
		if !bytes.Equal(archEmpty, []byte{StatusOK, 0}) {
			t.Fatalf("EncodeArchiveHCOK empty = %x", archEmpty)
		}
		uuid := "123e4567-e89b-42d3-a456-426614174000"
		archFull := EncodeArchiveHCOK(uuid)
		if archFull[0] != StatusOK || archFull[1] != byte(len(uuid)) || string(archFull[2:]) != uuid {
			t.Fatalf("EncodeArchiveHCOK uuid mismatch: %x", archFull)
		}
	})
}
