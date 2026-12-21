#!/usr/bin/env bash
# One-off for M-05 step (6) first batch (cycle 46, lane B): discrimination of the
# migrated C2-59 `run_batch_260_benchmark` (src/v21_batch_create_and_facade_test.mbt,
# test block index 1). Each variant edits product code in a scratch copy of the
# working tree (never in the repository), runs only that test block on native,
# and records the outcome.
#
#   AWC-drop-last   ActionWriteContext::create_facts_batch writes all rows but the last
#   AWC-no-events   ActionWriteContext::create_facts_batch collects its mutation events
#                   into a local array, so the dispatch propagates none of them
#   TW-drop-last    TestWriter::create_facts_batch writes all rows but the last (the
#                   entry the unit used before this step); the migrated unit must not
#                   depend on it
#   none            unmodified copy
#
# Usage (repository root): bash <this> <scratch-dir> > <output>
set -u
S="$1"
ROOT="$(pwd)"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
echo "# working tree of $(git rev-parse --short HEAD) plus uncommitted changes: $(git status --porcelain -- src | wc -l | tr -d ' ') src paths"

run_variant() {
  local name="$1" file="$2" old="$3" new="$4"
  local T="$S/$name"
  rm -rf "$T"; mkdir -p "$T"
  git ls-files -z --cached --others --exclude-standard | grep -zv '^docs/' | grep -zv '^prompt/' \
    | rsync -a --from0 --files-from=- "$ROOT/" "$T/"
  if [ "${HEAD_TEST:-}" = 1 ]; then
    git show HEAD:src/v21_batch_create_and_facade_test.mbt > "$T/src/v21_batch_create_and_facade_test.mbt"
    echo "(test file taken from HEAD $(git rev-parse --short HEAD), i.e. the unit before this step)"
  fi
  if [ -n "$file" ]; then
    python3 -I - "$T/$file" "$old" "$new" <<'PY'
import sys
p, old, new = sys.argv[1:4]
s = open(p).read()
n = s.count(old)
assert n == 1, f"{p}: expected exactly one occurrence, found {n}"
open(p, 'w').write(s.replace(old, new))
PY
  fi
  echo "## variant: $name"
  [ -n "$file" ] && echo "edit: $file"
  (cd "$T" && moon test --target native src/v21_batch_create_and_facade_test.mbt -i 1 2>&1 \
     | grep -E 'PERF_|failed|Total tests|FAILED|expected int|run_batch_260_benchmark.*v21_batch_create_and_facade_test.mbt:[0-9]+\)|SIGABRT' | sed -E "s#$S/[^/]+/##" | head -12)
  echo
}

run_variant none "" "" ""

run_variant AWC-drop-last src/runtime/controller.mbt \
'  insert_entity_rows_in_tx(
    self.storage,
    self.tx,
    entity_name,
    rows,
    self.events,
    self.current_ms,
  )
}' \
'  insert_entity_rows_in_tx(
    self.storage,
    self.tx,
    entity_name,
    if rows.length() > 0 { rows[0:rows.length() - 1].to_array() } else { rows },
    self.events,
    self.current_ms,
  )
}'

run_variant AWC-no-events src/runtime/controller.mbt \
'  insert_entity_rows_in_tx(
    self.storage,
    self.tx,
    entity_name,
    rows,
    self.events,
    self.current_ms,
  )
}' \
'  insert_entity_rows_in_tx(
    self.storage,
    self.tx,
    entity_name,
    rows,
    [],
    self.current_ms,
  )
}'

TW_OLD='    let recs = insert_entity_rows_in_tx(
      self.storage,
      tx,
      entity_name,
      rows,'
TW_NEW='    let recs = insert_entity_rows_in_tx(
      self.storage,
      tx,
      entity_name,
      if rows.length() > 0 { rows[0:rows.length() - 1].to_array() } else { rows },'
AWC_OLD='  insert_entity_rows_in_tx(
    self.storage,
    self.tx,
    entity_name,
    rows,
    self.events,
    self.current_ms,
  )
}'
AWC_NEW='  insert_entity_rows_in_tx(
    self.storage,
    self.tx,
    entity_name,
    if rows.length() > 0 { rows[0:rows.length() - 1].to_array() } else { rows },
    self.events,
    self.current_ms,
  )
}'

run_variant TW-drop-last src/runtime/test_writer.mbt "$TW_OLD" "$TW_NEW"

# The same two "drop the last row" edits against the unit as it was before this step.
HEAD_TEST=1 run_variant HEAD-unit-TW-drop-last src/runtime/test_writer.mbt "$TW_OLD" "$TW_NEW"
HEAD_TEST=1 run_variant HEAD-unit-AWC-drop-last src/runtime/controller.mbt "$AWC_OLD" "$AWC_NEW"
