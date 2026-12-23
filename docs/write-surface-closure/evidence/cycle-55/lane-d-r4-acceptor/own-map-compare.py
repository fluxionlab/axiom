# Which of the lines own-map.py gives are in the rows the worker hands in (ec28f5ab), and which it could not map.
# usage: own-map-compare.py <own-map.txt> <population.md> <population-additions.md>
import re,sys
rows={}
for p in sys.argv[2:4]:
    for l in open(p,encoding='utf-8'):
        m=re.match(r'\| ((?:TR|HX)-\d+) \|',l)
        if m: rows[m[1]]=re.split(r'位置取自 87702f6。',l)[-1] if m[1][:2]=='TR' else l
row=None;n=0;miss=[];none=[]
for l in open(sys.argv[1],encoding='utf-8'):
    m=re.match(r'===== (\S+)',l)
    if m: row=m[1]; continue
    m=re.match(r'\S*\s+(\S+) (\d+) -> (\S+)',l)
    if not m: continue
    n+=1
    if m[3]=='None': none.append((row,m[1],m[2]))
    elif ':'+m[3]+'`' not in rows[row]: miss.append((row,m[1],m[2],m[3]))
print(n,'positions; mapped',n-len(none),'; mapped line not in the new row',len(miss)); [print('  miss',*x) for x in miss]
print('unmapped',len(none))
for x in none: print('  none',*x)
