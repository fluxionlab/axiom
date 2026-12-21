# Reverse substitution for contract 3 class B (M-03 step 1): drop the capability argument that this
# step adds at call sites of the 44 gated ERStorage write methods. This is the only notation this step
# introduces in test files; nothing else is rewritten. Usage: python3 -I 05-reverse.py FILE...
import re, sys
for p in sys.argv[1:]:
    s = open(p).read()
    t = re.sub(r'@kernel\.Cap::mint\(\),\s*', '', s)
    t = re.sub(r'@kernel\.Cap::mint\(\)', '', t)
    if t != s:
        open(p, 'w').write(t)
