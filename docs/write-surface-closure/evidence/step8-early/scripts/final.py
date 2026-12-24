import collections
exec(open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/classify.py').read().replace("if __name__=='__main__':","if False:"))
def tab(es): return dict(collections.Counter((e['cls'],e['rule']) for e in es))
for w,n in (('w','BROAD'),('s','STRICT')):
    es=[e for e in out if e[w+'ABC']]
    print(n,len(es),tab(es))
    print('  late reasons',dict(collections.Counter(r for e in es for r in e['late'])),'any late',sum(bool(e['late']) for e in es))
    fin=[e for e in es if not e['late']]; print('  left',len(fin),' '.join(e['id'] for e in fin))
for t in ('A','AB','ABC'):
    print(t,'broad-late',sum(e['w'+t] and not e['late'] for e in out),'strict-late',sum(e['s'+t] and not e['late'] for e in out))
print('AB not ABC strict, no late:',[e['id'] for e in out if e['sAB'] and not e['sABC'] and not e['late']])
print('late over all rows:',dict(collections.Counter(r for e in out for r in e['late'])),sum(bool(e['late']) for e in out), 'non-gated',sum(bool(e['late']) and e['late']!=['gated'] and 'gated' not in e['late'] for e in out))
with open(X+'/rows.tsv','w') as o:
    o.write('id\tclass\trule\town\tbroadA\tbroadAB\tbroadABC\tstrictA\tstrictAB\tstrictABC\tlate\twhy_not_broad(ABC)\tP1_writes\n')
    for e in out: o.write('\t'.join([e['id'],e['cls'],e['rule'],','.join(name[k] for k in e['own']),*[str(int(e[w+t])) for w in 'ws' for t in ('A','AB','ABC')],','.join(e['late']),','.join(e['whyABC']),','.join(e['p1w'])])+'\n')
