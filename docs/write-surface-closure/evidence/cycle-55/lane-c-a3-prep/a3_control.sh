#!/usr/bin/env bash
# Control of a3.sh: a target with one authorization check less. The check of ComputationContext::atomic_delta_owned is taken out in a clone and
# committed there; a3.sh runs on that commit. Every row that reaches this method has to drop out by itself (verdict other-writes), and no row may
# go with a group, since condition (1) of B3 fails.
# usage (repository root): [P2_LOCK=<file>] [EXCLUDE_MORE=<tsv>] bash docs/write-surface-closure/evidence/cycle-55/lane-c-a3-prep/a3_control.sh <commit> <scratch dir> <out dir> <a3-rows.txt of the run without the change>
set -uo pipefail
H=docs/write-surface-closure/evidence/cycle-55/lane-c-a3-prep; M4=$1
mkdir -p "$2" "$3"; W=$(cd "$2" && pwd); OUT=$(cd "$3" && pwd); BASE=$(cd "$(dirname "$4")" && pwd)/$(basename "$4")
NM=$PWD; until [ -d "$NM/node_modules" ] || [ "$NM" = / ]; do NM=$(dirname "$NM"); done
[ -n "${EXCLUDE_MORE:-}" ] && EXCLUDE_MORE=$(cd "$(dirname "$EXCLUDE_MORE")" && pwd)/$(basename "$EXCLUDE_MORE") && export EXCLUDE_MORE
rm -rf "$W/variant"; git clone -q -s . "$W/variant" && cd "$W/variant" || exit 2
git checkout -q --detach HEAD; git rm -rq src && git checkout -q "$M4" -- src || exit 2
python3 -I - <<'PY' || exit 2
p = 'src/runtime/protocol.mbt'
s = open(p, encoding='utf-8').read()
a = s.index('pub async fn ComputationContext::atomic_delta_owned(')
gone = '    self.authorize_write(\n      RecordColumns(record=entity_name, columns=given_columns(deltas)),\n    )\n'
assert s[a:s.index('///|', a)].count(gone) == 1
i = s.index(gone, a)
open(p, 'w', encoding='utf-8').write(s[:i] + s[i + len(gone):])
PY
git -c user.name=a3 -c user.email=a3@localhost commit -q --no-verify -am "variant: atomic_delta_owned does not ask the rule"
git diff "$M4" HEAD -- src > "$OUT/variant.diff"
ln -s "$NM/node_modules" node_modules
bash $H/a3.sh HEAD "$W" "$OUT" > /dev/null; r=$?
python3 -I - "$BASE" "$OUT/a3-rows.txt" $r <<'PY' | tee "$OUT/control.txt"
import collections, sys
read = lambda p: {f[0]: f for f in (l.rstrip('\n').split('\t') for l in open(p, encoding='utf-8')) if len(f) == 7}
base, var = read(sys.argv[1]), read(sys.argv[2])
want = {i for i, f in base.items() if 'atomic_delta_owned' in f[4].split(',')}
out = {i for i, f in var.items() if f[2] == 'other-writes'}
print('verdicts without the change:', dict(collections.Counter(f[2] for f in base.values())), '; with it:', dict(collections.Counter(f[2] for f in var.values())))
print(f'rows that reach atomic_delta_owned: {len(want)}; rows that drop out by themselves: {len(out)}; the same rows: {want == out}')
print(' '.join(sorted(out)))
print('rows that still go with a group:', sum(f[6] != 'left' for f in var.values()), '; exit of a3.sh:', sys.argv[3])
ok = want and want == out and all(f[6] == 'left' for f in var.values()) and sys.argv[3] == '1'
print('control:', 'passed' if ok else 'FAILED')
sys.exit(not ok)
PY
exit "${PIPESTATUS[0]}"
