# 第 55 圈 D 路提案：M-04 第 (8) 步 A11，返工 1 行，交验 10 行，留下 3 行

各行的归类与依据在两份人口文件里，本文件不写。`rows.md`、`facts.txt` 第 1 节与生成器输入 `c55-a11.py` 也看得出来：验收者先自己裁定再打开这几份。

## 1. 范围

- 第一个提交 `76cc3a39`：HX-204 照账本 N-233 (2) 与上一步验收记录的卡片 1 改；只变这一行的两栏，`population.md` 不变。
- 交验 10 行，2 个判断：`population.md` 的 SC-006、SC-010、SC-026、SC-031、SC-037、SC-038、TR-165、TR-166、TR-168，`population-additions.md` 的 HX-203。没有孪生。计判断的是 SC-006 与 HX-203，其余八行由契约 1 B (3) 的命令判定。
- HX-203 的「位置」与「到达」两栏原来取自 `261d8e58`，写的是只有迁移在用；改到 `b6663a91`，异步引擎现在也调它。
- 源码：`b6663a91`，工作区的 `src/` 与它相同。没有改 `src/` 与测试。

## 2. 留下没有裁的行

| 行 | 等哪几行 | 等哪一步 |
|---|---|---|
| HX-082、HX-083 | HX-117、HX-197 | 收回对应表与计算图的一步（账本 N-195、N-196）接受之后，先裁 HX-117、HX-197 |
| HX-087 | HX-082 | 同上，在 HX-082 之后 |

- **HX-082、HX-083**：结论照 D-05 要陈述 `Controller` 每个不带能力、有人口行的公开方法的状态，N-168 定这些行是前提。`open_methods.py Controller` 在本步的树上报出两行还没有裁：HX-117、HX-197（`facts.txt` 第 4 节）。
  - HX-197 等计算图一步，账本 N-222 (4) 已写明。
  - HX-117 没有在本次派发里，账本里也没有写它等什么。它交出 `Scheduler`，`Scheduler` 的公开字段 `source_map` 正是 N-196 (2) B 要改成私有的那一个，所以我把它列在同一步之后。请主 agent 确认，并把它排进一批。
- **HX-087**：`ManagedRuntime` 自己的写方法各行都已裁（TR-001、TR-004 至 TR-006、HX-131，另有 HX-091、HX-196），`open_methods.py ManagedRuntime` 没有报出没裁的方法。没有裁的只有它的公开字段 `controller`，即 HX-082。N-168 定的次序是 HX-087 在 HX-082、HX-083 之后，照此留下。
  - 若主 agent 认为契约 1 C 类那一条的条件 2 只要求这个字段自己成行、不要求已经裁定，HX-087 现在就可以裁。

另外，TR-167 也没有在本次派发里，仍未归类。它与本步的三个 `Scheduler` 运行方法由 D-04 同一句点名，命令在 `b6663a91` 上对它也是 `ok`。

没有一行属于「留到对应表一步之后」：设计契约 3 说等的是「依据写到对应表本身的行」（`write-surface-closure.md:817`）。SC-006 与 HX-203 引到规则 `authorize_computation_write`，它读表映射判断列在不在记录里，依据没有写到对应表；账本 N-222 (2) 同样处理。

## 3. 查出的问题

没有查出「应当关闭」的行，也没有新的产品缺陷。

## 4. 设计与账本已点名的行

- SC-010、SC-037、SC-038：D-04「本提交上已知的有」一句。
- TR-165、TR-166、TR-168：D-04「立项时已知的成员」一句。
- SC-026、SC-031：D-11 (i)。它们是 SC-005 的前提（N-202 (3)）；命令对 SC-005 的核对在 `facts.txt` 第 1 节。
- SC-006：D-12；第 55 圈 A 路验收记录写明「核对的与使用的是同一份」可以引 `AsyncComputationHandle` 与条目。
- HX-203：没有决定点名；账本 N-172 (1) 是对这个入口的界线。

## 5. 请验收者单独看的行

- **HX-203**：没有决定点名，由本步裁。
- **SC-006**：请走一遍规则 `authorize_computation_write` 的各个分支，看有没有漏；条目每一处用到的地方在 `facts.txt` 第 3 节。

SC-006 与 SC-010 裁定之后，`population.md` 3.3 的定属主位置（SC-006 至 SC-017）都有归类了。TR-159 至 TR-162 的归类栏还带着这一项前提，它们在要重裁的名单里，本步没有动。

## 6. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行、归类取值合法、位置都对得上 `b6663a91`、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a11/check.py 76cc3a39 SC-006,SC-010,SC-026,SC-031,SC-037,SC-038,TR-165,TR-166,TR-168,HX-203` | 10 行、42 个位置、错误 0 |
| 同上，连返工的一行一起，从起点 `b53ba0dc` 算 | 同一脚本，参数 `b53ba0dc HX-204,<上面 10 行>` | 11 行、51 个位置、错误 0 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 218 行，错误 0 |
| 契约 1 B (2)(3)(3a) | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py` | 没有 `FAIL` |
| 依据用的其余事实，留下的行 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-a11/facts.sh b6663a91` | `facts.txt` |
| 探针 za1 至 za3 | 见 `probe.txt` 第一行 | 都通过；输出在 `probe.txt` |

`population.md` 里另有随之变的计数、第 6 节的一组与附录 H 的同样各行，`check.py` 打印前两种。未归类的行：`population.md` 120，附加文件 12。

## 7. 没有验证的

- 探针只在 native 与 SQLite 上跑，没有跑 js 与 PostgreSQL。
- za1 没有试关系的连接，也没有挂计时器的钩子，HX-203 的计时器一句是读码。za2 的目标是一列的 `Properties`；别的四种目标各能写什么见 A4b 的探针 zg1，本步连带重跑，输出与 `lane-d-a4b/probe.txt` 逐行相同。
- 依据引用而还没有归类的行：HX-077。
