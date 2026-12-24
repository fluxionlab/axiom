#!/usr/bin/env bash
# F-15 three lists (design D-11, F-15; population.md section 1 (iii)), re-derived on one revision.
# usage: bash f15_lists.sh <rev>
set -u
R="$1"
NT=(':!*_test.mbt' ':!*_wbtest.mbt')
echo "# revision $R = $(git rev-parse --short "$R")"
echo "## A. handle sources"
echo "### A1. Scheduler construction sites ((iii)-1): git grep -nE 'Scheduler::(new|build|from)[a-z_]*\(' -- src non-test"
git grep -n -E 'Scheduler::(new|build|from)[a-z_]*\(' "$R" -- 'src/*.mbt' "${NT[@]}"
echo "### A2. pushes into the result of resolve_schema_handles (src/runtime/protocol.mbt)"
git show "$R:src/runtime/protocol.mbt" | awk '/^pub fn ComputationRegistry::resolve_schema_handles/{f=1} f&&/out\.push\(/{print "protocol.mbt:"NR": "$0} f&&/^}/{f=0}'
echo "### A3. non-test callers of the gated registration entrance ((iii)-2): '\.register_computation\(|\.register_handle\('"
git grep -n -E '\.register_computation\(|\.register_handle\(' "$R" -- 'src/*.mbt' "${NT[@]}"
echo "### A4. non-test uses of the declared registration entrance: 'register_declared_(handle|computation)\('"
git grep -n -E 'register_declared_(handle|computation)\(' "$R" -- 'src/*.mbt' "${NT[@]}"
echo "### A5. what each attach function registers on the controller"
for f in $(git grep -l -E 'fn [A-Za-z]+::attach\(' "$R" -- 'src/*.mbt' "${NT[@]}" | sed "s/^$R://"); do
  git show "$R:$f" | awk -v F="$f" '/fn [A-Za-z]+::attach\(/{f=1; print "-- "F":"NR": "$0} f&&/controller\.register/{print "     "$0} f&&/^}/{f=0}'
done
echo "## B. mint sites ((iii)-3): git grep -nE 'Cap::mint\(\)' -- src non-test, src/internal excluded"
echo "count: $(git grep -n -E 'Cap::mint\(\)' "$R" -- 'src/*.mbt' "${NT[@]}" ':!src/internal/*' | wc -l | tr -d ' ')"
echo "### B1. per file"
git grep -c -E 'Cap::mint\(\)' "$R" -- 'src/*.mbt' "${NT[@]}" ':!src/internal/*'
echo "### B2. in src/async_computations/engine.mbt"
git grep -n -E 'Cap::mint\(\)' "$R" -- 'src/async_computations/engine.mbt'
echo "## C. owner sites ((iii)-4)"
git grep -n -E 'active_owner[[:space:]]*=|active_owner~|with_owner_scope\(|active_owner[[:space:]]*:|^[[:space:]]*active_owner,' "$R" -- 'src/*.mbt' "${NT[@]}" | grep -v -E '^[^:]+:[^:]+:[0-9]+:[[:space:]]*//'
echo "count: $(git grep -n -E 'active_owner[[:space:]]*=|active_owner~|with_owner_scope\(|active_owner[[:space:]]*:|^[[:space:]]*active_owner,' "$R" -- 'src/*.mbt' "${NT[@]}" | grep -v -E '^[^:]+:[^:]+:[0-9]+:[[:space:]]*//' | wc -l | tr -d ' ')"
echo "### C1. where the async engine scopes a context's owner"
git grep -n -E 'active_owner|with_owner_scope' "$R" -- 'src/async_computations/*.mbt' "${NT[@]}"
echo "## D. non-internal .mbti lines whose signature mentions &ComputationHandle ((iii)-5)"
for f in src/pkg.generated.mbti src/*/pkg.generated.mbti; do git show "$R:$f" 2>/dev/null | grep -nE '&(@runtime\.)?ComputationHandle' | sed "s|^|$f:|"; done
echo "count: $(for f in src/pkg.generated.mbti src/*/pkg.generated.mbti; do git show "$R:$f" 2>/dev/null | grep -nE '&(@runtime\.)?ComputationHandle'; done | wc -l | tr -d ' ')"
echo "## E. non-test readers of ComputationRegistry::registered_handles() (the raw list, declared handles not yet checked)"
git grep -n -E 'registered_handles\(\)' "$R" -- 'src/*.mbt' "${NT[@]}"
echo "### E1. where the scheduler gets its handles (Scheduler::new_with_schema callers) and the resolve callers"
git grep -n -E 'Scheduler::new_with_schema\(|resolve_schema_handles\(' "$R" -- 'src/*.mbt' "${NT[@]}"
