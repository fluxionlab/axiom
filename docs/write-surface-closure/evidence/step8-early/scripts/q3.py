import sys; sys.argv=['x']; exec(open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/classify.py').read().replace("if __name__=='__main__':","if False:"))
T='ABC'
print('strict pass (own edges):',sum(e['s'+T] for e in out),'| P1 write below:',sum(e['s'+T] and bool(e['p1w']) for e in out),'| hands ctx:',sum(e['s'+T] and e['ctx5'] for e in out),'| P1-reached:',sum(e['s'+T] and e['p1entry'] for e in out))
for e in out:
    if e['h'+T]:
        print(e['id'],e['cls'],e['rule'],[name[k] for k in e['own']][:2],'p1w=',e['p1w'][:4],'reached' if e['p1entry'] else '','handed',e['handed'],'n_cited',len(e['cited']))
