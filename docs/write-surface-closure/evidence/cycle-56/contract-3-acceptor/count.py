import sys,os,re; sys.argv=[sys.argv[0]]
sys.path.insert(0,os.path.dirname(__file__)); from canon import *
def tests(ref):
    fs=[f for f in git('ls-tree','-r','--name-only',ref,'--','src','README.mbt.md').splitlines() if re.search(r'(_test|_wbtest)\.mbt$|\.mbt\.md$',f)]
    d={}
    for f in fs:
        t=git('show',f'{ref}:{f}')
        if t.startswith('../') and len(t)<200: continue
        d[f]=re.findall(r'(?m)^(?:async )?test\b[^\n]*',t)
    return d
b,h=tests(BASE),tests('47335993')
nb,nh=sum(map(len,b.values())),sum(map(len,h.values())); print('blocks',nb,nh)
print('files gone',[f for f in b if f not in h])
net=0
for f in b:
    x=collections.Counter(b[f]); y=collections.Counter(h.get(f,[]))
    if x!=y:
        print(f,sum(x.values()),'->',sum(y.values()));
        for k in (x-y): print('   -',k[:210])
        for k in (y-x): print('   +',k[:210])
print('new files',sum(1 for f in h if f not in b),'blocks',sum(len(h[f]) for f in h if f not in b))
def nm(d): return sum(1 for f in d for t in d[f] if 0)
# inline tests in non-test sources
def inl(ref):
    n=0
    for f in git('ls-tree','-r','--name-only',ref,'--','src').splitlines():
        if f.endswith('.mbt') and not re.search(r'(_test|_wbtest)\.mbt$',f): n+=len(re.findall(r'(?m)^(?:async )?test\b',git('show',f'{ref}:{f}')))
    return n
print('inline tests',inl(BASE),inl('47335993'))
