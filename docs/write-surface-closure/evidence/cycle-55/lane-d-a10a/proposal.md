# 第 55 圈 D 路提案：M-04 第 (8) 步 A10 第一部分，交验 21 行

各行的归类、处置与依据在 `population-additions.md` 里，本文件不写。`rows.md` 是派发要的逐行表，写着归类，`checks.txt` 也看得出个别行的处置：验收者先自己裁定再打开这两份。

## 1. 范围

- 派发的 21 行全部交验，9 个判断（上限 12）：HX-169 至 HX-171、HX-173 至 HX-184、HX-191 至 HX-196。HX-172、HX-185 至 HX-190、HX-197 照派发不裁。
- 由契约 1 B (3) 的命令判定而跳过的行：0。起点 `faac7a62` 上，这个范围里没有一行已写成关闭类（`checks.txt`）。
- 第一个提交 `946a1510`：HX-152 只删验收者点名的字，差异恰为这些字（`checks.txt` 末尾）。
- 源码：`b6663a91`，工作区的 `src/` 与它相同。没有改 `src/` 与测试。
- **验收取 `050d4649`**（`432d93f7` 是初稿）；之后的提交只改本文件与运行记录。
- 下一步：派发的范围已裁完。附加文件里还没有归类的 20 行，由主 agent 划批：
  - 已知在等别的步或合入的：HX-150（随 HX-035，等对应表一步）；HX-154、HX-155、HX-172、HX-185 至 HX-190、HX-205（B 路改过的声明）；HX-197（计算图一步）。
  - HX-203 返回 `ComputationContext`，按 N-221 (2) 可能也要等对应表一步。
  - 没有看到登记要等什么的：HX-198 至 HX-202、HX-204、HX-206。

## 2. 判断的分组

| 判断 | 行 |
|---|---|
| 1 | HX-169 |
| 2 | HX-170、HX-171、HX-173、HX-175、HX-176、HX-178、HX-180、HX-181、HX-182、HX-192、HX-194、HX-195（孪生：公开函数，只差命令给出的事实） |
| 3 | HX-174 |
| 4 | HX-177、HX-179（孪生：常量与类型） |
| 5 | HX-183 |
| 6 | HX-184 |
| 7 | HX-191 |
| 8 | HX-193 |
| 9 | HX-196 |

## 3. 查出的问题

**契约 1 B (7) 在 `b6663a91` 上不成立，是门禁退化（此前的验收记录把「没有人口行的公开函数 0」列为不得退化）：上溯报出 16 个没有人口行的公开函数**（`facts.txt` 第 8 节；`4219524` 上是 0）。都是计算 handle 的 trait 实现方法：`CustomHandle` 5 个、`RealDictionaryHandle` 3 个，`RecordStateMachineHandle`、`StateMachineHandle`、`TransformHandle` 各 1 个，私有类型 `PinnedHandle` 5 个。`PinnedHandle` 的一组来自 `0631731a` 加的 `PinnedHandle::lend`；其余经同一提交加的 `src/computations/trace_and_callbacks.mbt:760` 的铸造点。两处的能力都交给 `ComputationContext::lend`（HX-205）。没有看出是写面的缺陷，是人口漏行。这些不是本步的行，没有补；已用消息告诉主 agent。

没有查出产品缺陷。

## 4. 设计与账本已点名的行

- HX-169：N-222 (3)。HX-183：D-19「内部状态键的命名空间」(c)、N-222 (4)。HX-196：N-52 (5)，契约 1 B (7)。
- 其余各行按编号与符号名检索过设计与账本，没有点名的处置。

## 5. 有疑问的行

1. **HX-174、HX-196** 的成员资格：契约 1 B (5) 与 B (7) 两条对 HX-196 这样的行怎样归没有写明；账本 N-190 (2) 也提到 B (7) 点名的行。检索过，已锁定的行里没有先例。已另报主 agent。相关事实在 `facts.txt` 第 8、9 节。
2. **HX-174** 引到的 TR-036 还没有裁，TR-145 的位置取自 `4219524`，由它自己的重核定。

## 6. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 只改了本步的行、归类取值合法、位置对得上 `b6663a91`、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a10a/check.py 946a1510 <21 行>` | 21 行、87 个位置、错误 0 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 逐字节相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 错误 0 |
| 契约 1 B (3) | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py` | FAIL 0 |
| 依据用的事实 | `TMPDIR=<暂存> bash docs/write-surface-closure/evidence/cycle-38/lane-b/b7/trace.sh b6663a91 <b7 目录> HEAD`，再 `bash docs/write-surface-closure/evidence/cycle-55/lane-d-a10a/facts.sh b6663a91 <b7 目录>` | `facts.txt` |
| 探针 | `probe.txt` 第一行所写的命令，在自己的克隆里 | `probe.txt`：native、SQLite，2 个通过 |

`check.py` 照上一步的一份改了四处：目录、可写的提交、认 `pub let`、认 trait 实现的方法名。

## 7. 没有验证的

- 探针只在 native 与 SQLite 上跑，没有跑 js 与 PostgreSQL，也没有跑既有测试。
- `facts.txt` 第 4 节是对列出的方法体做文字检索，不沿调用往下走；没有列出的被调函数是读码看的。
- HX-196 只读了码，没有用探针；`DatabaseDriver::close` 各实现调用的函数（外部库的关闭）没有往下查。
- B 路对 `b6663a91` 的验收没有做完。`rows.md` 列出引到的声明，没有一个在 B 路改过的 79 个声明里。
