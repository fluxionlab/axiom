"""Which rows of the batches of M-04 step (8) are, or name in their present text, a declaration that a pending change to src/ touches.
usage (repository root): python3 batch_files.py <checkout with the deletion list of M-06 step (5)>
The rows are not adjudicated yet, so a basis written later can name more: the check is run again on the bases."""
import re, sys, pathlib
D = pathlib.Path('docs/write-surface-closure')
split = lambda l: [c.strip() for c in re.split(r'(?<!\\)\|', l)[1:-1]]
rows = {}
for p in ('population.md', 'population-additions.md'):
    for l in open(D / p, encoding='utf-8'):
        if re.match(r'^\| (TR|HX|SC|OV|AD|SN)-\d+ \|', l): x = split(l); rows[x[0]] = x
DEF = re.compile(r'^(?:pub(?:\([a-z]+\))? )?(?:async )?(?:fn(?:\[[^\]]*\])?|struct|enum) ?([\w:]+)')
def decls(patch):
    out = set(); cur = None
    for l in open(patch, encoding='utf-8'):
        if l.startswith(('diff ', '--- ', '+++ ', 'index ')): cur = None; continue
        if l.startswith('@@'):
            m = DEF.match(l.split('@@', 2)[2].strip()); cur = m.group(1) if m else cur; continue
        m = DEF.match(l[1:].rstrip('\n'))
        if m: cur = m.group(1)
        if l[:1] in '+-' and l[1:].strip() and not l[1:].startswith('///') and cur: out.add(cur)
    return out
rework = {'ReadExecutor::hydrate_lookups', 'Controller::execute_get_query_with_audit_ids'}
step5 = decls(pathlib.Path(sys.argv[1]) / D / 'evidence/cycle-54/lane-b-step4/step5/trial.patch')
step5 = {d for d in step5 if not d.startswith('BusinessTransactionScope::') or d.endswith('with_savepoint')}
print('rework of card 4:', ' '.join(sorted(rework)))
print('M-06 step (5), the seven methods left out:', ' '.join(sorted(step5)))
tot = 0
for l in open(D / 'evidence/cycle-54/lane-a-acceptor/batches-reordered.tsv', encoding='utf-8').read().split('\n')[1:]:
    f = l.split('\t')
    if len(f) != 7: continue
    ids = f[6].split(); tot += len(ids); res = []
    for name, ds in (('rework', rework), ('step (5)', step5)):
        own = [i for i in ids if any(rows[i][2].startswith('`' + d + '`') for d in ds)]
        cit = [i for i in ids if i not in own and any(re.search(r'`' + re.escape(d) + r'`', ' '.join(rows[i])) for d in ds)]
        res.append(f'{name}: is {" ".join(own) or "-"}, names {" ".join(cit) or "-"}')
    print(f[0].split()[0], len(ids), '|', ' | '.join(res))
print('rows', tot)
