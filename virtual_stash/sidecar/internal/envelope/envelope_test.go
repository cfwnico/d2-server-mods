package envelope

import (
	"encoding/binary"
	"errors"
	"testing"
)

func makeItem(tag byte, extraLen int) []byte {
	b := make([]byte, 4+extraLen)
	b[0] = 'J'
	b[1] = 'M'
	b[2] = tag
	b[3] = 0x01
	for i := 4; i < len(b); i++ {
		b[i] = byte(i) ^ tag
	}
	return b
}

func TestEncodeAndValidate_EmptyPage(t *testing.T) {
	raw, err := Encode(nil)
	if err != nil {
		t.Fatalf("Encode empty: %v", err)
	}
	if len(raw) != HeaderSize {
		t.Fatalf("empty envelope length = %d, want %d", len(raw), HeaderSize)
	}
	meta, err := Validate(raw)
	if err != nil {
		t.Fatalf("Validate empty: %v", err)
	}
	if meta.SchemaVersion != SchemaVersion || meta.ItemCount != 0 || meta.PayloadLen != 0 {
		t.Fatalf("unexpected metadata: %+v", meta)
	}
}

func TestEncodeAndValidate_MaxItems(t *testing.T) {
	items := make([][]byte, MaxItemCount)
	for i := range items {
		items[i] = makeItem(byte(i+1), i%12)
	}
	raw, err := Encode(items)
	if err != nil {
		t.Fatalf("Encode 48 items: %v", err)
	}
	meta, err := Validate(raw)
	if err != nil {
		t.Fatalf("Validate 48 items: %v", err)
	}
	if meta.ItemCount != MaxItemCount {
		t.Fatalf("item_count = %d, want %d", meta.ItemCount, MaxItemCount)
	}
	if int(meta.PayloadLen)+HeaderSize != len(raw) {
		t.Fatalf("payload_len mismatch: %d + %d != %d", meta.PayloadLen, HeaderSize, len(raw))
	}
}

func TestValidate_Errors(t *testing.T) {
	valid, err := Encode([][]byte{makeItem(0x10, 4), makeItem(0x20, 8)})
	if err != nil {
		t.Fatalf("Encode valid: %v", err)
	}

	recomputeCRC := func(buf []byte) {
		crc := computeCRC32(buf[:CRCInputHeaderLen], buf[HeaderSize:])
		binary.LittleEndian.PutUint32(buf[16:20], crc)
	}

	clone := func(src []byte) []byte {
		cp := make([]byte, len(src))
		copy(cp, src)
		return cp
	}

	t.Run("too short", func(t *testing.T) {
		if _, err := Validate(valid[:23]); !errors.Is(err, ErrTooShort) {
			t.Fatalf("got %v, want %v", err, ErrTooShort)
		}
	})

	t.Run("bad magic", func(t *testing.T) {
		b := clone(valid)
		b[3] = 'X'
		if _, err := Validate(b); !errors.Is(err, ErrBadMagic) {
			t.Fatalf("got %v, want %v", err, ErrBadMagic)
		}
	})

	t.Run("bad schema version", func(t *testing.T) {
		b := clone(valid)
		binary.LittleEndian.PutUint16(b[4:6], 2)
		recomputeCRC(b)
		if _, err := Validate(b); !errors.Is(err, ErrBadSchema) {
			t.Fatalf("got %v, want %v", err, ErrBadSchema)
		}
	})

	t.Run("item_count exceeds 48", func(t *testing.T) {
		b := clone(valid)
		binary.LittleEndian.PutUint16(b[8:10], 49)
		recomputeCRC(b)
		if _, err := Validate(b); !errors.Is(err, ErrTooManyItems) {
			t.Fatalf("got %v, want %v", err, ErrTooManyItems)
		}
	})

	t.Run("payload_len exceeds 65536", func(t *testing.T) {
		b := make([]byte, HeaderSize)
		copy(b[0:4], "D2VS")
		binary.LittleEndian.PutUint16(b[4:6], 1)
		binary.LittleEndian.PutUint32(b[12:16], MaxPayloadLen+1)
		if _, err := Validate(b); !errors.Is(err, ErrPayloadTooBig) {
			t.Fatalf("got %v, want %v", err, ErrPayloadTooBig)
		}
	})

	t.Run("length mismatch", func(t *testing.T) {
		b := append(clone(valid), 0x00)
		if _, err := Validate(b); !errors.Is(err, ErrLengthMismatch) {
			t.Fatalf("got %v, want %v", err, ErrLengthMismatch)
		}
	})

	t.Run("single bit flip in header fails CRC", func(t *testing.T) {
		b := clone(valid)
		b[6] ^= 0x01
		if _, err := Validate(b); !errors.Is(err, ErrCRCMismatch) {
			t.Fatalf("got %v, want %v", err, ErrCRCMismatch)
		}
	})

	t.Run("single bit flip in body fails CRC", func(t *testing.T) {
		b := clone(valid)
		b[len(b)-1] ^= 0x80
		if _, err := Validate(b); !errors.Is(err, ErrCRCMismatch) {
			t.Fatalf("got %v, want %v", err, ErrCRCMismatch)
		}
	})

	t.Run("missing JM header with recomputed CRC", func(t *testing.T) {
		b := clone(valid)
		b[HeaderSize+2] = 'X'
		recomputeCRC(b)
		if _, err := Validate(b); !errors.Is(err, ErrCorruptBody) {
			t.Fatalf("got %v, want %v", err, ErrCorruptBody)
		}
	})

	t.Run("group_len < 4 with recomputed CRC", func(t *testing.T) {
		body := []byte{3, 0, 'J', 'M', 0x01}
		b := make([]byte, HeaderSize+len(body))
		copy(b[0:4], "D2VS")
		binary.LittleEndian.PutUint16(b[4:6], 1)
		binary.LittleEndian.PutUint16(b[8:10], 1)
		binary.LittleEndian.PutUint32(b[12:16], uint32(len(body)))
		copy(b[HeaderSize:], body)
		recomputeCRC(b)
		if _, err := Validate(b); !errors.Is(err, ErrCorruptBody) {
			t.Fatalf("got %v, want %v", err, ErrCorruptBody)
		}
	})

	t.Run("trailing body bytes with recomputed CRC", func(t *testing.T) {
		b := append(clone(valid), 0x00, 0x00)
		binary.LittleEndian.PutUint32(b[12:16], uint32(len(b)-HeaderSize))
		recomputeCRC(b)
		if _, err := Validate(b); !errors.Is(err, ErrCorruptBody) {
			t.Fatalf("got %v, want %v", err, ErrCorruptBody)
		}
	})

	t.Run("fewer frames than item_count with recomputed CRC", func(t *testing.T) {
		b := clone(valid)
		binary.LittleEndian.PutUint16(b[8:10], 3)
		recomputeCRC(b)
		if _, err := Validate(b); !errors.Is(err, ErrCorruptBody) {
			t.Fatalf("got %v, want %v", err, ErrCorruptBody)
		}
	})
}
