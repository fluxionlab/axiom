# usage: python3 -I faultfiles.py <clone> <period>...   One test file at a time, SQLite only (no PostgreSQL answers at the address given).
import glob,os,re,signal,subprocess,sys,collections,time
root=sys.argv[1]; os.chdir(root)
env=dict(os.environ,AXIOM_PG_HOST='127.0.0.1',AXIOM_PG_PORT='1',AXIOM_PG_USER='x',AXIOM_PG_PASSWORD='x',AXIOM_PG_DB='x',AXIOM_PG_URL='postgresql://x:x@127.0.0.1:1/x')
files=sorted(f for p in ('src','src/runtime','src/computations','src/async_computations','src/migration','src/storage') for f in glob.glob(p+'/*test.mbt'))
for per in sys.argv[2:]:
    env['AX_EVERY']=per; faults=0; stuck=[]; c=collections.Counter(); where=collections.defaultdict(set); t0=time.time()
    for f in files:
        p=subprocess.Popen(['moon','test','--target','native',f],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL,env=env,start_new_session=True)
        try: out=p.communicate(timeout=25)[0]
        except subprocess.TimeoutExpired:
            os.killpg(p.pid,signal.SIGKILL); out=p.communicate()[0]; stuck.append(f)
        out=out.decode(errors='replace'); faults+=out.count('AXFAULT\n')
        for m in re.finditer(r'^AXCOMMIT (.*?)(?=^AX|^\[flux|^Total|\Z)',out,re.S|re.M):
            s=' '.join(m[1].split()); k=(s[:110], s[s.find('|| THEN'):][:420] if '|| THEN' in s else 'COMMIT at once'); c[k]+=1; where[k].add(os.path.basename(f))
    print(f'== every {per}: files {len(files)}, faults {faults}, commits after one {sum(c.values())}, stopped after 25 s {stuck}, {time.time()-t0:.0f} s',flush=True)
    for k,n in c.most_common(): print(n,sorted(where[k])[:4],k[0],'\n      ',k[1],flush=True)
