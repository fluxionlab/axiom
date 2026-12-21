#!/usr/bin/env python3
"""One-off trial (review c30, design rule "premises follow the claim"): run the entry-row / handle-row rule on the
29 rows left for M-03 step (4), the 24 rows whose .mbti line hands out ERStorage or a transaction, and the three
locked reference rows TR-001, TR-142, TR-164. Not a gate; reads population.md, the .mbti files of 0a81e35 (the tree
the population's positions refer to) and of the target revision (for the consumer list).
usage (repository root): python3 -I attribution_trial.py <target-rev>
"""
import re, subprocess, sys
T = sys.argv[1]
P = 'docs/write-surface-closure/population.md'
def sh(c): return subprocess.run(c, shell=True, capture_output=True, text=True).stdout
pop = sh(f'git show {T}:{P}')
rows = {}; H = {}
for l in pop.splitlines():
    m = re.match(r'^\| ([A-Z]{2}-\d+) \|', l)
    if m:
        c = [x.strip() for x in l.split('|')]
        rows[m.group(1)] = dict(src=c[2], sym=c[3], pos=c[4], reach=c[5], cls=c[6])
    m = re.match(r'^\| `([A-Z]{2}-\d+)` \|', l)
    if m:
        c = [x.strip() for x in l.split('|')]
        H[m.group(1)] = dict(lock=c[2], disp=c[3], step=c[6])
m03 = [r for r in H if H[r]['step'] == 'M-03 末']
STORAGE = r'@storage\.ERStorage|\bERStorage\b|AsyncCleanupHookContext|AsyncReturnContext'
TX = r'TransactionConn'
DRV = r'DatabaseDriver|PostgresDriver|SqliteDriver|FaultInjectingDriver'
def mbti_line(pos, rev='0a81e35'):
    m = re.match(r'`(src/[^`:]*pkg\.generated\.mbti):(\d+)`', pos)
    if not m: return None
    return sh(f'git show {rev}:{m.group(1)}').splitlines()[int(m.group(2)) - 1]
handle24 = []
for r, d in rows.items():
    if d['src'] != '(ii)': continue
    line = mbti_line(d['pos'])
    if line and re.search(STORAGE + '|' + TX, line): handle24.append(r)
# consumers on the target: non-ERStorage functions taking a storage-handle type, no capability parameter
cons = [l for l in sh(f"for f in $(git ls-tree -r --name-only {T} -- src | grep 'pkg.generated.mbti$' | grep -v internal); do git show {T}:$f | sed \"s#^#$f:#\"; done").splitlines()
        if re.search(r'^\S+:pub (async )?fn ', l) and re.search(STORAGE, l) and 'kernel.Cap' not in l
        and not re.search(r':pub (async )?fn ERStorage::', l) and not re.search(r'AsyncComputationDef::new|cleanup_async_tasks', l)]  # these two take the types only inside callback types: hand-out positions, not consumers
closing = {'删除', '改为私有', '加闸'}
FWD = {'TR-006', 'TR-127'}  # design contract 1 C 「转发行」: rows forwarding to an M-04-end row
union = sorted(set(m03) | set(handle24) | {'TR-001', 'TR-142', 'TR-164'}, key=lambda x: (x[:2], int(x[3:])))
print(f'# target {T}; M-03 末 rows in 附录 H: {len(m03)}; (ii) rows handing a storage-handle type or a transaction (0a81e35 .mbti): {len(handle24)}; union with TR-001/TR-142/TR-164: {len(union)}')
print(f'# ungated consumers of the storage-handle types on {T}: {len(cons)}')
for l in cons: print('#   ' + l[:150])
print('id\tsymbol\tkind\thanded\tdisposition\tstep-now\tpremise(rule)\tstep(rule)\tstep(who-chooses)')
for r in union:
    d, h = rows[r], H[r]
    line = mbti_line(d['pos']) if d['src'] == '(ii)' else None
    handed = []
    if line:
        if re.search(STORAGE, line): handed.append('storage')
        if re.search(TX, line): handed.append('tx')
        if re.search(DRV, line): handed.append('driver')
    if d['src'] == '(ii)': kind = 'handle'
    elif 'trait dispatch' in d['reach'] or '经调用' in d['reach']: kind = 'entry'
    else: kind = 'own-write'
    claim_dep = 'storage' in handed and h['disp'] not in closing
    prem = 'consumers' if claim_dep and cons else '-'
    step_rule = 'M-04 末' if prem != '-' else ('(closure: B(2)(3))' if h['disp'] in closing else h['step'])
    runs_sched = kind == 'entry'
    step_who = 'M-04 末' if (prem != '-' or runs_sched) else step_rule
    if r in FWD: step_rule = step_who = 'M-04 末 (forwarding row, c23)'
    print('\t'.join([r, d['sym'].strip('`'), kind, ','.join(handed) or '-', h['disp'], h['step'], prem, step_rule, step_who]))
