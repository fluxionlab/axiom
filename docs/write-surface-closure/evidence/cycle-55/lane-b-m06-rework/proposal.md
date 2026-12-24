# 第 55 圈 B 路：M-06 的返工

起点 `552a16fc`，终点见第 1 节。行的归类、处置与依据只在 `population.md` 与 `derive-changes.txt`，这里只写编号。

## 1. 提交

| 组 | 红 | 修复 |
|---|---|---|
| 事务的作用域（N-176，N-177 的 A、A2、B、C） | `ce7d4e6c` | `51ca2b1e` |
| 取消之后没有回滚（N-177 的 D、N-178） | `245a54eb` | `2795fdfa` |
| 动作的写上下文（N-177 的 E、N-178） | `ff3a017c` | `1ac06b14` |
| 预留序列号被取消（N-183） | `c7980320` | `235cec79` |

其余：`d88b944b`（两个目标的差别写进注释与测试）；`170a5d1c`（删 `declared_computation_id`）；`a59f07e9`（`fail_outbox` 的注释）；`7ede67cd`、`4bdc03a1`（没有登记过的引擎）；`85fcd97b`（第二部分）；`c91edd5b`（四条台账与证据）；`baae21a1`（第三部分）；`91f8dd48`、`29859a52`（N-180、N-188）；`3a085c6f` 与它之后的记录提交（人口文件）。任务分支在 `592ebaad`、`2489511a` 两次合入，冲突只有 `population.md`，按重新生成的写。

红绿与变体的命令和输出在 `tests/`：`proofs.sh`、`variants.sh`。去掉规则的变体在它守的测试上都变红，native 与 js；例外是 D1，它编译不过，由编译器守着。20 个方法逐个去掉检查的变体只跑 native，每个都变红。

## 2. 借给回调用的对象，借期结束之后

| 对象 | 借期结束之后 | 怎么知道的 |
|---|---|---|
| 事务的作用域 | 不能再用。事务体返回、报错或被取消时关闭，先于作废检查与审计回调。`before_commit` 在每一次派发里面运行，事务体还没有返回；那时作用域因为有派发在运行而被拒绝，读方法也是 | 修了；测试 |
| 保存点的作用域 | 与上一行是同一个对象，没有自己的期限。离开保存点之后在事务体里照常可用，事务体返回之后关闭 | 读码与测试 |
| 动作的写上下文 | 不能再用。动作返回、报错或被取消时关闭；20 个读写方法都查 | 修了；测试 |
| 审计上下文 | 没有写方法，`dispatch` 只抛错；读方法在事务结束之前仍能读 | 读接口文件与代码 |
| `after_dispatch`、条件检查、副作用的上下文 | 同上，没有写方法 | 读接口文件 |
| `PostCommitContext` | 本来就在提交之后派发，每次派发另开事务。没有可关的事务 | 读码 |
| 清理回调的上下文 | `tx` 能执行语句，直到事务结束；提交之后与下一张表的回调里再用旧的，驱动拒绝。留到 `before_commit` 用，写入随事务提交 | 探针 `probes/cleanup-context.txt`，两库、native 与 js |
| `ComputationContext`（含 `AsyncReturnContext.comp_ctx`） | 直到事务结束都能写，写入提交而不传播。本次不改（N-177） | 探针 `probes/lent-before.txt`，两库、native 与 js |
| 钩子收到的事务连接 | 直到事务结束都能执行语句。属 OOS-03 | 读码 |

清理回调的上下文与 OOS-03 同类：回调在借期之内本来就拿着能执行任意语句的连接，借期之后多出的只是时间。

作用域关闭提前之后，两个 `rerun_*` 方法没有变宽：它们在 `active` 时抛 `PostCommitRerun`，关闭之后抛 `Aborted`，没有一个分支运行回调。只是审计回调里的错误码由前者变成后者。测试两种都断言。

### `ComputationContext`：造它的每一处与各自的借期（读码）

| 位置（`91f8dd48`） | 交给谁 | 借期到哪里为止 |
|---|---|---|
| `src/runtime/controller.mbt:1734` | 第一阶段的钩子，逐波 | 每次钩子调用返回 |
| `src/runtime/controller.mbt:3095` | 第一阶段的钩子，一次 | 每次钩子调用返回 |
| `src/runtime/scheduler.mbt:1675`，每个 handle 在 `:1685` 另取一份 | 建库时的初始计算 | 这个 handle 的 `compute_full` 返回；其后框架自己用它写结果 |
| `src/runtime/scheduler.mbt:1847`，每个 handle 在 `:1913`、`:2038` 另取一份 | 传播时的计算 | 这个 handle 的一次调用返回；其后框架自己用它写结果 |
| `src/async_computations/engine.mbt:1254` | `async_return` 回调 | 回调返回；其后框架用它写结果，并取走事件（`:1279`） |
| `src/async_computations/handle.mbt:326` | 同步短路时的 `async_return` | 回调返回；对象是调度器那一份 |
| `src/migration/keyset_batch.mbt:1582` | 重算全局值 | 这一次计算返回 |
| `src/migration/keyset_batch.mbt:1679` | 重算一批 | 这一批里每次调用返回 |
| `src/migration/recompute_executor.mbt:4065` | 事务里的重算，每个计算一份 | 这个计算返回；其后框架取走事件 |
| `src/computations/scoped_sequence.mbt:2348`、`:2410` | 只在框架里用，不交给应用 | 不适用 |

构造方法是 `src/runtime/protocol.mbt:179`、`:201`、`:223`、`:246`。清理一路不造它。lane-a 加了一处入口 `Controller::rebuild_context`，迁移的三处改经它；合入之后这张表要重取。

给下一步的两点：同一个对象在回调返回之后框架还要用，所以不能一关了之，要么分成两份（借出的与框架自己的），要么关的是借出的那一层，像 `Loan`；`with_owner_scope` 复制出的各份共用一个事件数组，关一份不能连累别的。

## 3. `src/runtime` 里写在 `catch` 里的清理（取消时不运行）

读码所得，不修。范围是取消时不运行会影响提交、回滚或留下可写对象的。

| 位置（`91f8dd48`） | 取消时不发生的 | 后果 |
|---|---|---|
| `src/runtime/transaction_retry.mbt:227` | `on_rollback(tid)` | 钩子按事务记的东西留在内存里（计时、待写的任务）。派发一路另有 `errdefer`（`controller.mbt:3291`），不受影响；别的可重试事务受影响，擦除（`compliance.mbt:2343`）与事件源的派发（`controller.mbt:4637`）。数据库由 `with_transaction` 回滚 |
| `src/runtime/controller.mbt:3329`（`with_attempt_events`） | 失败的派发里的机密值不加进清单 | 取消不带应用的错误文字；业务事务里以后的错误可能少清除这几个值 |
| `src/runtime/audit.mbt:582` | 同上，审计回调 | 同上 |
| `src/runtime/business_transaction.mbt:1073` | `aborted` 不置位，几个清单不清空 | 作用域已由 `defer` 关闭，不能再用；事务由 `with_transaction` 回滚 |
| `src/runtime/retention.mbt:49` | 不重试 | 没有 |

读码没有查到哪一处会留下未回滚的写入或还能写的对象，没有用探针试。第一行留在内存里的东西以事务 id 为键：四个自带驱动的 id 都由进程内一个计数器发，读码看不会被后一个事务读到；应用自己的驱动可以自己定 id，这一种会怎样没有查。业务事务里的三处回滚（派发、只读派发、`with_savepoint`）已改由 `errdefer` 运行，不在表里。

## 4. `data_dep_sources` 与报错里的旧机密值

C 路验收者的探针在 `7ede67cd`（三路合并后的代码）上重跑，两库、native 与 js（`probes/data-dep-sources.txt`）。探针打印的 622 行都与 `2a58aec5` 上留下的相同，每行比前 240 个字符，不比次序（`probes/data-dep-sources-compare.txt`）。留下的多两行，关于幂等记录；探针文件里没有打印它们的语句，改从这次没有截断的幂等记录里核对，值相同：更新 `Extra.y` 时旧行由 `null` 变成 `id`、`x`、`y` 三列。

机密值一半：

- 计算不读 `Extra`：更新 `Extra.token` 的派发，提交后回调的错误里旧值 `PLAIN-OLD` 照原样出现，新值被清除。
- 计算读 `Extra`，或建库之后才往定义的 `data_dep_sources` 里加上 `Extra`：旧值也被清除。
- 建库之后从中拿走 `Extra`：旧值又出现。
- 动作自己读过这一行的：读到的就是已脱敏的，不受影响。
- 四种情形里，没有一张框架表留下旧值。

所以 N-162 (6) 要更正的在合并后的代码上仍成立：`data_dep_sources` 之后被改，还改变更新事件的旧行带哪些列，因而改变派发结果、幂等记录与报错里哪些旧机密值被清除。「不改变写到哪里」是那位验收者的结论，我只复跑，没有另外试。

另有一个与「之后被改」无关的事实，第一条已经说明：没有计算读这个实体时，应用从别处知道的旧机密值写进自己的错误，框架认不出它。

## 5. 测试清单

`tests/new-tests-registered.sh` 拿 `e225a67` 之后新增的测试文件逐个查「新增测试文件」一节：89 个，每个恰好一行。本次补了 23 行，比任务点名的多，因为别的步骤也有没登记的。

经 `erase_subject` 断言不了的一条也没有；详见 `test-changes.md` 里 N-180 一节。

## 6. 检查

- 整个包：`src/runtime` 158、`src/async_computations` 94，native 与 js，在 `91f8dd48` 与 `2489511a` 各跑一次，全过（`tests/runs.txt`）。
- 动到的别的包只跑了点名的文件，同一文件。`src/computations`、`src/migration` 的整个包没有跑。调用 `reserve_sequence_range` 的测试文件都跑了。
- `91f8dd48` 与 lane-a `95b15ee7` 试合并没有冲突；`f8b1bff0` 与 lane-a `4c66c0bb` 也没有。试合并的树上 `moon check --deny-warn` 两个目标通过，lane-a 新加的三个测试文件通过。
- `2489511a` 与 lane-a `94db01e2` 试合并，代码没有冲突，`population-additions.md` 有一处：两边在相邻的位置各改了行（HX-200、HX-203、HX-204），合并时都留下。
- 人口文件：重新生成的与提交的相同，`check` 0 处违反，`positions.py` 0 处错误（`merged-population.txt`）。
- `moon fmt --check` 通过；`moon info` 不改变接口文件，两个目标。
- M-06 的完成条件重跑（`../lane-b-m06/completion.sh`，输出 `tests/completion.txt`）：在 `f8b1bff0` 上除行号外只有一处不同，契约 1 B (5) 的命令报 `ActionWriteContext::schedule_erase_subject` 没有行，因为它的签名加了 `raise RuntimeError`；补了行之后不再报（`merged-population.txt`）。

## 7. 请主 agent 登记或定

1. N-162 (6) 的更正与 OOS-09 的后果：第 4 节。
2. 清理回调的上下文并入 OOS-03：第 2 节，已用探针试过。
3. 人口文件改了 TR-122、TR-123、HX-169、HX-200，新增 HX-204；写在 `derive-changes.txt` 第 2、3 条，请验收者判。
4. 第 3 节的第一行（取消时 `on_rollback` 不运行）要不要另立一项。它影不影响写入没有定论：只读了码，见那一行下面的说明。
5. 升级说明：
   - 留下的作用域与动作的写上下文，用过期限就报错；
   - `ActionWriteContext::schedule_erase_subject` 会抛 `RuntimeError`；
   - 动作结束时还有写入在运行，派发失败，业务事务不能提交；
   - `Abort` 之下，参数不合法或在派发里面再派发而被拒绝的，也使事务作废；
   - `notify_pii_erasure_hooks_in_tx` 与 `declared_computation_id` 没有了，`notify_pii_erasure_hooks_with_context_in_tx` 要传内核能力，应用调不了；改用 `erase_subject` 与 `ComputationBinding::computation_id`。
6. 两份早先任务的设计文档（`docs/axiom-v2-outbox-timers-and-external-process/`、`docs/axiom-v2-storage-sql-pushdown/`）还提到 `notify_pii_erasure_hooks_in_tx`。没有改。
