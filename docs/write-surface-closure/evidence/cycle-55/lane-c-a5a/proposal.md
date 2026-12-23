# 第 55 圈 C 路提案：M-04 第 (8) 步 A5 第一部分，交验 13 行，跳过 9 行

各行的归类、处置与依据只在 `population.md` 里，本文件不写。路径相对本目录，另注明的除外。

## 1. 范围与提交

- 派发 22 行，交验 13 行，11 个判断（上限 12）；跳过 9 行（第 3 节）。没有停下要问的行。
- 源码：`8efac751`。没有改 `src/` 与测试，没有跑测试，没有用探针。起点 `8f2cb097`。
- 提交：`57d7140e` 只改 A6a 组的说明；`3def825c` 是本批初稿；`b329ff10` 改 OV-001 的一句并加记录；`12c372c0` 按顾问意见改依据的文字（第 5 节），**验收取它**；其后的提交只改本目录的记录。
- 批的输入文件：`docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-a5a.py`。`population-additions.md` 没有本批的行，没有变。

## 2. 判断的分组

| 判断 | 行 | 说明 |
|---|---|---|
| 1 | OV-001 | 计算交回一个值 |
| 2 | OV-003 | 计算交回「写已经做完」 |
| 3 | OV-004 | 计算交回「没有要写的」 |
| 4 | OV-007、OV-010、OV-013 | 孪生：异步引擎把结果原样换成上面三种输出之一，依据只差位置，换成哪一种由 `facts.txt` 第 2 节给出 |
| 5 | OV-008 | 异步计算当场给出实体的全部行 |
| 6 | OV-009 | 异步计算当场给出关系的全部连接 |
| 7 | SC-001 | 造调度器的位置 |
| 8 | SC-002 | handle 的第一个来源 |
| 9 | SC-003 | handle 的第二个来源 |
| 10 | SC-004 | 异步引擎交出 handle 的位置 |
| 11 | SC-005 | 直接登记的位置 |

A6a 组的说明去掉了 HX-078 一句，判断数也从 12 改为 11，与 N-195 (1) 的计数一致。

## 3. 跳过的行

| 行 | 等什么 |
|---|---|
| OV-005 | `ComputationContext` 的期限（N-177 (5)）：应用它时，上下文交给应用的 `RuntimeHook::on_async_scheduled`（`src/runtime/scheduler.mbt:1538`） |
| OV-011 | 同一件事：应用它时，上下文交给应用的 `async_return`（`src/async_computations/handle.mbt:331`）。它的结果又是 OV-014 至 OV-018 |
| OV-012 | OV-005：引擎把它换成 `AsyncScheduled`（`src/async_computations/handle.mbt:347`） |
| OV-006 | OV-005：调度器收到它就另算一次，应用算出的那一种，其中可以是 `AsyncScheduled`（`src/runtime/scheduler.mbt:2280`、`:2304`） |
| OV-014 至 OV-018 | TR-013：异步结果的应用在 `handle_async_return` 里（`src/async_computations/engine.mbt:1273`），它自己等上下文的期限（N-187 (2)）；另一处经 OV-011 |

还余 1 个判断没有用：余下的行都要等，没有可以补进来的。

## 4. 有疑问的行

1. **OV-006 可以不等。** 如果只看这个变体自己，它不带表、列与值，写归另算出的那一种输出。我按转发行处理，取被转发的行里最晚的一行。若认为按入口行写更合适，它现在就能裁。
2. **SC-005 是带能力的函数里的一处位置。** 所在函数 SC-031 与它调的 SC-026 已由命令按契约 1 B (3) 核对过（`../../cycle-54/lane-a/closing-rows.txt`），归类栏还没有写；非测试源码里没有调用处。请单独看它的归类与附录 H 的处置，三行要对得上。
3. **SC-002 一行里有两种 handle。** 一种对照声明，另一种由带能力的入口登记、不对照。依据把两种分开写，归类按应用交得来的那一种。
4. **OV-003、OV-010 的符号栏还带着载荷。** 它是人口派生时的样子；`8efac751` 上这两个变体没有载荷，依据按 `8efac751` 写。
5. **OV-008、OV-009 与 SC-001 至 SC-004 引到计算上下文。** N-177 (6) 说 A5 里不引它的可以先裁；A6a 因为应用的回调收到上下文而跳过了 HX-121、HX-123。我没有让这几行等，理由是：依据讲的是写之前问规则的属主从哪里来，留下的上下文带的还是同一个属主，期限长短不改变写得到哪个对象；OV-008、OV-009 的写由内核在应用结果时做。但经 handle 交出上下文这一点，SC-001 至 SC-004 与 HX-121、HX-123 并无不同，两边应当用同一个尺度，请主 agent 定：接受现在就裁，或等期限一步合入后再验。
6. **应用现在仍能改内核的表映射（N-195 (2)，本项内要关）。** 所以 13 行的结论说「哪个对象」，不说「哪张表」。没有另写前提，与已接受的 HX-122 一致；若主 agent 认为这些行要以 N-195 (2) 为前提，HX-122 等已锁定的行也要一起改。

## 5. 核对

命令在仓库根目录运行，输出摘要在 `checks.txt`。

| 项 | 命令 | 结果 |
|---|---|---|
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <暂存目录>` | 逐字节相同，违例 0 |
| 位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 85 行，错误 0；本批的位置逐处看过 |
| 只改了本批的行 | `../lane-a-acceptor/scripts/changed_rows.py 8f2cb097 <提交> <13 行，逗号分隔>` | 退出 0 |
| 应用输出的位置、各分支、handle 进调度器的路 | `bash docs/write-surface-closure/evidence/cycle-55/lane-c-a5a/facts.sh 8efac751` | `facts.txt` |
| 未裁行数 | `unadjudicated.py` 的副本，位置标记改认 `9b829e7` 与 `8efac75` | 287，起点上 300 |
| 引到的声明在 lane-a 上变了哪些 | `../lane-a/cited_decls.py <批的输入文件> b1ed87fe` | 50 处里变了 12 处：`cited-lane-a-b1ed87fe.txt` |

- 依据只引本目录取自 `8efac751` 的输出，没有引别的提交上的输出。
- `3def825c` 里 OV-001 把字典表的列写成 `key` 与 `value`，是错的：表里存值的是一个类型列与四个值列（`src/storage/global_state.mbt:255`–`:260`）。提交之后读 SQL 时发现，已改，并把其余各行的列与位置重看了一遍。
- 顾问指出之后改了四处文字，归类都没有变：SC-001 至 SC-004 里「问规则」一句收窄，并在 `facts.txt` 第 7 节列出证据；「应用它的位置有几处」补了全部匹配位置（第 8 节）；OV-004 写明分支与写入取的是同一个目标；三行孪生的依据改成只差位置。
- lane-a 合入之后，13 行都引到至少一处会变的声明，每行都要重核；`resolve_schema_handles` 一处就牵涉 12 行。

## 6. 要登记的

都只读了码，没有用探针试，也没有改代码。

1. **目标声明为只有一列的 `Properties`、计算交回一个值时，迁移重算不写这一列，也不报错。** 运行期同样的输出会写（`src/runtime/scheduler.mbt:1626`）；迁移一侧对 `Properties` 什么都不做（`src/migration/recompute_executor.mbt:2636`），那一列留着重算之前的值。不改变谁能写什么，影响派生的数。声明与固定后的目标都不会把一列的 `Properties` 换成 `Property`（`src/runtime/protocol.mbt:83`），所以我认为走得到。建议先用探针试；成立的话，两侧用同一处判断，迁移按一列写，多列则报错。
2. **`compute_full` 自己交回 `FullRecomputeFallback` 时，运行期与迁移都不写也不报错**（`src/runtime/scheduler.mbt:1535`、`src/migration/recompute_executor.mbt:2688`）。只有应用自己的 handle 或计算会这样做。请主 agent 定要不要登记。
3. **已锁定的 OV-002 没有写应用它时也通知异步钩子**（`src/runtime/scheduler.mbt:1565`）。归类不受影响；本批的 OV-001、OV-003 写了这一处。lane-a 合入后重核 OV-002 时可以一并补上。
4. **`m4.txt` 仍是 `4219524`**（N-187 (1) 已记），所以未裁行数用的是脚本的副本。

## 7. 偏离

没有。没有用 SendMessage 提问。
