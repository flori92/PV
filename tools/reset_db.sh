#!/usr/bin/env bash
# Recrée une base locale : tools/reset_db.sh <nom> ; utilise PGHOST, PGPORT, PGUSER.
set -euo pipefail
cd "$(dirname "$0")/.."
psql -qX -v ON_ERROR_STOP=1 -d postgres -c "drop database if exists $1 with (force)" -c "create database $1"
for f in tools/shim.sql supabase/migrations/*.sql; do psql -qX -v ON_ERROR_STOP=1 -d "$1" -f "$f"; done
