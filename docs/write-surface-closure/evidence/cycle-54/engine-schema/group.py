import sys
rows={}
for l in open(sys.argv[1],encoding='utf-8'):
    if l.startswith('ES|'):
        _,item,db,eng,rest=l.rstrip('\n').split('|',4)
        rows.setdefault((item,{'sqlite':0,'pg':1}[db],eng),[]).append(rest)
for k in sorted(rows):
    print('== %s | %s | %s'%(k[0],['sqlite','pg'][k[1]],k[2]))
    for r in rows[k]: print(r)
