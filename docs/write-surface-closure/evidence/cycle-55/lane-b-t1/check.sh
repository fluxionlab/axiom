#!/usr/bin/env bash
# Positions of this step on src/ of 3292a25a, one-off: check.py of lane D's first step with the commit and the rows of this one. The commit of the last
# adjudication is the one the old opening of the row names; the openings, old and new, are as in c55-t1.py and are left out of the comparison.
# usage (repository root): check.sh BASE
set -uo pipefail
python3 -B - "$1" "TR-001,TR-112,TR-113,TR-114,TR-115,TR-116,TR-117,TR-118,TR-119,TR-120,TR-121,TR-128,TR-129,TR-130,TR-131,TR-132,TR-142,TR-143,TR-144,TR-164" <<'P'
t = open('docs/write-surface-closure/evidence/cycle-55/lane-d-r1/check.py', encoding='utf-8').read()
for old, new in (("'21e7066'", "'3292a25'"), (r'(SC-\d+)', r'(TR-\d+)'),
                 (r"    rev = re.findall(r'裁定：第 \d+ 圈，位置取自 ([0-9a-f]{7})', x)[-1]", "    rev = T['_BASE'].get(r, 'de04ad1')"),
                 (r"(tokens(re.sub(r'^裁定：第 \d+ 圈，位置取自 [0-9a-f]{7}。', '', s)) for s in (x, y))", "(tokens(opening(r, s, o)) for s, o in ((x, T['_OPENING'][rev][0]), (y, T['_NEW'] + T['_OPENING'][rev][1])))"),
                 ("def show(ts)", "def opening(r, s, o):\n    if not s.startswith(o): err(r, 'opening')\n    return s[len(o):]\ndef show(ts)")):
    assert t.count(old) == 1, old
    t = t.replace(old, new)
T = {}
exec(open('docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-t1.py', encoding='utf-8').read(), T)
exec(compile(t, 'check.py', 'exec'))
P
