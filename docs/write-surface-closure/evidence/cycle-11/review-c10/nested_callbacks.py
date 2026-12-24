import sys,re,glob,os
D='docs/write-surface-closure/evidence/cycle-6/derive'
sys.path.insert(0,D)
import handle_types
H='('+'|'.join(handle_types.fixpoint())+')'
HRE=re.compile(r'(?<![A-Za-z0-9_])(@[a-z_]+\.)?&?'+H+r'\b')
files=['src/pkg.generated.mbti']+sorted(glob.glob('src/*/pkg.generated.mbti'))
def split_top(s):
    out,d,cur=[],0,''
    for ch in s:
        if ch in '([{': d+=1
        if ch in ')]}': d-=1
        if ch==',' and d==0: out.append(cur.strip()); cur=''
        else: cur+=ch
    if cur.strip(): out.append(cur.strip())
    return out
n=0
for f in files:
    for i,l in enumerate(open(f).read().split('\n'),1):
        if '->' not in l or not HRE.search(l): continue
        # find every param-ish segment: any parenthesized function type whose param list contains '->' and handle after first arrow
        if l.count('->')>=2:
            # crude: for each top-level param of fn signature
            m=re.match(r'^(\s*)(pub )?(async )?fn',l.strip()) 
            seg=l
            if '(' in seg:
                i0=seg.index('(')
                d=0
                for j in range(i0,len(seg)):
                    if seg[j]=='(': d+=1
                    elif seg[j]==')':
                        d-=1
                        if d==0: break
                params=seg[i0+1:j]
            else: params=seg
            for p in split_top(params):
                if p.count('->')>=2 and HRE.search(p):
                    print(f"{f}:{i}: {p[:200]}"); n+=1
print('nested-callback params mentioning handle:',n)
