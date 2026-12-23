# 第 55 圈 D 路提案：M-04 第 (8) 步 A4b，返工 4 行，交验 16 行

各行的归类与依据在 `population.md` 里，本文件不写。`rows.md` 写着归类，`checks.txt` 与生成器输入 `c55-a4b.py` 也看得出来：验收者先自己裁定再打开这三份。

## 1. 范围

- 第一个提交 `57d7466c`：TR-038 补一句，TR-016 删三处，AD-006、AD-007 各删一处。`rework-diff.txt` 是逐字的差异；它把 TR-016 的第三处对齐成错开几个字的一段，删去的是同一处。
- 交验 16 行，12 个判断（到上限）：TR-013、TR-127、HX-092、HX-094、HX-095、HX-096、HX-097、HX-089、HX-090、HX-091、OV-011、OV-012、OV-014、OV-015、OV-016、OV-018。孪生四对：HX-094 与 HX-090，HX-095 与 HX-091，HX-097 与 HX-089，OV-015 与 OV-016。
- **下一步从 OV-005 起**，它是派发次序里余下的一行。它要用的位置：`apply_computation_output` 的一支（`src/runtime/scheduler.mbt:1560`），`tell_async_scheduled`（`:1519`），不经输出变体的 `IncrementalPlan::Async` 一支（`:2217`），迁移的一支（`src/migration/recompute_executor.mbt:2689`）。探针 zg3 已走到第一支。
- 源码：`b6663a91`，工作区的 `src/` 与它相同。没有改 `src/` 与测试。

## 2. 查出的问题

**异步任务的结果给 `_isDeleted_` 真值，只写这一列，不删行**（产品缺陷，不是写面；主 agent 已登记为 OOS-60）。探针 zg5：同一个定义当场给出结果时行被删，经任务应用时行还在。位置 `src/async_computations/handle.mbt:250`、`:268`；调度器的对应处理在 `src/runtime/scheduler.mbt:1442`。

没有查出「应当关闭」的行。

**附录 H 的裁定步**：16 行里 TR-127、HX-089、HX-090、HX-091 仍是「M-04 末」，因为它们在 `disposition.py` 的显式清单里，与 TR-006 同一情形（N-228 (4)）。本步没有改生成器；后三行所等的写方法各行都已裁定。请与 TR-006 一起在最后的 M4 一步处理，TR-127 等 TR-167。

## 3. 设计与账本已点名的行

- TR-127：设计契约 1 C 类「裁定步」的转发行一条。
- HX 各行：契约 1 C 类「只交出句柄」与「前提随结论」的句柄行一款；同形的已接受行 HX-088。
- OV 各行：D-13；N-201 (2) 点名改为删除的三行不在本批。

## 4. 请验收者单独看的行

- **TR-127**：设计把它列为转发行，要求引被转发行的归类；TR-167 还没有裁定，没有归类可引。依据照入口行（TR-128）的写法。若认为要等 TR-167，只撤这一行。
- HX-092：清理的回调另外收到事务连接，那是 HX-002 的交出位置。
- 合入时要重核哪些行，见 `rows.md` 末尾（写着归类，裁完再看）。

## 5. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 第一个提交的差异 | 在 `57d7466c` 的检出上 `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a4b/rowdiff.py 37b36095` | 4 行，字与验收记录相同 |
| 恰好变本步的行、归类取值合法、位置都对得上 `b6663a91`、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a4b/check.py 57d7466c TR-013,TR-127,HX-092,HX-094,HX-095,HX-096,HX-097,HX-089,HX-090,HX-091,OV-011,OV-012,OV-014,OV-015,OV-016,OV-018` | 16 行、255 个位置、错误 0 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 错误 0 |
| 契约 1 B (3) | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py` | 退出 0 |
| 依据用的事实 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-a4b/facts.sh b6663a91` | `facts.txt` |
| 探针 | `probe.txt` 第一行所写的命令，在自己的克隆里 | `probe.txt`：native、SQLite，5 个通过 |

`population.md` 里另有随之变的计数、第 6 节的一组与附录 H 的同样各行，`check.py` 逐行打印前两种。

## 6. 没有验证的

- 探针只在 native 与 SQLite 上跑，没有跑 js 与 PostgreSQL，也没有跑既有测试。应用结果时 PostgreSQL 多一条加锁的读，只读了码。
- 探针没有走到：目标是几列的定义、目标在关系上的一列、超限的大对象列、过期的任务（同一新鲜度键下有更新的一行）。
- 各引擎与 worker 的句柄行没有新写探针，用的是读码与已接受各行的裁定。
- 依据引用而还没有归类的行：TR-124、TR-126、TR-167、OV-005。
