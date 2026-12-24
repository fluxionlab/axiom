# The acceptor's own search. sys.argv[1] is a folder that holds pop-<x>.md and add-<x>.md, the two
# population files at x = b 9dbe33cd, c the tip of lane C, d the tip of lane D, bc and bd their merge
# bases with 9dbe33cd. Part 1 puts the three lanes together by row, part 2 searches it.
import re,sys
S=sys.argv[1]
def rows(f):
    d={}
    for l in open(f):
        m=re.match(r'\| ((?:HX|TR|SC|AD|OV|SW|TX|MW|MR|CT|[A-Z]{2,3})-\d+) \|',l)
        if m: d.setdefault(m[1],[]).append(l)
    return d
out={};src={}
for k in ('pop','add'):
    b=rows(f'{S}/{k}-b.md');out[k]=dict(b)
    for n in 'cd':
        cur=rows(f'{S}/{k}-{n}.md');base=rows(f'{S}/{k}-b{n}.md')
        for i,ls in cur.items():
            if ls!=base.get(i):
                if i in src: print('both',i)
                src[i]=n;out[k][i]=ls
for k in out:
    open(f'{S}/{k}-merged.md','w').write(''.join(''.join(v) for v in out[k].values()))
    print(k,len(out[k]))
from collections import Counter
print(Counter(src.values()))

from collections import OrderedDict
src=[]
for k in('pop','add'):
    for l in open(f'{S}/{k}-merged.md'): src.append((l.split('|')[1].strip(),l))
    # text outside the rows: C's and D's versions too
    seen=set()
    for n in 'bcd':
        for i,l in enumerate(open(f'{S}/{k}-{n}.md'),1):
            if not re.match(r'\| [A-Z]{2,3}-\d+ \|',l) and l not in seen: seen.add(l);src.append((f'{k}-{n}:{i}',l))
R=dict(
 reach=r'(调|到|拿|取|够|碰|触|摸|达|用|得|走|改|写|传|建|造|看|交|推|构|铸|选|设|进)不(到|了|出|着|成|动|进)|不能(直接|够|再|自己|经|调|到|拿|写|由|从|在)|无法|没有(办法|途径|路|入口|能力|别的路|公开|任何|调用|机会)|无从|不可(达|能|及|调)|够不着|不(会|可)?(交给|交出|给出|暴露|公开|经过|到达|调用|借出|提供|递给)|包外|只有内核|只能由|只由|能力(参数|标记)|铸造|应用[^，；。]{0,30}(不|没有|无)',
 host=r'(宿主|主语|host|分组|记录|行)[^，；。]{0,12}(id|标识|键)|(id|标识)[^，；。]{0,25}(由|取自|来自|是|归)|宿主[^，；。]{0,25}(由|取自|来自|交来|给)|resolve_target_ids|调度器[^，；。]{0,15}(给|定|选|交|传)|内核[^，；。]{0,12}(给|定|选|交来|传)')
for name,r in R.items():
    d=OrderedDict()
    for i,l in src:
        for s in re.split(r'。|；|<br>|\s\|\s',l):
            s=s.strip()
            if re.search(r,s): d.setdefault(s,[]).append(i)
    open(f'{S}/{name}.txt','w').write(''.join(f"[{','.join(dict.fromkeys(v))}] {s}\n" for s,v in d.items()))
    print(name,sum(map(len,d.values())),len(d))
seen=set(l.split('] ',1)[1] for n in('reach','host') for l in open(f'{S}/{n}.txt'))
d=OrderedDict()
for i,l in src:
    if ':' in i: pass
    for s in re.split(r'。|；|<br>|\s\|\s',l):
        s=s.strip()
        if s+'\n' in seen: continue
        if re.search(r'应用|钩子|回调|模块之外|包外|调用方|转给|转一道|上下文|外部',s) and re.search(r'只|仅|唯一|都不|没有|不带|不经|不再|拒绝|私有|限于|以外|之外|除|不(属|归|给|让|许|准|允)|未|才|隔|挡|避|绕|直接',s): d.setdefault(s,[]).append(i)
open(f'{S}/second.txt','w').write(''.join(f"[{','.join(dict.fromkeys(v))}] {s}\n" for s,v in d.items()))
print('second',sum(map(len,d.values())),len(d))
