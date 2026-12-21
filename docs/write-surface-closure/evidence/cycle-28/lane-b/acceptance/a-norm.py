# acceptor's own normalisation (contract 3 class B rules 1, 2, then drop capability params); independent of carry.py
import os, re, sys
root = sys.argv[1]
for dp, dn, fn in os.walk(os.path.join(root, 'src')):
    if '/src/internal' in dp + '/': 
        continue
    for f in fn:
        p = os.path.join(dp, f)
        if os.path.islink(p): continue
        s = open(p, encoding='utf-8').read() if f.endswith(('.mbt', '.mbti')) else None
        if s is None: continue
        t = s
        if f.endswith('.mbt'):
            t = re.sub(r'\.storage\(\s*@kernel\.Cap::mint\(\)\s*,?\s*\)', '.storage', t)
            t = re.sub(r'@kernel\.Cap::mint\(\)\s*,?\s*', '', t)
            t = re.sub(r'_cap\s*:\s*@kernel\.Cap\s*,?\s*', '', t)
            t = re.sub(r',\s*\)', ')', t) if False else t
        else:
            t = re.sub(r'@kernel\.Cap\s*,\s*', '', t)
            t = re.sub(r',\s*@kernel\.Cap\b', '', t)
            t = re.sub(r'\(\s*@kernel\.Cap\s*\)', '()', t)
        if t != s: open(p, 'w', encoding='utf-8').write(t)
