#!/usr/bin/env bash
# What the changed sentences of this step rest on, on src/ of 3292a25a: facts.txt. usage (repository root): facts.sh
set -uo pipefail
C=3292a25a; g() { git grep -nE "$@" ; }
N=(-- 'src/*.mbt' ':!*test.mbt')
{
echo "# src/ of $C"
echo "## 1. the two functions with the async hooks: in no interface file; what Scheduler has there; their definitions; their callers"
echo "interface files: $(git ls-tree -r --name-only $C -- src | grep -c '\.mbti$'); lines that name them: $(g 'initialize_all_with_async_hooks|propagate_with_async_hooks' $C -- 'src/*.mbti' | wc -l | tr -d ' ')"
g 'fn Scheduler::' $C -- 'src/*.mbti'
g 'fn Scheduler::(initialize_all|propagate)' $C "${N[@]}"
g '\.(initialize_all|propagate)(_with_async_hooks)?\($' $C "${N[@]}"
echo "## 2. on_registered: its calls, and who calls the function each is in"
g '\.on_registered\(' $C "${N[@]}"
g 'register_engine_hook\(|register_hook\(|register_pii_erasure_hook\(' $C "${N[@]}"
echo "## 3. Scheduler.source_map: private, and no function hands it out"
g 'source_map' $C -- 'src/*.mbti'
git show $C:src/runtime/scheduler.mbt | grep -n 'source_map' 
echo "## 4. the hooks a rebuilt context has; its callers; for_runtime_hook; schedule_timer; require_own_timer"
git show $C:src/runtime/controller.mbt | sed -n '1620,1637p'
g 'rebuild_context\(|for_runtime_hook\(|\.schedule_timer\(|require_own_timer\(|with_owner_scope\(|with_full_old_record_entities\(' $C "${N[@]}"
} > docs/write-surface-closure/evidence/cycle-55/lane-d-r5/facts.txt
