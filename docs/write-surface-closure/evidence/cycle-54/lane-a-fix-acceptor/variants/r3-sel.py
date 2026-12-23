import glob,json,os,re,subprocess,sys
M,OUT=sys.argv[1:]
E=os.path.join(M,'docs/write-surface-closure/evidence/cycle-54')
def show(r,f): return subprocess.run(['git','-C',M,'show',f'{r}:{f}'],capture_output=True,text=True,check=True).stdout
def blocks(s): return re.split(r'(?m)^///\|\n',s)
fs=[f for f in subprocess.run(['git','-C',M,'diff','--name-only','2b6bf46','978c3e8','--','src'],capture_output=True,text=True,check=True).stdout.split() if 'test.mbt' not in f]
name=lambda b:(re.search(r'fn(?:\[[^\]]*\])? ?([\w:]+)\(',b) or [0,'?'])[1]
changed={}
for f in fs:
    old=set(blocks(show('2b6bf46',f))); changed[f]={name(b) for b in blocks(show('978c3e8',f)) if b not in old}
print({f:sorted(v) for f,v in changed.items()})
done={v['name'] for v in json.load(open(OUT+'/again.json'))['variants']}
hit=[]
for j in sorted(glob.glob(E+'/lane-b*/**/*.json',recursive=True)):
    try: d=json.load(open(j))
    except ValueError: continue
    if not(isinstance(d,dict) and isinstance(d.get('variants'),list)): continue
    n=0
    for x in d['variants']:
        n+=1; es=x.get('edits') or ([{k:x[k] for k in('file','old','new')}] if 'file' in x else [])
        for e in es:
            if e['file'] not in changed: continue
            s=open(os.path.join(M,e['file'])).read(); bs=[name(b) for b in blocks(s) if e['old'] in b]
            multi=not bs and e['old'] in s
            if any(b in changed[e['file']] for b in bs) or multi or s.count(e['old'])!=1:
                hit.append((x,es,os.path.relpath(j,E),bs,s.count(e['old']))); break
    print(os.path.relpath(j,E),n)
sel=[]
for x,es,j,bs,c in hit:
    print(x['name'],j,bs,'count',c,'already' if x['name'] in done else ''); 
    if c==1 and x['name'] not in done and x['name'] not in {s['name'] for s in sel}: sel.append({'name':x['name'],'from':j,'edits':es,'killers':x.get('killers') or []})
json.dump({'files':[],'variants':sel},open(OUT+'/laneb.json','w'),ensure_ascii=False,indent=1); print(len(sel))
