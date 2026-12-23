# independent of check.sh: every position of a row at 858f6568, carried from the commit of its last adjudication to 3292a25a by a difflib line
# map, against the positions of the row at 2f0ebbaf; what is not carried one to one is printed (removed / added), with the line it names.
import subprocess,re,difflib,functools
P='docs/write-surface-closure/population.md'; M='3292a25a'
R=[f'TR-{i:03d}' for i in [1,*range(112,122),*range(128,133),142,143,144,164]]
BASE={'TR-001':'7a7b9b8','TR-113':'7a7b9b8','TR-142':'7a7b9b8','TR-115':'0a81e35','TR-164':'0a81e35'}
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True).stdout.split('\n')
@functools.lru_cache(None)
def mp(rev,p):
    a,b=f(rev,p),f(M,p); m={}
    for i,j,n in difflib.SequenceMatcher(None,a,b,autojunk=False).get_matching_blocks():
        for k in range(n): m[i+k+1]=j+k+1
    return m
def rows(rev): return {l.split('|')[1].strip():l.split('|',6)[6] for l in f(rev,P) if l.startswith('| TR-')}
def pos(b):
    path=None;out=[]
    for q in re.finditer(r'`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`',b):
        path=q[1] or path;n=q[2] or q[3]
        if n: out.append((path,int(n)))
    return out
A,B=rows('858f6568'),rows('2f0ebbaf'); tot=eq=0
def line(p,n): return f(M,p)[n-1].strip()[:90] if n else None
for r in R:
    w=[(p,mp(BASE.get(r,'de04ad1'),p).get(n),n) for p,n in pos(A[r])]; have=pos(B[r]); tot+=len(have)
    for t,i,i2,j,j2 in difflib.SequenceMatcher(None,[(p,n) for p,n,_ in w],have,autojunk=False).get_opcodes():
        if t=='equal': eq+=i2-i; continue
        print(r,t)
        for p,n,o in w[i:i2]: print('   -',p,o,'->',n)
        for p,n in have[j:j2]: print('   +',p,n,'|',line(p,n))
print('positions',tot,'carried one to one',eq)
