#!/usr/bin/env bash
# Runs the Edge Function handlers (supabase/functions/_shared/handlers.ts) against a throwaway local PostgreSQL (NOT Supabase)
# with the real migrations, and a FAKE in-memory Paystack (NOT Paystack test mode, NOT live mode).
# Needs: PostgreSQL 15+, Node 22.6+ (uses --experimental-strip-types). Run as root.
set -euo pipefail
PGBIN=$(ls -d /usr/lib/postgresql/*/bin | sort -V | tail -1)
DIR=$(mktemp -d); chown postgres "$DIR"; PORT=54331
HERE="$(cd "$(dirname "$0")" && pwd)"
su postgres -c "$PGBIN/initdb -D $DIR/data -A trust >/dev/null"
su postgres -c "$PGBIN/pg_ctl -D $DIR/data -o '-p $PORT -k $DIR' -l $DIR/log -w start >/dev/null"
trap 'su postgres -c "$PGBIN/pg_ctl -D $DIR/data -m immediate stop >/dev/null"; rm -rf "$DIR"' EXIT
export PGHOST=$DIR PGPORT=$PORT PGUSER=postgres PGDATABASE=nursepoint_fn
psql -qX -d postgres -c "create database nursepoint_fn" >/dev/null
psql -qX -v ON_ERROR_STOP=1 -f "$HERE/local_supabase_stub.sql" >/dev/null
( cd "$HERE" && psql -qX -v ON_ERROR_STOP=1 -f "$HERE/functions/setup.sql" >/dev/null )
cd "$HERE/functions" && node --experimental-strip-types --no-warnings test_functions.mjs
