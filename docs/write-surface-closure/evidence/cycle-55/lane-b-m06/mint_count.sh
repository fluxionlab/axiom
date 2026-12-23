#!/usr/bin/env bash
# The non-test calls of Cap::mint(): the command of population.md, section 1 (iii)-3. First on fb0990e; then before and after every commit
# that is not a merge and changed src/ outside tests between the start of M-06 (0ce7c06) and fb0990e, those of M-04 included.
# usage (repository root, bash): mint_count.sh
count() { git grep -n -E 'Cap::mint\(\)' "$1" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l | tr -d ' '; }
printf 'fb0990e\t%s, in %s files\n' "$(count fb0990e)" "$(git grep -l -E 'Cap::mint\(\)' fb0990e -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l | tr -d ' ')"
git log --reverse --no-merges --format=%h 0ce7c06..fb0990e -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | while read -r c; do
  printf '%s\t%s -> %s\t%s\n' "$c" "$(count "$c^")" "$(count "$c")" "$(git log -1 --format=%s "$c")"
done
echo "by file, before and after 8adf0d1:"
for c in 8adf0d1^ 8adf0d1; do git grep -c -E 'Cap::mint\(\)' "$c" -- src/runtime/business_transaction.mbt src/runtime/audit.mbt src/runtime/controller.mbt src/runtime/scheduler.mbt; done
