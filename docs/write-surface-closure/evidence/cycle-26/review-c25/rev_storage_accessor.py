# candidate reverse notation: X.storage(@kernel.Cap::mint()) -> X.storage   (whitespace/newlines inside the parens allowed)
import re,sys
for p in sys.argv[1:]:
    s=open(p).read(); t=re.sub(r'\.storage\(\s*@kernel\.Cap::mint\(\),?\s*\)','.storage',s)
    if t!=s: open(p,'w').write(t)
