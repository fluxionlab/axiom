# what is to be deleted from four rows at 2f0ebbaf: each string occurs once in its row; prints the sentence that is left. Changes nothing.
import subprocess
P='docs/write-surface-closure/population.md'
T=subprocess.run(['git','show','2f0ebbaf:'+P],capture_output=True,text=True).stdout.split('\n')
F='（TR-150–TR-157、TR-159–TR-162；TR-158 尚未归类）依据中的写集一句'
CUT={'TR-001':['、属主写方法 TR-150–TR-162','：TR-150–TR-157、TR-159–TR-162 各行依据中的写集一句，TR-158 尚未归类'],
     'TR-113':['，非 `Protected` 交互按 `check_write` 拒派生字段，`Protected` 交互只多放行登记的共有属性守卫列'],
     'TR-128':[F],'TR-129':[F]}
for r,cuts in CUT.items():
    l=next(x for x in T if x.startswith(f'| {r} '))
    for c in cuts:
        assert l.count(c)==1,(r,c)
        i=l.index(c); l=l.replace(c,''); print(r,'|',l[max(0,i-60):i]+'▮'+l[i:i+70])
