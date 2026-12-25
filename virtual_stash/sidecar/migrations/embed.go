package migrations

import _ "embed"

// InitSQL holds the idempotent PostgreSQL DDL for the virtual_stash schema.
//
//go:embed 001_init.sql
var InitSQL string
