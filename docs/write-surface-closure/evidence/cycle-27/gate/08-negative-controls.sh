#!/usr/bin/env bash
# One-off self-check of 05-reverse.py's discrimination on <rev>. Two mutations, each on a fresh export:
#  (a) one changed test file gets an extra edit outside the reverse notation (its first literal nL -> (n+1)L);
#  (b) the rules run in the wrong order (rule 2 before rule 1), which leaves accessor calls as `.storage()`.
# Each prints the number of files that differ from e225a67 after reversal (the positive run gives 3: README and the
# two M-01 class-2 files).
# Usage (repository root): bash 08-negative-controls.sh <rev> <scratch-dir>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$1; S=$2; G=$PWD/docs/write-surface-closure/evidence/cycle-27/gate
L=$(git diff --name-only e225a67 "$R" -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**')
count() { local d=$1 n=0; for f in $L; do git cat-file -e e225a67:"$f" 2>/dev/null || continue
  git show e225a67:"$f" | cmp -s - "$d/$f" || { n=$((n+1)); echo "  DIFFERS $f"; }; done; echo "  differ: $n"; }
echo "## (a) extra edit (the first integer literal nL -> (n+1)L) in the first changed test file that calls the accessor"
rm -rf "$S/a"; mkdir -p "$S/a"; git archive "$R" | tar -x -C "$S/a"
F=$(cd "$S/a" && for f in $L; do grep -l 'storage(@kernel.Cap::mint())' "$f" 2>/dev/null; done | grep -v README | head -1)
echo "  mutated file: $F"
perl -0pi -e 's/\b(\d+)L\b/($1+1)."L"/e' "$S/a/$F"
(cd "$S/a" && python3 -I "$G/05-reverse.py" $L && moon fmt >/dev/null 2>&1); count "$S/a"
echo "## (b) rule 2 before rule 1"
rm -rf "$S/b"; mkdir -p "$S/b"; git archive "$R" | tar -x -C "$S/b"
cat > "$S/rev_wrong_order.py" <<'PY'
import re, sys
FACADE = {'src/facade_test.mbt', 'src/mesh_reference_archetype_test.mbt', 'src/v2_routing_realtime_hierarchy_e2e_test.mbt'}
for p in sys.argv[1:]:
    s = open(p).read()
    t = re.sub(r'@kernel\.Cap::mint\(\),\s*', '', s); t = re.sub(r'@kernel\.Cap::mint\(\)', '', t)
    t = re.sub(r'\.storage\(\s*@kernel\.Cap::mint\(\),?\s*\)', '.storage', t)
    if p in FACADE: t = t.replace('@driver.with_transaction(', '@axiom.with_transaction(')
    if t != s: open(p, 'w').write(t)
PY
(cd "$S/b" && python3 -I "$S/rev_wrong_order.py" $L && moon fmt >/dev/null 2>&1); count "$S/b" | tail -1
