# One tree: applies each variant, runs its test files on native and js, restores.
import json,subprocess,sys,re,os
root,spec=sys.argv[1],sys.argv[2]
env=dict(os.environ,NODE_PATH=root+'/node_modules')
def sh(c): return subprocess.run(c,cwd=root,env=env,capture_output=True,text=True,errors='replace')
for v in json.load(open(spec))['variants']:
    for e in v['edits']:
        p=root+'/'+e['file']; s=open(p).read(); assert s.count(e['old'])==1,v['name']; open(p,'w').write(s.replace(e['old'],e['new']))
    for t in ['native','js']:
        caught=[]; note=[]
        for k in v['killers']:
            o=sh(['moon','test','--target',t,*k.split()]); out=o.stdout+o.stderr
            fails=[l for l in out.split('\n') if ') failed' in l]
            conn=[l for l in fails if 'ConnectionFailed' in l]
            if 'Total tests' not in out: note.append('DOES NOT BUILD '+k+' '+' '.join(re.findall(r'Error: .*',out)[:2]))
            if conn: note.append('connection: %d'%len(conn))
            if len(fails)>len(conn): caught.append('%s (%d)'%(os.path.basename(k),len(fails)-len(conn)))
        print(('CAUGHT  ' if caught else 'PASSES  ')+t+'  '+v['name']+'  '+', '.join(caught)+('  !! '+'; '.join(note) if note else ''),flush=True)
    sh(['git','checkout','-q','--','src'])
print(sh(['git','status','--short']).stdout)
