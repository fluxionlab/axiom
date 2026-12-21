#!/usr/bin/env python3
"""One-off: compiler-driven population of the units that call the symbols a milestone deletes
(design contract 3 "two classes": the population is every unit that calls a deleted symbol, taken from
the compiler's error positions after the symbols are deleted).

Usage: python3 -I census.py <copy-dir> <m05|m06> <native|js> <out-prefix>

<copy-dir> is a scratch export (`git archive <rev>`) of the tree; this script edits it in place.
1. mutate: the definitions of the milestone's symbols are renamed to `census_gone_<name>`, so they are
   no longer reachable under their names. Non-test callers inside the library (the two ManagedRuntime
   forwards and the TestWriter forwards for M-05) are pointed at the renamed definitions so that the
   libraries still compile and every test file is checked.
2. loop: `moon check --target T --no-mbti --output-json`; every `[4015] Type X has no method NAME` with
   NAME one of the milestone's method names and X one of its receiver types is a call site. The
   identifier at the reported position is renamed to `census_gone_<NAME>` so that errors it hid show up
   in the next round. Any other error is collateral (printed, not counted). An error in a non-test
   source file stops the loop. The loop ends when a round reports no error.
Outputs: <out-prefix>-sites.tsv (path, line, col, receiver type, method, round),
         <out-prefix>-rounds.txt, <out-prefix>-other.tsv.
"""
import json, os, re, subprocess, sys

copy, ms, target, out = sys.argv[1:5]
os.chdir(copy)

M05_METHODS = ['create_fact', 'create_facts_batch', 'update_fact', 'delete_fact',
               'create_relation', 'update_relation', 'delete_relation']
if ms == 'm05':
    # (file, definition prefix) pairs and the receiver types the compiler names
    DEFS = [('src/runtime/controller.mbt', 'pub async fn Controller::' + m + '(') for m in M05_METHODS]
    DEFS += [('src/facade.mbt', 'pub async fn ManagedRuntime::' + m + '(') for m in ['create_fact', 'create_facts_batch']]
    TYPES = {'Controller', 'ManagedRuntime'}
    METHODS = set(M05_METHODS)
    # library callers redirected to the renamed definitions (non-test forwards)
    REDIRECT = [('src/facade.mbt', 'self.controller.create_fact(', 'self.controller.census_gone_create_fact('),
                ('src/facade.mbt', 'self.controller.create_facts_batch(', 'self.controller.census_gone_create_facts_batch(')]
    for m in M05_METHODS:
        REDIRECT.append(('src/runtime/test_writer.mbt', 'self.controller.' + m + '(', 'self.controller.census_gone_' + m + '('))
elif ms == 'm06':
    DEFS = [('src/runtime/business_transaction.mbt', 'pub async fn BusinessTransactionScope::' + m + '(') for m in M05_METHODS]
    DEFS += [('src/runtime/business_transaction.mbt', 'pub async fn StorageTransactionScope::' + m + '(') for m in ['create_fact', 'create_facts_batch']]
    DEFS += [('src/runtime/business_transaction.mbt', 'pub async fn[T] Controller::run_in_storage_transaction(')]
    DEFS += [('src/runtime/audit.mbt', 'pub async fn TransactionalAuditContext::' + m + '(') for m in ['create_fact', 'create_facts_batch']]
    TYPES = {'BusinessTransactionScope', 'StorageTransactionScope', 'TransactionalAuditContext', 'Controller'}
    METHODS = set(M05_METHODS) | {'run_in_storage_transaction'}
    REDIRECT = []
else:
    sys.exit('milestone must be m05 or m06')


def edit(path, old, new, count=1):
    s = open(path).read()
    n = s.count(old)
    if n != count:
        sys.exit(f'expected {count} occurrence(s) of {old!r} in {path}, found {n}')
    open(path, 'w').write(s.replace(old, new))


for path, prefix in DEFS:
    name = re.search(r'::([a-z_]+)\($', prefix).group(1)
    edit(path, prefix, prefix.replace('::' + name + '(', '::census_gone_' + name + '('))
for path, old, new in REDIRECT:
    if path.endswith('test_writer.mbt') and not os.path.exists(path):
        continue  # trees before M-05 step (1a) have no TestWriter
    edit(path, old, new)

TEST_RE = re.compile(r'(_test\.mbt|_wbtest\.mbt|\.mbt\.md)$')
ERR_RE = re.compile(r'^Type (?:@[\w/]+\.)?(\w+) has no method (\w+)\.$')
sites, other, rounds = [], [], []
rnd = 0
while True:
    rnd += 1
    p = subprocess.run(['moon', 'check', '--target', target, '--no-mbti', '--output-json'],
                       capture_output=True, text=True)
    diags = []
    for line in p.stdout.splitlines():
        line = line.strip()
        if not line.startswith('{'):
            continue
        d = json.loads(line)
        if d.get('level') == 'error':
            diags.append(d)
    if not diags:
        rounds.append(f'round {rnd}: 0 errors')
        break
    patches = {}
    n_sites = 0
    for d in diags:
        path = os.path.relpath(d['path'], copy)
        m = ERR_RE.match(d['message'])
        loc = d['loc']
        if m and d['error_code'] == 4015 and m.group(1) in TYPES and m.group(2) in METHODS:
            if not TEST_RE.search(path):
                rounds.append(f'round {rnd}: STOP, call site in non-test source {path}:{loc}')
                print('\n'.join(rounds)); sys.exit(2)
            l1, c1 = map(int, loc.split('-')[0].split(':'))
            key = (path, l1, c1)
            if key in patches:
                continue
            patches[key] = m.group(2)
            sites.append((path, l1, c1, m.group(1), m.group(2), rnd))
            n_sites += 1
        else:
            other.append((path, loc, d['error_code'], ' '.join(d['message'].split()), rnd))
            if not TEST_RE.search(path):
                rounds.append(f'round {rnd}: STOP, other error in non-test source {path}:{loc} {d["message"]}')
                print('\n'.join(rounds)); sys.exit(2)
    rounds.append(f'round {rnd}: {len(diags)} errors, {n_sites} call sites, {len(diags) - n_sites} other')
    if n_sites == 0:
        rounds.append(f'round {rnd}: STOP, errors remain but no call site to patch')
        break
    by_file = {}
    for (path, l1, c1), name in patches.items():
        by_file.setdefault(path, []).append((l1, c1, name))
    for path, lst in by_file.items():
        lines = open(path).read().split('\n')
        for l1, c1, name in lst:
            row = lines[l1 - 1]
            # the reported column is 1-based and points at the method name
            if row[c1 - 1:c1 - 1 + len(name)] != name:
                sys.exit(f'{path}:{l1}:{c1}: expected {name!r} at the reported position, found {row[c1-1:c1-1+len(name)]!r}')
            lines[l1 - 1] = row[:c1 - 1] + 'census_gone_' + row[c1 - 1:]
        open(path, 'w').write('\n'.join(lines))

with open(out + '-sites.tsv', 'w') as f:
    f.write('path\tline\tcol\treceiver\tmethod\tround\n')
    for s in sorted(sites):
        f.write('\t'.join(map(str, s)) + '\n')
with open(out + '-other.tsv', 'w') as f:
    f.write('path\tloc\tcode\tmessage\tround\n')
    for o in other:
        f.write('\t'.join(map(str, o)) + '\n')
with open(out + '-rounds.txt', 'w') as f:
    f.write('\n'.join(rounds) + '\n')
    f.write(f'call sites: {len(sites)}\n')
print('\n'.join(rounds))
print('call sites:', len(sites))
