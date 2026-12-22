# 工作者提案（第 50 圈 A 路，M-04 第 (5b) 步）

本文件只是改动与验证的索引。判据：设计第 6 节 M-04「(5b) 要成立的结果」与其下各条、决定 D-13 (iii) 的 (I1)–(I5)、账本 N-62 (8)、验收记录末节「运行期复评 c48」；主 agent 在本步中的答复登记为账本 N-80。

下面 `E/` 指本目录。`src/` 的非测试代码在 `8e161af` 定稿；其后三个提交各只加一个测试文件，所以在 `8e161af` 上取的证据对它们同样成立。

| 提交 | 内容 |
|---|---|
| `d90a8c0` | 红测试，只有两个测试文件 |
| `8e161af` | 修复（台账的 `fix-commit`）、既有测试的机械改写、三个新测试文件 |
| `ccec5ec`、`08735b9`、`374a350` | 三个测试文件，跑过变体之后补的（见第 3 节第 7 条）：`src/computation_input_event_handle_test.mbt`、`src/computation_write_order_test.mbt`、`src/computation_callback_event_copy_test.mbt` |
| 其后 | 证据、台账、登记、本文件与 `retro-entry.md` |

## 1. 修改的文件与条目

**产品代码**（`git diff --numstat b3fda4d 8e161af -- src ':!*_test.mbt' ':!*_wbtest.mbt'`，20 个文件）

- **内核的账**（`src/runtime/protocol.mbt`）
  - `ComputationContext` 新增私有字段 `recorded_events`。12 个写方法都经私有的 `report_write` 记账：存储层为这次写报出的事件，记一份副本，再照旧交给事件出参。
  - `with_owner_scope` 得到的上下文共用同一本账；`for_runtime_hook` 的上下文不记账。
  - 新增公开方法 `ComputationContext::take_recorded_events(Self, @kernel.Cap)`：取走即清空（HX-149）。
  - `ensure_group_host_by_key` 的自动建宿主缓冲照旧，不并进账；推进缓冲的事件改为副本。
- **取账与传播**
  - `src/runtime/scheduler.mbt` 六处：输出点；`AsyncScheduled` 输出的钩子之后；data-based 求宿主之后；批量方法之后；`Async` 计划的钩子之后；event-based 求宿主之后。
  - `src/async_computations/engine.mbt` 一处（`async_return`），`src/migration/recompute_executor.mbt` 一处（迁移重算，`apply_migration_computation_output_in_tx` 首参为计算的上下文）。
  - 批量方法返回 `false` 时，窗口照传播，再逐条投递；`on_sync_output_produced` 只在返回 `true` 时按窗口里的事件逐条通知。
- **五处载荷删除**（`.mbti` 差异全文在 `E/census/event-channel.txt`）
  - `ComputationOutput::Mutations`、`AsyncComputeOutcome::SyncMutations`、`AsyncReturnApplyResult::Mutations` 留作不带载荷的标记；
  - `ComputationHandle::compute_batch_incremental` 返回 `Bool`；
  - `StateMutationFn` 与 `register_state_mutation` 的回调返回 `Unit`（根门面的重导出同改）。
- **输入事件是副本**
  - 调度器给每个（事件，handle）一份，批量方法另给一份；
  - 内建 handle 调应用回调时再给一份（`src/computations/trace_and_callbacks.mbt` 的私有函数 `event_for_callback`）；
  - 逐处的普查在 `E/census/input-events.txt`。

**`.mbti` 差异**：上述五处，加 `take_recorded_events` 一行。没有别的行变化。

**测试**

- 新增八个文件，共 52 个测试块：`src/computation_write_events_test.mbt`（31）、`src/migration/computation_write_events_migration_wbtest.mbt`（2）、`src/computation_input_event_handle_test.mbt`（5）、`src/computation_write_order_test.mbt`（2）、`src/computation_callback_event_copy_test.mbt`（6）、`src/computation_write_events_batch_test.mbt`（3）、`src/computation_batch_notification_test.mbt`（1）、`src/runtime/computation_recorded_events_wbtest.mbt`（2）。
- 既有测试 15 个文件机械改写，断言不变（`test-changes.md` 第一类「M-04 第 (5b) 步」）。
  - 设计写 36 处，还原命令报 40 处，口径不同。设计数的是文字记号：`Mutations(` 26 处加 `register_state_mutation` 10 处。还原命令数的是交回载荷的位置：26 处里有 2 处在注释里，余 24；10 个回调里共有 16 个返回分支；24 + 16 = 40。
  - `NmdPhase1Hook` 的两个测试没有动。`src/now_ms_default_insert_paths_test.mbt` 只改一行，在 `nmd_async_return_run` 的 `async_return` 回调里（`git diff b3fda4d 374a350 -- src/now_ms_default_insert_paths_test.mbt`）。

**文档**

- 台账新增 `docs/escaped-defects/2026-12-22-propagation-trusts-events-returned-by-computations.md`。
- `test-changes.md`：第一类一节，新增测试文件八行。
- `population-additions.md`：HX-149、HX-150。
- `population.md` 没有改。对人口行的作用：
  - OV-003、OV-010、OV-017 的载荷不在任何非内部 `.mbti` 里；
  - HX-069、HX-013、HX-035 登记的是交出上下文，返回事件的一半已不在签名里。

## 2. 验证命令与结果

PATH 按 AGENTS.md 设置；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库。命令都在仓库根目录运行，`<暂存>` 是仓库外的一个目录。

| 检查 | 命令 | 结果 | 输出 |
|---|---|---|---|
| 先红 | `TMPDIR=<暂存> bash E/red.sh` | 对 `b3fda4d`：31、2、5、2、6 块全部失败，`red [test-failure]`，native 与 js | `E/red/` |
| 后绿 | `TMPDIR=<暂存> bash E/green.sh` | 在 `374a350` 上八个新测试文件全部通过，native 与 js；两个红测试文件与 `d90a8c0` 相同 | `E/green/` |
| 变体 | `python3 -I E/mutations.py "$PWD" 374a350 <暂存>` | 38 个变体（逐一撤回各处取账、副本、通知条件、次序、记账规则；应用回调的副本 19 处逐处撤回）：34 个被抓到；另 4 个没有测试能区分，事先标出（第 3 节第 8 条）；不改的一份全部通过 | `E/mutations.txt` |
| `ci.sh` | `bash scripts/ci.sh` | 在 `374a350` 上退出码 0；wasm-gc 82、native 969、js 936，即 82 / 917 / 884 上 native 与 js 各加 52（八个新文件）。其后 `moon info && moon fmt` 对 `src/` 无改动 | `E/ci.txt` |
| 正对照与伪造探针（native） | `TMPDIR=<暂存> bash E/controls/run.sh` | 设计所列正对照在步前步后输出相同，两库相同；变化的只有伪造或复验伪造状态的探针，伪造的行、发件箱与触发条目都不再出现；A4（钩子）照旧被接受 | `E/controls/compare.txt` |
| (I4) 闭合核对 | `TMPDIR=<暂存> bash E/closure/run.sh` | 见下 | `E/closure/native.txt`、`js.txt` |
| 契约 1 A (9)，外部模块 | `E/outsider/outsider50.py` | 步后五种交回事件的写法都编译不过，报错都在攻击者文件；去掉载荷的对照都编译通过；不带能力取账、铸造能力、写私有字段都编译不过。步前五种都能编译。native 与 js | `E/outsider/` |
| 还原命令 | `python3 -I E/restore/restore_payloads.py b3fda4d 8e161af` | 15 个文件还原后与 `b3fda4d` 逐字节相同；载荷 40 处，分出 0；对照组 7 个单元分出 5 个 | `E/restore/restore.txt` |
| 事件通道普查 | 命令在输出文件头 | 把事件交给内核的签名只剩 `RuntimeHook::after_propagation_before_finalize`（OOS-23） | `E/census/event-channel.txt` |
| 输入事件普查 | 命令在文件内 | 逐处交副本 | `E/census/input-events.txt` |
| 不得退化 | `bash E/run-gates.sh 8e161af <暂存>`，`bash E/compare-gates.sh 8e161af` | 见下 | `E/gates/compare.txt` |
| 性能 | `TMPDIR=<暂存> bash E/perf/run.sh 7` | 见下 | `E/perf/times.txt` |

**(I4) 闭合核对**（全树，插桩的副本；native，括号里是 js）

| 项 | 条数 |
|---|---|
| 记下 | 38527（38515） |
| 取走：调用的窗口与框架经同一上下文的代写 | 38514（38502） |
| 随事务回滚丢弃 | 7 |
| 提交时仍在账里 | 6 |
| 上面各类之外 | 0 |

- 上表按去向归类，每条记下的事件必落在其中一类，所以「之外 0」本身不说明问题。要看的是「提交时仍在账里」有没有计算的上下文，以及取走时与账上是否不匹配（0 次）。
- 正对照（`E/closure/control.sh`、`control.txt`，native）：同一插桩，八处取账每次撤掉一处；不撤时「提交时仍在账里」为 0。
  - 七处撤掉后都出现「提交时仍在账里」，条数从 2 到 1024。
  - `AsyncScheduled` 输出的钩子之后那一处撤掉后仍为 0：漏取的 2 条被同一波里后一次取账带走。所以核对看不见「进错窗口」，这一点靠测试；撤掉这一处时有 1 个测试失败。
- 取走的 38514 条里，框架代写是 298 条（调度器 30，`async_return` 268），`setup` 的 9233 条取走而不传播（第 3 节第 4 条）。
- 丢弃的 7 条：`entity:MigDrv` 4、`entity:MigMir` 1（迁移），`entity:SmAlert` 2（传播），全部因事务回滚。第 43 圈的 7 条残差归在这里。
- 提交时仍在账里的 6 条，都是白盒测试自己构造的上下文写的，没有经过调度器。
- 不进账的两类另行计数：第一阶段钩子的上下文 2597 条，自动建宿主的缓冲 19 条。
- 这次运行在 `8e161af` 上，不含其后补的十三个测试。

**不得退化**，与第 48 圈验收者在 `7b1c270` 上的同名输出对照：

- 相同：`07-ungated`、`body-cmp`、`m04-initial`（`ungated 1`）、`compile-probe`、`longname`、`mutations`（`mut48.py`，除 R7 外都被抓到，与原来相同）、`outsider-ts`、`outsider34`、`outsider41`、`outsider43`。`probes45` 逐行相同，两库的行先后不同。
- 卡片 4 的两个探针照旧是红，输出相同。
- `outsider42`：攻击包返回带事件的 `SyncMutations`，步后编译不过，原样的输出因此不同。去掉那一处载荷再跑，输出与原来相同（`outsider42-adapted-*.txt`）。
- `b7`：`Cap::mint()` 调用 358 → 366，多的 8 处就是八处取账，逐处如下（`E/gates/b7-8e161af/mint-sites.tsv`、`trace.tsv`）。

  | 位置 | 所在声明 | 类别 | 新增的终点 |
  |---|---|---|---|
  | `src/async_computations/engine.mbt:1219` | `AsyncComputationEngine::handle_async_return` | 公开、无能力参数（77 → 78） | 公开 1 |
  | `src/migration/recompute_executor.mbt:2800` | `apply_migration_computation_output_in_tx` | 私有、上溯 | 公开 3 |
  | `src/runtime/scheduler.mbt:1522`、`:1530` | `apply_computation_output` | 私有、上溯 | 各公开 23、带能力 2 |
  | `src/runtime/scheduler.mbt:2168`、`:2227`、`:2270`、`:2357` | `Scheduler::propagate_with_insert_clock` | 私有、上溯 | 各公开 23、带能力 1 |

  - 私有上溯的 235 → 242 是其中 7 处；声明 65 → 66 是 `propagate_with_insert_clock` 首次出现铸造。终点合计公开 769 → 911、带能力 91 → 99，与上表之和相等。
  - 到达的不同公开函数仍是 105 个，其中两份人口文件都没有的仍是 2 个，同名。八处铸造都只传给 `take_recorded_events`，它不到达写汇点。
- `gates38`：除行号、改动文件的清单与上面的 `.mbti` 差异外，只有带 `@kernel.Cap` 的公开声明 67 → 68（`take_recorded_events`，直接参数，不是 F1–F5 各种泄漏形态），以及下一条。
- `new-pub-lines`：登记之后缺 0 行（`E/gates/new-pub-lines-8e161af.txt`）。`gates38` 里的同一检查跑在登记之前，报缺 3 行。

**性能**（Q3 要的数）。仓库里会计时传播的测试只有一个，`src/v21_batch_create_and_facade_test.mbt` 的 260 行写入（一次交互写 260 行；260 次交互各写一行；下游是两个内建聚合）。步前步后交替各跑 7 次，中位数（最小–最大），毫秒：

| | 步前 | 步后 |
|---|---|---|
| native SQLite，一次写 260 行 | 1（1–2） | 1（1–2） |
| native SQLite，260 次交互 | 23（23–24） | 24（23–25） |
| native PostgreSQL，一次写 260 行 | 4（3–4） | 4（3–4） |
| native PostgreSQL，260 次交互 | 356（301–366） | 341（314–362） |
| js SQLite，一次写 260 行 | 7（7–8） | 7（7–8） |
| js SQLite，260 次交互 | 49（48–50） | 50（48–51） |
| js PostgreSQL，一次写 260 行 | 7（7–9） | 7（7–8） |
| js PostgreSQL，260 次交互 | 384（363–440） | 410（363–425） |

各行的范围都重叠，这个测试分不出步前步后的差别。它的行只有三列、没有关系值，宽行与多计算的情形没有测。

**账本 N-62 (8) 的三点**

- N10、N11 补进红测试：`src/computation_write_events_test.mbt` 的 `scheduled triggers and external process timeouts follow rows a computation writes before Skip`，分别看定时触发的负载刷新与外部过程的超时撤销。原探针里编造事件的写法在步后不再生效（`E/controls/compare.txt` 的 N10、N11）。
- 第 42 圈的 F 用带绑定的版本：探针补上绑定 `ah_score` 后运行，F3–F7 的伪造效果步前出现、步后消失（同一输出的 `c42b`）。
- N9 用带绑定的定义重验：`setup` 仍报 `DuplicateComputation("ah_score")`，两库，步前步后相同，到不了任务表。

## 3. 偏离与设计没有写明的取舍

1. **`on_async_scheduled` 钩子的写单列一类。** (I4) 没有列它。钩子返回后再取一次账，随这次输出传播，两处调用都覆盖（N-80 的 Q5）。闭合核对里是 `async_hook(output)` 与 `async_hook(plan)` 两行，各 2 条，都来自本步的新测试。三个非测试实现的函数体都是空的。
2. **输入事件也交副本**（Q3）。设计 (I3) 的括号里只写了事件出参与返回的记录。
3. **写失败时已报出的事件也记账。** `report_write` 用 `defer` 调用，写方法抛错时照样执行。计算接住错误并继续提交时，SQLite 上已经改掉的行会传播；PostgreSQL 的事务此时不能继续。抛错且事务回滚的窗口随上下文丢弃。
4. **`setup` 的窗口取走但不传播。** 初始化按拓扑次序计算每个节点，步前就不传播这里的事件，本步没有改。闭合核对里是 `setup | output` 9233 条。
5. **批量路径现在也带关系目标的附加路由键。** 批量与逐条合用一个传播闭包 `propagate_own_event`。步前批量路径不带这些键；内建的批量计算没有关系目标，不受影响。
6. **深拷贝的私有函数有两份**：`detached_event`（runtime）与 `event_for_callback`（computations），内容相同。合成一份要在 `storage` 或 `runtime` 新增公开函数，我没有加。
7. **三个测试文件在步提交之后。** 跑过变体才看出缺的测试，补上后重跑全部变体。十三个测试都只用步前已有的签名，在 `b3fda4d` 上全红。
   - W11（逐条投递时把内核的事件直接交给 handle）：原有测试都走内建 handle 的回调，那里另有一份副本。补 `ccec5ec` 的五个。
   - W20（框架自己的写排在窗口之前）：原有测试只看两次写都到了，没有看次序。补 `08735b9` 的两个。
   - W14 原来一次撤回全部 19 处，看不出单独一处。补 `374a350` 的六个，断言同一计算的后一次回调读到的仍是原样；再把 W14 拆成逐处撤回，15 处被抓到，余下 4 处见第 8 条。补之前没有逐处跑过。
8. **五份副本没有测试能区分，留着使 (I3) 不依赖别处的写法。**
   - 四处回调是这个计算对该事件的最后一次读取：`real_dictionary.mbt:278`、`state_machine.mbt:695`、`transform.mbt:1270`、`:1295`。调度器那一份副本已经挡住别的读者。
   - 推进自动建宿主缓冲的一份：存储层为新行报事件时已经复制了记录（`ERStorage::ensure_record_by_key_in_tx_inner`）。
9. **聚合回调收到的 `Record` 不是副本，请主 agent 定。** N-80 的 Q3 写「内核此后自己用的一律是原件」，这里字面上不成立。
   - 谓词与取值回调（`CountPredicateFn`、`BoolPredicateFn`、`ValueExtractorFn`、`WeightedValueFn`）收到的是该 handle 自己那份事件副本里的 `record` 或 `old_record`，内建算子随后还读同一个对象（`src/computations/agg_common.mbt` 的 `compute_agg_incremental_step`）。
   - 回调改动它，影响不到被传播的事件、别的 handle 与发件箱，只影响这个计算自己的值。
   - 我没有改：Q3 列的是交出事件的位置，这里交出的是一条记录。要改就是在这几处再复制一次。
10. **`execute_compute_outcome_in_tx` 有三处不用 `apply_return_result_in_tx` 的返回值。** 传入的只有 `EntityRecords` 与 `RelationLinks`，这两支只返回 `None` 或抛错；全局值走 `ComputationOutput::Value`，由调度器写并传播。

## 4. 观察（不在本步改）

1. **全局值**（N-80 要的基线探针，`E/probes/observations.txt`；native 与 js、两库相同）

   | 计算的做法 | 步前 | 步后 |
   |---|---|---|
   | 返回 `Value` | 传播 | 传播 |
   | `set_owned_global_value` 后返回 `Skip` | 不传播 | 不传播 |
   | `set_owned_global_value` 后返回带一条自造全局事件的 `Mutations` | 传播 | 不传播（事件已写不出来） |
   | `set_owned_global_value(n)` 后返回同值的 `Value(n)` | 不传播 | 不传播 |

   第三行是能力上的减少，替代写法是返回 `Value`。第四行说明：替代写法里不能先调 `set_owned_global_value`，因为框架写之前比较旧值，旧值已经等于新值。
2. **应用自己调 `ensure_group_host_by_key` 建的宿主**（N-80 的 Q4，同一输出）。
   - 只有 data-based 求宿主时建的行会传播（下游计数 2）。在 `compute_full`、`compute_incremental`、`apply_event` 里，以及 event-based 求宿主时建的行，下游都不计（宿主 2 行，计数 1）。步前步后相同。交第 (6a) 步。
   - 内建的两处调用（`src/computations/agg_common.mbt:2271`、`:2330`）都在 `resolve_agg_target_ids` 里，只在求宿主时到达。内建聚合的 `kind` 都是 `DataBased`，所以都经过取缓冲的路径，到不了 `EventBased` 分支。
3. **计算把上下文留到自己的调用之外再写**，事件记进账，但要等同一上下文的下一次取账才会被取走，没有下一次就不传播。没有探针，读码得出。
4. **同一个（事件，handle）的几个方法共用一份副本。** handle 在 `plan_incremental` 里改动事件，它自己的 `compute_incremental` 看得到；别的 handle 看不到。

## 5. 向主 agent 提过的问题

一次，五问，答复登记为账本 N-80：取账方法的形状（Q1）；去载荷之后三处签名的形状与批量返回 `false`（Q2）；输入事件是否属 (I3)（Q3）；自动建宿主的缓冲（Q4）；`on_async_scheduled` 钩子的写（Q5）；另报 `set_owned_global_value` 的观察。都照答复做了。

## 6. 进度与下一步

- `ungated-plumbing` 仍为 1（TR-158，`E/gates/m04-initial-8e161af.txt`），本步不改它。
- M-04 保持 `开放`。本步交验收；其后是第 (6a) 步，先交卡片 4。
