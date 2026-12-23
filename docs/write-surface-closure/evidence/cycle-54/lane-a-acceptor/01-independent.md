# 第 54 圈 A 路验收：校准 6 行的独立裁定（M-04 第 (8) 步首步）

验收者，Claude Opus 5.6（`claude-opus-5-6`，新起）。本文件在打开提案、步提交的内容与工作者的证据之前写下并单独提交。

## 读入用的提交号

- 提案提交 `d67ace4`，步提交 `e2e8209`，步提交的父提交 `e517a49`（派发给出）。起点 `5e219b3`。
- 已锁定的行与附录 H、附录 F 读 `e517a49` 上的 `population.md` 与 `population-additions.md`；这 6 行在该提交上归类栏是「未归类」，依据为空。
- 源码读 `39cf46a` 的 `src/`，下面的位置都取自它。
- 提交之前看过的只有提交标题、文件名与改动统计，以及上面的内容。没有打开 `proposal.md`、本圈的 `retro-entry.md`、`e2e8209` 的改动内容和 `evidence/cycle-54/lane-a/` 下的任何文件。

## 裁定

六行都归「由声明驱动的框架写」，处置「不关闭」，都不带待落地的前提：属主只能来自声明的几处（D-04、D-11、D-12、D-13、D-19）在 `39cf46a` 上都已落地。只有 TR-148 与附录 H 的暂定类别（内核跨包管道）不同。

### TR-032 `OutboxEngine::reclaim_expired_leases`（`src/async_computations/outbox.mbt:3562`）

- **写什么。** 自己的一条 `UPDATE`（`:3615` 的 `driver.execute`），表是常量 `_Outbox_`（`outbox_table_name`，`managed_effects_ddl.mbt:3`）。只改 `status`、`lease_owner`、`lease_expires_at_ms`、`available_at_ms`、`updated_at_ms` 五列，只改 `status = Leased` 且租约到期的行。不建行，不删行，不改载荷，不写实体或关系。
- **谁选定。** 表、列、变更种类都写死在内核里。调用方给的是：主题筛选（作参数绑定，不拼 SQL）、`now_ms`、driver。
  - 主题不对照声明，但它只进 `WHERE`，只能缩小行的范围。
  - `now_ms` 可以给得很大，从而提前收回没有到期的租约。这是取值，不是写集。
  - driver 是调用方自己的，属 OOS-05 的残余；接收者 `OutboxEngine::new` 公开，只持有 schema。
- **凭什么声明。** `_Outbox_` 的行只由内核按 schema 声明的发件箱（`before_commit`，主题取自声明 `spec.topic`）与外部过程（`proc.outbox_topic`）写入；本行只推进这些行的投递状态。
- **不经 D-19 的规则**：它不替计算写入。P1 里它不在入口的可达集之内才对；若出现，应在排除表。
- **附录 F**：不引用任何一行（不经存储写方法）。

### TR-054 `CountHandle :: compute_incremental`（`src/computations/count.mbt:240`）

- **写什么。**
  1. 目标是实体上的单个属性、且可以下推时：`apply_sql_atomic_delta_in_tx`（`:282`）→ `ComputationContext::atomic_delta_owned`（TR-160，`agg_common.mbt:809`），给宿主一行的目标列加一个增量。
  2. 跨连接表统计时逐边的状态：`compute_agg_delta` → `compute_agg_incremental_step` → `write_agg_join_item_state`（`agg_common.mbt:5372`、`:5428`）→ `ComputationContext::set_internal_state`（TR-147）。键族是 `JoinItem`，属主是本计算的 id。
  3. 其余分支返回 `Value`、`Skip` 或 `FullRecomputeFallback`；`Value` 由调度器写（OV-001、TR-165 至 TR-168 的路径），不是本行自己的写。
- **谁选定。** 实体与列取自 handle 的 `target_scope`，但它不是凭据：TR-160 以上下文里钉住的属主问 `authorize_computation_write(RecordColumns)`，不在目标之内就拒绝。`CountHandle::new` 是公开的，应用自造一个目标不同的 `CountHandle`，在自己计算的上下文里调本方法，也写不出那条计算的目标。宿主的行 id 由事件推出，增量是值。
- **凭什么声明。** 绑定到 `Property` 的 `Count` 声明；属主经工厂一路钉住（D-11 (ii)，`protocol.mbt:1714`）。
- **附录 F**：`ERStorage::atomic_delta_in_tx`（碰到外键列就报错，没有别的对象）、`ERStorage::set_global_value_in_tx`。没有级联。
- **P1**：经的写声明是 TR-160 与 TR-147，都是停止点。**P2**：「列」一种（`src/computation_write_authorization_test.mbt:1028`、`:1089`）与「内部状态」一种（`src/runtime/state_authorization_wbtest.mbt:168`）。

### TR-071 `ScopedSequenceHandle::reserve_sequence_range`（`src/computations/scoped_sequence.mbt:2315`）

- **写什么。** 自开 `ReadCommitted` 事务，只写 `_RealDictionary_` 里这条序列、这个作用域的计数器一行：没有时按种子插入（`:2158`，TR-148），再加增量（`:2171`，TR-149）。没有事件，不传播，不写任何实体行。冲突时重试，至多 6 次。
- **谁选定。** 规格来自 handle，而 `ScopedSequenceHandle::new` 公开，所以规格由调用方给。写之前有两道核对：
  - `owner_of_declared_sequence`（`:2295`）要求 schema 里有一条绑定，它的规格与交来的**完全相等**，否则在开事务之前报错；属主取自那条绑定；
  - `allocate_steps_in_tx_for_spec`（`:2107`）再核对一次 `ctx.declared_sequence() == Some(spec)`。
  - 键由属主声明的序列名拼成（`own_state_key`），调用方只给作用域的值与个数。
- **凭什么声明。** `ScopedSequence` 绑定；任务文件 P-1 点名 `reserve_sequence_range` 归这一类，D-19 (d) 的「规格须等于声明的那一条」在本提交上成立。
- **schema 从哪里来**：取自调用方给的 `ERStorage`。`ERStorage::new` 公开，调用方可以拿另一个 schema 与自己的 driver。这等于自带 driver 直接写库，归 OOS-05，不改变本行。
- **附录 F**：`ERStorage::atomic_compare_and_set_global_in_tx`、`ERStorage::atomic_increment_global_in_tx`，对象都只是给定键的一行。
- **P1**：经的写声明是 TR-148、TR-149。**P2**：「内部状态」一种，含 `SequenceCounter`。
- **牵连。** 它是 HX-001、HX-080、HX-081 的消费者。它是保留类，按 B (3a) 不能作它们的前提；那三行按剩下的写归类。

### TR-148 `ComputationContext::atomic_compare_and_set_internal_state`（`src/runtime/protocol.mbt:738`）

- **写什么。** `_RealDictionary_` 的一行，经 `ERStorage::atomic_compare_and_set_global_in_tx`：值等于期望值时写入，没有时按默认值处理。
- **谁选定。** 调用方给键族与子键（`InternalStateSlot`）、期望值、新值。属主不由调用方给：`own_state_key`（`:646` 一带）先问规则（`InternalState(family)`），再由 `state_namespace_owner` 从钉住的属主得出命名空间；`SequenceCounter` 一族只有绑定正是该序列的计算才有。没有属主的上下文（钩子的）一律拒绝。编码是单射（`src/storage/internal_state_key.mbt:241`–`:280`），子键里的任意文本出不了命名空间。
- **凭什么声明。** 在运行的那条计算绑定（它的 id；序列是它声明的序列名）。
- **为什么不是「内核跨包管道」。** 签名不带 `@kernel.Cap`，是公开给应用计算的能力。D-19「内部状态键、定时器与围栏」定了怎样判：对象由钉住的绑定求出的，保持公开。暂定类别是命名空间落地之前写的。
- **附录 F**：`ERStorage::atomic_compare_and_set_global_in_tx`。
- **P1**：它自己是停止点（体内先问规则）。**P2**：`state_authorization_wbtest.mbt:168`（逐个方法、逐个键族，正反都有）。
- 非测试调用点 1 处：`scoped_sequence.mbt:2158`。

### OV-002 `ComputationOutput::RecordPatch`（`src/runtime/protocol.mbt:105`）

- **写什么。** 内核对计算运行的那一行：改补丁里值不同的列；补丁含 `_isDeleted_` 为真时删掉这一行。两处应用：
  - 调度器 `apply_computation_output`（`scheduler.mbt:1562`）→ `apply_record_patch_in_tx`；目标不是 `Property` 或 `Properties` 时报错；
  - 迁移重算 `apply_migration_computation_output_in_tx`（`recompute_executor.mbt:2699`）→ `write_computation_columns_in_tx`；目标不是这两种时不写。
- **谁选定。** 记录名取自钉住的目标。列由计算选，两处都在写之前以 `RecordColumns` 问规则：每一列，包括 `_isDeleted_`，都要在声明的目标之内（列名重复声明在 `Schema::compile` 已拒）。哪一行由计算的 `resolve_target_ids` 选，值由计算给，按 P-1 (a) 不影响归类。
- **补丁此后不变。** 返回时由钉住的包装复制（`PinnedHandle` 各方法的 `.settled()`，`protocol.mbt:318`、`:1843`–`:1889`）；核对与写入用的是同一份键表与同一份内核持有的补丁。这一条依赖 `1f9de22` 至 `e517a49` 的修复；修复若退回，本行的类别不变，但「返回之后改不了」一句要重判。
- **凭什么声明。** 绑定的 `Property` / `Properties` 目标；硬删除凭目标里声明了 `_isDeleted_`（D-13 (i)）。
- **附录 F**：`ERStorage::update_in_tx`、`ERStorage::update_relation_by_id_in_tx`、`ERStorage::delete_in_tx`（级联是生命周期后果，由声明决定）、`ERStorage::delete_relation_in_tx`。`update_in_tx` 的 K4（外键列）在这里到不了，除非目标自己声明了它，而编译已拒绝一列两个属主。
- **P1**：`apply_record_patch_in_tx`、`write_computation_columns_in_tx`。**P2**：「列」的输出一侧（`computation_write_authorization_test.mbt:1860`、`:1873`、`:1886`、`:1905`）。

### SC-015 定属主位置，`Scheduler::initialize_all_with_async_hooks`（`src/runtime/scheduler.mbt:1681`）

- **这一处做什么。** `ctx.with_owner_scope(Some(ComputationOwner::of_handle(handle)))`：给每个 handle 初始化时所用的上下文定属主。它自己不写，它决定其后的写归谁。
- **属主从哪里来。** `handle` 取自调度器的私有数组。三个来源都由 `resolve_schema_handles`（`protocol.mbt:1971`）解析并包成 `PinnedHandle`：
  - 工厂：id 与目标取自绑定，自报的目标只作核对（`:1714`）；
  - `register_declared_handle`：须有同一目标的异步绑定，否则 `setup` 失败；属主取绑定的；
  - `register_handle`：带 `@kernel.Cap`，非测试调用方只有 `Controller::register_computation`（同样带 `@kernel.Cap`），它没有非测试调用方。
  - `Scheduler::new`、`new_with_schema` 与本方法都带 `@kernel.Cap`，模块之外不能拿自造的 handle 来运行。
  - `of_handle` 与 `with_owner_scope` 各复制一次，目标数组不与应用共享。
- **为什么不写「加闸」。** 契约 1 C 类「点名的读法」：决定写的是所在的符号，不是这一处位置。这一处的归类就是它给出的属主凭什么，答案是绑定的声明。
- **写集**：它自己没有。经它定的属主所做的写，归计算上下文的各写方法与输出变体各行；初始化时宿主行由内核逐行遍历目标记录得到，只补还没有值的列。
- **P2**：`write_authorization_wbtest.mbt:865`（上下文的属主不随交来的值改变），`src/runtime/computation_owner_pinning_test.mbt`、`computation_handle_id_pinning_test.mbt`。
- 同形的行：SC-016、SC-017（派发时的两处），构造相同；是不是孪生由它们各自的裁定步核对。

## 每行依赖的声明（`M4` 再移动时据此判定沿用）

| 行 | 依赖的声明 |
|---|---|
| TR-032 | `OutboxEngine::reclaim_expired_leases`、`resolve_outbox_topic_filter`、`append_outbox_topic_clause`、`outbox_table_name` |
| TR-054 | `CountHandle` 的 `compute_incremental`；`apply_sql_atomic_delta_in_tx`、`compute_agg_delta`、`compute_agg_incremental_step`、`write_agg_join_item_state`、`set_internal_state_in_tx`；`ComputationContext::atomic_delta_owned`、`set_internal_state`；`authorize_computation_write` |
| TR-071 | `ScopedSequenceHandle::reserve_sequence_range`、`owner_of_declared_sequence`、`ComputationOwner::of_sequence`、`allocate_steps_in_tx_for_spec`、`sequence_of_owner`、TR-148 与 TR-149 的方法 |
| TR-148 | 该方法、`own_state_key`、`state_namespace_owner`、`sequence_of_owner`、`authorize_computation_write`、`internal_state_key` |
| OV-002 | `ComputationOutput::settled`、`PinnedHandle` 的四个转发、`apply_computation_output`、`apply_record_patch_in_tx`、`hard_delete_host_in_tx`、`apply_migration_computation_output_in_tx`、`write_computation_columns_in_tx`、`authorize_computation_write` |
| SC-015 | `Scheduler::initialize_all_with_async_hooks`、`ComputationOwner::of_handle`、`ComputationContext::with_owner_scope`、`resolve_schema_handles`、`build_handle_from_binding` |

其中被 `1f9de22` 至 `e517a49` 改过的文件：`protocol.mbt`、`scheduler.mbt`、`controller.mbt`、`recompute_executor.mbt`。

## 判断数（我的计法，未看工作者的）

6 行，每行 1 个，没有孪生：6 个判断。
