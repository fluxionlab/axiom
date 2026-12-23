# 第 55 圈 C 路提案：M-04 第 (8) 步 A2，26 行

本文不写逐行的归类、处置与依据；它们只在 `population.md` 里。路径相对本目录，另注明的除外。第 54 圈的提案（`../../cycle-54/lane-c-a2/proposal.md`）由本文代替。

## 1. 范围与提交

- 范围：`../../cycle-54/lane-a/population/batches.tsv` 中 A2 的 26 行。新裁 18 行，第 54 圈已裁的 8 行更新到新的 `M4`。
- 源码：`9b829e7b`，本路没有改 `src/` 与测试，没有跑测试。起点 `75ca85c1`。
- 步提交：`06261854`、`1f73dd4f`，以后一个的内容为准。依据的位置都取自 `9b829e7b`。
- 批的输入文件：`docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c54-a2.py`。

## 2. 裁定的行与判断数

19 个判断，没有到 20。孪生行合计一个，其余每行一个。孪生规则（设计第 829 行）照字面从严读时，数目会超过 20，见最后的回复。

| 判断 | 行 | 本圈 |
|---|---|---|
| 1 | TR-015、TR-025、TR-035 | 新裁 |
| 2 | TR-017 | 新裁 |
| 3 | TR-018、TR-019 | 新裁，撤回过，从代码重写 |
| 4 | TR-022 | 新裁 |
| 5 | TR-023 | 新裁 |
| 6 | TR-024 | 新裁 |
| 7 | TR-026 | 新裁 |
| 8 | TR-027 | 新裁 |
| 9 | TR-028、TR-029 | 更新 |
| 10 | TR-030 | 更新 |
| 11 | TR-031 | 新裁 |
| 12 | TR-033 | 更新 |
| 13 | TR-034、TR-042 | 更新 |
| 14 | TR-036 | 新裁，撤回过，从代码重写 |
| 15 | TR-037 | 新裁 |
| 16 | TR-038、TR-039 | 新裁 |
| 17 | TR-040 | 更新 |
| 18 | TR-041 | 更新 |
| 19 | TR-122、TR-123 | 新裁 |

「更新」的 8 行：依据引到的声明在 `978c3e8` 与 `9b829e7b` 上文字全部相同（`cited-978c3e8.txt`）。改动的是位置、命令输出的出处，以及两行里补上的一个已登记编号。

## 3. 停下的行

没有。

## 4. 有疑问的行

TR-122、TR-123。见最后的回复。

## 5. 核对

命令都在仓库根目录运行；输出摘要在 `checks.txt`。

| 项 | 命令 | 结果 |
|---|---|---|
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <暂存目录>` | 逐字节相同，违例 0 |
| 位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 53 行，错误 0；本批每一处引到的行另逐处看过 |
| 只改了本批的行 | `../lane-a-acceptor/scripts/changed_rows.py 75ca85c1 <步提交> <26 行>` | 退出 0：名单之外没有变，名单之内都变了。11 行显示 `BASIS REPLACED`：它们第 54 圈的依据没有验收过，派发要求重写或更新 |
| A1、A2 互引 | `../../cycle-54/lane-a-acceptor/scripts/cite_check.py`，两个方向 | 都是 0，这次 A1 的依据已在内 |
| 每行到达哪些写声明、在哪里读引擎所持的 schema | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-c-a2/reached.py 9b829e7b` | 输出 `reached.txt` |
| 全包里引擎读自己的 schema 的每一处 | `git grep`，两条，式子在 `checks.txt` | 27 处，都经带核对的方法；绕开的 0 处 |
| 引到的声明，对 `4219524` | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-a/cited_decls.py docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c54-a2.py 4219524` | 103 处，13 处文字不同；输出 `cited-4219524.txt` |
| 引到的声明，对 `978c3e8` | 同上，末项换成 `978c3e8` | 103 处，28 处文字不同；输出 `cited-978c3e8.txt` |
| 能被认出已裁 | `unadjudicated.py` 的副本，`M4` 改读 `9b829e7` | 26 行都不再列出，余 318 行 |

第 (7) 步的输出（`p1/p1.txt`、`b3/p2-probes.tsv`、`b3/p2-run.txt`）取自 `4219524`。用到它们的只有框架表的写函数与请求种类 `Timer` 的规则，这些声明在两个提交上文字相同。文字不同的 13 处是引擎的核对与登记、计算 id 的推导与编译核对、主体擦除的一处调用者；依据里关于它们的话按 `9b829e7b` 的代码写，不靠那些输出。到达哪些写声明一项不引 `b3/b3.txt`，由 `reached.txt` 在 `9b829e7b` 上给出。

## 6. 与 lane-a 正在改的东西有关的行

接受之后要核对的行：TR-036、TR-038、TR-039。

- 引到的声明：`ComputationContext::new`、`ComputationTimer::key`、`ScheduledTriggerEngine::execute_realtime_trigger`；按名字提到 `ComputationContext::schedule_timer`。没有引 `src/migration`。
- 引到的账本编号：N-172、N-174、OOS-50。
- lane-a 此刻的分支顶端 `261d8e58` 上，上面三处引到的声明文字与 `9b829e7b` 相同。那个顶端还没有 B、D 两路的合并，所以同一次比对另报出 11 处，都是那两路的改动（`checks.txt`）。它合并之后，以合并提交为参数重跑 `cited_decls.py`，报出的就是要重核的。

## 7. 要登记的

都是读码得出，没有用探针试。

1. **过程换宿主之后，旧版本留下的超时行。** 到期时按过程名与行 id 找现在声明的宿主（`src/async_computations/scheduled_trigger.mbt:4799`、`:4343`），不核对队列行里记的宿主实体。新宿主有同 id 的行、围栏又相同时，它会被旧的超时提前判为到期。与 OOS-50 同一来由，建议并入那一条。
2. **自带事务可以取走别的事务暂存的命令。** 外部过程引擎按 `tx_id()` 存取暂存的命令（`src/async_computations/external_process.mbt:1337`、`:1346`），应用自己的 `TransactionConn` 可以报出别的号，再自己调用 `before_commit`；那一条命令就写进应用的事务，原来的事务提交时不再有它。表与列不变，建议并入 OOS-03。同样的做法用在擦除上：引擎按 `tx_id()` 记下被擦除的主体（`src/async_computations/outbox.mbt:2436`、`:2027`），报出别的事务号的事务触发一次擦除，会使那个事务里这个主体的新条目不写出或被换成假名。这一种只要控制器，不要引擎。
3. `../../cycle-54/lane-a/population/m4.txt` 仍是 `4219524`。重跑第 (7) 步的那一路写成 `9b829e7` 之后，原脚本才会认出本批；本路没有动它。

## 8. 偏离

1. 分支上 `cited_decls.py` 用的是第 55 圈 A 路的一份：本路上一圈的那份只认第 54 圈的标记。
2. 上一圈的 `schema_reads.py` 没有沿用，由 `reached.py` 代替：它盖住全部 24 个引擎方法的行，并按接收者排除别的包的同名方法。
