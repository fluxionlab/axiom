import re,sys,glob
sys.path.insert(0,sys.argv[1]); import handle_types
T=set(handle_types.fixpoint())
files=['src/pkg.generated.mbti']+sorted(f for f in glob.glob('src/*/pkg.generated.mbti') if '/internal/' not in f)
impls={}
for f in files:
    for n,l in enumerate(open(f).read().split('\n'),1):
        m=re.match(r'^pub impl(\[[^\]]*\])? (@?[\w.]+) for (\w+)',l)
        if m and m.group(3) in T: impls.setdefault(m.group(2).split('.')[-1],[]).append(f"{m.group(3)} ({f}:{n})")
print("traits implemented by handle types:")
for k,v in sorted(impls.items()): print(" ",k,"<-",", ".join(v))
# find trait declarations in all mbti (incl. moonbitlang core not available) and Self beyond receiver
for f in files:
    lines=open(f).read().split('\n'); cur=None
    for n,l in enumerate(lines,1):
        m=re.match(r'^pub(\([a-z]+\))? trait (\w+)',l)
        if m: cur=m.group(2); continue
        if l.startswith('}'): cur=None; continue
        if cur in impls:
            fm=re.match(r'^\s*(async\s+)?fn\s+(\w+)\((.*)$',l)
            if fm:
                rest=re.sub(r'^Self(,|\))','',fm.group(3),count=1)
                print(f"  {f}:{n}\ttrait {cur}::{fm.group(2)}\tSelf-beyond-receiver={'YES' if re.search(r'\bSelf\b',rest) else 'no'}")
