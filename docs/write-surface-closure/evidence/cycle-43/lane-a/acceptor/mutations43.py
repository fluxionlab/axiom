#!/usr/bin/env python3
# Cycle 43 lane A acceptor: mutation runs on <rev>'s tree. Each mutation undoes one part of the fix by a literal
# replacement (asserting that the anchor occurs exactly `count` times), runs the named packages' native tests and
# records the totals; the tree is restored before the next mutation.
# usage (clean clone root): python3 -I mutations43.py <rev> <workdir> <out-file>
import os, re, shutil, subprocess, sys
rev, W, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'],
           AXIOM_PG_HOST='127.0.0.1', AXIOM_PG_PORT='55439', AXIOM_PG_USER='axiom', AXIOM_PG_PASSWORD='axiom',
           AXIOM_PG_DB='axiom_default', AXIOM_PG_URL='postgresql://axiom:axiom@127.0.0.1:55439/axiom_default')
shutil.rmtree(W, ignore_errors=True); os.makedirs(W)
subprocess.run(f'git archive {rev} | tar -x -C {W}', shell=True, check=True)
E = 'src/async_computations/engine.mbt'; D = 'src/async_computations/ddl.mbt'; SC = 'src/runtime/scheduler.mbt'
MIG = 'src/migration/'
RT = 'fluxionlab/axiom/runtime'; AC = 'fluxionlab/axiom/async_computations'; MG = 'fluxionlab/axiom/migration'
M = [
  ('D1 restore the _isDeleted_ exemption in the key check', SC,
   '    if !allowed_properties.contains(k) {\n      raise RuntimeError::ComputationFailed(',
   '    if k != @core.hard_deletion_property_name && !allowed_properties.contains(k) {\n      raise RuntimeError::ComputationFailed(', 1, [RT]),
  ('A1 attach does not check', E,
   '  for entry in self.entries {\n    require_distinct_task_table(table_map, entry)\n  }\n  controller.register_async_hook(self)',
   '  ignore(table_map)\n  controller.register_async_hook(self)', 1, [AC]),
  ('A2 on_setup does not check', E,
   'Some(message) => raise @runtime.RuntimeError::Unsupported(message)', 'Some(_) => ()', 1, [AC]),
  ('A3 invalidate uses require_entry', E,
   'pub async fn AsyncComputationEngine::invalidate_unapplied_tasks(', None, 0, [AC]),
  ('A4 handle_async_return uses require_entry', E, None, None, 0, [AC]),
  ('A5 cleanup does not check', E,
   '  for entry in self.entries {\n    require_distinct_task_table(table_map, entry)\n  }\n  let use_for_update',
   '  ignore(table_map)\n  let use_for_update', 1, [AC]),
  ('A6 case-sensitive comparison', D, 'let key = task_table.to_lower()', 'let key = task_table', 1, [AC]),
  ('A7 relations not compared', D, 'for name, mapping in table_map.relations {', 'for name, mapping in Map::new() {', 1, [AC]),
  ('A8 framework tables not compared', D, 'for name in framework_table_names {', 'for name in ([] : Array[String]) {', 1, [AC]),
  ('A9 shadow prefix not compared', D, 'if key.has_prefix(migration_shadow_table_prefix.to_lower()) {', 'if false {', 1, [AC]),
  ('A10 _MigrationLock_ missing from the framework list', D, '"_MigrationLock_", ', '', 1, [AC, MG]),
  ('A11 migrate does not check', MIG + 'migrate.mbt', '  require_distinct_async_task_tables(controller.schema)\n', '', 1, [MG]),
  ('A12 setup / baseline do not check', MIG + 'setup_acceptance.mbt', '  require_distinct_async_task_tables(controller.schema)\n', '', 2, [MG]),
]

def run_pkg(pkg):
    r = subprocess.run(['moon', 'test', '--target', 'native', '-p', pkg], cwd=W, env=ENV, capture_output=True, text=True)
    out = r.stdout + r.stderr
    tot = re.findall(r'Total tests: \d+, passed: \d+, failed: \d+\.', out)
    fails = sorted(set(re.findall(r'test \S+?/([\w./]+\.mbt):\d+ \("([^"]{0,90})', out)))
    errs = [l for l in out.splitlines() if re.search(r'^Error|error\[', l)][:3]
    return (tot[-1] if tot else 'no total (build error?)'), fails, errs

lines = []
for name, f, old, new, count, pkgs in M:
    p = os.path.join(W, f); src = open(p).read(); orig = src
    if name.startswith('A3') or name.startswith('A4'):
        # replace the require_entry_for call inside the named function only
        fn = 'invalidate_unapplied_tasks(' if name.startswith('A3') else 'handle_async_return('
        i = src.index('pub async fn AsyncComputationEngine::' + fn)
        j = src.index('self.require_entry_for(controller, computation_id)', i)
        src = src[:j] + 'self.require_entry(computation_id)' + src[j + len('self.require_entry_for(controller, computation_id)'):]
    else:
        n = src.count(old)
        if n != count:
            lines.append(f'{name}: anchor count {n} != {count}, skipped'); continue
        src = src.replace(old, new)
    open(p, 'w').write(src)
    for pkg in pkgs:
        tot, fails, errs = run_pkg(pkg)
        lines.append(f'{name} | {pkg} | {tot}')
        for fl in fails:
            lines.append(f'    failed: {fl[0]} :: {fl[1]}')
        for e in errs:
            lines.append(f'    build: {e}')
    open(p, 'w').write(orig)
    print(lines[-1], flush=True)
open(OUT, 'w').write('# mutations on ' + rev + '\n' + '\n'.join(lines) + '\n')
