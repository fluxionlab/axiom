#!/usr/bin/env python3
# N-252 (3): the bodies of the TestWriter methods on M4 against the Controller methods they replace on 652d219, comments out, spaces folded.
import subprocess,re,difflib
g=lambda r,f:subprocess.run(['git','show',f'{r}:{f}'],capture_output=True,text=True,check=True).stdout
def d(src,T):
    o={}
    for b in src.split('///|'):
        m=re.search(rf'(?m)^(?:pub )?async fn {T}::(\w+)',b)
        if m: o[m.group(1)]=re.sub(r'(?m)^\s*//.*$','',b)
    return o
old=d(g('652d219','src/runtime/controller.mbt'),'Controller');new=d(g('3292a25a','src/runtime/test_writer.mbt'),'TestWriter')
n=lambda s:[re.sub(r'\s+',' ',x).strip() for x in s.strip().split('\n') if x.strip()]
for k in new:
    print('---',k,'' if k in old else 'not in Controller at 652d219')
    if k in old: print('\n'.join(x for x in difflib.unified_diff(n(old[k]),n(new[k]),lineterm='',n=0) if not x.startswith(('---','+++','@@'))))
