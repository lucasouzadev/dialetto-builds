#!/usr/bin/env bash
# Throwaway local PostgreSQL on the runner: replays the migrations, runs the
# SQL tests and the race scripts from the private source (cwd = source root).
# Synthetic data only, no network, nothing leaves the runner. Output is quiet:
# one line per failing FILE and the totals; VERBOSE=1 prints the full logs.
# Usage: quality-db-tests.sh
set -uo pipefail
PGBIN="$(find /usr/lib/postgresql -mindepth 2 -maxdepth 2 -type d -name bin 2>/dev/null | sort -V | tail -1)"
[ -n "$PGBIN" ] || { echo "::error title=postgres::no PostgreSQL binaries on the runner"; exit 2; }
export PATH="$PGBIN:$PATH"
BASE="$(mktemp -d)"; mkdir -p "$BASE/sock"
export PGHOST=127.0.0.1 PGPORT=54329 PGUSER=postgres
# shellcheck disable=SC2329 # Called by the EXIT trap.
cleanup() { pg_ctl -D "$BASE/data" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$BASE"; }
trap cleanup EXIT
run() { # run <label> <cmd...>: quiet unless VERBOSE=1
  local label="$1"; shift; local log; log="$(mktemp)"
  if "$@" >"$log" 2>&1; then echo "PASS  $label"; rm -f "$log"; return 0; fi
  echo "::error title=$label::failed"
  if [ "${VERBOSE:-}" = 1 ]; then cat "$log"; else grep -E '^FALHOU ' "$log" | cut -c1-160 | head -40; echo "(details withheld: this log is public.)"; fi
  rm -f "$log"; return 1
}
initdb -D "$BASE/data" -A trust -U postgres >/dev/null 2>&1 || { echo "::error title=postgres::initdb failed"; exit 2; }
pg_ctl -D "$BASE/data" -o "-p $PGPORT -c listen_addresses=127.0.0.1 -c unix_socket_directories=$BASE/sock -c fsync=off" -l "$BASE/log" -w start >/dev/null 2>&1 || { echo "::error title=postgres::start failed"; exit 2; }
# replay.sh registers an empty pg_net only if this directory is writable.
sudo chmod -R a+w "$(pg_config --sharedir)/extension" 2>/dev/null || true
rc=0
run "replay migrations" bash supabase/concurrency-tests/replay.sh dialetto_test || exit 1
run "sql tests" bash supabase/concurrency-tests/run-sql-tests.sh dialetto_test supabase/tests/*.test.sql || rc=1
for s in run-races race-release-cds race-release-cd-lapse race-release-cd-stream run-lyrics-v2-tests check-audio-upload-needs-track-file; do
  run "$s" bash "supabase/concurrency-tests/$s.sh" dialetto_test || rc=1
done
exit "$rc"
