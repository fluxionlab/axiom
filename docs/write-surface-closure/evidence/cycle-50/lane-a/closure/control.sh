#!/usr/bin/env bash
# Positive control of the closure (run.sh): the same instrumented copy with one take site removed, on one package, native.
# The summary must then show events of that kind of context still in the ledger when the transaction committed. It does
# not show an event that a later take of the same wave picks up (propagated, but in another window): the ledger is shared
# by the calls of one wave. That case is left to the tests (mutations.txt).
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-50/lane-a/closure/control.sh
set -uo pipefail
root="$(git rev-parse --show-toplevel)"; cd "$root"
STEP="${STEP:-374a350}"
HERE="$root/docs/write-surface-closure/evidence/cycle-50/lane-a/closure"
wt="$(mktemp -d "${TMPDIR:?}/closure-control.XXXXXX")"; trap 'rm -rf "$wt"' EXIT
one() { # <site label, "-" for none> <file> <package dir>
  rm -rf "$wt/t"; mkdir "$wt/t"; git archive "$STEP" | tar -x -C "$wt/t"
  python3 -I "$HERE/instrument.py" "$wt/t" >/dev/null
  if [ "$1" != - ]; then python3 -I - "$wt/t/$2" "$1" <<'P'
import re, sys
p, site = sys.argv[1:]; s = open(p, encoding="utf-8").read()
s, n = re.subn(r"[\w.]+\.wsc_take\(\"" + re.escape(site) + r"\"\)", "([] : Array[@storage.RecordMutationEvent])", s)
assert n == 1, n
open(p, "w", encoding="utf-8").write(s)
P
  fi
  (cd "$wt/t" && moon test --target native "$3" > "$wt/log" 2>&1)
  echo "== without the take at: $1; $3"
  python3 -I "$HERE/summarize.py" "$wt/log" | awk -F' [|] ' '
    /^log:/ {print "  " $0} /MISMATCH/ {print} /^recorded [0-9]/ {print "  " $0}
    /^## still in the ledger when/ {on=1; next} /^## still in the ledger, trans/ {on=0}
    on && NF>1 {split($1, a, " "); n[a[2] " | " $2] += a[1]; o[a[2] " | " $2]++}
    END {for (k in n) print "  left at commit: " n[k] "  " k "  (" o[k] " targets)"}'
}
echo "# $STEP + instrument.py, native"
S=src/runtime/scheduler.mbt
one - $S src
one output $S src
one "resolve_hosts(DataBased)" $S src
one "resolve_hosts(EventBased)" $S src
one batch $S src
one "async_hook(output)" $S src
one "async_hook(plan)" $S src
one async_return src/async_computations/engine.mbt src
one migration_output src/migration/recompute_executor.mbt src/migration
