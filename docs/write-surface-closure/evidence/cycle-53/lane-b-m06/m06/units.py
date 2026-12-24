#!/usr/bin/env python3
"""The units of M-06 with the rules of contract 3 each of them meets.

usage: python3 -I units.py <rev> <sites.tsv of census.py m06, taken on rev> <outdir>     (from the repository root)

A unit is a top-level `test` block or function that calls a symbol M-06 deletes, as the compiler reports it, or that D-14 names.
The functions on units, masking and rule R2 are those of evidence/cycle-38/lane-a/classify.py, read from that file.

`groups` is a proxy made by the machine, not a count of judgements: the number of times a run of deleted calls is followed by an
assertion (a helper that asserts is seen only by the name `assert_*`). `direct` counts the calls of `test_writer(..).<method>` in
the unit, `groups+` is the proxy over deleted calls and those together."""
import collections, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '../../../cycle-38/lane-a/classify.py')
rev, tsv, out = sys.argv[1:4]
source = open(SRC).read()
argv, sys.argv = sys.argv, ['classify.py', rev, '/dev/null', tsv, out]
exec(compile(source[:source.index('def main():')], SRC, 'exec'))
sys.argv = argv

SHORT = {'BusinessTransactionScope': 'BTS', 'StorageTransactionScope': 'STX', 'Controller': 'STX',
         'TransactionalAuditContext': 'TAC'}
TW = re.compile(r'\.\s*test_writer\s*\(')
TW_METHOD = re.compile(r'\s*\.\s*(' + '|'.join(METHODS) + r')\s*\(')
C2 = {}
for line in open(os.path.join(HERE, '../../../../test-changes.md')).read().splitlines():
    m = re.match(r'^\| (C2-\d+) \| `([^`]+)` \| `(.+?)` \| ', line)
    if m:
        C2[(m.group(2), m.group(3))] = m.group(1)

sites = read_sites(tsv)
rows = []
for path in sorted({s[0] for s in sites} | {'src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt'}):
    text, base = show(rev, path), show(BASE, path)
    bidx = {(u['kind'], u['name'], u['occ']): u for u in units_of(base, False)} if base else {}
    mk = mask(text, False)
    match = structure(mk)
    starts = [0]
    for l in text.split('\n'):
        starts.append(starts[-1] + len(l) + 1)
    for u in units_of(text, False):
        own = [s for s in sites if s[0] == path and u['start'] <= s[1] <= u['end']]
        r4 = 'restores tx_baseline_snapshots' in u['name']
        if not own and not r4:
            continue
        lo, hi = starts[u['start'] - 1], starts[u['end']]
        direct = []
        for m in TW.finditer(mk, lo, hi):
            o = m.end() - 1
            mm = TW_METHOD.match(mk, match[o] + 1)
            if mm:
                direct.append(mm.start(1))
        marks = [offset_of(text, s[1], s[2]) for s in own]
        asserts = [m.start() for m in ASSERT_IN_BLOCK.finditer(mk, lo, hi)]

        def groups(calls):
            n, pending = 0, False
            for _, kind in sorted([(p, 0) for p in calls] + [(p, 1) for p in asserts]):
                if kind == 0:
                    pending = True
                elif pending:
                    n, pending = n + 1, False
            return n

        rules = []
        for label, s in (('名', u['name']), ('文件名', re.sub(r'\.mbt$', '', os.path.basename(path)))):
            ns = re.sub(r'[ _\-]+', ' ', s.lower())
            rules += [f'R1 {label} "{t}"' for t in R1_TERMS if t in ns]
        r2s = collections.OrderedDict()
        for s in own:
            for h in r2(text, mk, match, s[1], s[2], s[4])[0]:
                r2s.setdefault(h, []).append(s[1])
        rules += [f'R2 {h}@{",".join(map(str, v))}' for h, v in r2s.items()]
        if own:
            rules.append('R3')
        if r4:
            rules.append('R4 D-14')
        b = bidx.get((u['kind'], u['name'], u['occ']))
        recv = collections.Counter(SHORT[s[3]] for s in own)
        rows.append([path, u['name'], f"{b['start']}-{b['end']}" if b else 'NEW', f"{u['start']}-{u['end']}",
                     recv['BTS'], recv['STX'], recv['TAC'], len(direct), groups(marks), groups(marks + direct),
                     '; '.join(rules), C2.get((path, u['name']), '')])

os.makedirs(out, exist_ok=True)
with open(os.path.join(out, 'units.tsv'), 'w') as f:
    f.write('id\tpath\tunit\tlines_base\tlines_rev\tBTS\tSTX\tTAC\tdirect\tgroups\tgroups+\trules\tM-05 id\n')
    for i, r in enumerate(rows, 1):
        f.write('\t'.join([f'M6-{i:02d}'] + [str(x) for x in r]) + '\n')
with open(os.path.join(out, 'summary.txt'), 'w') as f:
    p = lambda *a: print(*a, file=f)
    tot = lambda k: sum(r[k] for r in rows)
    p(f'# rev {rev}; baseline {BASE}')
    p(f'call sites: {len(sites)}; in the table: {tot(4) + tot(5) + tot(6)} (BTS {tot(4)}, STX {tot(5)}, TAC {tot(6)})')
    p(f'units: {len(rows)}, of which with a call: {sum(1 for r in rows if r[4] + r[5] + r[6])}; files: {len({r[0] for r in rows})}')
    p(f'units by the holders called: ' + ', '.join(f'{k}: {v}' for k, v in sorted(collections.Counter(
        '+'.join(n for n, c in zip(('BTS', 'STX', 'TAC'), r[4:7]) if c) or 'none' for r in rows).items())))
    p(f'units with calls of the test writer: {sum(1 for r in rows if r[7])} ({tot(7)} calls)')
    p(f'units with an M-05 id: {sum(1 for r in rows if r[11])}')
    p(f'units without a counterpart on the baseline: {sum(1 for r in rows if r[2] == "NEW")}')
    p(f'proxy groups over deleted calls: {tot(8)}; with the test writer: {tot(9)}')
print(open(os.path.join(out, 'summary.txt')).read())
