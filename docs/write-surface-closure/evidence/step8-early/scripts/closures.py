# in the bodies reachable from each candidate row: calls to a value (closure), which the static edges cannot follow
exec(open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/classify.py').read().replace("if __name__=='__main__':","if False:"))
def body(k):
    p,n=k.split(':'); L=open(p,encoding='utf-8').read().split('\n'); i=int(n)-1; j=i
    while j<len(L) and not L[j].startswith('///|'): j+=1
    return '\n'.join(l for l in L[i:j] if not l.strip().startswith('//'))
pat=re.compile(r'\((?:self|hook|entry|def|spec|[a-z_]+)\.[a-z_.]+\)\(')
short={n.split('::')[-1].strip() for n in BY}
fin=[e for e in out if e['sABC'] and not e['late']]
hits=collections.defaultdict(set)
for e in fin:
    for k in reach(e['own']):
        b=body(k)
        for m in pat.finditer(b): hits[(name[k],m.group(0))].add(e['id'])
        params=set(re.findall(r'\b([a-z_]+)~? *: *(?:async )?\(',b.split('{')[0]))|set(re.findall(r'Some\(([a-z_]+)\) *=>',b))
        for q in params:
            if re.search(r'(?<![\w.@:])'+q+r'\(',b) and q not in short: hits[(name[k],q+'(…)')].add(e['id'])
for (n,c),ids in sorted(hits.items()): print(n,'|',c,'|',len(ids),sorted(ids)[:8])
allp=[e for e in out if e['sABC']]
print('strict 173, own body calls a closure and passes ctx:',[e['id'] for e in allp if any(re.search(r'(?<![\w.@:])(?:resolver|[a-z_]+|\([a-z_.]+\))\((?:ctx|self)\b',body(k)) and re.search(r'(resolver|callback|cb|factory|builder|compute|handler)\((ctx|self)',body(k)) for k in e['own'])])
