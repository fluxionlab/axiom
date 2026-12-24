import sys,re
from collections import Counter
for f in sys.argv[1:]:
    t=open(f).read(); a,b=re.split(r'## END (?:upgraded|new)\n',t)[1:3]
    n=lambda x:[re.sub(r'rec_\d+','rec',l) for l in x.split('\n') if l.startswith('  ') and not re.match(r'  (drained|\w+ task:)',l)]
    A,B=Counter(n(a)),Counter(n(b)); print('=====',f,sum(A.values()),sum(B.values()))
    for l in sorted((A-B).elements()): print('  only upgraded:',l[:300])
    for l in sorted((B-A).elements()): print('  only new     :',l[:300])
