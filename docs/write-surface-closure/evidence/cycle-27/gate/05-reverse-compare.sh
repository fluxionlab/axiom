#!/usr/bin/env bash
# One-off: contract 3 class B after M-03 step 2. Exports <rev> with `git archive` into a scratch directory, applies
# 05-reverse.py (rules 1-3 of design contract 3 class B, in order) to every test file and executable document
# changed or added since the baseline e225a67, runs `moon fmt` there, and compares each file byte for byte with its
# baseline version. Also prints: the injectivity precondition of rule 1 (occurrences of `.storage(` in the baseline's
# tests and executable documents), the README's remaining diff, and whether the two M-01 class-2 files reverse to the
# same bytes as the step-1 reverse of the step-1 commit 254b1e4.
# Usage (repository root): bash 05-reverse-compare.sh <rev> <scratch-dir>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$1; S=$2; G=$PWD/docs/write-surface-closure/evidence/cycle-27/gate
rm -rf "$S"; mkdir -p "$S/tree" "$S/step1"
git archive "$R" | tar -x -C "$S/tree"
git archive 254b1e4 | tar -x -C "$S/step1"
echo "# rev $(git rev-parse --short $R) exported to scratch"
echo "## injectivity of rule 1: occurrences of '.storage(' in e225a67's tests and executable documents"
git grep -c -F '.storage(' e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | awk -F: '{n+=$NF} END {print "occurrences: " n+0}'
echo "## rule 3 scope: baseline files using @axiom.with_transaction( and whether they also use @driver.with_transaction("
git grep -l -F '@axiom.with_transaction(' e225a67 -- '*.mbt' '*.mbt.md' ':!docs/**' | sed 's/^e225a67://'
echo "  of which containing @driver.with_transaction(: $(git grep -l -F '@driver.with_transaction(' e225a67 -- src/facade_test.mbt src/mesh_reference_archetype_test.mbt src/v2_routing_realtime_hierarchy_e2e_test.mbt | wc -l | tr -d ' ')"
L=$(git diff --name-only e225a67 "$R" -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**')
echo "files changed or added since e225a67: $(echo "$L" | grep -c .)"
(cd "$S/tree" && python3 -I "$G/05-reverse.py" $L && moon fmt >/dev/null 2>&1; echo "moon fmt exit=$?")
same=0; differ=0; new=0
for f in $L; do
  if ! git cat-file -e e225a67:"$f" 2>/dev/null; then echo "NEW $f"; new=$((new+1)); continue; fi
  if git show e225a67:"$f" | cmp -s - "$S/tree/$f"; then same=$((same+1)); else echo "DIFFERS $f"; differ=$((differ+1)); fi
done
echo "identical: $same; differ: $differ; new: $new"
echo "## remaining hunks of the differing files (old side is the baseline)"
for f in $L; do git cat-file -e e225a67:"$f" 2>/dev/null || continue
  git show e225a67:"$f" | cmp -s - "$S/tree/$f" && continue
  echo "== $f"; git show e225a67:"$f" | diff -U0 - "$S/tree/$f" | grep '^@@'
done
echo "## README.mbt.md: full remaining diff against e225a67"
git show e225a67:README.mbt.md | diff - "$S/tree/README.mbt.md"
echo "## M-01 class-2 files: reversed at $R vs step-1 rule applied to 254b1e4"
M1="src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt src/pg_retention_and_atomic_test.mbt"
(cd "$S/step1" && python3 -I "$G/../../cycle-25/gate/05-reverse.py" $M1 && moon fmt >/dev/null 2>&1)
for f in $M1; do cmp -s "$S/tree/$f" "$S/step1/$f" && echo "same $f" || echo "DIFFERENT $f"; done
