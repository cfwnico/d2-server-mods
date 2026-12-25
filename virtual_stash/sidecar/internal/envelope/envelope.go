package envelope

import (
	"encoding/binary"
	"errors"
	"fmt"
	"hash/crc32"
)

const (
	HeaderSize        = 24
	CRCInputHeaderLen = 16
	SchemaVersion     = uint16(1)
	MaxItemCount      = uint16(48)
	MaxPayloadLen     = uint32(65536)
	MaxTotalSize      = HeaderSize + int(MaxPayloadLen)
	MinItemGroupLen   = uint16(4)
	MaxItemGroupLen   = uint16(65535)

	itemMagic0 = byte('J')
	itemMagic1 = byte('M')
)

var (
	magicBytes = [4]byte{'D', '2', 'V', 'S'}

	ErrTooShort       = errors.New("envelope shorter than 24-byte header")
	ErrBadMagic       = errors.New("invalid envelope magic")
	ErrBadSchema      = errors.New("unsupported envelope schema version")
	ErrTooManyItems   = errors.New("envelope item_count exceeds limit")
	ErrPayloadTooBig  = errors.New("envelope payload_len exceeds limit")
	ErrLengthMismatch = errors.New("envelope byte length does not match 24 + payload_len")
	ErrCRCMismatch    = errors.New("envelope CRC32 mismatch")
	ErrCorruptBody    = errors.New("envelope body item framing invalid")
)

// Metadata contains validated header fields extracted from a D2VS binary envelope.
type Metadata struct {
	SchemaVersion uint16
	Flags         uint16
	ItemCount     uint16
	PayloadLen    uint32
	CRC32         uint32
}

// Validate performs full Fail-Closed verification of a 24-byte D2VS envelope and its item frames.
func Validate(raw []byte) (Metadata, error) {
	if len(raw) < HeaderSize {
		return Metadata{}, ErrTooShort
	}
	if raw[0] != magicBytes[0] || raw[1] != magicBytes[1] || raw[2] != magicBytes[2] || raw[3] != magicBytes[3] {
		return Metadata{}, ErrBadMagic
	}

	schemaVer := binary.LittleEndian.Uint16(raw[4:6])
	if schemaVer != SchemaVersion {
		return Metadata{}, fmt.Errorf("%w: got %d", ErrBadSchema, schemaVer)
	}

	flags := binary.LittleEndian.Uint16(raw[6:8])
	itemCount := binary.LittleEndian.Uint16(raw[8:10])
	if itemCount > MaxItemCount {
		return Metadata{}, fmt.Errorf("%w: got %d", ErrTooManyItems, itemCount)
	}

	payloadLen := binary.LittleEndian.Uint32(raw[12:16])
	if payloadLen > MaxPayloadLen {
		return Metadata{}, fmt.Errorf("%w: got %d", ErrPayloadTooBig, payloadLen)
	}
	if len(raw) != HeaderSize+int(payloadLen) {
		return Metadata{}, fmt.Errorf("%w: got %d, want %d", ErrLengthMismatch, len(raw), HeaderSize+int(payloadLen))
	}

	storedCRC := binary.LittleEndian.Uint32(raw[16:20])
	computedCRC := computeCRC32(raw[:CRCInputHeaderLen], raw[HeaderSize:])
	if storedCRC != computedCRC {
		return Metadata{}, fmt.Errorf("%w: stored=0x%08x computed=0x%08x", ErrCRCMismatch, storedCRC, computedCRC)
	}

	if err := validateItemFrames(raw[HeaderSize:], itemCount); err != nil {
		return Metadata{}, err
	}

	return Metadata{
		SchemaVersion: schemaVer,
		Flags:         flags,
		ItemCount:     itemCount,
		PayloadLen:    payloadLen,
		CRC32:         storedCRC,
	}, nil
}

// Encode builds a valid D2VS envelope from raw "JM..." item group byte slices.
func Encode(items [][]byte) ([]byte, error) {
	if len(items) > int(MaxItemCount) {
		return nil, fmt.Errorf("%w: got %d", ErrTooManyItems, len(items))
	}

	var bodyLen uint64
	for i, item := range items {
		if len(item) < int(MinItemGroupLen) || len(item) > int(MaxItemGroupLen) {
			return nil, fmt.Errorf("%w: item %d length %d out of range", ErrCorruptBody, i, len(item))
		}
		if item[0] != itemMagic0 || item[1] != itemMagic1 {
			return nil, fmt.Errorf("%w: item %d missing JM prefix", ErrCorruptBody, i)
		}
		bodyLen += 2 + uint64(len(item))
		if bodyLen > uint64(MaxPayloadLen) {
			return nil, fmt.Errorf("%w: body exceeds %d bytes", ErrPayloadTooBig, MaxPayloadLen)
		}
	}

	out := make([]byte, HeaderSize+int(bodyLen))
	copy(out[0:4], magicBytes[:])
	binary.LittleEndian.PutUint16(out[4:6], SchemaVersion)
	binary.LittleEndian.PutUint16(out[6:8], 0)
	binary.LittleEndian.PutUint16(out[8:10], uint16(len(items)))
	binary.LittleEndian.PutUint16(out[10:12], 0)
	binary.LittleEndian.PutUint32(out[12:16], uint32(bodyLen))
	binary.LittleEndian.PutUint32(out[20:24], 0)

	offset := HeaderSize
	for _, item := range items {
		binary.LittleEndian.PutUint16(out[offset:offset+2], uint16(len(item)))
		offset += 2
		copy(out[offset:offset+len(item)], item)
		offset += len(item)
	}

	crc := computeCRC32(out[:CRCInputHeaderLen], out[HeaderSize:])
	binary.LittleEndian.PutUint32(out[16:20], crc)
	return out, nil
}

func computeCRC32(headerPrefix, body []byte) uint32 {
	h := crc32.NewIEEE()
	_, _ = h.Write(headerPrefix)
	_, _ = h.Write(body)
	return h.Sum32()
}

func validateItemFrames(body []byte, itemCount uint16) error {
	offset := 0
	for i := uint16(0); i < itemCount; i++ {
		if offset+2 > len(body) {
			return fmt.Errorf("%w: truncated length prefix at item %d", ErrCorruptBody, i)
		}
		groupLen := binary.LittleEndian.Uint16(body[offset : offset+2])
		offset += 2
		if groupLen < MinItemGroupLen {
			return fmt.Errorf("%w: item %d group_len=%d < %d", ErrCorruptBody, i, groupLen, MinItemGroupLen)
		}
		if offset+int(groupLen) > len(body) {
			return fmt.Errorf("%w: truncated payload at item %d", ErrCorruptBody, i)
		}
		if body[offset] != itemMagic0 || body[offset+1] != itemMagic1 {
			return fmt.Errorf("%w: item %d missing JM header", ErrCorruptBody, i)
		}
		offset += int(groupLen)
	}
	if offset != len(body) {
		return fmt.Errorf("%w: trailing bytes (%d != %d)", ErrCorruptBody, offset, len(body))
	}
	return nil
}
