"""Contract 3 class B as the design has it now: only the five replacements of reverse.py, then moon fmt; every difference that is left is put
in a unit of the second class (C2, M6, W2, the two F-10 fixtures) or outside. usage: literal.py <scratch>  (repository root)"""
import re,subprocess,sys,collections
from pathlib import Path
S=Path(sys.argv[1]); B,T=S/'lb',S/'lt'; BASE='e225a67'
def sh(*a,**k): return subprocess.run(a,capture_output=True,text=True,**k)
for r,d in((BASE,B),('HEAD',T)):
    sh('rm','-rf',str(d)); d.mkdir(parents=True); subprocess.run(f'git archive {r} -- . ":(exclude)docs" | tar -x -C "{d}"',shell=True,check=True)
names=[f for f in sh('git','diff','--name-only','--diff-filter=M',BASE,'HEAD','--','*_test.mbt','*_wbtest.mbt','*.mbt.md',':!docs/**').stdout.split()]
r=sh('python3','-I',str(Path.cwd()/'docs/write-surface-closure/evidence/cycle-38/lane-a/reverse.py'),*names,cwd=T); assert not r.returncode,r.stderr
r=sh('moon','fmt',cwd=T); assert not r.returncode,r.stderr
D=Path('docs/write-surface-closure/test-changes.md').read_text()
U=collections.defaultdict(list)
for m in re.finditer(r'^\| (C2-\d+|M6-\d+)[^|]* \| `([^`]+)` \| .+? \| (\d+)–(\d+) \|',D,re.M): U[m[2]].append((int(m[3]),int(m[4]),m[1]))
U['src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt']+=[(647,1077,'W2-A'),(1080,1420,'W2-B')]
U['src/pg_retention_and_atomic_test.mbt']+=[(717,806,'W2-C')]
U['src/async_computations/external_process_test.mbt']+=[(493,987,'F-10')]
f='src/async_computations/managed_effects_generative_fuzz_test.mbt'; U[f]+=[(590,728,'F-10'),(731,1110,'F-10'),(2317,4035,'F-10')]
for m in re.finditer(r'^\| `(src/[^`]+)` \| (.*) \| (\d+)–(\d+) \|',D,re.M): U[m[1]].append((int(m[3]),int(m[4]),'declaration listed in M-06'))
tot=collections.Counter();out=collections.defaultdict(list);diff=0
for f in names:
    d=sh('diff','-U0',str(B/f),str(T/f)).stdout
    if not d: continue
    diff+=1; L=(B/f).read_text().split('\n')
    def decl(n):
        for i in range(n-1,-1,-1):
            if L[i]=='///|':
                return next((l for l in L[i+1:] if l and not l.startswith(('//','#'))),'')[:110]
        return '(head)'
    for m in re.finditer(r'^@@ -(\d+)(?:,(\d+))? .*?@@.*\n((?:[-+ ].*\n)*)',d,re.M):
        a=int(m[1]);b=a+max(int(m[2] or 1),1)-1
        u=[x[2] for x in U[f] if x[0]<=b and a<=x[1]]
        if u: tot[u[0].split('-')[0]]+=1
        else: tot['outside']+=1; out[f].append((a,b,decl(a),m[3]))
print(f'changed {len(names)}, the same after the five replacements {len(names)-diff}, different {diff}'); print(dict(tot))
print('files with a difference outside the second class:',len(out))
for f,hs in sorted(out.items()):
    print(f'== {f}: {len(hs)}')
    for a,b,h,t in hs: print(f'   {a}-{b} in {h}')
sh('rm','-rf',str(B),str(T))
