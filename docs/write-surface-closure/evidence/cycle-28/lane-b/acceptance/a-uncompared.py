# What carry.py does not compare, checked against the only declarations that differ after normalisation (02):
# (a) the sections and appendices it does not expand; (b) identifiers named in a carried row's basis without a location.
import re
P = open('docs/write-surface-closure/population.md', encoding='utf-8').read()
def section(start, end):
    a = P.index(start); return P[a:P.index(end, a + 1)]
secs = {'附录 A': section('## 附录 A.', '## 附录 B.'), '附录 C': section('## 附录 C.', '## 附录 D.'),
        '附录 E': section('## 附录 E.', '## 附录 F.'), '附录 F': section('## 附录 F.', '## 附录 G.'),
        '(vi)': section('### (vi) ', '### (i) ')}
CH = {'src/runtime/controller.mbt': (1045, 1084), 'src/runtime/pkg.generated.mbti': (356, 362),
      'src/pkg.generated.mbti': (218, 218), 'src/facade.mbt': (159, 159)}
print('# (a) unexpanded sections cited by the 8 carried rows (TR-164 附录 F; HX-119 附录 E; SN-001..006 (vi)-4 (vi)-5 附录 A 附录 C)')
for k, t in secs.items():
    hits, last = [], None
    for tok in re.findall(r'`([^`]*)`', t):
        m = re.match(r'^(src/[^ :]+):(\d+)$', tok)
        if m:
            last = m.group(1)
            if m.group(1) in CH and CH[m.group(1)][0] <= int(m.group(2)) <= CH[m.group(1)][1]: hits.append(tok)
            continue
        m = re.match(r'^:(\d+)$', tok)
        if m and last in CH and CH[last][0] <= int(m.group(1)) <= CH[last][1]: hits.append(last + tok)
    print(f'{k}: chars {len(t)}, cites into a changed range: {hits or 0}, with_transaction: {t.count("with_transaction")}, HX-053/Controller.storage: {t.count("HX-053") + t.count("Controller.storage")}')
L = P.split('\n')
carry = open('docs/write-surface-closure/evidence/cycle-28/lane-b/01-carry/summary.txt', encoding='utf-8').read().split('\n沿用: ')[1].split('\n')[0].split()
names = {}
for rid in carry:
    c = [x.strip() for x in [x for x in L if x.startswith(f'| {rid} |')][0].split('|')]
    for t in re.findall(r'`([^`]+)`', '|'.join(c[7:-1])):
        if re.match(r'^(@[a-z_]+\.)?[A-Za-z_][A-Za-z0-9_]*(::[a-z_][A-Za-z0-9_]*)?$', t) and not re.match(r'^[A-Z]{2}-\d{3}$', t):
            names.setdefault(t, set()).add(rid)
print(f'# (b) carried rows {len(carry)}; distinct identifiers named without a location: {len(names)}')
for n in sorted(names):
    if n.split('.')[-1] in ('with_transaction', 'storage', 'Controller::storage'):
        print(f'  names a changed symbol: {n} in {sorted(names[n])}')
print('  `@driver.with_transaction` is the driver function (identical after normalisation; only the root re-export is gone);')
print('  `storage` in HX-052 is the parameter of ComputationContext::new, not the Controller field.')
# (c) the type whose declaration differs is `struct Controller`: every sentence of a carried row that names `Controller`
print('# (c) sentences of carried rows that name `Controller` without a location (read: none relies on a public field of Controller)')
for rid in carry:
    c = [x.strip() for x in [x for x in L if x.startswith(f'| {rid} |')][0].split('|')]
    for s in re.split(r'(?<=[。；])', '|'.join(c[7:-1])):
        if '`Controller`' in s: print(f'  {rid}: {s.strip()[:220]}')
