#!/usr/bin/env python3
"""Every completion condition of the rework of card 3, native and js, each with what is expected of it.

usage: verify.py <repository> <commit> <directory to make> [sqlite]
Under the lock of the variants. The files run as committed, on SQLite and PostgreSQL (127.0.0.1:55439,
which has to be there already). Then each variant runs on SQLite only and on PostgreSQL only: a test ends
at its first failure, so a variant that is red on SQLite says nothing of PostgreSQL.
With `sqlite`, everything runs on SQLite only.
Exits 0 where everything is as expected. Whatever it started has ended by then, and the clone is gone.
"""
import os, re, shutil, signal, subprocess, sys, time

repo, commit, where = os.path.abspath(sys.argv[1]), sys.argv[2], os.path.abspath(sys.argv[3])
lite = sys.argv[4:] == ['sqlite']
LIMIT = 240  # s, for one run of the tests; one that has not ended by then hangs
HOME = os.environ['HOME']
env = dict(os.environ, PATH=':'.join([HOME + '/.moon/bin', HOME + '/.nvm/versions/node/v26.11.1/bin',
    '/opt/homebrew/opt/libpq/bin', '/opt/homebrew/bin', os.environ['PATH']]),
    AXIOM_PG_URL='postgresql://axiom:axiom@127.0.0.1:55439/axiom_default')
for name in ('HOST', 'PORT', 'USER', 'PASSWORD', 'DB'): env.pop('AXIOM_PG_' + name, None)

R = 'src/runtime/business_transaction_'
READ, DISPATCH, MAP = R + 'running_read_test.mbt', R + 'running_dispatch_test.mbt', 'src/kernel_map_changed_by_the_application_test.mbt'
BT, KEPT, TABLES = 'src/runtime/business_transaction.mbt', R + 'scope_kept_test.mbt', 'src/storage/table_map.mbt'

r = 'running read: '
SAVEPOINT, BODY, LOCKED = r + 'left behind by a savepoint', r + 'left behind by the body', r + 'every row it says is locked is'
def reads(db):
    return [r + 'no dispatch and no savepoint begins beside it, whichever it is', r + 'what a dispatch refused beside it leaves',
    r + 'once it has failed or was cancelled, the scope is free', SAVEPOINT, BODY] + ([] if db == 'SQLite' else [LOCKED])
BACKOFF = 'running dispatch: left behind by a cancelled savepoint while it waits for the next attempt'
SHARED = 'the mapping of the kernel: nothing of it is shared with a mapping of the application, nor with the schema'

SHORT = (READ, '@async.with_timeout(20000, ', '@async.with_timeout(3000, ')
ARRIVES = '  self.waiting = self.waiting + 1\n'
FOUND = '  let found = f()\n  if !self.is_active() {\n'
LEFT = '        if inner.occupant is Some(_) {\n          self.state.aborted'
variants = {
    'none': [],
    # the read is at the gate, and the test is not told
    'arrives-unseen': [SHORT, (READ, ARRIVES, '  self.waiting = self.waiting + 0\n')],
    # the read comes to the gate only after the test has given up
    'arrives-late': [SHORT, (READ, ARRIVES, '  @async.sleep(4000) catch {\n    _ => ()\n  }\n' + ARRIVES)],
    # a transaction whose body leaves a read behind is refused
    'H1': [(BT, '    if bt.is_running() {\n      raise', '    if bt.is_running() || bt.state.reading > 0 {\n      raise')],
    # what a read finds is handed out after the body, after the savepoint
    'A9': [(BT, FOUND, '  let found = f()\n  if self.closed {\n')],
    'R4': [(BT, FOUND, '  let found = f()\n  if false {\n')],
    # what the callback of a savepoint left running does not count where it was cancelled
    'Z16': [(BT, LEFT, LEFT.replace('Some(_)', 'Some(_) && !@async.is_being_cancelled()'))],
    # an array in the values of `In`, a `Coalesce` in a `Coalesce`: only the outer one is copied
    'B1': [(TABLES, '        In(values) => In(values.map(own_json))', '        In(values) => In(values.copy())')],
    'B7': [(TABLES, '    Coalesce(items) => Coalesce(items.map(own_scalar_expr))', '    Coalesce(items) => Coalesce(items.copy())')],
}
# database, variant, file, the block to run alone (None: the whole file), the tests there are, those that fail, targets
both = ('native', 'js')
first = 'SQLite' if lite else 'both'
plan = [(first, 'none', READ, None, len(reads(first)), [], both), (first, 'none', DISPATCH, None, 5, [], both),
    (first, 'none', MAP, None, 4, [], ('native',)), (first, 'none', MAP, None, 5, [], ('js',))]
for db in ('SQLite',) if lite else ('SQLite', 'PostgreSQL'):
    n = len(reads(db))
    plan += [(db, v, READ, block, 1, [block], both) for v in ('arrives-unseen', 'arrives-late') for block in reads(db)]
    plan += [(db, 'H1', READ, BODY, 1, [BODY], both), (db, 'A9', READ, None, n, [BODY], both),
        (db, 'R4', READ, None, n, [SAVEPOINT, BODY], both), (db, 'Z16', DISPATCH, None, 5, [BACKOFF], both)]
# that block opens no database; it walks the graph of the objects, which only js can
plan += [(first, 'B1', MAP, SHARED, 1, [SHARED], ('js',)), (first, 'B7', MAP, SHARED, 1, [SHARED], ('js',))]

def change(edits):
    for path, old, new in edits:
        text = open(path).read()
        if text.count(old) != 1: sys.exit(f'{path}: {text.count(old)} places for {old!r}')
        open(path, 'w').write(text.replace(old, new))

def only(db):
    """The tests on one database. Of the map only the files as they are run on one, and that on SQLite."""
    if db == 'both': return
    lite_db = '  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()\n  f(db, "SQLite")\n  db.close()\n'
    pg_db = '  @driver.with_isolated_pg_db(name, async fn(pg) { f(pg, "PostgreSQL") })\n'
    change([(KEPT, lite_db + pg_db, lite_db + '  ignore(name)\n' if db == 'SQLite' else pg_db)])
    text = open(DISPATCH).read()
    if text.count('for on_pg in [false, true]') != 3: sys.exit('the loops over the databases are not as expected')
    open(DISPATCH, 'w').write(text.replace('for on_pg in [false, true]', f"for on_pg in [{'false' if db == 'SQLite' else 'true'}]"))
    if db != 'SQLite': return
    change([
        (MAP, '  @driver.with_isolated_pg_db(prefix, async fn(pg) { body(pg, "PostgreSQL") })\n', '  ignore(prefix)\n'),
        (MAP, 'assert_eq(told, ["refused", "Made: ", "refused", "Made: "])', 'assert_eq(told, ["refused", "Made: "])'),
        (MAP, 'assert_eq(seen, ["SQLite", declared, "PostgreSQL", declared])', 'assert_eq(seen, ["SQLite", declared])')])
    text = open(READ).read()  # its last block is for PostgreSQL
    open(READ, 'w').write(text[:text.index('///|\n/// The rows are locked one entity after the other.')])

def calm():
    while not lite and int(subprocess.run(['zprint', 'pfstatepl'], capture_output=True, text=True).stdout.split('pfstatepl')[1].split()[-3]) > 5000:
        time.sleep(5)

def run(target, path, block):
    """What `moon test` said, or None where it did not end. Everything it started ends with it."""
    with open(where + '/.git/out', 'w+b') as out:
        p = subprocess.Popen(['moon', 'test', '--target', target, path] + (['--filter', block] if block else []),
            stdout=out, stderr=subprocess.STDOUT, env=env, start_new_session=True)
        try: p.wait(LIMIT); ended = True
        except subprocess.TimeoutExpired: ended = False
        try: os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError: pass
        p.wait(); out.seek(0)
        return out.read().decode(errors='replace') if ended else None

if not lite and subprocess.run(['pg_isready', '-q', '-h', '127.0.0.1', '-p', '55439'], env=env).returncode:
    sys.exit('PostgreSQL is not at 127.0.0.1:55439')
subprocess.run(['git', 'clone', '-q', '--shared', repo, where], check=True)
os.chdir(where)
wrong = 0
try:
    subprocess.run(['git', 'checkout', '-q', commit], check=True)
    os.symlink(repo + '/node_modules', 'node_modules')
    print('at', subprocess.run(['git', 'log', '-1', '--format=%h'], capture_output=True, text=True).stdout.strip(),
        'SQLite only' if lite else 'SQLite and PostgreSQL', flush=True)
    for db, variant, path, block, count, red, targets in plan:
        subprocess.run(['git', 'checkout', '-q', '--', 'src'], check=True)
        only(db)
        change(variants[variant])
        for target in targets:
            calm(); began = time.time(); said = run(target, path, block)
            head = f'{db} | {variant} | {target} | {os.path.basename(path)}' + (f' | {block}' if block else '')
            if said is None: ok, what = False, f'DOES NOT END in {LIMIT} s'
            else:
                total = re.search(r'^Total tests: (\d+), passed: (\d+), failed: (\d+)\.', said, re.M)
                failed = sorted(set(re.findall(r'^\[fluxionlab.*?\("(.*)"\) failed', said, re.M)))
                what = total.group(0) if total else 'DOES NOT COMPILE: ' + said[-600:]
                unreached = 'ConnectionFailed' in said
                ok = bool(total) and int(total.group(1)) == count and failed == sorted(red) and int(total.group(3)) == len(red) and not unreached
                if unreached: what += ' ConnectionFailed: says nothing, run it again'
                why = [line[:330] for line in said.splitlines() if re.match(r'\[fluxionlab.* failed', line)]
                what += ''.join('\n      ' + re.sub(r'^.*?\("', '("', line) for line in why)
            wrong += not ok
            print(('as expected ' if ok else 'NOT AS EXPECTED ') + f'{head}: {what}  ({time.time() - began:.0f} s)', flush=True)
finally:
    os.chdir('/'); shutil.rmtree(where)
print('everything as expected' if not wrong else f'{wrong} not as expected')
sys.exit(bool(wrong))
