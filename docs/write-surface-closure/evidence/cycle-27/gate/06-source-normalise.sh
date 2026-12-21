#!/usr/bin/env bash
# One-off self-check: the non-test source changes of this step are mechanical gating. Exports <before> and <after>,
# normalises every non-test, non-internal .mbt file changed between them with 05-reverse.py rules 1-2 (rule 3 only
# touches the three root test files) and by dropping `_cap : @kernel.Cap,` parameter lines, runs `moon fmt` in both
# trees, then prints the remaining diff of each file.
# Usage (repository root): bash 06-source-normalise.sh <before> <after> <scratch-dir>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
B=$1; A=$2; S=$3; G=$PWD/docs/write-surface-closure/evidence/cycle-27/gate
rm -rf "$S"; mkdir -p "$S/b" "$S/a"
git archive "$B" | tar -x -C "$S/b"; git archive "$A" | tar -x -C "$S/a"
L=$(git diff --name-only "$B" "$A" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/internal/**')
echo "# $(git rev-parse --short $B) -> $(git rev-parse --short $A): non-test non-internal .mbt files changed: $(echo "$L" | grep -c .)"
for d in b a; do (cd "$S/$d" && python3 -I "$G/05-reverse.py" $L && python3 -I - $L <<'PY'
import sys, re
for p in sys.argv[1:]:
    s = open(p).read(); t = re.sub(r'\n[ \t]*_cap : @kernel\.Cap,[ \t]*(?=\n)', '', s)
    if t != s: open(p, 'w').write(t)
PY
moon fmt >/dev/null 2>&1); done
same=0
for f in $L; do
  if cmp -s "$S/b/$f" "$S/a/$f"; then same=$((same+1)); else echo "== DIFFERS $f"; diff "$S/b/$f" "$S/a/$f"; fi
done
echo "identical after normalisation: $same of $(echo "$L" | grep -c .)"
