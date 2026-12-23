#!/usr/bin/env bash
# The new blocks and the changed one before the fix (a42cb0d7) and with it; the root file on the base of the task (e225a67);
# the nearest test there was, on a42cb0d7.     usage: proofs.sh <repository> <empty directory to use>
# The tests of src are those of 8ee1e25e. Those of src/runtime are those of f61c84dd: the white-box file reads a private field since
# f70e0254, and would not compile on a42cb0d7.
export LC_ALL=C
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 dir=$2; mkdir -p "$dir"
calm() { while [ "$(zprint pfstatepl | awk 'END{print $7}')" -gt 6000 ]; do sleep 5; done; }
short() { grep -aoE '\("[^"]*"\) failed|^Total.*|^ESCAPE-PROOF.*|Error: \[[0-9]+\]' | sort -u; }
at() { git clone -q --shared "$repo" "$dir/$1" && (cd "$dir/$1" && git checkout -q "$2" && ln -s "$repo/node_modules" node_modules); }
at fix 8ee1e25e; at fix-runtime f61c84dd; at base e225a67; at old a42cb0d7
for ref in a42cb0d7 HEAD; do for t in native js; do
  while IFS='|' read -r pkg filter; do
    calm
    from=fix; [ "$pkg" = src ] || from=fix-runtime
    echo "== escape-proof.sh --target $t $pkg $ref '$filter'     (HEAD is $(git -C "$dir/$from" rev-parse --short=8 HEAD))"
    (cd "$dir/$from" && bash scripts/escape-proof.sh --target $t "$pkg" $ref "$filter" 2>&1 < /dev/null | short)
  done <<'L'
src|a write*
src|*nothing is left of a failed write*
src/runtime|a computation's write*
L
done; done
# `schedule_timer` had another signature on e225a67: the one block that calls it is left out there.
python3 -I - "$dir/fix/src/write_takes_effect_whole_test.mbt" "$dir/base/src/write_takes_effect_whole_test.mbt" <<'P'
import sys
parts = open(sys.argv[1]).read().split('///|\n')
kept = [p for p in parts if 'two savepoints of one name are never open' not in p]
assert len(parts) - len(kept) == 1
open(sys.argv[2], 'w').write('///|\n'.join(kept))
P
for t in native js; do
  calm; echo "== e225a67 $t src/write_takes_effect_whole_test.mbt"
  (cd "$dir/base" && moon test --target $t src/write_takes_effect_whole_test.mbt 2>&1 | grep -aA9 'failed:\|^Total' | cut -c1-420)
  calm; echo "== nearest: a42cb0d7 $t src/computation_write_events_test.mbt"
  (cd "$dir/old" && moon test --target $t src/computation_write_events_test.mbt 2>&1 | short)
done
