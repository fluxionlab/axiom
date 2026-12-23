import json,glob,re,subprocess,sys
B=sys.argv[1]+'/'
def rd(r,f):
    try: return open(r+f).read()
    except: return ''
c={}
def src(r,f):
    k=(r,f)
    if k not in c: c[k]=rd(r,f)
    return c[k]
FN=re.compile(r'^(?:pub )?(?:async )?fn(?:\[[^\]]*\])? ([^\n(]*)\(',re.M)
def decl(t,pos):
    m=None
    for m in FN.finditer(t[:pos+1]): pass
    return m.group(1).strip() if m else ''
# declarations touched, by the lines of the diff, on both sides
def touched(flag):
    out={}
    d=subprocess.run(['git','diff','-U0','aa2b533','HEAD','--','src'],capture_output=True,text=True).stdout
    f=None
    for l in d.splitlines():
        if l.startswith('+++ b/'): f=l[6:]
        m=re.match(r'@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@',l)
        if m and not f.endswith('_test.mbt') and not f.endswith('_wbtest.mbt') and f.endswith('.mbt'):
            a,n=(int(m[1]),int(m[2] or 1)) if flag=='old' else (int(m[3]),int(m[4] or 1))
            t=src(B if flag=='old' else '',f); ls=t.splitlines(True)
            for i in range(a,a+max(n,1)): out.setdefault(f,set()).add(decl(t,len(''.join(ls[:i]))-1))
    return out
old=touched('old'); new=touched('new')
print('TOUCHED now'); [print(' ',f,sorted(v)) for f,v in new.items()]
print('TOUCHED before'); [print(' ',f,sorted(v)) for f,v in old.items()]
mine={json.dumps([(e['file'],e['old'],e['new']) for e in v['edits']]) for g in('group1','group1b','group2','again') for v in json.load(open(f'docs/write-surface-closure/evidence/cycle-55/lane-b/variants/{g}.json'))['variants']}
seen=set(); lost=[]; missed=[]
for f in sorted(glob.glob('docs/write-surface-closure/evidence/**/*.json',recursive=True)):
    if 'cycle-55/lane-b/' in f: continue
    try: d=json.load(open(f))
    except Exception: continue
    vs=d['variants'] if isinstance(d,dict) and isinstance(d.get('variants'),list) else d if isinstance(d,list) else []
    for v in vs:
        if not isinstance(v,dict) or 'name' not in v: continue
        es=v.get('edits') or ([v] if {'file','old','new'}<=v.keys() else [])
        if not es or not all(isinstance(e,dict) and {'file','old','new'}<=e.keys() for e in es): continue
        k=json.dumps([(e['file'],e['old'],e['new']) for e in es])
        if k in seen: continue
        seen.add(k)
        wasok=all(src(B,e['file']).count(e['old'])==1 for e in es)
        isok=all(src('',e['file']).count(e['old'])==1 for e in es)
        if wasok and not isok: lost.append((v['name'],f,es))
        if isok and k not in mine:
            ds=[(e['file'],decl(src('',e['file']),src('',e['file']).index(e['old'])+len(e['old'])//2)) for e in es]
            if any(x in new.get(ff,()) for ff,x in ds): missed.append((v['name'],f,ds,es))
print('LOST',len(lost)); [print('  ',n[:120],'|',f.split('evidence/')[1],'|',[decl(src(B,e['file']),src(B,e['file']).index(e['old'])) for e in es]) for n,f,es in lost]
print('IN A TOUCHED DECLARATION, NOT RUN',len(missed)); [print('  ',n[:110],'|',f.split('evidence/')[1],ds) for n,f,ds,_ in missed]
json.dump({'lost':[dict(name=n,src=f,edits=[{k:e[k] for k in('file','old','new')} for e in es]) for n,f,es in lost],'missed':[dict(name=n,src=f,edits=[{k:e[k] for k in('file','old','new')} for e in es]) for n,f,_,es in missed]},open(sys.argv[2],'w'),indent=1,ensure_ascii=False)
