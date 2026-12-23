#!/usr/bin/env bash
# Facts the bases of step U1 use. usage (repository root): facts.sh COMMIT B7
#   B7: output directory of `bash docs/write-surface-closure/evidence/cycle-38/lane-b/b7/trace.sh COMMIT B7 HEAD` (contract 1 B (7)).
set -uo pipefail
R=$1; B7=$2; T=docs/write-surface-closure/evidence; O=$T/cycle-55/lane-d-u1
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-300; }
none() { grep . || echo '(none)'; }
echo "# $(git rev-parse --short=8 "$R")"
echo '## 1. contract 1 B (2)(3)'
git diff --quiet "$R" -- src && echo 'src/ of the checked-out tree: identical (closing_rows.py reads the checked-out tree)'
echo '-- closing_rows.py: FAIL lines, and the rows of this step'
python3 -B $T/cycle-54/lane-a/closing_rows.py > "${TMPDIR:-/tmp}/closing.$$"
grep FAIL "${TMPDIR:-/tmp}/closing.$$" | none
grep -E '^(TR-(147|158|167)|HX-(082|083|117|188|207|208|210|211))	' "${TMPDIR:-/tmp}/closing.$$"; rm -f "${TMPDIR:-/tmp}/closing.$$"
echo '-- signatures with a capability'
face 'fn(\[T\])? (ComputationContext::(set_internal_state|ensure_group_host_by_key|advance_external_process_fence|new|lend|table_map)|ERStorage::table_map|Controller::register_engine_hook|Scheduler::(new|new_with_schema|initialize_all|propagate))\(.*@kernel\.Cap'
echo '-- the two methods of Scheduler made private, in the interface files'
face '(initialize_all|propagate)_with_async_hooks' | none
echo '-- callers outside the tests: ensure_group_host_by_key, and ComputationContext::lend'
code '\.ensure_group_host_by_key\('
code 'ctx\.lend\('
echo '## 2. schema_declares_async_computation_on: files that contain the name, at the commit, at the base and at 1b09462'
for r in "$R" e225a67 1b09462; do echo "$r: $(git grep -c schema_declares_async_computation_on "$r" -- src | sed "s/^$r://" | tr '\n' ' ' | none)"; done
echo '## 3. contract 1 B (7): the climb from the mint sites, and the three lists of F-15'
grep -h '^# src\|^raw\|^mint-site\|^equal' "$B7/run.txt" | head -4
echo '-- public functions reached, with their mint sites'
grep -E '^(Controller::(initialize_scheduler_only|build_source_map|register_engine_hook)|ComputationContext::get_internal_state)	' "$B7/functions.tsv"
grep -E '(Controller::(initialize_scheduler_only|build_source_map|register_engine_hook)|ComputationContext::get_internal_state)$' "$B7/trace.tsv"
echo '-- register_engine_hook in the lists of F-15 (the lines are the mint sites in the attach functions of the three engines, which pass the capability to it)'
bash $T/cycle-42/lane-a/f15_lists.sh "$R" 2>/dev/null | grep -B1 register_engine_hook | none
echo '-- on_registered: the calls, and the type of the hook in each (the one of PiiErasureHook is HX-199)'
for n in $(code '\.on_registered\(' | cut -d: -f2); do git show "$R:src/runtime/controller.mbt" | awk -v n="$n" '/^pub fn /{f=$0} /^  hook : /{h=$0} NR==n{printf "src/runtime/controller.mbt:%d: %s%s\n",n,f,h}'; done
echo '-- the flag register_engine_hook sets, every use'
code 'of_kernel'
echo '## 4. the handles of HX-121 and HX-123 call no method of the context that writes (their own code and every helper it reaches; the callbacks of the application are not followed)'
python3 -I $O/ctx_reads.py "$R"
echo '-- where the scheduler gets its handles, and every place that adds one (the list of the registry, and the result of resolve_schema_handles)'
code 'Scheduler::(new|new_with_schema)\('
code 'needs_declaration|out\.push\((PinnedHandle|handle)|\.register_(handle|declared_handle)\(|fn ComputationRegistry::(register_handle|register_declared_handle|resolve_schema_handles|build_handle_from_binding)\(' | grep '^src/runtime/'
face 'fn (ComputationRegistry::register_(handle|declared_handle)|Controller::register_(computation|declared_computation))\('
echo '-- the three callbacks of AsyncComputationDef: every use, and every call of lend_to_definition'
code 'def\.(resolve_target_ids|compute|async_return)([^a-z_]|$)|lend_to_definition' | grep '^src/async_computations/'
echo '-- the checks before an output is written'
code 'authorize_output_write|fn (apply_record_patch_in_tx|apply_computation_output)' | grep '^src/runtime/'
echo '## 5. ComputationSourceMap in the interface files'
face 'ComputationSourceMap'
echo '## 6. Scheduler in the interface files, and its struct'
face '(^|[^A-Za-z])Scheduler([^A-Za-z]|$)'
git show "$R:src/runtime/pkg.generated.mbti" | grep -nA3 '^pub struct Scheduler '
echo '## 7. the public methods of Controller'
python3 -I $T/cycle-55/lane-b-m06/steps/open_methods.py Controller | cut -c1-900
echo "-- open with a row: $(python3 -I $T/cycle-55/lane-b-m06/steps/open_methods.py Controller | grep -cE '^(TR|HX|SC)-[0-9]+	')"
echo '-- its struct in the interface file'
git show "$R:src/runtime/pkg.generated.mbti" | awk '/^pub struct Controller /{on=1} on{print} on&&/^}/{exit}'
echo '-- statements issued by src/runtime outside the tests'
code '\.(execute|query)\(' | grep '^src/runtime/' | none
echo '-- public methods of Controller without a row that the climb reaches, their mint sites and the text there'
grep '^Controller::' "$B7/functions.tsv" | awk -F'\t' '$4==""||$4=="-"||$4 ~ /none|NO ROW/' | cut -f1-5
grep '^Controller::' "$B7/functions.tsv" | awk -F'\t' '$4==""||$4=="-"||$4 ~ /none|NO ROW/{print $1}' | while read -r f; do
  awk -F'\t' -v f="$f" '$4==f{print $1}' "$B7/trace.tsv" | sort -u; done | sort -u | while IFS=: read -r p n; do echo "$p:$n:$(git show "$R:$p" | sed -n "${n}p")"; done
echo '## 8. ManagedRuntime'
face '(^|[^A-Za-z])ManagedRuntime([^A-Za-z]|$)'
git show "$R:src/pkg.generated.mbti" | grep -nA6 '^pub struct ManagedRuntime '
echo '-- the places that make one (a record with the four fields)'
git grep -n -E '^ *(ManagedRuntime::)?\{ *controller, *outbox' "$R" -- 'src/*.mbt' | sed "s/^$R://"
echo '-- open_methods.py'
python3 -I $T/cycle-55/lane-b-m06/steps/open_methods.py ManagedRuntime | cut -c1-600
echo '-- the bodies of its methods that name the controller'
git show "$R:src/facade.mbt" | awk '/ManagedRuntime::[a-z_]+\(/||/^pub impl .*for ManagedRuntime/{f=$0} /self\.controller/{printf "src/facade.mbt:%d:%s | %s\n",NR,f,$0}'
