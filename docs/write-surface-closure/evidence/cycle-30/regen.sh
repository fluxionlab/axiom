#!/usr/bin/env bash
# Regenerate population.md on the population revision's source tree (one-off, not a gate).
#
# population.md describes the tree of 0a81e35 (its header says so): gen_population.py reads
# `git grep ... HEAD`, the .mbti files and the TSV tables under $D, all positions taken on that
# tree. On a later commit (M-03 changed src/) the generator no longer reproduces the file, so it
# has to run on a tree whose src/ is 0a81e35 and whose docs/write-surface-closure/ is the one to
# check.
#
# usage: regen.sh <docs-source> <out-dir>
#   <docs-source>  a commit id, or WORKTREE for the current working tree of this repository
#   <out-dir>      receives population.md (generated), view.md (--view) and check.txt
#                  (disposition.py check against the generated file)
set -euo pipefail
SRC_REV=0a81e35
docs_src=$1
out=$(mkdir -p "$2" && cd "$2" && pwd)
repo=$(git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git -C "$repo" archive "$SRC_REV" src | tar -x -C "$tmp"
mkdir -p "$tmp/docs"
if [ "$docs_src" = WORKTREE ]; then
  cp -R "$repo/docs/write-surface-closure" "$tmp/docs/"
else
  git -C "$repo" archive "$docs_src" docs/write-surface-closure | tar -x -C "$tmp"
fi
cd "$tmp"
git init -q . && git add -A && git -c user.name=regen -c user.email=regen@localhost commit -qm regen
D=docs/write-surface-closure/evidence/cycle-6/derive
python3 -B $D/gen_population.py $D > "$out/population.md"
python3 -B $D/gen_population.py $D --view > "$out/view.md"
python3 -B $D/disposition.py check docs/write-surface-closure/write-surface-closure.md "$out/population.md" > "$out/check.txt"
cmp -s "$out/population.md" docs/write-surface-closure/population.md && echo "population.md: identical to $docs_src" || echo "population.md: differs from $docs_src"
grep -E '^violations ' "$out/check.txt"
