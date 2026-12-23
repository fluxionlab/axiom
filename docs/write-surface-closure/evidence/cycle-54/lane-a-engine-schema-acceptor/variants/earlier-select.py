"""Variants of earlier steps whose edits fall in a declaration that differs between <base> and the merge.
usage: python3 -I select.py <clone> <base,base2> <manifest.json>...   (a path of a manifest with several entries is read whole)"""
import json,subprocess,sys,re
C=sys.argv[1]; bases=sys.argv[2].split(',')
def git(*a): return subprocess.run(['git',*a],cwd=C,capture_output=True,text=True).stdout
def blocks(s): return s.split('\n///|\n')
changed={}
for b in bases:
    other={'a51f414':'1489d95','b026002':'849bcf5'}[b]
    for f in git('diff','--name-only',b,other,'--','src').split():
        if f.endswith('_test.mbt') or f.endswith('_wbtest.mbt') or not f.endswith('.mbt'): continue
        old=set(blocks(git('show',f'{b}:{f}'))); changed.setdefault(f,set()).update(x for x in blocks(git('show',f'{other}:{f}')) if x not in old)
for f,x in changed.items(): print('#',f,len(x),'declarations differ')
for m in sys.argv[3:]:
    j=json.load(open(m)); vs=j['variants'] if isinstance(j,dict) else j
    n=0; hit=[]; gone=[]
    for v in vs:
        es=v.get('edits') or [v]
        for e in es:
            f,o=e.get('file'),e.get('old')
            if f not in changed: continue
            s=open(f'{C}/{f}').read(); n+=1
            if o not in s: gone.append(v['name']); continue
            if any(o in b for b in changed[f]): hit.append(v['name'])
    print(m.split('evidence/')[-1],len(vs),'variants, edits in changed files',n,'| in a changed declaration:',sorted(set(hit)),'| text not found:',sorted(set(gone)))
