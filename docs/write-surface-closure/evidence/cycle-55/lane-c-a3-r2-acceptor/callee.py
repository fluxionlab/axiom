# for each function without a row: every mint site it ends at, with the function the capability is handed to
import re,sys,collections
miss=[l.split('\t')[1] for l in open('../trace0/summary.txt') if l.startswith('  not-a-row')]
tr=collections.defaultdict(list)
for l in open('../trace0/trace.tsv'):
    if l[0]=='#':continue
    s,k,d,n=l.rstrip('\n').split('\t')
    if k=='public': tr[(n)].append((s,d))
def callee(site):
    p,n=site.rsplit(':',1); n=int(n)
    src=open(p).read().split('\n')
    text='\n'.join(src[max(0,n-12):n]); base=text.rfind('@kernel.Cap::mint()')
    d=0;i=base-1
    while i>=0:
        c=text[i]
        if c in ')]}': d+=1
        elif c in '([{':
            if d==0: break
            d-=1
        i-=1
    m=re.search(r'([@A-Za-z_][\w.:]*)$',text[:i])
    return m.group(1) if m else '?'
for n in miss:
    c=collections.Counter(callee(s) for s,d in tr[n])
    print(n,'|',dict(c),'|',' '.join(s.split('/')[-1] for s,_ in tr[n]))
