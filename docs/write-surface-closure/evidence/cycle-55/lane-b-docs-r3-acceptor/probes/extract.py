import re
N='/private/tmp/claude-501/s/189661908435/scratchpad/c55ce-acceptor/'
t=open(N+'ws-new/axiom/docs/write-surface-closure/upgrade-notes.md').read()
b=re.findall(r'```moonbit\n(.*?)```',t,re.S)
code=[x for x in b if 'fn new_keys(' in x]; assert len(code)==1
D=N+'ws-new/app/src/acc/'
open(D+'from_notes_test.mbt','w').write(code[0])
sql=re.findall(r'```sql\n(.*?)```',t,re.S)
q=[s.strip().rstrip(';') for s in re.split(r';\n|;$',re.sub(r'--.*\n','',sql[0])) if s.strip()]
def ml(name,s): return '///|\nlet %s : String =\n'%name+''.join('  #|%s\n'%l for l in s.strip().split('\n'))+'\n'
open(D+'from_notes_sql_test.mbt','w').write(ml('left_state',q[0])+ml('left_timers',q[1]))
