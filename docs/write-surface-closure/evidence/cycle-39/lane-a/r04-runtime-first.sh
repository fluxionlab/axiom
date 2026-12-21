#!/usr/bin/env bash
# R-04 (design D-07): after rewriting only the runtime package's test call sites (phase 1 of M-05 step (1b)),
# the runtime package's tests pass on both targets before the rest of the tree is rewritten.
# Phase-1 tree (not committed): from a clean checkout of the dispatch commit d2fef42, at the repository root,
#   E=docs/write-surface-closure/evidence/cycle-38/lane-a; T=$E/census/296daad-m05-native-sites.tsv
#   { head -1 $T; awk -F'\t' 'NR>1 && $1 ~ /^src\/runtime\//' $T; } > /abs/scratch/runtime-sites.tsv   # 165 call sites, 16 files
#   python3 -I $E/trial_rewrite.py $PWD /abs/scratch/runtime-sites.tsv && moon fmt
# (d2fef42 has the same src/ as 296daad, where the sites table was taken.)
# usage (repository root, on the phase-1 working tree): bash r04-runtime-first.sh
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
echo "# HEAD $(git rev-parse --short HEAD); phase-1 working-tree changes:"
git status --short -- src README.mbt.md
for t in native js; do
  moon check --deny-warn --target $t >/dev/null 2>&1; echo "moon check --deny-warn --target $t exit=$?"
done
moon test -p fluxionlab/axiom/runtime --target native 2>&1 | grep -E '^Total tests'; echo "moon test runtime native exit=${PIPESTATUS[0]}"
NODE_PATH="$PWD/node_modules" moon test -p fluxionlab/axiom/runtime --target js 2>&1 | grep -E '^Total tests'; echo "moon test runtime js exit=${PIPESTATUS[0]}"
