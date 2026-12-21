import re,sys
lines=open(sys.argv[1]).read().splitlines()
pop=open('docs/write-surface-closure/population.md').read()+open('docs/write-surface-closure/population-additions.md').read()
rows=[l for l in pop.splitlines() if l.startswith('| ')]
syms={}
for r in rows:
    c=[x.strip() for x in r.split('|')]
    if len(c)>4 and re.match(r'[A-Z]{2}-\d+',c[1]):
        m=re.match(r'`([^`]+)`',c[3]) if c[3].startswith('`') else None
        if m: syms.setdefault(m.group(1),[]).append(c[1])
        else:
            m=re.match(r'`([^`]+)`',c[4]) if c[4].startswith('`') else None
            if m: syms.setdefault(m.group(1),[]).append(c[1])
miss=[];hit=[]
for l in lines:
    s=l[1:]
    m=re.match(r'pub (?:async )?fn(?:\[[^\]]*\])? ([A-Za-z_][\w:]*)\(',s)
    if m: name=m.group(1)
    else:
        m=re.match(r'pub using @\w+ \{(?:type |trait )?(\w+)\}',s)
        if m: name=m.group(1)
        else:
            m=re.match(r'pub(?:\([^)]*\))? (?:suberror|struct|enum|type|trait) (\w+)',s)
            name=m.group(1) if m else None
    if name in syms: hit.append((name,syms[name]))
    else: miss.append((name,s))
print('newpub',len(lines),'hit',len(hit),'missing',len(miss))
for m in miss: print('MISSING',m)
for h in hit:
    if not h[0].startswith('ERStorage::') or 'blob' in h[0] or 'read' in h[0]: print('HIT',h)
