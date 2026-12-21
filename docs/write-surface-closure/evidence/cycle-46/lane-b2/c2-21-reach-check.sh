#!/usr/bin/env bash
# One-off check for the C2-21 rework of M-05 step (6) second batch (cycle 46, lane B):
# which deleted-entry writes inside the `try` blocks of the first test block of
# src/computations/v2_keyed_projection_contract_test.mbt are reached at all? Each variant
# works on a scratch copy exported from <ref> (never on the repository) and inserts an
# `abort(...)` immediately before one write, inside the same `try`. `abort` is not caught
# by `catch`, so the block fails if and only if execution reaches that point.
#
#   control    the copy unchanged
#   reach-374  abort before the write that follows `ctrl_missing_cb.setup()`
#   reach-424  abort before the `ctrl_bad.create_fact` write (positive control)
#   reach-466  abort before the `ctrl_wrong.create_fact` write (positive control)
#   race-setup abort right after `ctrl_race.setup()` if any race fault was already
#              injected, i.e. if setup rather than the following write consumed one
#   race-write abort right after the `ctrl_race` write if no race fault was injected
#              (positive control: the write's propagation does consume the faults)
#
# A variant is not run unless its anchor matched exactly once.
# The anchors match the form of the writes on the task branch, where each call reads
# `ctrl_x\n  .test_writer(@test_support.TestCap::mint())\n  .create_fact(...)` (step (1b)).
# Usage (repository root): bash <this> <scratch-dir> <ref> > <output>
set -u
S="$1"; REF="$2"
ROOT="$(pwd)"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
F=src/computations/v2_keyed_projection_contract_test.mbt
echo "# tree: $(git rev-parse --short "$REF")"

prepare() {
  local name="$1" T="$S/$1"
  rm -rf "$T"; mkdir -p "$T"
  git archive "$REF" | tar -x -C "$T" --exclude='docs/*' --exclude='prompt/*'
  rsync -a "$ROOT/node_modules" "$T/" 2>/dev/null || true
  [ "$name" = control ] && return 0
  python3 -I - "$T/$F" "$name" <<'PY' || return 1
import sys
p, name = sys.argv[1], sys.argv[2]
anchors = {
    "reach-374": ("    ctrl_missing_cb.setup()\n    let _ = ctrl_missing_cb\n      .test_writer(",
                  "    ctrl_missing_cb.setup()\n    abort(\"C2-21 variant: write after setup reached\")\n    let _ = ctrl_missing_cb\n      .test_writer("),
    "reach-424": ("  let null_key_err : @runtime.RuntimeError? = try {\n    let _ = ctrl_bad\n      .test_writer(",
                  "  let null_key_err : @runtime.RuntimeError? = try {\n    abort(\"C2-21 variant: ctrl_bad write reached\")\n    let _ = ctrl_bad\n      .test_writer("),
    "reach-466": ("  let wrong_err : @runtime.RuntimeError? = try {\n    let _ = ctrl_wrong\n      .test_writer(",
                  "  let wrong_err : @runtime.RuntimeError? = try {\n    abort(\"C2-21 variant: ctrl_wrong write reached\")\n    let _ = ctrl_wrong\n      .test_writer("),
    "race-setup": ("  ctrl_race.setup()\n  let _ = ctrl_race\n",
                   "  ctrl_race.setup()\n  if injected_count.val != 0 {\n    abort(\"C2-21 variant: race fault injected during setup\")\n  }\n  let _ = ctrl_race\n"),
    "race-write": ("  assert_eq(injected_count.val, 2)\n  assert_eq(ctrl_race.find_records(",
                   "  if injected_count.val != 0 {\n    abort(\"C2-21 variant: race faults injected by the write\")\n  }\n  assert_eq(injected_count.val, 2)\n  assert_eq(ctrl_race.find_records("),
}
old, new = anchors[name]
s = open(p).read()
n = s.count(old)
if n != 1:
    sys.exit(f"{p}: anchor for {name} matched {n} times, expected 1")
open(p, "w").write(s.replace(old, new))
PY
}

for variant in control reach-374 reach-424 reach-466 race-setup race-write; do
  if ! prepare "$variant"; then
    echo "## variant $variant: edit not applied, not run"; echo; continue
  fi
  echo "## variant $variant ($F, block 0)"
  (cd "$S/$variant" && moon test --target native "$F" -i 0 2>&1 \
     | grep -E 'Total tests|FAILED|failed|abort|C2-21 variant|expected ComputationFailed|assert' \
     | sed -E "s#$S/[^/]+/##" | head -6)
  echo
done
