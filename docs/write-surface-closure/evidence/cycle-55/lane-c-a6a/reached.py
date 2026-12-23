#!/usr/bin/env python3
# After evidence/cycle-55/lane-c-a2/reached.py, for the package src/migration.
# For each root: the declarations of src/migration that it reaches by name, and of those the ones that send a statement, open a
# transaction, call another package with a capability, or call a handler the application gave. "By name" over-approximates: `f(` is a
# call of every declaration of the package named f, except where the receiver is a value of another package (OTHER) or a type is written.
# usage (repository root): python3 -B docs/write-surface-closure/evidence/cycle-55/lane-c-a6a/reached.py COMMIT
import re, subprocess, sys
rev = sys.argv[1]
def git(*a):
    return subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
PKG = 'src/migration/'
decls = []
for p in git('ls-tree', '-r', '--name-only', rev, PKG).split():
    if not p.endswith('.mbt') or p.endswith('test.mbt'):
        continue
    ls = git('show', f'{rev}:{p}').split('\n')
    st = [i for i, l in enumerate(ls) if l.startswith('///|')] + [len(ls)]
    for a, b in zip(st, st[1:]):
        code = [(i + 1, l) for i, l in enumerate(ls[a:b], a) if not l.lstrip().startswith('//')]
        m = next(((i, l, m) for i, l in code if (m := re.match(r'(?:pub )?(?:impl (.*?) with )?(?:async )?fn ?(?:\[\w+\] ?)?(?:(\w+)::)?(\w+)', l))), None)
        if m:
            i, l, g = m
            decls.append(dict(name=g.group(3), own=g.group(2) or (g.group(1).split(' for ')[-1] if g.group(1) else None), trait=bool(g.group(1)),
                              file=p[len(PKG):], at=i, end=b, head=l, body='\n'.join(x for _, x in code), code=code))
ROOTS = [
    ('TR-086', 'MigrationEngine::generate_migration_diff('), ('TR-087', 'MigrationEngine::validate_approved_diff('),
    ('-', 'async fn simulate_cascade_deletion_scope_inner('),
    ('TR-092', 'pub async fn save_migration_manifest('), ('TR-094', 'fn discard_unfinished_migration_run('),
    ('TR-095', 'MigrationEngine::create_migration_baseline('), ('TR-096', 'MigrationEngine::setup('),
    ('TR-097', 'MigrationSetupHook with fn after_setup('),
    # What the rows call beside the simulation and the writes named above.
    ('read', 'async fn load_migration_manifest('), ('read', 'async fn introspect_database_catalog('),
    ('read', 'fn plan_migration_schema('), ('read', 'async fn query_table_row_count('),
    ('read', 'async fn get_destructive_deletion_scope('), ('read', 'async fn load_unfinished_migration_run('),
    ('read', 'async fn collect_already_promoted_tables('), ('read', 'async fn require_account_of_replaced_rows('),
    ('read', 'async fn find_catalog_superset_violations('), ('read', 'fn find_constraint_reconciliation_violations('),
]
CALL = re.compile(r'(@\w+\.)?(?:\b(\w+)(::|\.))?\b(\w+)\(')
OTHER = ('controller', 'storage', 'driver', 'tx', 'd', 'ctx', 'handle', 'catalog', 'tracker')
MARKS = [
    ('statement', re.compile(r'\.execute\(')),
    ('transaction', re.compile(r'with_transaction\(|begin_transaction\(')),
    ('capability', re.compile(r'(\w+)\(\s*(?:@kernel\.Cap::mint\(\)|cap\b)', re.S)),
    ('text', re.compile(r'"((?:INSERT|UPDATE|DELETE|ALTER|CREATE|DROP|TRUNCATE|REINDEX|VACUUM|SET|LOCK) [^"]*)')),
    ('controller', re.compile(r'controller\.((?!storage\b|driver\b)\w+)\(')),
    ('handler', re.compile(r'handlers\.(event_rebuild|async_completion|default_generators|state_values)\.get\(')),
]
def callees(d):
    out = []
    for q in CALL.finditer(d['body']):
        pkg, recv, sep, name = q.groups()
        if pkg or sep == '.' and recv in OTHER:
            continue
        for e in decls:
            if e['name'] != name or e is d or sep == '::' and e['own'] != recv or not sep and e['own'] and d['body'][max(0, q.start() - 1):q.start()] != '.':
                continue
            if sep == '.' and not e['own']:
                continue
            out.append(e)
    return out
for row, mark in ROOTS:
    root = [d for d in decls if mark in d['head']]
    assert len(root) == 1, (row, mark, [d['head'] for d in root])
    todo, seen = root[:], [root[0]]
    while todo:
        for e in callees(todo.pop()):
            if e not in seen:
                seen.append(e); todo.append(e)
    print(f"{row}\t{root[0]['file']}:{root[0]['at']}\tdeclarations reached {len(seen)}")
    for e in sorted(seen, key=lambda e: (e['file'], e['at'])):
        hits = []
        for k, r in MARKS:
            for q in r.finditer(e['body']):
                n = e['code'][e['body'][:q.start()].count('\n')]
                hits.append(f"{k} :{n[0]} " + (q.group(1)[:60] if q.groups() else n[1].strip()[:60]))
        if hits:
            print(f"\t{e['file']}:{e['at']}-{e['end']}\t{(e['own'] + '::' if e['own'] else '') + e['name']}\n\t\t" + '\n\t\t'.join(hits))
print(f'# {rev}: declarations of the package {len(decls)}')
