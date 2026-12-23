#!/usr/bin/env bash
# Positions of this step on src/ of 36265844, one-off: check.py of the first step with the commit and the rows of this one. Of a row with an earlier
# part before its marker (HX-058, HX-085) that part must be as in BASE; what follows is compared.
# usage (repository root): check.sh BASE
set -uo pipefail
python3 -B - "$1" "TR-094,TR-097,TR-100,TR-101,TR-111,HX-058,HX-062,HX-073,HX-079,HX-085,HX-088,HX-122,OV-001,OV-002,OV-004,OV-006,OV-007,OV-008,OV-009,OV-013" <<'P'
t = open('docs/write-surface-closure/evidence/cycle-55/lane-d-r1/check.py', encoding='utf-8').read()
for old, new in (("'21e7066'", "'3626584'"), (r'(SC-\d+)', r'((?:TR|HX|OV)-\d+)'),
                 ("' | '.join(cb[6:])\n", "' | '.join(cb[6:])\n    i, j = x.rindex('裁定：第'), y.rindex('裁定：第')\n    if x[:i] != y[:j]: err(r, 'the part before the marker')\n    x, y = x[i:], y[j:]\n")):
    assert t.count(old) == 1, old
    t = t.replace(old, new)
exec(compile(t, 'check.py', 'exec'))
P
