exec(open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/classify.py').read().replace("if __name__=='__main__':","if False:"))
def body(k):
    p,n=k.split(':'); L=open(p,encoding='utf-8').read().split('\n'); i=int(n)-1; j=i
    while j<len(L) and not L[j].startswith('///|'): j+=1
    return '\n'.join(l for l in L[i:j] if not l.strip().startswith('//'))
print('EXCLUDED sinks:',sorted(name.get(k,k) for k in excl))
for e in out:
    x=reach(e['own'],stops)&excl
    if e['sABC'] and x: print('  hits EXCLUDED',e['id'],sorted(name[k] for k in x)[:4])
fin=[e for e in out if e['wABC'] and not e['late']]
lit=re.compile(r'"([^"\\\n]*)"'); W=lambda t:{w for s in lit.findall(t) for w in re.findall(r'_?[A-Za-z_]{4,}',s) if '_' in w}
sch=set()
for k in tiers['ABC']: sch|=W(body(k))
print('words with underscore in S literals:',len(sch))
for e in fin:
    t='\n'.join(body(k) for k in reach(e['own'])); c=set(re.findall(r'\b([a-z_]+_(?:table_name|key|prefix)[a-z_]*)\b',t))
    print(e['id'],'tables',sorted(set(re.findall(r'\b([a-z_]*table_name)\b',t)))[:5],'| trigger-key words',sorted(w for w in set(re.findall(r'"([a-z_]*(?:key|host|trigger|spec|state)[a-z_]*)"',t)))[:9],'| shared lits',sorted(W(t)&sch)[:6],'| __axiom_','__axiom_' in t)
