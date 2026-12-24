#!/usr/bin/env bash
# Controls of the tools changed in this step. Works in a clone of HEAD under <scratch dir>; nothing of this checkout is written. No PostgreSQL: the tests
# of P2 are not run, a stub stands in for `moon` (the scripts take it from $HOME/.moon/bin) and prints the line a passing, failing or crashed run prints.
# usage (repository root, HEAD committed): bash docs/write-surface-closure/evidence/cycle-55/lane-c-a3-r2/controls.sh <new scratch dir> <lane D rev>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
D=docs/write-surface-closure; E=$D/evidence; O=$E/cycle-54/lane-a; H=$E/cycle-55/lane-c-a3-prep
R=$(git rev-parse --show-toplevel); mkdir "$1" || exit 2; S=$(cd "$1" && pwd); LD=$2
{
git clone -q -s "$R" "$S/c"; cd "$S/c" || exit 2
M=$(cat $O/population/m4.txt); echo "# documents of $(git -C "$R" rev-parse --short=8 HEAD), target $M"
mkdir -p "$S/stub/.moon/bin"
cat > "$S/stub/.moon/bin/moon" <<'M'
#!/usr/bin/env bash
[ "$1" = test ] || exit 0
f=${!#}; case "${STUB:-pass}:$3:$f" in
  fail:js:src/settled_sequence_value_test.mbt) echo "Total tests: 7, passed: 6, failed: 1."; exit 1;;
  crash:js:src/settled_sequence_value_test.mbt) echo "error: linking failed"; exit 1;;
  none:js:src/settled_sequence_value_test.mbt) echo "Total tests: 0, passed: 0, failed: 0.";;
  *) echo "Total tests: 7, passed: 7, failed: 0.";;
esac
M
chmod +x "$S/stub/.moon/bin/moon"
echo "== 1 p2-run.sh: every file passes / one fails / one prints no count / one runs no test"
for s in pass fail crash none; do STUB=$s HOME=$S/stub bash $O/b3/p2-run.sh "$M" "$S/p2" > "$S/p2.log" 2>&1; r=$?; echo "$s: exit $r; $(sed -n '/^P2 FAILED/,$p' "$S/p2.log" | tr '\n' ' ')"; done
git checkout -q -- $O
echo "== 2 derive-m4.sh and a3.sh with one failing file"
STUB=fail HOME=$S/stub bash $O/derive-m4.sh "$M" "$S/w"; echo "derive-m4.sh exit $?"
git checkout -q -- $O
STUB=fail HOME=$S/stub REDO=1 APPLY=1 bash $H/a3.sh "$M" "$S/a" "$S/ao" 2>&1; echo "a3.sh exit $?"; echo "files changed by it: $(git status --short | wc -l | tr -d ' ')"
echo "== 3 closing_rows.py: a function made private is public again in the source, the interface file not generated again"
one() { python3 -B $O/closing_rows.py > "$S/cr.txt"; echo "$1: exit $?; $(grep -E '^(TR-165|TR-167)' "$S/cr.txt" | cut -f1,3,5 | tr '\t\n' ' ;')"; }
one "as it is"
git show 17334820:$O/closing_rows.py > "$S/old.py"
for n in initialize_all_with_async_hooks propagate_with_async_hooks; do
  sed -i '' -E "s/^((async )?fn Scheduler::$n\()/pub \1/" src/runtime/scheduler.mbt; echo "$(git diff --stat -- src | tail -1)"; one "$n public"
  echo "the command before this step: $(python3 -B "$S/old.py" | grep -E '^(TR-165|TR-167)' | cut -f1,3,5 | tr '\t\n' ' ;')"
  git checkout -q -- src; done
echo "== 4 disposition.py with the bases of lane D ($(git rev-parse --short=8 "$LD")) in the generator: rows of appendix H that differ from this tree"
cp $D/population.md "$S/before.md"
for f in $(git diff --name-only --diff-filter=A HEAD..."$LD" -- $E/cycle-6/derive/classified.d); do git show "$LD:$f" > "$f"; echo "with $(basename "$f")"; done
bash $E/cycle-30/regen.sh WORKTREE "$S/g" | tail -1
h() { sed -n '/^## 附录 H/,$p' "$1" | grep -E '^\| `(TR|HX|SC|OV|AD|SW|SN)-'; }
diff <(h "$S/before.md") <(h "$S/g/population.md") | grep '^>' | cut -c3- | cut -c1-420
true
} 2>&1 | sed "s#$S/##g; s#$R/##g"
