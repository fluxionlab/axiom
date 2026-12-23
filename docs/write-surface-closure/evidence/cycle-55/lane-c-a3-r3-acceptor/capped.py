#!/usr/bin/env python3
# Which methods of the built-in handles call the two capped write methods of the context themselves (TR-147 set_internal_state, TR-158 ensure_group_host_by_key):
# read from the bases of the rows TR of batch A3, before the part on what a callback can do. The other methods of built-in handles have rows HX-232 to HX-240 and
# HX-248 to HX-255, which do not write. usage (repository root): python3 -B capped.py
import collections, re, subprocess
t = subprocess.run(['git', 'show', '427fe9b5:docs/write-surface-closure/population.md'], capture_output=True, text=True, check=True).stdout
c = collections.OrderedDict((m, [0, 0, 0]) for m in 'resolve_target_ids compute_full compute_incremental compute_batch_incremental apply_event'.split())
for l in t.split('\n'):
    m = re.match(r'^\| TR-\d+ \|[^|]*\| `impl \S+ for \w+ :: (\w+)` \|', l)
    if m and '步 A3；' in l:
        own = l[l.rfind('裁定：第'):].split('途中把上下文借给应用的回调')[0]
        c[m[1]][0] += 1; c[m[1]][1] += '`set_internal_state`' in own; c[m[1]][2] += '`ensure_group_host_by_key`' in own
print('method\trows\tcalls TR-147\tcalls TR-158')
for k, v in c.items(): print(k, *v, sep='\t')
