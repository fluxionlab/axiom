# 第 55 圈 C 路提案：M-04 第 (8) 步 A2，交验 19 行，留下 7 行

本文不写逐行的归类、处置与依据；它们只在 `population.md` 里。路径相对本目录，另注明的除外。第 54 圈的提案（`../../cycle-54/lane-c-a2/proposal.md`）由本文代替。

## 1. 范围与提交

- 范围：`../../cycle-54/lane-a/population/batches.tsv` 中 A2 的 26 行。交验 19 行，其中新裁 11 行，第 54 圈已裁、更新到新的 `M4` 的 8 行；另外 7 行回到未裁，见第 3 节。
- 源码：`9b829e7b`，本路没有改 `src/` 与测试，没有跑测试。起点 `75ca85c1`。
- 步提交：`06261854`、`1f73dd4f`、`f0fcb8b4`，以最后一个的内容为准。依据的位置都取自 `9b829e7b`。
- 批的输入文件：`docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c54-a2.py`。

## 2. 裁定的行与判断数

18 个判断，没有到 20。孪生行照设计第 829 行从严数：依据除符号名、位置与命令给出的事实外还有别的不同，就各计一个。只有 `_in_tx` 与非事务的一对合计一个，那是该条自己举的例子。

| 判断 | 行 | 本圈 |
|---|---|---|
| 1 | TR-015 | 新裁 |
| 2 | TR-017 | 新裁 |
| 3 | TR-018 | 新裁，撤回过，从代码重写 |
| 4 | TR-019 | 新裁，撤回过，从代码重写 |
| 5 | TR-022 | 新裁 |
| 6 | TR-025 | 新裁 |
| 7 | TR-026 | 新裁 |
| 8 | TR-027 | 新裁 |
| 9 | TR-028、TR-029 | 更新 |
| 10 | TR-030 | 更新 |
| 11 | TR-031 | 新裁 |
| 12 | TR-033 | 更新 |
| 13 | TR-034 | 更新 |
| 14 | TR-035 | 新裁 |
| 15 | TR-037 | 新裁 |
| 16 | TR-040 | 更新 |
| 17 | TR-041 | 更新 |
| 18 | TR-042 | 更新 |

「更新」的 8 行：依据引到的声明在 `978c3e8` 与 `9b829e7b` 上文字全部相同（`cited-978c3e8.txt`）。改动的是位置、命令输出的出处，以及两行里补上的一个已登记编号。

## 3. 回到未裁的行

TR-023、TR-024、TR-036、TR-038、TR-039、TR-122、TR-123。

- 其中 5 行依 N-180；另外 2 行的缘由见最后的回复。
- 它们已移出批的输入文件，`population.md` 里与 `2d87783b` 的父提交逐字相同，即这一批动手之前的样子。
- 在 `1f73dd4f` 上的文字全部留在 `held/rows.py`，格式与批的输入文件相同，生成器不读它。

## 4. 有疑问的行

交验的 19 行里没有。

## 5. 核对

命令都在仓库根目录运行；输出摘要在 `checks.txt`。

| 项 | 命令 | 结果 |
|---|---|---|
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <暂存目录>` | 逐字节相同，违例 0 |
| 位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 46 行，错误 0；本批每一处引到的行另逐处看过 |
| 只改了本批的行 | `../lane-a-acceptor/scripts/changed_rows.py 75ca85c1 <步提交> <交验的 19 行与 1 行回到未裁的>` | 退出 0：名单之外没有变，名单之内都变了。名单多一行，是因为起点上还有它第 54 圈的文字；名单见 `checks.txt` |
| 这次小改只动了该动的行 | 同上，前一个提交换成 `f603e8e4` | 退出 0：变的是回到未裁的 7 行与另外 1 行 |
| 交验的行不提到留下的行 | 在 19 行里找 7 个编号与 `notify_pii_erasure_hooks` | 0 处 |
| A1、A2 互引 | `../../cycle-54/lane-a-acceptor/scripts/cite_check.py`，两个方向 | 都是 0，这次 A1 的依据已在内 |
| 每行到达哪些写声明、在哪里读引擎所持的 schema | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-c-a2/reached.py 9b829e7b` | 输出 `reached.txt` |
| 全包里引擎读自己的 schema 的每一处 | `git grep`，两条，式子在 `checks.txt` | 27 处，都经带核对的方法；绕开的 0 处 |
| 引到的声明，对 `4219524` | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-a/cited_decls.py docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c54-a2.py 4219524` | 71 处，10 处文字不同；输出 `cited-4219524.txt` |
| 引到的声明，对 `978c3e8` | 同上，末项换成 `978c3e8` | 71 处，21 处文字不同；输出 `cited-978c3e8.txt` |
| 能被认出已裁 | `unadjudicated.py` 的副本，`M4` 改读 `9b829e7` | 交验的 19 行都不再列出，留下的 7 行都列出，余 325 行 |

第 (7) 步的输出（`p1/p1.txt`、`b3/p2-probes.tsv`、`b3/p2-run.txt`）取自 `4219524`。交验的行用到的只有 P1 排除表里框架表的写函数，这些声明在两个提交上文字相同。文字不同的 10 处是引擎的核对、建表钩子与登记；依据里关于它们的话按 `9b829e7b` 的代码写，不靠那些输出。到达哪些写声明一项不引 `b3/b3.txt`，由 `reached.txt` 在 `9b829e7b` 上给出；它是按 26 行跑的，留下的行也在里面。

## 6. 与 lane-a 正在改的东西有关的行

交验的 19 行里没有：引到的 71 处声明，没有一处在 `src/migration`、`src/runtime/protocol.mbt`、`src/storage/computation_timer_key.mbt` 或到期触发器的排空里（`checks.txt`）。

## 7. 要登记的

前两条主 agent 已登记（N-180 (5)）。都只读了码，没有用探针试。

1. **过程换宿主之后，旧版本留下的超时行。** 到期时按过程名与行 id 找现在声明的宿主（`src/async_computations/scheduled_trigger.mbt:4799`、`:4343`），不核对队列行里记的宿主实体。新宿主有同 id 的行、围栏又相同时，它会被旧的超时提前判为到期。与 OOS-50 同一来由，并入那一条。
2. **自带事务可以取走别的事务暂存的命令。** 外部过程引擎按 `tx_id()` 存取暂存的命令（`src/async_computations/external_process.mbt:1337`、`:1346`），应用自己的 `TransactionConn` 可以报出别的号，再自己调用 `before_commit`；那一条命令就写进应用的事务，原来的事务提交时不再有它。表与列不变，并入 OOS-03。同样的做法用在擦除上：引擎按 `tx_id()` 记下被擦除的主体（`src/async_computations/outbox.mbt:2436`、`:2027`），报出别的事务号的事务触发一次擦除，会使那个事务里这个主体的新条目不写出或被换成假名。在 `9b829e7b` 上这一种只要控制器，不要引擎。
3. `../../cycle-54/lane-a/population/m4.txt` 仍是 `4219524`。重跑第 (7) 步的那一路写成 `9b829e7` 之后，原脚本才会认出本批；本路没有动它。

## 8. 偏离

1. 分支上 `cited_decls.py` 用的是第 55 圈 A 路的一份：本路上一圈的那份只认第 54 圈的标记。
2. 上一圈的 `schema_reads.py` 没有沿用，由 `reached.py` 代替：它盖住全部 24 个引擎方法的行，并按接收者排除别的包的同名方法。
