# known change 6ccb8df..HEAD: for each step-(8) row, is the own declaration text changed / a cited one / only something below it?
import subprocess,re,collections,sys
exec(open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/classify.py').read().replace("if __name__=='__main__':","if False:"))
R='/Users/camus/Work/fluxionlab/axiom/.claude/worktrees/charming-noyce-71b73c'
OLD=sys.argv[1]
def bodies(read,fs):
    b=collections.defaultdict(set)
    for f in fs:
        for blk in ('\n'+read(f)).split('\n///|')[1:]:
            code='\n'.join(l for l in blk.split('\n') if not l.strip().startswith('//')).strip()
            b[f.rsplit('/',1)[0]].add(re.sub(r'\s+',' ',code))
    return b
fo=[f for f in subprocess.run(['git','-C',R,'ls-tree','-r','--name-only',OLD,'src'],capture_output=True,text=True).stdout.split() if f.endswith('.mbt') and not re.search(r'_(wb)?test\.mbt$',f)]
ob=bodies(lambda f:subprocess.run(['git','-C',R,'show',f'{OLD}:{f}'],capture_output=True,text=True).stdout,fo)
def body(k):
    p,n=k.split(':'); L=open(p,encoding='utf-8').read().split('\n'); i=int(n)-1; j=i
    while j<len(L) and not L[j].startswith('///|'): j+=1
    return re.sub(r'\s+',' ','\n'.join(l for l in L[i:j] if not l.strip().startswith('//')).strip())
chg={k for k in name if body(k) not in ob[k.split(':')[0].rsplit('/',1)[0]]}
print('declarations changed or new',len(chg),'of',len(name))
sel=set(sys.argv[2:])
c=collections.Counter(); ex=[]
for e in out:
    if sel and e['id'] not in sel: continue
    o=set(e['own']); 
    s='own' if o&chg else 'cited' if e['cited']&chg else 'below-only' if (reach(o)-o)&chg else 'same'
    c[s]+=1
    if s!='same' and sel: print(e['id'],s,sorted(name[k] for k in o&chg)[:2])
    if s=='below-only': ex.append((e['id'],sorted(name.get(k,k) for k in (reach(o)-o)&chg)[:3]))
print(dict(c)); print(ex[:60])
