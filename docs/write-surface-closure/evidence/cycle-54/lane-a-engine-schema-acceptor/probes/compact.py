import re,sys
from collections import OrderedDict
d=OrderedDict()
for l in open(sys.argv[1]):
    if not l.startswith('ZZ '): continue
    a,db,t=l[3:].rstrip('\n').split(' | ',2)
    d.setdefault(a,OrderedDict()).setdefault(db,[]).append(t)
def short(t):
    t=re.sub(r'fluxionlab/axiom/','',t)
    t=re.sub(r'\{ columns: \[(.*?)\], values: \[(.*?)\], \}',lambda m:'{'+m.group(2)+'}',t)
    t=re.sub(r'(refused: \S+) .*?(\w+Engine) (was built from another|has not been compared).*?(\| |$)',r'\1 \2 \3 ... \4',t)
    return t[:int(sys.argv[2]) if len(sys.argv)>2 else 700]
for a,x in d.items():
    same=x.get('sqlite')==x.get('pg')
    print('##',a,'' if same else '(pg differs)')
    for db,ls in x.items():
        if db=='pg' and same: continue
        for t in ls: print('  ',db+':' if not same else '',short(t))
