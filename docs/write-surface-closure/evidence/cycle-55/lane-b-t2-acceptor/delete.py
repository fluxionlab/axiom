# what is to be deleted from HX-057 at 89fab3ea: each string occurs once in the row; prints the sentence that is left. Changes nothing.
import subprocess
P='docs/write-surface-closure/population.md'
T=subprocess.run(['git','show','89fab3ea:'+P],capture_output=True,text=True,check=True).stdout.split('\n')
# (what is deleted, what stands around it; the pair occurs once)
CUT={'HX-057':[('对私有字段的使用','只','有 `ERStorage` 的读方法'),('','被写的是 `_ScheduledTrigger_` 中正在排空的那一行，','写集由定时触发的声明')]}
for r,cuts in CUT.items():
    l=next(x for x in T if x.startswith(f'| {r} '))
    for a,c,b in cuts:
        assert l.count(a+c+b)==1,(r,c)
        i=l.index(a+c+b)+len(a); l=l[:i]+l[i+len(c):]; print(r,'|',l[max(0,i-70):i]+'▮'+l[i:i+90])
