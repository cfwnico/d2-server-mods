CREATE SCHEMA IF NOT EXISTS virtual_stash;

-- 1. 角色级全局单调版本号围栏表（每角色每模式隔离域 1 行）
CREATE TABLE IF NOT EXISTS virtual_stash.owners (
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    owner_version  BIGINT      NOT NULL DEFAULT 1,
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (account, char_name, mode_scope)
);

-- 2. 按页独立存储表（page_no >= 2，第 1 页基础页仅存于原生 .d2s）
CREATE TABLE IF NOT EXISTS virtual_stash.pages (
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    page_no        SMALLINT    NOT NULL CHECK (page_no BETWEEN 2 AND 50),
    payload        BYTEA       NOT NULL,
    payload_crc32  INTEGER     NOT NULL,
    item_count     SMALLINT    NOT NULL CHECK (item_count BETWEEN 0 AND 48),
    page_version   BIGINT      NOT NULL DEFAULT 1,
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by_gs  TEXT        NOT NULL,
    PRIMARY KEY (account, char_name, mode_scope, page_no),
    FOREIGN KEY (account, char_name, mode_scope)
        REFERENCES virtual_stash.owners(account, char_name, mode_scope)
        ON DELETE CASCADE
);

-- 3. 变更前历史快照表（每页滚动保留最近 10 个变更前版本）
CREATE TABLE IF NOT EXISTS virtual_stash.page_history (
    history_id     BIGSERIAL   PRIMARY KEY,
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    page_no        SMALLINT    NOT NULL,
    page_version   BIGINT      NOT NULL,
    owner_version  BIGINT      NOT NULL,
    payload        BYTEA       NOT NULL,
    payload_crc32  INTEGER     NOT NULL,
    item_count     SMALLINT    NOT NULL,
    captured_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    captured_by_gs TEXT        NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_page_history_lookup
    ON virtual_stash.page_history (account, char_name, mode_scope, page_no, history_id DESC);

-- 4. 硬核阵亡长期只读归档表（阵亡瞬间从 owners/pages 原子迁入）
CREATE TABLE IF NOT EXISTS virtual_stash.hc_archive (
    archive_id     UUID        NOT NULL,
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    page_no        SMALLINT    NOT NULL,
    owner_version  BIGINT      NOT NULL,
    payload        BYTEA       NOT NULL,
    payload_crc32  INTEGER     NOT NULL,
    item_count     SMALLINT    NOT NULL,
    archived_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    archived_by_gs TEXT        NOT NULL,
    PRIMARY KEY (archive_id, page_no)
);

CREATE INDEX IF NOT EXISTS idx_hc_archive_owner
    ON virtual_stash.hc_archive (account, char_name, mode_scope, archived_at DESC);
