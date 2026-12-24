#!/usr/bin/env python3
# Takes the words of ledger N-278 (3) out of HX-241 to HX-245 in population-additions.md. Each row has them once; a second run stops. usage: repository root
import re
F, WORDS = 'docs/write-surface-closure/population-additions.md', '被包的是内建 handle 时由它自己调；'
ROWS, out, done = [f'HX-{n}' for n in range(241, 246)], [], []
for l in open(F, encoding='utf-8').read().split('\n'):
    rid = (re.match(r'\| (HX-\d+) \|', l) or [None, None])[1]
    assert l.count(WORDS) == (rid in ROWS), (rid, l.count(WORDS))
    if rid in ROWS:
        done.append(rid)
    out.append(l.replace(WORDS, ''))
assert done == ROWS, done
open(F, 'w', encoding='utf-8').write('\n'.join(out))
print(len(done), 'rows:', ' '.join(done))
