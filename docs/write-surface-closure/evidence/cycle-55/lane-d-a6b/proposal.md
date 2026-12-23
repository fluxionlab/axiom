# 第 55 圈 D 路提案：M-04 第 (8) 步 A6b，返工与只删 4 行，交验 16 行

各行的归类与依据在两份人口文件里，本文件不写。`rows.md` 写着归类，`checks.txt`、`facts.txt` 第 9、11 节与生成器输入 `c55-a6b.py` 也看得出来：验收者先自己裁定再打开这几份。

## 1. 范围

- 第一个提交 `e22e087c`：TR-127 按卡片 1 改文字，OV-011、HX-089、HX-097 各删一处。`rework-diff.txt` 是逐字的差异；后两行里它把删去的一段对齐成错开一个反引号，删去的是同一处。
- 交验 16 行，10 个判断：`population.md` 的 OV-005、TR-093、HX-114、HX-115、TR-140、TR-141、TR-124、TR-125、TR-126，`population-additions.md` 的 HX-198 至 HX-202、HX-204、HX-206。孪生一对：HX-198 与 HX-199。TR-140、TR-141、TR-124 至 TR-126 由契约 1 B (3) 的命令判定，不计判断。
- **派发的行全部裁完**，没有留给下一步的；下一步从新派发的批次起。
- 附加文件的七行同时把「位置」一栏改到 `b6663a91`；HX-198 的「到达」一栏把「只比较两份 schema」改为「比较两份 schema，记下结果」，因为实现还把结果记在引擎里。
- 源码：`b6663a91`，工作区的 `src/` 与它相同。没有改 `src/` 与测试。

## 2. 查出的问题

没有查出「应当关闭」的行，也没有新的产品缺陷。

查过而排除的一处：迁移要删的空表，表名取自操作者的批准。核对要求它等于由存着的清单与现在的清单得出的那一张（`src/migration/diff_validation.mbt:1080`），操作者填不进别的表。

## 3. 设计与账本已点名的行

- TR-140、TR-141、TR-124 至 TR-126：D-04「立项时已知的成员」一句；附录 H 同样写着。
- OV-005：D-13；N-202 (2) 要求写上内核把带属主的上下文交给钩子的两处。派发里写的 `:1538` 与 `:2200`，在 `b6663a91` 上是 `src/runtime/scheduler.mbt:1561` 与 `:2220`，后一处不经输出变体。
- HX-114、HX-115：契约 1 C 类「只交出句柄」与「前提随结论」的句柄行一款；同形的已接受行 HX-092、HX-097。
- HX-198 至 HX-202、HX-204、HX-206：契约 1 B (5)；N-224 (2) 问的是能力铸造点的上溯到不到它们，都不到（`facts.txt` 第 8 节）。

- 写到哪张表的话，照设计的前提「物理名两两不同」读（OOS-24，N-230 (2)），各行里没有重复写；其中一种后果（实体名带影子表的前缀，SQLite 上整张表被迁移删掉）就在 TR-093 的途中，OOS-24 已写着。

## 4. 请验收者单独看的行

- **HX-204**：按名字追踪，它不到达汇点，上溯也不到它；它排进清单的请求随后由派发执行。契约 1 B (5) 的「不到达汇点集」在这里怎样读，请单独裁。
- **TR-093**：引到的声明最多。`reached.txt` 是按名字到达的上界，依据列的写按它逐处归组；没有列进依据的写位置，是同一组里的别的语句（例如运行记录的几条 `UPDATE`）。
- **HX-114、HX-115** 靠 TR-086、TR-087、TR-095、TR-096、TR-097 的结论，那五行的位置取自 `8efac751`。它们按位置引到的声明到 `b6663a91` 都没有变（`cited_since.txt`，带一个变过的声明作对照）；没有按位置引到的声明没有比对。
- 合入时要重核哪些行，见 `rows.md` 末尾（写着归类，裁完再看）。

## 5. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 第一个提交的差异 | 在 `e22e087c` 的检出上 `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a6b/rowdiff.py 49553b69` | 4 行，字与验收记录相同 |
| 恰好变本步的行、归类取值合法、位置都对得上 `b6663a91`、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a6b/check.py e22e087c OV-005,TR-093,HX-114,HX-115,HX-198,HX-199,HX-200,HX-201,HX-202,HX-204,HX-206,TR-140,TR-141,TR-124,TR-125,TR-126` | 16 行、143 个位置、错误 0 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 错误 0 |
| 契约 1 B (3) | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py` | 退出 0，五行都是 `ok` |
| 迁移按名字到达的写 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a6b/reached.py b6663a91` | `reached.txt` |
| HX-114、HX-115 所靠的五行 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a6b/cited_since.py` | `cited_since.txt`：变了的 0 |
| 能力铸造点的上溯 | `bash docs/write-surface-closure/evidence/cycle-38/lane-b/b7/trace.sh b6663a91 <目录> WORKTREE` | 125 个公开函数；没有人口行的 16 个是 N-223 登记的 |
| 依据用的其余事实 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-a6b/facts.sh b6663a91 <上一行的目录>` | `facts.txt` |
| 探针 zm1 | 在自己的克隆里 `probe.sh`，再 `probe_summary.py` | `probe.txt`：54 个既有测试逐个跑，都通过；`migrate` 被调用 897 次（含失败的与 `dry_run`），经 `execute` 发出的语句都落在依据列的几组里；对声明的表的 `INSERT`，迁移包里没有这种语句（抄表除外），来自计算经上下文的写与测试的处理器 |

`population.md` 里另有随之变的计数、第 6 节的一组与附录 H 的同样各行，`check.py` 逐行打印前两种。

## 6. 没有验证的

- 探针只在 native 与 SQLite 上跑，没有跑 js 与 PostgreSQL。PostgreSQL 上的改表、约束与 id 序列只读了码。
- 探针把不是框架表的表都记作 `<declared>`，没有逐条核对是哪一张；写到哪张表、哪几列由读码得出。
- 探针没有走到重算时交给钩子的计时器写 `_ScheduledTrigger_` 的一路（插入），这一路只读了码。
- OV-005 与 HX-204 没有新写探针，用的是读码。
- 依据引用而还没有归类的行：HX-076、HX-077、HX-083、HX-203。
