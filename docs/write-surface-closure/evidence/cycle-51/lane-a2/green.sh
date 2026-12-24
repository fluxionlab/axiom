#!/usr/bin/env bash
# The new test files of the second part of M-04 step (6a) on the step commit, native and js (src/core also wasm-gc), and that
# the red test file is the one of the red commit.
# usage (repository root): TMPDIR=<scratch dir> RED=<commit> STEP=<commit> bash docs/write-surface-closure/evidence/cycle-51/lane-a2/green.sh
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
root="$(git rev-parse --show-toplevel)"; cd "$root"; RED=${RED:?} STEP=${STEP:?}
OUT="$root/docs/write-surface-closure/evidence/cycle-51/lane-a2/green"; mkdir -p "$OUT"
wt="$(mktemp -d "${TMPDIR:?}/green.XXXXXX")"
git worktree add -q --detach "$wt/wt" "$STEP"
trap 'cd "$root"; git worktree remove --force "$wt/wt"; rmdir "$wt"' EXIT
R=src/computation_write_authorization_test.mbt
{ echo "# step $(git rev-parse --short "$STEP"), red tests of $(git rev-parse --short "$RED")"
  git diff --quiet "$RED" "$STEP" -- $R && echo "same as in the red commit: $R" || echo "changed since the red commit: $R"
  FILES=$(git diff --name-only --diff-filter=A 9174d67 "$STEP" -- 'src/*_test.mbt' 'src/*_wbtest.mbt')
  cd "$wt/wt"; bash scripts/ensure-deps.sh >/dev/null 2>&1
  for f in $FILES; do
    ts="native js"; [[ $f = src/core/* ]] && ts="native js wasm-gc"
    for t in $ts; do
      o="$OUT/$(basename "$f" .mbt).$t.txt"
      moon test --target "$t" "$f" --verbose > "$o" 2>&1; c=$?
      sed -i '' -E "s#$wt/wt/##g; /^Warning/d; /^ *[0-9]* *│/d; /─|╭|╰/d" "$o"
      echo "$f $t: exit $c, $(grep '^Total tests' "$o")"
    done
  done; } | tee "$OUT/summary.txt"
