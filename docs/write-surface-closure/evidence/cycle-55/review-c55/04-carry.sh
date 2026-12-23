#!/usr/bin/env bash
# 用途：已裁的行在后面的代码合入之后，有多少照契约的沿用判定要重裁。只在一次性克隆里做，不写本仓库。
# 用法（仓库根）：bash 04-carry.sh <暂存目录>
# 四个目标：基准 8efac751；lane-a 与 lane-b 顶端的试合并；试合并上套对应表一步的试改；只在 8efac751 上套试改。
# 每个目标比两遍：照现有的还原规则；再加一条，把 `.table_map(@kernel.Cap::mint())` 还原成改动之前的读法。
set -euo pipefail
W=$(mkdir -p "$1" && cd "$1" && pwd); LA=c94353bf; LB=2a9ca1b1; POP=63de652e
git clone -q -s . "$W/clone"; cd "$W/clone"
git config user.name x; git config user.email x@localhost; git checkout -q $POP
X=docs/write-surface-closure/evidence
tree=$(git merge-tree --write-tree $LA $LB | head -1) || true
if git grep -q '^<<<<<<< ' "$tree" -- src; then echo "src/ 有冲突"; exit 1; fi
M=$(git commit-tree "$tree" -p $LA -p $LB -m merge)
B=$(git rev-parse 8efac751)
trial() { git checkout -q "$1"; git show $POP:$X/cycle-55/lane-c-survey/trial-table-map.py > "$W/t.py"; python3 -B "$W/t.py" > /dev/null; git add -A src; git commit -qm trial; git rev-parse HEAD; }
MT=$(trial "$M"); BT=$(trial "$B"); git checkout -q $POP
D=$X/cycle-6/derive/classified.d
ROWS=$(cd $D && cat c54-calibration.py c55-a1.py c54-a2.py c55-a4a.py c55-a6a.py c55-a5a.py c55-a7a.py | grep -oE "^    '(TR|HX|SC|OV|AD)-[0-9]+': \(" | grep -oE '[A-Z]+-[0-9]+' | sort -u | paste -sd, -)
seg() { python3 -B $X/cycle-54/lane-a/population/carry_segments.py "$1" $X/cycle-34/bases.tsv "$2" "$W/w$3" ${4:-} | awk -F'\t' '$2=="重裁"{print $1}' | sort; }
echo "已裁 $(echo "$ROWS" | tr ',' '\n' | wc -l | tr -d ' ') 行"
for mode in 1 2; do
  [ $mode = 2 ] && { python3 - <<'P'
p='docs/write-surface-closure/evidence/cycle-29/carry.py'; t=open(p,encoding='utf-8').read()
a="    return re.sub(r'@kernel\\.Cap::mint\\(\\)', '', s)\n"; assert t.count(a)==1
open(p,'w',encoding='utf-8').write(t.replace(a,"    s = re.sub(r'@kernel\\.Cap::mint\\(\\)', '', s)\n    return re.sub(r'\\.table_map\\(\\s*\\)', '.table_map', s)\n"))
P
  echo "== 另把 table_map 的访问器还原"; } || echo "== 现有的还原规则"
  for x in B M MT BT; do seg HEAD "${!x}" "$mode$x" "$ROWS" > "$W/$x"; done
  echo "基准 $(wc -l < "$W/B")；两路合入 $(wc -l < "$W/M")；再加对应表一步 $(wc -l < "$W/MT")；只有对应表一步，比基准多 $(comm -13 "$W/B" "$W/BT" | wc -l)"
done
echo "两路合入要重裁的：$(paste -sd' ' "$W/M")"
echo "第 (8) 步之前锁定、要重裁的：4219524 上 $(seg 5e219b3 4219524 o1 | wc -l)，两路合入 $(seg 5e219b3 "$M" o2 | wc -l)"
