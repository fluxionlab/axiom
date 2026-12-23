"""Writes the manifest of the earlier variants whose edits fall in a declaration changed this time, each edit once."""
import json,subprocess,sys,glob
C=sys.argv[1]; out=sys.argv[2]
def git(*a): return subprocess.run(['git',*a],cwd=C,capture_output=True,text=True).stdout
changed={}
for b,o in (('a51f414','1489d95'),('b026002','849bcf5')):
    for f in git('diff','--name-only',b,o,'--','src').split():
        if not f.endswith('.mbt') or f.endswith('test.mbt'): continue
        old=set(git('show',f'{b}:{f}').split('\n///|\n')); changed.setdefault(f,[]).extend(x for x in git('show',f'{o}:{f}').split('\n///|\n') if x not in old)
seen={}; vs=[]
for m in sorted(glob.glob(C+'/docs/write-surface-closure/evidence/cycle-5[1-4]/**/*.json',recursive=True)):
    if 'lane-d-target' in m: continue
    try: j=json.load(open(m))
    except Exception: continue
    if not isinstance(j,dict) or 'variants' not in j: continue
    for v in j['variants']:
        es=v.get('edits') or [{k:v[k] for k in ('file','old','new')}]
        if v['name']=='on_async_scheduled: one copy for all hooks':
            es=[{**e,'old':e['old'].replace('      target,','      target.owned_copy(),'),'new':e['new'].replace('      target,','      target.owned_copy(),')} for e in es]
        if not any(e['old'] in b for e in es for b in changed.get(e['file'],[])): continue
        if not all(open(f"{C}/{e['file']}").read().count(e['old'])==1 for e in es): print('text not there once:',v['name'],m.split('evidence/')[1]); continue
        key=json.dumps(sorted((e['file'],e['old'],e['new']) for e in es))
        if key in seen: continue
        seen[key]=1
        k=[x for x in (v.get('killers') or j.get('files') or []) if __import__('os').path.exists(f'{C}/{x}')]
        name=v['name'].split(' [cycle')[0]
        if any(x['name']==name for x in vs): name+=' ('+m.split('evidence/')[1]+')'
        vs.append({'name':name,'edits':es,'killers':k})
json.dump({'files':['src/hook_events_changed_test.mbt'],'variants':vs},open(out,'w'),indent=1,ensure_ascii=False)
print(len(vs)); [print(' ',v['name'],v['killers']) for v in vs]
