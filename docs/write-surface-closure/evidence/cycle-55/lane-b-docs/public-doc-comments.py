"""Lists the doc comments of public declarations outside tests: file:line name: text.

    python3 public-doc-comments.py [part of a path]...   (in the root of the repository)
"""
import glob,re,sys
tot=0
for f in sorted(glob.glob('src/*.mbt')+glob.glob('src/*/*.mbt')):
    if 'test' in f or 'write_model_prototype' in f: continue
    if len(sys.argv)>1 and not any(a in f for a in sys.argv[1:]): continue
    L=open(f).read().split('\n'); doc=[]; start=0
    for i,l in enumerate(L):
        if l.strip()=='///|': doc=[];continue
        if l.strip().startswith('///'):
            if not doc: start=i+1
            doc.append(l.strip()[3:].strip()); continue
        if l.startswith('#'): continue
        if doc:
            # attached
            if re.match(r'(pub|fn |async|  )',l) and (l.startswith('pub') or l.startswith('  ')):
                m=re.search(r'(?:fn(?:\[.*?\])?|struct|enum|trait|let|suberror|type) ([\w:]+)',l)
                nm=m.group(1) if m else l.strip()[:50]
                print(f"{f}:{start} {nm}: {' '.join(doc)}")
            doc=[]
