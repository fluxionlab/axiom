#!/usr/bin/env bash
# Runs the event-channel probes of cycles 42-44 (make_probes.py) before and after the step, native, each on SQLite and
# on the isolated PostgreSQL (127.0.0.1:55439).
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-50/lane-a/controls/run.sh
# Writes <probe file>.{base,step}.txt next to this script (the lines the probes print, without the compiler's).
set -uo pipefail
root="$(git rev-parse --show-toplevel)"; cd "$root"
BASE="${BASE:-b3fda4d}"; STEP="${STEP:-8e161af}"
HERE="$root/docs/write-surface-closure/evidence/cycle-50/lane-a/controls"
for side in base step; do
  rev="$BASE"; [ "$side" = step ] && rev="$STEP"
  wt="$(mktemp -d "${TMPDIR:?}/controls.XXXXXX")"
  git worktree add -q --detach "$wt/wt" "$rev"
  python3 -I "$HERE/make_probes.py" "$side" "$root/docs/write-surface-closure/evidence" "$wt/wt/src"
  (cd "$wt/wt" && bash scripts/ensure-deps.sh >/dev/null 2>&1
   for key in c42b c43b acc43 c44b; do
     { echo "# $key on $(git rev-parse --short HEAD) ($side), native"
       moon test --target native "src/wsc_c50a_${key}_test.mbt" 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│'
     } > "$HERE/$key.$side.txt"
     echo "$side $key: $(grep 'Total tests' "$HERE/$key.$side.txt")"
   done)
  git worktree remove --force "$wt/wt"; rmdir "$wt"
done
