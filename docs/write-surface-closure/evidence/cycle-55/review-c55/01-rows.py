# 用途：对每一批，比较首次交验与返工后的提交，列出归类、处置、裁定步、前提有没有变，哪些句子去掉、哪些句子加上，以及本次所写依据的字数。
# 只读 git 对象，不写仓库。用法（仓库根）：python3 -B docs/write-surface-closure/evidence/cycle-55/review-c55/01-rows.py [-v]
import re, subprocess, sys, statistics as st
W='docs/write-surface-closure/population.md'
B=[('A0','c54','5e219b3','d67ace4','c80f2f9'),('A1','c55','4219524b','6f1be568','1031863b'),('A2','c55','75ca85c1','8433c028','814ffd28'),
   ('A4a','c55','cf0d0fb2','9c617bfa','f3ce736c'),('A6a','c55','1b0c51a4','168c6b7a','04575e90'),('A5a','c55','8f2cb097','64ee7bfc','ce4b69a9'),('A7a','c55','dfa32b9e','0815036c','5748d9df')]
def split(l):
    return [c.strip() for c in re.split(r'(?<!\\)\|', l)[1:-1]]
def pop(rev):
    t=subprocess.run(['git','show',f'{rev}:{W}'],capture_output=True,text=True,check=True).stdout
    r,h={},{}
    for l in t.split('\n'):
        if re.match(r'^\| (TR|HX|SC|OV|AD|SW|SN)-\d+ ',l):
            x=split(l); r[x[0]]=x
        elif re.match(r'^\| `(TR|HX|SC|OV|AD|SW|SN)-\d+` \|',l):
            x=split(l); h[x[0].strip('`')]=x
    return r,h
def cur(b):   # 本次裁定所写的一段
    i=b.rfind('裁定：第 '); return b[i:] if i>=0 else b
def sents(b): return [s for s in re.split(r'(?<=[。；])',cur(b)) if s.strip()]
for n,c,s,f,e in B:
    (r0,h0),(r1,h1),(r2,h2)=pop(s),pop(f),pop(e)
    ch=[i for i in r1 if r1[i]!=r0.get(i)]
    ln=[len(cur(r1[i][6])) for i in ch]
    print(f'== {n} {f} -> {e}: 首次交验改动 {len(ch)} 行；本次所写依据字数 中位 {int(st.median(ln))} 最长 {max(ln)} 合计 {sum(ln)}')
    print('  归类:',dict((k,sum(1 for i in ch if r1[i][5]==k)) for k in sorted({r1[i][5] for i in ch})))
    for i in sorted(set(r1)|set(r2)):
        if r1[i]==r2.get(i) and h1.get(i,[])[2:6]==h2.get(i,[])[2:6]: continue
        a,b=sents(r1[i][6]),sents(r2[i][6])
        print(f'  {i}: 归类 {"不变" if r1[i][5]==r2[i][5] else r1[i][5]+" -> "+r2[i][5]}；附录 H {"不变" if h1.get(i,[])[1:6]==h2.get(i,[])[1:6] else str(h1.get(i,[])[1:6])+" -> "+str(h2.get(i,[])[1:6])}')
        if '-v' in sys.argv:
            for x in a:
                if x not in b: print('     - '+x.strip())
            for x in b:
                if x not in a: print('     + '+x.strip())
