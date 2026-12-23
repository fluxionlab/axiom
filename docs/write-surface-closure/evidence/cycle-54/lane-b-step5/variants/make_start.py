import json,subprocess
def show(p): return subprocess.run(['git','show','ed1c0ac:'+p],capture_output=True,text=True).stdout
C='src/runtime/controller.mbt'; X='src/runtime/scheduler.mbt'; c=show(C); x=show(X)
i=c.index('async fn Controller::run_phase1_hooks_and_propagate_once('); j=c.index('\n///|',i); b=c[i:j]
L='full_old_record_entities=Some(dyn_full),\n'
assert b.count(L)==2
a=b.index(L); k=b.index(L,a+1)
h4=b[:a-4]+b[a+len(L):]; h3=b[:k-6]+b[k+len(L):]
E='if start_rank < 0 { 0 } else { start_rank }'; assert x.count(E)==1
V=[dict(name='H3 the phase 1 wave keeps no full old records',edits=[dict(file=C,old=b,new=h3)],killers=[]),
   dict(name="H4 the phase 1 hooks' context keeps no full old records",edits=[dict(file=C,old=b,new=h4)],killers=[]),
   dict(name='P1 the propagation starts at rank 0',edits=[dict(file=X,old=E,new='{\n    ignore(start_rank)\n    0\n  }')],killers=[])]
O='docs/write-surface-closure/evidence/cycle-54/lane-b-step5/variants/'
files=[f for f in json.load(open(O+'own.json'))['files'] if subprocess.run(['git','cat-file','-e','ed1c0ac:'+f]).returncode==0]
json.dump(dict(files=files,variants=V),open(O+'start.json','w'),indent=1,ensure_ascii=False)
