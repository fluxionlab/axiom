import re,glob,sys
types=[l.strip() for l in open(sys.argv[1]) if l.strip()]
H='('+'|'.join(types)+')'
HRE=re.compile(r'(?<![A-Za-z0-9_])(@[a-z_]+\.)?&?'+H+r'\b')
files=['src/pkg.generated.mbti']+sorted(f for f in glob.glob('src/*/pkg.generated.mbti'))
def split_top(s):
    out,d,cur=[],0,''
    for ch in s:
        if ch in '([{': d+=1
        if ch in ')]}': d-=1
        if ch==',' and d==0: out.append(cur.strip()); cur=''
        else: cur+=ch
    if cur.strip(): out.append(cur.strip())
    return out
def parts(sig):
    i=sig.index('('); d=0
    for j in range(i,len(sig)):
        if sig[j]=='(': d+=1
        elif sig[j]==')':
            d-=1
            if d==0: break
    m=re.match(r'\s*->\s*(.*?)(\s+raise\b.*)?$', sig[j+1:])
    return sig[i+1:j], (m.group(1) if m else '')
for f in files:
    cont=None
    for n,l in enumerate(open(f).read().split('\n'),1):
        m=re.match(r'^(pub(\([a-z]+\))?\s+)(struct|enum|trait)\s+(\w+)',l)
        if m: cont=(m.group(3),m.group(4),m.group(1).strip()); continue
        if l.startswith('}'): cont=None; continue
        fm=re.match(r'^pub (async )?fn(\[[^\]]*\])? ([\w:]+)',l)
        if fm:
            name=fm.group(3); ty=name.split('::')[0] if '::' in name else ''
            line=l
            if ty:
                head,sep,tail=l.partition('(')
                tail=re.sub(r'^Self(?=[,)])','\x00',tail)
                line=head+sep+re.sub(r'(?<![A-Za-z0-9_])Self(?![A-Za-z0-9_])',ty,tail).replace('\x00','Self')
            p,r=parts(line)
            why=[]
            if HRE.search(r): why.append('returns')
            for q in split_top(p):
                t=q.split(':',1)[1] if re.match(r'^[a-z_]+[~?]?\s*:',q) else q
                if '->' in t and HRE.search(t.split('->')[0]): why.append('callback-param')
            if why: print(f"{f}:{n}\t{name}\t{','.join(why)}")
        elif cont and l.startswith('  ') and cont[0]=='struct':
            fm2=re.match(r'\s*(mut\s+)?(\w+)\s*:\s*(.*)$',l)
            if fm2 and HRE.search(fm2.group(3)): print(f"{f}:{n}\t{cont[1]}.{fm2.group(2)}\tpublic-field")
        elif cont and cont[0]=='trait' and cont[2].startswith('pub(open)') and HRE.search(l):
            print(f"{f}:{n}\ttrait {cont[1]}\topen-trait-mention")
