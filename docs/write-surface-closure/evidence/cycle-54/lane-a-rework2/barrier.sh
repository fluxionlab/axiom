#!/usr/bin/env bash
# The barrier of the SERIALIZABLE race in src/runtime/pg_transaction_protocol_test.mbt: what it lets through and what it catches.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-54/lane-a-rework2/barrier.sh <scratch dir>
# Each case edits one text of a clone of the working tree's HEAD plus the working tree's version of the test file, runs that one test
# natively and prints the line that failed. "slow start": the second dispatch begins a second late, which is what a busy machine does.
set -euo pipefail
export PATH="$HOME/.moon/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
T=src/runtime/pg_transaction_protocol_test.mbt; ROOT=$PWD; C=$1/barrier-clone
rm -rf "$C"; git clone -q --no-hardlinks "$ROOT" "$C"; bash scripts/ensure-deps.sh "$C" >/dev/null 2>&1; cd "$C"
run() { # name, then file/old/new triples
  local name=$1; shift; git checkout -q -- src; cp "$ROOT/$T" "$T"
  if [[ $name == *"as it was"* ]]; then git show 2b6bf46:$T >"$T"; fi
  python3 -I - "$@" <<'P'
import sys
a = sys.argv[1:]
for f, old, new in zip(a[::3], a[1::3], a[2::3]):
    s = open(f).read(); assert s.count(old) == 1, (f, old, s.count(old)); open(f, "w").write(s.replace(old, new))
P
  local t=$SECONDS o; o=$(moon test --target native src/runtime -f 'Controller.dispatch configurable isolation*' 2>&1) || true
  echo "$name | $(grep -o 'Total tests: .*' <<<"$o") | $((SECONDS - t)) s"
  grep -oE 'failed: src/[^ ]*[0-9]+:[0-9]+-[0-9]+:[0-9]+|FAILED: .{0,160}|unexpected error: .{0,120}' <<<"$o" | head -3 | sed 's/^/    /' || true
}
SLOW=("$T" 'group.spawn_bg(async fn() { run_doc("doc_b") })' 'group.spawn_bg(async fn() { @async.sleep(1000); run_doc("doc_b") })')
run "as it is"
run "slow start, the barrier as it was (2b6bf46)" "${SLOW[@]}"
run "slow start" "${SLOW[@]}"
run "the second dispatch cannot start before the first ends (one connection)" "$T" 'with_isolated_pg_db("c3_r1_retry", max_connections=10' 'with_isolated_pg_db("c3_r1_retry", max_connections=1'
run "SERIALIZABLE is not passed on to PostgreSQL" src/driver/pg_common.mbt '"BEGIN ISOLATION LEVEL SERIALIZABLE"' '"BEGIN ISOLATION LEVEL READ COMMITTED"'
run "40001 of PostgreSQL is not a conflict to retry" src/driver/pg_common.mbt 'Some("40001") | Some("40P01")' 'Some("40P01")'
cd "$ROOT"; rm -rf "$C"
