#!/usr/bin/env python3
# One-off upward closure over the compiler probe (sinkprobe.sh). Not a gate, not maintained.
# usage: python3 closure.py <commit> <seeds.tsv> <mode> [scope-prefix] > edges.tsv
#   seeds.tsv : <path>\t<declline>\t<name>   (declarations that contain a sink call)
#   mode      : 'private'  -> climb only through non-public declarations (stop at the first public one)
#               'all'      -> climb through every declaration whose path starts with scope-prefix
# Output: one line per non-test reference edge:  <callee path:line>\t<callee name>\t<caller decl path:line>\t<caller name>\t<caller vis>\t<caller kind>\t<use site path:line:col>
import sys, os, subprocess, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import wsc_pop

commit, seeds_path, mode = sys.argv[1], sys.argv[2], sys.argv[3]
scope = sys.argv[4] if len(sys.argv) > 4 else 'src/'
root = '.'
seen = {}
frontier = []
for line in open(seeds_path, encoding='utf-8'):
    line = line.rstrip('\n')
    if not line or line.startswith('#'):
        continue
    p, l, n = line.split('\t')[:3]
    key = (p, int(l))
    if key not in seen:
        seen[key] = n
        frontier.append(key)

decl_cache = {}
def enclosing(path, ln):
    if path not in decl_cache:
        decl_cache[path] = wsc_pop.decls(os.path.join(root, path))
    best = None
    for d in decl_cache[path]:
        if d[0] <= ln:
            best = d
        else:
            break
    return best

def probeable(key):
    d = enclosing(*key)
    return d is not None and d[3] in ('fn', 'let', 'const')

def climbs(key):
    d = enclosing(*key)
    if d is None:
        return False
    return (mode == 'all' and key[0].startswith(scope)) or (mode == 'private' and d[2] != 'pub')
frontier = [k for k in frontier if climbs(k)]
rounds = 0
while frontier:
    rounds += 1
    todo = [k for k in frontier if probeable(k)]
    frontier = []
    if not todo:
        break
    with tempfile.NamedTemporaryFile('w', suffix='.tsv', delete=False) as tf:
        for (p, l) in todo:
            tf.write(f"{p}\t{l}\t{p}:{l}\n")
        tpath = tf.name
    out = subprocess.run(['bash', os.path.join(HERE, 'sinkprobe.sh'), commit, tpath], capture_output=True, text=True).stdout
    os.unlink(tpath)
    for line in out.split('\n'):
        if not line:
            continue
        t, label, site = line.split('\t')[:3]
        if label == 'ERROR':
            print('#ERROR\t' + line, file=sys.stderr)
            continue
        if t != 'native':
            continue
        sp, sl, _ = site.split(':')
        if sp.endswith('_test.mbt') or sp.endswith('_wbtest.mbt') or sp.endswith('.mbt.md'):
            continue
        d = enclosing(sp, int(sl))
        ck = (sp, d[0])
        cp, cl = label.split(':')
        print(f"{cp}:{cl}\t{seen.get((cp, int(cl)), '?')}\t{sp}:{d[0]}\t{d[1]}\t{d[2]}\t{d[3]}\t{site}")
        if ck == (cp, int(cl)):
            continue
        if ck not in seen:
            seen[ck] = d[1]
            climb = (mode == 'all' and sp.startswith(scope)) or (mode == 'private' and d[2] != 'pub')
            if climb:
                frontier.append(ck)
    # js cross-check
    nat = sorted(l.split('\t', 1)[1] for l in out.split('\n') if l.startswith('native\t'))
    js = sorted(l.split('\t', 1)[1] for l in out.split('\n') if l.startswith('js\t'))
    if nat != js:
        print(f'#native-js-mismatch round {rounds}', file=sys.stderr)
print(f'#rounds {rounds}', file=sys.stderr)
