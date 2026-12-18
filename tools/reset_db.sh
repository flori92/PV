#!/usr/bin/env bash
# Recrée une base locale : tools/reset_db.sh <nom> ; utilise PGHOST, PGPORT, PGUSER.
set -euo pipefail
case "${1:-}" in
  pv_test|pv_dev) ;;
  *) echo "Seules les bases locales pv_test et pv_dev sont autorisées." >&2; exit 2 ;;
esac
case "${PGHOST:-}" in
  ""|localhost|127.0.0.1) ;;
  *) echo "PGHOST doit désigner le serveur local." >&2; exit 2 ;;
esac
unset PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGHOST=127.0.0.1
cd "$(dirname "$0")/.."
psql -qX -v ON_ERROR_STOP=1 -d postgres -c "drop database if exists $1 with (force)" -c "create database $1"
for f in tools/shim.sql supabase/migrations/*.sql; do psql -qX -v ON_ERROR_STOP=1 -d "$1" -f "$f"; done
