package server

import (
	"bytes"
	"encoding/binary"
	"encoding/hex"
	"net"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"testing"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/envelope"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/proto"
)

// Golden wire & D2VS binary vectors emitted by Zig 0.16.0 (`src/envelope.zig` & `src/wire_protocol.zig`).
const (
	zigD2VSEmptyHex = "443256530100000000000000000000009376f98200000000"
	zigD2VSPage2Hex = "4432565301000000030000002400000042b8995e0000000008004a4d10203040506012004a4daabbccdd4a4d010203044a4d0506070804004a4dfeed"
	zigD2VSPage3Hex = "443256530100000002000000120000001960e7f40000000008004a4ddeadbeef998806004a4d42434445"

	zigFrameHelloHex      = "2400000001010100000019696e7465726f702d7365637265742d746f6b656e2d3230323603677331"
	zigFrameLoadMetaHex   = "1f00000001020200000005616c6963650768635f736f72630a68635f6c61645f6c6f64"
	zigFrameGetPageHex    = "2000000001030300000005616c6963650768635f736f72630a68635f6c61645f6c6f6402"
	zigFrameCommitSwapHex = "6900000001040400000005616c6963650768635f736f72630a68635f6c61645f6c6f640000000000000000023c0000004432565301000000030000002400000042b8995e0000000008004a4d10203040506012004a4daabbccdd4a4d010203044a4d0506070804004a4dfeed00"
	zigFrameArchiveHCHex  = "1f00000001050500000005616c6963650768635f736f72630a68635f6c61645f6c6f64"
)

func mustDecodeHex(t *testing.T, s string) []byte {
	t.Helper()
	b, err := hex.DecodeString(s)
	if err != nil {
		t.Fatalf("hex.DecodeString: %v", err)
	}
	return b
}

func TestZigGoInterop_D2VSEnvelopeByteExact(t *testing.T) {
	zigEmpty := mustDecodeHex(t, zigD2VSEmptyHex)
	goEmpty, err := envelope.Encode(nil)
	if err != nil {
		t.Fatalf("go encode empty: %v", err)
	}
	if !bytes.Equal(zigEmpty, goEmpty) {
		t.Fatalf("empty D2VS mismatch:\nzig=%x\ngo =%x", zigEmpty, goEmpty)
	}
	metaEmpty, err := envelope.Validate(zigEmpty)
	if err != nil || metaEmpty.ItemCount != 0 || metaEmpty.PayloadLen != 0 {
		t.Fatalf("validate zig empty failed: meta=%+v err=%v", metaEmpty, err)
	}

	zigPage2 := mustDecodeHex(t, zigD2VSPage2Hex)
	goPage2, err := envelope.Encode([][]byte{
		[]byte("JM\x10\x20\x30\x40\x50\x60"),
		[]byte("JM\xaa\xbb\xcc\xddJM\x01\x02\x03\x04JM\x05\x06\x07\x08"),
		[]byte("JM\xfe\xed"),
	})
	if err != nil {
		t.Fatalf("go encode page2: %v", err)
	}
	if !bytes.Equal(zigPage2, goPage2) {
		t.Fatalf("page2 D2VS mismatch:\nzig=%x\ngo =%x", zigPage2, goPage2)
	}
	meta2, err := envelope.Validate(zigPage2)
	if err != nil || meta2.ItemCount != 3 || meta2.PayloadLen != 0x24 {
		t.Fatalf("validate zig page2 failed: meta=%+v err=%v", meta2, err)
	}

	zigPage3 := mustDecodeHex(t, zigD2VSPage3Hex)
	goPage3, err := envelope.Encode([][]byte{
		[]byte("JM\xde\xad\xbe\xef\x99\x88"),
		[]byte("JM\x42\x43\x44\x45"),
	})
	if err != nil {
		t.Fatalf("go encode page3: %v", err)
	}
	if !bytes.Equal(zigPage3, goPage3) {
		t.Fatalf("page3 D2VS mismatch:\nzig=%x\ngo =%x", zigPage3, goPage3)
	}
	if _, err := envelope.Validate(zigPage3); err != nil {
		t.Fatalf("validate zig page3 failed: %v", err)
	}
}

func TestZigGoInterop_RawWireFramesOverTCP(t *testing.T) {
	st := newFakeStore()
	addr, cleanup := startTestTCPServer(t, st, "interop-secret-token-2026")
	defer cleanup()

	conn, err := net.Dial("tcp", addr)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer func() { _ = conn.Close() }()

	sendRawAndRead := func(rawHex string, wantOp byte, wantReqID uint32) proto.Frame {
		raw := mustDecodeHex(t, rawHex)
		if _, err := conn.Write(raw); err != nil {
			t.Fatalf("write op=0x%02x: %v", wantOp, err)
		}
		resp, err := proto.ReadFrame(conn)
		if err != nil {
			t.Fatalf("read op=0x%02x: %v", wantOp, err)
		}
		if resp.Version != proto.ProtoVersion || resp.Op != wantOp || resp.ReqID != wantReqID {
			t.Fatalf("unexpected resp header: got %+v, want op=0x%02x reqID=%d", resp, wantOp, wantReqID)
		}
		return resp
	}

	// 1. HELLO
	r := sendRawAndRead(zigFrameHelloHex, proto.OpHello, 1)
	if !bytes.Equal(r.Payload, []byte{proto.StatusOK}) {
		t.Fatalf("HELLO resp = %x", r.Payload)
	}

	// 2. LOAD_META -> owner_version=0
	r = sendRawAndRead(zigFrameLoadMetaHex, proto.OpLoadMeta, 2)
	if r.Payload[0] != proto.StatusOK || binary.LittleEndian.Uint64(r.Payload[1:9]) != 0 {
		t.Fatalf("LOAD_META resp = %x", r.Payload)
	}

	// 3. GET_PAGE (empty) -> owner_version=0, data_len=0
	r = sendRawAndRead(zigFrameGetPageHex, proto.OpGetPage, 3)
	if r.Payload[0] != proto.StatusOK || binary.LittleEndian.Uint64(r.Payload[1:9]) != 0 || binary.LittleEndian.Uint32(r.Payload[9:13]) != 0 {
		t.Fatalf("GET_PAGE empty resp = %x", r.Payload)
	}

	// 4. COMMIT_SWAP write Page 2 (Zig D2VS) -> new_owner_version=1
	r = sendRawAndRead(zigFrameCommitSwapHex, proto.OpCommitSwap, 4)
	if r.Payload[0] != proto.StatusOK || binary.LittleEndian.Uint64(r.Payload[1:9]) != 1 {
		t.Fatalf("COMMIT_SWAP resp = %x", r.Payload)
	}

	// 5. GET_PAGE Page 2 -> exact Zig D2VS bytes returned
	r = sendRawAndRead(zigFrameGetPageHex, proto.OpGetPage, 3)
	wantPage2 := mustDecodeHex(t, zigD2VSPage2Hex)
	if r.Payload[0] != proto.StatusOK || binary.LittleEndian.Uint64(r.Payload[1:9]) != 1 || !bytes.Equal(r.Payload[13:], wantPage2) {
		t.Fatalf("GET_PAGE page2 mismatch: got %x", r.Payload)
	}

	// 6. ARCHIVE_HC -> 36-char UUID
	r = sendRawAndRead(zigFrameArchiveHCHex, proto.OpArchiveHC, 5)
	if r.Payload[0] != proto.StatusOK || r.Payload[1] != 36 || len(r.Payload) != 38 {
		t.Fatalf("ARCHIVE_HC resp = %x", r.Payload)
	}
}

func TestZigGoInterop_LiveZigWireClientBinary(t *testing.T) {
	zigBin := strings.TrimSpace(os.Getenv("VS_ZIG_INTEROP_BIN"))
	if zigBin == "" {
		t.Skip("set VS_ZIG_INTEROP_BIN to run live 32-bit x86 Zig WireClient <-> Go TCPServer loopback test")
	}

	st := newFakeStore()
	addr, cleanup := startTestTCPServer(t, st, "interop-secret-token-2026")
	defer cleanup()

	_, portStr, err := net.SplitHostPort(addr)
	if err != nil {
		t.Fatalf("split host port: %v", err)
	}
	if _, err := strconv.Atoi(portStr); err != nil {
		t.Fatalf("invalid port %q: %v", portStr, err)
	}

	cmd := exec.Command(zigBin, portStr)
	out, err := cmd.CombinedOutput()
	t.Logf("zig_interop_client output:\n%s", string(out))
	if err != nil {
		t.Fatalf("zig_interop_client failed: %v", err)
	}
	if !strings.Contains(string(out), "ALL_ZIG_GO_TCP_INTEROP_CHECKS_PASSED") {
		t.Fatalf("missing pass sentinel in output")
	}
}
