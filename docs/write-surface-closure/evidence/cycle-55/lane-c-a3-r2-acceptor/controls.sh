#!/usr/bin/env bash
# Counter-controls of the acceptance for the tools of step (8), not those of the worker. In a clone of <rev>; no test is run: a stub stands in for `moon`.
# usage: bash controls.sh <checkout> <rev> <new scratch dir>
set -uo pipefail
R=$1; V=$2; mkdir "$3" || exit 2; S=$(cd "$3" && pwd)
git clone -q --shared "$R" "$S/c" && cd "$S/c" && git -c advice.detachedHead=false checkout -q --detach "$V" || exit 2
D=docs/write-surface-closure; E=$D/evidence; O=$E/cycle-54/lane-a; H=$E/cycle-55/lane-c-a3-prep; export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$S/h/.moon/bin"; cat > "$S/h/.moon/bin/moon" <<'M'
#!/usr/bin/env bash
[ "$1" = test ] || { echo "stub: $*" >&2; exit 9; }
f=${!#}; t=$3; w=$(grep "^$t $f " "$REAL" | cut -d' ' -f3-)
case "$MODE:$t:$f" in
  first:native:src/computation_state_scope_test.mbt) echo "Total tests: 8, passed: 7, failed: 1."; exit 2;;
  last:js:src/migration/hard_delete_output_wbtest.mbt) echo "Total tests: 4, passed: 3, failed: 1."; exit 2;;
  build:*) echo "Error: [4118]"; exit 1;;
  exit:js:src/computation_timer_test.mbt) echo "$w"; exit 1;;
  *) echo "$w";;
esac
M
chmod +x "$S/h/.moon/bin/moon"; cp $O/b3/p2-run.txt "$S/real.txt"; export REAL=$S/real.txt
clean() { git checkout -q -- . ; }
echo "== A p2-run.sh, a stub instead of the tests"
for m in pass first last build exit; do MODE=$m HOME=$S/h bash $O/b3/p2-run.sh 3292a25 "$S/p" > "$S/l" 2>&1; echo "$m: exit $?; $(sed -n '/^P2 FAILED/,$p' "$S/l" | head -2 | tr '\n' ' ')$([ $m = pass ] && cmp $O/b3/p2-run.txt "$S/real.txt" && echo same output as committed)"; clean; done
echo "== B P2_KEEP: another source; an output with a failure, committed; the same source by another name"
other=$(git log --format=%h -n1 3292a25a^ -- src); P2_KEEP=d568527e bash $O/b3/p2-run.sh "$other" "$S/p"; echo "exit $?"
sed -i '' '5s/passed: 9, failed: 0/passed: 8, failed: 1/' $O/b3/p2-run.txt; git -c user.name=x -c user.email=x@localhost commit -q --no-verify -am x; P2_KEEP=HEAD bash $O/b3/p2-run.sh 3292a25 "$S/p"; echo "exit $?"; git reset -q --hard "$V"
sed -i '' '2d' $O/b3/p2-run.txt; git -c user.name=x -c user.email=x@localhost commit -q --no-verify -am x; P2_KEEP=HEAD bash $O/b3/p2-run.sh 3292a25 "$S/p"; echo "exit $?"; git reset -q --hard "$V"
echo "== C derive-m4.sh and a3.sh with APPLY=1, the first file failing"
MODE=first HOME=$S/h bash $O/derive-m4.sh 3292a25 "$S/w" | tail -3; echo "exit ${PIPESTATUS[0]}"; clean
MODE=first HOME=$S/h REDO=1 APPLY=1 bash $H/a3.sh 3292a25a "$S/a" "$S/ao" 2>&1 | tail -2; echo "exit ${PIPESTATUS[0]}; written: $(git status --short | wc -l | tr -d ' ')"
echo "== D closing_rows.py"
cr() { python3 -B $O/closing_rows.py > "$S/cr"; echo "$1: exit $?; $(grep -E '^(TR-165|TR-167)' "$S/cr" | cut -f1,5 | tr '\t\n' ' ;') others FAIL $(grep -vE '^(TR-165|TR-167|#)' "$S/cr" | cut -f5 | grep -c FAIL)"; clean; }
cr "as committed"
printf '\n///|\npub async fn Scheduler::propagate_with_async_hooks(self : Scheduler) -> Unit { }\n' >> src/runtime/loan.mbt; cr "a second declaration, public, in another file"
sed -i '' -E 's/^(async )?fn Scheduler::initialize_all_with_async_hooks\(/pub(all) &/' src/runtime/scheduler.mbt; cr "pub(all)"
sed -i '' -E 's/Scheduler::initialize_all_with_async_hooks\(/Scheduler::initialize_all_quietly(/' src/runtime/scheduler.mbt; cr "the function of TR-165 renamed away, no pub"
