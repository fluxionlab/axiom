# One-off backtest of D-19 P1 (run-time review c20). Not a gate.
# usage: python3 -I p1_backtest.py <derive-dir> <check-name>...
# Entries: every `impl @runtime.ComputationHandle for ...` declaration and the scheduler's
# `apply_computation_output` (it applies handle outputs, which do not travel along call edges).
# Descent follows the call edges of all-edges2.tsv downward and STOPS at any declaration whose body
# calls one of the given checks (that declaration is "guarded" and counted as such).
# Report: every reached declaration that encloses a write sink (sink-encl.tsv) and is not guarded.
import sys, re, collections
D = sys.argv[1]; checks = sys.argv[2:]
down = collections.defaultdict(set); names = {}
for line in open(D + '/all-edges2.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    if len(f) < 6: continue
    down[f[2]].add(f[0]); names[f[0]] = f[1]; names[f[2]] = f[3]
sinks = {}
for line in open(D + '/sink-encl.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t'); k = f[0] + ':' + f[1]; sinks[k] = f[2]; names.setdefault(k, f[2])
def body(key):
    p, ln = key.rsplit(':', 1); ln = int(ln)
    L = open(p, encoding='utf-8').read().split('\n')
    out = [L[ln - 1]]
    for l in L[ln:]:
        if l.startswith('///|'): break
        out.append(l)
    return '\n'.join(out)
def guarded(key):
    b = body(key); return [c for c in checks if c in b]
entries = [k for k, n in names.items() if 'impl @runtime.ComputationHandle for' in n or n == 'apply_computation_output']
seen, st, rep, grd = set(), list(entries), [], []
while st:
    x = st.pop()
    if x in seen: continue
    seen.add(x)
    g = guarded(x)
    if g:
        grd.append((x, g)); continue
    if x in sinks: rep.append(x)
    st.extend(down.get(x, ()))
print('checks:', ' '.join(checks) if checks else '(none)')
print('entries', len(entries), 'reached', len(seen), 'guarded-stops', len(grd), 'unguarded write declarations', len(rep))
for k, g in sorted(grd): print('GUARDED\t' + k + '\t' + names.get(k, '?') + '\t' + ','.join(g))
for k in sorted(rep): print('REPORT\t' + k + '\t' + names.get(k, '?'))
