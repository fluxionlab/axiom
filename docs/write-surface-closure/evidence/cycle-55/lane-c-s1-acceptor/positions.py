# independent check: every position of the old basis carried by a difflib line map of the whole file to 62b9c9bf, against the positions of the new basis
import subprocess,re,difflib,functools
P='docs/write-surface-closure/population.md'; T='62b9c9bf'; N='6932d256'
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True,check=True).stdout.split('\n')
@functools.lru_cache(None)
def mp(rev,p):
    a,b=f(rev,p),f(T,p); m={}
    for i,j,n in difflib.SequenceMatcher(None,a,b,autojunk=False).get_matching_blocks():
        for k in range(n): m[i+k+1]=j+k+1
    return m
def rows(rev): return {l.split(' | ')[0][2:]:l for l in f(rev,P) if re.match(r'\| TR-\d+ \| \(',l)}
def pos(b):
    path=None;out=[]
    for q in re.finditer(r'`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`',b):
        path=q[1] or path;n=q[2] or q[3]
        if n: out.append((path,int(n)))
    return out
A,B=rows(T),rows(N); tot=0; ch=[]
for r in A:
    if A[r]==B[r]: continue
    ch.append(r)
    assert A[r].split(' | ')[:6]==B[r].split(' | ')[:6]
    a=' | '.join(A[r].split(' | ')[6:]).split('裁定：第 55 圈，位置取自 4219524。')[0];b=' | '.join(B[r].split(' | ')[6:])
    rev=re.search(r'位置取自 ([0-9a-f]{7})',a)[1]
    want=[(p,mp(rev,p).get(n),n) for p,n in pos(a)]; have=pos(b); tot+=len(have); w=[(p,n) for p,n,_ in want]
    for t,i,i2,j,j2 in difflib.SequenceMatcher(None,w,have,autojunk=False).get_opcodes():
        if t!='equal': print(r,t,want[i:i2],'->',have[j:j2])
other=[(a,b) for a,b in zip(f(T,P),f(N,P)) if a!=b]
print('rows',len(ch),' '.join(ch)); print('lines of population.md that differ',len(other),'of equal length',len(f(T,P))==len(f(N,P))); print('positions',tot)
