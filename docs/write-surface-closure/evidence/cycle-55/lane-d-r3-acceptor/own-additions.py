# Independent reading of the locked rows of population-additions.md: every cited position -> the block (///| ... ) it is in on the
# commit of the row; that block compared with the block of the same head line on the start (source files; for .mbti the line itself).
import subprocess,re,functools,sys
T='36265844'
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True).stdout.split('\n')
def norm(b): return '\n'.join(x for x in b if not x.strip().startswith('//'))
@functools.lru_cache(None)
def blocks(rev,p):
    L=f(rev,p); out=[]; cur=[]; st=1
    for i,l in enumerate(L,1):
        if l.startswith('///|') and cur: out.append((st,i-1,cur)); cur=[]; st=i
        cur.append(l)
    out.append((st,len(L),cur)); return out
def head(b):
    s=[x for x in b if x and not x.startswith('//') and not x.startswith('#')]
    k=s[0] if s else ''
    return re.sub(r'\(.*','',k) if ' with fn' not in k else re.sub(r'\(.*','',k)
def cmpblk(rev,p,n):
    b=next((c for a,z,c in blocks(rev,p) if a<=n<=z),None)
    if b is None: return 'none',''
    h=head(b); c=[x for a,z,x in blocks(T,p) if head(x)==h]
    if not c: return 'gone',h
    return ('same' if norm(b) in [norm(x) for x in c] else 'DIFF'),h
rows=[l for l in f(T,'docs/write-surface-closure/population-additions.md') if re.match(r'\| HX-\d+ \|',l)]
for l in rows:
    c=l.strip('| ').split(' | '); rid=c[0]
    if c[5]=='未归类': continue
    m=set(re.findall(r'位置取自 (?:M-05 第 \(5\) 步提交 )?([0-9a-f]{7})',c[3]+c[-1]))
    if len(m)!=1: print(rid,'marks',m); continue
    rev=m.pop(); path=None; res={}; cnt=0
    for cell in (c[3],c[-1]):
        path=None
        for q in re.finditer(r'`(src/[^`: ]+)(?::(\d+))?`|`:(\d+)`',cell):
            path=q[1] or path; n=q[2] or q[3]
            if not n or not path: continue
            if path.endswith('.mbti'):
                x=f(rev,path)[int(n)-1]; r=('same' if x in f(T,path) else 'DIFF',x[:60])
            else: r=cmpblk(rev,path,int(n))
            cnt+=1
            if r[0]!='same': res[(path,n)]=r
    ids=set(re.findall(r'\b(?:TR|HX|OV|SC|AD|SW)-\d{3}\b',c[-1]))-{rid}
    print(rid,rev,c[5][:8],'|',f'{cnt} read',res or ('all same' if cnt else 'nothing read'),'|',' '.join(sorted(ids)))
