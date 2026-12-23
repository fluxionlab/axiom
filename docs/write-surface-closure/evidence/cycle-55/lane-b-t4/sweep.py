# Lists every sentence of two kinds in the two population files.
#   usage: python3 -B sweep.py BASE LANE_C LANE_D      (commits; run at the root of the worktree)
# The text read is that of BASE; a row that differs between a lane and its merge base with BASE is read from the lane instead, and marked @c or @d.
# A sentence ends at 。 or ；, or at the edge of a cell. The same sentence in several rows is printed once, with the rows.
#   kind 1: something cannot be called, reached, obtained or built, or has no call
#   kind 2: the id of a host
# It only lists; which sentences hold is written in proposal.md.
import re,subprocess,sys
KIND={1:r'调不到|到不了|拿不到|够不到|碰不到|取不到|取不出|得不到|得不出|造不出|铸不出|导入不了|调用不到|不可调用|不可导入|无法调|'
        r'不能(直接|自己)?(调|构造|取得|得到|拿到|到达|给它换)|不可写|没有(它的|对它的)?调用|没有[^。；|]{0,14}(调用方|调用处|调用点|的调用)|'
        r'没有交给应用|不调用|只剩|应用只有|没有别的(路|入口|途径)|只能经',
      2:r'宿主[^。；|，、]{0,8} ?id|host_id|host_record_id'}
P='docs/write-surface-closure/population'
def git(*a): return subprocess.run(['git',*a],capture_output=True,text=True,check=True).stdout
def read(ref):
    out=[]
    for s in ('.md','-additions.md'):
        out+=[(s,l) for l in git('show',f'{ref}:{P}{s}').split('\n')]
    return out
def rows(ref): return {(s,l.split('|')[1].strip()):l for s,l in read(ref) if l.startswith('| ')}
base,lanes=sys.argv[1],dict(zip('cd',sys.argv[2:]))
other,extra={},[]
own=rows(base)
for n,ref in lanes.items():
    was,now=rows(git('merge-base',ref,base).strip()),rows(ref)
    for k,l in now.items():
        if was.get(k)!=l:
            if k in own: other.setdefault(k,[]).append((n,l))
            else: extra.append((n,k,l))
lines=[]
for s,l in read(base):
    k=(s,l.split('|')[1].strip()) if l.startswith('| ') else None
    if k in other: lines+=[(s,k[1]+'@'+n,x) for n,x in other[k]]
    else: lines.append((s,k[1] if k else '(text)',l))
lines+=[(k[0],k[1]+'@'+n,l) for n,k,l in extra]
for kind,pat in KIND.items():
    seen={}
    for s,rid,l in lines:
        for t in re.split(r'(?<=[。；])|(?<!\\)\|',l):
            if re.search(pat,t): seen.setdefault(t.strip(),[]).append(rid)
    print(f'## kind {kind}: {sum(map(len,seen.values()))} sentences, {len(seen)} different')
    for i,(t,r) in enumerate(seen.items(),1): print(f'{kind}.{i} [{len(r)}] {" ".join(r)} :: {t}')
