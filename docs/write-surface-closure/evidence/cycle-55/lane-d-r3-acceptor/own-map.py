# Independent: every position in the last segment of each of the 20 rows, carried from its commit to the start by a difflib line map.
import subprocess,re,difflib,functools,sys
S='36265844'; P='docs/write-surface-closure/population.md'
ROWS='TR-094,TR-097,TR-100,TR-101,TR-111,HX-058,HX-062,HX-073,HX-079,HX-085,HX-088,HX-122,OV-001,OV-002,OV-004,OV-006,OV-007,OV-008,OV-009,OV-013'.split(',')
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True).stdout.split('\n')
@functools.lru_cache(None)
def mp(rev,p):
    a,b=f(rev,p),f(S,p); m={}
    for i,j,n in difflib.SequenceMatcher(None,a,b,autojunk=False).get_matching_blocks():
        for k in range(n): m[i+k+1]=j+k+1
    return m
rows={l.split(' | ')[0][2:]:l for l in f(S,P) if l.startswith('| ')}
def last(r):
    b=' | '.join(rows[r].split(' | ')[6:]); m=list(re.finditer(r'位置取自 ([0-9a-f]{7})',b))[-1]
    return m[1],b[m.end():]
def pos(b):
    path=None;out=[]
    for q in re.finditer(r'`((?:src|docs)/[^`:]+)(?::(\d+))?`|`:(\d+)`',b):
        path=q[1] or path;n=q[2] or q[3]
        if n: out.append((path,int(n)))
    return out
if __name__=='__main__':
  for r in ROWS:
    rev,b=last(r); print('=====',r,rev)
    for p,n in pos(b):
        A=f(rev,p); t=A[n-1].strip()[:90] if n<=len(A) else '??'
        k=mp(rev,p).get(n)
        print(('  ' if k==n else '~ ' if k else '!!'),p.replace('src/',''),n,'->',k,'|',t)
