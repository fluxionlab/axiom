#!/usr/bin/env bash
# Review c36 censuses. Run from the repository root: bash <this> <rev>
# Prints each command before its output.
set -u
R=${1:-HEAD}
run() { echo "\$ $*"; eval "$@"; echo; }

echo "# 1. Cap::mint() in non-test, non-internal source on $R (B (7) mint-site list)"
run "git grep -c 'Cap::mint()' $R -- 'src/**/*.mbt' 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/internal/**' | awk -F: '{s+=\$3; print} END{print \"total\", s}'"

echo "# 2. Cap::mint() in tests (all packages) and in root-package tests on $R"
run "git grep -c 'Cap::mint()' $R -- '*_test.mbt' '*_wbtest.mbt' | awk -F: '{s+=\$3; n++} END{print \"files\", n, \"sites\", s}'"
run "git grep -c 'Cap::mint()' $R -- ':(glob)src/*_test.mbt' ':(glob)src/*_wbtest.mbt' README.mbt.md | awk -F: '{s+=\$3; print} END{print \"total\", s}'"

echo "# 3. Step (3) symbols called from root-package tests on $R: raw lines (indentation shows the nesting depth), then the enclosing top-level item"
run "git grep -nE 'register_computation\\(|register_handle\\(' $R -- ':(glob)src/*_test.mbt' ':(glob)src/*_wbtest.mbt'"
for loc in $(git grep -nE 'register_computation\(|register_handle\(' $R -- ':(glob)src/*_test.mbt' ':(glob)src/*_wbtest.mbt' | awk -F: '{print $2":"$3}'); do
  f=${loc%%:*}; l=${loc##*:}
  git show "$R:$f" | awk -v L="$l" -v F="$f" 'NR<=L && /^(pub |priv )?(async )?(test|fn|impl) /{h=NR": "substr($0,1,100)} NR==L{print F":"L"\t<- "h}'
done
echo

echo "# 4. The R-07 branch-1 unit: set_internal_state inside a test callback in the root package"
run "git grep -n 'set_internal_state' $R -- ':(glob)src/*_test.mbt' ':(glob)src/*_wbtest.mbt'"

echo "# 5. Kernel caller of register_computation that step (3) gates (D-11 (i) premise)"
run "git grep -n 'register_computation(' $R -- 'src/async_computations/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'"

echo "# 6. README direct writes through Controller or ManagedRuntime (wctx. lines are interaction-internal)"
run "git grep -nE '\\.(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\\(' $R -- README.mbt.md | grep -v 'wctx\\.' | wc -l"

echo "# 7. Baseline test files with .controller.<direct write>( (contract 3 B rule 5 must not touch them)"
run "git grep -lE '\\.controller\\.(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\\(' e225a67 -- '*_test.mbt' '*_wbtest.mbt'"

echo "# 8. N-25: callers of ERStorage::atomic_compare_and_set_in_tx outside tests on $R"
run "git grep -n 'atomic_compare_and_set_in_tx(' $R -- 'src/**/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'"
for loc in src/runtime/controller.mbt:960 src/storage/atomic.mbt:693 src/storage/atomic.mbt:753; do
  f=${loc%%:*}; l=${loc##*:}
  git show "$R:$f" | awk -v L="$l" -v F="$f" 'NR<=L && /^(pub )?(async )?fn /{h=NR": "$0} NR==L{print F":"L"\t<- "h}'
done
echo

echo "# 9. Design size at each snapshot (lines, bytes)"
for d in docs/write-surface-closure/evidence/snapshots/*/; do
  printf "%s\t%s\t%s\n" "$(basename "$d")" "$(wc -l < "$d/write-surface-closure.md")" "$(wc -c < "$d/write-surface-closure.md")"
done | sort -k3 -n
