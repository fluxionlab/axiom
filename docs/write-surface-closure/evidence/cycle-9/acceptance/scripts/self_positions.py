import re,sys,glob
sys.path.insert(0,sys.argv[1]); import handle_types
T=set(handle_types.fixpoint())
files=['src/pkg.generated.mbti']+sorted(f for f in glob.glob('src/*/pkg.generated.mbti') if '/internal/' not in f)
ho=set(l.split('\t')[0] for l in open(sys.argv[1]+'/handout.tsv'))
for f in files:
    for n,line in enumerate(open(f).read().split('\n'),1):
        m=re.match(r'^pub (async )?fn(\[[^\]]*\])? (\w+)::(\w+)\((.*)$',line)
        if not m or m.group(3) not in T: continue
        rest=m.group(5)
        rest2=re.sub(r'^Self(,|\))','',rest,count=1)
        if re.search(r'\bSelf\b',rest2):
            print(f"{f}:{n}\t{m.group(3)}::{m.group(4)}\tin-handout={'yes' if f'{f}:{n}' in ho else 'no'}\t{line[:150]}")
