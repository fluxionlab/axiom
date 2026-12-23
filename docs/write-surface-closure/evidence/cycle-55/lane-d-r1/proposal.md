# 第 55 圈 D 路提案：M-04 第 (8) 步，重裁引到的声明变过的行，第一步（账本 N-236）

## 1. 范围

- 派发的 23 行全部裁完：SC-007 至 SC-009、SC-001 至 SC-005、SC-011 至 SC-025。6 个判断；13 行有话改了，10 行只有位置变了。归类、处置与前提都没有变。这一批没有留给下一步的行。
- 源码：起点 `21e7066f`。没有改 `src/` 与测试。
- 输入是 `evidence/cycle-6/derive/classified.d/c55-r1.py`。原来的生成器只能在已裁的依据后面追加文字，不能改写，所以 `classified.py` 加了几行：`AGAIN` 的第二项也可以是一个函数，收原依据，交回新依据；是文字时与原来相同。差异在 `derive-changes.txt`。C 路的重裁会用到同一处。

每行的表在 `rows.md`；改动前后的文字在 `checks.txt`。

## 2. 改了的话

| 判断 | 行 | 原来的话 | 现在的代码 |
|---|---|---|---|
| 1 | SC-007、SC-008、SC-009 | `ComputationContext::new` 的 `active_owner` 取 `ComputationOwner::of_handle(handle)` | 迁移改经 `Controller::rebuild_context` 造上下文；属主的来源不变 |
| 2 | SC-007、SC-008、SC-009 | 迁移不给这个上下文钩子，所以经它设计时器不产生写 | `rebuild_context` 给控制器的钩子，计时器的请求交给它们，触发器引擎存下一行 |
| 3 | SC-009 | 同上 | 事务内的一路在模拟时直接调 `ComputationContext::new`，不给钩子；这一支上原来的话仍成立 |
| 4 | SC-011 | 这个上下文「只用来派生定了属主的上下文」 | 传播抛错时还从它读出记下的事件；它仍不交给计算与钩子 |
| 5 | SC-015 | 每个 handle 的目标「钉在绑定上」，应用自报的目标「进不到属主里」 | 状态机可以报它的 spec 自己声明所有的列，核对之后钉住的就是所报的列；不经声明登记的 handle 可以没有绑定。换成 SC-013、SC-014、SC-016、SC-017 已接受的那一句 |
| 6 | SC-018 至 SC-025 | 造上下文的两个公开入口带能力 | 新增公开的 `ComputationContext::lend`，也交出一个上下文，也带能力，属主相同 |

- 判断 5 的话不是被这次的代码改动弄错的：相关代码在 `39cf46a` 上已经如此，第 54 圈校准时没有写出例外。归类不受影响。
- 探针（`probe.sh`、`probe.txt`，仓库已有的测试，native）：判断 2、3 由 `src/timers_set_in_migration_test.mbt` 的一个测试证明，两种批大小、两种库，先有一次模拟，钩子对每个计时器仍恰好听到一次（连不上 PostgreSQL 时 `with_isolated_pg_db` 抛错，测试不会通过）；判断 5 由 `src/runtime/computation_declared_target_pinning_test.mbt` 的一个测试证明。

## 3. 只有位置变了的：每处改动为什么不影响依据里的话

依据引到的声明：

| 改动 | 行 | 为什么不影响 |
|---|---|---|
| `resolve_schema_handles`：id 由 `ComputationBinding::computation_id` 得出，原来是 `declared_computation_id`；`rebuilt_computation_owner` 与 `sequence_of_owner` 同 | 引到它们的各行 | 函数换了位置，仍只由绑定得出 id；三处用的是同一个 |
| `resolve_schema_handles`：去掉逐个遍历内联声明的一段 | SC-007 至 SC-009、SC-013 至 SC-017 | 内联的计算已在 `resolved_bindings()` 里；余下的一路同样经 `build_handle_from_binding` 核对并钉住 |
| `propagate_with_async_hooks`：出错时把事件交回调用方，`on_async_scheduled` 移进 `tell_async_scheduled`，多一个参数 `left_running` | SC-001 至 SC-004、SC-013、SC-014、SC-016 至 SC-025（SC-011 见判断 4） | 定属主的两处没有变，仍是 `of_handle` |
| `apply_record_patch_in_tx`、`apply_computation_output`：连接取自 `ctx.tx.conn` | SC-001 至 SC-004、SC-018 至 SC-025 | 问规则的调用与次序没有变 |
| `with_owner_scope`：改用 `..self` 照抄 | SC-013 至 SC-017 | 换掉的仍是属主与围栏标志两项 |
| `ComputationContext::new`、`for_runtime_hook`：多三个字段 | SC-007 至 SC-009、SC-012、SC-018 至 SC-025 | 属主、围栏标志与钩子照旧 |
| `advance_external_process_fence`：放进 `ComputationContext::write` | SC-011、SC-012 | 仍先查围栏标志、再问规则、再写 |
| 两处调用第一阶段钩子的地方改经 `ask_phase1_hooks`；`RuntimeHook` 多一个 `on_registered` | SC-012 | 钩子收到的是借出的一份，没有属主与许可围栏两点不变；`on_registered` 只收 schema |
| `AsyncComputationEngine::attach`、`rebuild_context` | SC-004、SC-018 至 SC-025 | 只有注释变了 |

依据没有引到、命令按裸行号找到的声明（`ComputationContext` 的各读写方法、`PinnedHandle` 的方法、`ActionWriteContext` 的读方法、`lift_runtime_error`、`BusinessTransactionScope`、派发的两个函数、`reserve_sequence_range`、`handle_async_return` 等）也读了差异。与依据有关的有一点：handle 与回调现在收到借出的上下文，上下文的写都在 `ComputationContext::write` 里先问规则再发语句。迁移的 `clear_waiting_timers_in_tx`（`src/migration/computation_succession.mbt:91`）是 P1 新报的写声明，由 C 路登记（`../lane-c-a3-prep/exclusion.md`，在 C 路的分支上）；它只由迁移自己调用，不经上下文，所以「这个上下文放行的写就是各 GUARDED 声明的写」不受影响。属主照抄自原来的上下文，拒绝时抛错，所以「都先以这个属主问规则，不符即抛错」成立，一字未动。问规则的方法与 `8efac751` 上相同：那时的 `facts.sh`（A5、A7 两份）在 `21e7066f` 上重跑，去掉行号后比较，没有影响依据的差别。

## 4. 查出的问题

没有「应当关闭」的行，没有新的产品缺陷。

**定属主位置的枚举命令已经认不全。** `population.md` 1 节 (iii) 第 4 条的命令只找 `active_owner` 与 `with_owner_scope(`。在 `21e7066f` 上：

- SC-007、SC-008 的两处（`src/migration/keyset_batch.mbt:1586`、`:1682`）与 SC-009 不是模拟的一支（`src/migration/recompute_executor.mbt:4081`）写的是 `rebuild_context(… owner=…)`，命令找不到。
- 命令多出 `src/runtime/controller.mbt:1615`，它在 `Controller::rebuild_context` 里，该方法已是 HX-203（本项关闭，处置：加闸）。
- 命令还给出 `src/computations/scoped_sequence.mbt:2353`、`:2415` 两处，提交 `8b7dec24` 加的，两张人口表里都没有这两个位置。属主由 `owner_of_declared_sequence` 从 schema 得出；它们该不该另成行，本步没有裁。

不影响本步各行的归类。M-07 (2) 重新派生之前，要把 `rebuild_context(` 的调用处加进命令，并给这几处定行。

## 5. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行，且只变依据栏；没有改的话里，每个位置在 `21e7066f` 上与上次裁定的提交上是同一声明里的同一行文字；改了的话与其中的位置逐条列出 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-r1/check.py 21e7066f` | 23 行，位置 685 个，错误 0（`checks.txt`） |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 沿用判定 | 派发给的命令；改前 `carry-before.txt`，改后 `carry-after.txt` | 改前 23 行重裁，改后 23 行沿用 |
| 依据里的名字 | 逐个取反引号里的标识符，在 `21e7066f` 的 `src/` 里 `git grep -w` | 只有 `propagate_with_insert_clock` 不在（SC-016、SC-017）；那一句说的是人口派生时的声明，并写明已并回，仍成立 |
| 已裁各行的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 218 行，错误 0 |

## 6. 没有验证的

- P1、P2 与 `f15` 清单没有在 `21e7066f` 上重跑，依据仍引 `4219524`、`39cf46a` 上的输出；重跑属于 A3 一步。这里核对的是：问规则的方法集合没有变，`p2-probes.tsv` 点名的测试都还在，其中 `src/runtime/write_authorization_wbtest.mbt` 跑过，9 个通过。
- 探针只跑了 native。
- HX-077 还没有归类；SC-007 至 SC-009 只按编号引用它，与 SC-006 相同。

## 7. 下一步

N-235 (3) 合入之后，把依据写到 `source_map` 的 SC-001、以及引 `schedule_timer` 的 SC-007 至 SC-009 按名字再核一次。D 路余下要重裁的是 AD 各行。
