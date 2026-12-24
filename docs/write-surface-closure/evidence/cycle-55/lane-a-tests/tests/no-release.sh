# usage (in a clone of the merged code): no-release.sh <native|js>: takes away one release at a time, with watchdogs of 3 s that say when they fire
R=src/runtime/business_transaction
while read -r f n; do
  git checkout -q -- src; python3 -I "$(dirname "$0")/watchdogs.py" > /dev/null
  # the first script adds one line above the line of the release in the files that hold a watchdog
  l=$(grep -nE '(\.go|go\.val) = true$' "$f" | sed -n "${n}p" | cut -d: -f1)
  sed -i '' -E "${l}s/(\.go|go\.val) = true/\1 = false/" "$f"
  moon test --target "$1" "$f" > .git/out 2>&1
  echo "== $1 $f:$(git diff -U0 -- "$f" | grep -c '^+[^+]') release $n: $(grep -a '^Total\|^Error' .git/out | head -1) watchdogs $(grep -ac 'ZZ watchdog' .git/out)"
  grep -a '^\[fluxionlab.* failed' .git/out | sed -E 's/.*\("(.*)"\) failed: (.*)/     ("\1") \2/' | cut -c1-230
done <<L
src/computation_context_kept_test.mbt 1
src/computation_context_kept_test.mbt 2
src/computation_context_kept_test.mbt 3
${R}_running_dispatch_test.mbt 1
${R}_savepoint_scope_test.mbt 1
${R}_savepoint_scope_test.mbt 2
${R}_scope_kept_test.mbt 1
${R}_scope_kept_test.mbt 2
${R}_cancelled_test.mbt 1
L
git checkout -q -- src
