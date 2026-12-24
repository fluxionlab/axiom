import sys,re
mode=sys.argv[1]
if mode=='loader':
    p=sys.argv[2]+'/classified.py'; s=open(p,encoding='utf-8').read()
    L='''# One input file per adjudication batch (classified.d/*.py): each appends to GROUPS and ROWS of this module.
import glob as _glob, os as _os
for _f in sorted(_glob.glob(_os.path.join(_os.path.dirname(_os.path.abspath(__file__)), 'classified.d', '*.py'))):
    _n = set(ROWS)
    _b = {'GROUPS': [], 'ROWS': {}}
    exec(compile(open(_f, encoding='utf-8').read(), _f, 'exec'), _b)
    assert not (_n & set(_b['ROWS'])), (_f, sorted(_n & set(_b['ROWS'])))
    GROUPS += _b['GROUPS']; ROWS.update(_b['ROWS'])

'''
    assert s.count('\ndef ids():')==1
    open(p,'w',encoding='utf-8').write(s.replace('\ndef ids():','\n'+L+'def ids():')); sys.exit()
z,D=sys.argv[2:4]; sys.path.insert(0,D); import disposition as dp
W='docs/write-surface-closure/population.md'
rows={r['id']:r for r in dp.parse_population(W)}; H=dp.parse_appendix(W)
c=[i for i in sorted(H) if H[i][1]=='未锁定' and H[i][5]=='M-04 末' and H[i][4]=='由声明驱动的框架写' and H[i][6].startswith('规则 U6')]
base=c[:20] if z=='a' else c[20:40]
if z=='b' and not all(i in c for i in base): base=c[20:40]
# lane b must take the same rows whether it runs on the base or on top of lane a
import subprocess
b0=subprocess.run(['git','show','main:'+W],capture_output=True,text=True).stdout; open('/tmp/x' if False else D+'/.b0','w').write(b0)
import os
rows={r['id']:r for r in dp.parse_population(D+'/.b0')}; H=dp.parse_appendix(D+'/.b0'); os.remove(D+'/.b0')
c=[i for i in sorted(H) if H[i][1]=='未锁定' and H[i][5]=='M-04 末' and H[i][4]=='由声明驱动的框架写' and H[i][6].startswith('规则 U6')]
ids=c[:20] if z=='a' else c[20:40]
g=f'试跑批 {z}'
t=f"GROUPS += [('试跑 {z}', {g!r}, '占位', '占位', 0)]\nROWS.update({{\n"+''.join(f"    {i!r}: ({g!r}, {rows[i]['sym'].split('（')[0]!r}, '由声明驱动的框架写', '占位文字，不是裁定'),\n" for i in ids)+'})\n'
if mode=='file': open(f'{D}/classified.d/c99-{z}.py','w',encoding='utf-8').write(t)
else:
    p=D+'/classified.py'; s=open(p,encoding='utf-8').read(); open(p,'w',encoding='utf-8').write(s.replace('\ndef ids():','\n'+t+'\ndef ids():'))
