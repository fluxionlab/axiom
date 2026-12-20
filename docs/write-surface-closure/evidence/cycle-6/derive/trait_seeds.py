#!/usr/bin/env python3
# One-off: derive the trait-dispatch seeds of population.md (i)-6. Not a gate, not maintained.
# Run from the repository root:
#   python3 -B <this> raw  > $D/trait-seeds-raw.tsv     (path, declline, decl, site)
#   python3 -B <this> seeds > $D/trait-seeds.tsv        (path, declline, decl; distinct)
#   python3 -B <this> check $D/all-edges2.tsv           (method names of impl-method nodes not in METHODS)
# Rule: every non-test call site of a method in METHODS; drop the line if it is the definition of a
# same-named function ("fn " before the name), or if its enclosing declaration is itself an impl method
# (that method is already a node of the closure; the call inside it is either static and already traced
# by the compiler, or dispatches to another node).
import os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wsc_pop

METHODS = ['before_commit', 'on_setup', 'on_schedule_timer', 'on_sync_output_produced', 'on_async_scheduled',
           'on_mutations_propagated', 'on_erase_subject', 'on_erase_subject_with_context', 'after_setup',
           'after_propagation_before_finalize', 'compute_full', 'compute_incremental', 'compute_batch_incremental',
           'apply_event', 'resolve_target_ids']
# execute / query on DatabaseDriver and TransactionConn impls: their callers are the S3/S4 sites and the
# storage-package sites, which are already seeds or part of (vi).
COVERED_BY_SINK_SITES = ['execute', 'query']

PAT = r'(\.|::)(' + '|'.join(METHODS) + r')\('

def grep():
    out = subprocess.run(['git', 'grep', '-n', '-E', PAT, 'HEAD', '--', 'src/*.mbt', ':!*_test.mbt', ':!*_wbtest.mbt'],
                         capture_output=True, text=True).stdout
    for l in out.split('\n'):
        if not l:
            continue
        _, path, ln, text = l.split(':', 3)
        yield path, int(ln), text

cache = {}
def encl(path, ln):
    if path not in cache:
        cache[path] = wsc_pop.decls(path)
    best = None
    for d in cache[path]:
        if d[0] <= ln:
            best = d
        else:
            break
    return best

def raw():
    rows = []
    for path, ln, text in grep():
        if re.search(r'\bfn\s+(\w+::)?(' + '|'.join(METHODS) + r')\(', text):
            continue
        d = encl(path, ln)
        if d[3] in ('impl-method', 'impl'):
            continue
        rows.append((path, d[0], d[1], f'{path}:{ln}'))
    return rows

mode = sys.argv[1]
if mode == 'count':
    print(sum(1 for _ in grep()))
elif mode == 'raw':
    for r in raw():
        print('\t'.join(map(str, r)))
elif mode == 'seeds':
    seen = []
    for r in raw():
        k = (r[0], r[1], r[2])
        if k not in seen:
            seen.append(k)
    for k in seen:
        print('\t'.join(map(str, k)))
elif mode == 'check':
    names = set()
    for l in open(sys.argv[2], encoding='utf-8'):
        f = l.rstrip('\n').split('\t')
        if len(f) > 5 and f[5] == 'impl-method':
            names.add(f[3].split(' :: ')[-1])
    print('\n'.join(sorted(names - set(METHODS) - set(COVERED_BY_SINK_SITES))) or '(none)')
