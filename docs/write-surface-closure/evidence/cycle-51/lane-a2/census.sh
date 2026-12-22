#!/usr/bin/env bash
# Second part of M-04 step (6a): who asks the rule, where each owner comes from, who can create a host row, what the built-in
# handles take from a binding, and what else could decide "same target". At a commit; tests left out.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-51/lane-a2/census.sh <commit> > .../census.txt
set -uo pipefail
R=$1; NT=("src/*.mbt" ":!*_test.mbt" ":!*_wbtest.mbt")
find_in() { git grep -nE "$1" "$R" -- "${@:2}" | sed "s/^$R://" | grep -vE ':[0-9]+:\s*///' | cut -c1-170; }
echo "# $R"
echo; echo "== 1. the decision, and every caller of it"
find_in 'fn authorize_computation_write|authorize_computation_write\(|fn authorize_output_write|authorize_output_write\(|\.authorize_write\(' "${NT[@]}"
echo; echo "== 2. what is left of the five checks it replaces (expected: nothing)"
find_in 'require_(entity|relation|global|property)_owner|require_patch_properties_owned|reported_target_is_declared' 'src/*.mbt'
echo; echo "== 3. where a context gets its owner"
find_in 'active_owner|with_owner_scope\(|ComputationContext::new\(|for_runtime_hook\(' "${NT[@]}"
echo; echo "== 4. where the owner of an asynchronous result and of a migration recomputation comes from"
find_in 'target: def\.target\.owned_copy|active_owner=Some\(entry\.def\.target\)|fn pin_refusal|let target = match handle_opt|h\.target\(\)' src/async_computations/engine.mbt src/migration/keyset_batch.mbt src/migration/recompute_executor.mbt ':!*test.mbt'
echo; echo "== 5. creating a host row: the method, the function under it, their callers"
find_in 'ensure_group_host_by_key|ensure_entity_row_by_key_in_tx' "${NT[@]}"
echo; echo "== 6. the parameters a built-in handle takes from the binding it is given and uses for a write"
find_in 'binding\.(auto_create_host|join_key|target|spec|id)' src/computations src/async_computations ':!*test.mbt'
echo; echo "== 7. the write methods of the storage layer called from src/runtime (each with the function it is in)"
git grep -nE '(create|update|delete|upsert|insert|atomic_delta|compare_and_set|set_global)[a-z_]*_in_tx\(' "$R" -- "src/runtime/*.mbt" ":!*test.mbt" | sed "s/^$R://" | grep -vE ':[0-9]+:\s*(///|(pub )?(async )?fn )' |
  while IFS=: read -r f l rest; do echo "$f:$l in $(git show "$R:$f" | head -n "$l" | grep -E '^(pub )?(async )?fn |^(pub )?impl ' | tail -1 | sed -E 's/^(pub )?(async )?fn //; s/\($//; s/\(.*//') :$(sed -E 's/^ +/ /' <<<"$rest" | cut -c1-80)"; done
echo; echo "== 8. comparisons of targets: by key, and any left that is not"
find_in 'source_key\(\) *[!=]=|canonical_key\(\) *[!=]=|target\(\) *[!=]=|[ (]target *[!=]= ' "${NT[@]}"
