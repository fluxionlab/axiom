import re,subprocess
"""One-off (cycle 51, lane B, acceptor). usage (repository root): python3 -I 05-comparison.py"""
D='docs/write-surface-closure/evidence/cycle-51/lane-b/'
W=D+'variants-648c0d3.txt'
def secs(t):
    out={}
    for s in re.split(r'^## ',t,flags=re.M)[1:]:
        n,b=s.split('\n',1); b=re.sub(r'\n# second run of the same script.*','',b,flags=re.S); out[n.replace('variant ','').split(' ')[0].strip()]=re.sub(r'\n*exit=\d+\n*$','',b).strip()
    return out
a=secs(open(W).read()); b=secs(open(D+'acceptor/04-worker-variants-rerun-7aaeb6d.txt').read())
strip=lambda s: re.sub(r'/private/tmp\S*?/tree/|\(id "[^"]*"\)|[0-9a-f]{8}-[0-9a-f-]{27}','',s)
print('part 1: re-run of the worker\'s script at 7aaeb6d against its committed output')
for n in b: print('  ',n,'identical' if strip(a[n])==strip(b[n]) else 'DIFFERENT')
# part 2: my variants (line numbers of the current files) against the worker's (baseline line numbers), by ordinal of the assertion
U={'C2-09':('src/async_computations/external_process_test.mbt',1084),'C2-13':('src/computations/scoped_sequence_contract_test.mbt',32),'C2-14':('src/computations/scoped_sequence_contract_test.mbt',1267),'C2-37':('src/now_ms_default_insert_paths_test.mbt',319),'C2-38':('src/now_ms_default_insert_paths_test.mbt',708),'C2-39':('src/now_ms_default_insert_paths_test.mbt',1183),'C2-40':('src/now_ms_default_insert_paths_test.mbt',1251),'C2-41':('src/now_ms_default_insert_paths_test.mbt',1523),'C2-42':('src/now_ms_default_insert_paths_test.mbt',1617),'C2-43':('src/now_ms_default_insert_paths_test.mbt',1654),'C2-48':('src/runtime/runtime_test.mbt',934),'C2-49':('src/runtime/runtime_test.mbt',1772)}
def git(r,p): return subprocess.run(['git','show',f'{r}:{p}'],capture_output=True,text=True).stdout.split('\n')
A=re.compile(r'^\s+assert_(?:eq|true|false|not_eq)\(')
m={}
for u,(p,h) in U.items():
    B=git('e225a67',p);C=git('561530e',p);hd=B[h-1];s=C.index(hd)
    eb=next((i for i in range(h,len(B)) if B[i].startswith('///|')),len(B)); ec=next((i for i in range(s+1,len(C)) if C[i].startswith('///|')),len(C))
    x=[i+1 for i in range(h-1,eb) if A.match(B[i])]; y=[i+1 for i in range(s,ec) if A.match(C[i])]
    assert len(x)==len(y),(u,len(x),len(y))
    for i,j in zip(x,y): m[(p,j)]=(u,i)
mine=secs(open(D+'acceptor/02-own-variants.txt').read())
P={'tw-guard-off':'tw-no-guard','app-guard-off':'awc-no-guard','tw-mask-errors':'tw-mask-error','tw-clock-plus-7':'tw-clock-plus-1','row-rsm-initial-off':'rules-before-clock','tw-no-propagate':'tw-no-propagate'}
print('part 2: assertions turned over, my variants against the worker\'s, baseline line numbers')
for k,w in P.items():
    M={}
    for f,l in re.findall(r'SOFT-FAIL \w+ (\S+?):(\d+):',mine[k]):
        if (f,int(l)) in m: u,i=m[(f,int(l))]; M.setdefault(u,set()).add(i)
    V={}
    for blk in re.split(r'\n(?=C2-|H \[)',a[w]):
        u=blk.split(' ')[0]; q=re.search(r'FAILED: ([^;]*);',blk)
        if q and q.group(1)!='none' and u!='H': V[u]={int(z) for z in q.group(1).split()}
    print('  ',k,'~',w,'same' if M==V else 'DIFFERENT')
    for u in sorted(set(M)|set(V)):
        d1=M.get(u,set())-V.get(u,set()); d2=V.get(u,set())-M.get(u,set())
        if d1 or d2: print('      ',u,'only mine',sorted(d1),'only worker',sorted(d2))
