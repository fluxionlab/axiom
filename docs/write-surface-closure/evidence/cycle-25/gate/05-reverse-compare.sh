#!/usr/bin/env bash
# One-off: contract 3 class B for M-03 step 1. Copies the working tree to a scratch directory, applies
# 05-reverse.py to every test file and executable document changed since the baseline e225a67,
# runs `moon fmt` there, and compares each file byte for byte with its baseline version.
# Usage (repository root): bash 05-reverse-compare.sh <scratch-dir>
set -o pipefail
S=$1; G=docs/write-surface-closure/evidence/cycle-25/gate
rm -rf "$S"; mkdir -p "$S"
rsync -a --exclude _build --exclude node_modules --exclude .git ./ "$S"/
echo "# working tree of $(git rev-parse --short HEAD) copied to scratch"
L=$(git diff --name-only e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'; git ls-files -o --exclude-standard -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**')
echo "files changed or added since e225a67: $(echo "$L" | grep -c .)"
(cd "$S" && python3 -I "$OLDPWD/$G/05-reverse.py" $L && moon fmt >/dev/null 2>&1; echo "moon fmt exit=$?")
same=0; differ=0; new=0
for f in $L; do
  if ! git cat-file -e e225a67:"$f" 2>/dev/null; then echo "NEW $f"; new=$((new+1)); continue; fi
  if git show e225a67:"$f" | cmp -s - "$S/$f"; then same=$((same+1)); else echo "DIFFERS $f"; differ=$((differ+1)); fi
done
echo "identical: $same; differ: $differ; new: $new"
echo "## remaining hunks of the differing files (new-side line ranges are in the HEAD-reversed file; old side is the baseline)"
for f in $L; do git cat-file -e e225a67:"$f" 2>/dev/null || continue
  git show e225a67:"$f" | cmp -s - "$S/$f" && continue
  echo "== $f"; git show e225a67:"$f" | diff -U0 - "$S/$f" | grep '^@@'
done
