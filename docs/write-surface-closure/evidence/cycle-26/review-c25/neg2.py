# neg2: replace the first accessor read `X.storage(cap).find(drv, ` with the public read `X.find_records(` (R-09 form)
import sys,re
p=sys.argv[1]; s=open(p).read(); m=re.search(r'(\w+)\.storage\(@kernel\.Cap::mint\(\)\)\.find\(\s*([\w.()]+),\s*', s); assert m
s=s[:m.start()]+m.group(1)+'.find_records('+s[m.end():]; open(p,'w').write(s); print('neg2 changed line', s[:m.start()].count('\n')+1)
