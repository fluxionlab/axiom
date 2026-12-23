#!/usr/bin/env bash
# The two added rows, native, SQLite, in a clone of f921c81e. As it is; then with the owner of each position replaced by another computation's.
# Last, as it is but with the counter seeded from the rows there are (initialize_from).
# usage (repository root): probe.sh <scratch dir>, under the lock of the variants
set -uo pipefail
A=$(cd "$(dirname "$0")" && pwd); T=$1/clone; rm -rf "$T"; mkdir -p "$T"; git archive f921c81e | tar -x -C "$T"; cd "$T" || exit 2
[ -d "$OLDPWD/.mooncakes" ] && cp -R "$OLDPWD/.mooncakes" .
python3 -B "$A/probe.py" "$T"
run() { echo "## $1"; moon test --target native src/computations/sequence_reserve_transaction_test.mbt --filter 'acceptor probe*' 2>&1 | grep -vE '^Warning|^ |^$|^[0-9]+ |│|╭|╰|─' | cut -c1-400 | tail -25; }
run 'as it is'
f=src/computations/scoped_sequence.mbt; cp $f keep
for l in 2353 2415; do
  sed "${l}s/Some(owner)/Some({ id: owner.id, target: Global(\"x\") })/" keep > $f; cmp -s keep $f && echo 'not applied'
  run "line $l gives another target to the context"
done
cp keep $f
sed -i '' 's/ScopedSequenceSpec::new(name="reserved", scope=\[/ScopedSequenceSpec::new(name="reserved", initialize_from=Some(@core.ScopedSequenceInitializer::new(record_name="Row", value_path="no", match_exp=Some(@core.BoolExp::atom("shop", @core.MatchOp::Eq(Json::string("a")))))), scope=[/' src/computations/sequence_reserve_transaction_test.mbt
run 'the counter is seeded from the rows there are'
