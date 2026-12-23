# 用途：未裁的行按批分开。输入 unadjudicated.py 的输出与 batches.tsv（第 54 圈 lane-a）。用法：python3 -B docs/write-surface-closure/evidence/cycle-55/review-c55/03-left.py <03-unadjudicated.py 的完整输出> <batches.tsv>
import sys,re
left=set()
for l in open(sys.argv[1]):
    if l.startswith('left of'): left|=set(l.split(':',1)[1].split())
left|={'SC-018','SC-019'}   # 已写裁定、未锁定
seen=set()
for l in open(sys.argv[2],encoding='utf-8').read().split('\n')[1:]:
    if l.count("\t")<6: continue
    c=l.split('\t'); ids=c[6].split(); k=[i for i in ids if i in left]; seen|=set(ids)
    print(f'{c[0].split()[0]}\t{c[2]}\trows {len(ids)}\test {c[4]}\tleft {len(k)}\tafter {c[5]}\t{" ".join(k) if c[0].split()[0]!="A3" else ""}')
r=sorted(left-seen); print('not in batches.tsv',len(r),' '.join(r)); print('left in all',len(left))
