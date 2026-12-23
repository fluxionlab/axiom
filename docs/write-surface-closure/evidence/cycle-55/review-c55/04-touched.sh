# 用途：已裁各批的依据引到的声明，在另一个提交上文字已变的有几个、涉及哪些行。用法（在 63de652e 的克隆根上）：bash 04-touched.sh <commit>
D=docs/write-surface-closure/evidence/cycle-6/derive/classified.d
for b in c54-calibration c55-a1 c54-a2 c55-a4a c55-a6a c55-a5a c55-a7a; do
  python3 -B docs/write-surface-closure/evidence/cycle-55/lane-a/cited_decls.py $D/$b.py $1 | python3 -c '
import sys
b=sys.argv[1]; r=set(); d=0; n="?"
for l in sys.stdin:
    if l.startswith("CHANGED"): d+=1; r|=set(l.rstrip("\n").split("\t")[-1].split(","))
    if l.startswith("# batch"): n=l.split("rows ")[1].split(",")[0]
print(b, "rows", n, "changed declarations", d, "rows citing them", len(r), " ".join(sorted(r)))' $b
done
