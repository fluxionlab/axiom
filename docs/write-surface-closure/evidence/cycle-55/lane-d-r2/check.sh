#!/usr/bin/env bash
# Positions of this step on src/ of f921c81e, one-off.
# 1. The rows adjudicated again: check.py of the first step with the commit and the rows of this one. 2. The two added rows: each position
# with the line it names; the rest of population-additions.md is as in BASE.
# usage (repository root): check.sh BASE
set -uo pipefail
R1=docs/write-surface-closure/evidence/cycle-55/lane-d-r1/check.py; base=$1
sed -e "s/'21e7066'/'f921c81'/" -e 's/(SC-\\d+)/((?:SC|AD)-\\d+)/' "$R1" | python3 -B - "$base" \
  "SC-027,SC-028,SC-032,SC-033,SC-034,SC-035,SC-036,SC-039,SC-040,SC-041,SC-042,AD-001,AD-002,AD-003,AD-004,AD-005"; r=$?
A=docs/write-surface-closure/population-additions.md
echo "== $A against $base"; git diff "$base" -- "$A" | grep -E '^[-+][^-+]' | cut -c1-12
python3 -B - <<'P'
import re, subprocess
for l in open('docs/write-surface-closure/population-additions.md', encoding='utf-8'):
    if not re.match(r'\| HX-23[01] ', l): continue
    path = None
    for m in re.finditer(r'`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', l):
        path = m[1] or path; k = int(m[2] or m[3])
        t = subprocess.run(['git', 'show', 'f921c81e:' + path], capture_output=True, text=True, check=True).stdout.split('\n')[k - 1]
        print(l[2:8], f'{path}:{k}', t.strip()[:100], sep='\t')
P
exit $r
