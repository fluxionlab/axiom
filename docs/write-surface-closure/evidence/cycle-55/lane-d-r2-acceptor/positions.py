# independent check: every position of the old basis carried by a difflib line map to f921c81e vs the positions in the new basis
import subprocess,re,difflib,functools
P='docs/write-surface-closure/population.md'
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True).stdout.split('\n')
@functools.lru_cache(None)
def mp(rev,p):
    a,b=f(rev,p),f('f921c81e',p); m={}
    for i,j,n in difflib.SequenceMatcher(None,a,b,autojunk=False).get_matching_blocks():
        for k in range(n): m[i+k+1]=j+k+1
    return m
def rows(rev):
    return {l.split(' | ')[0][2:]:l for l in f(rev,P) if re.match(r'\| (?:SC|AD)-0\d\d \| \(',l)}
def pos(b):
    path=None;out=[]
    for q in re.finditer(r'`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`',b):
        path=q[1] or path;n=q[2] or q[3]
        if n: out.append((path,int(n)))
    return out
A,B=rows('f921c81e'),rows('f65b82a1')
tot=0
for r in A:
    if A[r]==B[r]: continue
    a=' | '.join(A[r].split(' | ')[6:]);b=' | '.join(B[r].split(' | ')[6:])
    rev=re.search(r'位置取自 ([0-9a-f]{7})',a)[1]
    want=[(p,mp(rev,p).get(n),n) for p,n in pos(a)]
    have=pos(b); tot+=len(have)
    hs=have[:]
    w=[(p,n) for p,n,_ in want]
    d=[x for x in difflib.SequenceMatcher(None,w,have,autojunk=False).get_opcodes() if x[0]!='equal']
    for t,i,i2,j,j2 in d: print(r,t,want[i:i2],'->',have[j:j2])
print('positions',tot)
