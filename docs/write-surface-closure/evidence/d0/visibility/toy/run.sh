#!/usr/bin/env bash
# Re-runs every cross-module experiment of this directory. Copy the directory
# somewhere outside the repository first; the script rewrites app/src/main.
#   cp -R toy /tmp/toy && cd /tmp/toy && bash run.sh
# A-series: can a module that depends on the library reach the capability?
# L-series: which ways of handing the capability out can that module exploit?
# In-module controls: lib/src/comp/comp_test.mbt and lib/src/root_test.mbt mint
# the capability from a blackbox test; `moon -C lib test` must pass.
set -u
cd "$(dirname "$0")"
pass=0; bad=0
for d in attacks/*/; do
  id=$(basename "$d")
  want=$(sed -n 1p "$d/expect"); pat=$(sed -n 2p "$d/expect"); title=$(sed -n 3p "$d/expect")
  cp "$d/moon.pkg" app/src/main/moon.pkg; cp "$d/main.mbt" app/src/main/main.mbt
  out=$(moon -C app check --target native 2>&1); code=$?
  if [ "$want" = ok ]; then
    if [ $code -eq 0 ]; then verdict="as expected: compiles"; pass=$((pass+1)); else verdict="UNEXPECTED: rejected"; bad=$((bad+1)); fi
  else
    if [ $code -ne 0 ] && printf '%s' "$out" | grep -q "$pat"; then verdict="as expected: rejected"; pass=$((pass+1)); else verdict="UNEXPECTED: exit $code, pattern '$pat' not matched"; bad=$((bad+1)); fi
  fi
  echo "=== $id $title"
  echo "    expectation: $want ${pat:+(output matches '$pat')}; exit code $code; $verdict"
  printf '%s\n' "$out" | grep -E "Error: \\[|Cannot import|Finished|Failed with|╰─" | cut -c1-200 | sed 's/^/    | /'
done
cp attacks/A0/moon.pkg app/src/main/moon.pkg; cp attacks/A0/main.mbt app/src/main/main.mbt
echo "=== in-module control: moon -C lib test --target native"
moon -C lib test --target native 2>&1 | grep -E "Total tests|rror" | sed 's/^/    | /'
echo "=== A8 a module named with the library's path as prefix (exp/lib/ext) imports the internal package"
cp moon.work moon.work.saved; cp moon.work.with-sub moon.work
out=$(moon -C sub check --target native 2>&1); code=$?
cp moon.work.saved moon.work; rm moon.work.saved
if [ $code -ne 0 ] && printf '%s' "$out" | grep -q "Cannot import internal package"; then echo "    exit code $code; as expected: rejected"; pass=$((pass+1)); else echo "    UNEXPECTED: exit $code"; bad=$((bad+1)); fi
printf '%s\n' "$out" | grep -E "Cannot import" | cut -c1-200 | sed 's/^/    | /'
echo "summary: $pass as expected, $bad unexpected"
