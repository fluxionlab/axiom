# 第 43 圈 B 路验收者的独立判断：R-10 判据（读工作者材料之前）

本文件在打开工作者的任何材料（`proposal.md`、`retro-entry.md`、`README.txt`、`criterion.md`、`full-tree/`、`instrumentation/`、`probes/`）之前写成并单独提交。

## 0. 所用提交号与读序

- 提交号取自派发说明，没有运行 `git log`：起点（派发提交）`6fc6214`；步提交 `df77769`、`312f0c4`；提案提交 `P` = `3924d36`，`P^` = `312f0c4`。
- 结构核对：`git diff --name-only 3924d36^ 3924d36` 恰为本路 `proposal.md` 与 `retro-entry.md`；`git diff --name-only 6fc6214 3924d36 -- src` 为空（工作者不改 `src/`）。
- 判据：第 42 圈 B 路 `acceptance.md`「下一步要达成的结果」、`facts.md` 第 2 节、该圈验收者 `acceptor/01-independent.md` 第 3 节；设计状态头 `next-step`（B 路一段）、R-10、D-13 (iii)；任务文件「运行期补充结论八」。
- 事实：源码读 `P^` = `312f0c4` 的 `src/`，在本角色暂存子目录的普通克隆里检出（`git diff --quiet 6fc6214 312f0c4 -- src` 退出 0）。

**读序偏离（如实记）。**
1. 为核对工作者不改 `src/`，本角色运行过 `git diff --name-only 6fc6214 312f0c4`，看到了步提交里的文件名（`README.txt`、`criterion.md`、`full-tree/` 下的 `nontarget-by-computation-native.txt`、`summary-base.txt`、`summary-c1-js.txt`、`summary-c1-native.txt`、`w43-c1-native-uniq.txt`、两个脚本；`instrumentation/c1.diff` 与三个 `inst_*.py`、`make-tree.sh`；`probes/` 下四个文件）。由文件名可知工作者交了一条名为 `c1` 的候选，并有一份按计算分列的非目标事件统计。派发说明要求独立判断之前不运行 `git diff`，这一条没有做到。没有打开这些文件。
2. 本角色读源码期间收到主 agent 的一条补量请求（各事件通道上「内核记录的写入事件」与「计算回传的事件」的三类计数）。其中一句提到工作者的统计只覆盖回传非空的调用。这透露了工作者的判据与「内核记录的写入事件」相比对。下面第 2 节候选 K1 的思路（逐上下文记账、回传须是账上的子多重集）在收到这条消息之前已经形成：它来自本节以下读到的 `emitted` 数组由调用方持有、存储写方法往里推事件这一事实。如实记下，由下一个独立角色判断。

## 1. 读码事实（`312f0c4`）

1. **事件从哪里来。** `RecordMutationEvent` 是 `pub(all)`（`src/storage/types.mbt:300`），`Record.fields` 是公开的 `Map`（`types.mbt:237`–`:240`）。上下文的写方法都要调用方传入 `emitted : Array[RecordMutationEvent]`，由存储往里推本次写的事件（`src/runtime/protocol.mbt:625`–`:950`：`create_owned_entity`、`update_owned_entity`、`upsert_owned_entity_by_key`、`delete_owned_entity`、`create_owned_relation`、`update_owned_relation_by_id`、`delete_owned_relation`、`update_owned_property`、`atomic_delta_owned`、`compare_and_set_owned`、`compare_and_set_relation_owned`；`advance_external_process_fence` 只在钩子上下文可用）。数组由计算持有，内核不保留副本。
2. **内建计算不自造事件。** 非测试代码里构造 `RecordMutationEvent` 的位置：存储（`er_storage.mbt`、`filtered_views.mbt`、`concurrency_primitives.mbt`、`relation_writes.mbt`），`runtime` 的框架路径（`scheduler.mbt:1606` 全局值、`post_commit.mbt:1038`、`compliance.mbt:331`、`controller.mbt:1778`、`idempotency.mbt:863`、`atomic_baseline.mbt:180` 改写业务事务里的事件、`scheduler.mbt:1226` 探针），`async_computations`（`handle.mbt:228` 全局值、`engine.mbt:1120` 任务表、`scheduled_trigger.mbt:4167`），`migration/recompute_executor.mbt` 的迁移自身路径。`src/computations/` 里没有。所以内建计算的 `Mutations` 只能是它经上下文写方法拿到的存储事件，或它的子集。
3. **事件通道的入口**（不核对内容，原样推进传播）：
   - C1 `ComputationOutput::Mutations`（OV-003）：`apply_computation_output`，`scheduler.mbt:1534`–`:1541`；所有调度器路径（初始化 `:1748` 起、传播 `:2017`、`:2073`、`:2274`–`:2347`）都经这里。
   - C2 `compute_batch_incremental`：`scheduler.mbt:2205`–`:2223`，返回的事件直接 `events.push`、路由，并以事件的 `record_id` 作宿主调 `on_sync_output_produced`（TR-008）。内建实现只有 Count、Summation，事件来自 `atomic_delta_owned`（`agg_common.mbt:799`–`:820`、`:1014`–`:1036`）。
   - C3 OV-010 `SyncMutations`：`handle.mbt:293`–`:294` 转为 C1。`SyncEntityRecords`/`SyncRelationLinks` 由框架经上下文写方法执行后也包成 `Mutations`（`:295`–`:314`）。
   - C4 OV-017 `Resolved` 路径：`handle.mbt:351`–`:352` 转为 C1；`NoOp` 转为空的 `Mutations([])`（`:353`–`:356`）。
   - C5 OV-017 `handle_async_return` 路径：`engine.mbt:832` 新建 `ComputationContext::new(active_owner=Some(target))`，回调拿到它；`apply_return_result_in_tx` 的 `Mutations` 分支原样推入 `emitted`（`handle.mbt:182`–`:186`），同一个 `emitted` 里还有 `Value` 分支框架合成的全局值事件（`handle.mbt:228`）与 `EntityRecords`/`RelationLinks` 的存储事件。随后 `propagate_mutations_in_tx` 与 `notify_before_commit_in_tx`，不跑第一阶段。
   - C6 迁移重算：`recompute_executor.mbt:2854`–`:2857` 原样收下；上下文由 `ComputationContext::new(active_owner=Some(target))` 建（`:4276`、`keyset_batch.mbt:1589`、`:1686`）。
   - C7（派发名单之外）**应用注册的 `RuntimeHook` 返回的事件**：`RuntimeHook` 是 `pub(open)`（`protocol.mbt:1710`），`Controller::register_hook` 公开（`controller.mbt:1298`）；`after_propagation_before_finalize` 的返回值原样进入第一阶段波次并传播（`controller.mbt:3021`–`:3049`、`:1686` 起）。内建实现中只有外部过程返回事件，来自 `advance_external_process_fence` 的存储写。人口行 HX-074 是这个 trait 方法（交出句柄一栏）。它与 C1 同类：一段内核之外的代码交来事件，内核不核对。
4. **事件的下游后果**（第 42 圈已核实，此处只列判据要拦的）：TR-026 发件箱行、TR-037 定时行、TR-016 宿主围栏推进与 TR-017 派发命令、TR-010 任务行、TR-008（C2 以事件 id 作宿主）、`_InteractionEvent_` 交互名过滤（伪造的交互事件，A2）与 TR-016 的交互触发、`Controller::dispatch` 写 `result_ids_json`（`controller.mbt:3634`–`:3650`，取本事务全部事件的 `record_id`）。
5. **合法的非目标事件**都由存储在一次写里推进同一个 `emitted`：级联（关系连线、依赖实体、视图行，`er_storage.mbt:3722`、`:4039`–`:4085`、`:4696`）、视图成员进出（`filtered_views.mbt`）、连接关系视图、内联外键置空（`er_storage.mbt:3781` 起）、跨实体视图（`:799`–`:825`）。自动建宿主（`ensure_group_host_by_key`，`protocol.mbt:786`）的事件进 `auto_created_host_events`，不经 `Mutations`。

## 2. 本角色对判据的判断

**「属于该计算声明范围的真实改动」可以拆成两半。** (i) 事件对应一次真实的写：它是存储为一次写报出的事件，内容未被改动，且没有被重复报告；(ii) 该写在该计算的声明范围内。(ii) 已由写方法的属主守卫负责（D-11、D-13、D-19），宽于属主的写是 D-11 (iv)、D-13 (iv) 的缺陷，不属 R-10。所以 R-10 的判据只需证明 (i)，并把 (ii) 交给授权规则；判据本身不该再按 `record_name` 与目标比对（F-16 已证伪那条）。

**候选 K1：逐上下文的写入账（本角色认为应当成立的判据）。**
- 内核在每个交给计算的上下文里记账：每次写方法调用之后，把存储本次推进 `emitted` 的那一段**按值拷贝**（深拷贝 `Record`）记入该上下文的账。
- 在每个通道的入口，计算交来的每条事件必须能在账上按结构相等找到一条未被消耗的记录，找到即消耗；找不到即拒绝（整次传播失败回滚）。即：交来的事件是账的子多重集。
- 按值拷贝与结构比较是必需的：`Record.fields` 是公开可变的 `Map`，只按引用记账时，计算可以在存储推进之后改事件的字段（例如改围栏列或到期列）再交出，引用相同而内容已伪造。消耗是必需的：否则同一条真实事件可以重复交出，发件箱等钩子对每条事件各写一行。
- 账按上下文而不是按事务：否则计算可以把上游传来的、别的计算或交互写出的真实事件（它在 `apply_event` 的参数里拿到）原样交出，引起重复的钩子写；只比对库里现状的判据拦不住这种重放。

**K1 在各通道上的判断（预测，待运行核对）：**

| 通道 | 账在哪个上下文 | 内建产出能否通过 | 伪造能否被拒 |
|---|---|---|---|
| C1 OV-003 | 调度器每秩的 `handle_ctx`（`with_owner_scope`，同一秩的多次调用共用；须在 `with_owner_scope` 处新建账） | 能：内建的 `Mutations` 都是写方法拿到的存储事件或其子集 | 能：F5 的伪造 Create/Delete/Update 与伪造交互事件不在账上 |
| C2 批量 | 同 C1 的 `handle_ctx` | 能：Count、Summation 的事件来自 `atomic_delta_owned` | 能 |
| C3 OV-010 | 同 C1（`execute_compute_outcome_in_tx` 拿到的就是调度器的上下文） | 能：`SyncEntityRecords`/`SyncRelationLinks` 经上下文写方法 | 能：F3、F7 |
| C4 OV-017 R | 同 C1（`async_return` 拿到同一个上下文） | 能；`NoOp` 是空集 | 能：F6 |
| C5 OV-017 H | `engine.mbt:832` 新建的 `comp_ctx`；核对只能放在 `Mutations` 分支（同一 `emitted` 里有框架合成的全局值事件，不在账上，不能整体核对） | 能 | 能：F4 |
| C6 迁移 | 迁移建的上下文 | 能（同 C1） | 能 |
| C7 钩子 | 第一阶段的 `phase1_ctx` | 能：外部过程返回的是 `advance_external_process_fence` 的存储事件 | 能 |

- 伪造的交互事件（A2）：`record_name` 是交互事件实体的事件不在任何计算上下文的账上（计算的属主不会是交互事件实体），被拒；交互名过滤与 TR-016 交互触发因而只看到真实交互事件。
- `result_ids_json`：伪造事件被拒后它只含真实写的 id。不需要单列判据。
- 内建非目标事件（级联、视图、连接关系、内联外键置空、跨实体视图）：都是存储推进同一 `emitted` 的那一段，在账上，通过。自动建宿主不经 `Mutations`，不受影响。

**我预期的风险点（要由运行判定，不是结论）：**
1. 存储在一次写里是否会改动 `emitted` 中先前已有的元素（只截取「本次推进的那一段」会漏）。读到的 `atomic_baseline.mbt:180` 的改写在业务事务路径上，不在上下文写方法里；存储内部未逐一核对。
2. 有没有内建计算交出的事件与存储推进的内容不同（例如自己改 `changed_keys` 或 `old_record`）。按第 1 节第 2 条读码判为没有。
3. 有没有内建计算写了却没有全部交出（交出子集或 `Skip`），例如 `agg_common.mbt:816` 在 `updated` 为空而 `events` 非空时返回 `Skip`。这不使 K1 失败（子集通过），但说明「交出 = 账」这一更强的形态（内核丢弃计算的列表、直接以账为输出）可能改变既有行为，要单独计数。

**R-10 分支的预期。** 若上面三个风险点在全树上不成立，K1 落在「存在一条全树通过、且能拒绝伪造事件对照的判据」一支，不需要改写内建计算。C7 是派发名单之外的同类通道，判据应一并覆盖；不覆盖时，应用注册的钩子仍可交出伪造事件驱动同样的钩子写（经第一阶段之后的传播与 `before_commit`）。

**对工作者的候选，本角色将核对的判别点：** (a) 账是按值还是按引用（改字段后交出能否被拒）；(b) 是否消耗（同一条真实事件交两次能否被拒）；(c) 账是否按上下文（重放上游事件能否被拒）；(d) C5 的核对位置是否只在 `Mutations` 分支；(e) C2、C6、C7 是否覆盖；(f) 第 42 圈 F1–F7、F4b、A2 的正反对照与内建非目标事件情形。
