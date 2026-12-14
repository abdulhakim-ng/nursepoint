#!/usr/bin/env bash
# Runs the migrations + RLS tests on a throwaway local PostgreSQL (NOT Supabase). Needs PostgreSQL 15+ installed.
# Usage: sudo ./run_local_db_tests.sh   (must be root or the postgres user so the temp cluster can be created)
set -euo pipefail
PGBIN=$(ls -d /usr/lib/postgresql/*/bin | sort -V | tail -1)
DIR=$(mktemp -d); chown postgres "$DIR"; PORT=54329
HERE="$(cd "$(dirname "$0")" && pwd)"
su postgres -c "$PGBIN/initdb -D $DIR/data -A trust >/dev/null"
su postgres -c "$PGBIN/pg_ctl -D $DIR/data -o '-p $PORT -k $DIR' -l $DIR/log -w start >/dev/null"
trap 'su postgres -c "$PGBIN/pg_ctl -D $DIR/data -m immediate stop >/dev/null"; rm -rf "$DIR"' EXIT
export PGHOST=$DIR PGPORT=$PORT PGUSER=postgres
psql -qX -d postgres -c "create database nursepoint_test" >/dev/null
psql -qX -d nursepoint_test -v ON_ERROR_STOP=1 -f "$HERE/local_supabase_stub.sql" >/dev/null
psql -qX -d nursepoint_test -v ON_ERROR_STOP=1 -f "$HERE/rls_tests.sql" 2>&1 | grep -v "^INSERT\|^CREATE\|^ALTER\|^GRANT\|^REVOKE\|^SET\|^RESET\|^DO$" 
