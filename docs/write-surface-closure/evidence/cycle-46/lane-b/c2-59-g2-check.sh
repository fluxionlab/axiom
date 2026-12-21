#!/usr/bin/env bash
# One-off for M-05 step (6) first batch (cycle 46, lane B): does group G2 of C2-59
# (the 260 single-row writes compared with the batch) still fail when the single-row
# app write fails? Each variant edits product code in a scratch copy (never in the
# repository) and runs only test block 1 of src/v21_batch_create_and_facade_test.mbt
# on native.
#
#   AWC-create_fact-raises   ActionWriteContext::create_fact raises ComputationFailed
#                            at its first statement
#   TW-create_fact-raises    TestWriter::create_fact raises ComputationFailed at its
#                            first statement
# Each runs against the unit at <after> (this step) and at <before> (the unit before
# this step; product code is the same at both).
#
# Usage (repository root): bash <this> <scratch-dir> <before-ref> <after-ref> > <output>
set -u
S="$1"; BEFORE="$2"; AFTER="$3"
ROOT="$(pwd)"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
F=src/v21_batch_create_and_facade_test.mbt
echo "# product code from $(git rev-parse --short "$AFTER"); unit from the ref named per variant"
echo "# src/ outside $F identical between refs: $(git diff --quiet "$BEFORE" "$AFTER" -- src ':!'"$F" && echo yes || echo no)"

run_variant() {
  local name="$1" ref="$2" file="$3" old="$4"
  local T="$S/$name"
  rm -rf "$T"; mkdir -p "$T"
  git archive "$AFTER" | tar -x -C "$T" --exclude='docs/*' --exclude='prompt/*'
  rsync -a "$ROOT/node_modules" "$T/" 2>/dev/null || true
  git show "$ref:$F" > "$T/$F"
  if python3 -I - "$T/$file" "$old" <<'PY'
import sys
p, old = sys.argv[1:3]
s = open(p).read()
n = s.count(old)
assert n == 1, f"{p}: expected exactly one occurrence, found {n}"
k = old.index('{') + 1
new = old[:k] + '\n  raise RuntimeError::ComputationFailed(computation="probe", message="probe: single-row write fails")' + old[k:]
open(p, 'w').write(s.replace(old, new))
PY
  then :; else echo "## variant: $name: edit not applied, not run"; echo; return; fi
  echo "## variant: $name (unit at $(git rev-parse --short "$ref"); edit: $file)"
  (cd "$T" && moon test --target native "$F" -i 1 2>&1 \
     | grep -E 'PERF_|failed|Total tests|FAILED|probe' | sed -E "s#$S/[^/]+/##" | head -8)
  echo
}

AWC_OLD='pub async fn ActionWriteContext::create_fact(
  self : ActionWriteContext,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {'
TW_FILE=src/runtime/test_writer.mbt
TW_OLD='  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  let self = self.controller
  self.derived_guard.check_write(entity_name, data)'

run_variant after-AWC-create_fact-raises "$AFTER" src/runtime/controller.mbt "$AWC_OLD"
run_variant after-TW-create_fact-raises "$AFTER" "$TW_FILE" "$TW_OLD"
run_variant before-AWC-create_fact-raises "$BEFORE" src/runtime/controller.mbt "$AWC_OLD"
run_variant before-TW-create_fact-raises "$BEFORE" "$TW_FILE" "$TW_OLD"
