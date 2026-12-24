#!/usr/bin/env bash
# Batch A3 on a target commit, in one command: step (7) of M-04 (P1, P2, B3, what is left, the batches: cycle-54/lane-a/derive-m4.sh), which rows of A3 go
# with a group and which are left, the bases of the first with every position taken on the target, population.md generated from them, and the checks of both.
# It works in a clone under <scratch dir>; this checkout is read (HEAD, committed) and not written, unless APPLY=1.
# usage (repository root):
#   [P2_LOCK=<file>] [P2_KEEP=<rev>] [REDO=1] [CYCLE=<n>] [EXCLUDE_MORE=<tsv>] [APPLY=1] bash docs/write-surface-closure/evidence/cycle-55/lane-c-a3-prep/a3.sh <commit> <scratch dir> <out dir>
#   CYCLE         the cycle written into the marker of the bases; default: the current one of the design document
#   EXCLUDE_MORE  rows added to the exclusion table of P1 in the clone, for a trial before they are accepted into the table itself; the result says so
#   REDO=1        batch A3 is in the documents already: its rows are taken out in the clone first (class and basis; nothing else), then made again
#   P2_KEEP=<rev> the probes of P2 are not run: b3/p2-run.sh proves that the output committed in <rev> is of the same source and the same probes
#   APPLY=1       when every check passed and EXCLUDE_MORE added nothing: the outputs of step (7), the generator input and population.md are put into this checkout
# exit 0: every check passed. 1: a check failed, or no row can go with a group. 2: not run.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
D=docs/write-surface-closure; E=$D/evidence; O=$E/cycle-54/lane-a; H=$E/cycle-55/lane-c-a3-prep
R=$(git rev-parse --show-toplevel); cd "$R" || exit 2
git diff --quiet HEAD -- $D || { echo "commit $D first: the clone takes it from HEAD"; exit 2; }
M4=$(git rev-parse --short=7 "$1^{commit}") || exit 2
mkdir -p "$2" "$3"; W=$(cd "$2" && pwd); OUT=$(cd "$3" && pwd); T0=$(date +%s)
CYCLE=${CYCLE:-$(sed -nE 's#^cycle: ([0-9]+)/.*#\1#p' $D/write-surface-closure.md | head -1)}
NM=$R; until [ -d "$NM/node_modules" ] || [ "$NM" = / ]; do NM=$(dirname "$NM"); done
MORE=; [ -n "${EXCLUDE_MORE:-}" ] && MORE=$(cd "$(dirname "$EXCLUDE_MORE")" && pwd)/$(basename "$EXCLUDE_MORE")
bad=0; say() { echo "$*"; }; check() { if [ "$1" = 0 ]; then say "ok    $2"; else say "FAIL  $2"; bad=1; fi; }
{
say "# batch A3 on $M4, cycle $CYCLE, documents of $(git rev-parse --short=8 HEAD)"
rm -rf "$W/clone" "$W/work"; git -c advice.detachedHead=false clone -q -s "$R" "$W/clone"; cd "$W/clone" || exit 2
git -c advice.detachedHead=false checkout -q --detach "$(git -C "$R" rev-parse HEAD)"; git rm -rq src && git checkout -q "$M4" -- src || exit 2
added=0
if [ -n "$MORE" ]; then while IFS= read -r l; do case $l in '#'*|'') continue;; esac
  cut -f1 $E/cycle-53/lane-a/p1/exclusion.tsv | grep -qxF "$(echo "$l" | cut -f1)" || { echo "$l" >> $E/cycle-53/lane-a/p1/exclusion.tsv; added=$((added + 1)); say "exclusion added for this run, not accepted yet: $l"; }; done < "$MORE"; fi
if [ "${REDO:-}" = 1 ]; then
  rm $E/cycle-6/derive/classified.d/c$CYCLE-a3.py && python3 -B $H/a3_undo.py && bash $E/cycle-30/regen.sh WORKTREE "$W/undone" > "$W/undone.log" 2>&1
  tail -1 "$W/undone.log" | grep -qx 'violations 0' && cp "$W/undone/population.md" $D/population.md || { say "the rows of A3 could not be taken out"; exit 2; }
fi
git -c user.name=a3 -c user.email=a3@localhost commit -q --allow-empty --no-verify -am "src of $M4"
[ -d "$NM/node_modules" ] && ln -s "$NM/node_modules" node_modules
bash $O/derive-m4.sh "$M4" "$W/work" > "$W/derive.log" 2>&1; r=$?; cp "$W/derive.log" "$OUT/derive.log"
[ $r = 0 ] || { say "step (7) stopped, exit $r:"; cat "$W/derive.log"; say "result: not to be handed in"; exit 1; }
say "step (7) took $(( $(date +%s) - T0 )) s; every part exits 0 but: $(grep -vE ' exit 0$' "$W/derive.log" | paste -sd ';' - | grep . || echo none)"
for f in p1/p1.txt b3/p2-run.txt b3/b3.txt closing-rows.txt population/unadjudicated.txt population/batches.tsv population/carry-segments.txt population/carry-calibration.txt; do
  mkdir -p "$OUT/step7/$(dirname $f)"; cp $O/$f "$OUT/step7/$f"; done
cp $O/p1/exclusion-carry.txt "$OUT/step7/p1/"
r=0; for x in "p1" "exclusion carry" "f15" "b7" "closing rows" "carry" "carry of the rows of step (8)" "m04-initial" "ungated storage symbols" "p2" "ids" "b3"; do grep -qxF "$x exit 0" "$W/derive.log" || { say "  $x: no exit 0"; r=1; }; done
check $r "every part of step (7) but the batches exits 0"
awk '/^## entries all/{p=1} p' $O/p1/p1.txt > "$W/p1-all.txt"
grep -qx '(p1t.py exit 0)' "$W/p1-all.txt" && ! grep -qE '^(REPORT|EXCLUSION-NOT-APPLIED)' "$W/p1-all.txt"; check $? "P1 from all entries reports nothing, every exclusion is used once"
grep -q '^# not the same: 0 ' $O/p1/exclusion-carry.txt; check $? "every excluded declaration reads as when its reason was read"
! cut -f5 $O/closing-rows.txt | grep -qx FAIL && grep -q '^# 加闸 ok' $O/closing-rows.txt; check $? "no closing row fails"
[ "$(grep -c '^# over the limit' $O/population/batches.tsv)" = "$(sed -nE 's/.*problems ([0-9]+)$/\1/p' $O/population/batches.tsv)" ]; check $? "every row left is in one batch, batches in order (a batch over the limit is printed below and not a failure here)"
grep -m2 '^REPORT' $O/p1/p1.txt | sed 's/^/P1: /'
grep -h '^unadjudicated-m04-rows' $O/population/unadjudicated.txt; tail -1 $O/population/batches.tsv; grep '^# over\|^# twice\|^# order' $O/population/batches.tsv
rm -f "$OUT"/c*-a3.py "$OUT/population.diff" "$OUT/a3-additions.tsv"
python3 -B $H/a3_rows.py "$M4" "$CYCLE" "$W/work/p1/p1-$M4/tv" "$W/work/seg" $H/a3-planned.txt "$OUT"; r=$?
check $r "a3_rows.py: rows go with a group"
if [ $r = 0 ]; then
  F=c$CYCLE-a3.py; [ $F = c55-a3.py ] || mv "$OUT/c55-a3.py" "$OUT/$F"
  cp "$OUT/$F" $E/cycle-6/derive/classified.d/
  python3 -B $H/a3_additions.py "$OUT/a3-additions.tsv" "$M4"; check $? "the rows of population-additions.md are filled in"
  bash $E/cycle-30/regen.sh WORKTREE "$W/regen" > "$W/regen.log" 2>&1; tail -1 "$W/regen.log"
  git diff --no-index --unified=0 $D/population.md "$W/regen/population.md" > "$OUT/population.diff"
  cp "$W/regen/population.md" $D/population.md
  bash $E/cycle-30/regen.sh WORKTREE "$W/regen2" > "$W/regen2.log" 2>&1
  grep -q ': identical' "$W/regen2.log" && grep -qx 'violations 0' "$W/regen2.log"; check $? "population.md generated again is the same, violations 0"
  python3 -B - "$OUT/$F" "$W/regen/population.md" "$OUT/a3-additions.tsv" <<'PY'
import re, subprocess, sys
g = {'GROUPS': [], 'ROWS': {}}
exec(open(sys.argv[1], encoding='utf-8').read(), g)
P = 'docs/write-surface-closure/population.md'
old = subprocess.run(['git', 'show', 'HEAD:' + P], capture_output=True, text=True, check=True).stdout.split('\n')
new = open(sys.argv[2], encoding='utf-8').read().split('\n')
rid = lambda l: (re.match(r'^\| `?([A-Z]{2}-\d+)`? \|', l) or [None, None])[1]
changed = {rid(l) for l in set(new) ^ set(old)} - {None}
# a basis may name rows in one place only: the one sentence on what follows a write, and there only rows of appendix F
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as dp
F = set()
for l in open(P, encoding='utf-8').read().split('\n## 附录 F.')[1].split('\n## 附录 G.')[0].split('\n'):
    x = dp.split_row(l) if l.startswith('| `') else []
    if len(x) == 8:
        F.add(x[1] if x[1].startswith('SW-') else x[0])
SAYS = re.compile(r'生命周期后果：(没有；)?附录 F ([^。]*?) (?:各)?行(?:「由声明决定」的全部对象|除点名的记录外没有别的对象)。')
def cites(b):
    m = SAYS.findall(b)
    return len(m) != 1 or b.count('生命周期后果') != 1 or not set(m[0][1].split('、')) <= F or bool(re.search(r'\b(TR|HX|SC|OV|AD|SN|SW)-\d{3}', SAYS.sub('', b)))
bases = {i: v[3] for i, v in g['ROWS'].items()} | {l.split('\t')[0]: l.rstrip('\n').split('\t')[2] for l in open(sys.argv[3], encoding='utf-8')}
cited = sorted(i for i, b in bases.items() if cites(b))
print(f'rows of population.md that changed: {len(changed)}; not of A3: {sorted(changed - set(g["ROWS"]))}; bases without the one sentence that cites appendix F, or that cite another row: {len(cited)}')
A = 'docs/write-surface-closure/population-additions.md'
olda = subprocess.run(['git', 'show', 'HEAD:' + A], capture_output=True, text=True, check=True).stdout.split('\n')
adds = {l.split('\t')[0] for l in open(sys.argv[3], encoding='utf-8')}
chga = {rid(l) for l in set(open(A, encoding='utf-8').read().split('\n')) ^ set(olda)}
print(f'rows of population-additions.md that changed: {" ".join(map(str, sorted(chga, key=str))) or "-"}')
sys.exit(changed != set(g['ROWS']) or bool(cited) or chga != adds)
PY
  check $? "the rows that changed are the rows of the groups, and each cites rows of appendix F in one sentence and no other row"
  python3 -B $H/a3_p2.py "$OUT/$F" "$OUT/a3-additions.tsv"; check $? "each basis says once which request kinds P2 covers: those of the rule branches it cites, and those of a context it lends and of the output"
  python3 -B $O/population/positions.py > "$W/positions.txt"; r=$?; tail -1 "$W/positions.txt"; check $r "every position in a basis of step (8) names a line of code"
  python3 -B $O/population/unadjudicated.py WORKTREE | grep '^unadjudicated-m04-rows' | sed 's/$/ with these bases in place/'
fi
say "took $(( $(date +%s) - T0 )) s"
if [ "${APPLY:-}" = 1 ]; then
  if [ $bad = 0 ] && [ $added = 0 ]; then cp -R $O/. "$R/$O/"; mkdir -p "$R/$H/m4"; cp "$OUT/a3-left.txt" "$OUT/a3-rows.txt" "$OUT/a3-appendix-f.tsv" "$OUT/a3-via.txt" "$OUT/a3-hosts.txt" "$R/$H/m4/"; cp "$OUT/$F" "$R/$E/cycle-6/derive/classified.d/"; cp $D/population.md $D/population-additions.md "$R/$D/"; say "applied to $R"
  else say "NOT applied: failed checks $bad, exclusions not accepted yet $added"; bad=1; fi
fi
[ $bad = 0 ] && say "result: every check passed$([ $added = 0 ] || echo ", with $added exclusion(s) that are not accepted yet")" || say "result: not to be handed in"
exit $bad
} 2>&1 | sed "s#$W/##g; s#$R/##g" | tee "$OUT/run.txt"
r=${PIPESTATUS[0]}
[ "${APPLY:-}" = 1 ] && [ "$r" = 0 ] && cp "$OUT/run.txt" "$R/$H/m4/"
exit "$r"
