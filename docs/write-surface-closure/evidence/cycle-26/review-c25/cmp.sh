#!/usr/bin/env bash
# usage: cmp.sh <tree> <label> <reverse.py>...   applies reverse scripts in order to every test/.mbt.md file
# changed or added since e225a67 (extracted at $E/e225), moon fmt, then byte-compares with e225a67.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
E=/private/tmp/claude-501/s/189661908435/scratchpad/review-c25
T=$1; LBL=$2; shift 2
S=$E/cmp_$LBL; rm -rf "$S"; cp -R "$T" "$S"; cd "$S"
L=$(find src README.mbt.md \( -name '*_test.mbt' -o -name '*_wbtest.mbt' -o -name '*.mbt.md' \) -type f | sort | while read f; do [ -f "$E/e225/$f" ] && cmp -s "$f" "$E/e225/$f" && continue; echo "$f"; done)
echo "files changed or added since e225a67: $(echo "$L" | grep -c .)"
for r in "$@"; do python3 -I "$r" $L; done
moon fmt >/dev/null 2>&1; echo "moon fmt exit=$?"
same=0; differ=0; new=0
for f in $L; do
  if [ ! -f "$E/e225/$f" ]; then echo "NEW $f"; new=$((new+1)); continue; fi
  if cmp -s "$f" "$E/e225/$f"; then same=$((same+1)); else echo "DIFFERS $f"; differ=$((differ+1)); diff -U0 "$E/e225/$f" "$f" | grep '^@@' | head -12; fi
done
echo "identical: $same; differ: $differ; new: $new"
