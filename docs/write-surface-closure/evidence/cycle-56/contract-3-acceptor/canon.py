# acceptor's own comparison: tokens, not text. No worker script was read before writing this.
import re,subprocess,sys,difflib,collections,os
REPO='/Users/camus/Work/fluxionlab/axiom/.claude/worktrees/charming-noyce-71b73c/prompt/output/lanes/lane-c'
BASE,HEAD='e225a67',sys.argv[1] if len(sys.argv)>1 and __name__=='__main__' else '47335993'
def git(*a): return subprocess.run(['git','-C',REPO,*a],capture_output=True,text=True,check=True).stdout
TOK=re.compile(r'''(?P<c>//[^\n]*)|(?P<ms>(?:\#\||\$\|)[^\n]*)|(?P<s>[bcr]?"(?:\\.|[^"\\\n])*")|(?P<ch>b?'(?:\\.[^']*|[^'\\])')|(?P<at>@[A-Za-z_][\w/]*)|(?P<n>\d[\w.]*?(?=\.\.|[^\w.]|\.[A-Za-z_]|$))|(?P<id>[A-Za-z_]\w*[?!]?)|(?P<nl>\n)|(?P<sp>[ \t\r]+)|(?P<p>::|->|=>|<=|>=|==|!=|&&|\|\||\.\.[.<=]?|\|>|.)''',re.X)
CAP=['@kernel','.','Cap','::','mint','(',')']
TC=['@test_support','.','TestCap','::','mint','(',')']
def toks(t):
    out=[]
    for m in TOK.finditer(t):
        k=m.lastgroup
        if k=='sp': continue
        out.append('\n' if k=='nl' else m.group())
    return out
def strip_nl_in_match(seq,i,pat):
    j=i;
    for p in pat:
        while j<len(seq) and seq[j]=='\n': j+=1
        if j>=len(seq) or seq[j]!=p: return -1
        j+=1
    return j
def rev(ts,cnt,hits):
    # 1 accessors; 4 writer; then 2 the capability alone
    out=[];i=0
    while i<len(ts):
        done=False
        for name in ('storage','table_map'):
            for tail in ([')'],[',',')']):
                j=strip_nl_in_match(ts,i,['.',name,'(']+CAP+tail) if ts[i]=='.' else -1
                if j>0: out+=['.',name]; i=j; hits['acc '+name]+=1; done=True; break
            if done: break
        if done: continue
        if ts[i]=='.':
            j=-1
            for tail in ([')'],[',',')']):
                j=strip_nl_in_match(ts,i,['.','test_writer','(']+TC+tail)
                if j>0: break
            if j>0:
                hits['writer']+=1
                i=j
                while ts[i]=='\n': i+=1
                continue
        if ts[i]=='@kernel':
            j=strip_nl_in_match(ts,i,CAP)
            if j>0:
                hits['cap']+=1
                i=j
                while i<len(ts) and ts[i]=='\n': i+=1
                if ts[i]==',': i+=1
                continue
        out.append(ts[i]); i+=1
    return out
def canon(ts):
    # one line per statement or per argument; newlines inside () [] dropped, trailing commas dropped, leading-dot chains joined
    st=[];lines=[[]]
    def br():
        if lines[-1]: lines.append([])
    n=len(ts);i=0
    while i<n:
        t=ts[i]
        if t=='\n':
            j=i
            while j<n and ts[j]=='\n': j+=1
            if (not st or st[-1]=='{') and not(j<n and ts[j]=='.'): br()
            i=j; continue
        if t.startswith('//'):
            br(); lines[-1].append(t); br(); i+=1; continue
        if t=='{' :
            lines[-1].append(t); st.append(t); br(); i+=1; continue
        if t in '([' and len(t)==1:
            lines[-1].append(t); st.append(t); i+=1; continue
        if t in (')',']','}'):
            if st: st.pop()
            if t=='}': br()
            lines[-1].append(t); i+=1; continue
        if t==',':
            j=i+1
            while j<n and ts[j]=='\n': j+=1
            if j<n and ts[j] in (')',']','}'): i+=1; continue
            lines[-1].append(t)
            if st and st[-1] in '([': br()
            i+=1; continue
        lines[-1].append(t); i+=1
    r=[]
    for l in lines:
        if not l: continue
        if l[0].startswith('//'): r.append(l[0]); continue
        s=' '.join(l)
        s=re.sub(r' (::|\.|,|\)|\]|\?|\() ?',r'\1',s); s=re.sub(r'(\(|\[|::|\.) ',r'\1',s)
        r.append(s)
    return r
HDR=re.compile(r'^(?:///\|)?$')
def units(t):
    # top-level items: split at lines '///|' ; key = kind + name
    parts=re.split(r'(?m)^///\|.*\n',t)
    res=[]
    for p in parts:
        if not p.strip(): continue
        body='\n'.join(l for l in p.split('\n'))
        code=[l for l in body.split('\n') if l.strip() and not l.startswith('//') and not l.startswith('#')]
        h=code[0] if code else body.strip().split('\n')[0]
        m=re.search(r'(?:async )?test\s*(?:\(.*?\)\s*)?("(?:\\.|[^"\\])*")',h)
        if re.match(r'(async )?test\b',h):
            q=re.search(r'"((?:\\.|[^"\\])*)"',p); k='test '+(q.group(1) if q and p.index(q.group(0))<p.index('{') else '<anon>')
        else:
            m=re.match(r'(?:pub(?:\(\w+\))?\s+|priv\s+|extern\s+"\w+"\s+)*(?:async\s+)?(fn|let|struct|enum|impl|type|trait|suberror|const|using|typealias|fnalias|type!)\b(?:\s*\[[^\]]*\])?\s*([^\s({=]*)',h)
            k=(m.group(1)+' '+m.group(2)) if m else 'other '+h[:60]
            if m and m.group(1)=='impl': k='impl '+h.split('{')[0].split('(')[0]
        res.append((k,p))
    d=collections.OrderedDict()
    for k,p in res:
        kk=k;n=2
        while kk in d: kk=f'{k} #{n}'; n+=1
        d[kk]=p
    return d
