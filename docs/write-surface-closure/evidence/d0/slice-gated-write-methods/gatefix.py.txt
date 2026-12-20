import re,subprocess,sys,time
names=sys.argv[1].split(',')
call=re.compile(r'\.(%s)\('%'|'.join(names))
ansi=re.compile(r'\x1b\[[0-9;]*m')
total=0; t0=time.time()
for it in range(1,40):
    out=subprocess.run(['moon','check','--target','native'],capture_output=True,text=True); out=ansi.sub('',out.stdout+out.stderr)
    out2=out
    locs=re.findall(r'╭─\[ (\S+?):(\d+):(\d+) \]',out2)
    errs=len(re.findall(r'(?m)^Error: \[',out2))
    if errs==0:
        print(f'iteration {it}: 0 errors; done; {total} call sites patched; {time.time()-t0:.0f}s'); break
    # only locations that belong to an Error block
    blocks=re.split(r'(?m)^(?=Error: \[|Warning: \[)',out2)
    targets=set()
    for b in blocks:
        if not b.startswith('Error: ['): continue
        m=re.search(r'╭─\[ (\S+?):(\d+):(\d+) \]',b)
        if m: targets.add((m.group(1),int(m.group(2)),int(m.group(3))))
    patched=0; unp=[]
    byfile={}
    for f,l,c in targets: byfile.setdefault(f,[]).append((l,c))
    for f,lcs in byfile.items():
        lines=open(f).read().split('\n')
        for l,c in sorted(lcs,reverse=True):
            done=False
            for k in range(l-1,min(l+7,len(lines))):
                start=c-1 if k==l-1 else 0
                m=call.search(lines[k],start)
                if m:
                    rest=lines[k][m.end():]
                    if rest.startswith('@kernel.Cap::mint()'): done=True; break
                    sep='' if rest.startswith(')') else (', ' if rest.strip() else '')
                    ins='@kernel.Cap::mint()'+(sep if rest.strip() else ',')
                    lines[k]=lines[k][:m.end()]+ins+rest
                    patched+=1; done=True; break
            if not done: unp.append((f.split('axiom/')[-1],l,c))
        open(f,'w').write('\n'.join(lines))
    total+=patched
    print(f'iteration {it}: {errs} errors, patched {patched}, unmatched {len(unp)} {unp[:4]}')
    if patched==0:
        print(out2[:3000]); break
