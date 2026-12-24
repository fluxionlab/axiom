import sys, collections
D = sys.argv[1]
edges = collections.defaultdict(set)   # caller -> callee (declaration keys)
names = {}
for line in open(D + '/all-edges2.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    if len(f) < 6: continue
    callee, cn, caller, crn = f[0], f[1], f[2], f[3]
    edges[caller].add(callee); names[callee] = cn; names[caller] = crn
sinks = set()
for line in open(D + '/sink-encl.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    k = f[0] + ':' + f[1]; sinks.add(k); names[k] = f[2]
# entries: ComputationHandle impl methods outside runtime + scheduler propagate entry
entries = [k for k, n in names.items() if 'impl @runtime.ComputationHandle for' in n]
reach = set(); st = list(entries)
while st:
    x = st.pop()
    if x in reach: continue
    reach.add(x); st.extend(edges.get(x, ()))
hit = sorted(k for k in reach if k in sinks)
print('entries', len(entries), 'reachable decls', len(reach), 'sink-enclosing decls reached', len(hit))
for k in hit:
    print(k, '\t', names[k])
