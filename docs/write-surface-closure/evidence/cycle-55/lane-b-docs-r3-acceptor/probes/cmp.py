import sys,re
from collections import Counter
t=open(sys.argv[1]).read()
for part in t.split('\n######## ')[1:]:
    name=part.split('\n')[0]
    if '## END new' not in part: print('=====',name,'no end'); continue
    a=part.split('## END upgraded\n')[1].split('## END new\n')[0]; b=part.split('## END new\n')[1]
    ren={}
    n=lambda l: re.sub(r'rec_\d+','rec',l)
    A=[n(l) for l in a.split('\n') if re.match('  [RS] ',l)]; B=[n(l) for l in b.split('\n') if re.match('  [RS] ',l)]
    # columns may be in another order after a migration
    c=lambda l: l if l.startswith('  S') else l.split(': ',1)[0]+': '+' '.join(sorted(re.split(r' (?=\w+=)',l.split(': ',1)[1])))
    ca,cb=Counter(map(c,A)),Counter(map(c,B))
    print('=====',name,'lines',len(A),len(B))
    for l in (ca-cb).elements(): print('  only upgraded:',l[:600])
    for l in (cb-ca).elements(): print('  only new     :',l[:600])
