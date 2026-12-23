#!/usr/bin/env bash
# The variants of lane-b-m06-rework and of its acceptor that still apply to the product code, against the changed test files.
# usage: older-variants.sh <repository> <commit> <empty directory to use>     (under the lock of the variants)
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3
E=docs/write-surface-closure/evidence/cycle-55
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
ln -s "$repo/node_modules" node_modules
python3 -I - > .git/w.py <<PY
import re
s = open('$E/lane-b-m06-rework/tests/variants.sh').read()
print(re.search(r"<<'PY'\n(.*?)\nPY\n", s, re.S).group(1))
PY
cp "$E/lane-b-m06-rework-acceptor/variants/own.py.txt" .git/o.py
R=src/runtime/business_transaction
BT="${R}_scope_kept_test.mbt ${R}_cancelled_test.mbt ${R}_running_dispatch_test.mbt ${R}_savepoint_scope_test.mbt"
try() { # script, variant, targets, files
  git checkout -q -- src
  python3 -I ".git/$1.py" "$2" > /dev/null 2>&1 || { echo "== $1:$2 does not apply"; return; }
  for t in $3; do
    perl -e 'alarm 600; exec @ARGV' moon test --target "$t" $4 > .git/out 2>&1
    echo "== $1:$2 $t: $(grep -aE '^Total|^Error|^Failed' .git/out | head -1)"
    grep -a '^\[fluxionlab.* failed' .git/out | sed -E 's/.*\("(.*)"\) failed.*/     ("\1") failed/' | sort | cut -c1-200
  done
}
for v in S1 S2 S3 S4 S5 D1 D2 D3 D4 D5 D6 D7; do try w $v "native js" "$BT"; done
for v in E1 E2 E3 E4; do try w $v "native js" src/action_context_kept_test.mbt; done
for v in Q1 Q2 Q3 Q4; do try w $v "native js" src/computations/sequence_reserve_transaction_test.mbt; done
for m in $(python3 -I .git/w.py list); do try w "M:$m" native src/action_context_kept_test.mbt; done
for v in $(python3 -I .git/o.py list | grep -E '^O([1-9]|10|11)-'); do try o "$v" "native js" "$BT"; done
for v in $(python3 -I .git/o.py list | grep -E '^O1[234]-'); do try o "$v" "native js" src/action_context_kept_test.mbt; done
for v in $(python3 -I .git/o.py list | grep -E '^O1[56]-'); do try o "$v" "native js" src/computations/sequence_reserve_transaction_test.mbt; done
