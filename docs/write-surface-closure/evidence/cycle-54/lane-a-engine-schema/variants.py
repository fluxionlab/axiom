"""Takes one check at a time out of a clone of the fix and runs the tests of it.

usage: python3 -B variants.py <clone of the fix, with node_modules> [native|js ...] [only=<part of a name>]
A variant that no test catches is printed as MISSED, one that does not compile as DOES NOT COMPILE. The clone is changed.
"""
import re, subprocess, sys
ONLY = [a[5:] for a in sys.argv[2:] if a.startswith('only=')]
CLONE, TARGETS = sys.argv[1], [a for a in sys.argv[2:] if not a.startswith('only=')] or ['native', 'js']
TESTS = 'src/async_computations/engine_schema_mismatch_test.mbt'
D = 'src/async_computations/'
S, O, T, P, M = (D + f + '.mbt' for f in ['engine_schema', 'outbox', 'scheduled_trigger', 'external_process', 'managed_worker'])
HOOK = 'impl @runtime.RuntimeHook for %s with fn %s('
SETUP = '  self.schema.compare(storage.schema)\n  let _ = self.schema.declared()\n'
OPEN = 'let (schema, table_map) = (self.schema.schema, self.schema.table_map)\n'
# name, file, the declaration to change (its beginning; '' for the whole file), text, replacement
V = []
for f, e in [(O, 'OutboxEngine'), (T, 'ScheduledTriggerEngine'), (P, 'ExternalProcessEngine')]:
    V += [
        (e + ': on_setup does not look', f, HOOK % (e, 'on_setup'), SETUP, ''),
        (e + ': on_setup does not compare', f, HOOK % (e, 'on_setup'), '  self.schema.compare(storage.schema)\n', ''),
        (e + ': on_setup compares and goes on', f, HOOK % (e, 'on_setup'), '  let _ = self.schema.declared()\n', ''),
        (e + ': before_commit does not look', f, HOOK % (e, 'before_commit'), 'let (schema, table_map) = self.schema.declared()\n', OPEN),
        (e + ': attach registers the engine itself', f, 'fn %s::attach(' % e, 'let bound = { ..self, schema: self.schema.attached_to(controller.schema), }\n', 'let _ = self.schema.attached_to(controller.schema)\n  let bound = self\n'),
        (e + ': attach compares nothing', f, 'fn %s::attach(' % e, 'let bound = { ..self, schema: self.schema.attached_to(controller.schema), }\n', 'let bound = { ..self, schema: { ..self.schema, standing: Same, }, }\n'),
    ]
PHASE1 = 'after_propagation_before_finalize'
V += [
    ('OutboxEngine: phase 1 does not look', O, HOOK % ('OutboxEngine', PHASE1), '  let _ = self.schema.declared_for(ctx.schema())\n', ''),
    ('ScheduledTriggerEngine: phase 1 does not look', T, HOOK % ('ScheduledTriggerEngine', PHASE1), '  let _ = self.schema.declared_for(ctx.schema())\n', ''),
    ('ExternalProcessEngine: phase 1 does not look', P, HOOK % ('ExternalProcessEngine', PHASE1), 'let (schema, table_map) = self.schema.declared_for(ctx.schema())\n', OPEN),
    ('ExternalProcessEngine: phase 1 does not compare', P, HOOK % ('ExternalProcessEngine', PHASE1), 'self.schema.declared_for(ctx.schema())', 'self.schema.declared()'),
    ('a timer is stored without a look', T, HOOK % ('ScheduledTriggerEngine', 'on_schedule_timer'), '  let _ = self.schema.declared_for(ctx.schema())\n', '  let _ = self\n'),
    ('a timer is stored without comparing', T, HOOK % ('ScheduledTriggerEngine', 'on_schedule_timer'), 'self.schema.declared_for(ctx.schema())', 'self.schema.declared()'),
    ('an erasure does not look', O, 'impl @runtime.PiiErasureHook for OutboxEngine with fn on_erase_subject(', 'let (schema, table_map) = self.schema.declared()\n', OPEN),
    ('fail_outbox does not look', O, 'fn OutboxEngine::fail_outbox(', 'let (schema, table_map) = self.schema.require()\n', OPEN),
    ('fail_outbox refuses only another schema', O, 'fn OutboxEngine::fail_outbox(', 'let (schema, table_map) = self.schema.require()\n', 'if self.schema.standing is Different { let _ = self.schema.require() }\n  ' + OPEN),
    ('drain_due_triggers does not look', T, 'fn ScheduledTriggerEngine::drain_due_triggers(', '  let _ = self.schema.bound_to(controller.schema).require()\n', ''),
    ('settle_external_process does not look', P, 'fn ExternalProcessEngine::settle_external_process(', '  let _ = self.schema.bound_to(controller.schema).require()\n', '  let _ = self\n'),
    ('drain_due_triggers goes by what the engine was found to be', T, 'fn ScheduledTriggerEngine::drain_due_triggers(', 'self.schema.bound_to(controller.schema).require()', 'self.schema.require()'),
    ('settle_external_process goes by what the engine was found to be', P, 'fn ExternalProcessEngine::settle_external_process(', 'self.schema.bound_to(controller.schema).require()', 'self.schema.require()'),
    ('the worker: the outbox is not compared with its controller', M, 'fn ManagedWorker::new(', '\n    .bound_to(controller),', ','),
    ('the worker: the triggers are not compared with its controller', M, 'fn ManagedWorker::new(', 'triggers: triggers.map(e => e.bound_to(controller)),', 'triggers,'),
    ('the worker: the processes are not compared with its controller', M, 'fn ManagedWorker::new(', 'external_processes: external_processes.map(e => e.bound_to(controller)),', 'external_processes,'),
    ('the worker: the outbox is not looked at', M, 'fn ManagedWorker::require_own_engines(', '  let _ = self.outbox.schema.require()\n', ''),
    ('the worker: the triggers are not looked at', M, 'fn ManagedWorker::require_own_engines(', 'if self.triggers is Some(engine) {', 'if self.triggers is Some(engine) && false {'),
    ('the worker: the processes are not looked at', M, 'fn ManagedWorker::require_own_engines(', 'if self.external_processes is Some(engine) {', 'if self.external_processes is Some(engine) && false {'),
    ('the worker: not before the outbox', M, 'fn ManagedWorker::poll_outbox_once(', '  self.require_own_engines()\n', ''),
    ('the worker: not before the triggers', M, 'fn ManagedWorker::poll_triggers_once(', '  self.require_own_engines()\n', ''),
    ('an engine is not compared when attached', S, 'fn EngineSchema::attached_to(', '  self.compare(given)\n', ''),
    ('a refusal is not final', S, 'fn EngineSchema::compare(', 'if self.standing is Different {', 'if false {'),
    ('a hook that was never compared is let in by phase 1', S, 'fn EngineSchema::declared_for(', 'if self.standing is Same {', 'if true {'),
    ("the engine keeps the application's value", S, 'fn EngineSchema::compare(', '    self.schema = given\n', '    self.schema = self.schema\n'),
    ('a copy starts from what the engine was found to be', S, 'fn EngineSchema::bound_to(', 'standing: Unchecked, ', ''),
    ('the same is ==', S, 'fn same_declarations(', 'written_out(a) == written_out(b)', 'a == b'),
    ('the same is one value', S, 'fn same_declarations(', ' || written_out(a) == written_out(b)', ''),
    ('written out to the usual depth', S, 'fn written_out(', ', max_depth=0x7fffffff', ''),
]
def run(target):
    r = subprocess.run(['moon', 'test', '--target', target, TESTS], cwd=CLONE, capture_output=True, text=True)
    out = r.stdout + r.stderr
    total = re.search(r'Total tests: (\d+), passed: (\d+), failed: (\d+)', out)
    failed = sorted(set(re.findall(r'\("engine schema: (.*?)"\) failed', out)))
    return total, failed, out
def verdict(name):
    missed, first = 0, None
    for t in TARGETS:
        total, failed, out = run(t)
        if not total:
            print(f'{name}\t{t}\tDOES NOT COMPILE\n' + '\n'.join(out.split('\n')[:14])); missed += 1; continue
        if name != 'the fix' and not failed:
            missed += 1
        print(f"{name}\t{t}\t{'caught' if failed else 'MISSED' if name != 'the fix' else 'green'}\t{total.group(0)}")
        if failed != first:
            if first is not None: print('\tnot the same tests as on the target before (a connection that timed out?):')
            for f in failed: print('\t' + f)
        first = failed
    sys.stdout.flush()
    return missed
V = [v for v in V if not ONLY or any(o in v[0] for o in ONLY)]
missed = verdict('the fix')
for name, f, decl, old, new in V:
    src = open(f'{CLONE}/{f}').read()
    i = src.index(decl); j = src.find('\n///|\n', i); j = len(src) if j < 0 else j
    part = src[i:j]
    assert src.count(decl) == 1 and part.count(old) == 1, (name, src.count(decl), part.count(old))
    open(f'{CLONE}/{f}', 'w').write(src[:i] + part.replace(old, new) + src[j:])
    try: missed += verdict(name)
    finally: open(f'{CLONE}/{f}', 'w').write(src)
print(f'# {len(V)} variants on {" and ".join(TARGETS)}, not caught or not compiled: {missed}')
