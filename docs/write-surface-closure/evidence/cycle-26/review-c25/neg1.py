# neg1: bump the first integer expected value in an assert_eq of the given file
import sys,re
p=sys.argv[1]; s=open(p).read(); m=re.search(r'assert_eq\(([^\n]*?), (\d+)\)', s); assert m
s=s[:m.start(2)]+str(int(m.group(2))+1)+s[m.end(2):]; open(p,'w').write(s); print('neg1 changed line', s[:m.start()].count('\n')+1)
