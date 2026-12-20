import sys,collections
D=sys.argv[1]; root=sys.argv[2]
edges=collections.defaultdict(set); vis={}; name={}
for l in open(D+'/all-edges2.tsv'):
    f=l.rstrip('\n').split('\t')
    callee,cname,caller,crname,v=f[0],f[1],f[2],f[3],f[4]
    edges[callee].add(caller); vis[caller]=v; name[caller]=crname; name.setdefault(callee,cname)
seeds=[]
for l in open(D+'/all-seeds.tsv'):
    p,ln,n=l.rstrip('\n').split('\t'); k=p+':'+ln; seeds.append(k); name.setdefault(k,n)
    if k not in vis:
        src=open(root+'/'+p).read().split('\n')[int(ln)-1]
        vis[k]='pub' if src.lstrip().startswith('pub') else 'priv'
# full closure
full=set(); st=list(seeds); seen=set(seeds)
while st:
    x=st.pop()
    for c in edges.get(x,()):
        if c not in seen: seen.add(c); st.append(c)
fullpub={x for x in seen if vis.get(x)=='pub'}
# stop at first public
stop=set(); st=list(seeds); seen2=set(seeds)
while st:
    x=st.pop()
    if vis.get(x)=='pub': stop.add(x); continue
    for c in edges.get(x,()):
        if c not in seen2: seen2.add(c); st.append(c)
print('nodes',len(seen),'fullpub',len(fullpub),'stop',len(stop))
for x in sorted(fullpub-stop): print('DROPPED\t'+x+'\t'+name.get(x,''))
