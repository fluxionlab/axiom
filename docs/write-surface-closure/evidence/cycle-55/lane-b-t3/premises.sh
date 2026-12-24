#!/usr/bin/env bash
# The facts on src/ of 3292a25a the sentences of the eight rows rest on, as commands.
# usage (repository root): premises.sh   (src/ of the working tree must equal 3292a25a; the first line shows it)
set -uo pipefail
export LC_ALL=C
nt() { grep -v '_test\.mbt:\|_wbtest\.mbt:\|pkg\.generated'; }
echo "src/ against 3292a25a: $(git diff --stat 3292a25a -- src | wc -l | tr -d ' ') lines of difference"
echo; echo '## 1. who calls the five methods (HX-066 to HX-070); PinnedHandle forwards, extremum.mbt and handles of src/computations pass to an inner handle'
grep -rnE '\.(resolve_target_ids|compute_full|compute_incremental|compute_batch_incremental|apply_event)\(' src | nt
echo; echo '## 2. where the contexts of those calls get their owner'
grep -rn 'ComputationOwner::of_handle(' src | nt
echo; echo '## 3. what a holder of a ComputationContext can call without a capability: its methods'
grep -nE '^pub (async )?fn(\[T\])? ComputationContext::' src/runtime/pkg.generated.mbti | grep -v 'kernel\.Cap' | sed -E 's/\(.*//'
echo; echo '## 4. its methods with a capability'
grep -nE '^pub (async )?fn(\[T\])? ComputationContext::' src/runtime/pkg.generated.mbti | grep 'kernel\.Cap' | sed -E 's/\(.*//'
echo; echo '## 5. where the rule is asked in the write methods of the context'
grep -nE '^(pub )?(async )?fn(\[T\])? ComputationContext::|authorize_write\(|own_state_key\(' src/runtime/protocol.mbt | grep -B1 -E 'authorize_write|own_state_key' | grep -v '^--'
echo; echo '## 6. ensure_group_host_by_key: callers outside tests'
grep -rn 'ensure_group_host_by_key(' src | nt
echo; echo '## 7. RuntimeHook::on_async_scheduled: the one call, the two callers of tell_async_scheduled, the implementations of the kernel'
grep -rnE 'hook\.on_async_scheduled\(|tell_async_scheduled\(|RuntimeHook for .* with fn on_async_scheduled' src | nt
for at in src/async_computations/outbox.mbt:2395 src/async_computations/external_process.mbt:1611 src/async_computations/scheduled_trigger.mbt:1486; do echo "-- $at"; sed -n "${at##*:},$((${at##*:}+9))p" "${at%%:*}"; done
echo; echo '## 8. reserve_sequence_range (TR-072): callers, and what it calls'
grep -rnE '[^:]\breserve_sequence_range\(' src | nt
sed -n 2387,2430p src/computations/scoped_sequence.mbt | grep -nE 'controller\.|owner_of|allocate|validate|normalize'
echo; echo '## 9. execute_compute_outcome_in_tx (AD-009): callers, and every use of the id of the definition in handle.mbt'
grep -rn 'execute_compute_outcome_in_tx(' src | nt
grep -nE '\bdef\.id\b' src/async_computations/handle.mbt
grep -nE '\bcomputation\b' src/async_computations/handle.mbt
grep -nE '^(pub )?fn output_write_error|computation~,|message=' src/runtime/write_authorization.mbt
echo; echo '## 10. set_internal_state and advance_external_process_fence, the other two gated write methods: callers outside tests'
grep -rnE '\.(set_internal_state|advance_external_process_fence)\(' src | nt
