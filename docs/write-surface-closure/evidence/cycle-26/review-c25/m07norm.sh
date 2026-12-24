#!/usr/bin/env bash
# Trial of the M-07 (2) normalisation on non-test, non-internal source: apply the given rules to every such
# file that differs from e225a67, drop `_cap : @kernel.Cap,` parameter lines, moon fmt, byte-compare with e225a67.
# usage: m07norm.sh <tree> <label> <rule.py>...
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
E=/private/tmp/claude-501/s/189661908435/scratchpad/review-c25
T=$1; LBL=$2; shift 2
S=$E/norm_$LBL; rm -rf "$S"; cp -R "$T" "$S"; cd "$S"
L=$(find src -name '*.mbt' ! -name '*_test.mbt' ! -name '*_wbtest.mbt' ! -path 'src/internal/*' -type f | sort | while read f; do [ -f "$E/e225/$f" ] && cmp -s "$f" "$E/e225/$f" && continue; echo "$f"; done)
echo "non-test non-internal files changed or added since e225a67: $(echo "$L" | grep -c .)"
for r in "$@"; do python3 -I "$r" $L; done
python3 -I - $L <<'PY'
import sys,re
for p in sys.argv[1:]:
    s=open(p).read(); t=re.sub(r'\n[ \t]*_cap : @kernel\.Cap,[ \t]*(?=\n)','',s)
    if t!=s: open(p,'w').write(t)
PY
moon fmt >/dev/null 2>&1; echo "moon fmt exit=$?"
same=0; differ=0; new=0
for f in $L; do
  if [ ! -f "$E/e225/$f" ]; then echo "NEW $f"; new=$((new+1)); continue; fi
  if cmp -s "$f" "$E/e225/$f"; then same=$((same+1)); else echo "DIFFERS $f ($(diff "$E/e225/$f" "$f" | grep -c '^[<>]') changed lines)"; differ=$((differ+1)); fi
done
echo "identical: $same; differ: $differ; new: $new"
