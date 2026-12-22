import sys; ids=sys.argv[1:]; exec(open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/classify.py').read().replace("if __name__=='__main__':","if False:"))
E2={e['id']:e for e in out}
for i in ids:
    for k in E2[i]['own']:
        p,n=k.split(':'); L=open(p,encoding='utf-8').read().split('\n'); n=int(n); j=n
        while j<len(L) and not L[j].startswith('///|'): j+=1
        print(f'=== {i} {name[k]} {k} lines {j-n}'); print('\n'.join(L[n-1:j])[:int(1e9)] if j-n<=70 else '\n'.join(L[n-1:n+22])+'\n   ...')
