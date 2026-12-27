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
FILTER='^INSERT\|^CREATE\|^ALTER\|^GRANT\|^REVOKE\|^SET\|^RESET\|^DO$\|^UPDATE\|^ expect_error\|^ ok \|^-----\|^(1 row)\|^ *$'
cd "$HERE"
for SUITE in ${SUITES:-rls_tests.sql rls_tests_phase3.sql rls_tests_phase4.sql rls_tests_phase5.sql rls_tests_phase6.sql rls_tests_phase7.sql rls_tests_cbt.sql rls_tests_stage2.sql rls_tests_stage3.sql rls_tests_stage2_post0022.sql rls_tests_stage3_post0022.sql rls_tests_restore.sql rls_tests_events.sql rls_tests_events_e2.sql rls_tests_events_e3.sql rls_tests_events_e4.sql rls_tests_events_e5.sql rls_tests_events_e6.sql rls_tests_events_e7.sql}; do
  DB=nursepoint_$(echo "$SUITE" | tr -c 'a-z0-9\n' '_')
  psql -qX -d postgres -c "create database $DB" >/dev/null
  psql -qX -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/local_supabase_stub.sql" >/dev/null
  echo "################ $SUITE ################"
  psql -qX -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/$SUITE" 2>&1 | grep -v "$FILTER" || true
done
