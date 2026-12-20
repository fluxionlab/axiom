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

# Follow-up experiments: a balance-dependent failure that still commits (partial withdrawal),
# the births-only style (no write-back), and schedules with three transactions.
run slice1-extended-compile "slice1 extended compile evidence"
run slice1-extended-write-back-return-rows "slice1 extended matrix: write-back / lifecycle / return rows*"
run slice1-extended-write-back-write-context-optimistic "slice1 extended matrix: write-back / lifecycle / restricted write context (optimistic*"
run slice1-extended-write-back-write-context-locking "slice1 extended matrix: write-back / lifecycle / restricted write context (locking*"
run slice1-extended-tx-function-optimistic "slice1 extended matrix: transaction function (optimistic*"
run slice1-extended-tx-function-locking "slice1 extended matrix: transaction function (locking*"
run slice1-extended-births-only-return-rows "slice1 extended matrix: births-only / lifecycle / return rows and*"
run slice1-extended-births-only-write-context-optimistic "slice1 extended matrix: births-only / lifecycle / restricted write context (optimistic*"
run slice1-extended-births-only-write-context-locking "slice1 extended matrix: births-only / lifecycle / restricted write context (locking*"
run slice1-extended-births-only-return-rows-declared-lock "slice1 extended matrix: births-only / lifecycle / return rows, fenced*"
run slice1-extended-negative-controls "slice1 extended negative controls"
run slice1-three-transactions "slice1 three transactions"
run slice2-three-transactions "slice2 three transactions"

# Experiments added after the second adversarial review.
run slice1-review-compile "slice1 review: compile evidence"
run slice1-review-rejection-path "slice1 review: rejection path controls"
run slice1-review-confirmed-rejection-return-rows "slice1 review: matrix with the rejection confirmed*"
run slice1-review-no-copied-columns-return-rows "slice1 review: births-only without copied columns / return rows*"
run slice1-review-no-copied-columns-write-context-optimistic "slice1 review: births-only without copied columns / restricted write context (optimistic*"
run slice1-review-no-copied-columns-write-context-locking "slice1 review: births-only without copied columns / restricted write context (locking*"
run slice1-review-boundary-amounts "slice1 review: amounts equal to the balance"
run slice1-review-lock-on-first-read-return-rows "slice1 review: matrix with fenced reads locking when first read*"
run slice1-review-recommended-pieces-together "slice1 review: the recommended pieces as one model*"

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

# The same static evidence for the extended domain (partial withdrawal, both styles).
EXT="src/write_model_prototype/slice1_ext_domain_wbtest.mbt"
EXT_RULES=$(awk '/^fn ext_rules/ { on = 1 } /^fn ext_interactions/ { on = 0 } on' "$EXT")
EXT_DECISIONS=$(awk 'index($0, "// Extended decisions, \"return rows") { on = 1 } index($0, "// Extended transaction-function shape") { on = 0 } on' "$EXT")
EXT_TXFN=$(awk 'index($0, "// Extended transaction-function shape") { on = 1 } on' "$EXT")
COMPARE_PATTERN='row_int\([^)]*\) *(<|>)|ScalarExpr::gte?\('
{
  echo "# Static check of $EXT"
  echo "# lock / compare-and-set pattern: $LOCK_PATTERN"
  echo "# arithmetic pattern:             $ARITH_PATTERN"
  echo "# comparison pattern:             $COMPARE_PATTERN"
  echo
  echo "extended lifecycle decisions (both calling conventions, both styles): $(printf '%s\n' "$EXT_DECISIONS" | wc -l | tr -d ' ') lines"
  echo "  lines matching the lock / compare-and-set pattern: $(printf '%s\n' "$EXT_DECISIONS" | grep -Ec "$LOCK_PATTERN")"
  echo "  lines matching the arithmetic pattern:             $(printf '%s\n' "$EXT_DECISIONS" | grep -Ec "$ARITH_PATTERN")"
  echo "  lines matching the comparison pattern:"
  printf '%s\n' "$EXT_DECISIONS" | grep -En "$COMPARE_PATTERN" | sed 's/^/    /'
  echo
  echo "extended lifecycle rules (both styles in one function): $(printf '%s\n' "$EXT_RULES" | wc -l | tr -d ' ') lines"
  echo "  lines matching the arithmetic pattern:"
  printf '%s\n' "$EXT_RULES" | grep -En "$ARITH_PATTERN" | sed 's/^/    /'
  echo "  lines matching the comparison pattern:"
  printf '%s\n' "$EXT_RULES" | grep -En "$COMPARE_PATTERN" | sed 's/^/    /'
  echo "  lines containing 'write_back': $(printf '%s\n' "$EXT_RULES" | grep -c 'write_back')"
  echo
  echo "extended transaction-function body (partial withdrawal): $(printf '%s\n' "$EXT_TXFN" | wc -l | tr -d ' ') lines"
  echo "  lines matching the lock / compare-and-set pattern (explicit expected-version updates): $(printf '%s\n' "$EXT_TXFN" | grep -Ec "$LOCK_PATTERN")"
  echo "  lines matching the arithmetic pattern:"
  printf '%s\n' "$EXT_TXFN" | grep -En "$ARITH_PATTERN" | sed 's/^/    /'
  echo "  lines matching the comparison pattern:"
  printf '%s\n' "$EXT_TXFN" | grep -En "$COMPARE_PATTERN" | sed 's/^/    /'
} > "$OUT/slice1-extended-static-check.txt"

# Counts quoted in the design note that are derived from the RESULT / SUMMARY lines above.
python3 - "$OUT" > "$OUT/derived-counts.txt" <<'PY'
import re, sys
out = sys.argv[1]

def results(name):
    rows = {}
    for line in open(f"{out}/{name}.txt"):
        if not line.startswith("RESULT"):
            continue
        parts = line.rstrip("\n").split(" | ")
        key = " | ".join(parts[1:4])  # isolation combination, pair, schedule
        a = re.match(r"A: (\S+)", parts[4]).group(1)
        b = re.match(r"B: (\S+)", parts[5]).group(1)
        serial = [p for p in parts if p.startswith("equals-serial=")][0]
        wait = [p for p in parts if p.startswith("lock-wait=")][0]
        assert key not in rows
        rows[key] = (a, b, serial, wait)
    return rows

print("# Derived from the RESULT and SUMMARY lines of the evidence files in this directory.")
print("# Slice 1: per implementation. A case is keyed by (isolation combination, pair, schedule);")
print("# two implementations agree on a case when both interaction statuses and the serial-order")
print("# verdict are equal.")
names = [
    "slice1-lifecycle-return-rows",
    "slice1-lifecycle-write-context-optimistic",
    "slice1-lifecycle-write-context-locking",
    "slice1-tx-function-optimistic",
    "slice1-tx-function-locking",
]
base = results(names[0])
for name in names:
    rows = results(name)
    assert set(rows) == set(base)
    verdicts = {}
    for a, b, serial, wait in rows.values():
        verdicts[serial] = verdicts.get(serial, 0) + 1
    frozen = sum(1 for r in rows.values() if "committed:balance_frozen" in r[:2])
    guard = sum(1 for r in rows.values() if "aborted:account_frozen" in r[:2])
    waits = sum(1 for r in rows.values() if r[3] == "lock-wait=true")
    differ = sum(1 for k in base if base[k][:3] != rows[k][:3])
    print(f"{name}: cases={len(rows)}")
    print(f"  cases with a committed:balance_frozen outcome={frozen}")
    print(f"  cases with an aborted:account_frozen outcome (the rule guard fired)={guard}")
    print(f"  cases with a lock wait={waits}")
    print(f"  serial-order verdicts: {', '.join(f'{k}: {v}' for k, v in sorted(verdicts.items()))}")
    print(f"  cases whose outcome differs from {names[0]}={differ}")

print()
print("# Slice 2")
groups = compiled = compiled_missing = 0
for line in open(f"{out}/slice2-matrix.txt"):
    if line.startswith("SUMMARY"):
        groups += 1
        if "model-compiles=true" in line:
            compiled += 1
            if "schedules-with-missed-row=0 " not in line:
                compiled_missing += 1
cases = waits = unreachable = 0
for line in open(f"{out}/slice2-matrix.txt"):
    if line.startswith("RESULT"):
        cases += 1
        waits += "lock-wait=true" in line
        unreachable += "order-as-written-reachable=false" in line
print(f"groups={groups} cases={cases}")
print(f"cases with a lock wait={waits}")
print(f"cases flagged order-as-written-reachable=false={unreachable}")
print(f"groups whose model compiles={compiled}")
print(f"groups whose model compiles and that missed a row in any schedule={compiled_missing}")

# ---------------------------------------------------------------------------------------------
# Follow-up experiments.
# ---------------------------------------------------------------------------------------------
def cases(name):
    """RESULT lines and the canonical final rows of every case, keyed like results()."""
    rows, final, cur = {}, {}, None
    for line in open(f"{out}/{name}.txt"):
        if line.startswith("CASE "):
            cur = " | ".join(line.rstrip("\n")[5:].split(" | ")[1:4])
        elif line.startswith("  final rows: "):
            final[cur] = line.strip()
        elif line.startswith("RESULT"):
            parts = line.rstrip("\n").split(" | ")
            rows[" | ".join(parts[1:4])] = parts[4:]
    return rows, final

def num(text, field):
    return int(re.search(field + r"=(\d+)", text).group(1))

def status(text):
    return re.match(r"[AB]: (\S+)", text).group(1)

def without_statements(parts):
    return [re.sub(r" statements=\d+", "", p) for p in parts]

def verdict_of(parts):
    return [p for p in parts if p.startswith("equals-serial=")][0]

print()
print("# Extended slice 1 (partial withdrawal added; 14 pairs x 8 schedules x 4 isolation")
print("# combinations = 448 cases per implementation). 'partial pairs' are the 7 pairs that contain")
print("# a partial withdrawal (224 cases); 're-runs' are decision or body runs beyond one per attempt.")
ext = [
    "slice1-extended-write-back-return-rows",
    "slice1-extended-write-back-write-context-optimistic",
    "slice1-extended-write-back-write-context-locking",
    "slice1-extended-tx-function-optimistic",
    "slice1-extended-tx-function-locking",
    "slice1-extended-births-only-return-rows",
    "slice1-extended-births-only-write-context-optimistic",
    "slice1-extended-births-only-write-context-locking",
    "slice1-extended-births-only-return-rows-declared-lock",
]
loaded = {name: cases(name) for name in ext}
base_rows = loaded[ext[0]][0]
for name in ext:
    rows, final = loaded[name]
    assert set(rows) == set(base_rows) and set(final) == set(rows)
    partial = {k: v for k, v in rows.items() if "withdraw_partial" in k}
    assert len(partial) == 224
    def tally(sel):
        reruns = retries = changed = 0
        max_runs = max_attempts = 0
        for v in sel.values():
            for side in v[:2]:
                attempts, runs = num(side, "attempts"), num(side, "decision_runs")
                retries += attempts - 1
                reruns += runs - attempts
                max_runs = max(max_runs, runs)
                max_attempts = max(max_attempts, attempts)
            changed += num(" | ".join(v), "outcome-changing-reruns")
        return reruns, retries, changed, max_runs, max_attempts
    reruns, retries, changed, max_runs, max_attempts = tally(partial)
    statuses = [status(side) for v in partial.values() for side in v[:2]]
    verdicts = {}
    for v in partial.values():
        verdict = [p for p in v if p.startswith("equals-serial=")][0]
        verdicts[verdict] = verdicts.get(verdict, 0) + 1
    print(f"{name}: cases={len(rows)}")
    print(f"  all cases: invariants not OK={sum(1 for v in rows.values() if 'invariants=OK' not in v)}"
          f" equals-serial=NONE={sum(1 for v in rows.values() if 'equals-serial=NONE' in v)}"
          f" failed={sum(1 for v in rows.values() for side in v[:2] if status(side).startswith('failed'))}")
    print(f"  partial pairs: transactions ending committed:insufficient_funds={statuses.count('committed:insufficient_funds')}"
          f" aborted:insufficient_balance (the rule guard fired)={statuses.count('aborted:insufficient_balance')}"
          f" committed:balance_frozen={statuses.count('committed:balance_frozen')}")
    rollbacks = sum(num(side, "savepoint_rollbacks") for v in partial.values() for side in v[:2])
    print(f"  partial pairs: re-runs={reruns} transaction retries={retries} savepoint rollbacks={rollbacks}"
          f" max decision runs of one transaction={max_runs} max attempts of one transaction={max_attempts}")
    if "return-rows" in name:
        print(f"  partial pairs: in-place re-runs that changed the outcome={changed} (of {reruns})")
    print(f"  partial pairs: cases with a lock wait={sum(1 for v in partial.values() if 'lock-wait=true' in v)}")
    print(f"  partial pairs: serial-order verdicts: {', '.join(f'{k}: {n}' for k, n in sorted(verdicts.items()))}")
    if name != ext[0]:
        differ = sum(1 for k in rows
                     if [status(s) for s in rows[k][:2]] != [status(s) for s in base_rows[k][:2]])
        differ_key = sum(1 for k in rows
                         if ([status(s) for s in rows[k][:2]], verdict_of(rows[k]))
                         != ([status(s) for s in base_rows[k][:2]], verdict_of(base_rows[k])))
        print(f"  cases whose two statuses differ from {ext[0]}={differ}"
              f" (statuses or serial-order verdict differ={differ_key}; the first section of this"
              f" file compares with this second key)")

print()
print("# Re-runs per pair, partial pairs only (return-rows convention vs transaction function,")
print("# both with optimistic reads; summed over 8 schedules x 4 isolation combinations).")
for pair in sorted({k.split(" | ")[1] for k in base_rows if "withdraw_partial" in k}):
    line = [pair + ":"]
    for name in ("slice1-extended-births-only-return-rows", "slice1-extended-tx-function-optimistic"):
        rows = loaded[name][0]
        sel = [v for k, v in rows.items() if k.split(" | ")[1] == pair]
        reruns = sum(num(s, "decision_runs") - num(s, "attempts") for v in sel for s in v[:2])
        retries = sum(num(s, "attempts") - 1 for v in sel for s in v[:2])
        line.append(f"{name.replace('slice1-extended-', '')} re-runs={reruns} retries={retries};")
    print("  " + " ".join(line))

print()
print("# Births-only style against write-back style, case by case (448 cases per convention).")
print("# RESULT lines are compared with the statement counts removed (the births-only style")
print("# executes more statements); 'final rows' is the canonical text of every committed row.")
for conv in ("return-rows", "write-context-optimistic", "write-context-locking"):
    wb_rows, wb_final = loaded[f"slice1-extended-write-back-{conv}"]
    bo_rows, bo_final = loaded[f"slice1-extended-births-only-{conv}"]
    d_result = sum(1 for k in wb_rows if without_statements(wb_rows[k]) != without_statements(bo_rows[k]))
    d_final = sum(1 for k in wb_rows if wb_final[k] != bo_final[k])
    stmts = lambda rows: sum(num(s, "statements") for v in rows.values() for s in v[:2])
    print(f"{conv}: differing RESULT lines={d_result} differing final rows={d_final}"
          f" statements write-back={stmts(wb_rows)} births-only={stmts(bo_rows)}")

print()
print("# The original 224 cases re-run on the extended write-back model, against the original")
print("# evidence files (RESULT lines compared in full, statement counts included).")
for conv, original in (("return-rows", "slice1-lifecycle-return-rows"),
                       ("write-context-optimistic", "slice1-lifecycle-write-context-optimistic"),
                       ("write-context-locking", "slice1-lifecycle-write-context-locking")):
    now = loaded[f"slice1-extended-write-back-{conv}"][0]
    then = cases(original)[0]
    differ = sum(1 for k in then if then[k] != now[k][:len(then[k])])
    print(f"{conv}: original cases={len(then)} differing RESULT lines={differ}")
for conv, original in (("optimistic", "slice1-tx-function-optimistic"), ("locking", "slice1-tx-function-locking")):
    now = loaded[f"slice1-extended-tx-function-{conv}"][0]
    then = cases(original)[0]
    differ = sum(1 for k in then if then[k] != now[k][:len(then[k])])
    print(f"tx-function-{conv}: original cases={len(then)} differing RESULT lines={differ}")

print()
print("# Schedules with three transactions.")
for name in ("slice1-three-transactions", "slice2-three-transactions"):
    lines = [l.rstrip("\n") for l in open(f"{out}/{name}.txt")]
    results = [l for l in lines if l.startswith("RESULT three")]
    print(f"{name}: cases={len(results)} cases with a lock wait={sum('lock-wait=true' in l for l in results)}")
    if name.startswith("slice1"):
        for l in lines:
            if l.startswith("SUMMARY three"):
                print("  " + l)
        for l in lines:
            if l.startswith("RESULT starvation"):
                parts = l.split(" | ")
                print(f"  starvation probe | {parts[1]} | {parts[2]} | {parts[4]} | {parts[-1]}")
    else:
        groups = [l for l in lines if l.startswith("SUMMARY three")]
        by_guard = {}
        for g in groups:
            parts = g.split(" | ")
            key = (parts[1], [p for p in parts if p.startswith("model-compiles=")][0])
            entry = by_guard.setdefault(key, [0, 0, 0, 0])
            entry[0] += 1
            entry[1] += num(g, "schedules")
            entry[2] += num(g, "schedules-with-missed-row")
            entry[3] += num(g, "not-equal-to-any-serial-order")
        for (guard, compiles), (n, schedules, missed, non_serial) in by_guard.items():
            print(f"  {guard} | {compiles} | groups={n} cases={schedules} cases-with-missed-row={missed} not-equal-to-any-serial-order={non_serial}")
# ---------------------------------------------------------------------------------------------
# Experiments added after the second adversarial review.
# ---------------------------------------------------------------------------------------------
def summarise(name, rows):
    stmts = sum(num(s, "statements") for v in rows.values() for s in v[:2])
    statuses = [status(s) for v in rows.values() for s in v[:2]]
    return (f"{name}: cases={len(rows)} invariants not OK={sum(1 for v in rows.values() if 'invariants=OK' not in v)}"
            f" equals-serial=NONE={sum(1 for v in rows.values() if 'equals-serial=NONE' in v)}"
            f" failed={sum(1 for x in statuses if x.startswith('failed'))}"
            f" re-runs={sum(num(s, 'decision_runs') - num(s, 'attempts') for v in rows.values() for s in v[:2])}"
            f" retries={sum(num(s, 'attempts') - 1 for v in rows.values() for s in v[:2])}"
            f" cases with a lock wait={sum(1 for v in rows.values() if 'lock-wait=true' in v)}"
            f" statements={stmts}")

def differing(a, b):
    return sum(1 for k in a
               if ([status(s) for s in a[k][:2]], verdict_of(a[k]))
               != ([status(s) for s in b[k][:2]], verdict_of(b[k])))

print()
print("# Real-time order. In the schedules 'serial A,B' and 'serial B,A' one transaction ends before")
print("# the other begins, so the observed result must equal that serial order (not merely some")
print("# serial order). Cases of those two schedules whose verdict does not include the order as")
print("# written:")
review = [
    "slice1-review-confirmed-rejection-return-rows",
    "slice1-review-no-copied-columns-return-rows",
    "slice1-review-no-copied-columns-write-context-optimistic",
    "slice1-review-no-copied-columns-write-context-locking",
    "slice1-review-lock-on-first-read-return-rows",
]
for name in review:
    loaded[name] = cases(name)
checked = bad = 0
for name in ext + review + ["slice1-review-boundary-amounts"]:
    for line in open(f"{out}/{name}.txt"):
        if not line.startswith("RESULT"):
            continue
        parts = line.rstrip("\n").split(" | ")
        if parts[3] not in ("serial A,B", "serial B,A"):
            continue
        order = parts[3][len("serial "):]
        verdict = verdict_of(parts)[len("equals-serial="):].split("=")
        checked += 1
        if order not in verdict:
            bad += 1
            print(f"  NOT IN WRITTEN ORDER: {name}: {' | '.join(parts[1:4])} -> {verdict}")
print(f"  serial-schedule cases checked={checked} not equal to the order as written={bad}")

print()
print("# Births-only style without the copied columns (the rule that marks a request debited changes")
print("# its state only; the request row has no amount / balance_after / seq column), case by case")
print("# against the births-only style of the note and against the write-back style. RESULT lines")
print("# are compared with the statement counts removed; final rows are compared after removing")
print("# those three columns from the request rows.")
def strip_request_copies(final):
    head, sep, rest = final.partition("withdrawal_request[")
    body, sep2, tail = rest.partition("]")
    body = re.sub(r" amount=\S+ balance_after=\S+ seq=[^;\]]+", "", body)
    return head + sep + body + sep2 + tail
for conv in ("return-rows", "write-context-optimistic", "write-context-locking"):
    lean_rows, lean_final = loaded[f"slice1-review-no-copied-columns-{conv}"]
    for other in ("births-only", "write-back"):
        o_rows, o_final = loaded[f"slice1-extended-{other}-{conv}"]
        assert set(o_rows) == set(lean_rows) and set(o_final) == set(lean_final)
        d_result = sum(1 for k in o_rows
                       if without_statements(o_rows[k]) != without_statements(lean_rows[k]))
        d_final = sum(1 for k in o_rows
                      if strip_request_copies(o_final[k]) != strip_request_copies(lean_final[k]))
        stmts = lambda rows: sum(num(s, "statements") for v in rows.values() for s in v[:2])
        print(f"{conv}: against {other}: cases={len(o_rows)} differing RESULT lines={d_result}"
              f" differing final rows={d_final} statements {other}={stmts(o_rows)}"
              f" without copied columns={stmts(lean_rows)}")

print()
print("# Statements of one transaction that ran alone (schedule 'serial A,B', A=RC B=RC, first")
print("# transaction A), by interaction and result, per style (return-rows convention).")
for name in ("slice1-extended-write-back-return-rows", "slice1-extended-births-only-return-rows",
             "slice1-review-no-copied-columns-return-rows"):
    seen = {}
    for k, v in loaded[name][0].items():
        iso, pair, schedule = k.split(" | ")
        if iso != "A=RC B=RC" or schedule != "serial A,B":
            continue
        op = pair.split("||")[0]
        seen.setdefault((op, status(v[0])), set()).add(num(v[0], "statements"))
    text = "; ".join(f"{op} {st}: {sorted(n)}" for (op, st), n in sorted(seen.items()))
    print(f"{name}: {text}")

print()
print("# The rejection confirmed by a guard-only rule (448 cases, return-rows convention), against")
print("# the births-only style of the note.")
conf = loaded["slice1-review-confirmed-rejection-return-rows"][0]
plain = loaded["slice1-extended-births-only-return-rows"][0]
print("  " + summarise("rejection confirmed by a rule", conf))
print("  " + summarise("births-only style of the note", plain))
conf_status = [status(s) for v in conf.values() for s in v[:2]]
print(f"  rejection confirmed by a rule: aborted:rejection_not_justified={conf_status.count('aborted:rejection_not_justified')}"
      f" committed:insufficient_funds={conf_status.count('committed:insufficient_funds')}"
      f" committed:balance_frozen={conf_status.count('committed:balance_frozen')}")
print(f"  cases whose statuses or serial-order verdict differ between the two={differing(plain, conf)}")

print()
print("# Fenced reads of the return-rows convention locking when first read (448 cases), against")
print("# the same convention locking after the decision.")
first = loaded["slice1-review-lock-on-first-read-return-rows"][0]
print("  " + summarise("lock when first read", first))
print("  " + summarise("lock after the decision", plain))
print(f"  cases whose statuses or serial-order verdict differ between the two={differing(plain, first)}")

print()
print("# The recommended pieces as one model (no copied columns, rejection confirmed by a rule, lock")
print("# strength from the declaration), 448 cases each: lock after the decision, and lock when first")
print("# read. 'differ' counts cases whose statuses or serial-order verdict differ from the births-only")
print("# style of the note (return-rows convention).")
together = {}
for line in open(f"{out}/slice1-review-recommended-pieces-together.txt"):
    if line.startswith("RESULT"):
        parts = line.rstrip("\n").split(" | ")
        together.setdefault(parts[0][len("RESULT "):], {})[" | ".join(parts[1:4])] = parts[4:]
for shape, rows in together.items():
    statuses = [status(s) for v in rows.values() for s in v[:2]]
    print("  " + summarise(shape, rows))
    print(f"    aborted:rejection_not_justified={statuses.count('aborted:rejection_not_justified')}"
          f" differ={differing(plain, rows)}")

print()
print("# Amounts equal to the balance (4 pairs x 8 schedules x 4 isolation combinations = 128 cases")
print("# per implementation).")
groups = {}
for line in open(f"{out}/slice1-review-boundary-amounts.txt"):
    if line.startswith("RESULT"):
        parts = line.rstrip("\n").split(" | ")
        groups.setdefault(parts[0][len("RESULT "):], {})[" | ".join(parts[1:4])] = parts[4:]
for shape, rows in groups.items():
    statuses = [status(s) for v in rows.values() for s in v[:2]]
    print("  " + summarise(shape, rows))
    print(f"    committed:withdrawn={statuses.count('committed:withdrawn')}"
          f" committed:insufficient_funds={statuses.count('committed:insufficient_funds')}"
          f" aborted:insufficient_balance={statuses.count('aborted:insufficient_balance')}")

print()
print("# Three-transaction cases in which a step that asked a transaction to stop before its end")
print("# did not get that (the transaction finished instead, or had already finished).")
for name in ("slice1-three-transactions", "slice2-three-transactions"):
    lines = [l.rstrip("\n") for l in open(f"{out}/{name}.txt")]
    three = [l for l in lines if l.startswith("RESULT three")]
    hit = [l for l in three if not l.endswith("steps-that-ran-past-their-stop=0")]
    print(f"{name}: cases={len(three)} cases with such a step={len(hit)}"
          f" 'ORDER NOT REACHABLE' lines={sum('ORDER NOT REACHABLE' in l for l in lines)}"
          f" 'released towards its end' drain lines={sum('drain' in l for l in lines)}")
    by = {}
    for l in hit:
        parts = l.split(" | ")
        by[(parts[1], parts[3])] = by.get((parts[1], parts[3]), 0) + 1
    for (impl, schedule), n in sorted(by.items()):
        print(f"  {impl} | {schedule}: {n} case(s)")
    if name.startswith("slice1"):
        every = {tuple(l.split(" | ")[2:4]) for l in three}
        hit_keys = {tuple(l.split(" | ")[2:4]) for l in hit}
        print("  totals over the cases every implementation ran as written"
              f" ({len(every) - len(hit_keys)} of {len(every)} per implementation):")
        totals = {}
        for l in three:
            parts = l.split(" | ")
            if tuple(parts[2:4]) in hit_keys:
                continue
            t = totals.setdefault(parts[1], [0, 0])
            for side in parts[4:7]:
                t[0] += num(side, "attempts") - 1
                t[1] += num(side, "decision_runs") - num(side, "attempts")
        for impl, (retries, reruns) in totals.items():
            print(f"    {impl}: retries={retries} re-runs={reruns}")
PY

LEFT=$(PGPASSWORD=axiom psql -h 127.0.0.1 -p 55439 -U axiom -d axiom_default -tAc "select count(*) from pg_database where datname ~ '^axiom_test_[0-9a-f]+_wm_'")
{
  echo "# isolated databases created by these experiments still present afterwards: $LEFT"
  echo "# overall: $([[ $FAILED -eq 0 ]] && echo 'all commands exited 0 and every second run was identical' || echo 'FAILURE: see above')"
} >> "$LOG"

cat "$LOG"
exit $FAILED
