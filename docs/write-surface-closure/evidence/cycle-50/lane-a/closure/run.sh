#!/usr/bin/env bash
# (I4): the closure of the recorded events on the whole test suite of the step, native and js.
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-50/lane-a/closure/run.sh
# Writes closure/{native,js}.txt. The logs stay in $TMPDIR/closure-logs.
set -uo pipefail
root="$(git rev-parse --show-toplevel)"; cd "$root"
STEP="${STEP:-8e161af}"
HERE="$root/docs/write-surface-closure/evidence/cycle-50/lane-a/closure"
wt="$(mktemp -d "${TMPDIR:?}/closure.XXXXXX")"
git worktree add -q --detach "$wt/wt" "$STEP"
trap 'git worktree remove --force "$wt/wt"; rmdir "$wt"' EXIT
python3 -I "$HERE/instrument.py" "$wt/wt"
logs="$TMPDIR/closure-logs"; rm -rf "$logs"; mkdir -p "$logs"
cd "$wt/wt"; bash scripts/ensure-deps.sh >/dev/null 2>&1
for t in native js; do
  for pkg in core driver storage runtime computations async_computations migration write_model_prototype root; do
    dir="src/$pkg"; [ "$pkg" = root ] && dir=src
    moon test --target "$t" "$dir" > "$logs/$t-$pkg.log" 2>&1
  done
  { echo "# $(git rev-parse --short HEAD) + instrument.py, moon test --target $t <package>, one package after another"
    python3 -I "$HERE/summarize.py" "$logs/$t"-*.log; } > "$HERE/$t.txt"
done
