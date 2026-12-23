"""Takes one check or one notification at a time out of a clone of the fix and runs the tests of it.

usage: python3 -B variants.py <clone of the fix> [native|js ...] [only=<part of a name>]
For js, NODE_PATH must name the node_modules of the original.
Both test files are run, the first one alone if it already catches the variant. A variant that no test
catches is printed as MISSED, one that does not compile as DOES NOT COMPILE. A test that failed because
it could not connect does not count; it is listed as such. The clone is changed.
"""
import fcntl, re, subprocess, sys, time
ONLY = [a[5:] for a in sys.argv[2:] if a.startswith('only=')]
CLONE, TARGETS = sys.argv[1], [a for a in sys.argv[2:] if not a.startswith('only=')] or ['native', 'js']
TESTS = ['src/engine_registration_test.mbt', 'src/async_computations/engine_schema_mismatch_test.mbt']
D = 'src/async_computations/'
S, O, T, P, M = (D + f + '.mbt' for f in ['engine_schema', 'outbox', 'scheduled_trigger', 'external_process', 'managed_worker'])
C = 'src/runtime/controller.mbt'
HOOK = 'impl @runtime.RuntimeHook for %s with fn %s('
ERASE = 'impl @runtime.PiiErasureHook for OutboxEngine with fn %s('
OPEN = 'let (schema, table_map) = (self.schema.schema, self.schema.table_map)\n'
PHASE1 = 'after_propagation_before_finalize'
TOLD = '  self.schema.registered_at(schema)\n'
BOUND = 'let bound = { ..self, schema: self.schema.attached_to(controller.schema), }\n'
# name, file, the declaration to change (its beginning), text, replacement
V = [
    ('register_hook does not tell the hook', C, 'fn Controller::register_hook(', '  hook.on_registered(self.schema)\n', ''),
    ('register_pii_erasure_hook does not tell the hook', C, 'fn Controller::register_pii_erasure_hook(', '  hook.on_registered(self.schema)\n', ''),
    ('OutboxEngine: told as an erasure hook, does not compare', O, ERASE % 'on_registered', TOLD, '  let _ = (self, schema)\n'),
    ('OutboxEngine: attach registers the engine itself for erasures', O, 'fn OutboxEngine::attach(', 'register_pii_erasure_hook(bound)', 'register_pii_erasure_hook(self)'),
    ('OutboxEngine: attach registers the engine itself for commits', O, 'fn OutboxEngine::attach(', 'register_hook(bound)', 'register_hook(self)'),
]
for f, e in [(O, 'OutboxEngine'), (T, 'ScheduledTriggerEngine'), (P, 'ExternalProcessEngine')]:
    look = 'let (schema, table_map) = self.schema.declared_for(ctx.schema())\n' if f == P else 'let _ = self.schema.declared_for(ctx.schema())\n'
    V += [
        (e + ': told, does not compare', f, HOOK % (e, 'on_registered'), TOLD, '  let _ = (self, schema)\n'),
        (e + ': on_setup does not look', f, HOOK % (e, 'on_setup'), '  let _ = self.schema.declared_for(storage.schema)\n', ''),
        (e + ': on_setup does not compare', f, HOOK % (e, 'on_setup'), 'self.schema.declared_for(storage.schema)', 'self.schema.declared()'),
        (e + ': phase 1 does not look', f, HOOK % (e, PHASE1), look, OPEN if f == P else ''),
        (e + ': phase 1 does not compare', f, HOOK % (e, PHASE1), 'self.schema.declared_for(ctx.schema())', 'self.schema.declared()'),
        (e + ': before_commit does not look', f, HOOK % (e, 'before_commit'), 'let (schema, table_map) = self.schema.declared()\n', OPEN),
        (e + ': attach registers the engine itself', f, 'fn %s::attach(' % e, BOUND, 'let _ = self.schema.attached_to(controller.schema)\n  let bound = self\n'),
        (e + ': attach compares nothing', f, 'fn %s::attach(' % e, BOUND, 'let bound = { ..self, schema: { ..self.schema, registered: Same, given: Same, }, }\n'),
    ]
V += [
    ('an erasure does not look', O, ERASE % 'on_erase_subject', 'let (schema, table_map) = self.schema.declared()\n', OPEN),
    ('attaching counts as registering', S, 'fn EngineSchema::attached_to(', '  self.given = self.given.then(self.against(controllers))\n', '  self.registered_at(controllers)\n'),
    ('attaching tells the engine itself nothing', S, 'fn EngineSchema::attached_to(', '  self.given = self.given.then(self.against(controllers))\n', ''),
    ('registering does not count for the hooks', S, 'fn EngineSchema::registered_at(', '  self.registered = self.registered.then(standing)\n', '  self.registered = self.registered\n'),
    ('registering does not count for what is given no controller', S, 'fn EngineSchema::registered_at(', '  self.given = self.given.then(standing)\n', ''),
    ('a hook goes by where the engine was attached', S, 'fn EngineSchema::declared(', 'self.refusal(self.registered)', 'self.refusal(self.given)'),
    ('fail_outbox goes by where the engine is registered', S, 'fn EngineSchema::require(', 'self.refusal(self.given)', 'self.refusal(self.registered)'),
    ('a refusal is not final', S, 'fn SchemaStanding::then(', 'if self is Different {', 'if self is Different && false {'),
    ('a schema at hand makes up for another controller', S, 'fn EngineSchema::declared_for(', '    (Different, _) => Different\n', ''),
    ('a schema at hand makes up for no controller', S, 'fn EngineSchema::declared_for(', '    (_, Unchecked) => Unchecked\n', ''),
    ('a schema at hand is not compared', S, 'fn EngineSchema::declared_for(', '_ => self.against(controllers)', '_ => { let _ = controllers\n Same }'),
    ('a copy keeps where the engine is registered', S, 'fn EngineSchema::bound_to(', 'registered: Unchecked, ', ''),
    ('a copy is not compared', S, 'fn EngineSchema::bound_to(', '  bound.given = bound.against(controllers)\n', '  let _ = controllers\n  bound.given = Same\n'),
    ("the engine keeps the application's value", S, 'fn EngineSchema::against(', '    self.schema = controllers\n', '    self.schema = self.schema\n'),
    ('the same is ==', S, 'fn same_declarations(', 'written_out(a) == written_out(b)', 'a == b'),
    ('the same is one value', S, 'fn same_declarations(', ' || written_out(a) == written_out(b)', ''),
    ('written out to the usual depth', S, 'fn written_out(', ', max_depth=0x7fffffff', ''),
    ('a timer is stored without a look', T, HOOK % ('ScheduledTriggerEngine', 'on_schedule_timer'), '  let _ = self.schema.declared_for(ctx.schema())\n', '  let _ = self\n'),
    ('a timer is stored without comparing', T, HOOK % ('ScheduledTriggerEngine', 'on_schedule_timer'), 'self.schema.declared_for(ctx.schema())', 'self.schema.declared()'),
    ('fail_outbox does not look', O, 'fn OutboxEngine::fail_outbox(', 'let (schema, table_map) = self.schema.require()\n', OPEN),
    ('fail_outbox refuses only another schema', O, 'fn OutboxEngine::fail_outbox(', 'let (schema, table_map) = self.schema.require()\n', 'if self.schema.given is Different { let _ = self.schema.require() }\n  ' + OPEN),
    ('drain_due_triggers does not look', T, 'fn ScheduledTriggerEngine::drain_due_triggers(', '  let _ = self.schema.bound_to(controller.schema).require()\n', ''),
    ('drain_due_triggers goes by what the engine was found to be', T, 'fn ScheduledTriggerEngine::drain_due_triggers(', 'self.schema.bound_to(controller.schema).require()', 'self.schema.require()'),
    ('settle_external_process does not look', P, 'fn ExternalProcessEngine::settle_external_process(', '  let _ = self.schema.bound_to(controller.schema).require()\n', '  let _ = self\n'),
    ('settle_external_process goes by what the engine was found to be', P, 'fn ExternalProcessEngine::settle_external_process(', 'self.schema.bound_to(controller.schema).require()', 'self.schema.require()'),
    ('the worker: the outbox is not compared with its controller', M, 'fn ManagedWorker::new(', '\n    .bound_to(controller),', ','),
    ('the worker: the triggers are not compared with its controller', M, 'fn ManagedWorker::new(', 'triggers: triggers.map(e => e.bound_to(controller)),', 'triggers,'),
    ('the worker: the processes are not compared with its controller', M, 'fn ManagedWorker::new(', 'external_processes: external_processes.map(e => e.bound_to(controller)),', 'external_processes,'),
]

V = [
    ('own: a hook nobody told is let through', S, 'fn EngineSchema::declared(', 'match self.refusal(self.registered) {', 'match (if self.registered is Unchecked { None } else { self.refusal(self.registered) }) {'),
    ('own: only the first registration counts', S, 'fn EngineSchema::registered_at(', '  self.registered = self.registered.then(standing)\n', '  if self.registered is Unchecked { self.registered = standing }\n'),
    ('own: only the last registration counts', S, 'fn EngineSchema::registered_at(', '  self.registered = self.registered.then(standing)\n', '  self.registered = standing\n'),
    ('own: only the last controller it was attached to counts', S, 'fn EngineSchema::attached_to(', 'self.given.then(self.against(controllers))', 'self.against(controllers)'),
    ('own: an erasure goes by where the engine was attached', O, ERASE % 'on_erase_subject', 'let (schema, table_map) = self.schema.declared()\n', 'let (schema, table_map) = self.schema.require() catch { _ => raise @runtime.RuntimeError::Unsupported("refused") }\n'),
    ('own: only an erasure hook is told, not the other way round', O, HOOK % ('OutboxEngine', 'on_registered'), TOLD, '  self.schema.given = self.schema.given.then(self.schema.against(schema))\n'),
    ('own: a schema at hand is not looked at, only what is known', S, 'fn EngineSchema::declared_for(', 'match self.refusal(standing) {', 'let _ = standing\n  match self.refusal(self.given) {'),
    ('own: the outbox: on_setup answers for registering', O, HOOK % ('OutboxEngine', 'on_setup'), '  let _ = self.schema.declared_for(storage.schema)\n', '  self.schema.registered_at(storage.schema)\n  let _ = self.schema.declared()\n'),
    ('own: the triggers: on_setup answers for registering', T, HOOK % ('ScheduledTriggerEngine', 'on_setup'), '  let _ = self.schema.declared_for(storage.schema)\n', '  self.schema.registered_at(storage.schema)\n  let _ = self.schema.declared()\n'),
    ('own: the processes: on_setup answers for registering', P, HOOK % ('ExternalProcessEngine', 'on_setup'), '  let _ = self.schema.declared_for(storage.schema)\n', '  self.schema.registered_at(storage.schema)\n  let _ = self.schema.declared()\n'),
    ('own: the triggers: before_commit looks after the first write', T, HOOK % ('ScheduledTriggerEngine', 'before_commit'), 'let (schema, table_map) = self.schema.declared()\n', 'let (schema, table_map) = self.schema.declared() catch { _ => return }\n'),
]
# The lock of the test runs is held for about four minutes at a time, then given to whoever waits.
LOCK, since = open('/private/tmp/claude-501/s/189661908435/scratchpad/variants.lock'), None
def turn():
    global since
    if since and time.time() - since < 240: return
    if since: fcntl.flock(LOCK, fcntl.LOCK_UN); time.sleep(3)
    fcntl.flock(LOCK, fcntl.LOCK_EX); since = time.time()
def run(target, tests):
    turn()
    r = subprocess.run(['moon', 'test', '--target', target, tests], cwd=CLONE, capture_output=True, text=True)
    out = r.stdout + r.stderr
    total = re.search(r'Total tests: (\d+), passed: (\d+), failed: (\d+)', out)
    failed = set()
    for part in re.split(r'(?m)^(?=\[fluxionlab/axiom\] test )', out):
        m = re.search(r'\("(engine (?:schema|registration): .*?)"\) failed', part)
        if m and 'ConnectionFailed' in part: print('\tcould not connect: ' + m.group(1))
        elif m: failed.add(m.group(1))
    failed = sorted(failed)
    return total, failed, out
def verdict(name):
    missed, first = 0, None
    for t in TARGETS:
        for tests in TESTS:
            total, failed, out = run(t, tests)
            if not total or failed:
                break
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
def changed(name, f, decl, old, new):
    src = open(f'{CLONE}/{f}').read()
    i = src.index(decl); j = src.find('\n///|\n', i); j = len(src) if j < 0 else j
    part = src[i:j]
    assert src.count(decl) == 1 and part.count(old) == 1, (name, src.count(decl), part.count(old))
    return src, src[:i] + part.replace(old, new) + src[j:]
for v in V: changed(*v)
missed = verdict('the fix')
for name, f, decl, old, new in V:
    src, text = changed(name, f, decl, old, new)
    open(f'{CLONE}/{f}', 'w').write(text)
    try: missed += verdict(name)
    finally: open(f'{CLONE}/{f}', 'w').write(src)
print(f'# {len(V)} variants on {" and ".join(TARGETS)}, not caught or not compiled: {missed}')
