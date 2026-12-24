exec(open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/classify.py').read().replace("if __name__=='__main__':","if False:"))
fin=[e for e in out if e['sABC'] and not e['late']]
for e in fin:
    r=reach(e['own']); print(e['id'],len(r),'in S_C-up' , sorted(name.get(k,k) for k in r if k in UP['ABC'])[:3],'| ctx methods', sorted(name.get(k,k) for k in r if name.get(k,'').startswith('ComputationContext::'))[:3], 'handed',e['handed'])
