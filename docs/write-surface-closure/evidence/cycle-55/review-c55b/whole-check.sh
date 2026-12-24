#!/bin/bash
# The whole check after the three lanes are merged (review c55b). Run it at the root of a clean clone of the commit to be checked, with nothing
# but the rows changed since; the source is read at M4. usage: whole-check.sh <M4> <work dir outside the clone>
# Not repeated, because they read only the source of M4 and have been run there: P2, the climb of B(7), the F-15 lists, the two gates of cycles 25 and 34.
set -u
M4=$1; W=$2; H=$(cd "$(dirname "$0")" && pwd); D=docs/write-surface-closure; A=$D/evidence/cycle-54/lane-a; export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$W/seg" "$W/p1"; bad=0; step(){ echo; echo "== $*"; }; end(){ echo "exit $1"; [ "$1" = 0 ] || bad=1; }
step "1 population.md is what the generator gives"; bash $D/evidence/cycle-30/regen.sh WORKTREE "$W/regen" > "$W/regen.log" 2>&1; end $?; tail -4 "$W/regen.log"; cmp "$W/regen/population.md" $D/population.md && echo same || bad=1
step "2 the source is M4 but for comments, the interface files to the byte"; git diff --quiet "$M4" HEAD -- "*.mbti" && echo "interface files the same" || { echo "stopped: an interface file is not that of M4"; exit 3; }; python3 "$H/code_same.py" "$M4" HEAD | tee "$W/code.txt" | tail -1; grep -q "code: 0" "$W/code.txt" || { echo "stopped: the source is not M4"; exit 3; }
# the scripts of the derivation want src/ to be M4 to the byte; the tests and comments changed since are put back at the end
git restore --source="$M4" --staged --worktree -- src; trap 'git restore --source=HEAD --staged --worktree -- src' EXIT
step "3 derivation and P1 on M4"; TMPDIR=$W/p1 bash $A/p1/run.sh "$M4" > "$W/p1.log" 2>&1; end $?; grep -E '^entries' "$W/p1.log"; T=$(dirname "$(find "$W/p1" -name all-edges2.tsv -path '*tables*' | head -1)"); echo "tables $T"
step "4 members without a row"; python3 "$H/rows_here.py" "$W/rows.json"; python3 "$H/members.py" "$W/rows.json" "$T" "$M4"; end $?
step "5 appendix F on M4"; git show "$M4:src/storage/pkg.generated.mbti" > "$W/storage.mbti"; python3 "$H/appendix_f.py" "$T" $D/population.md "$W/storage.mbti"; end $?
step "6 closing rows"; python3 $A/closing_rows.py > "$W/closing.txt"; end $?; grep -c FAIL "$W/closing.txt"
step "7 the four things of D-19, and whether they agree"; python3 "$H/agree.py" "$W/rows.json" "$T" "$W/p1.log" $D/population.md "$M4"; end $?
python3 "$H/agree_controls.py" "$H/agree.py" "$W/rows.json" "$T" "$W/p1.log" $D/population.md "$M4" "$W" | tail -1
step "8 rows that write through the storage and do not cite appendix F"; python3 "$H/storage_writes.py" "$W/rows.json" "$T" "$W/p1.log"; end $?
step "9 what a basis cites exists"; python3 "$H/refs.py" "$W/rows.json" HEAD; end $?
step "10 rows to be adjudicated again on M4"; python3 -c "
import json;T=json.load(open('$W/rows.json'));print(','.join(k for k,t in T.items() if t['file']!='population.md' or not t['cls'].startswith('本项关闭') or '保留' in t['cls']))" > "$W/ids.txt"
python3 "$H/carry_all.py" HEAD $D/evidence/cycle-34/bases.tsv "$M4" "$W/seg" "$(cat "$W/ids.txt")" > "$W/carry.txt"; end $?; grep -E '^# (重裁|读不出|沿用)' "$W/carry.txt" | cut -c1-300
step "11 sentences on what the application cannot call"; bash $D/evidence/cycle-55/lane-d-u2/facts.sh 2>&1 | sed -n '/^== 8/,/^-- the same/p' | grep -v '^-- '
echo; echo "a step that did not exit 0: $bad"
