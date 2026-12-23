# Independent: every position in the last segment of a TR row, and in the whole of an HX row, of the start bbe5ad05, carried
# from the commit the row takes its positions from to 87702f60 by a difflib line map. Run in a clone of the repository.
import subprocess,re,difflib,functools
B,T='bbe5ad05','87702f60'; D='docs/write-surface-closure/'
TR='TR-145,TR-146,TR-148,TR-149,TR-150,TR-151,TR-152,TR-153,TR-154,TR-155,TR-156,TR-157'.split(',')
HX=['HX-127']+[f'HX-{i}' for i in range(132,140)]
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True).stdout.split('\n')
@functools.lru_cache(None)
def mp(rev,p):
    a,b=f(rev,p),f(T,p); m={}
    for i,j,n in difflib.SequenceMatcher(None,a,b,autojunk=False).get_matching_blocks():
        for k in range(n): m[i+k+1]=j+k+1
    return m
def rows(rev,name): return {l.split(' | ')[0][2:]:l for l in f(rev,D+name) if re.match(r'\| (TR|HX)-',l)}
def part(rev,r):
    if r[:2]=='TR':
        b=' | '.join(rows(rev,'population.md')[r].split(' | ')[6:]); m=list(re.finditer(r'位置取自 ([0-9a-f]{7,8})',b))[-1]
        return m[1],b[m.end():]
    b=rows(rev,'population-additions.md')[r]; m=re.search(r'位置取自[^；）]*?([0-9a-f]{7,8})',b)
    return (m[1] if m else None),b
def pos(b):
    path=None;out=[]
    for q in re.finditer(r'`((?:src|docs)/[^`:]+)(?::(\d+))?`|`:(\d+)`',b):
        path=q[1] or path;n=q[2] or q[3]
        if n and path.startswith('src/'): out.append((path,int(n)))
    return out
if __name__=='__main__':
  for r in TR+HX:
    rev,b=part(B,r)
    print('=====',r,rev)
    if not rev: continue
    for p,n in pos(b):
        A=f(rev,p); t=A[n-1].strip()[:80] if n<=len(A) else '??'
        k=mp(rev,p).get(n)
        print(('  ' if k==n else '~ ' if k else '!!'),p.replace('src/',''),n,'->',k,'|',t)
