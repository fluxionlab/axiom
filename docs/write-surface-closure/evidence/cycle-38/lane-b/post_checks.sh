#!/usr/bin/env bash
# M-04 step (2a0), lane B: checks on the committed outputs of `run.sh 7e20c0a` (out/), added after the advisor call.
# One-off, not a gate. usage (from the repository root): bash post_checks.sh <step-rev> > out/post-checks.txt
#   1. stale_check.py on the committed P1 input tables against the step commit (run.sh ran it in the derived tree,
#      whose HEAD is a commit of that tree)
#   2. P1 on the new tables against evidence/cycle-22/p1-output.txt: lines that differ, and the same with `:line`
#      removed
#   3. the 162 segments of 01-rerun.sh on the step commit: exit status against the 0a81e35 run and every Traceback
set -uo pipefail
REV=$1
E=docs/write-surface-closure/evidence
O=$E/cycle-38/lane-b/out
echo "# post checks on $O (run.sh $REV)"
echo "## 1. stale_check.py on the committed P1 input tables, against $REV"
for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do
  set -- $a
  echo "\$ python3 -B $E/cycle-37/review-c36/stale_check.py --at $1 $O/chain-step/tables/$2.tsv $REV"
  python3 -B $E/cycle-37/review-c36/stale_check.py --at "$1" "$O/chain-step/tables/$2.tsv" "$REV"; echo "exit=$?"
done
echo "## 2. P1 on the new tables against $E/cycle-22/p1-output.txt"
echo "\$ diff $E/cycle-22/p1-output.txt $O/chain-step/p1-output.txt | grep -c '^>'"
diff $E/cycle-22/p1-output.txt $O/chain-step/p1-output.txt | grep -c '^>'
echo "\$ diff <(sed -E 's/:[0-9]+//g' $E/cycle-22/p1-output.txt) <(sed -E 's/:[0-9]+//g' $O/chain-step/p1-output.txt); echo exit=\$?"
diff <(sed -E 's/:[0-9]+//g' $E/cycle-22/p1-output.txt) <(sed -E 's/:[0-9]+//g' $O/chain-step/p1-output.txt); echo "exit=$?"
echo "## 3. 01-rerun.sh segments: exit status on $REV against 0a81e35, and every Traceback (last error line shown)"
python3 - $O/chain-0a81e35/rerun.log $O/chain-step/rerun.log <<'PY'
import re, sys
def segs(p):
    t = open(p, encoding='utf-8').read().split('\n$ ')
    return [(s.split('\n', 1)[0], (re.findall(r'^exit=(\d+)', s, re.M) or ['?'])[-1], 'Traceback' in s,
             (re.findall(r'^(?:\w+Error|StopIteration)\b.*$', s, re.M) or [''])[-1]) for s in t[1:]]
a, b = segs(sys.argv[1]), segs(sys.argv[2])
print(f'segments {len(a)} / {len(b)}; non-zero exit {sum(x[1] != "0" for x in a)} / {sum(x[1] != "0" for x in b)}; '
      f'with a Traceback {sum(x[2] for x in a)} / {sum(x[2] for x in b)}  (0a81e35 / step)')
for i, (x, y) in enumerate(zip(a, b), 1):
    if x[1] != y[1] or y[2]:
        tb = ('TRACEBACK ' + y[3][:160]) if y[2] else 'no traceback'
        print(f'segment {i}\t0a81e35 exit={x[1]}\tstep exit={y[1]}\t{tb}\t{y[0][:120]}')
PY
echo "exit=$?"
