#!/usr/bin/env bash
# The acceptor's own variants of the four fixes: one rule changed at a time in a clone; runs the worker's tests, then the acceptor's probes.
# usage: my-variants.sh <repository> <commit> <empty directory> <directory of the probe files> [variant...]   (under the lock of the variants)
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3 probes=$4; shift 4
[ -d "$dir" ] || { git clone -q --shared "$repo" "$dir" && (cd "$dir" && git checkout -q "$commit") || exit 9; }
cd "$dir"; bash scripts/ensure-deps.sh "$PWD" >/dev/null 2>&1
cat > .git/v.py <<'PY'
import re, sys
R='src/runtime/'; L=R+'loan.mbt'; P=R+'protocol.mbt'; S=R+'scheduler.mbt'; C=R+'controller.mbt'
K='src/runtime/controller.mbt'; N='src/async_computations/engine.mbt'; D='src/async_computations/ddl.mbt'; X='src/migration/ddl_executor.mbt'; H='src/async_computations/handle.mbt'
E={
 'none':[],
 # an operation is not counted as running at all
 'A1':[(L,'  self.running = self.running + 1\n',''),(L,'  self.running = self.running - 1\n','')],
 # the outer loan is asked whether it is open, and is not told that an operation runs
 'A2':[(L,'    outer.enter()\n','    outer.enter()\n    outer.leave()\n'),(L,'  if self.within is Some(outer) {\n    outer.leave()\n  }\n','')],
 # the loan ends only when the callback returned
 'A3':[(L,'      self.open = false\n',''),(L,'  if self.running > 0 {\n    raise','  self.open = false\n  if self.running > 0 {\n    raise')],
 # a cancelled callback does not tell of an operation it left
 'A4':[(L,'      if self.running > 0 {\n        self.left','      if self.running > 0 && !@async.is_being_cancelled() {\n        self.left')],
 # an operation never ends for the outer loan
 'A5':[(L,'    outer.leave()\n','    ignore(outer)\n')],
 # each loan has a flag of its own
 'A6':[(P,'    left_running=self.left_running,\n','    left_running=Ref(false),\n')],
 # the lent context records events of its own
 'A7':[(P,'    callback({ ..self, loan: Some(loan), })','    callback({ ..self, loan: Some(loan), recorded_events: Some([]), })')],
 # the framework's own context is closed with the lent one: the loan is put on the receiver's hooks only
 'A8':[(L,'  if !self.open {\n','  if !self.open && self.what != "hook" {\n')],
 # async_return is told no owner's hooks but those of a dispatch that failed: the timer is told after the result is applied only if a host is there
 'B1':[(N,'      let comp_ctx = controller.rebuild_context(\n        @kernel.Cap::mint(),\n        tx~,\n        now_ms=controller.now_ms(),','      let comp_ctx = controller.rebuild_context(\n        @kernel.Cap::mint(),\n        tx~,\n        now_ms=0L,')],
 # only the first hook of the controller hears of the timer
 'B2':[(K,'    hooks=self.hooks,\n    active_owner=Some(owner),','    hooks=self.hooks[:1].to_array(),\n    active_owner=Some(owner),')],
 # the timer is not of the computation
 'B3':[(K,'    hooks=self.hooks,\n    active_owner=Some(owner),','    hooks=self.hooks,\n    active_owner=if true { None } else { Some(owner) },')],
 # only the first definition is admitted
 'C3':[(N,'  for entry in entries {\n    admit(entry, declared)\n  }\n  entries\n','  for entry in entries {\n    admit(entry, declared)\n    break\n  }\n  entries\n')],
 # the copy is admitted, and what the engine has by then is handed back
 'C4':[(N,'    admit(entry, declared)\n  }\n  entries\n}','    admit(entry, declared)\n  }\n  self.entries\n}')],
 # one source of names at a time
 'D1':[(D,'''    names.set(name, "relation '" + name + "'")\n''','    let _ = name\n')],
 'D2':[(D,'''    names.set(r.name, "relation '" + r.name + "'")\n''','    let _ = r\n')],
 'D3':[(D,'''    names.set(name, "entity '" + name + "'")\n''','    let _ = name\n')],
 'D4':[(D,'''    names.set(e.name, "entity '" + e.name + "'")\n''','    let _ = e\n')],
 # the migration says nothing of a dictionary
 'D5':[(X,'      Some(other) if @async_computations.task_table_collision(\n','      Some(other) if !other.has_prefix("dictionary") && @async_computations.task_table_collision(\n')],
 # a schema that names such a table is refused although its definition is not the one declared: the name is asked of the lower case
 'D6':[(D,'    task_table,\n  )\n}\n','    task_table.to_lower(),\n  )\n}\n')],
}
if sys.argv[1]=='list': print('\n'.join(E)); sys.exit()
for f,a,b in E[sys.argv[1]]:
    s=open(f).read()
    if a not in s: sys.exit('variant %s does not apply to %s'%(sys.argv[1],f))
    open(f,'w').write(s.replace(a,b,1))
PY
[ $# -gt 0 ] || set -- $(python3 .git/v.py list)
for v in "$@"; do
  git checkout -q -- src; rm -f src/zz_*; python3 .git/v.py "$v" || continue
  for t in native js; do
    out=$(moon test --target $t src/computation_context_kept_test.mbt src/timer_set_in_async_return_test.mbt src/async_definition_registered_meanwhile_test.mbt src/async_task_table_record_name_test.mbt 2>&1)
    echo "== $v $t, tests of the change: $(grep -aE '^Total' <<<"$out" || echo 'does not compile')"
    grep -aoE '\("[^"]*"\) failed|Error: \[[0-9]+\].*' <<<"$out" | sort -u | sed 's/^/     /'
  done
  cp "$probes"/zz_c55w_{paths,rest}_test.mbt src/
  for t in ${PROBE_TARGETS:-native}; do
  out=$(moon test --target $t -p fluxionlab/axiom --filter 'c55w*' 2>&1)
  echo "== $v $t, probes: $(grep -aE '^Total' <<<"$out" || echo 'does not compile')"
  grep -aoE '\("[^"]*"\) failed|Error: \[[0-9]+\].*' <<<"$out" | sort -u | sed 's/^/     /'
  done
done
