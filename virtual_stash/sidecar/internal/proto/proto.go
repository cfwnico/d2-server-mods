package proto

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"math"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/envelope"
)

const (
	ProtoVersion byte = 1

	FrameLenFieldSize = 4
	FrameMetaSize     = 6 // proto_ver(1) + op(1) + req_id(4)
	FrameHeaderSize   = FrameLenFieldSize + FrameMetaSize
	MaxFrameLen       = uint32(131072)

	MinExtPage uint8 = 2
	MaxExtPage uint8 = 50

	MaxIdentifierLen = 64
	MaxGSIDLen       = 64
	MaxShortStrLen   = 255
	MaxErrMsgLen     = math.MaxUint16
)

const (
	OpHello      byte = 0x01
	OpLoadMeta   byte = 0x02
	OpGetPage    byte = 0x03
	OpCommitSwap byte = 0x04
	OpArchiveHC  byte = 0x05
)

const (
	StatusOK              byte = 0x00
	StatusUnauthorized    byte = 0x01
	StatusBadRequest      byte = 0x02
	StatusVersionConflict byte = 0x03
	StatusInternal        byte = 0x04
)

var (
	ErrInvalidFrameLen   = errors.New("invalid frame_len")
	ErrBadProtoVersion   = errors.New("unsupported proto_ver")
	ErrBadPayload        = errors.New("malformed request payload")
	ErrInvalidKey        = errors.New("invalid owner key")
	ErrInvalidPageNumber = errors.New("invalid page_no")
	ErrInvalidGSID       = errors.New("invalid gs_id")
)

// OwnerKey uniquely identifies a character's personal virtual stash within a mode scope.
type OwnerKey struct {
	Account   string
	CharName  string
	ModeScope string
}

// Validate enforces lowercase [a-z0-9_-] whitelist on account/char_name and the 4 active LoD scopes.
func (k OwnerKey) Validate() error {
	if !isValidOwnerIdent(k.Account) {
		return fmt.Errorf("%w: account %q", ErrInvalidKey, k.Account)
	}
	if !isValidOwnerIdent(k.CharName) {
		return fmt.Errorf("%w: char_name %q", ErrInvalidKey, k.CharName)
	}
	if !IsValidModeScope(k.ModeScope) {
		return fmt.Errorf("%w: mode_scope %q", ErrInvalidKey, k.ModeScope)
	}
	return nil
}

// IsValidModeScope returns true for the 4 active LoD mode isolation scopes.
func IsValidModeScope(scope string) bool {
	switch scope {
	case "sc_nl_lod", "sc_lad_lod", "hc_nl_lod", "hc_lad_lod":
		return true
	default:
		return false
	}
}

// ValidateGSID verifies a non-empty ASCII game server identifier safe for logs and DB columns.
func ValidateGSID(gsID string) error {
	if len(gsID) == 0 || len(gsID) > MaxGSIDLen {
		return fmt.Errorf("%w: length %d", ErrInvalidGSID, len(gsID))
	}
	for i := 0; i < len(gsID); i++ {
		c := gsID[i]
		isValid := (c >= 'a' && c <= 'z') ||
			(c >= 'A' && c <= 'Z') ||
			(c >= '0' && c <= '9') ||
			c == '_' || c == '-' || c == '.'
		if !isValid {
			return fmt.Errorf("%w: illegal byte 0x%02x", ErrInvalidGSID, c)
		}
	}
	return nil
}

func isValidOwnerIdent(s string) bool {
	if len(s) == 0 || len(s) > MaxIdentifierLen {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		isValid := (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-'
		if !isValid {
			return false
		}
	}
	return true
}

func isValidExtPage(pageNo uint8) bool {
	return pageNo >= MinExtPage && pageNo <= MaxExtPage
}

// Frame represents one length-prefixed binary wire message.
type Frame struct {
	Version byte
	Op      byte
	ReqID   uint32
	Payload []byte
}

// ReadFrameLen reads and validates the 4-byte little-endian frame_len prefix.
func ReadFrameLen(r io.Reader) (uint32, error) {
	var lenBuf [FrameLenFieldSize]byte
	if _, err := io.ReadFull(r, lenBuf[:]); err != nil {
		return 0, err
	}
	frameLen := binary.LittleEndian.Uint32(lenBuf[:])
	if frameLen < FrameMetaSize || frameLen > MaxFrameLen {
		return 0, fmt.Errorf("%w: %d", ErrInvalidFrameLen, frameLen)
	}
	return frameLen, nil
}

// ReadFrameBody reads the remaining frameLen bytes (proto_ver, op, req_id, payload).
func ReadFrameBody(r io.Reader, frameLen uint32) (Frame, error) {
	if frameLen < FrameMetaSize || frameLen > MaxFrameLen {
		return Frame{}, fmt.Errorf("%w: %d", ErrInvalidFrameLen, frameLen)
	}
	buf := make([]byte, frameLen)
	if _, err := io.ReadFull(r, buf); err != nil {
		return Frame{}, err
	}
	return Frame{
		Version: buf[0],
		Op:      buf[1],
		ReqID:   binary.LittleEndian.Uint32(buf[2:6]),
		Payload: buf[6:],
	}, nil
}

// ReadFrame reads a complete binary wire frame from r.
func ReadFrame(r io.Reader) (Frame, error) {
	frameLen, err := ReadFrameLen(r)
	if err != nil {
		return Frame{}, err
	}
	return ReadFrameBody(r, frameLen)
}

// WriteFrame serializes and writes a complete binary wire frame to w in a single write call.
func WriteFrame(w io.Writer, f Frame) error {
	frameLen := uint64(FrameMetaSize) + uint64(len(f.Payload))
	if frameLen > uint64(MaxFrameLen) {
		return fmt.Errorf("%w: %d exceeds max %d", ErrInvalidFrameLen, frameLen, MaxFrameLen)
	}

	buf := make([]byte, FrameLenFieldSize+int(frameLen))
	binary.LittleEndian.PutUint32(buf[0:4], uint32(frameLen))
	buf[4] = f.Version
	buf[5] = f.Op
	binary.LittleEndian.PutUint32(buf[6:10], f.ReqID)
	copy(buf[10:], f.Payload)

	_, err := w.Write(buf)
	return err
}

// HelloReq is the decoded payload of OpHello (0x01).
type HelloReq struct {
	AuthToken string
	GSID      string
}

// GetPageReq is the decoded payload of OpGetPage (0x03).
type GetPageReq struct {
	Key    OwnerKey
	PageNo uint8
}

// CommitSwapReq is the decoded and validated payload of OpCommitSwap (0x04).
type CommitSwapReq struct {
	Key                  OwnerKey
	ExpectedOwnerVersion uint64
	WritePageNo          uint8
	WritePayload         []byte
	WriteEnvelope        envelope.Metadata
	TargetPageNo         uint8
}

// DecodeHelloReq decodes [str auth_token][str gs_id].
func DecodeHelloReq(payload []byte) (HelloReq, error) {
	r := newPayloadReader(payload)
	token, err := r.readShortASCII()
	if err != nil {
		return HelloReq{}, err
	}
	gsID, err := r.readShortASCII()
	if err != nil {
		return HelloReq{}, err
	}
	if err := r.ensureEOF(); err != nil {
		return HelloReq{}, err
	}
	if err := ValidateGSID(gsID); err != nil {
		return HelloReq{}, err
	}
	return HelloReq{AuthToken: token, GSID: gsID}, nil
}

// DecodeLoadMetaReq decodes [str account][str char_name][str mode_scope].
func DecodeLoadMetaReq(payload []byte) (OwnerKey, error) {
	r := newPayloadReader(payload)
	key, err := r.readOwnerKey()
	if err != nil {
		return OwnerKey{}, err
	}
	if err := r.ensureEOF(); err != nil {
		return OwnerKey{}, err
	}
	return key, nil
}

// DecodeGetPageReq decodes [str account][str char_name][str mode_scope][u8 page_no].
func DecodeGetPageReq(payload []byte) (GetPageReq, error) {
	r := newPayloadReader(payload)
	key, err := r.readOwnerKey()
	if err != nil {
		return GetPageReq{}, err
	}
	pageNo, err := r.readU8()
	if err != nil {
		return GetPageReq{}, err
	}
	if err := r.ensureEOF(); err != nil {
		return GetPageReq{}, err
	}
	if !isValidExtPage(pageNo) {
		return GetPageReq{}, fmt.Errorf("%w: %d", ErrInvalidPageNumber, pageNo)
	}
	return GetPageReq{Key: key, PageNo: pageNo}, nil
}

// DecodeCommitSwapReq decodes and validates OpCommitSwap (0x04), including full D2VS envelope check.
func DecodeCommitSwapReq(payload []byte) (CommitSwapReq, error) {
	r := newPayloadReader(payload)
	key, err := r.readOwnerKey()
	if err != nil {
		return CommitSwapReq{}, err
	}
	expectedVer, err := r.readU64()
	if err != nil {
		return CommitSwapReq{}, err
	}
	writePageNo, err := r.readU8()
	if err != nil {
		return CommitSwapReq{}, err
	}
	writeLen, err := r.readU32()
	if err != nil {
		return CommitSwapReq{}, err
	}
	if writeLen > uint32(envelope.MaxTotalSize) {
		return CommitSwapReq{}, fmt.Errorf("%w: write_len %d exceeds max envelope size", ErrBadPayload, writeLen)
	}
	writePayload, err := r.readBytes(int(writeLen))
	if err != nil {
		return CommitSwapReq{}, err
	}
	targetPageNo, err := r.readU8()
	if err != nil {
		return CommitSwapReq{}, err
	}
	if err := r.ensureEOF(); err != nil {
		return CommitSwapReq{}, err
	}

	if writePageNo != 0 && !isValidExtPage(writePageNo) {
		return CommitSwapReq{}, fmt.Errorf("%w: write_page_no=%d", ErrInvalidPageNumber, writePageNo)
	}
	if targetPageNo != 0 && !isValidExtPage(targetPageNo) {
		return CommitSwapReq{}, fmt.Errorf("%w: target_page_no=%d", ErrInvalidPageNumber, targetPageNo)
	}

	var envMeta envelope.Metadata
	if writePageNo == 0 {
		if len(writePayload) != 0 {
			return CommitSwapReq{}, fmt.Errorf("%w: write_page_no=0 requires write_len=0", ErrBadPayload)
		}
	} else {
		envMeta, err = envelope.Validate(writePayload)
		if err != nil {
			return CommitSwapReq{}, fmt.Errorf("%w: %v", ErrBadPayload, err)
		}
	}

	return CommitSwapReq{
		Key:                  key,
		ExpectedOwnerVersion: expectedVer,
		WritePageNo:          writePageNo,
		WritePayload:         writePayload,
		WriteEnvelope:        envMeta,
		TargetPageNo:         targetPageNo,
	}, nil
}

// DecodeArchiveHCReq decodes [str account][str char_name][str mode_scope].
func DecodeArchiveHCReq(payload []byte) (OwnerKey, error) {
	return DecodeLoadMetaReq(payload)
}

// EncodeErrorPayload encodes [u8 status][u16 err_len][utf8 err_msg].
func EncodeErrorPayload(status byte, msg string) []byte {
	if len(msg) > MaxErrMsgLen {
		msg = msg[:MaxErrMsgLen]
	}
	out := make([]byte, 1+2+len(msg))
	out[0] = status
	binary.LittleEndian.PutUint16(out[1:3], uint16(len(msg)))
	copy(out[3:], msg)
	return out
}

// EncodeHelloOK encodes [u8 StatusOK].
func EncodeHelloOK() []byte {
	return []byte{StatusOK}
}

// EncodeLoadMetaOK encodes [u8 StatusOK][u64 owner_version].
func EncodeLoadMetaOK(ownerVersion uint64) []byte {
	out := make([]byte, 1+8)
	out[0] = StatusOK
	binary.LittleEndian.PutUint64(out[1:9], ownerVersion)
	return out
}

// EncodeGetPageOK encodes [u8 StatusOK][u64 owner_version][u32 data_len][data bytes].
func EncodeGetPageOK(ownerVersion uint64, data []byte) []byte {
	out := make([]byte, 1+8+4+len(data))
	out[0] = StatusOK
	binary.LittleEndian.PutUint64(out[1:9], ownerVersion)
	binary.LittleEndian.PutUint32(out[9:13], uint32(len(data)))
	copy(out[13:], data)
	return out
}

// EncodeCommitSwapOK encodes [u8 StatusOK][u64 new_owner_version][u32 target_len][target_payload].
func EncodeCommitSwapOK(newOwnerVersion uint64, targetPayload []byte) []byte {
	return EncodeGetPageOK(newOwnerVersion, targetPayload)
}

// EncodeArchiveHCOK encodes [u8 StatusOK][u8 uuid_len][uuid ascii bytes].
func EncodeArchiveHCOK(archiveID string) []byte {
	if len(archiveID) > MaxShortStrLen {
		archiveID = archiveID[:MaxShortStrLen]
	}
	out := make([]byte, 1+1+len(archiveID))
	out[0] = StatusOK
	out[1] = uint8(len(archiveID))
	copy(out[2:], archiveID)
	return out
}

type payloadReader struct {
	buf []byte
	pos int
}

func newPayloadReader(buf []byte) *payloadReader {
	return &payloadReader{buf: buf}
}

func (r *payloadReader) readU8() (uint8, error) {
	if r.pos+1 > len(r.buf) {
		return 0, fmt.Errorf("%w: unexpected EOF reading u8", ErrBadPayload)
	}
	v := r.buf[r.pos]
	r.pos++
	return v, nil
}

func (r *payloadReader) readU32() (uint32, error) {
	if r.pos+4 > len(r.buf) {
		return 0, fmt.Errorf("%w: unexpected EOF reading u32", ErrBadPayload)
	}
	v := binary.LittleEndian.Uint32(r.buf[r.pos : r.pos+4])
	r.pos += 4
	return v, nil
}

func (r *payloadReader) readU64() (uint64, error) {
	if r.pos+8 > len(r.buf) {
		return 0, fmt.Errorf("%w: unexpected EOF reading u64", ErrBadPayload)
	}
	v := binary.LittleEndian.Uint64(r.buf[r.pos : r.pos+8])
	r.pos += 8
	return v, nil
}

func (r *payloadReader) readBytes(n int) ([]byte, error) {
	if n < 0 || r.pos+n > len(r.buf) {
		return nil, fmt.Errorf("%w: unexpected EOF reading %d bytes", ErrBadPayload, n)
	}
	b := r.buf[r.pos : r.pos+n]
	r.pos += n
	return b, nil
}

func (r *payloadReader) readShortASCII() (string, error) {
	n, err := r.readU8()
	if err != nil {
		return "", err
	}
	raw, err := r.readBytes(int(n))
	if err != nil {
		return "", err
	}
	for _, b := range raw {
		if b > 0x7F {
			return "", fmt.Errorf("%w: non-ASCII byte in short string", ErrBadPayload)
		}
	}
	return string(raw), nil
}

func (r *payloadReader) readOwnerKey() (OwnerKey, error) {
	account, err := r.readShortASCII()
	if err != nil {
		return OwnerKey{}, err
	}
	charName, err := r.readShortASCII()
	if err != nil {
		return OwnerKey{}, err
	}
	modeScope, err := r.readShortASCII()
	if err != nil {
		return OwnerKey{}, err
	}
	key := OwnerKey{
		Account:   account,
		CharName:  charName,
		ModeScope: modeScope,
	}
	if err := key.Validate(); err != nil {
		return OwnerKey{}, err
	}
	return key, nil
}

func (r *payloadReader) ensureEOF() error {
	if r.pos != len(r.buf) {
		return fmt.Errorf("%w: %d unexpected trailing bytes", ErrBadPayload, len(r.buf)-r.pos)
	}
	return nil
}
