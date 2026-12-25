package store

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"time"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/envelope"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/proto"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/migrations"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	poolMaxConnLifetime = 30 * time.Minute
	poolMaxConnIdleTime = 5 * time.Minute
	poolHealthCheckFreq = 30 * time.Second
)

// ErrVersionConflict indicates an optimistic concurrency check failure on virtual_stash.owners.
var ErrVersionConflict = errors.New("owner version conflict")

// CommitSwapParams contains validated inputs for an atomic COMMIT_SWAP transaction.
type CommitSwapParams struct {
	Key                  proto.OwnerKey
	ExpectedOwnerVersion uint64
	WritePageNo          uint8
	WritePayload         []byte
	WriteEnvelope        envelope.Metadata
	TargetPageNo         uint8
	GSID                 string
}

// CommitSwapResult holds the new owner version and optional target page payload.
type CommitSwapResult struct {
	NewOwnerVersion uint64
	TargetPayload   []byte
}

// Store provides transactional PostgreSQL persistence for virtual_stash.
type Store struct {
	pool        *pgxpool.Pool
	historyKeep int
}

// New initializes a pgxpool connection pool and verifies connectivity.
func New(ctx context.Context, databaseURL string, maxPoolConns int32, historyKeep int) (*Store, error) {
	poolCfg, err := pgxpool.ParseConfig(databaseURL)
	if err != nil {
		return nil, fmt.Errorf("parse database url: %w", err)
	}
	poolCfg.MaxConns = maxPoolConns
	poolCfg.MaxConnLifetime = poolMaxConnLifetime
	poolCfg.MaxConnIdleTime = poolMaxConnIdleTime
	poolCfg.HealthCheckPeriod = poolHealthCheckFreq

	pool, err := pgxpool.NewWithConfig(ctx, poolCfg)
	if err != nil {
		return nil, fmt.Errorf("create pgx pool: %w", err)
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("ping postgres: %w", err)
	}

	return &Store{
		pool:        pool,
		historyKeep: historyKeep,
	}, nil
}

// Close shuts down the underlying PostgreSQL connection pool.
func (s *Store) Close() {
	if s.pool != nil {
		s.pool.Close()
	}
}

// Pool exposes the underlying pgxpool for test inspection.
func (s *Store) Pool() *pgxpool.Pool {
	return s.pool
}

// Migrate applies the idempotent virtual_stash schema DDL.
func (s *Store) Migrate(ctx context.Context) error {
	if _, err := s.pool.Exec(ctx, migrations.InitSQL); err != nil {
		return fmt.Errorf("apply virtual_stash migration: %w", err)
	}
	return nil
}

// Ping verifies database availability via SELECT 1.
func (s *Store) Ping(ctx context.Context) error {
	var one int
	if err := s.pool.QueryRow(ctx, "SELECT 1").Scan(&one); err != nil {
		return fmt.Errorf("health check query failed: %w", err)
	}
	return nil
}

// LoadMeta returns the current owner_version, or 0 if no row exists (without inserting an empty row).
func (s *Store) LoadMeta(ctx context.Context, key proto.OwnerKey) (uint64, error) {
	var ownerVer int64
	err := s.pool.QueryRow(ctx, `
		SELECT owner_version
		FROM virtual_stash.owners
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3
	`, key.Account, key.CharName, key.ModeScope).Scan(&ownerVer)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, fmt.Errorf("load meta: %w", err)
	}
	if ownerVer < 0 {
		return 0, fmt.Errorf("corrupt negative owner_version: %d", ownerVer)
	}
	return uint64(ownerVer), nil
}

// GetPage reads owner_version and page payload in one consistent query.
// Missing owner returns (0, nil, nil); missing page returns (owner_version, nil, nil).
func (s *Store) GetPage(ctx context.Context, key proto.OwnerKey, pageNo uint8) (uint64, []byte, error) {
	var ownerVer int64
	var payload []byte
	err := s.pool.QueryRow(ctx, `
		SELECT o.owner_version, p.payload
		FROM virtual_stash.owners o
		LEFT JOIN virtual_stash.pages p
		  ON p.account = o.account
		 AND p.char_name = o.char_name
		 AND p.mode_scope = o.mode_scope
		 AND p.page_no = $4
		WHERE o.account = $1
		  AND o.char_name = $2
		  AND o.mode_scope = $3
	`, key.Account, key.CharName, key.ModeScope, int16(pageNo)).Scan(&ownerVer, &payload)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil, nil
	}
	if err != nil {
		return 0, nil, fmt.Errorf("get page %d: %w", pageNo, err)
	}
	if ownerVer < 0 {
		return 0, nil, fmt.Errorf("corrupt negative owner_version: %d", ownerVer)
	}
	return uint64(ownerVer), payload, nil
}

// CommitSwap atomically validates/advances owner_version, writes write_page_no with pre-change history,
// and optionally reads target_page_no in a single PostgreSQL transaction.
func (s *Store) CommitSwap(ctx context.Context, params CommitSwapParams) (CommitSwapResult, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return CommitSwapResult{}, fmt.Errorf("begin commit_swap tx: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	newOwnerVer, err := advanceOwnerVersion(ctx, tx, params.Key, params.ExpectedOwnerVersion)
	if err != nil {
		return CommitSwapResult{}, err
	}

	if params.WritePageNo >= proto.MinExtPage {
		if err := s.writePageWithHistory(ctx, tx, params); err != nil {
			return CommitSwapResult{}, err
		}
	}

	var targetPayload []byte
	if params.TargetPageNo >= proto.MinExtPage {
		targetPayload, err = selectPagePayload(ctx, tx, params.Key, params.TargetPageNo)
		if err != nil {
			return CommitSwapResult{}, err
		}
	}

	if err := tx.Commit(ctx); err != nil {
		return CommitSwapResult{}, fmt.Errorf("commit commit_swap tx: %w", err)
	}

	return CommitSwapResult{
		NewOwnerVersion: newOwnerVer,
		TargetPayload:   targetPayload,
	}, nil
}

// ArchiveHC atomically moves all active pages of an owner into hc_archive and deletes the owner row.
// Returns empty string if no active owner row exists.
func (s *Store) ArchiveHC(ctx context.Context, key proto.OwnerKey, gsID string) (string, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return "", fmt.Errorf("begin archive_hc tx: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var ownerVer int64
	err = tx.QueryRow(ctx, `
		SELECT owner_version
		FROM virtual_stash.owners
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3
		FOR UPDATE
	`, key.Account, key.CharName, key.ModeScope).Scan(&ownerVer)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	if err != nil {
		return "", fmt.Errorf("lock owner for archive_hc: %w", err)
	}

	archiveID, err := newUUIDv4()
	if err != nil {
		return "", fmt.Errorf("generate archive_id: %w", err)
	}

	if _, err := tx.Exec(ctx, `
		INSERT INTO virtual_stash.hc_archive (
			archive_id, account, char_name, mode_scope,
			page_no, owner_version, payload, payload_crc32,
			item_count, archived_at, archived_by_gs
		)
		SELECT
			$1::uuid, p.account, p.char_name, p.mode_scope,
			p.page_no, $5, p.payload, p.payload_crc32,
			p.item_count, now(), $6
		FROM virtual_stash.pages p
		WHERE p.account = $2 AND p.char_name = $3 AND p.mode_scope = $4
	`, archiveID, key.Account, key.CharName, key.ModeScope, ownerVer, gsID); err != nil {
		return "", fmt.Errorf("copy pages to hc_archive: %w", err)
	}

	if _, err := tx.Exec(ctx, `
		DELETE FROM virtual_stash.owners
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3
	`, key.Account, key.CharName, key.ModeScope); err != nil {
		return "", fmt.Errorf("delete archived owner: %w", err)
	}

	if err := tx.Commit(ctx); err != nil {
		return "", fmt.Errorf("commit archive_hc tx: %w", err)
	}
	return archiveID, nil
}

func advanceOwnerVersion(ctx context.Context, tx pgx.Tx, key proto.OwnerKey, expectedVer uint64) (uint64, error) {
	if expectedVer == 0 {
		var insertedVer int64
		err := tx.QueryRow(ctx, `
			INSERT INTO virtual_stash.owners (account, char_name, mode_scope, owner_version, updated_at)
			VALUES ($1, $2, $3, 1, now())
			ON CONFLICT (account, char_name, mode_scope) DO NOTHING
			RETURNING owner_version
		`, key.Account, key.CharName, key.ModeScope).Scan(&insertedVer)
		if errors.Is(err, pgx.ErrNoRows) {
			return 0, ErrVersionConflict
		}
		if err != nil {
			return 0, fmt.Errorf("insert initial owner: %w", err)
		}
		return uint64(insertedVer), nil
	}

	var currentVer int64
	err := tx.QueryRow(ctx, `
		SELECT owner_version
		FROM virtual_stash.owners
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3
		FOR UPDATE
	`, key.Account, key.CharName, key.ModeScope).Scan(&currentVer)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, ErrVersionConflict
	}
	if err != nil {
		return 0, fmt.Errorf("lock owner: %w", err)
	}
	if currentVer < 0 || uint64(currentVer) != expectedVer {
		return 0, ErrVersionConflict
	}

	var updatedVer int64
	err = tx.QueryRow(ctx, `
		UPDATE virtual_stash.owners
		SET owner_version = owner_version + 1, updated_at = now()
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3
		RETURNING owner_version
	`, key.Account, key.CharName, key.ModeScope).Scan(&updatedVer)
	if err != nil {
		return 0, fmt.Errorf("increment owner_version: %w", err)
	}
	return uint64(updatedVer), nil
}

func (s *Store) writePageWithHistory(ctx context.Context, tx pgx.Tx, params CommitSwapParams) error {
	newCRC := int32(params.WriteEnvelope.CRC32)

	var (
		oldPayload   []byte
		oldCRC       int32
		oldItemCount int16
		oldPageVer   int64
	)
	err := tx.QueryRow(ctx, `
		SELECT payload, payload_crc32, item_count, page_version
		FROM virtual_stash.pages
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3 AND page_no = $4
		FOR UPDATE
	`, params.Key.Account, params.Key.CharName, params.Key.ModeScope, int16(params.WritePageNo)).
		Scan(&oldPayload, &oldCRC, &oldItemCount, &oldPageVer)

	if err == nil {
		if oldCRC != newCRC && s.historyKeep > 0 {
			if _, err := tx.Exec(ctx, `
				INSERT INTO virtual_stash.page_history (
					account, char_name, mode_scope, page_no,
					page_version, owner_version, payload, payload_crc32,
					item_count, captured_at, captured_by_gs
				)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, now(), $10)
			`, params.Key.Account, params.Key.CharName, params.Key.ModeScope, int16(params.WritePageNo),
				oldPageVer, int64(params.ExpectedOwnerVersion), oldPayload, oldCRC, oldItemCount, params.GSID); err != nil {
				return fmt.Errorf("insert page_history: %w", err)
			}

			if _, err := tx.Exec(ctx, `
				DELETE FROM virtual_stash.page_history
				WHERE account = $1 AND char_name = $2 AND mode_scope = $3 AND page_no = $4
				  AND history_id NOT IN (
					SELECT history_id
					FROM virtual_stash.page_history
					WHERE account = $1 AND char_name = $2 AND mode_scope = $3 AND page_no = $4
					ORDER BY history_id DESC
					LIMIT $5
				  )
			`, params.Key.Account, params.Key.CharName, params.Key.ModeScope, int16(params.WritePageNo), s.historyKeep); err != nil {
				return fmt.Errorf("prune page_history: %w", err)
			}
		}
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("query existing page: %w", err)
	}

	if _, err := tx.Exec(ctx, `
		INSERT INTO virtual_stash.pages (
			account, char_name, mode_scope, page_no,
			payload, payload_crc32, item_count, page_version,
			updated_at, updated_by_gs
		)
		VALUES ($1, $2, $3, $4, $5, $6, $7, 1, now(), $8)
		ON CONFLICT (account, char_name, mode_scope, page_no)
		DO UPDATE SET
			payload = EXCLUDED.payload,
			payload_crc32 = EXCLUDED.payload_crc32,
			item_count = EXCLUDED.item_count,
			page_version = virtual_stash.pages.page_version + 1,
			updated_at = now(),
			updated_by_gs = EXCLUDED.updated_by_gs
	`, params.Key.Account, params.Key.CharName, params.Key.ModeScope, int16(params.WritePageNo),
		params.WritePayload, newCRC, int16(params.WriteEnvelope.ItemCount), params.GSID); err != nil {
		return fmt.Errorf("upsert page: %w", err)
	}

	return nil
}

func selectPagePayload(ctx context.Context, tx pgx.Tx, key proto.OwnerKey, pageNo uint8) ([]byte, error) {
	var payload []byte
	err := tx.QueryRow(ctx, `
		SELECT payload
		FROM virtual_stash.pages
		WHERE account = $1 AND char_name = $2 AND mode_scope = $3 AND page_no = $4
	`, key.Account, key.CharName, key.ModeScope, int16(pageNo)).Scan(&payload)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("read target page %d: %w", pageNo, err)
	}
	return payload, nil
}

func newUUIDv4() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	b[6] = (b[6] & 0x0F) | 0x40
	b[8] = (b[8] & 0x3F) | 0x80
	return fmt.Sprintf("%08x-%04x-%04x-%04x-%012x",
		b[0:4], b[4:6], b[6:8], b[8:10], b[10:16]), nil
}
