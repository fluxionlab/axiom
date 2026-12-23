# Independent reading of the rows carry_segments.py lets stand: every location a basis cites, resolved to the block (between ///| marks) on the
# commit of its part of the basis, against the block with the same first declaration line on 39cf46a; capability wiring and whitespace removed.
import re,subprocess,sys,os
R=sys.argv[1]; M4='39cf46a'
sh=lambda *a: subprocess.run(['git','-C',R,*a],capture_output=True,text=True)
cache={}
def lines(rev,p):
    if (rev,p) not in cache:
        r=sh('show',f'{rev}:{p}'); cache[(rev,p)]=r.stdout.split('\n') if r.returncode==0 else None
    return cache[(rev,p)]
def norm(s):
    s=re.sub(r'//.*','',s); s=re.sub(r'@kernel\.Cap::mint\(\),?|_?cap : @kernel\.Cap,?|@kernel\.Cap,?','',s)
    s=re.sub(r'\.storage\(\s*\)','.storage',s); s=re.sub(r'\.driver\(\s*\)','.driver',s)
    return re.sub(r',(?=[)\]}])','',re.sub(r'\s+','',s))
def block(L,n):
    if L is None or n>len(L): return None
    a=n-1
    while a>0 and not L[a].startswith('///|'): a-=1
    b=a+1
    while b<len(L) and not L[b].startswith('///|'): b+=1
    return '\n'.join(L[a:b])
def head(b):
    m=re.search(r'^(pub|priv|fn|async|impl|struct|enum|let|const|type|trait|suberror).*$',b,re.M); return re.sub(r'\(.*','',m.group(0)) if m else None
rows={}
for l in sh('show','d67ace4:docs/write-surface-closure/population.md').stdout.split('\n'):
    m=re.match(r'^\| ((?:TR|HX|SN)-\d{3}) \|',l)
    if m: rows[m.group(1)]=[c.strip() for c in re.split(r'(?<!\\)\|',l)[1:-1]]
keep=[l.split('\t')[0] for l in open(R+'/docs/write-surface-closure/evidence/cycle-54/lane-a/population/carry-segments.txt') if '\t沿用\t' in l]
for i in keep:
    b=rows[i][6]; cuts=[(m.start(),m.group(1)) for m in re.finditer(r'位置取自 ([0-9a-f]{7})',b)]
    n=same=0; bad=[]
    last=rows[i][3].strip('`').rsplit(':',1)[0]
    for q in re.finditer(r'`((?:src)/[\w./]+)(?::(\d+))?`|`:(\d+)`|`([\w.]+\.mbti?):(\d+)`',b):
        rev='0a81e35'
        for at,r in cuts:
            if q.start()>=at: rev=r
        if q.group(4): continue
        last=q.group(1) or last; k=q.group(2) or q.group(3)
        if not k: continue
        n+=1; old=block(lines(rev,last),int(k))
        if last.endswith('.mbti'):
            t=lines(rev,last); t=t[int(k)-1] if t and int(k)<=len(t) else ''
            ok=any(norm(t)==norm(x) for x in lines(M4,last) or [])
            if ok: same+=1
            else: bad.append((last,k,t[:90]))
            continue
        if old is None: bad.append((last,k,'unresolved')); continue
        h=head(old); new=[block(lines(M4,last),j+1) for j,x in enumerate(lines(M4,last) or []) if h and x.startswith(h) and (len(x)==len(h) or x[len(h)] in '( {[:')]
        if any(norm(old)==norm(x) for x in new): same+=1
        else: bad.append((last,k,h))
    print(i,'locations',n,'same',same,'different',list(dict.fromkeys(bad)))
