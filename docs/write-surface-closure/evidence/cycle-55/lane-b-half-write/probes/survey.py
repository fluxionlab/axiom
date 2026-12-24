"""Sums the lines of the probes up: per method and database, how many statements it runs, and at which of them a stop leaves what."""
import sys
from collections import OrderedDict
cells, counts, rest = OrderedDict(), OrderedDict(), []
short = {'refused': 'refused', 'failed after it ran': 'failed', 'cancelled after it ran': 'cancelled'}
for line in sys.stdin:
    p = line.rstrip('\n').split('|')
    if len(p) != 9:
        rest.append(line.rstrip()); continue
    c, target, on, method, at, how, end, left, more = p
    k = (method, on, target)
    counts.setdefault(k, {}).setdefault(c, 0)
    counts[k][c] = max(counts[k][c], int(at))
    what = [left] if left != 'nothing left' else []
    if more: what.append(more if more == 'events kept' else 'derived values astray')
    if end in ('not committed', 'cannot commit'): what.append(end)
    cells.setdefault((k, c), OrderedDict()).setdefault(', '.join(what) or 'nothing left', []).append('%s %s' % (at, short[how]))
print('Each line: method | database | target | commit | statements of the write (savepoints not counted) | what is left when it is stopped at a statement and that is handled')
seen = OrderedDict()
for (k, c), v in cells.items():
    body = '; '.join('%s: %s' % (w, ', '.join(a)) for w, a in v.items())
    seen.setdefault((k[0], k[1], c, counts[k][c], body), []).append(k[2])
for (m, on, c, n, body), ts in sorted(seen.items(), key=lambda x: (x[0][0], x[0][1], x[0][2] == 'after')):
    print('%s | %s | %s | %s | %d | %s' % (m, on, '+'.join(ts), c, n, body))
print('\n'.join(rest))
