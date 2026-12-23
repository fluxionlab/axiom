#!/usr/bin/env python3
# The functions of src/computations reached from the methods of CustomHandle and RealDictionaryHandle by name, without the callbacks of the
# application, and in each a call of a method of ComputationContext that writes. usage (repository root): ctx_reads.py COMMIT
# Control: the same from custom.mbt and count.mbt together must report writes (count.mbt keeps its state through helpers).
import re, subprocess, sys
R = sys.argv[1]
git = lambda *a: subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
files = [f for f in git('ls-tree', '-r', '--name-only', R, 'src/computations').split() if f.endswith('.mbt') and not re.search(r'_(wb)?test\.mbt$', f)]
face = git('show', f'{R}:src/runtime/pkg.generated.mbti')
READS = {'aggregate', 'count', 'dialect', 'declared_sequence', 'own_timer', 'get_internal_state', 'table_map', 'schema', 'tx_id', 'now_ms', 'get_global_value'}
names = set(re.findall(r'^pub (?:async )?fn(?:\[\w+\])? ComputationContext::(\w+)', face, re.M))
WRITES = sorted(n for n in names if n not in READS and not n.startswith('find_') and n not in ('new', 'require_own_timer', 'take_recorded_events', 'lend', 'hydrate_lookups'))
decl = {}
own = {}
for f in files:
    for b in re.split(r'^///\|.*$', git('show', f'{R}:{f}'), flags=re.M):
        m = re.search(r'^(?:pub )?(?:async )?fn(?:\[[^\]]*\])? ([\w:]+)', b, re.M)
        if m: decl[m[1]] = (f, b)
        elif re.search(r'^pub impl .* with ', b, re.M): own.setdefault(f, []).append(b)
def run(starts):
    todo = [b for f in starts for b in own[f]] + [b for n, (f, b) in decl.items() if f in starts]
    seen, hits = set(), []
    while todo:
        b = todo.pop()
        code = '\n'.join(re.sub(r'(^|\s)//.*', '', l) for l in b.split('\n'))
        for w in WRITES:
            if re.search(r'\.\s*' + w + r'\(', code): hits.append(w)
        for n in set(re.findall(r'(?<![\w.:])([a-z_]\w*)\(', code)) | {f'{t}::{m}' for t in ('CustomHandle', 'RealDictionaryHandle') for m in re.findall(r'self\.(\w+)\(', code)}:
            if n in decl and n not in seen: seen.add(n); todo.append(decl[n][1])
    return seen, hits
print('writing methods searched:', ' '.join(WRITES))
for tag, st in (('custom.mbt, real_dictionary.mbt', ['src/computations/custom.mbt', 'src/computations/real_dictionary.mbt']), ('control, count.mbt', ['src/computations/count.mbt'])):
    s, h = run(st)
    print(f'{tag}: functions reached {len(s)}, writes: {" ".join(sorted(set(h))) or "none"}')
    if not tag.startswith('control'): print('  reached:', ' '.join(sorted(s)))
