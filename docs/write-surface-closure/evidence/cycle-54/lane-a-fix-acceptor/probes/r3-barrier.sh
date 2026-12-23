#!/usr/bin/env bash
# The acceptor's own cases of the barrier in src/runtime/pg_transaction_protocol_test.mbt. usage: bash r3-barrier.sh <clone of the revision, may be changed>
export PATH="$HOME/.moon/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
cd "$1" || exit 1; T=src/runtime/pg_transaction_protocol_test.mbt
run() { local name=$1 file=$2 old=$3 new=$4 t=$SECONDS o; git checkout -q -- src
  python3 -I - "$file" "$old" "$new" <<'P'
import sys
f, old, new = sys.argv[1:]; s = open(f).read()
if old: assert s.count(old) == 1, (old, s.count(old)); open(f, 'w').write(s.replace(old, new))
P
  o=$(moon test --target native src/runtime -f 'Controller.dispatch configurable isolation*' 2>&1)
  echo "$name | $(grep -o 'Total tests: .*' <<<"$o") | $((SECONDS - t)) s | load $(sysctl -n vm.loadavg)"
  grep -oE 'failed: src/[^ ]*[0-9]+:[0-9]+-[0-9]+:[0-9]+|FAILED: .{0,160}' <<<"$o" | head -2 | sed 's/^/    /'; }
A='group.spawn_bg(async fn() { run_doc("doc_a") })'; W='let _ = wctx.update_fact(
        "Shift",
        @storage.MatchExp::And('
run "the first dispatch begins 2.5 s late" $T "$A" 'group.spawn_bg(async fn() { @async.sleep(2500); run_doc("doc_a") })'
run "one of the two writes 1.5 s after the other may" $T "$W" "if doctor == \"doc_b\" { @async.sleep(1500) }
      $W"
run "one never reads" $T "$A" 'ignore(run_doc)'
run "REPEATABLE READ in place of SERIALIZABLE" src/driver/pg_common.mbt '"BEGIN ISOLATION LEVEL SERIALIZABLE"' '"BEGIN ISOLATION LEVEL REPEATABLE READ"'
for i in 1 2 3 4 5 6; do run "as it is, $i" $T '' ''; done
git checkout -q -- src
