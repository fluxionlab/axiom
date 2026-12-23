# 用途：把被推翻的话从首次交验的依据里只删不改，打印删后的整段，供逐行读判：剩下的话是否仍为真、是否仍写全「写哪些表与列、哪种变更、每一样由谁选定、为什么属于这一类」。
# 每一处删除的文字必须恰好出现一次，否则报错。只读 git 对象。用法（仓库根）：python3 -B docs/write-surface-closure/evidence/cycle-55/review-c55/02-delete.py
import subprocess
W='docs/write-surface-closure/population.md'
OOS18='往事件数组里追加（OOS-18）或'
T=[('8433c028','TR-017','A2 卡 1、4',['给第一阶段暂存的每个命令','宿主行被删或离开进行中状态时','它的',OOS18]),
('8433c028','TR-022','A2 卡 4',['只有：|有：']),
('8433c028','TR-026','A2 卡 1、4',['对提交的每个事件与每条发件箱声明（`:2036`）逐一比对，合上的',OOS18]),
('8433c028','TR-028','A2 卡 1、4',['，每次调用只发一条','其余只影响|其余影响','主题清单在调用之后还能被调用方改动是 OOS-39，只影响选中哪些行。','本行在哪一种上都只发上面这一条语句，']),
('8433c028','TR-029','A2 卡 4',['，每次调用只发一条','其余只影响|其余影响']),
('8433c028','TR-037','A2 卡 1、4',['宿主实体合上的，',OOS18]),
('8433c028','TR-041','A2 卡 3、4',['，其余三列写空','，只让已有的一行不再触发']),
('64ee7bfc','SC-002','A5a 卡 2',['迁移也运行 `resolve_schema_handles` 交回的 handle，上下文的属主取法相同（`src/migration/keyset_batch.mbt:1586`、`:1682`，`src/migration/recompute_executor.mbt:4066`）；按输出写目标时，属主取自 schema 的绑定（`src/migration/computation_writes.mbt:5`）。']),
('64ee7bfc','SC-004','A5a 卡 2',['迁移也运行 `resolve_schema_handles` 交回的 handle，上下文的属主取法相同（`src/migration/keyset_batch.mbt:1586`、`:1682`，`src/migration/recompute_executor.mbt:4066`）；按输出写目标时，属主取自 schema 的绑定（`src/migration/computation_writes.mbt:5`）。']),
('0815036c','SC-027','A7a 卡 1',['，只读 handle 报的目标或数组的长度']),
('5748d9df','SC-018','A7a 卡 3（续验）',['，所以这类参数只在属主的目标与这个计算自己的内部状态、计时器之内，决定写哪一列、给什么值']),
('5748d9df','SC-019','A7a 卡 3（续验）',['，所以这类参数只在属主的目标与这个计算自己的内部状态、计时器之内，决定写哪一列、给什么值'])]
C={}
for rev,i,card,cuts in T:
    if rev not in C: C[rev]=subprocess.run(['git','show',f'{rev}:{W}'],capture_output=True,text=True,check=True).stdout.split('\n')
    l=[x for x in C[rev] if x.startswith(f'| {i} |')]; assert len(l)==1
    b=l[0]; b=b[b.rfind('裁定：第 '):].rstrip('| ')
    n=len(b)
    for c in cuts:
        old,_,new=c.partition('|'); assert b.count(old)==1,(i,old,b.count(old)); b=b.replace(old,new)
    print(f'## {i}（{card}，{rev}）：{n} 字，删 {n-len(b)} 字，{len(cuts)} 处\n\n{b}\n')
