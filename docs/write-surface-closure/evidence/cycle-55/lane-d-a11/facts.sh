#!/usr/bin/env bash
# Facts the bases of batch A11 use, and the state of the rows left out. usage (repository root): facts.sh COMMIT
set -uo pipefail
R=$1; T=docs/write-surface-closure/evidence
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-420; }
body() { git show "$R:$1" | awk -v f="$1" -v s="$2" 'index($0,s)==1{on=1} on{printf "%s:%d:%s\n",f,NR,$0} on&&/^}/{exit}'; }
echo "# $(git rev-parse --short=7 "$R")"
echo '## 1. contract 1 B (3) on the rows decisions D-04 and D-11 name, HX-203, and the premises of SC-005 (closing_rows.py reads the checked-out tree, whose src/ is that of the commit)'
git diff --quiet "$R" -- src && echo 'src/ of the checked-out tree: identical'
python3 -B $T/cycle-54/lane-a/closing_rows.py | grep -E '^(TR-16[5-8]|SC-0(05|10|26|31|37|38)|HX-203)	'
face '^pub (async )?fn (ComputationContext::new|ComputationRegistry::register_handle|Controller::(register_computation|rebuild_context)|Scheduler::(new|new_with_schema|initialize_all|initialize_all_with_async_hooks|propagate))\(' | grep '^src/runtime/'
echo '## 2. the places that set the owner of a context, and the callers of Controller::rebuild_context'
code 'active_owner=|with_owner_scope\(|rebuild_context\('
body src/runtime/controller.mbt 'pub fn Controller::rebuild_context('
echo '## 3. where handle_async_return takes the owner from'
git show "$R:src/async_computations/engine.mbt" | awk 'NR>=1071&&NR<=1077||NR>=1270&&NR<=1292{printf "src/async_computations/engine.mbt:%d:%s\n",NR,$0}'
body src/async_computations/engine.mbt 'fn DeclaredTables::computation_id('
echo '-- every place that copies the target of a definition or hands it out'
code '\.target\.owned_copy\(\)|entry\.def([^a-z_]|$)' | grep '^src/async_computations/'
echo '-- ensure_group_host_by_key in the asynchronous engine (none = no output)'
code 'ensure_group_host_by_key' | grep '^src/async_computations/'
echo '## 4. the rows left out: public methods without a capability, their rows, and which are not decided (open_methods.py)'
for t in Controller ManagedRuntime; do python3 -I $T/cycle-55/lane-b-m06/steps/open_methods.py $t | grep -E 'NOT LOCKED|^#'; done
echo '-- the two undecided methods of Controller, and the public field one of them hands out'
body src/runtime/controller.mbt 'pub fn Controller::initialize_scheduler_only('; body src/runtime/controller.mbt 'pub fn Controller::build_source_map('
git show "$R:src/runtime/pkg.generated.mbti" | grep -nE -A2 '^pub struct Scheduler \{'
echo '-- where ManagedRuntime is handed out'
face '(^|[^A-Za-z])ManagedRuntime([^A-Za-z:]|$)'
echo '## 5. the public methods of ComputationContext without a capability that open a write (self.write), the line that asks the rule (own_state_key asks it too) and the first line after self.write( that calls the storage or a hook'
git show "$R:src/runtime/protocol.mbt" > "${TMPDIR:-/tmp}/a11-protocol.$$"
python3 -I - "${TMPDIR:-/tmp}/a11-protocol.$$" <<'P'
import re, sys
t = open(sys.argv[1], encoding='utf-8').read().split('\n')
n = bad = 0
for i, l in enumerate(t):
    m = re.match(r'pub (?:async )?fn(?:\[\w+\])? (ComputationContext::\w+)\(', l)
    if not m: continue
    end = next(k for k in range(i, len(t)) if t[k] == '}')
    head = next(k for k in range(i, end + 1) if re.match(r'\) ->|.*\) -> .*\{$', t[k]))
    if any('@kernel.Cap,' in x for x in t[i:head + 1]): continue
    w = next((k for k in range(i, end) if 'self.write(' in t[k]), None)
    calls = [k for k in range(i, end) if re.search(r'self\.storage\.\w+_in_tx\(|hook\.on_', t[k])]
    if w is None: continue
    ask = next((k for k in range(w, end) if re.search(r'self\.(authorize_write|own_state_key)\(', t[k])), None)
    first = next((k for k in calls), None)
    # storage calls that go through a helper of this file are shown as the next call named *_in_tx
    if first is None: first = next((k for k in range(w, end) if re.search(r'_in_tx\(', t[k])), None)
    ok = ask is not None and first is not None and ask < first
    n += 1; bad += not ok
    print(m[1], 'write', w + 1, 'rule', ask and ask + 1, 'first', first and first + 1, 'ok' if ok else 'LOOK')
print(f'# {n} methods, rule not first: {bad}')
P
rm -f "${TMPDIR:-/tmp}/a11-protocol.$$"
