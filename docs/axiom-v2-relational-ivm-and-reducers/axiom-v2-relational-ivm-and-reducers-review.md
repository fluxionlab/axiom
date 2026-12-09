# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-06（RecordStateMachineHandle compute_full 写入 fence_property） | 关键技术主张被冻结上游代码证伪：src/core/computation.mbt:890-910 中 RecordStateMachineSpec::all_owned_properties() 仅包含 state_property、owned_properties 与 version_property，刻意不含 fence_property（可由 ExternalProcess 独占或作为外部围栏列）；src/core/compile.mbt:1081-1088 禁止 BindingTarget::Properties 包含非 all_owned_properties() 列；src/runtime/scheduler.mbt:1410-1420 的 apply_record_patch_in_tx 强制拒绝写入非 target allowed_properties 列（抛 ComputationFailed）。按 D-06 在 compute_full 中写入 fence_property=Int(0)（或在 target 未包含 version_property 时写 version_property）将导致带 fence_property 的宿主创建必崩并破坏 ExternalProcess 共管。同类范围：D-06 的 compute_full 与 apply_event 写入列须严格受限于 target 的 allowed_properties。 | closed | d1: 修：修订 D-06，compute_full 与 apply_event 严格仅写入 target allowed_properties（绝不写入 fence_property，仅在 version_property 属于 allowed_properties 时初始化与递增） |
| B-02 | d0 | blocking | D-02、D-06、R-03（ctx.update_old_record_policy 与 old_record_policy 策略） | 与并行独占写目录硬约束冲突且引用不存在的公开 API：src/runtime/protocol.mbt:197 与 src/runtime/pkg.generated.mbti:161-176 显示 ComputationContext::update_old_record_policy 为 src/runtime 包内私有方法，而本任务硬约束禁止修改 src/runtime/。R-03 回退分支「改由 ctx.update_old_record_policy 透传」不可编译，且 D-02（atomic_delta_in_tx）与 D-06（compare_and_set_record_in_tx）的 old_record_policy=... 未明确具体策略。同类范围：src/computations 所有调用 atomic_delta_in_tx / compare_and_set_record_in_tx 处须明确 UpdateOldRecordPolicy（默认 PlanDriven——src/storage/er_storage.mbt:2128-2241 已读 schema.plan() Pass 3 静态活跃列），并将 R-03 回退分支改为仅限 src/computations 内的可行方案（如必要时切 FullSnapshot）。 | closed | d1: 修：修订 D-02、D-06 显式指定 old_record_policy=PlanDriven，并将 R-03 回退分支改为完全在 src/computations 内切换 FullSnapshot，零依赖 src/runtime 私有方法 |
| B-03 | d0 | blocking | D-07（ScopedSequence::reserve_sequence_range 计数器键格式与单批混用不撞号主张） | 关键技术主张被既有实现证伪并带来公共 .mbti 接口返工风险：src/computations/scoped_sequence.mbt:382-629,820,849 中单条记录分配与 initialize_from 播种均经 resolve_canonical_scope_json 将作用域编码为带类型标签的规范 JSON 数组（如 [["merchant_id","string","M1"]]）再拼入 seq_counter_key。若按 D-07 将原始 scope_key 直接传给 seq_counter_key(self.spec.name, scope_key)，将落入不同 _RealDictionary_ 键，既跳过 initialize_from 播种，又在单条创建与 reserve_sequence_range 同作用域混用时导致号段重叠撞号。须在 D-07 明确 scope_key 到 canonical_scope_json 的统一规范化规则（含单维/多维作用域构造辅助）并在 M-03.2 验证单批混用零重叠。 | closed | d1: 修：修订 D-07，新增 encode_scope_key/encode_scoped_sequence_key 与唯一权威 normalize_scope_key_for_spec，将单条分配与批量预留统一到共享 allocate_steps_in_tx，100% 共享 canonical_scope_json 键与 initialize_from 播种 |
| B-04 | d0 | blocking | D-05、R-06（KeyedProjectionHandle 在 PG READ COMMITTED 下并发删除与 upsert_by_key_in_tx 竞态） | 关键并发主张存在未处理竞态窗口：src/storage/concurrency_primitives.mbt:716-783 的 upsert_by_key_in_tx 在 INSERT ... ON CONFLICT DO NOTHING 返回 0 行后执行 find_one_in_tx(..., lock_mode=Some(ForUpdate))；若并发事务恰在两条 SQL 之间删除了该自然键行，将抛出 StorageError::InvalidRecord("upsert_by_key_in_tx conflict did not find existing record ...")。经核 src/runtime/transaction_retry.mbt:98-105 不重试 StorageError::InvalidRecord，且 src/storage/ 属冻结不可改目录。须在 D-05（及 R-06）中明确由 KeyedProjectionHandle 捕获该特定竞态（有界重试 upsert_by_key_in_tx 或转为 RuntimeError::RetryableWriteConflict 交 Controller 重试），否则 M-04.1 PG 并发增删压测会非预期失败。 | closed | d1: 修：修订 D-05 与 R-06，在 KeyedProjectionHandle 内显式捕获 upsert_by_key_in_tx 并发删除引发的特定 StorageError::InvalidRecord 竞态并执行最多 4 次同事务立即重试，未收敛时转为 RetryableWriteConflict 交 Controller 重试，零改动 src/storage |
| N-01 | d0 | note | 设计 §1 计数引用口径 | evidence/d0/e02_and_e03_probes.txt 汇总为 13 项功能门禁（C-01 7 项 + C-02 6 项），设计 §1 行 27 引用其为 14 项（第 14 项为 C-03 的 PR 合入 main 门禁，见 baseline_ci.txt）。建议注明 13 + 1 = 14 以对齐账目引用。 | note | |
| N-02 | d0 | note | D-03、D-04 边界补全建议 | D-03（Min/Max/LatestBy）在 KeyEquiJoin 下应与 D-02 一致监听宿主 host_property 更新触发 FullRecompute 并同步刷新胜出者元数据；D-04（LookupHandle）应兼容 src/core/compile.mbt:839-878 允许的 LookupSpec.join_key/binding.join_key 及 Relation 宿主。 | note | |
| N-03 | d0 | note | D-08 双连接 PG 清理细节 | v2_pg_concurrency_stress_test.mbt 在 @driver.with_isolated_pg_db 内打开第二个 PostgresDriver::open(pg.url()) 时，务必在返回前经 errdefer/close() 关闭第二个连接池，避免残留会话导致 DROP DATABASE 失败。 | note | |
| N-04 | d0 | note | D-05 Relation 目标布局区分 | src/storage/table_map.mbt:3051 仅为 RelationLayout::JoinTable 自动创建 idx_kp_* 物理唯一索引（InlineForeignKey 不建），KeyedProjectionHandle 的 Relation 目标分支应显式区分/守卫两种布局。 | note | |

## d0 首次立项评审结论

- **结论**：`需要修订`（`design-round` 推进为 `1/3`，`status` 保持 `立项中`）。
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：**未通过**（新增 `4` 项经源码实证的阻塞问题 `B-01..B-04`，另有 `4` 项不阻塞的注意事项 `N-01..N-04`）。
  2. **验收契约与编号要求确立方式**：**通过**（`C-01..C-03` 字段齐全，残余容忍为 `0` 与 Task 一致，`REQ-01..REQ-07` 均有明确确立方式）。
  3. **契约真实切片运行、单位成本与估算/硬预算分离**：**通过**（`evidence/d0/baseline_ci.txt`、`e02_and_e03_probes.txt`、`e04_unit_cost_slice.txt` 完整留痕，6 样本实测中位 `0.72s`，估算 `C = 9` 与硬预算分离）。
  4. **风险消除方式与竖切片**：**通过结构要求，但 `R-03`/`R-06` 消除分支受 `B-02`/`B-04` 阻塞需随同修订**（`R-01`/`R-02` 已在立项期退休，`M-01` 为真实竖切片且先建判定器底座）。
- **放行要求**：主 agent 执行「再设计」（先 `snapshot design-d0`），对 `B-01..B-04` 逐项修订设计对应决策与风险分支（或凭源码/实验证据反驳），通过 `ledger set` 登记处置并重提 `d1` 独立评审。

## d1 首次立项评审结论

- **结论**：`通过`（`status` 推进为 `实现中`，`next-step` 设为 `M-01.1`，放行进入实现期）。
- **`diff design-d0` 与 `B-01..B-04` 逐项核验**：
  - **`B-01`（`closed`，核验成立）**：`D-06` 已将 `compute_full` 与 `apply_event` 的写入列严格限定在 `target` 的 `allowed_properties` 内，仅当 `version_property` 属于 `allowed_properties` 时初始化与自增，绝不写入 `fence_property`（只读 CAS 守卫），与 `src/core/computation.mbt:890-910`、`src/core/compile.mbt:1081-1088`、`src/runtime/scheduler.mbt:1410-1420` 完全一致。
  - **`B-02`（`closed`，核验成立）**：`D-02`、`D-06` 已明确向 `atomic_delta_in_tx` 与 `compare_and_set_record_in_tx` 传入 `@storage.UpdateOldRecordPolicy::PlanDriven`（核验 `src/storage/pkg.generated.mbti:230,238,750-751`），`R-03` 回退分支改为完全在 `src/computations/` 内切 `@storage.UpdateOldRecordPolicy::FullSnapshot`，零依赖 `src/runtime` 私有方法。
  - **`B-03`（`closed`，核验成立）**：`D-07` 已通过 `encode_scope_key` / `encode_scoped_sequence_key` 与唯一权威 `normalize_scope_key_for_spec` 将批量预留与单条分配统一到同一 `canonical_scope_json` 计数器键，共享 `allocate_steps_in_tx` 与 `initialize_from` 播种（核验 `src/computations/scoped_sequence.mbt:382-629,844-915` 及 `src/runtime/pkg.generated.mbti:175,287,308`）。
  - **`B-04`（`closed`，核验成立）**：`D-05` 与 `R-06` 已在 `KeyedProjectionHandle` 内显式捕获 `upsert_by_key_in_tx` 并发删除竞态抛出的特定 `StorageError::InvalidRecord`（核验 `src/storage/concurrency_primitives.mbt:770-783` 不中止 PG 事务），执行最多 4 次同事务立即重试，未收敛时转为 `RuntimeError::RetryableWriteConflict` 交 `Controller::dispatch` 重试（核验 `src/runtime/pkg.generated.mbti:38` 与 `src/runtime/transaction_retry.mbt:98-105`），零改动 `src/storage/`。
  - **关联上游符号复核**：`Controller::register_computation_binding_factory`、`TimerScheduleRequest::new`、`DecimalValue::{zero,add,sub,mul,div_trunc,compare,numeric_eq,from_int64}` 均已在冻结 `.mbti` 中确认存在。
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：**通过**（`B-01..B-04` 全部闭合并经源码核验成立，未引入新阻塞项）。
  2. **验收契约与编号要求确立方式**：**通过**（`C-01..C-03` 字段齐全、残余容忍为 `0`，`REQ-01..REQ-07` 均写明确立方式）。
  3. **契约真实切片运行、单位成本与估算/硬预算分离**：**通过**（`evidence/d0/*` 完整留痕，估算 `C = 9` 与硬预算分离）。
  4. **风险消除方式与竖切片**：**通过**（`R-01..R-02` 已退休，`R-03..R-07` 均有明确消除方式与归属里程碑且不越界目录；`M-01` 为真实竖切片且先建判定器底座）。
- **下一步**：已通过 runner 将状态头置为 `status: 实现中`、`next-step: M-01.1`，并在验收记录写明 `M-01.1` 的判定标准、预期与预计投入。
