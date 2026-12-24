import re
N='/private/tmp/claude-501/s/189661908435/scratchpad/c56c-acceptor/'
t=open(N+'ws-new/axiom/docs/write-surface-closure/upgrade-notes.md').read()
b=re.findall(r'```moonbit\n(.*?)```',t,re.S)
def the(s):
    r=[x for x in b if s in x]; assert len(r)==1,(s,len(r)); return r[0]
D=N+'ws-new/app/src/acc/'
open(D+'from_notes_test.mbt','w').write(the('fn new_keys('))
open(D+'from_notes_baseline_test.mbt','w').write('///|\nasync fn from_notes_baseline(schema : @axiom.Schema, db : &@axiom.DatabaseDriver, controller : @axiom.Controller) -> Unit {\n'+''.join('  '+l+'\n' for l in the('create_migration_baseline(controller)').strip().split('\n'))+'}\n')
sql=re.findall(r'```sql\n(.*?)```',t,re.S)
q=[s.strip().rstrip(';') for s in re.split(r';\n|;$',re.sub(r'--.*\n','',sql[0])) if s.strip()]
def ml(name,s): return '///|\nlet %s : String =\n'%name+''.join('  #|%s\n'%l for l in s.strip().rstrip(';').split('\n'))+'\n'
one=lambda s:[x for x in sql if s in x][0]
# the example's names are the reader's to put in: Order, nb, name
def put(x,e,a,c): return x.replace('Order',e).replace('nb_name',a+'_'+c).replace('name_nb',c+'_'+a).replace('[nb,name]','[%s,%s]'%(a,c)).replace('[name,nb]','[%s,%s]'%(c,a))
out=ml('left_state',q[0])+ml('left_timers',q[1])
for n,e,a,c in (('spot','Reader','zone','bay'),('place','Loan','lane','bin')):
    out+=ml(n+'_count',put(one('SELECT count(*)'),e,a,c))+ml(n+'_rename',put(one('ALTER TABLE'),e,a,c))
    if n=='place': out+=ml(n+'_fresh',put(one('UPDATE "_AsyncTask'),e,a,c))
open(D+'from_notes_sql_test.mbt','w').write(out)
