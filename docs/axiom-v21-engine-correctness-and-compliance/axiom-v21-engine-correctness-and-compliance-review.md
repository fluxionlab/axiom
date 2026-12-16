# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-04（BusinessTransactionScope 钩子触发与同事务 atomic_* 基线快照合并） | 三重根因缺陷导致核心目标 1 / REQ-04 不可达：(1) ExternalProcessEngine 采用两阶段钩子（Phase 1 after_propagation_before_finalize 由 Controller::run_phase1_hooks_and_propagate_once 触发以自增 attempt_fence 并暂存 pending_by_tx；Phase 2 before_commit 仅消费 pending_by_tx，见 src/async_computations/external_process.mbt:751-1035 与 src/runtime/controller.mbt:2490,3441），D-04 #1 仅调用 notify_before_commit_in_tx 而漏掉 run_phase1_hooks_and_propagate_once，且未向直接写方法的 sched.propagate_with_async_hooks 透传 full_old_record_entities=Some(dyn_full)，导致 BusinessTransactionScope 直接写无法触发 ExternalProcessSpec；(2) 未明确 bt.dispatch 失败回滚 SAVEPOINT 调用 notify_rollback(tx_id)（src/runtime/business_transaction.mbt:393 清空 pending_by_tx）与 direct_events Phase 1/2 时序以及 SAVEPOINT 边界下 direct_events 与 tx_baseline_snapshots 的水位裁剪契约；(3) D-04 #2 仅在 old_record 非空时替换 old_record，未将 atomic_* 改写字段（及相对基线变更字段）并入 ev.changed_keys，也未处理 BlindSetUpdate（old_record == None）情形；而 src/async_computations/scheduled_trigger.mbt:1038-1135 直接依赖 ev.changed_keys 判断控制列变更，漏并 changed_keys 将导致非本地 match_exp 或盲更新下定时器漏重排。 | closed | d1: 已修订 D-04：直接写全部透传 full_old_record_entities=Some(dyn_full)；外层提交前统一先跑 Phase 1 (run_phase1_hooks_and_propagate_once) 再跑 Phase 2 (before_commit)，明确 bt.dispatch SAVEPOINT 回滚与 direct_events 隔离及 with_savepoint 水位裁剪；atomic_* 基线合并强制 FullSnapshot（覆盖 BlindSetUpdate）并将 atomic 字段与实际差异列并入 ev.changed_keys。 |
| B-02 | d0 | blocking | D-02 #2（ERStorage::delete_in_tx_with_ledger Phase 3 根表 match_exp 重验） | 核对 src/storage/er_storage.mbt:3175-3320 可见，delete_in_tx_with_ledger 在 Phase 3 删除根表前，Phase 2a 已删除连接表关联行并置空存活外键、Phase 2c 已置空死亡行间内联外键、Phase 3 先删除 is_target_reliance 级联子表再删根表。若按 D-02 #2 在 Phase 3 根表 DELETE 无条件附加原 match_exp 并按 RETURNING id 静默跳过未命中行：(1) 凡 match_exp 含关系谓词或被 Phase 2c 置空的外键列，Phase 3 重验必误判 false 破坏正常单线程删除与既有测试；(2) 若纯本地 match_exp 在 Phase 3 未命中，子级联行与连接表边已被物理删除，静默跳过发事件会留下半删除损毁数据。须明确 Phase 0 根预查询 ForUpdate 已在 PG READ COMMITTED 锁定根行并重算完整 effective_match，Phase 3 仅对无关联/无 Phase 2c 置空列依赖的纯本地标量谓词附加重验，且若已执行子级联删除后根行实际删除数不足须抛 RetryableWriteConflict 回滚重试而非静默跳过。 | closed | d1: 已修订 D-02 #2：明确 Phase 0 根预查询 ForUpdate 锁定与完整重验语义；Phase 3 根表 DELETE 仅在 effective_match 为纯本地标量谓词且不引用 Phase 2c 已置空外键列时附加重验；若已有前置关联/外键/子级联删除副作用且根行实际删除数不足，抛 RetryableConflict(40001) 回滚整笔事务重试，绝不留存半删除状态。 |
| B-03 | d0 | blocking | D-05 #3（ExternalBlobStore::delete 执行时机自相矛盾且 SubjectErasureReport 公共结构体变更未定） | 违反设计文档要求 3（只保留一个方案）及事务回滚安全/公共 API 兼容红线：(1) D-05 #3 结论第 101 行写“在事务内（或与事务同步的 Phase B/E）自动调用 store.delete”，与同条返工后果第 114 行“放在事务 COMMIT 之后”直接矛盾；核对 src/runtime/v2_compliance_secret_pii_test.mbt:1980，PiiErasureHook 失败或 PG 40001 重试会回滚 DB 事务，若提交前删除无事务回滚能力的 ExternalBlobStore 对象将造成永久数据损毁，须唯一拍板为“事务内 Phase B 采集 ExternalBlobDescriptor -> Phase E 经 PiiErasureHook::on_erase_subject_with_context 透传 -> 事务 COMMIT 后立即调用 store.delete 回收”；(2) 第 101 行对 pub(all) struct SubjectErasureReport（src/runtime/pkg.generated.mbti:649）是否新增字段留作待定推给工作者，须在立项期拍板唯一向后兼容方案。 | closed | d1: 已修订 D-05 #3：消除前后矛盾，唯一拍板为事务内 Phase B 采集 ExternalBlobDescriptor -> Phase E 经 PiiErasureHook::on_erase_subject_with_context 透传 -> 事务 COMMIT 后立即调用 ExternalBlobStore::delete 回收；同时唯一拍板保持 pub(all) struct SubjectErasureReport 字段完全不变以零破坏兼容。 |
| N-01 | d0 | note | D-09 #1（Schema::derived_fields 缓存） | src/core/schema.mbt:405-417 中 is_derived_entity 与 is_derived_relation 同样每次线性重算数组（被 DerivedFieldGuard::from_schema 在关系循环内调用，呈 O(R^2)），建议在 Schema::compile 缓存 derived_fields 时一并缓存 derived_entity_set 与 derived_relation_set。 | note | |
| N-02 | d0 | note | D-09 #3（B2 跨方言行解码全路径闭合） | 立项普查 evidence/d0/exp_04_05_06.txt 第 74 行显示 src/storage/atomic.mbt:486 调用 normalize_value_for_column 而非 self.decode_value_for_column，可能在 Decimal/Custom 列绕过解码器，B2 全路径闭合时请一并核查修正。 | note | |
| N-03 | d0 | note | D-09 #5 与 D-07 #2（索引降级对账与多绑定 auto_create_host） | src/migration/catalog.mbt:1919（catalog_secondary_index_matches_spec）与 ddl_executor.mbt:212 均调用 compile_managed_index_ddl，实现索引降级开关时需同步透传至 MigrationOptions/MigrationEngine 与 catalog.mbt 对账路径；另实现 Keyed GroupBy auto_create_host 时需覆盖同宿主多绑定（如 Count + Summation）拓扑初始化顺序。 | note | |
| N-04 | d0 | note | D-05 #2（纯 DataBased 派生列分类） | 核对 src/core/schema.mbt:342-346，ScheduledTrigger.on_due_patches 属于事件/定时写入的持久化列，与 RecordStateMachine/ExternalProcess 同类而非纯 DataBased IVM 派生列，分类请保持一致。 | note | |

## 评审结论（design-round d=0）

- **结论**：`需要修订`（`design-round` 推进至 `1/3`，`status` 维持 `立项中`）
- **四项评审条件核对**：
  1. 无未反驳阻塞问题：**未通过**（检出 3 项基于源码实证的阻塞问题：`B-01`、`B-02`、`B-03`；另记 4 项非阻塞注意事项 `N-01..N-04`）。
  2. 核心目标契约字段与残余容忍一致性：**通过**（`C-01..C-03` 字段齐全，残余容忍均为 `0`，B1/B2/B3 人口权威来源与独立判据清晰，全部 `REQ-01..REQ-11` 覆盖完整）。
  3. 契约真实切片运行、单位成本与估算/硬预算分离：**通过**（`evidence/d0/` 实证了 B1/B2 人口计数、PG 容器缺口、单包 `src/core` 74–91ms 及基线 `bash scripts/ci.sh` 150s，`C = 8` 估算假设明确，硬预算 `USD 0` 独立列明）。
  4. 风险消除方式、立项期风险退休与首里程碑竖切：**通过**（`R-01`、`R-02` 已实证退休，`R-03..R-05` 消除方式与分支清晰，`M-01` 竖切覆盖核心目标 1 并退休 `R-03`）。
- **要求**：主 agent 在 `design-round: 1/3` 存快照 `snapshot design-d0` 后，逐一修订并闭合 `B-01`（`D-04`）、`B-02`（`D-02` #2）与 `B-03`（`D-05` #3），再发起复审。

## 评审结论（design-round d=1）

- **结论**：`通过`（`status: 立项中 -> 实现中`，`next-step` 置为 `M-01-S1`）
- **上一轮阻塞项核验（基于 `diff design-d1` 与源码实证）**：
  - `B-01`（`D-04`）：**验证通过，保持 `closed`**。修订后的 `D-04` 已覆盖全部三重根因：① 全部直接写方法向 `sched.propagate_with_async_hooks` 透传 `full_old_record_entities=Some(dyn_full)`，并在外层业务事务 `COMMIT` 前依次执行 Phase 1（`run_phase1_hooks_and_propagate_once`）与 Phase 2（`before_commit`），匹配 `src/runtime/controller.mbt:2073-2118` 与 `src/async_computations/external_process.mbt` 两阶段契约；② 明确 `bt.dispatch` `SAVEPOINT` 独立闭环与 `notify_rollback(tx_id)` 清理不干扰未进入 Phase 1 的 `bt.direct_events`，并明确事务内 `SAVEPOINT` 的 `(direct_events, tx_baseline_snapshots)` 水位裁剪契约；③ `atomic_* + update_fact` 强制 `UpdateOldRecordPolicy::FullSnapshot` 覆盖盲更新，且将 `atomic_fields` 与相对基线的全部差异字段并入 `ev.changed_keys`。
  - `B-02`（`D-02` #2）：**验证通过，保持 `closed`**。修订后的 `D-02` #2 严格对齐 `src/storage/er_storage.mbt:3160-3340`：Phase 0 根预查询加 `ForUpdate` 锁定并重验完整 `effective_match`；Phase 3 仅在 `is_local_only_match_exp(root_mapping, effective_match)` 成立且不引用 Phase 2c `dying_fk_clears` 根表列时附加 `AND (<effective_match>)` 重验；凡已发生连接表清理/外键置空/子级联删除且根表实际删除行数不足时，立即抛出 `StorageError::Driver(@driver.DriverError::RetryableConflict(sqlstate=Some("40001"), ...))` 回滚整笔事务重试，根除误判 `false` 与半删除损毁。
  - `B-03`（`D-05` #3）：**验证通过，保持 `closed`**。前后矛盾已消除，唯一拍板事务回滚安全时序（事务内 Phase B 采集 `ExternalBlobDescriptor` 与脱敏 `before_snapshots` -> Phase E 经 `PiiErasureHook::on_erase_subject_with_context` 透传 -> 事务 `COMMIT` 后立即通过 `self.storage.blob_store()` 调用 `ExternalBlobStore::delete` 回收）；且唯一拍板保持 `pub(all) struct SubjectErasureReport` 字段完全不变，零破坏兼容。
- **四项评审条件核对**：
  1. 无未反驳阻塞问题：**通过**（`B-01..B-03` 全部源码核验闭合，未引入新阻塞问题）。
  2. 核心目标契约字段与残余容忍一致性：**通过**（`C-01..C-03` 覆盖核心目标 1–3 与 `REQ-01..REQ-11`，残余容忍均为 `0`，B1/B2/B3 人口权威来源与独立判据完备）。
  3. 契约真实切片运行、单位成本与估算/硬预算分离：**通过**（`evidence/d0/` 实测计数与耗时，`C = 8` 估算假设明确，硬预算 `USD 0` 独立列明）。
  4. 风险消除方式、立项期风险退休与首里程碑竖切：**通过**（`R-01`、`R-02` 已实证退休，`R-03..R-05` 消除方式与分支清晰，`M-01` 竖切并退休 `R-03`）。
- **下一步**：进入实现期，由主 agent 派发工作者执行 `M-01-S1`（详见验收记录「下一步要达成的结果」）。
