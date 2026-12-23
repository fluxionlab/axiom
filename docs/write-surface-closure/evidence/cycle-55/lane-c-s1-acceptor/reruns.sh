#!/usr/bin/env bash
# The outputs the rows cite for "one place" and "0 places", again on 62b9c9bf: what differs from the commit they were taken on, positions masked.
# usage (repository root): reruns.sh
set -u
E=docs/write-surface-closure/evidence/cycle-55; O=9b829e7b; N=62b9c9bf
mask() { sed -E 's/^[0-9a-f]{7,8}://; s/:[0-9]+(-[0-9]+)?/:N/g; s/(9b829e7b?|62b9c9bf?)/COMMIT/g'; }
same() { echo "## $1"; diff <(mask <<<"$2") <(mask <<<"$3") && echo "same, $(wc -l <<<"$3" | tr -d ' ') lines"; }
st() { python3 -B $E/lane-c-a4a/statements.py $1; }
re() { python3 -B $E/lane-c-a2/reached.py $1 2>&1; }
gr() { git grep -n -E "$2" $1 -- src/async_computations ':!*test.mbt' ':!*engine_schema.mbt'; }
same "statements.py (TR-007 to TR-012)" "$(st $O)" "$(st $N)"
same "reached.py (rows of A2)" "$(re $O)" "$(re $N)"
same "checks.txt: every place an engine reaches for its schema (TR-017, TR-031, TR-037)" "$(gr $O '(self|engine|outbox)[.]schema([^_a-z]|$)')" "$(gr $N '(self|engine|outbox)[.]schema([^_a-z]|$)')"
echo "## checks.txt: reads that go around the comparison"; gr $N '[.]schema[.](schema|table_map)' | wc -l
echo "## places that build a ControllerBoundHook, outside the tests"; git grep -n -E 'ControllerBoundHook::\{' $N -- src ':!*test.mbt'
