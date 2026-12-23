#!/usr/bin/env bash
# The non-test calls of Cap::mint() on a commit: the command of population.md, section 1 (iii)-3. On fb0990e, and before and after each
# commit of M-06 that changed src/runtime outside its tests.
# usage (repository root, bash): mint_count.sh
count() { git grep -n -E 'Cap::mint\(\)' "$1" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l | tr -d ' '; }
for c in 1c2326a 29a0dd0 8adf0d1 ace75ac aecb16b a5ecbc5; do
  printf '%s\t%s -> %s\t%s\n' "$c" "$(count "$c^")" "$(count "$c")" "$(git log -1 --format=%s "$c")"
done
printf 'fb0990e\t%s, in %s files\n' "$(count fb0990e)" "$(git grep -l -E 'Cap::mint\(\)' fb0990e -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l | tr -d ' ')"
for c in 8adf0d1^ 8adf0d1; do git grep -c -E 'Cap::mint\(\)' "$c" -- src/runtime/business_transaction.mbt src/runtime/audit.mbt src/runtime/controller.mbt src/runtime/scheduler.mbt; done
