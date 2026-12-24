import re,sys,glob
files=['src/pkg.generated.mbti']+sorted(f for f in glob.glob('src/*/pkg.generated.mbti') if '/internal/' not in f)
def split_top(s):
    out,d,c=[],0,''
    for ch in s:
        if ch in '([{':d+=1
        if ch in ')]}':d-=1
        if ch==',' and d==0: out.append(c.strip()); c=''
        else: c+=ch
    if c.strip(): out.append(c.strip())
    return out
for f in files:
    for n,line in enumerate(open(f).read().split('\n'),1):
        m=re.match(r'^\s*(pub )?(async )?fn(\[[^\]]*\])? ([\w:]+)\(',line)
        if not m: continue
        i=line.index('(');d=0
        for j in range(i,len(line)):
            if line[j]=='(':d+=1
            elif line[j]==')':
                d-=1
                if d==0:break
        params=split_top(line[i+1:j])
        for p in params:
            ty=p.split(':',1)[1] if re.match(r'^[a-z_]+[~?]?\s*:',p) else p
            if '->' in ty and re.search(r'\bSelf\b', ty.split('->')[0]):
                print(f"{f}:{n}\t{m.group(4)}\tSelf-in-callback-param")
            if '->' in ty and re.search(r'\bSelf\b', ty.split('->',1)[1]):
                print(f"{f}:{n}\t{m.group(4)}\tSelf-in-callback-return")
