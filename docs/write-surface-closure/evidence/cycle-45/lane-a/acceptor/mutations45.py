#!/usr/bin/env python3
# Cycle 45 lane A acceptor variants. usage: python3 -I mutations45.py <clean-clone> <rev> <workdir> <out>
# Each variant is applied to a fresh copy of <rev>'s tree; the late-registration (root package), retired-name
# (migration) and collision (async_computations) tests run natively. "caught" = some test fails or it does not compile.
import subprocess, sys, os, shutil
repo, rev, work, out = sys.argv[1:5]
E = 'src/async_computations/engine.mbt'
M = [
 ('M1 on_mutations_propagated: no admission', E,
  "        for idx in entry_indices {\n          admit_for_hook(self.entries[idx], hook.tables)\n        }\n", ""),
 ('M2 on_sync_output_produced: no admission', E,
  "      let entry = self.entries[idx]\n      admit_for_hook(entry, hook.tables)\n      let scope", "      let entry = self.entries[idx]\n      let scope"),
 ('M3 on_async_scheduled: no admission', E,
  "      let entry = self.entries[idx]\n      admit_for_hook(entry, hook.tables)\n      let (args", "      let entry = self.entries[idx]\n      let (args"),
 ('M4 on_setup: no admission', E,
  "  for entry in self.entries {\n    admit_for_hook(entry, hook.tables)\n  }\n", ""),
 ('M5 driver-only methods: no admission', E,
  "self.admitted_entry(computation_id, self.bound_tables())", "self.require_entry(computation_id)"),
 ('M6 unbound engine: driver-only methods check against no tables', E,
  "  if self.bound.bound {\n    Some(self.bound.names)\n  } else {\n    None\n  }", "  Some(self.bound.names)"),
 ('M7 hook tables empty (hooks check nothing)', E,
  "ControllerBoundHook::{ engine: self, tables, }", "ControllerBoundHook::{ engine: self, tables: Map([]) }"),
 ('M8 plan_migration_schema: no task table check', 'src/migration/diff.mbt',
  "  require_distinct_async_task_tables(\n    next_storage.schema,\n    previous=previous_manifest,\n  )\n", ""),
 ('M9 migration check ignores the previous manifest', 'src/migration/ddl_executor.mbt',
  "  if previous is Some(manifest) {", "  if false && previous is Some(manifest) {"),
 ('M10 handle_async_return: admits against no tables', E,
  "  let entry = self.admitted_entry(\n    computation_id,\n    Some(controller_tables(controller)),\n  )\n  // The result", "  let entry = self.require_entry(computation_id)\n  // The result"),
]
env = dict(os.environ)
env['PATH'] = os.path.expanduser('~/.moon/bin') + ':/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + env['PATH']
env['AXIOM_PG_URL'] = 'postgresql://axiom:axiom@127.0.0.1:55439/axiom_default'
runs = [('fluxionlab/axiom', 'async task table late registration*'),
        ('fluxionlab/axiom/migration', 'async task table retired name*'),
        ('fluxionlab/axiom/async_computations', 'async task table collision*')]
res = []
only = sys.argv[5:] 
for name, path, old, new in M:
    if only and name.split()[0] not in only: continue
    t = os.path.join(work, 'mut')
    shutil.rmtree(t, ignore_errors=True); os.makedirs(t)
    subprocess.run(f'git -C {repo} archive {rev} | tar -x -C {t}', shell=True, check=True)
    p = os.path.join(t, path); s = open(p).read()
    if s.count(old) < 1:
        res.append(f'{name}: PATTERN NOT FOUND'); continue
    s = s.replace(old, new); open(p, 'w').write(s)
    lines = []
    caught = False
    for pkg, flt in runs:
        r = subprocess.run(['moon', 'test', '--target', 'native', '-p', pkg, '-f', flt], cwd=t, env=env, capture_output=True, text=True)
        o = r.stdout + r.stderr
        tot = [l for l in o.splitlines() if l.startswith('Total tests')]
        summ = tot[-1] if tot else ('compile error' if 'Error' in o else 'no summary')
        if r.returncode != 0: caught = True
        lines.append(f'    {pkg} [{flt}] exit={r.returncode} {summ}')
    res.append(f'{name}: {"CAUGHT" if caught else "NOT CAUGHT"}\n' + '\n'.join(lines))
    print(res[-1], flush=True)
open(out, 'w').write(f'# variants on {rev}\n' + '\n'.join(res) + '\n')
