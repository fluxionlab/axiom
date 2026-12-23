#!/usr/bin/env python3
# The rows of appendix H that hand out a type whose method rows are adjudicated in a later step than the row itself.
# HX-082 and HX-083 are given as handing out Controller (design D-05). A hit is a candidate: read whether the row says anything of those rows.
# usage (repository root): python3 -I step_order.py <rev of population.md>
import re, subprocess, sys
show=lambda rev,p:subprocess.run(['git','show',f'{rev}:{p}'],capture_output=True,text=True,check=True).stdout.split('\n')
D='docs/write-surface-closure/'; rev=sys.argv[1]
t=show(rev,D+'population.md'); a=show(rev,D+'population-additions.md')
split=lambda l:[x.strip() for x in re.split(r'(?<!\\)\|',l)[1:-1]]
H={};R={}
for l in t:
    if re.match(r'^\| `(TR|HX|SC|OV|AD|SW|SN)-\d+` \|',l):
        c=split(l); H[c[0].strip('`')]=(c[1],c[5],c[6])
    if re.match(r'^\| (TR|HX|SC|OV|AD|SW|SN)-\d+ \|',l):
        c=split(l); R[c[0]]=c
A={}
for l in a:
    if re.match(r'^\| HX-\d+ \|',l):
        c=split(l); A[c[0]]=c
def line(loc):
    m=re.match(r'`(.*mbti):(\d+)`',loc)
    return show('0a81e35',m[1])[int(m[2])-1] if m else ''
meth={}
for i,c in list(R.items())+list(A.items()):
    m=re.match(r'`(\w+)(::|\.)',c[2])
    if m: meth.setdefault(m[1],[]).append(i)
O={'不再裁定':0,'M-03 末':1,'M-06 末':2,'M-04 末':3}   # the order they are now carried out in
st=lambda i: H[i][1] if i in H else ('不再裁定' if A[i][5]!='未归类' else 'M-04 末')
for i,c in R.items():
    if '交出句柄' not in c[4]: continue
    l=line(c[3]) 
    own=re.match(r'`(\w+)',c[2])[1]
    ts=[x for x in meth if re.search(r'\b'+x+r'\b',l)]
    if 'Self' in l: ts.append(own)
    if i in('HX-082','HX-083'): ts=['Controller']
    for x in set(ts):
        late=[j for j in meth.get(x,[]) if j!=i and O[st(j)]>O[st(i)]]
        if late: print(i,c[2],'|',H[i][0][:30],'|',st(i),'| hands',x,'| later:',' '.join(late))
