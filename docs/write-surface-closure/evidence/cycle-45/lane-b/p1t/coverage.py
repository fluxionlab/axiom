#!/usr/bin/env python3
# One-off (cycle 45 lane B, M-04 step (2a) fourth batch): every declaration the P1 union prints as REPORT, GUARDED
# (stop point) or EXCLUDED, and the accepted batch list(s) its name is on (batches.tsv). Not a gate, not maintained.
# usage (repository root): python3 -I coverage.py <batches.tsv> <p1t output file (with --exclude)>
# Prints one line per declaration and a summary; exits 1 when some declaration is on no batch list.
import collections, sys

bt, out = sys.argv[1], sys.argv[2]
on = collections.defaultdict(list)
for l in open(bt, encoding='utf-8'):
    l = l.rstrip('\n')
    if not l.strip() or l.startswith('#'):
        continue
    batch, path, take = l.split('\t')
    names = [x.strip() for x in open(path, encoding='utf-8') if x.strip() and not x.startswith('#')]
    if take != 'all':
        names = names[:int(take)]
    for n in names:
        on[n].append(batch)
    print(f'LIST\t{batch}\t{len(names)} names\t{path}')
rows, in_union = [], False
for l in open(out, encoding='utf-8'):
    l = l.rstrip('\n')
    if l.startswith('== union'):
        in_union = True
        continue
    if in_union and l.startswith('== '):
        break
    if in_union and l.split('\t')[0] in ('REPORT', 'GUARDED', 'EXCLUDED'):
        f = l.split('\t')
        rows.append((f[0], f[1], f[2]))
missing = 0
count = collections.Counter()
for status, at, name in rows:
    b = on.get(name, [])
    count[status] += 1
    if not b:
        missing += 1
    print(f'{status}\t{at}\t{name}\t' + (','.join(b) if b else 'ON-NO-BATCH-LIST'))
multi = [n for n, b in on.items() if len(b) > 1]
print('union: ' + ' '.join(f'{k} {count[k]}' for k in ('REPORT', 'GUARDED', 'EXCLUDED'))
      + f'; on no batch list {missing}; names on more than one list {len(multi)}'
      + (' (' + ', '.join(sorted(multi)) + ')' if multi else ''))
unreached = sorted(set(on) - {r[2] for r in rows})
print(f'batch-list names that the union does not print as REPORT/GUARDED/EXCLUDED: {len(unreached)}'
      + (' (' + ', '.join(unreached) + ')' if unreached else ''))
sys.exit(1 if missing else 0)
