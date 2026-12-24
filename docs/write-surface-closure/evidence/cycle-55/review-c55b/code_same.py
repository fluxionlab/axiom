#!/usr/bin/env python3
# Is the non-test source of two commits the same but for comments? Every .mbt is compared line by line with // comments and blank lines taken out.
# usage: code_same.py <commit> <commit>
import subprocess,re,sys
a,b=sys.argv[1:3]
g=lambda *x:subprocess.run(['git',*x],capture_output=True,text=True,check=True).stdout
def strip(s):
    out=[]
    for l in s.split('\n'):
        t=l.lstrip()
        if t.startswith('//') or not t: continue
        if not t.startswith('#|'):
            i,q,c=0,None,None
            while i<len(l):
                ch=l[i]
                if q:
                    if ch=='\\': i+=1
                    elif ch==q: q=None
                elif ch=='"': q=ch
                elif ch=="'" and i+2<len(l) and (l[i+2]=="'" or l[i+1]=='\\'): i=l.index("'",i+2 if l[i+1]!='\\' else i+3)
                elif l.startswith('//',i): c=i;break
                i+=1
            if c is not None: l=l[:c].rstrip()
        out.append(l)
    return out
n=0
for l in g('diff','--name-only',a,b,'--','src','moon.mod').split():
    if re.search(r'_w?b?test\.mbt$',l) or l.endswith('.mbt.md'): print('test or executable doc:',l);continue
    try: x,y=g('show',f'{a}:{l}'),g('show',f'{b}:{l}')
    except subprocess.CalledProcessError: print('DIFFERS (added or removed)',l);n+=1;continue
    if l.endswith('.mbt') and strip(x)==strip(y): print('comments only:',l)
    else: print('DIFFERS',l);n+=1
print('files that differ in code:',n);sys.exit(n>0)
