# independent of check.sh: every position in the basis of the 21 rows written anew and in the changed parts of TR-101 and TR-164 at 89fab3ea, each on its row
# with the words before it and the line of 3292a25a it names; a position whose words and line were already printed is counted, not printed.
import subprocess,re,functools
P='docs/write-surface-closure/population.md'; M='3292a25a'
R=['HX-002','HX-042',*[f'HX-{n:03}' for n in range(44,52)],'HX-056','HX-057','HX-063','HX-064','HX-065','HX-071','HX-072','HX-075','HX-120','HX-124','SN-007','TR-101','TR-164']
@functools.lru_cache(None)
def f(rev,p): return subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True,check=True).stdout.split('\n')
T={l.split('|')[1].strip():l.split('|',7)[7] for l in f('89fab3ea',P) if re.match(r'\| (HX|SN|TR)-',l)}
seen=set(); n=bad=0
for r in R:
    b=T[r]; path=None; print('##',r)
    for q in re.finditer(r'`([\w/.-]+\.(?:mbti|mbt|md))(?::(\d+))?`|`:(\d+)`',b):
        path=q[1] or path; k=q[2] or q[3]
        if not k or path.endswith('.md'): continue
        n+=1; L=f(M,path); w=b[max(0,q.start()-34):q.start()].split('`:')[-1]
        if int(k)>len(L) or not L[int(k)-1].strip(): bad+=1; print('BAD',path,k)
        line=L[int(k)-1].strip()[:80]
        if (w,line) in seen: continue
        seen.add((w,line)); print(f'  …{w} ▸ {path.split("/")[-1]}:{k} ▸ {line}')
print('positions',n,'bad',bad)
