#!/usr/bin/env python3
# The 98 rows of batch A3: which say that the code of the computation decides a host id that the kernel may give.
# The kernel gives the host of `compute_full` from the rows it reads: at setup (src/runtime/scheduler.mbt:1744, :1790), for a new row (:1969, :2026) and in a
# migration (src/migration/keyset_batch.mbt:1698, src/migration/recompute_executor.mbt:4154). `compute_incremental` and `apply_event` get only what `resolve_target_ids` gave.
# usage (repository root, documents of 00293eaf): python3 -B host_rows.py
import re
D = 'docs/write-surface-closure/'
A = '宿主与载荷由计算的代码定'; B = '状态的种类、键的其余部分与值由计算的代码定'; C = '给不给宿主由规则按目标核对，哪一行由计算的代码定'
NO_HOST = {'KeyedProjectionHandle', 'TransformHandle'}     # their slots (ProjectionKey, ProjectionSource, TransformSource, TransformIndex) have no host_id
out = {'A': [], 'B': [], 'C': []}; seen = {'A': 0, 'B': 0, 'C': 0}
for p in ('population.md', 'population-additions.md'):
    for l in open(D + p, encoding='utf-8'):
        m = re.match(r'^\| (\w\w-\d+) \|', l)
        if not m or '步 A3；' not in l: continue
        s = re.search(r'`([^`]+)`', l.split('|')[3])[1]; ty = re.search(r'(\w+Handle)(?: ::|::)', s); full = '::new' in s or 'from_table_map' in s or s.endswith(':: compute_full')
        for k, x in (('A', A), ('B', B), ('C', C)):
            if x in l:
                assert l.count(x) == 1; seen[k] += 1
                if k == 'A' or full and ty[1] not in NO_HOST: out[k].append(m[1])
for k, x in (('A', A), ('B', B), ('C', C)):
    print(f'# {k} 「{x}」: in {seen[k]} rows, does not hold in {len(out[k])}'); print(' '.join(out[k]))
u = set().union(*out.values()); print('# rows', len(u))
