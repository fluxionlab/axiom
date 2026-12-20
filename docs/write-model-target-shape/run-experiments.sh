#!/usr/bin/env bash
# Re-runs every experiment of the write-model design note on the isolated PostgreSQL test
# instance (127.0.0.1:55439) and rewrites docs/write-model-target-shape/evidence/.
#
# Each experiment is executed twice; the second output must be byte-identical to the first
# (the logs carry no process ids and no timestamps). Commands and exit codes are recorded in
# evidence/commands.txt.
set -uo pipefail

export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT_DIR"
OUT="docs/write-model-target-shape/evidence"
PKG="./src/write_model_prototype"
mkdir -p "$OUT"
LOG="$OUT/commands.txt"
SCRATCH=$(mktemp -d)
trap 'rm -rf "$SCRATCH"' EXIT

bash scripts/ensure-pg.sh

{
  echo "# Commands, exit codes and determinism check"
  echo "# PostgreSQL: $(PGPASSWORD=axiom psql -h 127.0.0.1 -p 55439 -U axiom -d axiom_default -tAc 'select version()')"
  echo "# moon: $(moon version | head -1)"
  echo "# base commit of the engine: $(git merge-base HEAD main 2>/dev/null || git rev-parse HEAD)"
  echo
} > "$LOG"

FAILED=0

run() {
  local name="$1"
  local filter="$2"
  local file="$OUT/$name.txt"
  moon test --target native "$PKG" -f "$filter" > "$file" 2>&1
  local code1=$?
  moon test --target native "$PKG" -f "$filter" > "$SCRATCH/$name.second" 2>&1
  local code2=$?
  local same="identical"
  if ! cmp -s "$file" "$SCRATCH/$name.second"; then
    same="DIFFERENT"
    FAILED=1
  fi
  if [[ $code1 -ne 0 || $code2 -ne 0 ]]; then
    FAILED=1
  fi
  {
    echo "\$ moon test --target native $PKG -f \"$filter\""
    echo "  output: $file"
    echo "  exit code (run 1): $code1"
    echo "  exit code (run 2): $code2"
    echo "  second run output vs first: $same"
    echo "  $(grep -c '^RESULT' "$file") RESULT line(s), $(grep -c '^CASE' "$file") CASE log(s)"
    echo
  } >> "$LOG"
}

run slice1-compile "slice1 compile evidence*"
run slice1-lifecycle-return-rows "slice1 matrix: lifecycle / return rows*"
run slice1-lifecycle-write-context-optimistic "slice1 matrix: lifecycle / restricted write context (optimistic*"
run slice1-lifecycle-write-context-locking "slice1 matrix: lifecycle / restricted write context (locking*"
run slice1-tx-function-optimistic "slice1 matrix: transaction function (optimistic*"
run slice1-tx-function-locking "slice1 matrix: transaction function (locking*"
run slice1-negative-controls "slice1 negative controls"
run slice1-calling-conventions "slice1 calling conventions*"
run slice2-compile "slice2 compile evidence*"
run slice2-matrix "slice2 matrix*"

# Static evidence for the lifecycle shape: what the opaque decisions contain.
DOMAIN="src/write_model_prototype/slice1_domain_wbtest.mbt"
section() {
  awk -v from="$1" -v to="$2" 'index($0, from) { on = 1 } index($0, to) { on = 0 } on' "$DOMAIN"
}
RULES=$(awk '/^fn slice1_rules/ { on = 1 } /^fn slice1_interactions/ { on = 0 } on' "$DOMAIN")
DECISIONS=$(section '// Decisions, "return rows' '// Transaction-function shape')
TXFN=$(awk 'index($0, "// Transaction-function shape") { on = 1 } on' "$DOMAIN")
LOCK_PATTERN='LOCK_|FOR UPDATE|FOR SHARE|FOR NO KEY|version|expect|savepoint|\.sql\.|tx\.update'
ARITH_PATTERN='ScalarExpr::add|ScalarExpr::sub|row_int\([^)]*\) *[-+]|[-+] *row_int|[-+] *amount'
{
  echo "# Static check of $DOMAIN"
  echo "# lock / compare-and-set pattern: $LOCK_PATTERN"
  echo "# arithmetic pattern:             $ARITH_PATTERN"
  echo
  echo "lifecycle decisions (both calling conventions): $(printf '%s\n' "$DECISIONS" | wc -l | tr -d ' ') lines"
  echo "  lines matching the lock / compare-and-set pattern: $(printf '%s\n' "$DECISIONS" | grep -Ec "$LOCK_PATTERN")"
  echo "  lines matching the arithmetic pattern:             $(printf '%s\n' "$DECISIONS" | grep -Ec "$ARITH_PATTERN")"
  echo
  echo "lifecycle rules (declared on Account): $(printf '%s\n' "$RULES" | wc -l | tr -d ' ') lines"
  echo "  lines matching the arithmetic pattern:"
  printf '%s\n' "$RULES" | grep -En "$ARITH_PATTERN" | sed 's/^/    /'
  echo
  echo "transaction-function bodies: $(printf '%s\n' "$TXFN" | wc -l | tr -d ' ') lines"
  echo "  lines matching the lock / compare-and-set pattern (explicit expected-version updates): $(printf '%s\n' "$TXFN" | grep -Ec "$LOCK_PATTERN")"
  echo "  lines matching the arithmetic pattern:"
  printf '%s\n' "$TXFN" | grep -En "$ARITH_PATTERN" | sed 's/^/    /'
} > "$OUT/slice1-static-check.txt"

LEFT=$(PGPASSWORD=axiom psql -h 127.0.0.1 -p 55439 -U axiom -d axiom_default -tAc "select count(*) from pg_database where datname ~ '^axiom_test_[0-9a-f]+_wm_'")
{
  echo "# isolated databases created by these experiments still present afterwards: $LEFT"
  echo "# overall: $([[ $FAILED -eq 0 ]] && echo 'all commands exited 0 and every second run was identical' || echo 'FAILURE: see above')"
} >> "$LOG"

cat "$LOG"
exit $FAILED
