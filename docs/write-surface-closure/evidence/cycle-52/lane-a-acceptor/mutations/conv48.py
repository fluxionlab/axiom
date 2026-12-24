import json,sys
from pathlib import Path
src=open(sys.argv[1]).read(); root=Path(sys.argv[2])
g={}; sys.argv=['x','r','v','s']
exec(compile(src[:src.index("def fresh(")],'m','exec'),g)
V,HELP,NOPIN,ENG=g['V'],g['HELP'],g['NOPIN_HELPERS'],g['ENG']
FIX={ # anchors moved by step (6b); same meaning
 "P9 pin removed on handle_async_return":[(ENG,"  let entry = self.admitted_entry(computation_id, declared)\n  let owner =","  let entry = acc_entry_nopin(self, computation_id, declared)\n  let owner =")],
 "P10 pin removed on cleanup_async_tasks":[(ENG,"  self.admit_all(declared)\n","  for e in self.entries { let _ = acc_entry_nopin(self, e.def.id, declared) }\n")],
}
def tail(f):
    s=(root/f).read_text(); n=40
    while s.count(s[-n:])!=1: n+=40
    return s[-n:]
vs=[]
for name,rs in V.items():
    rs=FIX.get(name,rs); edits=[dict(file=f,old=o,new=n) for f,o,n in rs]
    extra={}
    if any('acc_admit_nopin' in r[2] or 'acc_entry_nopin' in r[2] for r in rs): extra[ENG]=NOPIN
    for k,(hf,body) in HELP.items():
        if any(k in r[2] and r[0]==hf for r in rs): extra[hf]=extra.get(hf,'')+body
    for f,b in extra.items():
        t=tail(f); edits.append(dict(file=f,old=t,new=t+b))
    vs.append(dict(name="m48 "+name,edits=edits))
T=g['TESTS']+["src/async_task_table_target_key_test.mbt","src/async_computations/async_target_key_identity_wbtest.mbt"]
json.dump(dict(files=T,variants=vs),open('work/m48.json','w'),ensure_ascii=False,indent=1); print(len(vs))
