#!/usr/bin/env python3
# Controls of agree.py: change one basis in five ways, each must be reported for that row and was not before.
# usage (repository root): agree_controls.py <agree.py> <rows.json> <tables> <p1.log> <population.md> <commit> <work dir>
import json,subprocess,re,sys
a,rows,*rest,tmp=sys.argv[1:]
def run(p): return subprocess.run([sys.executable,a,p,*rest],capture_output=True,text=True,check=True).stdout.split('\n')
base=run(rows);bad=0
def ctl(name,f,k):
    global bad
    T=json.load(open(rows));b=T[k]['basis'];T[k]['basis']=f(b);assert T[k]['basis']!=b,(name,k)
    json.dump(T,open(tmp+'/ctl.json','w'),ensure_ascii=False)
    new=[l.strip()[:160] for l in run(tmp+'/ctl.json') if l not in base and k in l];bad+=not new
    print('reported' if new else 'NOT REPORTED',name,k,new[:2])
ctl('a kind dropped',lambda b:b.replace('`EntityRows`、',''),'TR-065')
ctl('another row of appendix F',lambda b:re.sub('附录 F .*?行「由声明决定」','附录 F SW-013 行「由声明决定」',b),'TR-043')
ctl('the sentence on P2 out',lambda b:re.sub('P2 覆盖[^。]*。','',b),'TR-053')
ctl('no consequence said where there is one',lambda b:b.replace('生命周期后果：附录 F','生命周期后果：没有；附录 F'),'TR-043')
ctl('a consequence said where there is none',lambda b:re.sub('生命周期后果：没有；附录 F (.*?)行除点名的记录外没有别的对象','生命周期后果：附录 F SW-036 行「由声明决定」的全部对象',b),'TR-053')
print('not reported:',bad);sys.exit(bad>0)
