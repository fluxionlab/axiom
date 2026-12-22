import json,re,csv
exec(open('pop/units.py').read().split("for k,v in sorted(U.items())")[0])
mine={(p,n[:60]):len(v) for (p,l,n),v in U.items()}
W={}
for r in csv.DictReader(open('head/docs/write-surface-closure/evidence/cycle-53/lane-b-m06/m06/units-0ce7c06/units.tsv'),delimiter='\t'):
    W[(r['path'],r['unit'][:60])]=int(r['BTS'])+int(r['STX'])+int(r['TAC'])
print('mine only',{k for k in mine if k not in W}); print('worker only',{k for k in W if k not in mine}); print('count differs',[(k,mine[k],W[k]) for k in mine if k in W and mine[k]!=W[k]]); print(len(mine),len(W),sum(mine.values()),sum(W.values()))
T=open('head/docs/write-surface-closure/test-changes.md').read()
rows=[l.split('|') for l in T.split('\n') if re.match(r'^\| M6-\d+ \| `src',l) and len(l.split('|'))==12]
print('table rows',len(rows),'open',sum(not r[10].strip().startswith('第') for r in rows))
print('units in table not in tsv',[r[2:4] for r in rows if (r[2].strip(' `'),r[3].strip(' `')[:60]) not in W])
