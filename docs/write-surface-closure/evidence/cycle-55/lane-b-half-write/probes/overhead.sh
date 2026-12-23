#!/usr/bin/env bash
# usage: overhead.sh <repository> <before> <after> <empty directory to use>
# Runs overhead_test.mbt.txt on both commits, in turn, with the test file of <after>.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 before=$2 after=$3 dir=$4
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$dir"
for c in before after; do
  git clone -q --shared "$repo" "$dir/$c"; (cd "$dir/$c" && git checkout -q "${!c}" && ln -s "$repo/node_modules" node_modules
  git -C "$repo" show "$after:src/write_takes_effect_whole_test.mbt" > src/write_takes_effect_whole_test.mbt
  python3 -I - <<'PY'
import re
p='src/write_takes_effect_whole_test.mbt'
t=open(p).read()
t=t.replace('  mut deepest : Int32\n','  mut deepest : Int32\n  mut marks : Int32\n').replace('    deepest: 0,\n','    deepest: 0,\n    marks: 0,\n')
for m in ('savepoint','release_savepoint','rollback_to_savepoint'):
    t,n=re.subn(r'(impl @driver\.TransactionConn for WtwTx with fn '+m+r'\([^)]*\) \{\n)',r'\1  self.stop.marks += 1\n',t); assert n==1,m
open(p,'w').write(t)
PY
  cp "$here/overhead_test.mbt.txt" src/zz_overhead_test.mbt)
done
for t in native js; do for c in before after before after; do
  echo "== $t $c ${!c}"; (cd "$dir/$c" && moon test --release --target $t src/zz_overhead_test.mbt 2>&1 | grep -a 'OVERHEAD\|^Total\|^Error')
done; done
