# for every unit of the second class: did its text change between the commit whose tree first held its disposition row and the last tree?
import re,subprocess,sys
g=lambda *a: subprocess.run(['git',*a],capture_output=True,text=True).stdout
T='docs/write-surface-closure/test-changes.md'; H='47335993'; doc=g('show',f'{H}:{T}')
units={}
for m in re.finditer(r'^\| (C2-\d+|M6-\d+)(?:（C2-\d+）)? \| `([^`]+)` \| (.+?) \| (\d+)–(\d+) \|',doc,re.M): units[m[1]]=(m[2],m[3].strip(' `'))
KINDS='留在测试支撑入口|迁到交互派发|随写面删除|留在加闸的入口|改名'
log=g('log','--reverse','--first-parent','--format=%h',f'e225a67..{H}','--',T).split() or []
log=g('log','--reverse','--topo-order','--format=%h',f'e225a67..{H}','--',T).split()
first={}
for c in log:
    d=g('show',f'{c}:{T}'); 
    sec=''
    for l in d.split('\n'):
        if l.startswith('#'): sec=l
        m=re.match(r'\| (C2-\d+|M6-\d+)\b',l); u=m[1] if m else None
        if not u and (x:=re.match(r'#+ (C2-\d+)',sec)) and l.startswith('| '): u=x[1]
        if u in units and re.search(r'\| (?:\*\*)?(?:'+KINDS+')',l): first.setdefault(u,c)
def body(rev,f,name):
    s=g('show',f'{rev}:{f}')
    for b in re.split(r'(?m)^///\|\n',s):
        if re.search(r'(?m)^(?:pub )?(?:async )?(?:fn |test ")'+re.escape(name),b): return b
    return None
strip=lambda s: re.sub(r'\s+','',re.sub(r'\(\s*@kernel\.Cap::mint\(\),?\s*\)|@kernel\.Cap::mint\(\),?\s*','',s or '')).replace(',)',')').replace('()','')
print('units',len(units),'with a dated disposition',len(first))
for u,(f,n) in units.items():
    if u not in first: print(u,'no commit found',f); continue
    a,b=body(first[u],f,n),body(H,f,n)
    if a is None or b is None: print(u,first[u],f,n[:60],'name not found',a is None,b is None); continue
    if a!=b: print(u,first[u],f,'differs'+(' (only capability arguments)' if strip(a)==strip(b) else ' IN CONTENT'))
import difflib
for u in ('C2-05','C2-16','C2-21','C2-65','M6-08','M6-16'):
    f,n=units[u]; a,b=body(first[u],f,n),body(H,f,n)
    print('=====',u,n); print('\n'.join(l for l in difflib.unified_diff(a.split('\n'),b.split('\n'),lineterm='',n=0) if not l.startswith(('---','+++')))[:2600])
