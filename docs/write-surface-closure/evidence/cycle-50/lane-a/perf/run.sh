#!/usr/bin/env bash
# Times of the one existing test that times writes with propagation
# (src/v21_batch_create_and_facade_test.mbt, "create_facts_batch 260-row single-transaction IVM benchmark"),
# before (b3fda4d) and after (8e161af) the step, the two commits alternating, N rounds for each target.
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-50/lane-a/perf/run.sh [N]
# batch_ms: 260 rows written by one interaction; single_260_ms: 260 interactions of one row. Debug build of `moon test`.
set -uo pipefail
root="$(git rev-parse --show-toplevel)"; cd "$root"; N="${1:-7}"
wt="$(mktemp -d "${TMPDIR:?}/perf.XXXXXX")"; trap 'rm -rf "$wt"' EXIT
for r in b3fda4d 8e161af; do mkdir "$wt/$r"; git archive "$r" | tar -x -C "$wt/$r"; ln -s "$root/node_modules" "$wt/$r/node_modules"; done
one() { (cd "$wt/$2" && moon test --target "$1" src/v21_batch_create_and_facade_test.mbt --filter 'create_facts_batch 260-row*' 2>&1); }
for t in native js; do
  for r in b3fda4d 8e161af; do one $t $r | grep -q 'passed: 1' || echo "$t $r: did not pass"; done   # build and warm up
  for i in $(seq "$N"); do for r in b3fda4d 8e161af; do one $t $r | sed -nE "s/.*BATCH_260\[([a-z]+)\]: (.*)/$t $r \1 \2/p"; done; done
done | tee "$wt/raw" 
echo; echo "median (min-max) of $N rounds, ms"
python3 -I - "$wt/raw" <<'P'
import re, sys, statistics as s, collections
d = collections.defaultdict(list)
for l in open(sys.argv[1]):
    m = re.match(r"(\S+) (\S+) (\S+) batch_ms=(\d+) single_260_ms=(\d+)", l)
    if m: d[m[1], m[3], "batch_ms", m[2]].append(int(m[4])); d[m[1], m[3], "single_260_ms", m[2]].append(int(m[5]))
for k in sorted({k[:3] for k in d}):
    a, b = d[k + ("b3fda4d",)], d[k + ("8e161af",)]
    f = lambda v: f"{s.median(v):g} ({min(v)}-{max(v)})"
    print(" ".join(k) + f": before {f(a)}, after {f(b)}")
P
