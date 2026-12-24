# what is to be deleted from HX-067 and AD-009 at 8a62466c: each string occurs once in its row with what stands around it; prints the sentence that is
# left (▮ marks the cut). Changes nothing. HX-067 is locked with
# the cut; AD-009 goes back, and its cut is made with that.
import subprocess
P='docs/write-surface-closure/population.md'
T=subprocess.run(['git','show','8a62466c:'+P],capture_output=True,text=True,check=True).stdout.split('\n')
CUT={'HX-067':[('`:1698`）','；宿主 id 由内核给','。内建的三种极值')],
     'AD-009':[('内部状态、计时器','与任务行','用的是解析 handle 时固定的 id')]}
for r,cuts in CUT.items():
    l=next(x for x in T if x.startswith(f'| {r} '))
    for a,c,b in cuts:
        assert l.count(a+c+b)==1,(r,c)
        i=l.index(a+c+b)+len(a); l=l[:i]+l[i+len(c):]; print(r,'|',l[max(0,i-70):i]+'▮'+l[i:i+90])
