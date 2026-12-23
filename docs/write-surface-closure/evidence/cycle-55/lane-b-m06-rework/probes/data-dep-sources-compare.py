# Compares the lines of the probe run again with those lane D's acceptor kept (cut at 260 characters), whatever their order.
# usage (repository root): python3 -I data-dep-sources-compare.py <output of the new run, native then js>
import re, sys
from collections import Counter
OLD = 'docs/write-surface-closure/evidence/cycle-55/lane-d-acceptor/probes/own-async.txt'
norm = lambda l: l.rstrip('\n').replace('zz_own_async_test', 'zz_q2_test')[:240]
old = Counter(norm(l) for l in open(OLD, encoding='utf-8') if l.startswith('ZQ'))
for target, part in zip(('native', 'js'), open(sys.argv[1], encoding='utf-8').read().split('== js')):
    lines = [l for l in part.split('\n') if l.startswith('ZQ')]
    new = Counter(map(norm, lines))
    print(f'{target}: kept {sum(old.values())}, printed {sum(new.values())}')
    for name, d in (('only kept', old - new), ('only printed', new - old)):
        for k, n in d.items(): print(f'  {name} ({n}): {k}')
    # No statement of the probe file prints the two lines only kept; the idempotency rows of this run, uncut, give the same values
    seen = Counter()
    for l in lines:
        if '_DispatchIdempotency_' in l and 'idempotency_key=Text("k4")' in l:
            m = re.findall(r'old_record(.*?)\$changed_keys', l)
            seen[(l[3:7].strip() or 'row', m[-1].replace('\\', ''))] += 1
    for (sign, rec), n in sorted(seen.items()): print(f'  update of Extra.y, idempotency record, {sign} ({n}): $old_record{rec}')
