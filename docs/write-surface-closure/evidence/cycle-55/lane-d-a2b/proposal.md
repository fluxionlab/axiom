# 第 55 圈 D 路提案：M-04 第 (8) 步 A2b，交验 13 行

各行的归类与依据在 `population.md` 里，本文件不写。`rows.md` 写着归类，`checks.txt` 与生成器输入 `c55-a2b.py` 也看得出来：验收者先自己裁定再打开这三份。

## 1. 范围

- 交验 13 行，12 个判断（到上限）：TR-036、TR-038、TR-039、TR-006、TR-023、TR-024、TR-016、TR-014、AD-008、AD-006、AD-007、AD-010、AD-011。AD-006 与 AD-007 是孪生，合计一个；其余每行一个。
- **下一步从 TR-013 起**，然后是 TR-127。派发的次序里只剩这两行。
- 第一个提交 `16a392ce`：HX-183 只删验收者点名的两处字。
- 源码：`b6663a91`，工作区的 `src/` 与它相同。没有改 `src/` 与测试。
- **验收取 `0e1831d0`**（`57b57ca9` 是初稿）；之后的提交只改本文件。

## 2. 查出的问题

1. **清理异步任务的回调能改掉报告里的删除数**（轻微产品缺陷，不是写面；账本的 OOS 里没有查到）。`cleanup_single_task_table_in_tx` 把自己的数组 `deleted_tasks` 交给 `on_tasks_deleted`（`src/async_computations/engine.mbt:1580`），回调之后用它的长度作报告的 `removed`（`:1596`）。探针 zd3：实际删了 2 行，回调清空数组，报告是 0。传播的事件在回调之前另造，不受影响。已用消息告诉主 agent。
2. **`population.md` 附录 H 里 TR-006 的裁定步仍是「M-04 末」**：它在 `disposition.py` 的显式清单里，不随归类变。要不要从清单里去掉由主 agent 定，本步没有改生成器。

没有查出「应当关闭」的行。

## 3. 设计与账本已点名的行

- TR-006：设计契约 1 C 类「裁定步」的转发行一条。TR-023、TR-024：N-182。
- TR-016：`evidence/cycle-54/lane-a-acceptor/acceptance.md` 的「口径」第 2 条。
- AD-006、AD-007、AD-010、AD-011：N-190 (2)。TR-014、AD-008：N-190 (3)、N-191、N-198 (4)。TR-036、TR-038、TR-039：N-180 (3)、N-189。

## 4. 请验收者单独看的行

- TR-016：探针 zd1。有一点已用消息报给主 agent，内容与我的读法有关，验收者裁完再问。
- AD-010：`facts.txt` 第 8 节，探针 zd4。
- 合入时要重核哪些行，见 `rows.md` 末尾（写着归类，裁完再看）。

## 5. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 三张表里恰好变本步的行、归类取值合法、位置都对得上 `b6663a91`、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a2b/check.py 16a392ce TR-036,TR-038,TR-039,TR-006,TR-023,TR-024,TR-016,TR-014,AD-008,AD-006,AD-007,AD-010,AD-011` | 13 行、181 个位置、错误 0 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 错误 0 |
| 契约 1 B (3) | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py` | 退出 0 |
| 依据用的事实 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-a2b/facts.sh b6663a91` | `facts.txt` |
| 探针 | `probe.txt` 第一行所写的命令，在自己的克隆里 | `probe.txt`：native、SQLite，4 个通过 |

`population.md` 里另有随之变的计数、第 6 节的一组与附录 H 的同样 13 行，`check.py` 逐行打印前两种。引到的位置没有一个在 `src/runtime/context_tx.mbt` 或 `src/runtime/loan.mbt` 里；间接用到的见 `rows.md` 末尾。

## 6. 没有验证的

- 探针只在 native 与 SQLite 上跑，没有跑 js 与 PostgreSQL，也没有跑既有测试。领取与清理在 PostgreSQL 上走的另一条语句只读了码。
- 实时定时器的触发、外部过程超时的触发、改期的写只读了码，zd2 没有走到。
- TR-036 没有新写探针，用的是读码与 `evidence/cycle-55/lane-d-a10a/probe.txt` 的 zz1。
- 依据引用而还没有归类的行：TR-013、TR-124、TR-125、TR-126。
