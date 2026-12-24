"""The 393 hunks of residual.diff against the units of the second class as test-changes.md has them (all C2 and M6 rows, W2, the F-10 fixtures, the declarations of the M-06 tables). (repository root)"""
import re,subprocess,collections
from pathlib import Path
E=Path('docs/write-surface-closure/evidence/cycle-56/contract-3')
D=Path('docs/write-surface-closure/test-changes.md').read_text()
U=collections.defaultdict(list)
for m in re.finditer(r'^\| (C2-\d+|M6-\d+|R4-\d+)[^|]* \| `([^`]+)` \| .+? \| (\d+)–(\d+) \|',D,re.M): U[m[2]].append((int(m[3]),int(m[4]),m[1]))
U['src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt']+=[(647,1077,'W2-A'),(1080,1420,'W2-B')]
U['src/pg_retention_and_atomic_test.mbt']+=[(717,806,'W2-C')]
U['src/async_computations/external_process_test.mbt']+=[(493,987,'F-10')]
f='src/async_computations/managed_effects_generative_fuzz_test.mbt'; U[f]+=[(590,728,'F-10'),(731,1110,'F-10'),(2317,4035,'F-10')]
for m in re.finditer(r'^\| `(src/[^`]+)` \| (.*) \| (\d+)–(\d+) \|',D,re.M): U[m[1]].append((int(m[3]),int(m[4]),'listed M-06'))
base=lambda f: subprocess.run(['git','show','e225a67:'+f],capture_output=True,text=True).stdout.split('\n')
tot=collections.Counter()
for part in re.split(r'^=== ',(E/'residual.diff').read_text(),flags=re.M)[1:]:
    f,_,d=part.partition('\n'); L=base(f)
    for m in re.finditer(r'^@@ -(\d+)(?:,(\d+))? @@',d,re.M):
        a=int(m[1]);b=a+max(int(m[2] or 1),1)-1
        u=[x[2] for x in U[f] if x[0]<=b and a<=x[1]]
        tot[u[0] if u and u[0][0]=='l' else 'second class' if u else 'outside']+=1
        if not u:
            h='(head)'
            for i in range(min(a,len(L))-1,-1,-1):
                if L[i]=='///|': h=next((l for l in L[i+1:] if l and not l.startswith(('//','#'))),'');break
            print(f'{f} {a}-{b} | {h[:120]}')
print(dict(tot))
