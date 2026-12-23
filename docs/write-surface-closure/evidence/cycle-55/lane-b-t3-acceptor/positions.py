# independent of check.sh. (1) the rows of population.md that differ between 752e3694 and 8a62466c, and for HX-056 and HX-057 the exact pieces that
# differ; (2) every position in the basis of the eight rows judged first, with the words before it and the line of 3292a25a it names; a position whose
# words and line were already printed is counted, not printed.
import subprocess,re,functools,difflib
P='docs/write-surface-closure/population.md'; M='3292a25a'
R=['HX-066','HX-067','HX-068','HX-069','HX-070','HX-076','TR-072','AD-009']
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True,check=True).stdout.split('\n')
def rows(rev): 
    d={}
    for l in f(rev,P):
        if re.match(r'\| (HX|SN|TR|AD|SC|OV|SW)-\d+ \|',l): d.setdefault(l.split('|')[1].strip(),l)
    return d
A,B=rows('752e3694'),rows('8a62466c')
ch=[r for r in B if A.get(r)!=B[r]]
print('rows',len(A),len(B),'changed',len(ch),' '.join(ch))
for r in ('HX-056','HX-057'):
    for op,a,b,c,d in difflib.SequenceMatcher(None,A[r],B[r],autojunk=False).get_opcodes():
        if op!='equal': print(r,op,repr(A[r][a:b]),'->',repr(B[r][c:d]))
seen=set(); n=bad=0
for r in R:
    b=B[r].split('|',7)[7]; path=None; print('##',r)
    for q in re.finditer(r'`([\w/.-]+\.(?:mbti|mbt|md))(?::(\d+))?`|`:(\d+)`',b):
        path=q[1] or path; k=q[2] or q[3]
        if not k or path.endswith('.md'): continue
        n+=1; L=f(M,path); w=b[max(0,q.start()-34):q.start()].split('`:')[-1]
        if int(k)>len(L) or not L[int(k)-1].strip(): bad+=1; print('BAD',path,k)
        line=L[int(k)-1].strip()[:80]
        if (w,line) in seen: continue
        seen.add((w,line)); print(f'  …{w} ▸ {path.split("/")[-1]}:{k} ▸ {line}')
print('positions',n,'bad',bad)
