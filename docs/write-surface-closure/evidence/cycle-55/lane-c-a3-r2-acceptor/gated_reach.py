# gated methods of ComputationContext: which public functions end the climb of their mint sites
import re,collections,runpy,sys
sys.argv=['x']; 
exec(open('../callee.py').read().split('miss=[')[0])
src=open('../callee.py').read(); exec(src[src.index('def callee'):src.index('for n in miss')])
gated=set(re.findall(r'ComputationContext::(\w+)\(Self, @kernel\.Cap',open('src/runtime/pkg.generated.mbti').read()))
out=collections.defaultdict(lambda:collections.defaultdict(set)); allc=collections.Counter()
for l in open('../trace0/trace.tsv'):
    if l[0]=='#':continue
    s,k,d,n=l.rstrip('\n').split('\t'); c=callee(s).split('.')[-1].split('::')[-1]
    if c in gated: out[c][k+' '+n].add(s.split('/')[-1])
for c in sorted(gated):
    print('##',c, len(out[c]))
    if c in('table_map','lend'): continue
    for e in sorted(out[c]): print('   ',e,sorted(out[c][e]))
