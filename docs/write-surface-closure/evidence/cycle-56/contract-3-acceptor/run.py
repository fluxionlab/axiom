import sys,os; sys.argv=[sys.argv[0]]
sys.path.insert(0,os.path.dirname(__file__)); from canon import *
out=os.environ['OUT']; os.makedirs(out,exist_ok=True)   # where the differences to read are written
fs=[l.split('\t') for l in git('diff','--name-status',BASE,HEAD,'--','*_test.mbt','*_wbtest.mbt',':!docs/**').splitlines()]
tot=collections.Counter(); same=0; hits=collections.Counter()
idx=[]
allu=[]
for st,f in fs:
    if st!='M': tot[st]+=1; continue
    tot['M']+=1
    b=units(git('show',f'{BASE}:{f}')); h=units(git('show',f'{HEAD}:{f}'))
    d=[]
    for k in list(b)+[k for k in h if k not in b]:
        if k not in h: d.append((k,'GONE',canon(toks(b[k])),[])); continue
        if k not in b: d.append((k,'NEW',[],canon(rev(toks(h[k]),0,hits)))); continue
        x=canon(toks(b[k])); y=canon(rev(toks(h[k]),0,hits))
        if x!=y: d.append((k,'DIFF',x,y))
    if not d: same+=1; continue
    with open(os.path.join(out,f.replace('/','__')+'.diff'),'w') as o:
        for k,s,x,y in d:
            u=list(difflib.unified_diff(x,y,lineterm='',n=2))[2:]
            o.write(f'\n######## {s} {k}\n'); 
            o.write('\n'.join(u)+'\n')
            m=sum(l[0]=='-' for l in u);p=sum(l[0]=='+' for l in u)
            idx.append((f,s,k,m,p))
print(tot,'same',same,'hits',dict(hits)); print('units',len(idx))
with open(os.path.join(out,'INDEX.tsv'),'w') as o:
    for r in idx: o.write('\t'.join(map(str,r))+'\n')
