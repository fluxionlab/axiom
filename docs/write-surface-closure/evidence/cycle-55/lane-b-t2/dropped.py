# The sentences of the old basis of the 21 rows written anew that have no near match in the new one: rows, best similarity, the sentence with its
# positions as #. A sentence that was only shortened or joined with another is listed too. rows.md says why each kind is not needed.
# usage (repository root): python3 -B dropped.py BASE
import sys
import re,subprocess,difflib
A='docs/write-surface-closure/population.md'
old=subprocess.run(['git','show',sys.argv[1]+':'+A],capture_output=True,text=True).stdout.split('\n'); new=open(A).read().split('\n')
norm=lambda s: re.sub(r'`[^`]*?:\d+`(–`:\d+`)?','#',s)
out={}
for a,b in zip(old,new):
    if a==b: continue
    r=b.split(' | ')[0][2:]
    if r.startswith('TR'): continue
    x=re.split(r'(?<=[。；])',' | '.join(a.split(' | ')[6:])); y=norm(' | '.join(b.split(' | ')[6:])); ys=re.split(r'(?<=[。；])',y)
    for s in x:
        n=norm(s).strip()
        if len(n)<6: continue
        best=max(difflib.SequenceMatcher(None,n,t,autojunk=False).ratio() for t in ys)
        if best<0.62: out.setdefault(n,[]).append((r,round(best,2)))
for n,rs in out.items(): print(','.join(q[0] for q in rs),rs[0][1],'|',n)
