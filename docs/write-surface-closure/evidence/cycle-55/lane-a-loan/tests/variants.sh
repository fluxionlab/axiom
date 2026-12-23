#!/usr/bin/env bash
# Takes one rule away at a time in a clone and runs the tests that guard it; prints each test that fails.
# usage: variants.sh <repository> <commit> <empty directory to use> [variant...]     (under the lock of the variants)
# L: the loan. P: the places that lend, and M: the methods it closes, each on native only. T: the timers of async_return. C: the cleanup. N: the names of task tables.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3; shift 3
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
ln -s "$repo/node_modules" node_modules
py="$dir/.git/variant.py"
cat > "$py" <<'PY'
import re, sys
R = 'src/runtime/'
P, S, C, E, L = R + 'protocol.mbt', R + 'scheduler.mbt', R + 'controller.mbt', R + 'compliance.mbt', R + 'loan.mbt'
K, H, N = 'src/computations/trace_and_callbacks.mbt', 'src/async_computations/handle.mbt', 'src/async_computations/engine.mbt'
D, X = 'src/async_computations/ddl.mbt', 'src/migration/ddl_executor.mbt'
text = lambda f: open(f).read()
edits = {
    'none': [],
    # the loan does not end
    'L1': [(L, '      self.open = false\n', '      self.open = self.open\n')],
    # it ends when the callback returns or fails, not when it is cancelled
    'L2': [(L, '      self.open = false\n', '      if !@async.is_being_cancelled() { self.open = false }\n')],
    # an operation still running does not make the callback fail
    'L3': [(L, '  if self.running > 0 {\n    raise', '  if self.running < 0 {\n    raise')],
    # nor is it told to a business transaction
    'L4': [(L, '        self.left_running.val = true\n', '        self.left_running.val = self.left_running.val\n')],
    # nor by the propagation of the action, by the hooks asked after it, by the propagation of an erasure, by the hooks after that
    'L5': [(C, '  if !should_skip_propagation {\n    sched.propagate_with_async_hooks(', None, '      left_running~,\n')],
    'L6': [(C, '  self.run_phase1_hooks_and_propagate_once(\n    sched,\n    tx,\n    now_ms,\n    events,\n    force_full_old_record=need', None, '    left_running~,\n')],
    'L7': [(E, '  // Phase C: Immediately', None, '      left_running~,\n')],
    'L8': [(E, '    self.run_phase1_hooks_and_propagate_once(', None, '      left_running~,\n')],
    # a context lent on does not end with the one it was made from
    'L9': [(P, '    within=self.loan,\n', '    within=None,\n')],
    'T1': [(N, '      let comp_ctx = controller.rebuild_context(\n        @kernel.Cap::mint(),\n        tx~,\n        now_ms=controller.now_ms(),\n        owner~,\n      )\n',
            '      let comp_ctx = @runtime.ComputationContext::new(\n        @kernel.Cap::mint(),\n        storage=controller.storage(@kernel.Cap::mint()),\n        tx~,\n        now_ms=controller.now_ms(),\n        active_owner=Some(owner),\n      )\n')],
    # the cleanup goes through the live array; it asks the driver first, and then goes through the live array
    'C1': [(N, '  let entries = self.entries.copy()\n', '  let entries = self.entries\n')],
    'C2': [(N, '  let entries = self.admit_all(declared)\n  let use_for_update = controller.capabilities().supports_for_update\n', '  let use_for_update = controller.capabilities().supports_for_update\n  let entries = self.admit_all(declared)\n'),
           (N, '  let entries = self.entries.copy()\n', '  let entries = self.entries\n')],
    # the engine does not ask for the name in events; the migration does not; it asks for that of a table it is to leave, too
    'N1': [(N, 'match declared.event_names.get(entry.task_table_name) {', 'match (None : String?) {'), (N, '  event_names : Map[String, String]\n', '  #warnings("-unused_field")\n  event_names : Map[String, String]\n')],
    'N2': [(X, '      Some(other) if @async_computations.task_table_collision(\n', '      Some(other) if false && @async_computations.task_table_collision(\n')],
    'N3': [(X, '    match @async_computations.task_table_collision(table_map, task_table) {\n', '    match @async_computations.task_table_event_name_collision(@kernel.Cap::mint(), schema, task_table) {\n      Some(other) => raise MigrationError::Runtime(@runtime.RuntimeError::Unsupported(subject + other))\n      None => ()\n    }\n    match @async_computations.task_table_collision(table_map, task_table) {\n')],
    # the names of dictionaries, of relations, of entities, of the tick are left out
    'N4': [(D, "    names.set(d.name, ", "    if false { names.set(d.name, "), (D, '''"dictionary '" + d.name + "'")\n''', '''"dictionary '" + d.name + "'") }\n''')],
    'N5': [(D, '''    names.set(name, "relation '" + name + "'")\n''', '    let _ = name\n'), (D, '''    names.set(r.name, "relation '" + r.name + "'")\n''', '    let _ = r\n')],
    'N6': [(D, '''    names.set(name, "entity '" + name + "'")\n''', '    let _ = name\n'), (D, '''    names.set(e.name, "entity '" + e.name + "'")\n''', '    let _ = e\n')],
    'N7': [(D, '  names.set(@runtime.clock_tick_event_record_name, "the tick of the clock")\n', '')],
    # names are told apart as those of tables are
    'N8': [(N, 'match declared.event_names.get(entry.task_table_name) {', 'match declared.event_names.iter().find_first(p => table_name_key(p.0) == table_name_key(entry.task_table_name)).map(p => p.1) {')],
}
del_after = lambda s, anchor, line: s[:s.index(anchor)] + s[s.index(anchor):].replace(line, '', 1)
# the places that lend
for m in ['resolve_target_ids', 'compute_full', 'compute_incremental', 'compute_batch_incremental', 'apply_event']:
    edits['P-handle.' + m] = [(P, 'RE', r'  self\.lend\(ctx, async fn\(lent\) raise RuntimeError \{\n    (self\.inner\.' + m + r')\(lent, (.*?)\n  \}\)\n', r'  \1(ctx, \2\n')]
for m in re.findall(r'^fn ComputationCallbacks::(get_\w+)\(', text(K), re.M):
    body = text(K).split('fn ComputationCallbacks::' + m + '(', 1)[1].split('\n}\n', 1)[0]
    if 'lend_to(' in body and m != 'get_custom_handlers':
        edits['P-callback.' + m[4:]] = [(K, 'IN', 'fn ComputationCallbacks::' + m + '(', r'lend_to\(ctx, name, (?:lent => )?f\(lent, (.*?)\)\)', r'f(ctx, \1)')]
for m in ['compute_full', 'compute_incremental', 'apply_event', 'resolve_target_ids']:
    edits['P-custom.' + m] = [(K, 'IN', '    ' + m + ': given.' + m, r'lend_to\(ctx, name, lent => f\(lent, (.*?)\)\)', r'f(ctx, \1)')]
edits['P-hook.on_schedule_timer'] = [(P, 'RE', r'    self\.lend\(@kernel\.Cap::mint\(\), "hook", "on_schedule_timer", async fn\(\s*lent,?\s*\) raise RuntimeError \{\n(.*?)\n    \}\)\n', lambda m: m.group(1).replace('lent', 'self') + '\n')]
edits['P-hook.on_async_scheduled'] = [(S, 'RE', r'    ctx\.lend\(@kernel\.Cap::mint\(\), "hook", "on_async_scheduled", async fn\(\s*lent,?\s*\) raise RuntimeError \{\n(.*?)\n    \}\)\n', lambda m: m.group(1).replace('lent', 'ctx') + '\n')]
edits['P-hook.after_propagation'] = [(C, 'RE', r'    let extra = ctx\.lend\(.*?raise RuntimeError \{\n(.*?)\n      \},\n    \)\n', lambda m: '    let extra = ' + m.group(1).strip().replace('lent', 'ctx') + '\n')]
edits['P-async.all'] = [(H, 'RE', r'  ctx\.lend\(@kernel.*?raise @runtime\.RuntimeError \{\n(.*?)\n  \}\)\n', lambda m: m.group(1).replace('lent', 'ctx') + '\n')]
edits['P-async.resolve_target_ids'] = [(H, '        resolver(lent, event)\n', '        let _ = lent\n        resolver(ctx, event)\n')]
edits['P-async.compute'] = [(H, 'ALL', '    (self.def.compute)(lent, host_id)\n', '    let _ = lent\n    (self.def.compute)(ctx, host_id)\n')]
edits['P-async.return_at_once'] = [(H, '        let rctx : AsyncReturnContext = {\n          comp_ctx,\n', '        let _ = comp_ctx\n        let rctx : AsyncReturnContext = {\n          comp_ctx: ctx,\n')]
edits['P-async.return'] = [(N, '          comp_ctx: lent,\n', '          comp_ctx: { let _ = lent; comp_ctx },\n')]
# the methods it closes
for m in re.findall(r'^pub async fn ComputationContext::(\w+)\(', text(P), re.M):
    edits['M-' + m] = [(P, 'IN', 'pub async fn ComputationContext::' + m + '(', r'  self\.enter\(\)\n  defer self\.leave\(\)\n', '')]
if sys.argv[1] == 'list':
    print('\n'.join(k for k in edits if k[0] in sys.argv[2])); sys.exit()
for e in edits[sys.argv[1]]:
    f, s = e[0], text(e[0])
    if e[1] == 'RE':
        new, n = re.subn(e[2], e[3], s, count=1, flags=re.S)
    elif e[1] == 'IN':
        i = s.index(e[2]); new, n = re.subn(e[3], e[4], s[i:], count=1, flags=re.S); new = s[:i] + new
    elif e[1] == 'ALL':
        n = s.count(e[2]); new = s.replace(e[2], e[3])
    elif e[2] is None:
        n = s.count(e[1]); new = del_after(s, e[1], e[3])
    else:
        n = s.count(e[1]); new = s.replace(e[1], e[2], 1)
    if n < 1 or new == s: sys.exit('variant %s does not apply to %s' % (sys.argv[1], f))
    open(f, 'w').write(new)
PY
[ $# -gt 0 ] || set -- $(python3 "$py" list 'nLTCN')
names=
for v in "$@"; do case $v in P|M) names="$names $(python3 "$py" list "$v")" ;; *) names="$names $v" ;; esac; done
for v in $names; do
  git checkout -q -- src; python3 "$py" "$v" || continue
  targets="native js"; files=src/computation_context_kept_test.mbt
  case $v in none) files="$files src/timer_set_in_async_return_test.mbt src/async_definition_registered_meanwhile_test.mbt src/async_task_table_record_name_test.mbt" ;; P-*|M-*) targets=native ;; T*) files=src/timer_set_in_async_return_test.mbt ;; C*) files=src/async_definition_registered_meanwhile_test.mbt ;; N*) files=src/async_task_table_record_name_test.mbt ;; esac
  for t in $targets; do
    out=$(moon test --target $t $files 2>&1)
    echo "== $v $t: $(grep -E '^Total' <<<"$out" || echo 'does not compile')"
    grep -oE '\("[^"]*"\) failed|Error: \[[0-9]+\]' <<<"$out" | sort -u | sed 's/^/     /'
  done
done
